import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:smart_customer_flutter/widgets/visitor_change_indicator.dart';

void main() {
  group('VisitorChangeIndicator', () {
    Future<void> pumpIndicator(
      WidgetTester tester, {
      required double current,
      double? previous,
    }) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Padding(
              padding: const EdgeInsets.all(16),
              child: VisitorChangeIndicator(
                currentValue: current,
                previousValue: previous,
              ),
            ),
          ),
        ),
      );
    }

    testWidgets('menampilkan tanda naik ketika jumlah bertambah',
        (tester) async {
      await pumpIndicator(tester, current: 17, previous: 12);

      expect(find.text('▲'), findsOneWidget);
      expect(find.text('Naik 5 orang'), findsOneWidget);
      expect(find.text('Dibandingkan snapshot sebelumnya'), findsOneWidget);
    });

    testWidgets('menampilkan tanda turun ketika jumlah berkurang',
        (tester) async {
      await pumpIndicator(tester, current: 13, previous: 17);

      expect(find.text('▼'), findsOneWidget);
      expect(find.text('Turun 4 orang'), findsOneWidget);
    });

    testWidgets('menampilkan kondisi tetap ketika jumlah sama',
        (tester) async {
      await pumpIndicator(tester, current: 13, previous: 13);

      expect(find.text('—'), findsOneWidget);
      expect(find.text('Tidak berubah'), findsOneWidget);
    });

    testWidgets('memberi keterangan jika data pembanding belum tersedia',
        (tester) async {
      await pumpIndicator(tester, current: 13);

      expect(find.text('•'), findsOneWidget);
      expect(find.text('Belum ada data pembanding'), findsOneWidget);
    });
  });
}
