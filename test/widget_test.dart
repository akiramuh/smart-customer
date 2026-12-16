import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:smart_customer_flutter/models/customer_stats.dart';
import 'package:smart_customer_flutter/models/visitor_command.dart';
import 'package:smart_customer_flutter/screens/account_page.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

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

  group('CustomerStats', () {
    test('densityStatus sesuai jumlah pengunjung', () {
      CustomerStats s(int n) =>
          CustomerStats(currentVisitors: n, totalEntry: 0, totalExit: 0);

      expect(s(0).densityStatus, 'SEPI');
      expect(s(1).densityStatus, 'SEPI');
      expect(s(2).densityStatus, 'NORMAL');
      expect(s(3).densityStatus, 'NORMAL');
      expect(s(4).densityStatus, 'RAMAI');
      expect(s(5).densityStatus, 'RAMAI');
    });

    test('capacityPercentage dibatasi 0..1', () {
      const over = CustomerStats(
        currentVisitors: 80,
        totalEntry: 0,
        totalExit: 0,
        maxCapacity: 40,
      );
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

  testWidgets('AccountPage menampilkan kontrol notifikasi dan keluar akun',
      (tester) async {
    SharedPreferences.setMockInitialValues({});

    await tester.pumpWidget(const MaterialApp(home: AccountPage()));

    expect(find.text('Akun'), findsOneWidget);
    expect(find.text('Notifikasi'), findsOneWidget);
    expect(find.text('Mode Tampilan'), findsOneWidget);
  });
}
