import unittest
from datetime import datetime, timezone

from computer_vision.business_time import (
    DEFAULT_BUSINESS_TIMEZONE,
    business_date_key,
    business_datetime,
    validate_business_timezone,
)


class BusinessTimeTests(unittest.TestCase):
    def test_default_timezone_is_asia_jakarta(self):
        self.assertEqual(DEFAULT_BUSINESS_TIMEZONE, "Asia/Jakarta")

    def test_utc_instant_uses_jakarta_business_date(self):
        instant = datetime(2026, 12, 18, 18, 0, tzinfo=timezone.utc)
        self.assertEqual(business_date_key(now=instant), "2026-12-19")

    def test_business_datetime_has_jakarta_offset(self):
        instant = datetime(2026, 12, 18, 12, 0, tzinfo=timezone.utc)
        local = business_datetime(now=instant)
        self.assertEqual(local.hour, 19)
        self.assertEqual(local.utcoffset().total_seconds(), 7 * 60 * 60)

    def test_custom_iana_timezone_is_supported(self):
        instant = datetime(2026, 12, 18, 18, 0, tzinfo=timezone.utc)
        self.assertEqual(
            business_date_key("Asia/Makassar", now=instant),
            "2026-12-19",
        )

    def test_unknown_timezone_is_rejected(self):
        with self.assertRaisesRegex(ValueError, "Unknown business timezone"):
            validate_business_timezone("Invalid/Shop")

    def test_naive_datetime_is_rejected(self):
        with self.assertRaisesRegex(ValueError, "timezone-aware"):
            business_date_key(now=datetime(2026, 12, 18, 18, 0))


if __name__ == "__main__":
    unittest.main()
