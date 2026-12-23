"""Daily occupancy calculations for Smart Customer."""

from __future__ import annotations


def estimate_current_occupancy(entries: int, exits: int) -> int:
    """Estimate people inside from today's confirmed movements.

    The store's daily counting baseline is empty. Occupancy is therefore the
    non-negative difference between today's entries and exits.
    """
    return max(0, int(entries) - int(exits))
