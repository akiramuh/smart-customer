import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/customer_stats.dart';

/// Satu titik data bertimestamp untuk grafik tren pengunjung.
class VisitorTrendPoint {
  const VisitorTrendPoint({
    required this.timestamp,
    required this.visitors,
  });

  final DateTime timestamp;
  final double visitors;
}

class RealtimeService {
  RealtimeService({
    FirebaseFirestore? firestore,
  }) : _firestore = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _firestore;

  CollectionReference<Map<String, dynamic>> get _collection =>
      _firestore.collection('visitor_activity');

  static DateTime? _readTime(Object? value) {
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    return null;
  }

  // Mengambil statistik pengunjung terbaru dari Firestore.
  Stream<CustomerStats> watchStats() {
    return _collection
        .orderBy('timestamp', descending: true)
        .limit(1)
        .snapshots(includeMetadataChanges: true)
        .map((snapshot) {
      if (snapshot.docs.isEmpty) {
        return CustomerStats(
          currentVisitors: 0,
          totalEntry: 0,
          totalExit: 0,
          sensorOnline: false,
          fromCache: snapshot.metadata.isFromCache,
        );
      }

      final data = snapshot.docs.first.data();

      int readInt(String field) {
        final value = data[field];
        if (value is num) return value.toInt();
        return 0;
      }

      return CustomerStats(
        currentVisitors: readInt('jumlahDiDalam'),
        totalEntry: readInt('totalMasuk'),
        totalExit: readInt('totalKeluar'),
        maxCapacity: readInt('maxCapacity') > 0
            ? readInt('maxCapacity')
            : 40,
        sensorOnline: data['sensorOnline'] == true,
        lastUpdated: _readTime(data['timestamp']),
        fromCache: snapshot.metadata.isFromCache,
      );
    });
  }

  /// Mengambil hanya dokumen snapshot historis (bukan dokumen current_*).
  ///
  /// Python membuat snapshot berkala. Query ini menghindari titik duplikat
  /// dari heartbeat dokumen current yang diperbarui lebih sering.
  /// Hasil diurutkan dari waktu paling lama ke paling baru untuk sumbu X.
  Stream<List<VisitorTrendPoint>> watchChartValues() {
    return _collection
        .orderBy('timestamp', descending: true)
        .limit(100)
        .snapshots()
        .map((snapshot) {
      final historicalDocs = snapshot.docs
          .where((doc) => doc.data()['isSnapshot'] == true)
          .take(24);

      final points = historicalDocs.map((doc) {
        final data = doc.data();
        final value = data['jumlahDiDalam'];
        final timestamp = _readTime(data['timestamp']);

        if (value is! num ||
            !value.isFinite ||
            value < 0 ||
            timestamp == null) {
          return null;
        }

        return VisitorTrendPoint(
          timestamp: timestamp,
          visitors: value.toDouble(),
        );
      }).whereType<VisitorTrendPoint>().toList();

      points.sort((a, b) => a.timestamp.compareTo(b.timestamp));
      return points;
    });
  }
}
