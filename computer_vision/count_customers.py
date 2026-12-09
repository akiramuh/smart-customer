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
import queue
import sys
import threading
import time
from datetime import datetime
from pathlib import Path
from typing import Any

import cv2
import firebase_admin
import torch
from firebase_admin import credentials, firestore, messaging
from ultralytics import YOLO


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="Count people crossing a virtual line and publish counts to Firestore."
    )
    parser.add_argument("--camera", type=int, default=0, help="Camera device index (default: 0).")
    parser.add_argument(
        "--model", type=str, default=None,
        help=(
            "Optional YOLO pose weights path "
            "(default: yolo26n-pose.pt beside this script). "
            "Must be a *-pose model to provide head and shoulder keypoints."
        ),
    )
    parser.add_argument(
        "--confidence", type=float, default=0.35,
        help="Detection confidence threshold between 0 and 1 (default: 0.35).",
    )
    parser.add_argument(
        "--line-ratio", type=float, default=0.60,
        help="Counting-line position as a fraction of frame height (0.05–0.95).",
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
        "--imgsz", type=int, default=416,
        help="YOLO inference image size (default: 416; try 320 for slower CPUs).",
    )
    parser.add_argument(
        "--inference-fps", type=float, default=10.0,
        help="Maximum inference rate; latest frames are used and old frames are discarded (default: 10).",
    )
    parser.add_argument(
        "--camera-width", type=int, default=640,
        help="Requested webcam capture width (default: 640).",
    )
    parser.add_argument(
        "--camera-height", type=int, default=480,
        help="Requested webcam capture height (default: 480).",
    )
    parser.add_argument(
        "--camera-fps", type=int, default=15,
        help="Requested webcam capture FPS (default: 15).",
    )
    parser.add_argument(
        "--torch-threads", type=int, default=3,
        help="Maximum PyTorch CPU threads, leaving resources for Flutter/browser (default: 3).",
    )
    parser.add_argument(
        "--device", type=str, default="cpu",
        help="Ultralytics device, normally 'cpu' on this laptop or '0' for CUDA GPU.",
    )
    parser.add_argument(
        "--command-poll-seconds", type=float, default=2.0,
        help="Background Firestore command polling interval (default: 2).",
    )
    parser.add_argument(
        "--performance-log-seconds", type=float, default=10.0,
        help="Interval for printing inference FPS and average latency (default: 10).",
    )
    parser.add_argument(
        "--preview", action="store_true",
        help="Show local debug video with bounding boxes. Disabled by default; this increases CPU use.",
    )
    return parser.parse_args()


# Ultralytics COCO keypoint indices, in the order emitted by *-pose models.
KEYPOINT_LEFT_EYE = 1
KEYPOINT_RIGHT_EYE = 2
KEYPOINT_LEFT_EAR = 3
KEYPOINT_RIGHT_EAR = 4
KEYPOINT_NOSE = 0
KEYPOINT_LEFT_SHOULDER = 5
KEYPOINT_RIGHT_SHOULDER = 6

def local_date_key() -> str:
    return datetime.now().astimezone().date().isoformat()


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
    """Writes Firestore data on a background worker so the camera loop never waits on the network."""

    def __init__(self, db: Any, camera_id: str, max_capacity: int, snapshot_seconds: float):
        self.db = db
        self.camera_id = camera_id
        self.max_capacity = max_capacity
        self.snapshot_seconds = snapshot_seconds
        self.state_ref = db.collection("visitor_state").document(camera_id)
        self.activity_collection = db.collection("visitor_activity")
        self.current_activity_ref = self.activity_collection.document(f"current_{camera_id}")
        self.last_snapshot_at = 0.0
        self._writes: queue.Queue = queue.Queue(maxsize=1)
        self._worker = threading.Thread(
            target=self._write_loop,
            name="firestore-publisher",
            daemon=True,
        )
        self._worker.start()

    def _write_loop(self) -> None:
        while True:
            item = self._writes.get()
            try:
                if item is None:
                    return
                payload, create_snapshot = item
                try:
                    self.state_ref.set(payload, merge=True)
                    self.current_activity_ref.set(payload, merge=True)
                    if create_snapshot:
                        snapshot_payload = dict(payload)
                        snapshot_payload["isSnapshot"] = True
                        self.activity_collection.add(snapshot_payload)
                except Exception as exc:  # noqa: BLE001
                    print(f"Firestore background write failed; next update will retry: {exc}", file=sys.stderr)
            finally:
                self._writes.task_done()

    def close(self, timeout: float = 1.5) -> None:
        """Ask the worker to stop without blocking application shutdown indefinitely."""
        deadline = time.monotonic() + timeout
        while self._worker.is_alive() and time.monotonic() < deadline:
            try:
                self._writes.put(None, timeout=0.1)
                break
            except queue.Full:
                continue
        self._worker.join(timeout=max(0.0, deadline - time.monotonic()))

    def load_state(self) -> tuple[int, int, int, str]:
        """Return entries today, exits today, current occupancy and current date key."""
        today = local_date_key()
        snap = self.state_ref.get()
        data = snap.to_dict() or {}
        current = max(0, self._to_int(data.get("jumlahDiDalam")))
        saved_date = data.get("dateKey")
        if saved_date == today:
            entries = max(0, self._to_int(data.get("totalMasuk")))
            exits = max(0, self._to_int(data.get("totalKeluar")))
        else:
            # Daily entry/exit counters reset at local midnight; occupancy is retained.
            entries, exits = 0, 0
        print(f"Restored state: inside={current}, entries_today={entries}, exits_today={exits}")
        return entries, exits, current, today

    @staticmethod
    def _to_int(value: Any) -> int:
        return int(value) if isinstance(value, (int, float)) else 0

    def publish(
        self,
        entries: int,
        exits: int,
        current_inside: int,
        *,
        sensor_online: bool,
        force_snapshot: bool = False,
    ) -> None:
        date_key = local_date_key()
        state_payload = {
            "cameraId": self.camera_id,
            "dateKey": date_key,
            "jumlahDiDalam": max(0, current_inside),
            "totalMasuk": max(0, entries),
            "totalKeluar": max(0, exits),
            "maxCapacity": self.max_capacity,
            "sensorOnline": sensor_online,
            "updatedBy": "yolo-python",
            "schemaVersion": 1,
            "timestamp": firestore.SERVER_TIMESTAMP,
        }

        now = time.monotonic()
        create_snapshot = (
            force_snapshot
            or self.last_snapshot_at == 0
            or now - self.last_snapshot_at >= self.snapshot_seconds
        )
        if create_snapshot:
            self.last_snapshot_at = now

        # Keep only the newest pending state. A slow or temporarily disconnected
        # network must not build an unbounded queue or stall frame inference.
        item = (state_payload, create_snapshot)
        try:
            self._writes.put_nowait(item)
        except queue.Full:
            try:
                previous_item = self._writes.get_nowait()
                self._writes.task_done()
                if previous_item is not None:
                    item = (state_payload, create_snapshot or previous_item[1])
            except queue.Empty:
                pass
            try:
                self._writes.put_nowait(item)
            except queue.Full:
                # The worker took/filled the slot concurrently; the next heartbeat
                # will publish the latest counters.
                pass


class CommandReader:
    """Reads the commands the Flutter app writes to `visitor_commands/{cameraId}`.

    The app never writes visitor counters directly: it writes *commands*, and this
    reader applies them to the producer's in-RAM state. Without this indirection the
    producer would overwrite the app's values on its next publish (every few seconds).

    Recognised fields:
      maxCapacity     -> store capacity shown on the dashboard
      alertThreshold  -> occupancy at which an FCM crowd alert is sent
      resetOccupancyAt-> epoch milliseconds of the latest manual reset request
      cameraEnabled   -> whether the webcam should be opened by this process
    """

    def __init__(self, db: Any, camera_id: str):
        self.db = db
        self.camera_id = camera_id
        self.command_ref = db.collection("visitor_commands").document(camera_id)
        self.last_reset_key = 0
        self.last_read_error: str | None = None
        self._latest_data: dict[str, Any] = {}
        self._latest_lock = threading.Lock()
        self._stop_polling = threading.Event()
        self._poll_thread: threading.Thread | None = None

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
        try:
            snap = self.command_ref.get()
        except Exception as exc:  # noqa: BLE001 - a transient read error must not stop counting.
            self.last_read_error = str(exc)
            print(f"Could not read visitor commands; will retry: {exc}", file=sys.stderr)
            return {}

        self.last_read_error = None
        data = snap.to_dict() or {}
        if not isinstance(data, dict):
            data = {}
        with self._latest_lock:
            self._latest_data = dict(data)
        return data

    def start_polling(self, interval_seconds: float) -> None:
        """Poll Firestore on a worker thread; the inference loop reads a local snapshot."""
        if self._poll_thread is not None:
            return

        def poll() -> None:
            while not self._stop_polling.wait(interval_seconds):
                self.fetch()

        self._poll_thread = threading.Thread(
            target=poll,
            name="firestore-command-reader",
            daemon=True,
        )
        self._poll_thread.start()

    def latest(self) -> dict[str, Any]:
        with self._latest_lock:
            return dict(self._latest_data)

    def close(self, timeout: float = 1.0) -> None:
        self._stop_polling.set()
        if self._poll_thread is not None:
            self._poll_thread.join(timeout=timeout)

    def apply(
        self,
        data: dict[str, Any],
        *,
        max_capacity: int,
        alert_threshold: int,
    ) -> tuple[int, int, bool]:
        """Apply a command document to the running configuration.

        Returns (max_capacity, alert_threshold, reset_requested). The caller keeps the
        returned values in RAM so the next publish writes them to Firestore.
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

        reset_key = self._to_int(data.get("resetOccupancyAt")) or 0
        reset_requested = reset_key != self.last_reset_key
        if reset_requested:
            self.last_reset_key = reset_key
            print("Command applied: reset occupancy to 0")

        return max_capacity, alert_threshold, reset_requested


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


def open_camera(index: int, width: int, height: int, fps: int):
    """Open the webcam with a modest resolution and a small capture buffer."""
    camera = None
    if hasattr(cv2, "CAP_DSHOW") and os.name == "nt":
        candidate = cv2.VideoCapture(index, cv2.CAP_DSHOW)
        if candidate.isOpened():
            camera = candidate
        else:
            candidate.release()

    if camera is None:
        camera = cv2.VideoCapture(index)

    if camera.isOpened():
        camera.set(cv2.CAP_PROP_FRAME_WIDTH, width)
        camera.set(cv2.CAP_PROP_FRAME_HEIGHT, height)
        camera.set(cv2.CAP_PROP_FPS, fps)
        # Not all webcam backends support this property. Ignore unsupported requests.
        try:
            camera.set(cv2.CAP_PROP_BUFFERSIZE, 1)
        except Exception:  # noqa: BLE001
            pass
    return camera


class LatestFrameCamera:
    """Continuously read the webcam and retain only its newest frame.

    The inference loop never waits for camera I/O and never processes a backlog
    of old frames. Older frames are overwritten in the one-frame buffer.
    """

    def __init__(self, capture: Any, max_width: int, max_height: int):
        self.capture = capture
        self.max_width = max_width
        self.max_height = max_height
        self._lock = threading.Lock()
        self._stop = threading.Event()
        self._frame = None
        self._sequence = 0
        self._last_frame_at = time.monotonic()
        self._read_failures = 0
        self._thread = threading.Thread(
            target=self._read_loop,
            name="webcam-frame-reader",
            daemon=True,
        )
        self._thread.start()

    def _read_loop(self) -> None:
        while not self._stop.is_set():
            ok, frame = self.capture.read()
            if ok and frame is not None:
                height, width = frame.shape[:2]
                if width > self.max_width or height > self.max_height:
                    scale = min(
                        self.max_width / width,
                        self.max_height / height,
                    )
                    target_size = (
                        max(1, int(width * scale)),
                        max(1, int(height * scale)),
                    )
                    frame = cv2.resize(
                        frame,
                        target_size,
                        interpolation=cv2.INTER_AREA,
                    )
                with self._lock:
                    self._frame = frame
                    self._sequence += 1
                    self._last_frame_at = time.monotonic()
                    self._read_failures = 0
            else:
                with self._lock:
                    self._read_failures += 1
                time.sleep(0.01)

    def latest(self):
        with self._lock:
            return (
                self._sequence,
                self._frame,
                self._last_frame_at,
                self._read_failures,
            )

    @property
    def opened(self) -> bool:
        return bool(self.capture.isOpened())

    def release(self) -> None:
        self._stop.set()
        # Releasing after a short join can unblock a backend stuck in read().
        self._thread.join(timeout=0.15)
        self.capture.release()
        self._thread.join(timeout=0.5)


def count_anchor_y(keypoints_xy: list[tuple[float, float]], confidence: list[float] | None) -> int | None:
    """Return the vertical anchor used for crossing checks.

    The anchor is based on the three-person skeleton points (nose + shoulders), but we
    only accept detections when at least two shoulder keypoints are trusted enough to
    count. This keeps counting stable even when a bounding box center drifts due to pose
    changes or partial occlusion.
    """
    threshold = 0.5
    valid_points: list[float] = []
    shoulder_points = 0

    for index in (KEYPOINT_NOSE, KEYPOINT_LEFT_SHOULDER, KEYPOINT_RIGHT_SHOULDER):
        if index >= len(keypoints_xy):
            continue
        if confidence is not None and confidence[index] < threshold:
            continue
        x, y = keypoints_xy[index]
        valid_points.append(float(y))
        if index in (KEYPOINT_LEFT_SHOULDER, KEYPOINT_RIGHT_SHOULDER):
            shoulder_points += 1

    if shoulder_points < 2:
        return None
    if not valid_points:
        return None
    return int(sum(valid_points) / len(valid_points))


def main() -> None:
    args = parse_args()
    if not 0.0 <= args.confidence <= 1.0:
        raise SystemExit("--confidence must be between 0 and 1.")
    if not 0.05 <= args.line_ratio <= 0.95:
        raise SystemExit("--line-ratio must be between 0.05 and 0.95.")
    if args.max_capacity < 1:
        raise SystemExit("--max-capacity must be at least 1.")
    if args.alert_threshold < 1:
        raise SystemExit("--alert-threshold must be at least 1.")
    if args.publish_seconds < 5:
        raise SystemExit("--publish-seconds must be at least 5 to avoid excessive database writes.")
    if args.snapshot_seconds < 30:
        raise SystemExit("--snapshot-seconds must be at least 30 to avoid excessive database writes.")
    if not 256 <= args.imgsz <= 1280 or args.imgsz % 32 != 0:
        raise SystemExit("--imgsz must be a multiple of 32 between 256 and 1280.")
    if not 1 <= args.inference_fps <= 30:
        raise SystemExit("--inference-fps must be between 1 and 30.")
    if args.camera_width < 320 or args.camera_height < 240:
        raise SystemExit("--camera-width must be at least 320 and --camera-height at least 240.")
    if args.camera_fps < 1 or args.torch_threads < 1:
        raise SystemExit("--camera-fps and --torch-threads must be at least 1.")
    if args.command_poll_seconds < 0.5 or args.performance_log_seconds < 1:
        raise SystemExit("--command-poll-seconds must be >= 0.5 and --performance-log-seconds >= 1.")
    if not args.device.strip():
        raise SystemExit("--device must not be empty.")
    if not args.camera_id.strip():
        raise SystemExit("--camera-id must not be empty.")

    # Avoid CPU oversubscription: reserve processor time for OpenCV capture,
    # Firebase workers, Flutter and the browser running on the same laptop.
    torch.set_num_threads(args.torch_threads)
    try:
        torch.set_num_interop_threads(1)
    except RuntimeError:
        # PyTorch only allows this setting before its inter-op pool is initialized.
        pass
    cv2.setNumThreads(1)
    print(
        f"Performance profile: CPU threads={args.torch_threads}, "
        f"imgsz={args.imgsz}, max inference FPS={args.inference_fps}, "
        f"camera={args.camera_width}x{args.camera_height}@{args.camera_fps}, "
        f"device={args.device}"
    )

    db = create_firestore_client(args)
    publisher = FirestorePublisher(db, args.camera_id.strip(), args.max_capacity, args.snapshot_seconds)
    entries, exits, current_inside, active_date = publisher.load_state()

    # Commands from Flutter are read from visitor_commands/{cameraId}.
    command_reader = CommandReader(db, args.camera_id.strip())
    max_capacity = args.max_capacity
    alert_threshold = args.alert_threshold
    existing_command = command_reader.fetch()
    seeded_reset = CommandReader._to_int(existing_command.get("resetOccupancyAt")) or 0
    command_reader.last_reset_key = seeded_reset
    max_capacity, alert_threshold, _ = command_reader.apply(
        existing_command,
        max_capacity=max_capacity,
        alert_threshold=alert_threshold,
    )
    initial_camera_command = CommandReader.camera_enabled(existing_command)
    camera_enabled = (
        initial_camera_command
        if initial_camera_command is not None
        else command_reader.last_read_error is None
    )
    publisher.max_capacity = max_capacity

    script_dir = Path(__file__).resolve().parent
    model_path = Path(args.model).expanduser() if args.model else script_dir / "yolo26n-pose.pt"
    model_source = str(model_path) if model_path.exists() else (args.model or "yolo26n-pose.pt")
    print(f"Loading YOLO pose model: {model_source}")
    model = YOLO(model_source)

    # Keep this process alive while the camera is disabled. It must continue
    # polling Firestore so the mobile app can turn the camera on again.
    camera: LatestFrameCamera | None = None
    camera_online = False
    last_camera_attempt = 0.0
    last_frame_sequence = -1
    last_inference_at = 0.0
    previous_centers: dict[int, int] = {}

    command_reader.start_polling(args.command_poll_seconds)

    # Lightweight performance counters. These measure actual completed model
    # inferences, not the camera driver's advertised FPS.
    metrics_started_at = time.monotonic()
    metrics_inferences = 0
    metrics_inference_seconds = 0.0

    alert_pending = False
    alert_in_progress = False
    alert_result_queue: queue.Queue = queue.Queue()
    last_alert_attempt = 0.0
    last_publish = 0.0
    count_changed = False

    print("Customer counting service started.")
    print(f"Crowd alert threshold: {alert_threshold} people; FCM topic: {FCM_ALERT_TOPIC}")
    print(f"Camera initial state requested by app: {'ON' if camera_enabled else 'OFF'}")
    if args.preview:
        print("Preview/debug mode enabled. Press Q or Esc to stop.")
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

            # Retrieve completed FCM results without waiting on the network.
            while True:
                try:
                    alert_succeeded, alert_result = alert_result_queue.get_nowait()
                except queue.Empty:
                    break
                alert_in_progress = False
                if alert_succeeded:
                    print(
                        f"FCM crowd alert sent to topic '{FCM_ALERT_TOPIC}': {alert_result}"
                    )
                    alert_pending = False
                else:
                    print(f"FCM alert send failed; will retry: {alert_result}", file=sys.stderr)
                    alert_pending = True

            # Firestore command reads now happen on a worker thread. This loop only
            # reads the latest in-memory copy and never waits on network latency.
            command_data = command_reader.latest()
            new_capacity, new_threshold, reset_requested = command_reader.apply(
                command_data,
                max_capacity=max_capacity,
                alert_threshold=alert_threshold,
            )
            if new_capacity != max_capacity:
                max_capacity = new_capacity
                publisher.max_capacity = max_capacity
                count_changed = True
            if new_threshold != alert_threshold:
                alert_threshold = new_threshold
                count_changed = True
            if reset_requested:
                current_inside = 0
                alert_pending = False
                count_changed = True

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

            # OFF: release the webcam hardware, clear tracker state, and keep
            # the Python process polling so it can receive a future ON command.
            if not camera_enabled:
                if camera is not None:
                    camera.release()
                    camera = None
                    print("Camera released by remote command.")
                last_frame_sequence = -1
                previous_centers.clear()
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
                        cv2.destroyWindow("Smart Customer - Debug Preview")
                    except cv2.error:
                        pass
                    key = cv2.waitKey(1) & 0xFF
                    if key in (ord("q"), 27):
                        break
                time.sleep(0.25)
                continue

            # ON: reopen the webcam. Retry periodically if the device is busy
            # or unavailable instead of terminating the whole service.
            if camera is None and now - last_camera_attempt >= 3.0:
                last_camera_attempt = now
                candidate = open_camera(
                    args.camera,
                    args.camera_width,
                    args.camera_height,
                    args.camera_fps,
                )
                if candidate.isOpened():
                    camera = LatestFrameCamera(
                        candidate,
                        max_width=args.camera_width,
                        max_height=args.camera_height,
                    )
                    camera_online = True
                    last_frame_sequence = -1
                    last_inference_at = 0.0
                    previous_centers.clear()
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
                        f"Camera index {args.camera} is unavailable; retrying in 3 seconds.",
                        file=sys.stderr,
                    )

            if camera is None:
                if now - last_publish >= args.publish_seconds:
                    try:
                        publisher.publish(
                            entries, exits, current_inside,
                            sensor_online=False,
                        )
                        last_publish = now
                    except Exception as exc:  # noqa: BLE001
                        print(f"Firestore offline heartbeat failed: {exc}", file=sys.stderr)
                        last_publish = now
                if args.preview:
                    try:
                        cv2.destroyWindow("Smart Customer - Debug Preview")
                    except cv2.error:
                        pass
                    key = cv2.waitKey(1) & 0xFF
                    if key in (ord("q"), 27):
                        break
                time.sleep(0.25)
                continue

            sequence, frame, last_frame_at, read_failures = camera.latest()
            frame_age = now - last_frame_at
            if frame is None or frame_age > 3.0:
                if frame is not None:
                    print(
                        f"No fresh webcam frame for {frame_age:.1f}s "
                        f"({read_failures} read failures); reopening camera.",
                        file=sys.stderr,
                    )
                camera.release()
                camera = None
                camera_online = False
                last_frame_sequence = -1
                previous_centers.clear()
                alert_pending = False
                publisher.publish(
                    entries, exits, current_inside,
                    sensor_online=False,
                    force_snapshot=True,
                )
                last_publish = time.monotonic()
                time.sleep(0.05)
                continue

            # If the inference loop is slower than capture, sequence jumps forward
            # and old frames are discarded instead of queued.
            if sequence == last_frame_sequence:
                time.sleep(0.005)
                continue

            frame_interval = 1.0 / args.inference_fps
            remaining = frame_interval - (now - last_inference_at)
            if last_inference_at > 0 and remaining > 0:
                time.sleep(min(remaining, 0.01))
                continue

            last_frame_sequence = sequence
            inference_started = time.perf_counter()
            last_inference_at = time.monotonic()

            height, width = frame.shape[:2]
            line_y = int(height * args.line_ratio)
            result = model.track(
                frame,
                persist=True,
                tracker="bytetrack.yaml",
                classes=[0],  # COCO class 0 = person
                conf=args.confidence,
                imgsz=args.imgsz,
                device=args.device,
                verbose=False,
            )[0]

            inference_seconds = time.perf_counter() - inference_started
            metrics_inferences += 1
            metrics_inference_seconds += inference_seconds
            metrics_elapsed = time.monotonic() - metrics_started_at
            if metrics_elapsed >= args.performance_log_seconds:
                actual_fps = metrics_inferences / max(metrics_elapsed, 0.001)
                average_ms = (
                    metrics_inference_seconds / max(metrics_inferences, 1)
                ) * 1000
                print(
                    f"Performance: {actual_fps:.1f} inference FPS, "
                    f"average YOLO time {average_ms:.0f} ms, "
                    f"CPU threads={args.torch_threads}, imgsz={args.imgsz}"
                )
                metrics_started_at = time.monotonic()
                metrics_inferences = 0
                metrics_inference_seconds = 0.0

            boxes = result.boxes
            keypoints = result.keypoints
            if keypoints is None:
                print(
                    "The loaded model exposes no keypoints. Use a *-pose model such as "
                    "yolo26n-pose.pt; falling back to bounding boxes only.",
                    file=sys.stderr,
                )
            if boxes is not None and boxes.id is not None:
                xyxy = boxes.xyxy.cpu().tolist()
                track_ids = boxes.id.int().cpu().tolist()
                poses_by_id: dict[int, tuple[list[tuple[float, float]], list[float]]] = {}
                if keypoints is not None and len(keypoints) == len(track_ids):
                    poses_xy = keypoints.xy.cpu().tolist()
                    poses_conf = (
                        keypoints.conf.cpu().tolist() if keypoints.conf is not None else None
                    )
                    poses_by_id = {
                        track_id: (
                            pose_xy,
                            poses_conf[position] if poses_conf is not None else [],
                        )
                        for position, (track_id, pose_xy) in enumerate(zip(track_ids, poses_xy))
                    }

                for coords, track_id in zip(xyxy, track_ids):
                    x1, y1, x2, y2 = (int(value) for value in coords)
                    center_x = (x1 + x2) // 2
                    center_y = (y1 + y2) // 2
                    pose = poses_by_id.get(track_id)

                    if pose is not None:
                        pose_xy, pose_conf = pose
                        count_y = count_anchor_y(pose_xy, pose_conf)
                        if count_y is None:
                            previous_centers.setdefault(track_id, center_y)
                            if args.preview:
                                cv2.rectangle(frame, (x1, y1), (x2, y2), (50, 210, 90), 2)
                                cv2.circle(frame, (center_x, center_y), 4, (50, 210, 90), -1)
                                cv2.putText(
                                    frame, f"Person ID {track_id}", (x1, max(20, y1 - 8)),
                                    cv2.FONT_HERSHEY_SIMPLEX, 0.55, (50, 210, 90), 2, cv2.LINE_AA,
                                )
                            continue
                    else:
                        count_y = center_y

                    old_y = previous_centers.get(track_id)

                    if old_y is not None and old_y < line_y <= count_y:
                        previous_inside = current_inside
                        entries += 1
                        current_inside += 1
                        count_changed = True
                        print(f"ENTRY +1 | entries={entries}, exits={exits}, inside={current_inside}")
                        if previous_inside < alert_threshold <= current_inside:
                            alert_pending = True
                    elif old_y is not None and old_y > line_y >= count_y:
                        exits += 1
                        current_inside = max(0, current_inside - 1)
                        count_changed = True
                        print(f"EXIT -1 | entries={entries}, exits={exits}, inside={current_inside}")
                        if current_inside < alert_threshold:
                            alert_pending = False

                    previous_centers[track_id] = count_y

                    if args.preview:
                        cv2.rectangle(frame, (x1, y1), (x2, y2), (50, 210, 90), 2)
                        cv2.circle(frame, (center_x, count_y), 4, (50, 210, 90), -1)
                        cv2.putText(
                            frame, f"Person ID {track_id}", (x1, max(20, y1 - 8)),
                            cv2.FONT_HERSHEY_SIMPLEX, 0.55, (50, 210, 90), 2, cv2.LINE_AA,
                        )

            now = time.monotonic()
            if (
                alert_pending
                and not alert_in_progress
                and current_inside >= alert_threshold
                and now - last_alert_attempt >= 10.0
            ):
                last_alert_attempt = now
                alert_in_progress = True
                # FCM is sent on a short-lived worker so a network delay never
                # blocks camera capture or the next YOLO inference.
                def send_alert_async(
                    inside: int = current_inside,
                    threshold: int = alert_threshold,
                    camera_id: str = args.camera_id.strip(),
                ) -> None:
                    try:
                        result = send_crowd_alert(inside, threshold, camera_id)
                        alert_result_queue.put((True, result))
                    except Exception as exc:  # noqa: BLE001
                        alert_result_queue.put((False, str(exc)))

                threading.Thread(
                    target=send_alert_async,
                    name="fcm-alert-sender",
                    daemon=True,
                ).start()

            today = local_date_key()
            if today != active_date:
                active_date = today
                entries, exits = 0, 0
                count_changed = True
                print("New local day detected; daily entry/exit totals reset.")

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
                cv2.line(frame, (0, line_y), (width, line_y), (0, 220, 255), 2)
                cv2.putText(
                    frame, "COUNTING LINE", (12, max(25, line_y - 10)),
                    cv2.FONT_HERSHEY_SIMPLEX, 0.6, (0, 220, 255), 2, cv2.LINE_AA,
                )
                cv2.rectangle(frame, (8, 8), (340, 105), (25, 32, 48), -1)
                cv2.putText(frame, f"Masuk: {entries}", (20, 35), cv2.FONT_HERSHEY_SIMPLEX, 0.7, (255, 255, 255), 2)
                cv2.putText(frame, f"Keluar: {exits}", (20, 61), cv2.FONT_HERSHEY_SIMPLEX, 0.7, (255, 255, 255), 2)
                cv2.putText(frame, f"Di dalam (estimasi): {current_inside}", (20, 88), cv2.FONT_HERSHEY_SIMPLEX, 0.55, (255, 255, 255), 1)
                cv2.imshow("Smart Customer - Debug Preview", frame)
                key = cv2.waitKey(1) & 0xFF
                if key in (ord("q"), 27):
                    break
    except KeyboardInterrupt:
        print("Stop requested by user (Ctrl+C).")
    finally:
        if camera is not None:
            camera.release()
        command_reader.close()
        if args.preview:
            cv2.destroyAllWindows()
        publisher.publish(
            entries, exits, current_inside,
            sensor_online=False,
            force_snapshot=True,
        )
        publisher.close()

    print("Counting stopped.")
    print(f"Total entries today: {entries}")
    print(f"Total exits today:   {exits}")
    print(f"Estimated inside:    {current_inside}")


if __name__ == "__main__":
    main()
