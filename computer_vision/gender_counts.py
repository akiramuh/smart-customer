"""Consistency helpers for aggregate visitor-category counters."""

from __future__ import annotations


def _as_non_negative_int(value: object) -> int:
    try:
        return max(0, int(value))
    except (TypeError, ValueError, OverflowError):
        return 0


def normalize_gender_entry_counts(
    total_entries: int,
    *,
    male_entries: object | None,
    female_entries: object | None,
    unknown_entries: object | None,
) -> tuple[int, int, int]:
    """Return category counters whose sum always equals the total entry count.

    Missing fields are treated as legacy data and classified as Unknown.
    Incomplete sums are added to Unknown. An over-count is treated conservatively
    as entirely Unknown rather than preserving contradictory category data.
    """
    total = _as_non_negative_int(total_entries)
    values = (male_entries, female_entries, unknown_entries)
    if any(value is None for value in values):
        return 0, 0, total

    male = _as_non_negative_int(male_entries)
    female = _as_non_negative_int(female_entries)
    unknown = _as_non_negative_int(unknown_entries)
    classified_total = male + female + unknown

    if classified_total > total:
        return 0, 0, total

    unknown += total - classified_total
    return male, female, unknown
