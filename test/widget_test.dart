import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:smart_customer_flutter/models/admin_user.dart';
import 'package:smart_customer_flutter/models/customer_stats.dart';
import 'package:smart_customer_flutter/models/visitor_command.dart';
import 'package:smart_customer_flutter/screens/account_page.dart';
import 'package:smart_customer_flutter/screens/admin_users_page.dart';

void main() {
  group('AdminUser model', () {
    test('parses account fields and ISO timestamps', () {
      final user = AdminUser.fromMap({
        'uid': 'user-123',
        'email': 'operator@example.com',
        'displayName': 'Operator',
        'disabled': false,
        'role': 'operator',
        'lastSignInTime': '2026-12-19T08:30:00.000Z',
        'creationTime': '2026-11-01T06:00:00.000Z',
      });

      expect(user.uid, 'user-123');
      expect(user.email, 'operator@example.com');
      expect(user.displayName, 'Operator');
      expect(user.disabled, isFalse);
      expect(user.role, 'operator');
      expect(user.lastSignInTime, DateTime.utc(2026, 12, 19, 8, 30));
      expect(user.creationTime, DateTime.utc(2026, 11, 1, 6));
    });

    test('uses safe defaults for incomplete user payloads', () {
      final user = AdminUser.fromMap({'uid': 'user-456'});

      expect(user.email, isEmpty);
      expect(user.displayName, isEmpty);
      expect(user.disabled, isFalse);
      expect(user.role, 'belum_diatur');
      expect(user.lastSignInTime, isNull);
      expect(user.creationTime, isNull);
    });

    test('maps supported roles to Indonesian labels', () {
      expect(AdminUser.roleLabel('admin'), 'Administrator');
      expect(AdminUser.roleLabel('operator'), 'Operator');
      expect(AdminUser.roleLabel('viewer'), 'Pengamat');
      expect(AdminUser.roleLabel('unknown'), 'Belum diatur');
    });
  });

  group('VisitorCommand camera control', () {
    test('cameraEnabled remains unset for existing command documents', () {
      final command = VisitorCommand.fromMap({
        'maxCapacity': 40,
        'alertThreshold': 5,
      });

      expect(command.cameraEnabled, isNull);
    });

    test('reads the persisted crowd-alert preference', () {
      final disabled = VisitorCommand.fromMap({'alertsEnabled': false});
      final enabled = VisitorCommand.fromMap({'alertsEnabled': true});

      expect(disabled.alertsEnabled, isFalse);
      expect(enabled.alertsEnabled, isTrue);
    });

    test('parses a camera OFF command', () {
      final command = VisitorCommand.fromMap({
        'cameraEnabled': false,
      });

      expect(command.cameraEnabled, isFalse);
      expect(command.copyWith(cameraEnabled: true).cameraEnabled, isTrue);
    });
  });

  group('CustomerStats density status', () {
    CustomerStats stats(int visitors, {int capacity = 40}) => CustomerStats(
          currentVisitors: visitors,
          totalEntry: 0,
          totalExit: 0,
          maxCapacity: capacity,
        );

    test('uses the same capacity thresholds as history and analytics', () {
      expect(stats(0).densityStatus, 'SEPI');
      expect(stats(3).densityStatus, 'SEPI');
      expect(stats(4).densityStatus, 'NORMAL');
      expect(stats(19).densityStatus, 'NORMAL');
      expect(stats(20).densityStatus, 'RAMAI');
      expect(stats(31).densityStatus, 'RAMAI');
      expect(stats(32).densityStatus, 'SANGAT RAMAI');
    });

    test('supports different store capacities', () {
      expect(stats(10, capacity: 100).densityStatus, 'NORMAL');
      expect(stats(50, capacity: 100).densityStatus, 'RAMAI');
      expect(stats(80, capacity: 100).densityStatus, 'SANGAT RAMAI');
    });

    test('capacityPercentage dibatasi 0..1', () {
      final over = stats(80);
      expect(over.capacityPercentage, 1.0);
    });
  });

  group('CustomerStats data basi', () {
    final now = DateTime(2026, 10, 14, 10, 0, 0);

    CustomerStats stats({DateTime? updated, bool online = true}) =>
        CustomerStats(
          currentVisitors: 5,
          totalEntry: 10,
          totalExit: 5,
          sensorOnline: online,
          lastUpdated: updated,
        );

    test('tanpa timestamp dianggap basi', () {
      expect(stats().isStale(now), isTrue);
      expect(stats().isSensorActive(now), isFalse);
    });

    test('data baru dianggap aktif', () {
      final s = stats(updated: now.subtract(const Duration(seconds: 30)));
      expect(s.isStale(now), isFalse);
      expect(s.isSensorActive(now), isTrue);
    });

    test('data lebih lama dari batas dianggap basi', () {
      final s = stats(updated: now.subtract(const Duration(minutes: 6)));
      expect(s.isStale(now), isTrue);
      expect(s.isSensorActive(now), isFalse);
    });

    test('sensorOnline=false tetap nonaktif walau data baru', () {
      final s = stats(updated: now, online: false);
      expect(s.isSensorActive(now), isFalse);
    });
  });


  testWidgets('AdminUsersPage menjelaskan alur pengelolaan akun Firebase Spark',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(home: AdminUsersPage()));

    expect(find.text('Panduan Pengguna'), findsOneWidget);
    expect(find.text('Firebase Spark'), findsOneWidget);
    expect(find.text('Buat akun pengguna'), findsOneWidget);
    expect(find.text('Atur role di Firestore'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Hapus akun'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Hapus akun'), findsOneWidget);
  });

  testWidgets('AccountPage menampilkan kontrol notifikasi dan keluar akun',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(home: AccountPage()));

    expect(find.text('Akun'), findsOneWidget);
    expect(find.text('Notifikasi'), findsOneWidget);
    expect(find.text('Keluar Akun'), findsOneWidget);
  });
}
