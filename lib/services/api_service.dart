import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/customer_event.dart';
import '../models/customer_stats.dart';

/// Reads historical visitor snapshots produced by the Python CV process.
///
/// Current operational state is stored at `visitor_activity/current_<cameraId>`;
/// this service excludes those live-state documents and reads snapshot documents
/// from the same collection. Legacy activity documents without `isSnapshot`
/// are accepted for backwards compatibility.
class ApiService {
  ApiService({FirebaseFirestore? firestore})
      : _firestore = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _firestore;

  CollectionReference<Map<String, dynamic>> get _collection =>
      _firestore.collection('visitor_activity');

  /// When no date range is supplied, keep legacy callers bounded to 500.
  /// Date-bounded Analytics queries are capped at [maxAnalyticsRecords] plus
  /// one detection document so oversized ranges fail visibly instead of
  /// keeping an unbounded Firestore listener.
  static const int _maxRecords = 500;

  /// Maximum number of historical documents read for a single Analytics query.
  ///
  /// The query requests one extra document to detect overflow. When the cap is
  /// exceeded, the stream emits [AnalyticsRangeLimitException] instead of
  /// returning incomplete metrics or an incomplete CSV export.
  static const int maxAnalyticsRecords = 10000;

  Stream<List<_HistoryRecord>> _watchRecords({
    DateTime? startAt,
    DateTime? endBefore,
  }) {
    Query<Map<String, dynamic>> query =
        _collection.orderBy('timestamp', descending: true);

    if (startAt != null) {
      query = query.where(
        'timestamp',
        isGreaterThanOrEqualTo: Timestamp.fromDate(startAt),
      );
    }
    if (endBefore != null) {
      query = query.where(
        'timestamp',
        isLessThan: Timestamp.fromDate(endBefore),
      );
    }
    if (startAt == null && endBefore == null) {
      query = query.limit(_maxRecords);
    } else {
      query = query.limit(maxAnalyticsRecords + 1);
    }

    return query.snapshots().map((snapshot) {
      if ((startAt != null || endBefore != null) &&
          snapshot.docs.length > maxAnalyticsRecords) {
        throw AnalyticsRangeLimitException(maxAnalyticsRecords);
      }

      final records = <_HistoryRecord>[];

      for (final doc in snapshot.docs) {
        // The mutable current document is used by the live dashboard, not history.
        if (doc.id.startsWith('current_')) continue;

        final data = doc.data();
        // New snapshots explicitly set isSnapshot=true. Accept old documents
        // without this field so existing history is not silently discarded.
        if (data['isSnapshot'] == false) continue;

        final timestamp = _readTime(data['timestamp']);
        if (timestamp == null) continue;

        final visitors =
            _readInt(data['jumlahDiDalam']).clamp(0, 1000000).toInt();
        final capacity = _readInt(data['maxCapacity']);
        final safeCapacity = capacity > 0 ? capacity : 40;

        records.add(
          _HistoryRecord(
            timestamp: timestamp.toLocal(),
            customersInside: visitors,
            maxCapacity: safeCapacity,
            densityStatus:
                CustomerStats.densityStatusFor(visitors, safeCapacity),
          ),
        );
      }

      records.sort((a, b) => b.timestamp.compareTo(a.timestamp));
      return records;
    });
  }

  /// Loads one bounded page of history. The cursor is the last document
  /// consumed, so live-state documents can be skipped without losing records.
  Future<CustomerHistoryPage> fetchHistoryPage({
    DocumentSnapshot<Map<String, dynamic>>? startAfter,
    int pageSize = 10,
    DateTime? startAt,
    DateTime? endBefore,
  }) async {
    if (pageSize < 1 || pageSize > 20) {
      throw ArgumentError.value(pageSize, 'pageSize', 'Must be between 1 and 20.');
    }

    Query<Map<String, dynamic>> buildRangeQuery() {
      var rangeQuery = _collection.orderBy('timestamp', descending: true);
      if (startAt != null) {
        rangeQuery = rangeQuery.where(
          'timestamp',
          isGreaterThanOrEqualTo: Timestamp.fromDate(startAt),
        );
      }
      if (endBefore != null) {
        rangeQuery = rangeQuery.where(
          'timestamp',
          isLessThan: Timestamp.fromDate(endBefore),
        );
      }
      return rangeQuery;
    }

    Query<Map<String, dynamic>> query = buildRangeQuery();
    query = query.limit(pageSize + 1);
    if (startAfter != null) {
      query = query.startAfterDocument(startAfter);
    }

    final events = <CustomerEvent>[];
    DocumentSnapshot<Map<String, dynamic>>? lastScanned;
    var hasMoreInBatch = false;

    while (events.length < pageSize) {
      final snapshot = await query.get();
      if (snapshot.docs.isEmpty) break;

      for (var index = 0; index < snapshot.docs.length; index++) {
        final doc = snapshot.docs[index];
        lastScanned = doc;
        final event = _historyEventFromDocument(doc);
        if (event != null) events.add(event);

        if (events.length == pageSize) {
          hasMoreInBatch = index < snapshot.docs.length - 1;
          break;
        }
      }

      if (events.length == pageSize || snapshot.docs.length < pageSize + 1) {
        break;
      }

      query = buildRangeQuery()
          .startAfterDocument(lastScanned!)
          .limit(pageSize + 1);
    }

    var hasMore = hasMoreInBatch;
    if (!hasMore && lastScanned != null) {
      final next = await buildRangeQuery()
          .startAfterDocument(lastScanned)
          .limit(1)
          .get();
      hasMore = next.docs.isNotEmpty;
    }

    return CustomerHistoryPage(
      records: events,
      nextCursor: lastScanned,
      hasMore: hasMore,
    );
  }

  CustomerEvent? _historyEventFromDocument(
    QueryDocumentSnapshot<Map<String, dynamic>> doc,
  ) {
    if (doc.id.startsWith('current_')) return null;

    final data = doc.data();
    if (data['isSnapshot'] == false) return null;

    final timestamp = _readTime(data['timestamp']);
    if (timestamp == null) return null;

    final visitors = _readInt(data['jumlahDiDalam']).clamp(0, 1000000).toInt();
    final capacity = _readInt(data['maxCapacity']);
    final safeCapacity = capacity > 0 ? capacity : 40;

    return CustomerEvent(
      time: _formatHistoryTime(timestamp.toLocal()),
      customersInside: visitors,
      densityStatus: CustomerStats.densityStatusFor(visitors, safeCapacity),
      timestamp: timestamp.toLocal(),
      maxCapacity: safeCapacity,
    );
  }

  /// A reactive list of real historical readings.
  ///
  /// Pass a start and exclusive end timestamp for date-bounded analytics.
  /// Without a range, legacy callers receive the newest 500 records.
  Stream<List<CustomerEvent>> watchHistory({
    DateTime? startAt,
    DateTime? endBefore,
  }) {
    return _watchRecords(startAt: startAt, endBefore: endBefore).map((records) {
      return records
          .map(
            (record) => CustomerEvent(
              time: _formatHistoryTime(record.timestamp),
              customersInside: record.customersInside,
              densityStatus: record.densityStatus,
              timestamp: record.timestamp,
              maxCapacity: record.maxCapacity,
            ),
          )
          .toList(growable: false);
    });
  }

  /// A reactive summary computed from the same historical readings.
  Stream<AnalyticsSummary> watchAnalyticsSummary({
    DateTime? startAt,
    DateTime? endBefore,
  }) {
    return _watchRecords(startAt: startAt, endBefore: endBefore).map(_summarize);
  }

  // Kept as Future methods for compatibility with any existing callers.
  Future<List<CustomerEvent>> fetchHistory() => watchHistory().first;

  Future<AnalyticsSummary> fetchAnalyticsSummary() =>
      watchAnalyticsSummary().first;

  static DateTime? _readTime(Object? value) {
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    return null;
  }

  static int _readInt(Object? value) {
    if (value is num && value.isFinite) return value.toInt();
    return 0;
  }

  static String _formatHistoryTime(DateTime timestamp) {
    String two(int value) => value.toString().padLeft(2, '0');
    final now = DateTime.now();
    final time = '${two(timestamp.hour)}:${two(timestamp.minute)}';
    if (timestamp.year == now.year &&
        timestamp.month == now.month &&
        timestamp.day == now.day) {
      return time;
    }
    return '${two(timestamp.day)}/${two(timestamp.month)} $time';
  }

  static AnalyticsSummary _summarize(List<_HistoryRecord> records) {
    if (records.isEmpty) {
      return const AnalyticsSummary(
        averageVisitors: 'Belum ada data',
        busiestHour: 'Belum ada data',
        highestDensity: 'Belum ada data',
        lowestDensity: 'Belum ada data',
      );
    }

    final total = records.fold<int>(
      0,
      (runningTotal, record) => runningTotal + record.customersInside,
    );
    final average = (total / records.length).round();
    final highest = records
        .map((record) => record.customersInside)
        .reduce((a, b) => a > b ? a : b);
    final lowest = records
        .map((record) => record.customersInside)
        .reduce((a, b) => a < b ? a : b);

    // Determine the busiest hour by average occupancy for each hour-of-day,
    // rather than selecting the hour of a single possibly noisy sample.
    final valuesByHour = <int, List<int>>{};
    for (final record in records) {
      valuesByHour.putIfAbsent(record.timestamp.hour, () => <int>[]).add(
            record.customersInside,
          );
    }

    var busiestHour = valuesByHour.keys.first;
    var busiestAverage = -1.0;
    for (final entry in valuesByHour.entries) {
      final hourAverage =
          entry.value.reduce((a, b) => a + b) / entry.value.length;
      if (hourAverage > busiestAverage) {
        busiestAverage = hourAverage;
        busiestHour = entry.key;
      }
    }

    String two(int value) => value.toString().padLeft(2, '0');
    final nextHour = (busiestHour + 1) % 24;

    return AnalyticsSummary(
      averageVisitors: '$average orang',
      busiestHour: '${two(busiestHour)}:00 - ${two(nextHour)}:00',
      highestDensity: '$highest orang',
      lowestDensity: '$lowest orang',
    );
  }
}

class _HistoryRecord {
  const _HistoryRecord({
    required this.timestamp,
    required this.customersInside,
    required this.maxCapacity,
    required this.densityStatus,
  });

  final DateTime timestamp;
  final int customersInside;
  final int maxCapacity;
  final String densityStatus;
}

/// Thrown when an Analytics date range contains more documents than allowed.
///
/// The caller must ask the user to narrow the date range. Partial aggregates
/// must not be presented as though they cover the complete selected period.
class AnalyticsRangeLimitException implements Exception {
  const AnalyticsRangeLimitException(this.maxRecords);

  final int maxRecords;

  @override
  String toString() =>
      'Analytics range exceeds the limit of $maxRecords documents.';
}

/// A single page of history records plus the Firestore cursor for the next page.
class CustomerHistoryPage {
  const CustomerHistoryPage({
    required this.records,
    required this.nextCursor,
    required this.hasMore,
  });

  final List<CustomerEvent> records;
  final DocumentSnapshot<Map<String, dynamic>>? nextCursor;
  final bool hasMore;
}
