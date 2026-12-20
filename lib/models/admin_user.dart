class AdminUser {
  const AdminUser({
    required this.uid,
    required this.email,
    required this.displayName,
    required this.disabled,
    required this.role,
    this.lastSignInTime,
    this.creationTime,
  });

  final String uid;
  final String email;
  final String displayName;
  final bool disabled;
  final String role;
  final DateTime? lastSignInTime;
  final DateTime? creationTime;

  factory AdminUser.fromMap(Map<String, dynamic> data) {
    DateTime? readDate(Object? value) {
      if (value is DateTime) return value;
      if (value is String) return DateTime.tryParse(value);
      return null;
    }

    return AdminUser(
      uid: data['uid'] is String ? data['uid'] as String : '',
      email: data['email'] is String ? data['email'] as String : '',
      displayName: data['displayName'] is String
          ? data['displayName'] as String
          : '',
      disabled: data['disabled'] == true,
      role: data['role'] is String ? data['role'] as String : 'belum_diatur',
      lastSignInTime: readDate(data['lastSignInTime']),
      creationTime: readDate(data['creationTime']),
    );
  }

  String get title => displayName.trim().isNotEmpty ? displayName : email;

  String get initials {
    final source = title.trim();
    if (source.isEmpty) return '?';
    final parts = source.split(RegExp(r'\s+'));
    if (parts.length == 1) return parts.first.characters.first.toUpperCase();
    return '${parts.first.characters.first}${parts.last.characters.first}'
        .toUpperCase();
  }

  static String roleLabel(String role) {
    switch (role) {
      case 'admin':
        return 'Administrator';
      case 'operator':
        return 'Operator';
      case 'viewer':
        return 'Pengamat';
      default:
        return 'Belum diatur';
    }
  }
}
