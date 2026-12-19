"""Pure daily-counter rollover logic, independent of camera state."""

from __future__ import annotations


def roll_daily_counters(
    active_date: str,
    today: str,
    entries: int,
    exits: int,
) -> tuple[str, int, int, bool]:
    """Reset daily entry/exit totals when the local calendar date changes."""
    if today == active_date:
        return active_date, entries, exits, False
    return today, 0, 0, True
