import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/visitor_command.dart';

class CommandService {
  CommandService({FirebaseFirestore? firestore})
      : _firestore = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _firestore;

  static const String defaultCameraId = 'minimarket-main';

  CollectionReference<Map<String, dynamic>> get _collection =>
      _firestore.collection('visitor_commands');

  DocumentReference<Map<String, dynamic>> _doc(String cameraId) =>
      _collection.doc(cameraId);

  Future<VisitorCommand?> fetchCommand(String cameraId) async {
    final snapshot = await _doc(cameraId).get();
    final data = snapshot.data();
    if (data == null) return null;
    return VisitorCommand.fromMap(data);
  }

  Stream<VisitorCommand?> watchCommand(String cameraId) {
    return _doc(cameraId).snapshots().map((snapshot) {
      final data = snapshot.data();
      if (data == null) return null;
      return VisitorCommand.fromMap(data);
    });
  }

  Future<void> setMaxCapacity(String cameraId, int maxCapacity) async {
    await _doc(cameraId).set({
      'maxCapacity': maxCapacity,
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  Future<void> setAlertThreshold(String cameraId, int threshold) async {
    await _doc(cameraId).set({
      'alertThreshold': threshold,
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  /// Mengatur apakah proses Python boleh mengirim peringatan keramaian via FCM.
  Future<void> setAlertsEnabled(String cameraId, bool enabled) async {
    await _doc(cameraId).set({
      'alertsEnabled': enabled,
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  Future<void> setCameraEnabled(String cameraId, bool enabled) async {
    await _doc(cameraId).set({
      'cameraEnabled': enabled,
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  /// Meminta proses Computer Vision mereset seluruh penghitung pengunjung.
  Future<void> requestStatisticsReset(String cameraId) async {
    final requestedAt = DateTime.now();
    await _doc(cameraId).set({
      'resetStatisticsAt': requestedAt.millisecondsSinceEpoch,
      'resetStatisticsRequestId': requestedAt.microsecondsSinceEpoch.toString(),
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  /// Kompatibilitas untuk pemanggil lama yang hanya mereset okupansi.
  Future<void> requestOccupancyReset(String cameraId) async {
    await _doc(cameraId).set({
      'resetOccupancyAt': DateTime.now().millisecondsSinceEpoch,
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }
}
