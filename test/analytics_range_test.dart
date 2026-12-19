import 'package:flutter_test/flutter_test.dart';

import 'package:smart_customer_flutter/utils/analytics_range.dart';

void main() {
  group('Analytics date range limits', () {
    final start = DateTime(2026, 12, 1);

    test('accepts a seven-day range', () {
      expect(
        isValidAnalyticsRange(
          startAt: start,
          endBefore: start.add(const Duration(days: 7)),
        ),
        isTrue,
      );
    });

    test('accepts the maximum 31-day range', () {
      expect(
        isValidAnalyticsRange(
          startAt: start,
          endBefore: start.add(const Duration(days: 31)),
        ),
        isTrue,
      );
    });

    test('rejects ranges longer than 31 days', () {
      expect(
        isValidAnalyticsRange(
          startAt: start,
          endBefore: start.add(const Duration(days: 32)),
        ),
        isFalse,
      );
      expect(
        () => validateAnalyticsRange(
          startAt: start,
          endBefore: start.add(const Duration(days: 32)),
        ),
        throwsArgumentError,
      );
    });

    test('rejects zero or reversed ranges', () {
      expect(
        isValidAnalyticsRange(startAt: start, endBefore: start),
        isFalse,
      );
      expect(
        isValidAnalyticsRange(
          startAt: start,
          endBefore: start.subtract(const Duration(days: 1)),
        ),
        isFalse,
      );
    });
  });
}
