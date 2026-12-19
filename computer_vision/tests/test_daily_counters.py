import unittest

from computer_vision.daily_counters import roll_daily_counters


class DailyCounterRolloverTests(unittest.TestCase):
    def test_same_day_preserves_totals(self):
        result = roll_daily_counters("2026-12-18", "2026-12-18", 12, 4)
        self.assertEqual(result, ("2026-12-18", 12, 4, False))

    def test_new_day_resets_entry_and_exit_totals(self):
        result = roll_daily_counters("2026-12-18", "2026-12-19", 12, 4)
        self.assertEqual(result, ("2026-12-19", 0, 0, True))

    def test_rollover_does_not_depend_on_camera_availability(self):
        # The service invokes this before checking whether the camera is active.
        result = roll_daily_counters("2026-12-19", "2026-12-20", 23, 11)
        self.assertEqual(result[1:], (0, 0, True))


if __name__ == "__main__":
    unittest.main()
