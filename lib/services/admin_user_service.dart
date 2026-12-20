import 'package:cloud_functions/cloud_functions.dart';

import '../models/admin_user.dart';

class AdminUserPage {
  const AdminUserPage({
    required this.users,
    required this.nextPageToken,
  });

  final List<AdminUser> users;
  final String? nextPageToken;

  bool get hasMore => nextPageToken != null && nextPageToken!.isNotEmpty;
}

class AdminUserService {
  AdminUserService({FirebaseFunctions? functions})
      : _callable = (functions ??
                FirebaseFunctions.instanceFor(region: 'asia-southeast2'))
            .httpsCallable(
              'manageUsers',
              options: HttpsCallableOptions(
                timeout: const Duration(seconds: 30),
              ),
            );

  final HttpsCallable _callable;

  Future<Map<String, dynamic>> _invoke(Map<String, Object?> payload) async {
    final response = await _callable.call<Map<String, dynamic>>(payload);
    final data = response.data;
    if (data is! Map<String, dynamic>) {
      throw const FormatException('Respons pengelolaan akun tidak valid.');
    }
    return data;
  }

  Future<AdminUserPage> listUsers({String? pageToken}) async {
    final payload = <String, Object?>{'action': 'list'};
    if (pageToken != null && pageToken.isNotEmpty) {
      payload['pageToken'] = pageToken;
    }

    final data = await _invoke(payload);
    final rawUsers = data['users'];
    if (rawUsers is! List) {
      throw const FormatException('Daftar pengguna tidak tersedia.');
    }

    final users = rawUsers
        .whereType<Map>()
        .map(
          (entry) => AdminUser.fromMap(
            Map<String, dynamic>.from(entry),
          ),
        )
        .toList(growable: false);

    return AdminUserPage(
      users: users,
      nextPageToken: data['nextPageToken'] is String
          ? data['nextPageToken'] as String
          : null,
    );
  }

  Future<void> createUser({
    required String email,
    required String password,
    required String role,
    String? displayName,
  }) async {
    await _invoke({
      'action': 'create',
      'email': email.trim(),
      'password': password,
      'displayName': displayName?.trim() ?? '',
      'role': role,
    });
  }

  Future<void> updateUser({
    required String uid,
    String? email,
    String? displayName,
    String? role,
  }) async {
    final payload = <String, Object?>{
      'action': 'update',
      'uid': uid,
    };
    if (email != null) payload['email'] = email.trim();
    if (displayName != null) payload['displayName'] = displayName.trim();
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
