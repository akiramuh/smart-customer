import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../services/realtime_service.dart';
import 'visitor_change_indicator.dart';

/// Ringkasan tren pengunjung yang ringkas untuk layar mobile/tablet.
class MobileVisitorChart extends StatelessWidget {
  const MobileVisitorChart({super.key});

  String _time(DateTime? value) {
    if (value == null) return '--:--';
    final local = value.toLocal();
    return '${local.hour.toString().padLeft(2, '0')}:'
        '${local.minute.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    return StreamBuilder<List<CustomerChartPoint>>(
      stream: RealtimeService().watchChartPoints(),
      builder: (context, snapshot) {
        Widget message(String text, {Widget? action}) {
          return Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: colors.surface,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: colors.outlineVariant),
            ),
            child: Row(
              children: [
                Icon(Icons.show_chart_rounded,
                    color: colors.onSurfaceVariant),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    text,
                    style: TextStyle(
                      color: colors.onSurfaceVariant,
                      fontSize: 12,
                    ),
                  ),
                ),
                if (action != null) action,
              ],
            ),
          );
        }

        if (snapshot.hasError) {
          return message('Grafik tren belum dapat dimuat. Periksa koneksi '
              'dan izin akses Firestore.');
        }
        if (snapshot.connectionState == ConnectionState.waiting &&
            !snapshot.hasData) {
          return Container(
            height: 190,
            decoration: BoxDecoration(
              color: colors.surface,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: colors.outlineVariant),
            ),
            child: const Center(child: CircularProgressIndicator()),
          );
        }

        final points = snapshot.data ?? const <CustomerChartPoint>[];
        if (points.isEmpty) {
          return message('Grafik akan terisi setelah Computer Vision '
              'menyimpan snapshot pengunjung.');
        }

        final values = points.map((point) => point.visitors).toList();
        final latest = values.last;
        final highest = values.reduce((a, b) => math.max(a, b).toDouble());
        final average =
            values.reduce((total, value) => total + value) / values.length;

        Widget metric(String label, String value) {
          return Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    color: colors.onSurfaceVariant,
                    fontSize: 10,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  value,
                  style: TextStyle(
                    color: colors.onSurface,
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
          );
        }

        return Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: colors.surface,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: colors.outlineVariant),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Tren Pengunjung',
                      style: TextStyle(
                        color: colors.onSurface,
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  Text(
                    '${points.length} titik',
                    style: TextStyle(
                      color: colors.primary,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                'Perubahan jumlah orang di dalam minimarket.',
                style: TextStyle(
                  color: colors.onSurfaceVariant,
                  fontSize: 11,
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  metric('Terbaru', latest.toStringAsFixed(0)),
                  metric('Puncak', highest.toStringAsFixed(0)),
                  metric('Rata-rata', average.toStringAsFixed(1)),
                ],
              ),
              const SizedBox(height: 12),
              VisitorChangeIndicator(
                currentValue: points.last.visitors,
                previousValue: points.length >= 2
                    ? points[points.length - 2].visitors
                    : null,
              ),
              const SizedBox(height: 10),
              SizedBox(
                height: 112,
                width: double.infinity,
                child: CustomPaint(
                  painter: _MobileVisitorChartPainter(
                    values: values,
                    lineColor: colors.primary,
                    averageColor: colors.tertiary,
                    gridColor: colors.outlineVariant,
                    pointColor: colors.primary,
                  ),
                ),
              ),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      _time(points.first.timestamp),
                      style: TextStyle(
                        color: colors.onSurfaceVariant,
                        fontSize: 10,
                      ),
                    ),
                  ),
                  Text(
                    _time(points.last.timestamp),
                    style: TextStyle(
                      color: colors.onSurfaceVariant,
                      fontSize: 10,
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

class _MobileVisitorChartPainter extends CustomPainter {
  const _MobileVisitorChartPainter({
    required this.values,
    required this.lineColor,
    required this.averageColor,
    required this.gridColor,
    required this.pointColor,
  });

  final List<double> values;
  final Color lineColor;
  final Color averageColor;
  final Color gridColor;
  final Color pointColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (values.isEmpty || size.width <= 0 || size.height <= 0) return;

    const horizontalPadding = 5.0;
    const verticalPadding = 8.0;
    final left = horizontalPadding;
    final right = size.width - horizontalPadding;
    final top = verticalPadding;
    final bottom = size.height - verticalPadding;
    final chartHeight = bottom - top;
    final chartWidth = right - left;
    if (chartHeight <= 0 || chartWidth <= 0) return;

    final maximum = math.max(
      1.0,
      values.reduce((a, b) => math.max(a, b).toDouble()),
    ).toDouble();
    final average = values.reduce((sum, value) => sum + value) / values.length;

    final gridPaint = Paint()
      ..color = gridColor.withValues(alpha: 0.7)
      ..strokeWidth = 1;
    for (var i = 0; i <= 3; i++) {
      final y = top + chartHeight * i / 3;
      canvas.drawLine(Offset(left, y), Offset(right, y), gridPaint);
    }

    double yFor(double value) =>
        bottom - (value / maximum).clamp(0.0, 1.0).toDouble() * chartHeight;

    final averageY = yFor(average);
    final averagePaint = Paint()
      ..color = averageColor
      ..strokeWidth = 1.4;
    for (double x = left; x < right; x += 10) {
      canvas.drawLine(
        Offset(x, averageY),
        Offset(math.min(x + 5, right).toDouble(), averageY),
        averagePaint,
      );
    }

    final path = Path();
    final step = values.length == 1 ? 0.0 : chartWidth / (values.length - 1);
    for (var i = 0; i < values.length; i++) {
      final point = Offset(left + step * i, yFor(values[i]));
      if (i == 0) {
        path.moveTo(point.dx, point.dy);
      } else {
        path.lineTo(point.dx, point.dy);
      }
    }

    final linePaint = Paint()
      ..color = lineColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.6
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(path, linePaint);

    final lastPoint = Offset(right, yFor(values.last));
    canvas.drawCircle(
      lastPoint,
      5,
      Paint()..color = pointColor.withValues(alpha: 0.18),
    );
    canvas.drawCircle(lastPoint, 3, Paint()..color = pointColor);
  }

  @override
  bool shouldRepaint(covariant _MobileVisitorChartPainter oldDelegate) {
    return oldDelegate.values != values ||
        oldDelegate.lineColor != lineColor ||
        oldDelegate.averageColor != averageColor ||
        oldDelegate.gridColor != gridColor ||
        oldDelegate.pointColor != pointColor;
  }
}
