import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

class ActivityLogEntry {
  const ActivityLogEntry({
    required this.id,
    required this.action,
    required this.description,
    required this.actorUid,
    required this.actorEmail,
    required this.createdAt,
    this.metadata = const {},
  });

  final String id;
  final String action;
  final String description;
  final String actorUid;
  final String actorEmail;
  final DateTime? createdAt;
  final Map<String, dynamic> metadata;

  factory ActivityLogEntry.fromDocument(
    QueryDocumentSnapshot<Map<String, dynamic>> document,
  ) {
    final data = document.data();
    final rawTime = data['createdAt'];
    DateTime? createdAt;
    if (rawTime is Timestamp) createdAt = rawTime.toDate();
    if (rawTime is DateTime) createdAt = rawTime;

    return ActivityLogEntry(
      id: document.id,
      action: data['action'] is String ? data['action'] as String : 'activity',
      description: data['description'] is String
          ? data['description'] as String
          : 'Aktivitas sistem',
      actorUid: data['actorUid'] is String ? data['actorUid'] as String : '',
      actorEmail: data['actorEmail'] is String
          ? data['actorEmail'] as String
          : 'Pengguna',
      createdAt: createdAt,
      metadata: data['metadata'] is Map
          ? Map<String, dynamic>.from(data['metadata'] as Map)
          : const {},
    );
  }
}

class ActivityLogService {
  ActivityLogService({FirebaseFirestore? firestore})
      : _firestore = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _firestore;

  CollectionReference<Map<String, dynamic>> get _collection =>
      _firestore.collection('activity_logs');

  Future<void> log({
    required String action,
    required String description,
    Map<String, dynamic> metadata = const {},
  }) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;

    await _collection.add({
      'actorUid': user.uid,
      'actorEmail': user.email ?? '',
      'action': action,
      'description': description,
      'metadata': metadata,
      'createdAt': FieldValue.serverTimestamp(),
    });
  }

  Stream<List<ActivityLogEntry>> watchLatest({int limit = 200}) {
    return _collection
        .orderBy('createdAt', descending: true)
        .limit(limit)
        .snapshots()
        .map((snapshot) => snapshot.docs
            .map(ActivityLogEntry.fromDocument)
            .toList(growable: false));
  }
}
