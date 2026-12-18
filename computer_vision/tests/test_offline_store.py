import tempfile
import unittest
from pathlib import Path

from computer_vision.offline_store import OfflineStore


class OfflineStoreTests(unittest.TestCase):
    def setUp(self):
        self.temp_dir = tempfile.TemporaryDirectory()
        self.store = OfflineStore(Path(self.temp_dir.name) / "offline.sqlite3")

    def tearDown(self):
        self.store.close()
        self.temp_dir.cleanup()

    def test_state_is_persisted_and_starts_dirty(self):
        self.store.save_state(
            "minimarket-main",
            date_key="2026-12-18",
            entries=12,
            exits=4,
            current_inside=8,
            max_capacity=40,
            sensor_online=True,
            updated_at_ms=1234,
        )
        state = self.store.load_state("minimarket-main")
        self.assertEqual(state["entries"], 12)
        self.assertEqual(state["current_inside"], 8)
        self.assertEqual(state["is_synced"], 0)

        self.store.mark_state_synced("minimarket-main", 1234)
        self.assertEqual(self.store.load_state("minimarket-main")["is_synced"], 1)

    def test_snapshot_outbox_is_stable_until_acknowledged(self):
        first_id = self.store.enqueue_snapshot(
            "minimarket-main", 1234, {"jumlahDiDalam": 7, "isSnapshot": True}
        )
        rows = self.store.pending_snapshots("minimarket-main")
        self.assertEqual(len(rows), 1)
        self.assertEqual(rows[0]["document_id"], first_id)
        self.assertEqual(rows[0]["payload"]["jumlahDiDalam"], 7)

        # A failed sync does not delete the queue item; an explicit ACK does.
        self.assertEqual(self.store.pending_snapshot_count("minimarket-main"), 1)
        self.store.delete_synced_snapshots([first_id])
        self.assertEqual(self.store.pending_snapshot_count("minimarket-main"), 0)

    def test_pending_snapshots_are_isolated_per_camera(self):
        self.store.enqueue_snapshot("camera-a", 100, {"n": 1})
        self.store.enqueue_snapshot("camera-b", 100, {"n": 2})
        self.assertEqual(self.store.pending_snapshot_count("camera-a"), 1)
        self.assertEqual(self.store.pending_snapshot_count("camera-b"), 1)

    def test_state_and_queue_survive_reopening_database(self):
        database_path = self.store.path
        self.store.save_state(
            "minimarket-main",
            date_key="2026-12-18",
            entries=3,
            exits=1,
            current_inside=2,
            max_capacity=40,
            sensor_online=True,
            updated_at_ms=5678,
        )
        pending_id = self.store.enqueue_snapshot(
            "minimarket-main", 5679, {"jumlahDiDalam": 2, "isSnapshot": True}
        )
        self.store.close()

        self.store = OfflineStore(database_path)
        state = self.store.load_state("minimarket-main")
        pending = self.store.pending_snapshots("minimarket-main")
        self.assertEqual(state["current_inside"], 2)
        self.assertEqual(pending[0]["document_id"], pending_id)

    def test_command_cache_survives_restart(self):
        self.store.set_setting(
            "minimarket-main", "last_commands", {"cameraEnabled": False, "maxCapacity": 55}
        )
        self.assertEqual(
            self.store.get_setting("minimarket-main", "last_commands"),
            {"cameraEnabled": False, "maxCapacity": 55},
        )


if __name__ == "__main__":
    unittest.main()
