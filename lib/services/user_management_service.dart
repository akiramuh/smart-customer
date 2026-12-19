import 'package:cloud_functions/cloud_functions.dart';

import '../models/managed_user.dart';

class ManagedUserList {
  const ManagedUserList({
    required this.users,
    required this.truncated,
  });

  final List<ManagedUser> users;
  final bool truncated;
}

/// Calls the administrator-only manageUsers callable in asia-southeast2.
class UserManagementService {
  UserManagementService({FirebaseFunctions? functions})
      : _functions = functions ??
            FirebaseFunctions.instanceFor(region: 'asia-southeast2');

  final FirebaseFunctions _functions;

  HttpsCallable get _callable => _functions.httpsCallable('manageUsers');

  Future<Map<String, dynamic>> _invoke(
    Map<String, dynamic> payload,
  ) async {
    final result = await _callable.call<dynamic>(payload);
    final data = result.data;
    if (data is Map) {
      return Map<String, dynamic>.from(data);
    }
    throw const FormatException(
      'Respons Cloud Functions tidak memiliki format yang benar.',
    );
  }

  Future<ManagedUserList> listUsers() async {
    final data = await _invoke({'action': 'list'});
    final rawUsers = data['users'];
    if (rawUsers is! List) {
      throw const FormatException('Respons daftar pengguna tidak valid.');
    }

    final users = rawUsers
        .whereType<Map>()
        .map(
          (item) => ManagedUser.fromMap(
            Map<String, dynamic>.from(item),
          ),
        )
        .where((user) => user.uid.isNotEmpty)
        .toList(growable: false);

    return ManagedUserList(
      users: users,
      truncated: data['truncated'] == true,
    );
  }

  Future<void> createUser({
    required String email,
    required String password,
    required String displayName,
    required String role,
  }) async {
    await _invoke({
      'action': 'create',
      'email': email.trim(),
      'password': password,
      'displayName': displayName.trim(),
      'role': role,
    });
  }

  Future<void> updateUser({
    required String uid,
    String? email,
    String? displayName,
    String? role,
  }) async {
    final payload = <String, dynamic>{
      'action': 'update',
      'uid': uid,
    };
    if (email != null) payload['email'] = email.trim();
    if (displayName != null) {
      payload['displayName'] = displayName.trim();
    }
    if (role != null) payload['role'] = role;
    await _invoke(payload);
  }

  Future<void> setDisabled({
    required String uid,
    required bool disabled,
  }) async {
    await _invoke({
      'action': 'setDisabled',
      'uid': uid,
      'disabled': disabled,
    });
  }

  Future<void> deleteUser(String uid) async {
    await _invoke({
      'action': 'delete',
      'uid': uid,
    });
  }
}
