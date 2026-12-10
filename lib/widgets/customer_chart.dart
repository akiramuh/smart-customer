import 'package:flutter/material.dart';

import '../services/realtime_service.dart';

class CustomerChart extends StatelessWidget {
  const CustomerChart({super.key, this.maxValue = 40});

  /// Kapasitas toko digunakan sebagai batas minimum skala grafik.
  final double maxValue;

  static const _ink = Color(0xFF152033);
  static const _muted = Color(0xFF657184);
  static const _blue = Color(0xFF175CD3);

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<double>>(
      stream: RealtimeService().watchChartValues(),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return _message(
            icon: Icons.cloud_off_outlined,
            title: 'Grafik belum dapat dimuat',
            description: 'Periksa koneksi dan izin akses data pengunjung.',
          );
        }

        if (snapshot.connectionState == ConnectionState.waiting &&
            !snapshot.hasData) {
          return Container(
            height: 360,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(20),
            ),
            child: const Center(child: CircularProgressIndicator()),
          );
        }

        final values = snapshot.data ?? <double>[];
        if (values.isEmpty) {
          return _message(
            icon: Icons.show_chart_rounded,
            title: 'Belum ada data grafik',
            description:
                'Grafik akan terisi setelah sistem menyimpan data pengunjung.',
          );
        }

        final latest = values.last;
        final highest = values.reduce((a, b) => a > b ? a : b);
        final lowest = values.reduce((a, b) => a < b ? a : b);
        final average =
            values.reduce((total, value) => total + value) / values.length;
        final observedMax = maxValue > highest ? maxValue : highest;
        final chartMax = observedMax <= 0 ? 1.0 : observedMax;

        return Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(20),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Tren Pengunjung',
                style: TextStyle(
                  color: _ink,
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Jumlah orang di dalam berdasarkan ${values.length} pembaruan terakhir.',
                style: const TextStyle(color: _muted, fontSize: 12),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: _ChartMetric(
                      label: 'Terbaru',
                      value: latest.toStringAsFixed(0),
                      highlight: true,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _ChartMetric(
                      label: 'Tertinggi',
                      value: highest.toStringAsFixed(0),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _ChartMetric(
                      label: 'Terendah',
                      value: lowest.toStringAsFixed(0),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _ChartMetric(
                      label: 'Rata-rata',
                      value: average.toStringAsFixed(1),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              const Row(
                children: [
                  Icon(Icons.circle, size: 8, color: _blue),
                  SizedBox(width: 6),
                  Text(
                    'Jumlah pengunjung (orang)',
                    style: TextStyle(
                      color: _muted,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              SizedBox(
                height: 220,
                width: double.infinity,
                child: CustomPaint(
                  painter: CustomerChartPainter(
                    values: values,
                    maxValue: chartMax,
                  ),
                ),
              ),
              const SizedBox(height: 4),
              const Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Pembaruan lebih lama',
                    style: TextStyle(color: _muted, fontSize: 10),
                  ),
                  Text(
                    'Terbaru',
                    style: TextStyle(color: _muted, fontSize: 10),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _message({
    required IconData icon,
    required String title,
    required String description,
  }) {
    return Container(
      height: 260,
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 34, color: const Color(0xFF98A2B3)),
            const SizedBox(height: 12),
            Text(
              title,
              style: const TextStyle(
                color: _ink,
                fontWeight: FontWeight.w700,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 6),
            Text(
              description,
              style: const TextStyle(color: _muted, fontSize: 12),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}

class _ChartMetric extends StatelessWidget {
  const _ChartMetric({
    required this.label,
    required this.value,
    this.highlight = false,
  });

  final String label;
  final String value;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 10),
      decoration: BoxDecoration(
        color: highlight ? const Color(0xFFEAF2FF) : const Color(0xFFF7F9FC),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Color(0xFF657184),
              fontSize: 10,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            value,
            style: TextStyle(
              color: highlight
                  ? const Color(0xFF175CD3)
                  : const Color(0xFF152033),
              fontSize: 17,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }
}

class CustomerChartPainter extends CustomPainter {
  const CustomerChartPainter({
    required this.values,
    this.maxValue = 40,
  });

  final List<double> values;
  final double maxValue;

  static const _blue = Color(0xFF175CD3);
  static const _muted = Color(0xFF98A2B3);

  @override
  void paint(Canvas canvas, Size size) {
    if (values.isEmpty || size.width <= 0 || size.height <= 0) return;

    const left = 42.0;
    const rightPadding = 14.0;
    const top = 14.0;
    const bottomPadding = 12.0;

    final right = size.width - rightPadding;
    final bottom = size.height - bottomPadding;
    final plotHeight = bottom - top;
    final plotWidth = right - left;
    final effectiveMax = maxValue <= 0 ? 1.0 : maxValue;

    final gridPaint = Paint()
      ..color = const Color(0xFFEDF0F5)
      ..strokeWidth = 1;

    final axisStyle = const TextStyle(
      color: _muted,
      fontSize: 10,
      fontWeight: FontWeight.w500,
    );

    for (var i = 0; i <= 4; i++) {
      final fraction = i / 4;
      final y = top + plotHeight * fraction;
      final tick = effectiveMax * (1 - fraction);

      canvas.drawLine(Offset(left, y), Offset(right, y), gridPaint);

      final label = TextPainter(
        text: TextSpan(
          text: tick.round().toString(),
          style: axisStyle,
        ),
        textDirection: TextDirection.ltr,
      )..layout();

      label.paint(
        canvas,
        Offset(left - label.width - 8, y - label.height / 2),
      );
    }

    final points = <Offset>[];
    for (var i = 0; i < values.length; i++) {
      final x = values.length == 1
          ? left + plotWidth / 2
          : left + plotWidth * i / (values.length - 1);
      final safeValue = values[i].clamp(0.0, effectiveMax).toDouble();
      final y = bottom - (safeValue / effectiveMax) * plotHeight;
      points.add(Offset(x, y));
    }

    if (points.length > 1) {
      final linePath = Path()..moveTo(points.first.dx, points.first.dy);
      for (var i = 1; i < points.length; i++) {
        linePath.lineTo(points[i].dx, points[i].dy);
      }

      final areaPath = Path.from(linePath)
        ..lineTo(points.last.dx, bottom)
        ..lineTo(points.first.dx, bottom)
        ..close();

      final areaPaint = Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color(0x33175CD3),
            Color(0x00175CD3),
          ],
        ).createShader(Rect.fromLTRB(left, top, right, bottom));

      canvas.drawPath(areaPath, areaPaint);

      final linePaint = Paint()
        ..color = _blue
        ..strokeWidth = 2.8
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;

      canvas.drawPath(linePath, linePaint);
    }

    for (var i = 0; i < points.length; i++) {
      final point = points[i];
      final isLatest = i == points.length - 1;

      canvas.drawCircle(
        point,
        isLatest ? 5.5 : 3.2,
        Paint()..color = Colors.white,
      );
      canvas.drawCircle(
        point,
        isLatest ? 4 : 2.2,
        Paint()..color = _blue,
      );
    }

    final latestLabel = TextPainter(
      text: TextSpan(
        text: values.last.toStringAsFixed(0),
        style: const TextStyle(
          color: _blue,
          fontSize: 11,
          fontWeight: FontWeight.w800,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();

    final latestPoint = points.last;
    final labelX = (latestPoint.dx - latestLabel.width - 9)
        .clamp(left, right - latestLabel.width);
    final labelY = (latestPoint.dy - latestLabel.height - 8)
        .clamp(top, bottom - latestLabel.height);
    latestLabel.paint(canvas, Offset(labelX.toDouble(), labelY.toDouble()));
  }

  @override
  bool shouldRepaint(covariant CustomerChartPainter oldDelegate) {
    if (oldDelegate.maxValue != maxValue ||
        oldDelegate.values.length != values.length) {
      return true;
    }

    for (var i = 0; i < values.length; i++) {
      if (oldDelegate.values[i] != values[i]) return true;
    }

    return false;
  }
}
