/// Bounds a date-range analytics query to avoid loading years of raw snapshots.
const int maximumAnalyticsRangeDays = 31;

/// Returns whether an exclusive-end query range is positive and at most 31 days.
bool isValidAnalyticsRange({
  required DateTime startAt,
  required DateTime endBefore,
}) {
  final duration = endBefore.difference(startAt);
  return duration > Duration.zero &&
      duration <= const Duration(days: maximumAnalyticsRangeDays);
}

/// Reject invalid or overly broad analytics date ranges.
void validateAnalyticsRange({
  required DateTime startAt,
  required DateTime endBefore,
}) {
  if (!isValidAnalyticsRange(startAt: startAt, endBefore: endBefore)) {
    throw ArgumentError(
      'Analytics range must be greater than zero and no longer than '
      '$maximumAnalyticsRangeDays days.',
    );
  }
}
