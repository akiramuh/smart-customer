"""Count people crossing a virtual line and publish aggregate stats to Firestore.

Operational mode is headless by default: no video window, frames or bounding boxes
are shown or uploaded. Use --preview only for local debugging.

Example (PowerShell):
  python count_customers.py --credentials "C:\\secure\\smart-customer-service-account.json"

The credentials JSON must remain outside the repository and must never be committed.
"""

from __future__ import annotations

import argparse
import os
import sys
import time
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime, timezone
from pathlib import Path
from threading import Lock
from typing import Any

import cv2

try:
    from .business_time import business_date_key
    from .camera_source import is_network_stream_source
    from .daily_counters import roll_daily_counters
    from .gender_counts import normalize_gender_entry_counts
    from .offline_store import OfflineStore
    from .occupancy import estimate_current_occupancy
    from .line_counter import VirtualLineCounter
    from .visitor_gender import VisitorGenderClassifier
except ImportError:  # Supports running this file directly from the repository root.
    from business_time import business_date_key
    from camera_source import is_network_stream_source
    from daily_counters import roll_daily_counters
    from gender_counts import normalize_gender_entry_counts
    from offline_store import OfflineStore
    from occupancy import estimate_current_occupancy
    from line_counter import VirtualLineCounter
    from visitor_gender import VisitorGenderClassifier

import firebase_admin
from firebase_admin import credentials, firestore, messaging
from ultralytics import YOLO


def parse_normalized_point(value: str) -> tuple[float, float]:
    """Parse an image point as normalized x,y coordinates in the 0..1 range."""
    try:
        parts = [float(part.strip()) for part in value.split(",")]
    except ValueError as exc:
        raise argparse.ArgumentTypeError(
            "Point must use the format x,y (for example 0.15,0.62)."
        ) from exc
    if len(parts) != 2 or any(not 0.0 <= part <= 1.0 for part in parts):
        raise argparse.ArgumentTypeError(
            "Point must contain two coordinates between 0 and 1."
        )
    return parts[0], parts[1]


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="Count people crossing a virtual line and publish counts to Firestore."
    )
    parser.add_argument(
        "--camera", type=int, default=0,
        help="Camera device index (default: 0; retained for USB/webcam compatibility).",
    )
    parser.add_argument(
        "--source", type=str, default=None,
        help="Optional camera source: device index, video path, or RTSP/HTTP stream URL. "
             "Also accepts SMART_CUSTOMER_CAMERA_URL environment variable.",
    )
    parser.add_argument(
        "--model", type=str, default=None,
        help=(
            "Optional YOLO detection weights path "
            "(default: yolo26n.pt beside this script)."
        ),
    )
    parser.add_argument(
        "--confidence", type=float, default=0.35,
        help="Detection confidence threshold between 0 and 1 (default: 0.35).",
    )
    parser.add_argument(
        "--gender-model", type=str, default=None,
        help="Optional locally trained Ultralytics classification weights for visual gender-presentation estimates. "
             "When omitted, every entry is counted as unknown.",
    )
    parser.add_argument(
        "--gender-min-confidence", type=float, default=0.70,
        help="Minimum mean class probability for a visual category estimate (default: 0.70).",
    )
    parser.add_argument(
        "--gender-min-observations", type=int, default=3,
        help="Minimum classifier samples per tracked visitor before estimating a category (default: 3).",
    )
    parser.add_argument(
        "--gender-sample-interval", type=int, default=6,
        help="Run the attribute classifier every N video frames per track (default: 6).",
    )
    parser.add_argument(
        "--gender-min-margin", type=float, default=0.15,
        help="Minimum gap between mean class probabilities (default: 0.15).",
    )
    parser.add_argument(
        "--gender-image-size", type=int, default=224,
        help="Classifier inference image size (default: 224).",
    )
    parser.add_argument(
        "--gender-device", default=None,
        help="Optional classifier device, e.g. cpu or 0 for the first CUDA GPU.",
    )
    parser.add_argument(
        "--line-ratio", type=float, default=None,
        help="Legacy horizontal-line position; if supplied without endpoints, overrides the default doorway line.",
    )
    parser.add_argument(
        "--line-start", type=parse_normalized_point, default=None, metavar="X,Y",
        help="Virtual-line start point as normalized frame coordinates (default: 0.24,0.82).",
    )
    parser.add_argument(
        "--line-end", type=parse_normalized_point, default=None, metavar="X,Y",
        help="Virtual-line end point as normalized frame coordinates (default: 0.56,0.93).",
    )
    parser.add_argument(
        "--entry-direction",
        choices=("negative-to-positive", "positive-to-negative"),
        default="positive-to-negative",
        help="Which side transition means IN for the current doorway camera orientation.",
    )
    parser.add_argument(
        "--line-deadband-px", type=float, default=10.0,
        help="Ignore movement within this many pixels of the virtual line (default: 10).",
    )
    parser.add_argument(
        "--crossing-confirm-frames", type=int, default=2,
        help="Consecutive frames on the opposite side required to confirm a crossing (default: 2).",
    )
    parser.add_argument(
        "--credentials", "--service-account", dest="credentials", default=None,
        help="Path to Firebase service-account JSON; never put this file in Git.",
    )
    parser.add_argument(
        "--project-id", default=None,
        help="Firebase/GCP project ID (defaults to the service account's project ID).",
    )
    parser.add_argument(
        "--camera-id", default="minimarket-main",
        help="Stable identifier for this camera (default: minimarket-main).",
    )
    parser.add_argument(
        "--max-capacity", type=int, default=40,
        help="Store capacity used by the dashboard (default: 40).",
    )
    parser.add_argument(
        "--alert-threshold", type=int, default=5,
        help="Send an FCM alert when estimated occupancy crosses this threshold (default: 5).",
    )
    parser.add_argument(
        "--publish-seconds", type=float, default=15.0,
        help="Firestore heartbeat interval in seconds (default: 15).",
    )
    parser.add_argument(
        "--snapshot-seconds", type=float, default=60.0,
        help="Historical chart snapshot interval in seconds (default: 60).",
    )
    parser.add_argument(
        "--local-db", default=None,
        help="SQLite path for offline state/outbox (default: computer_vision/data/smart_customer_<camera-id>.sqlite3).",
    )
    parser.add_argument(
        "--preview", action="store_true",
        help="Show local debug video with bounding boxes. Disabled by default.",
    )
    return parser.parse_args()

def local_date_key() -> str:
    """Return the current business date in Asia/Jakarta, independent of host TZ."""
    return business_date_key()


def create_firestore_client(args: argparse.Namespace):
    """Initialize Firebase Admin SDK. Server-side writes bypass client rules."""
    project_id = args.project_id or os.getenv("GOOGLE_CLOUD_PROJECT") or os.getenv("GCLOUD_PROJECT")

    if args.credentials:
        credentials_path = Path(args.credentials).expanduser().resolve()
        if not credentials_path.is_file():
            raise SystemExit(f"Service-account file not found: {credentials_path}")
        cred = credentials.Certificate(str(credentials_path))
        project_id = project_id or cred.project_id
        options: dict[str, str] = {}
        if project_id:
            options["projectId"] = project_id
        app = firebase_admin.initialize_app(cred, options=options or None)
    else:
        # Uses Application Default Credentials, such as `gcloud auth application-default login`.
        options = {"projectId": project_id} if project_id else None
        try:
            app = firebase_admin.initialize_app(options=options)
        except ValueError as exc:
            raise SystemExit(
                "Firebase credentials are not configured. Pass --credentials <path-to-json> "
                "or configure Application Default Credentials. Keep credential files outside Git."
            ) from exc

    if not project_id:
        project_id = app.project_id
    if not project_id:
        raise SystemExit("Project ID could not be determined. Pass --project-id explicitly.")
    print(f"Connected to Firebase project: {project_id}")
    return firestore.client(app=app)


class FirestorePublisher:
    """Stores state/outbox locally first, then retries idempotent Firestore sync."""

    def __init__(
        self,
        db: Any,
        camera_id: str,
        max_capacity: int,
        snapshot_seconds: float,
        local_store: OfflineStore,
    ):
        self.db = db
        self.camera_id = camera_id
        self.max_capacity = max_capacity
        self.snapshot_seconds = snapshot_seconds
        self.local_store = local_store
        self.gender_classifier_enabled = False
        self.male_entries = 0
        self.female_entries = 0
        self.unknown_entries = 0
        self.state_ref = db.collection("visitor_state").document(camera_id)
        self.activity_collection = db.collection("visitor_activity")
        self.current_activity_ref = self.activity_collection.document(f"current_{camera_id}")
        self._sync_retry_seconds = 1.0
        self._next_sync_at = 0.0
        self._sync_lock = Lock()
        self._sync_future = None
        self._sync_executor = ThreadPoolExecutor(
            max_workers=1, thread_name_prefix="smart-customer-firestore-sync"
        )
        self._alert_executor = ThreadPoolExecutor(
            max_workers=1, thread_name_prefix="smart-customer-fcm"
        )
        self._alert_future = None

    @staticmethod
    def _to_int(value: Any) -> int:
        return int(value) if isinstance(value, (int, float)) else 0

    @staticmethod
    def _timestamp_ms(value: Any) -> int:
        if isinstance(value, (int, float)):
            return int(value)
        if hasattr(value, "timestamp"):
            try:
                return int(value.timestamp() * 1000)
            except (TypeError, ValueError, OSError):
                return 0
        return 0

    def load_state(self) -> tuple[int, int, int, str]:
        """Restore the newest local/cloud state; local dirty state always wins."""
        today = local_date_key()
        local = self.local_store.load_state(self.camera_id)
        remote_data: dict[str, Any] | None = None
        try:
            remote_snapshot = self.state_ref.get(timeout=2)
            if remote_snapshot.exists:
                remote_data = remote_snapshot.to_dict() or {}
        except Exception as exc:  # noqa: BLE001 - offline startup is supported.
            print(f"Firestore unavailable during startup; using SQLite state: {exc}", file=sys.stderr)

        selected: dict[str, Any] | None = None
        if local and not bool(local.get("is_synced")):
            selected = local
            print("Restored local state with pending Firestore sync.")
        elif remote_data is not None:
            remote_updated = self._to_int(remote_data.get("updatedAtMillis"))
            if not remote_updated:
                remote_updated = self._timestamp_ms(remote_data.get("timestamp"))
            local_updated = self._to_int(local.get("updated_at_ms")) if local else 0
            if local and local_updated > remote_updated:
                selected = local
                print("Restored newer SQLite state; Firestore will be updated.")
            else:
                remote_entries = max(0, self._to_int(remote_data.get("totalMasuk")))
                male_entries, female_entries, unknown_entries = normalize_gender_entry_counts(
                    remote_entries,
                    male_entries=(
                        remote_data.get("totalMasukLakiLaki")
                        if "totalMasukLakiLaki" in remote_data else None
                    ),
                    female_entries=(
                        remote_data.get("totalMasukPerempuan")
                        if "totalMasukPerempuan" in remote_data else None
                    ),
                    unknown_entries=(
                        remote_data.get("totalMasukUnknown")
                        if "totalMasukUnknown" in remote_data else None
                    ),
                )
                selected = {
                    "date_key": remote_data.get("dateKey") or today,
                    "entries": remote_entries,
                    "exits": self._to_int(remote_data.get("totalKeluar")),
                    "current_inside": self._to_int(remote_data.get("jumlahDiDalam")),
                    "male_entries": male_entries,
                    "female_entries": female_entries,
                    "unknown_entries": unknown_entries,
                    "max_capacity": self._to_int(remote_data.get("maxCapacity")) or self.max_capacity,
                    "sensor_online": bool(remote_data.get("sensorOnline", False)),
                    "updated_at_ms": remote_updated or int(time.time() * 1000),
                    "is_synced": 1,
                }
                self.local_store.save_state(
                    self.camera_id,
                    date_key=str(selected["date_key"]),
                    entries=selected["entries"],
                    exits=selected["exits"],
                    current_inside=selected["current_inside"],
                    max_capacity=selected["max_capacity"],
                    sensor_online=selected["sensor_online"],
                    updated_at_ms=selected["updated_at_ms"],
                    male_entries=selected["male_entries"],
                    female_entries=selected["female_entries"],
                    unknown_entries=selected["unknown_entries"],
                    is_synced=True,
                )
                print("Restored state from Firestore.")
        elif local:
            selected = local
            print("Firestore is offline; restored state from SQLite.")
        else:
            print("No local/cloud state available; starting counters at zero.")

        selected = selected or {
            "date_key": today,
            "entries": 0,
            "exits": 0,
            "current_inside": 0,
            "male_entries": 0,
            "female_entries": 0,
            "unknown_entries": 0,
            "max_capacity": self.max_capacity,
            "sensor_online": False,
            "updated_at_ms": int(time.time() * 1000),
            "is_synced": 0,
        }
        self.max_capacity = max(1, self._to_int(selected.get("max_capacity")) or self.max_capacity)
        if selected.get("date_key") == today:
            entries = max(0, self._to_int(selected.get("entries")))
            exits = max(0, self._to_int(selected.get("exits")))
            stored_current = max(0, self._to_int(selected.get("current_inside")))
            current = estimate_current_occupancy(entries, exits)
            if stored_current != current:
                print(
                    "Reconciled occupancy from daily movements: "
                    f"stored={stored_current}, entries={entries}, exits={exits}, "
                    f"calculated={current}."
                )
            (
                self.male_entries,
                self.female_entries,
                self.unknown_entries,
            ) = normalize_gender_entry_counts(
                entries,
                male_entries=selected.get("male_entries"),
                female_entries=selected.get("female_entries"),
                unknown_entries=selected.get("unknown_entries"),
            )
        else:
            # Daily counters start at zero; occupancy follows the same daily baseline.
            entries, exits, current = 0, 0, 0
            self.reset_daily_gender_counts()
            self.persist_local_state(entries, exits, current, sensor_online=False)

        print(
            f"Restored state: inside={current}, entries_today={entries}, "
            f"exits_today={exits}, male={self.male_entries}, "
            f"female={self.female_entries}, unknown={self.unknown_entries}"
        )
        return entries, exits, current, today

    def record_gender_entry(self, category: str) -> None:
        """Increment one aggregate category counter for a confirmed store entry."""
        if category == "male":
            self.male_entries += 1
        elif category == "female":
            self.female_entries += 1
        else:
            self.unknown_entries += 1

    def reset_daily_gender_counts(self) -> None:
        """Reset daily category totals without changing current occupancy."""
        self.male_entries = 0
        self.female_entries = 0
        self.unknown_entries = 0

    def _next_updated_at_ms(self) -> int:
        previous = self.local_store.load_state(self.camera_id)
        previous_ms = int(previous["updated_at_ms"]) if previous else 0
        return max(int(time.time() * 1000), previous_ms + 1)

    def persist_local_state(
        self,
        entries: int,
        exits: int,
        current_inside: int,
        *,
        sensor_online: bool,
    ) -> int:
        """Commit the current aggregate locally before any network operation."""
        updated_at_ms = self._next_updated_at_ms()
        self.local_store.save_state(
            self.camera_id,
            date_key=local_date_key(),
            entries=entries,
            exits=exits,
            current_inside=current_inside,
            male_entries=self.male_entries,
            female_entries=self.female_entries,
            unknown_entries=self.unknown_entries,
            max_capacity=self.max_capacity,
            sensor_online=sensor_online,
            updated_at_ms=updated_at_ms,
            is_synced=False,
        )
        return updated_at_ms

    def _schedule_sync(self) -> None:
        """Schedule network work without blocking the camera/inference loop."""
        with self._sync_lock:
            if time.monotonic() < self._next_sync_at:
                return
            if self._sync_future is not None and not self._sync_future.done():
                return
            self._sync_future = self._sync_executor.submit(
                self._sync_pending_to_firestore
            )

    def _sync_pending_to_firestore(self) -> None:
        """Sync a separate SQLite connection so network waits never block counting."""
        store = OfflineStore(self.local_store.path)
        try:
            # If counts changed while a write was in flight, pick up the newest
            # local version before exiting. The conditional ACK never clears a
            # newer dirty state.
            for _ in range(3):
                local_state = store.load_state(self.camera_id)
                if not local_state:
                    break
                if bool(local_state.get("is_synced")):
                    break

                updated_at_ms = int(local_state["updated_at_ms"])
                state_payload = {
                    "cameraId": self.camera_id,
                    "dateKey": local_state["date_key"],
                    "jumlahDiDalam": max(0, int(local_state["current_inside"])),
                    "totalMasuk": max(0, int(local_state["entries"])),
                    "totalKeluar": max(0, int(local_state["exits"])),
                    "totalMasukLakiLaki": max(0, int(local_state.get("male_entries", 0))),
                    "totalMasukPerempuan": max(0, int(local_state.get("female_entries", 0))),
                    "totalMasukUnknown": max(0, int(local_state.get("unknown_entries", 0))),
                    "genderClassifierEnabled": bool(self.gender_classifier_enabled),
                    "maxCapacity": max(1, int(local_state["max_capacity"])),
                    "sensorOnline": bool(local_state["sensor_online"]),
                    "updatedBy": "yolo-python",
                    "schemaVersion": 2,
                    "updatedAtMillis": updated_at_ms,
                    "timestamp": firestore.SERVER_TIMESTAMP,
                }
                self.state_ref.set(state_payload, merge=True, timeout=3)
                self.current_activity_ref.set(state_payload, merge=True, timeout=3)
                store.mark_state_synced(self.camera_id, updated_at_ms)

                latest_state = store.load_state(self.camera_id)
                if (
                    not latest_state
                    or int(latest_state["updated_at_ms"]) == updated_at_ms
                    or bool(latest_state.get("is_synced"))
                ):
                    break

            pending = store.pending_snapshots(self.camera_id, limit=200)
            if pending:
                batch = self.db.batch()
                document_ids: list[str] = []
                for item in pending:
                    payload = dict(item["payload"])
                    payload["timestamp"] = datetime.fromtimestamp(
                        item["created_at_ms"] / 1000, tz=timezone.utc
                    )
                    batch.set(
                        self.activity_collection.document(item["document_id"]),
                        payload,
                    )
                    document_ids.append(item["document_id"])

                # Batch writes are atomic. Queue rows are removed only after ACK.
                batch.commit(timeout=5)
                store.delete_synced_snapshots(document_ids)

            remaining = store.pending_snapshot_count(self.camera_id)
            if remaining:
                print(f"Offline sync: {remaining} historical snapshot(s) still queued.")
            self._sync_retry_seconds = 1.0
            self._next_sync_at = 0.0
        except Exception as exc:  # noqa: BLE001 - camera counting must continue.
            retry_in = self._sync_retry_seconds
            self._next_sync_at = time.monotonic() + retry_in
            self._sync_retry_seconds = min(retry_in * 2, 60.0)
            pending_count = store.pending_snapshot_count(self.camera_id)
            print(
                "Firestore sync unavailable; camera keeps counting and local data "
                f"is safe ({pending_count} historical snapshot(s) queued). "
                f"Retrying in about {retry_in:.0f}s: {exc}",
                file=sys.stderr,
            )
        finally:
            store.close()

    def schedule_crowd_alert(self, current_inside: int, threshold: int) -> bool:
        """Send FCM on a worker so notification network waits never block counting."""
        if self._alert_future is not None and not self._alert_future.done():
            return False
        self._alert_future = self._alert_executor.submit(
            send_crowd_alert, current_inside, threshold, self.camera_id
        )
        return True

    def poll_crowd_alert(self) -> tuple[bool, str | Exception] | None:
        """Return a completed alert result and clear its future."""
        if self._alert_future is None or not self._alert_future.done():
            return None
        future = self._alert_future
        self._alert_future = None
        try:
            return True, future.result()
        except Exception as exc:  # noqa: BLE001 - main loop will retry after backoff.
            return False, exc

    def close(self) -> None:
        """Wait for outstanding network workers and release their resources."""
        self._sync_executor.shutdown(wait=True, cancel_futures=False)
        self._alert_executor.shutdown(wait=True, cancel_futures=False)


    def publish(
        self,
        entries: int,
        exits: int,
        current_inside: int,
        *,
        sensor_online: bool,
        force_snapshot: bool = False,
    ) -> None:
        """Persist locally, queue historical sample, and attempt cloud sync."""
        now_ms = self._next_updated_at_ms()
        date_key = local_date_key()
        self.local_store.save_state(
            self.camera_id,
            date_key=date_key,
            entries=entries,
            exits=exits,
            current_inside=current_inside,
            male_entries=self.male_entries,
            female_entries=self.female_entries,
            unknown_entries=self.unknown_entries,
            max_capacity=self.max_capacity,
            sensor_online=sensor_online,
            updated_at_ms=now_ms,
            is_synced=False,
        )
        last_snapshot_ms = self.local_store.get_setting(
            self.camera_id, "last_snapshot_at_ms", 0
        )
        if (
            force_snapshot
            or not last_snapshot_ms
            or now_ms - int(last_snapshot_ms) >= self.snapshot_seconds * 1000
        ):
            state_payload = {
                "cameraId": self.camera_id,
                "dateKey": date_key,
                "jumlahDiDalam": max(0, int(current_inside)),
                "totalMasuk": max(0, int(entries)),
                "totalKeluar": max(0, int(exits)),
                "totalMasukLakiLaki": max(0, int(self.male_entries)),
                "totalMasukPerempuan": max(0, int(self.female_entries)),
                "totalMasukUnknown": max(0, int(self.unknown_entries)),
                "genderClassifierEnabled": bool(self.gender_classifier_enabled),
                "maxCapacity": max(1, int(self.max_capacity)),
                "sensorOnline": bool(sensor_online),
                "updatedBy": "yolo-python",
                "schemaVersion": 2,
                "updatedAtMillis": now_ms,
                "timestamp": firestore.SERVER_TIMESTAMP,
            }
            snapshot_payload = {
                key: value
                for key, value in state_payload.items()
                if key != "timestamp"
            }
            snapshot_payload["isSnapshot"] = True
            self.local_store.enqueue_snapshot(
                self.camera_id, now_ms, snapshot_payload
            )
            self.local_store.set_setting(
                self.camera_id, "last_snapshot_at_ms", now_ms
            )

        self._schedule_sync()



class CommandReader:
    """Reads the commands the Flutter app writes to `visitor_commands/{cameraId}`.

    The app never writes visitor counters directly: it writes *commands*, and this
    reader applies them to the producer's in-RAM state. Without this indirection the
    producer would overwrite the app's values on its next publish (every few seconds).

    Recognised fields:
      maxCapacity     -> store capacity shown on the dashboard
      alertThreshold  -> occupancy at which an FCM crowd alert is sent
      alertsEnabled   -> enable or disable FCM crowd alerts
      resetStatisticsRequestId -> unique ID of a full-statistics reset request
      resetStatisticsAckId     -> ID of the latest reset successfully applied
      resetOccupancyAt         -> legacy occupancy-only reset request
      cameraEnabled   -> whether the webcam should be opened by this process
    """

    def __init__(self, db: Any, camera_id: str):
        self.db = db
        self.camera_id = camera_id
        self.command_ref = db.collection("visitor_commands").document(camera_id)
        self.last_statistics_reset_request_id: str | None = None
        self.pending_statistics_reset_request_id: str | None = None
        self._next_reset_ack_at = 0.0
        self._reset_ack_retry_seconds = 1.0
        self.last_occupancy_reset_key = 0
        self.last_read_error: str | None = None
        self._retry_delay = 1.0
        self._next_retry_at = 0.0

    @staticmethod
    def _to_int(value: Any) -> int | None:
        if isinstance(value, bool):
            return None
        if isinstance(value, (int, float)):
            return int(value)
        return None

    @staticmethod
    def camera_enabled(data: dict[str, Any]) -> bool | None:
        """Return the requested state, or None when the field is absent."""
        value = data.get("cameraEnabled")
        return value if isinstance(value, bool) else None

    def fetch(self) -> dict[str, Any]:
        """Return the current command document as a plain dict (empty when absent)."""
        if time.monotonic() < self._next_retry_at:
            return {}
        try:
            snap = self.command_ref.get(timeout=0.5)
        except Exception as exc:  # noqa: BLE001 - a transient read error must not stop counting.
            self.last_read_error = str(exc)
            self._next_retry_at = time.monotonic() + self._retry_delay
            self._retry_delay = min(self._retry_delay * 2, 30.0)
            print(f"Could not read visitor commands; will retry with backoff: {exc}", file=sys.stderr)
            return {}

        self.last_read_error = None
        self._retry_delay = 1.0
        self._next_retry_at = 0.0
        data = snap.to_dict() or {}
        return data if isinstance(data, dict) else {}

    def apply(
        self,
        data: dict[str, Any],
        *,
        max_capacity: int,
        alert_threshold: int,
        alerts_enabled: bool,
    ) -> tuple[int, int, bool, bool]:
        """Apply a command document to the running configuration.

        Returns capacity, threshold, reset_requested and alerts_enabled.
        """
        capacity = self._to_int(data.get("maxCapacity"))
        if capacity is not None and capacity >= 1:
            if capacity != max_capacity:
                print(f"Command applied: max capacity {max_capacity} -> {capacity}")
            max_capacity = capacity

        threshold = self._to_int(data.get("alertThreshold"))
        if threshold is not None and threshold >= 1:
            if threshold != alert_threshold:
                print(f"Command applied: alert threshold {alert_threshold} -> {threshold}")
            alert_threshold = threshold

        requested_alerts = data.get("alertsEnabled")
        if isinstance(requested_alerts, bool) and requested_alerts != alerts_enabled:
            alerts_enabled = requested_alerts
            print("Crowd notifications " + ("enabled." if alerts_enabled else "disabled."))

        reset_request_id = data.get("resetStatisticsRequestId")
        reset_ack_id = data.get("resetStatisticsAckId")
        reset_requested = (
            isinstance(reset_request_id, str)
            and bool(reset_request_id.strip())
            and reset_request_id != reset_ack_id
            and reset_request_id != self.last_statistics_reset_request_id
        )
        if reset_requested:
            self.last_statistics_reset_request_id = reset_request_id
            self.pending_statistics_reset_request_id = reset_request_id
            print("Command received: reset today's entries, exits, and occupancy")

        # Keep support for commands sent by older app versions.
        occupancy_reset_key = self._to_int(data.get("resetOccupancyAt"))
        occupancy_reset_requested = (
            occupancy_reset_key is not None
            and occupancy_reset_key > self.last_occupancy_reset_key
        )
        if occupancy_reset_requested:
            self.last_occupancy_reset_key = occupancy_reset_key
            print("Legacy command applied: reset occupancy to 0")

        return max_capacity, alert_threshold, (
            reset_requested or occupancy_reset_requested
        ), alerts_enabled

    def acknowledge_statistics_reset(self) -> None:
        """Acknowledge a reset only after its zeroed state has been persisted."""
        request_id = self.pending_statistics_reset_request_id
        if not request_id or time.monotonic() < self._next_reset_ack_at:
            return

        try:
            self.command_ref.set(
                {
                    "resetStatisticsAckId": request_id,
                    "resetStatisticsAckAt": int(time.time() * 1000),
                    "updatedAt": firestore.SERVER_TIMESTAMP,
                },
                merge=True,
                timeout=3,
            )
            if self.pending_statistics_reset_request_id == request_id:
                self.pending_statistics_reset_request_id = None
            self._reset_ack_retry_seconds = 1.0
            self._next_reset_ack_at = 0.0
            print(f"Reset command acknowledged: {request_id}")
        except Exception as exc:  # noqa: BLE001 - retry without losing the reset.
            retry_in = self._reset_ack_retry_seconds
            self._next_reset_ack_at = time.monotonic() + retry_in
            self._reset_ack_retry_seconds = min(retry_in * 2, 30.0)
            print(
                f"Could not acknowledge reset command; retrying in {retry_in:.0f}s: {exc}",
                file=sys.stderr,
            )


FCM_ALERT_TOPIC = "smart_customer_alerts"
FCM_NOTIFICATION_CHANNEL = "smart_customer_alerts"


def send_crowd_alert(current_inside: int, threshold: int, camera_id: str) -> str:
    """Send a crowd alert to Android devices subscribed to the FCM topic."""
    message = messaging.Message(
        notification=messaging.Notification(
            title="Smart Customer - Minimarket Ramai",
            body=(
                f"Jumlah pengunjung di dalam minimarket sudah mencapai "
                f"{current_inside} orang (ambang ramai: {threshold})."
            ),
        ),
        data={
            "event": "crowd_threshold_reached",
            "cameraId": camera_id,
            "jumlahDiDalam": str(current_inside),
            "alertThreshold": str(threshold),
        },
        android=messaging.AndroidConfig(
            priority="high",
            notification=messaging.AndroidNotification(
                channel_id=FCM_NOTIFICATION_CHANNEL,
                sound="default",
                tag="smart_customer_crowd_alert",
            ),
        ),
        topic=FCM_ALERT_TOPIC,
    )
    return messaging.send(message)


def open_camera(source: int | str):
    """Open a local device, video file, or network camera with timeouts."""
    # DirectShow tends to be more reliable for local Windows camera devices.
    if isinstance(source, int) and hasattr(cv2, "CAP_DSHOW") and os.name == "nt":
        camera = cv2.VideoCapture(source, cv2.CAP_DSHOW)
        if camera.isOpened():
            return camera
        camera.release()

    if is_network_stream_source(source):
        # Open/read timeout properties are supported by OpenCV's FFmpeg backend.
        # Do not fall back to an unbounded read if timeout setup fails.
        timeout_parameters = [
            cv2.CAP_PROP_OPEN_TIMEOUT_MSEC, 5000,
            cv2.CAP_PROP_READ_TIMEOUT_MSEC, 3000,
        ]
        try:
            camera = cv2.VideoCapture(
                source,
                cv2.CAP_FFMPEG,
                timeout_parameters,
            )
        except (cv2.error, TypeError) as exc:
            print(
                "Could not open network camera with bounded FFmpeg timeouts: "
                f"{exc}",
                file=sys.stderr,
            )
            return cv2.VideoCapture()
    else:
        camera = cv2.VideoCapture(source)

    try:
        camera.set(cv2.CAP_PROP_BUFFERSIZE, 1)
    except (AttributeError, cv2.error):
        pass
    return camera


def main() -> None:
    args = parse_args()
    if not 0.0 <= args.confidence <= 1.0:
        raise SystemExit("--confidence must be between 0 and 1.")
    if args.line_ratio is not None and not 0.05 <= args.line_ratio <= 0.95:
        raise SystemExit("--line-ratio must be between 0.05 and 0.95.")
    if (args.line_start is None) != (args.line_end is None):
        raise SystemExit("--line-start and --line-end must be provided together.")
    if args.line_ratio is not None:
        default_line_start = (0.05, args.line_ratio)
        default_line_end = (0.95, args.line_ratio)
    else:
        # Default short counting line follows the store-door threshold.
        default_line_start = (0.24, 0.82)
        default_line_end = (0.56, 0.93)
    line_start = args.line_start or default_line_start
    line_end = args.line_end or default_line_end
    if line_start == line_end:
        raise SystemExit("Virtual-line start and end points must be different.")
    if args.line_deadband_px < 0:
        raise SystemExit("--line-deadband-px must be zero or greater.")
    if args.crossing_confirm_frames < 1:
        raise SystemExit("--crossing-confirm-frames must be at least 1.")
    if not 0.0 <= args.gender_min_confidence <= 1.0:
        raise SystemExit("--gender-min-confidence must be between 0 and 1.")
    if args.gender_min_observations < 1:
        raise SystemExit("--gender-min-observations must be at least 1.")
    if args.gender_sample_interval < 1:
        raise SystemExit("--gender-sample-interval must be at least 1.")
    if not 0.0 <= args.gender_min_margin <= 1.0:
        raise SystemExit("--gender-min-margin must be between 0 and 1.")
    if args.gender_image_size < 32:
        raise SystemExit("--gender-image-size must be at least 32.")
    if args.max_capacity < 1:
        raise SystemExit("--max-capacity must be at least 1.")
    if args.alert_threshold < 1:
        raise SystemExit("--alert-threshold must be at least 1.")
    if args.publish_seconds < 5:
        raise SystemExit("--publish-seconds must be at least 5 to avoid excessive database writes.")
    if args.snapshot_seconds < 30:
        raise SystemExit("--snapshot-seconds must be at least 30 to avoid excessive database writes.")
    if not args.camera_id.strip():
        raise SystemExit("--camera-id must not be empty.")

    source_value = args.source or os.getenv("SMART_CUSTOMER_CAMERA_URL")
    if source_value is None:
        camera_source: int | str = args.camera
    else:
        source_value = source_value.strip()
        if not source_value:
            raise SystemExit("--source / SMART_CUSTOMER_CAMERA_URL must not be empty.")
        try:
            camera_source = int(source_value)
        except ValueError:
            camera_source = source_value

    camera_source_label = (
        f"device {camera_source}"
        if isinstance(camera_source, int)
        else "network stream or video source"
    )
    line_counter = VirtualLineCounter(
        line_start=line_start,
        line_end=line_end,
        deadband_px=args.line_deadband_px,
        confirm_frames=args.crossing_confirm_frames,
    )

    script_dir = Path(__file__).resolve().parent
    camera_id = args.camera_id.strip()
    local_db_path = (
        Path(args.local_db).expanduser()
        if args.local_db
        else script_dir / "data" / f"smart_customer_{camera_id}.sqlite3"
    )
    local_store = OfflineStore(local_db_path)
    db = create_firestore_client(args)
    publisher = FirestorePublisher(
        db, camera_id, args.max_capacity, args.snapshot_seconds, local_store
    )
    entries, exits, current_inside, active_date = publisher.load_state()

    # Reuse the last known remote controls when Firestore is unreachable at startup.
    command_reader = CommandReader(db, camera_id)
    max_capacity = publisher.max_capacity
    alert_threshold = args.alert_threshold
    existing_command = command_reader.fetch()
    if command_reader.last_read_error is None:
        local_store.set_setting(camera_id, "last_commands", existing_command)
    else:
        cached_command = local_store.get_setting(camera_id, "last_commands", {})
        existing_command = cached_command if isinstance(cached_command, dict) else {}

    command_reader.last_occupancy_reset_key = (
        CommandReader._to_int(existing_command.get("resetOccupancyAt")) or 0
    )
    initial_alert_preference = existing_command.get("alertsEnabled")
    alerts_enabled = (
        initial_alert_preference if isinstance(initial_alert_preference, bool) else True
    )
    max_capacity, alert_threshold, initial_reset_requested, alerts_enabled = command_reader.apply(
        existing_command,
        max_capacity=max_capacity,
        alert_threshold=alert_threshold,
        alerts_enabled=alerts_enabled,
    )
    if initial_reset_requested:
        # A reset issued while this service was stopped must still be applied.
        entries = exits = current_inside = 0
        publisher.reset_daily_gender_counts()
        line_counter.clear()
        publisher.persist_local_state(
            entries, exits, current_inside, sensor_online=False
        )
        print(
            "Pending reset applied at startup: today's entries=0, exits=0, inside=0."
        )
        command_reader.acknowledge_statistics_reset()

    initial_camera_command = CommandReader.camera_enabled(existing_command)
    # Start the local camera by default when there is no cached remote OFF command.
    camera_enabled = initial_camera_command if initial_camera_command is not None else True
    publisher.max_capacity = max_capacity
    model_path = Path(args.model).expanduser() if args.model else script_dir / "yolo26n.pt"
    model_source = str(model_path) if model_path.exists() else (args.model or "yolo26n.pt")
    print(f"Loading YOLO detection model: {model_source}")
    model = YOLO(model_source)

    gender_classifier = None
    if args.gender_model:
        gender_model_path = Path(args.gender_model).expanduser()
        try:
            if not gender_model_path.is_file():
                raise FileNotFoundError(
                    f"Gender classification weights not found: {gender_model_path}"
                )
            gender_classifier = VisitorGenderClassifier(
                str(gender_model_path),
                min_confidence=args.gender_min_confidence,
                min_observations=args.gender_min_observations,
                min_margin=args.gender_min_margin,
                sample_interval_frames=args.gender_sample_interval,
                image_size=args.gender_image_size,
                device=args.gender_device,
            )
        except Exception as exc:  # noqa: BLE001 - optional model must not stop counting.
            print(
                "Visitor gender classifier could not be initialized; "
                "continuing with Unknown categories: "
                f"{exc}",
                file=sys.stderr,
            )
            gender_classifier = None

    publisher.gender_classifier_enabled = gender_classifier is not None
    print(
        "Visitor category classifier: "
        + ("enabled (visual estimate)" if gender_classifier else "disabled; all entries go to Unknown")
    )
    if gender_classifier is not None:
        print(
            "Classifier settings: "
            f"min_confidence={args.gender_min_confidence:.2f}, "
            f"min_margin={args.gender_min_margin:.2f}, "
            f"min_observations={args.gender_min_observations}, "
            f"sample_interval={args.gender_sample_interval} frames, "
            f"image_size={args.gender_image_size}, device={args.gender_device or 'auto'}"
        )

    # Keep this process alive while the camera is disabled. It must continue
    # polling Firestore so the mobile app can turn the camera on again.
    camera = None
    camera_online = False
    preview_window_created = False
    preview_window_name = "Smart Customer - Debug Preview"
    frame_index = 0
    last_camera_attempt = 0.0
    last_command_poll = 0.0

    alert_pending = alerts_enabled and current_inside >= alert_threshold
    last_alert_attempt = 0.0
    last_publish = 0.0
    count_changed = False

    print("Customer counting service started.")
    print(f"Crowd alert threshold: {alert_threshold} people; notifications: {'ON' if alerts_enabled else 'OFF'}; FCM topic: {FCM_ALERT_TOPIC}")
    print(f"Camera initial state requested by app: {'ON' if camera_enabled else 'OFF'}")
    print(f"Camera source: {camera_source_label}")
    print(
        "Virtual line: "
        f"start={line_start}, end={line_end}; "
        f"entry direction={args.entry_direction}; anchor=bottom-center"
    )
    if args.preview:
        print("Fullscreen preview enabled. Press Q or Esc to stop.")
    else:
        print("Headless operational mode: no video window or bounding boxes will be displayed.")
    print("Stop with Ctrl+C in this terminal.")

    try:
        # Publish an initial offline state; it becomes online only after the
        # camera is successfully opened below.
        publisher.publish(
            entries, exits, current_inside,
            sensor_online=False,
            force_snapshot=False,
        )
        last_publish = time.monotonic()

        while True:
            now = time.monotonic()

            # Roll daily counters before any camera-state branch. This keeps
            # date rollover correct while the camera is disabled or unavailable.
            active_date, entries, exits, day_changed = roll_daily_counters(
                active_date, local_date_key(), entries, exits
            )
            if day_changed:
                # Entry/exit totals and occupancy share one daily baseline.
                current_inside = estimate_current_occupancy(entries, exits)
                line_counter.clear()
                if gender_classifier:
                    gender_classifier.clear()
                publisher.reset_daily_gender_counts()
                publisher.persist_local_state(
                    entries, exits, current_inside, sensor_online=camera_online
                )
                count_changed = True
                print(
                    "New local day detected; daily entries, exits, and occupancy "
                    "have been reset to zero."
                )

            # Poll once per second rather than making a Firestore read for every
            # video frame. This is responsive enough for a remote camera switch.
            if now - last_command_poll >= 1.0:
                command_data = command_reader.fetch()
                last_command_poll = now
                if command_reader.last_read_error is None:
                    local_store.set_setting(camera_id, "last_commands", command_data)

                new_capacity, new_threshold, reset_requested, new_alerts_enabled = command_reader.apply(
                    command_data,
                    max_capacity=max_capacity,
                    alert_threshold=alert_threshold,
                    alerts_enabled=alerts_enabled,
                )
                if new_alerts_enabled != alerts_enabled:
                    alerts_enabled = new_alerts_enabled
                    if not alerts_enabled:
                        alert_pending = False
                    elif current_inside >= alert_threshold:
                        # If notifications are enabled while the store is already
                        # crowded, send one alert instead of waiting for another entry.
                        alert_pending = True
                if new_capacity != max_capacity:
                    max_capacity = new_capacity
                    publisher.max_capacity = max_capacity
                    count_changed = True
                if new_threshold != alert_threshold:
                    alert_threshold = new_threshold
                    if alerts_enabled:
                        alert_pending = current_inside >= alert_threshold
                    count_changed = True
                if reset_requested:
                    # Reset today's entry/exit totals and all live aggregates.
                    # Historical visitor_activity documents are intentionally kept.
                    line_counter.clear()
                    if gender_classifier:
                        gender_classifier.clear()
                    entries = 0
                    exits = 0
                    current_inside = 0
                    publisher.reset_daily_gender_counts()
                    alert_pending = False
                    publisher.persist_local_state(
                        entries, exits, current_inside, sensor_online=camera_online
                    )
                    command_reader.acknowledge_statistics_reset()
                    count_changed = True
                    print(
                        "Today's visitor statistics reset: entries=0, exits=0, inside=0."
                    )

                requested_camera_enabled = CommandReader.camera_enabled(command_data)
                if requested_camera_enabled is None and command_reader.last_read_error is None:
                    # A successful read with no setting means a legacy/default ON installation.
                    requested_camera_enabled = True
                if requested_camera_enabled is not None and requested_camera_enabled != camera_enabled:
                    camera_enabled = requested_camera_enabled
                    print(
                        "Camera command received: "
                        f"{'ON' if camera_enabled else 'OFF'}"
                    )

            # Retry a pending reset acknowledgement if Firestore was unavailable.
            command_reader.acknowledge_statistics_reset()

            # OFF: release the webcam hardware, clear tracker state, and keep
            # the Python process polling so it can receive a future ON command.
            if not camera_enabled:
                if camera is not None:
                    camera.release()
                    camera = None
                    print("Camera released by remote command.")
                line_counter.clear()
                if gender_classifier:
                    gender_classifier.clear()
                alert_pending = False

                if camera_online or count_changed or now - last_publish >= args.publish_seconds:
                    try:
                        publisher.publish(
                            entries, exits, current_inside,
                            sensor_online=False,
                            force_snapshot=camera_online,
                        )
                        last_publish = now
                        count_changed = False
                    except Exception as exc:  # noqa: BLE001
                        print(f"Firestore publish failed while camera is off: {exc}", file=sys.stderr)
                        last_publish = now
                camera_online = False

                if args.preview:
                    try:
                        cv2.destroyWindow(preview_window_name)
                    except cv2.error:
                        pass
                    preview_window_created = False
                    key = cv2.waitKey(1) & 0xFF
                    if key in (ord("q"), 27):
                        break
                time.sleep(0.25)
                continue

            # ON: reopen the webcam. Retry periodically if the device is busy
            # or unavailable instead of terminating the whole service.
            if camera is None and now - last_camera_attempt >= 3.0:
                last_camera_attempt = now
                candidate = open_camera(camera_source)
                if candidate.isOpened():
                    camera = candidate
                    camera_online = True
                    line_counter.clear()
                    if gender_classifier:
                        gender_classifier.clear()
                    print("Camera opened; Computer Vision is active.")
                    try:
                        publisher.publish(
                            entries, exits, current_inside,
                            sensor_online=True,
                            force_snapshot=True,
                        )
                        last_publish = time.monotonic()
                    except Exception as exc:  # noqa: BLE001
                        print(f"Firestore publish failed after camera opened: {exc}", file=sys.stderr)
                else:
                    candidate.release()
                    print(
                        f"Camera source ({camera_source_label}) is unavailable; retrying in 3 seconds.",
                        file=sys.stderr,
                    )

            if camera is None:
                if count_changed or now - last_publish >= args.publish_seconds:
                    try:
                        publisher.publish(
                            entries, exits, current_inside,
                            sensor_online=False,
                        )
                        last_publish = now
                        count_changed = False
                    except Exception as exc:  # noqa: BLE001
                        print(f"Firestore offline heartbeat failed: {exc}", file=sys.stderr)
                        last_publish = now
                if args.preview:
                    try:
                        cv2.destroyWindow(preview_window_name)
                    except cv2.error:
                        pass
                    preview_window_created = False
                    key = cv2.waitKey(1) & 0xFF
                    if key in (ord("q"), 27):
                        break
                time.sleep(0.25)
                continue

            ok, frame = camera.read()
            if not ok:
                print("Could not read a frame from the camera; releasing and retrying.", file=sys.stderr)
                camera.release()
                camera = None
                camera_online = False
                line_counter.clear()
                if gender_classifier:
                    gender_classifier.clear()
                alert_pending = False
                try:
                    publisher.publish(
                        entries, exits, current_inside,
                        sensor_online=False,
                        force_snapshot=True,
                    )
                    last_publish = time.monotonic()
                except Exception as exc:  # noqa: BLE001
                    print(f"Could not publish camera read failure: {exc}", file=sys.stderr)
                time.sleep(0.25)
                continue

            frame_index += 1
            height, width = frame.shape[:2]
            line_start_px, line_end_px = line_counter.line_pixels((width, height))
            result = model.track(
                frame,
                persist=True,
                tracker="bytetrack.yaml",
                classes=[0],  # COCO class 0 = person
                conf=args.confidence,
                verbose=False,
            )[0]

            boxes = result.boxes
            tracked_people: list[tuple[int, tuple[int, int, int, int]]] = []
            if boxes is not None and boxes.id is not None:
                xyxy = boxes.xyxy.cpu().tolist()
                track_ids = boxes.id.int().cpu().tolist()
                tracked_people = [
                    (int(track_id), tuple(int(value) for value in coords))
                    for coords, track_id in zip(xyxy, track_ids)
                ]

                # Batch all due crops into one classifier call per frame. If the
                # optional model fails, counting remains active and categories
                # safely fall back to Unknown for the rest of this process.
                if gender_classifier is not None and tracked_people:
                    try:
                        gender_classifier.observe_many(
                            frame,
                            [(track_id, box) for track_id, box in tracked_people],
                            frame_index=frame_index,
                        )
                    except Exception as exc:  # noqa: BLE001 - classification is optional.
                        print(
                            "Visitor classifier failed; disabling it and continuing "
                            f"with Unknown categories: {exc}",
                            file=sys.stderr,
                        )
                        gender_classifier.clear()
                        gender_classifier = None
                        publisher.gender_classifier_enabled = False

                for track_id, (x1, y1, x2, y2) in tracked_people:
                    center_x = (x1 + x2) // 2
                    # For an oblique exterior camera, the lower-center of the
                    # person box better approximates the person's floor position.
                    anchor_x = center_x
                    anchor_y = max(0, min(height - 1, y2))

                    visitor_category = (
                        gender_classifier.estimate(track_id)
                        if gender_classifier else "unknown"
                    )

                    crossing_direction = line_counter.update(
                        track_id,
                        (anchor_x, anchor_y),
                        frame_size=(width, height),
                        now=time.monotonic(),
                    )

                    if crossing_direction == args.entry_direction:
                        previous_inside = current_inside
                        entries += 1
                        current_inside = estimate_current_occupancy(entries, exits)
                        publisher.record_gender_entry(visitor_category)
                        count_changed = True
                        print(
                            f"ENTRY +1 | category={visitor_category} | "
                            f"entries={entries}, exits={exits}, inside={current_inside} | "
                            f"male={publisher.male_entries}, female={publisher.female_entries}, "
                            f"unknown={publisher.unknown_entries}"
                        )
                        publisher.persist_local_state(
                            entries, exits, current_inside, sensor_online=True
                        )
                        if previous_inside < alert_threshold <= current_inside:
                            alert_pending = True
                    elif crossing_direction is not None:
                        exits += 1
                        current_inside = estimate_current_occupancy(entries, exits)
                        count_changed = True
                        print(f"EXIT -1 | entries={entries}, exits={exits}, inside={current_inside}")
                        publisher.persist_local_state(
                            entries, exits, current_inside, sensor_online=True
                        )
                        if current_inside < alert_threshold:
                            alert_pending = False

                    if args.preview:
                        cv2.rectangle(frame, (x1, y1), (x2, y2), (50, 210, 90), 2)
                        cv2.circle(frame, (anchor_x, anchor_y), 4, (0, 220, 255), -1)
                        category_label = {
                            "male": "Pria (estimasi)",
                            "female": "Wanita (estimasi)",
                            "unknown": "Unknown",
                        }[visitor_category]
                        cv2.putText(
                            frame, f"ID {track_id} | {category_label}", (x1, max(20, y1 - 8)),
                            cv2.FONT_HERSHEY_SIMPLEX, 0.55, (50, 210, 90), 2, cv2.LINE_AA,
                        )

            now = time.monotonic()
            alert_result = publisher.poll_crowd_alert()
            if alert_result is not None:
                alert_succeeded, alert_detail = alert_result
                if alert_succeeded:
                    print(
                        f"FCM crowd alert sent to topic '{FCM_ALERT_TOPIC}': {alert_detail}"
                    )
                    alert_pending = False
                else:
                    print(
                        f"FCM alert send failed; will retry: {alert_detail}",
                        file=sys.stderr,
                    )

            if (
                alerts_enabled
                and alert_pending
                and current_inside >= alert_threshold
                and now - last_alert_attempt >= 10.0
            ):
                if publisher.schedule_crowd_alert(current_inside, alert_threshold):
                    last_alert_attempt = now

            if count_changed or now - last_publish >= args.publish_seconds:
                try:
                    publisher.publish(
                        entries, exits, current_inside,
                        sensor_online=True,
                    )
                    last_publish = now
                    count_changed = False
                except Exception as exc:  # noqa: BLE001
                    print(f"Firestore publish failed; will retry: {exc}", file=sys.stderr)
                    last_publish = now

            if args.preview:
                cv2.line(frame, line_start_px, line_end_px, (0, 220, 255), 3)
                cv2.circle(frame, line_start_px, 5, (255, 180, 0), -1)
                cv2.circle(frame, line_end_px, 5, (255, 180, 0), -1)
                label_x = max(8, min(width - 180, line_start_px[0]))
                label_y = max(22, min(height - 10, line_start_px[1] - 10))
                cv2.putText(
                    frame, "VIRTUAL LINE (A -> B)", (label_x, label_y),
                    cv2.FONT_HERSHEY_SIMPLEX, 0.55, (0, 220, 255), 2, cv2.LINE_AA,
                )
                cv2.putText(
                    frame, f"IN direction: {args.entry_direction}",
                    (12, 128), cv2.FONT_HERSHEY_SIMPLEX, 0.42,
                    (255, 255, 255), 1, cv2.LINE_AA,
                )
                cv2.rectangle(frame, (8, 8), (340, 105), (25, 32, 48), -1)
                cv2.putText(frame, f"Masuk: {entries}", (20, 35), cv2.FONT_HERSHEY_SIMPLEX, 0.7, (255, 255, 255), 2)
                cv2.putText(frame, f"Keluar: {exits}", (20, 61), cv2.FONT_HERSHEY_SIMPLEX, 0.7, (255, 255, 255), 2)
                cv2.putText(frame, f"Di dalam (estimasi): {current_inside}", (20, 88), cv2.FONT_HERSHEY_SIMPLEX, 0.55, (255, 255, 255), 1)
                if not preview_window_created:
                    cv2.namedWindow(preview_window_name, cv2.WINDOW_NORMAL)
                    cv2.setWindowProperty(
                        preview_window_name,
                        cv2.WND_PROP_FULLSCREEN,
                        cv2.WINDOW_FULLSCREEN,
                    )
                    preview_window_created = True
                cv2.imshow(preview_window_name, frame)
                key = cv2.waitKey(1) & 0xFF
                if key in (ord("q"), 27):
                    break
    except KeyboardInterrupt:
        print("Stop requested by user (Ctrl+C).")
    finally:
        if camera is not None:
            camera.release()
        if args.preview:
            cv2.destroyAllWindows()
        try:
            publisher.publish(
                entries, exits, current_inside,
                sensor_online=False,
                force_snapshot=True,
            )
        except Exception as exc:  # noqa: BLE001
            print(f"Could not publish final offline state: {exc}", file=sys.stderr)
        finally:
            publisher.close()
            local_store.close()

    print("Counting stopped.")
    print(f"Total entries today: {entries}")
    print(f"Total exits today:   {exits}")
    print(f"Estimated inside:    {current_inside}")


if __name__ == "__main__":
    main()
