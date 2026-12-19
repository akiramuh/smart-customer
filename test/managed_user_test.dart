import 'package:flutter_test/flutter_test.dart';

import 'package:smart_customer_flutter/models/managed_user.dart';

void main() {
  group('ManagedUser', () {
    test('parses a complete user payload', () {
      final user = ManagedUser.fromMap({
        'uid': 'uid-123',
        'email': 'operator@example.com',
        'displayName': 'Operator Toko',
        'role': 'operator',
        'disabled': false,
        'lastSignInTime': '2026-12-19T08:00:00.000Z',
        'creationTime': '2026-12-01T08:00:00.000Z',
      });

      expect(user.uid, 'uid-123');
      expect(user.email, 'operator@example.com');
      expect(user.displayName, 'Operator Toko');
      expect(user.role, 'operator');
      expect(user.disabled, isFalse);
      expect(user.lastSignInTime, isNotNull);
      expect(user.creationTime, isNotNull);
    });

    test('uses safe defaults for incomplete user data', () {
      final user = ManagedUser.fromMap({
        'uid': 'uid-456',
        'disabled': true,
      });

      expect(user.email, isEmpty);
      expect(user.displayName, isEmpty);
      expect(user.role, 'belum_diatur');
      expect(user.disabled, isTrue);
      expect(user.lastSignInTime, isNull);
    });

    test('invalid timestamps resolve to null', () {
      final user = ManagedUser.fromMap({
        'uid': 'uid-789',
        'lastSignInTime': 'not-a-date',
      });

      expect(user.lastSignInTime, isNull);
    });
  });
}
