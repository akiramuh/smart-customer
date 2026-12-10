import 'package:cloud_functions/cloud_functions.dart';

class ManagedUser {
  const ManagedUser({
    required this.uid,
    required this.email,
    required this.displayName,
    required this.role,
    required this.disabled,
    this.lastSignInTime,
    this.creationTime,
  });

  final String uid;
  final String email;
  final String displayName;
  final String role;
  final bool disabled;
  final DateTime? lastSignInTime;
  final DateTime? creationTime;

  factory ManagedUser.fromMap(Map<String, dynamic> data) {
    DateTime? parseDate(Object? value) {
      if (value is String && value.isNotEmpty) return DateTime.tryParse(value);
      return null;
    }

    return ManagedUser(
      uid: data['uid']?.toString() ?? '',
      email: data['email']?.toString() ?? '',
      displayName: data['displayName']?.toString() ?? '',
      role: data['role']?.toString() ?? 'belum_diatur',
      disabled: data['disabled'] == true,
      lastSignInTime: parseDate(data['lastSignInTime']),
      creationTime: parseDate(data['creationTime']),
    );
  }
}

class AdminUserService {
  AdminUserService({FirebaseFunctions? functions})
      : _functions = functions ??
            FirebaseFunctions.instanceFor(region: 'asia-southeast2');

  final FirebaseFunctions _functions;

  HttpsCallable get _callable => _functions.httpsCallable('manageUsers');

  Future<List<ManagedUser>> listUsers() async {
    final result = await _callable.call(<String, dynamic>{'action': 'list'});
    final data = Map<String, dynamic>.from(result.data as Map);
    final rawUsers = data['users'];
    if (rawUsers is! List) {
      throw StateError('Respons daftar pengguna tidak valid.');
    }
    return rawUsers
        .whereType<Map>()
        .map((item) => ManagedUser.fromMap(Map<String, dynamic>.from(item)))
        .toList(growable: false);
  }

  Future<void> createUser({
    required String email,
    required String displayName,
    required String password,
    required String role,
  }) async {
    await _callable.call(<String, dynamic>{
      'action': 'create',
      'email': email,
      'displayName': displayName,
      'password': password,
      'role': role,
    });
  }

  Future<void> updateUser({
    required String uid,
    required String email,
    required String displayName,
    required String role,
  }) async {
    await _callable.call(<String, dynamic>{
      'action': 'update',
      'uid': uid,
      'email': email,
      'displayName': displayName,
      'role': role,
    });
  }

  Future<void> setDisabled({
    required String uid,
    required bool disabled,
  }) async {
    await _callable.call('manageUsers', <String, dynamic>{
      'action': 'setDisabled',
      'uid': uid,
      'disabled': disabled,
    });
  }

  Future<void> deleteUser(String uid) async {
    await _callable.call(<String, dynamic>{
      'action': 'delete',
      'uid': uid,
    });
  }
}
