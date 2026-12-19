import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/customer_stats.dart';

class CustomerChartPoint {
  const CustomerChartPoint({
    required this.timestamp,
    required this.visitors,
  });

  final DateTime? timestamp;
  final double visitors;
}

class RealtimeService {
  RealtimeService({
    FirebaseFirestore? firestore,
  }) : _firestore = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _firestore;

  static const int _chartWindowSize = 60;

  CollectionReference<Map<String, dynamic>> get _collection =>
      _firestore.collection('visitor_activity');

  static const String _currentDocumentId = 'current_minimarket-main';

  static DateTime? _readTime(Object? value) {
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    return null;
  }

  // Read the dedicated mutable current-state document. Do not infer the live
  // state from the newest history snapshot: both can share a timestamp.
  Stream<CustomerStats> watchStats() {
    return _collection
        .doc(_currentDocumentId)
        .snapshots(includeMetadataChanges: true)
        .map((snapshot) {
      final data = snapshot.data();
      if (data == null) {
        return CustomerStats(
          currentVisitors: 0,
          totalEntry: 0,
          totalExit: 0,
          sensorOnline: false,
          fromCache: snapshot.metadata.isFromCache,
        );
      }

      int readInt(String field) {
        final value = data[field];
        if (value is num) return value.toInt();
        return 0;
      }

      return CustomerStats(
        currentVisitors: readInt('jumlahDiDalam'),
        totalEntry: readInt('totalMasuk'),
        totalExit: readInt('totalKeluar'),
        maleEntryCount: readInt('totalMasukLakiLaki'),
        femaleEntryCount: readInt('totalMasukPerempuan'),
        unknownGenderCount: readInt('totalMasukUnknown'),
        genderClassifierEnabled: data['genderClassifierEnabled'] == true,
        maxCapacity: readInt('maxCapacity') > 0
            ? readInt('maxCapacity')
            : 40,
        sensorOnline: data['sensorOnline'] == true,
        lastUpdated: _readTime(data['timestamp']),
        fromCache: snapshot.metadata.isFromCache,
      );
    });
  }

  // Read up to 60 historical snapshots, excluding the mutable current state.
  // Fetch one extra document because the current document may be among the
  // newest records and must not consume one of the chart positions.
  Stream<List<CustomerChartPoint>> watchChartPoints() {
    return _collection
        .orderBy('timestamp', descending: true)
        .limit(_chartWindowSize + 1)
        .snapshots()
        .map((snapshot) {
      final docs = snapshot.docs
          .where((doc) => doc.id != _currentDocumentId)
          .take(_chartWindowSize)
          .toList()
          .reversed;

      return docs.map((doc) {
        final data = doc.data();
        final value = data['jumlahDiDalam'];

        return CustomerChartPoint(
          timestamp: _readTime(data['timestamp']),
          visitors: value is num ? value.toDouble() : 0,
        );
      }).toList();
    });
  }

  // Tetap disediakan agar pemanggil lama yang hanya membutuhkan angka tidak rusak.
  Stream<List<double>> watchChartValues() {
    return watchChartPoints().map(
      (points) => points.map((point) => point.visitors).toList(),
    );
  }
}
