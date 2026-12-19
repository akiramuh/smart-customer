"""Explicit business timezone helpers for Smart Customer."""

from __future__ import annotations

from datetime import datetime, timezone
from zoneinfo import ZoneInfo, ZoneInfoNotFoundError

DEFAULT_BUSINESS_TIMEZONE = "Asia/Jakarta"


def validate_business_timezone(timezone_name: str) -> ZoneInfo:
    """Return an IANA timezone or raise an actionable configuration error."""
    try:
        return ZoneInfo(timezone_name)
    except (ZoneInfoNotFoundError, ValueError) as exc:
        raise ValueError(
            f"Unknown business timezone {timezone_name!r}. "
            "Use an IANA timezone such as 'Asia/Jakarta'."
        ) from exc


def business_datetime(
    timezone_name: str = DEFAULT_BUSINESS_TIMEZONE,
    *,
    now: datetime | None = None,
) -> datetime:
    """Convert an aware instant to the configured business timezone."""
    zone = validate_business_timezone(timezone_name)
    instant = now or datetime.now(timezone.utc)
    if instant.tzinfo is None or instant.utcoffset() is None:
        raise ValueError("now must be timezone-aware.")
    return instant.astimezone(zone)


def business_date_key(
    timezone_name: str = DEFAULT_BUSINESS_TIMEZONE,
    *,
    now: datetime | None = None,
) -> str:
    """Return YYYY-MM-DD in the configured business timezone."""
    return business_datetime(timezone_name, now=now).date().isoformat()
