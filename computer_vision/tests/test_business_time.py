import unittest
from datetime import datetime, timedelta, timezone

from computer_vision.business_time import business_date_key


class BusinessDateKeyTests(unittest.TestCase):
    def test_uses_jakarta_date_before_utc_day_rollover(self):
        instant = datetime(2026, 12, 19, 16, 59, 59, tzinfo=timezone.utc)
        self.assertEqual(business_date_key(instant), "2026-12-19")

    def test_rolls_over_at_midnight_jakarta_not_midnight_utc(self):
        instant = datetime(2026, 12, 19, 17, 0, 0, tzinfo=timezone.utc)
        self.assertEqual(business_date_key(instant), "2026-12-20")

    def test_accepts_an_instant_with_another_timezone(self):
        utc_plus_two = timezone(timedelta(hours=2))
        instant = datetime(2026, 12, 19, 18, 0, 0, tzinfo=utc_plus_two)
        self.assertEqual(business_date_key(instant), "2026-12-20")

    def test_rejects_naive_datetime(self):
        with self.assertRaisesRegex(ValueError, "timezone-aware"):
            business_date_key(datetime(2026, 12, 19, 17, 0, 0))


if __name__ == "__main__":
    unittest.main()
