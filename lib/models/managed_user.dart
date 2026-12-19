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
    String readString(String key) {
      final value = data[key];
      return value is String ? value : '';
    }

    DateTime? readDate(String key) {
      final value = data[key];
      if (value is! String || value.isEmpty) return null;
      return DateTime.tryParse(value);
    }

    final roleValue = readString('role');
    return ManagedUser(
      uid: readString('uid'),
      email: readString('email'),
      displayName: readString('displayName'),
      role: roleValue.isEmpty ? 'belum_diatur' : roleValue,
      disabled: data['disabled'] == true,
      lastSignInTime: readDate('lastSignInTime'),
      creationTime: readDate('creationTime'),
    );
  }
}
