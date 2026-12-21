"""Durable local queue and state store for offline Computer Vision operation.

Only aggregate visitor statistics and configuration are stored here. Camera frames
and images are never written to this database.
"""

from __future__ import annotations

import json
import sqlite3
import uuid
from pathlib import Path
from typing import Any


class OfflineStore:
    """SQLite-backed state and Firestore outbox for one or more camera IDs."""

    def __init__(self, path: str | Path) -> None:
        self.path = Path(path).expanduser().resolve()
        self.path.parent.mkdir(parents=True, exist_ok=True)
        self.connection = sqlite3.connect(
            self.path,
            timeout=10.0,
            isolation_level="IMMEDIATE",
        )
        self.connection.row_factory = sqlite3.Row
        self.connection.execute("PRAGMA journal_mode=WAL")
        self.connection.execute("PRAGMA synchronous=FULL")
        self.connection.execute("PRAGMA foreign_keys=ON")
        self._create_schema()

    @staticmethod
    def _json_default(obj: Any) -> Any:
        if hasattr(obj, "to_datetime"):
            return obj.to_datetime().isoformat()
        if hasattr(obj, "isoformat"):
            return obj.isoformat()
        raise TypeError(f"Object of type {type(obj).__name__} is not JSON serializable")

    def _create_schema(self) -> None:
        with self.connection:
            self.connection.executescript(
                """
                CREATE TABLE IF NOT EXISTS camera_state (
                    camera_id TEXT PRIMARY KEY,
                    date_key TEXT NOT NULL,
                    entries INTEGER NOT NULL,
                    exits INTEGER NOT NULL,
                    current_inside INTEGER NOT NULL,
                    male_entries INTEGER NOT NULL DEFAULT 0,
                    female_entries INTEGER NOT NULL DEFAULT 0,
                    unknown_entries INTEGER NOT NULL DEFAULT 0,
                    max_capacity INTEGER NOT NULL,
                    sensor_online INTEGER NOT NULL,
                    updated_at_ms INTEGER NOT NULL,
                    is_synced INTEGER NOT NULL DEFAULT 0
                );

                CREATE TABLE IF NOT EXISTS pending_snapshots (
                    document_id TEXT PRIMARY KEY,
                    camera_id TEXT NOT NULL,
                    created_at_ms INTEGER NOT NULL,
                    payload_json TEXT NOT NULL
                );
                CREATE INDEX IF NOT EXISTS idx_pending_snapshots_camera_time
                    ON pending_snapshots(camera_id, created_at_ms);

                CREATE TABLE IF NOT EXISTS local_settings (
                    camera_id TEXT NOT NULL,
                    setting_key TEXT NOT NULL,
                    value_json TEXT NOT NULL,
                    PRIMARY KEY(camera_id, setting_key)
                );
                """
            )
            existing_columns = {
                row["name"]
                for row in self.connection.execute("PRAGMA table_info(camera_state)")
            }
            missing_gender_columns = [
                column
                for column in ("male_entries", "female_entries", "unknown_entries")
                if column not in existing_columns
            ]
            for column in missing_gender_columns:
                with self.connection:
                    self.connection.execute(
                        f"ALTER TABLE camera_state ADD COLUMN {column} INTEGER NOT NULL DEFAULT 0"
                    )
            if "unknown_entries" in missing_gender_columns:
                # Existing entry totals were not classified; retain them as Unknown.
                with self.connection:
                    self.connection.execute("UPDATE camera_state SET unknown_entries = entries")

    def load_state(self, camera_id: str) -> dict[str, Any] | None:
        row = self.connection.execute(
            "SELECT * FROM camera_state WHERE camera_id = ?", (camera_id,)
        ).fetchone()
        return dict(row) if row else None

    def save_state(
        self,
        camera_id: str,
        *,
        date_key: str,
        entries: int,
        exits: int,
        current_inside: int,
        max_capacity: int,
        sensor_online: bool,
        updated_at_ms: int,
        male_entries: int = 0,
        female_entries: int = 0,
        unknown_entries: int = 0,
        is_synced: bool = False,
    ) -> None:
        with self.connection:
            self.connection.execute(
                """
                INSERT INTO camera_state (
                    camera_id, date_key, entries, exits, current_inside,
                    male_entries, female_entries, unknown_entries,
                    max_capacity, sensor_online, updated_at_ms, is_synced
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                ON CONFLICT(camera_id) DO UPDATE SET
                    date_key=excluded.date_key,
                    entries=excluded.entries,
                    exits=excluded.exits,
                    current_inside=excluded.current_inside,
                    male_entries=excluded.male_entries,
                    female_entries=excluded.female_entries,
                    unknown_entries=excluded.unknown_entries,
                    max_capacity=excluded.max_capacity,
                    sensor_online=excluded.sensor_online,
                    updated_at_ms=excluded.updated_at_ms,
                    is_synced=excluded.is_synced
                """,
                (
                    camera_id,
                    date_key,
                    max(0, int(entries)),
                    max(0, int(exits)),
                    max(0, int(current_inside)),
                    max(0, int(male_entries)),
                    max(0, int(female_entries)),
                    max(0, int(unknown_entries)),
                    max(1, int(max_capacity)),
                    1 if sensor_online else 0,
                    int(updated_at_ms),
                    1 if is_synced else 0,
                ),
            )

    def mark_state_synced(self, camera_id: str, updated_at_ms: int) -> None:
        with self.connection:
            self.connection.execute(
                """UPDATE camera_state SET is_synced = 1
                   WHERE camera_id = ? AND updated_at_ms = ?""",
                (camera_id, int(updated_at_ms)),
            )

    def enqueue_snapshot(
        self, camera_id: str, created_at_ms: int, payload: dict[str, Any]
    ) -> str:
        # The ID is generated once and persisted before attempting a network write.
        # Replaying a pending row therefore overwrites the same Firestore document.
        document_id = f"cv_{camera_id}_{uuid.uuid4().hex}"
        with self.connection:
            self.connection.execute(
                """INSERT INTO pending_snapshots
                   (document_id, camera_id, created_at_ms, payload_json)
                   VALUES (?, ?, ?, ?)""",
                (
                    document_id,
                    camera_id,
                    int(created_at_ms),
                    json.dumps(
                        payload,
                        separators=(",", ":"),
                        ensure_ascii=False,
                        default=self._json_default,
                    ),
                ),
            )
        return document_id

    def pending_snapshots(self, camera_id: str, limit: int = 200) -> list[dict[str, Any]]:
        rows = self.connection.execute(
            """SELECT document_id, created_at_ms, payload_json
               FROM pending_snapshots WHERE camera_id = ?
               ORDER BY created_at_ms ASC LIMIT ?""",
            (camera_id, max(1, min(int(limit), 450))),
        ).fetchall()
        return [
            {
                "document_id": row["document_id"],
                "created_at_ms": row["created_at_ms"],
                "payload": json.loads(row["payload_json"]),
            }
            for row in rows
        ]

    def delete_synced_snapshots(self, document_ids: list[str]) -> None:
        if not document_ids:
            return
        with self.connection:
            self.connection.executemany(
                "DELETE FROM pending_snapshots WHERE document_id = ?",
                [(document_id,) for document_id in document_ids],
            )

    def pending_snapshot_count(self, camera_id: str) -> int:
        row = self.connection.execute(
            "SELECT COUNT(*) AS total FROM pending_snapshots WHERE camera_id = ?",
            (camera_id,),
        ).fetchone()
        return int(row["total"] if row else 0)

    def set_setting(self, camera_id: str, key: str, value: Any) -> None:
        with self.connection:
            self.connection.execute(
                """INSERT INTO local_settings(camera_id, setting_key, value_json)
                   VALUES (?, ?, ?)
                   ON CONFLICT(camera_id, setting_key)
                   DO UPDATE SET value_json=excluded.value_json""",
                (
                    camera_id,
                    key,
                    json.dumps(value, ensure_ascii=False, default=self._json_default),
                ),
            )

    def get_setting(self, camera_id: str, key: str, default: Any = None) -> Any:
        row = self.connection.execute(
            """SELECT value_json FROM local_settings
               WHERE camera_id = ? AND setting_key = ?""",
            (camera_id, key),
        ).fetchone()
        return json.loads(row["value_json"]) if row else default

    def close(self) -> None:
        self.connection.close()
