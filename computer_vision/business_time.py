"""Business timezone helpers for Smart Customer daily aggregates."""

from __future__ import annotations

from datetime import datetime, timedelta, timezone
from zoneinfo import ZoneInfo, ZoneInfoNotFoundError


BUSINESS_TIMEZONE_NAME = "Asia/Jakarta"

try:
    BUSINESS_TIMEZONE = ZoneInfo(BUSINESS_TIMEZONE_NAME)
except ZoneInfoNotFoundError:
    # Windows installations may not include the IANA database unless tzdata
    # is installed. Jakarta has no daylight-saving time, so UTC+7 is equivalent.
    BUSINESS_TIMEZONE = timezone(
        timedelta(hours=7),
        name="Asia/Jakarta (UTC+7 fallback)",
    )


def business_date_key(now: datetime | None = None) -> str:
    """Format an aware instant as the YYYY-MM-DD date in Asia/Jakarta."""
    instant = datetime.now(timezone.utc) if now is None else now
    if instant.tzinfo is None or instant.utcoffset() is None:
        raise ValueError("now must be timezone-aware.")
    return instant.astimezone(BUSINESS_TIMEZONE).date().isoformat()
