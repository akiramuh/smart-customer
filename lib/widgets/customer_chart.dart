import 'package:flutter/material.dart';

import '../services/realtime_service.dart';
import 'visitor_change_indicator.dart';

class CustomerChart extends StatelessWidget {
  const CustomerChart({super.key, this.maxValue = 40});

  final double maxValue;

  static const _ink = Color(0xFF152033);
  static const _muted = Color(0xFF657184);
  static const _blue = Color(0xFF175CD3);
  static const _orange = Color(0xFFD97706);

  static const _months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'Mei', 'Jun',
    'Jul', 'Agu', 'Sep', 'Okt', 'Nov', 'Des',
  ];

  String _clock(DateTime? timestamp) {
    if (timestamp == null) return '--:--';
    final local = timestamp.toLocal();
    final hour = local.hour.toString().padLeft(2, '0');
    final minute = local.minute.toString().padLeft(2, '0');
    return '$hour:$minute';
  }

  String _dateTime(DateTime? timestamp) {
    if (timestamp == null) return 'waktu tidak tersedia';
    final local = timestamp.toLocal();
    final day = local.day.toString().padLeft(2, '0');
    return '$day ${_months[local.month - 1]} ${local.year}, ${_clock(local)}';
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<CustomerChartPoint>>(
      stream: RealtimeService().watchChartPoints(),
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
            height: 390,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(20),
            ),
            child: const Center(child: CircularProgressIndicator()),
          );
        }

        final points = snapshot.data ?? <CustomerChartPoint>[];
        if (points.isEmpty) {
          return _message(
            icon: Icons.show_chart_rounded,
            title: 'Belum ada data grafik',
            description:
                'Grafik akan terisi setelah sistem menyimpan data pengunjung.',
          );
        }

        final values = points.map((point) => point.visitors).toList();
        final latest = values.last;
        final highest = values.reduce((a, b) => a > b ? a : b);
        final lowest = values.reduce((a, b) => a < b ? a : b);
        final average =
            values.reduce((total, value) => total + value) / values.length;
        final peakIndex = values.indexOf(highest);
        final peakPoint = points[peakIndex];
        final chartMax = maxValue > highest ? maxValue : highest;
        final middlePoint = points[(points.length - 1) ~/ 2];

        return Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: const Color(0xFFEEF1F5)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Tren Pengunjung',
                      style: TextStyle(
                        color: _ink,
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFEAF2FF),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      '${points.length} titik data',
                      style: const TextStyle(
                        color: _blue,
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 5),
              const Text(
                'Perubahan jumlah orang yang berada di dalam minimarket.',
                style: TextStyle(color: _muted, fontSize: 12),
              ),
              const SizedBox(height: 5),
              Text(
                '${_dateTime(points.first.timestamp)}  —  ${_dateTime(points.last.timestamp)}',
                style: const TextStyle(
                  color: Color(0xFF475467),
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: _ChartMetric(
                      label: 'Terbaru',
                      value: latest.toStringAsFixed(0),
                      unit: 'orang',
                      highlight: true,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _ChartMetric(
                      label: 'Puncak',
                      value: highest.toStringAsFixed(0),
                      unit: 'orang',
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _ChartMetric(
                      label: 'Terendah',
                      value: lowest.toStringAsFixed(0),
                      unit: 'orang',
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _ChartMetric(
                      label: 'Rata-rata',
                      value: average.toStringAsFixed(1),
                      unit: 'orang',
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              VisitorChangeIndicator(
                currentValue: points.last.visitors,
                previousValue: points.length >= 2
                    ? points[points.length - 2].visitors
                    : null,
              ),
              const SizedBox(height: 14),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFF8EB),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(
                      Icons.insights_rounded,
                      color: _orange,
                      size: 17,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Puncak kunjungan mencapai ${highest.toStringAsFixed(0)} orang pada ${_clock(peakPoint.timestamp)}. Rata-rata periode ini ${average.toStringAsFixed(1)} orang.',
                        style: const TextStyle(
                          color: Color(0xFF7A4B0B),
                          fontSize: 11,
                          height: 1.4,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 16,
                runSpacing: 8,
                children: const [
                  _ChartLegend(
                    color: _blue,
                    label: 'Jumlah pengunjung',
                  ),
                  _ChartLegend(
                    color: _orange,
                    label: 'Rata-rata periode',
                    dashed: true,
                  ),
                ],
              ),
              const SizedBox(height: 5),
              const Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'JUMLAH ORANG',
                  style: TextStyle(
                    color: _muted,
                    fontSize: 9,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.7,
                  ),
                ),
              ),
              const SizedBox(height: 4),
              SizedBox(
                height: 220,
                width: double.infinity,
                child: CustomPaint(
                  painter: CustomerChartPainter(
                    values: values,
                    averageValue: average,
                    maxValue: chartMax,
                  ),
                ),
              ),
              const SizedBox(height: 3),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      _clock(points.first.timestamp),
                      textAlign: TextAlign.left,
                      style: const TextStyle(
                        color: _muted,
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      _clock(middlePoint.timestamp),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: _muted,
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      _clock(points.last.timestamp),
                      textAlign: TextAlign.right,
                      style: const TextStyle(
                        color: _muted,
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 5),
              const Align(
                alignment: Alignment.center,
                child: Text(
                  'WAKTU PEMBARUAN',
                  style: TextStyle(
                    color: _muted,
                    fontSize: 9,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.7,
                  ),
                ),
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
      height: 280,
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
    required this.unit,
    this.highlight = false,
  });

  final String label;
  final String value;
  final String unit;
  final bool highlight;

  static const _ink = Color(0xFF152033);
  static const _muted = Color(0xFF657184);
  static const _blue = Color(0xFF175CD3);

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
              color: _muted,
              fontSize: 10,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text(
                  value,
                  style: TextStyle(
                    color: highlight ? _blue : _ink,
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(width: 3),
                Text(
                  unit,
                  style: const TextStyle(
                    color: _muted,
                    fontSize: 9,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ChartLegend extends StatelessWidget {
  const _ChartLegend({
    required this.color,
    required this.label,
    this.dashed = false,
  });

  final Color color;
  final String label;
  final bool dashed;

  static const _muted = Color(0xFF657184);

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: 20,
          child: CustomPaint(
            size: const Size(20, 8),
            painter: _LegendLinePainter(color: color, dashed: dashed),
          ),
        ),
        const SizedBox(width: 6),
        Text(
          label,
          style: const TextStyle(
            color: _muted,
            fontSize: 10,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }
}

class _LegendLinePainter extends CustomPainter {
  const _LegendLinePainter({required this.color, required this.dashed});

  final Color color;
  final bool dashed;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    if (!dashed) {
      canvas.drawLine(
        Offset(0, size.height / 2),
        Offset(size.width, size.height / 2),
        paint,
      );
      return;
    }
    for (var x = 0.0; x < size.width; x += 6) {
      canvas.drawLine(
        Offset(x, size.height / 2),
        Offset((x + 3).clamp(0.0, size.width).toDouble(), size.height / 2),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _LegendLinePainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.dashed != dashed;
}

class CustomerChartPainter extends CustomPainter {
  const CustomerChartPainter({
    required this.values,
    required this.averageValue,
    this.maxValue = 40,
  });

  final List<double> values;
  final double averageValue;
  final double maxValue;

  static const _blue = Color(0xFF175CD3);
  static const _orange = Color(0xFFD97706);
  static const _muted = Color(0xFF98A2B3);

  @override
  void paint(Canvas canvas, Size size) {
    if (values.isEmpty || size.width <= 0 || size.height <= 0) return;

    const left = 42.0;
    const rightPadding = 14.0;
    const top = 12.0;
    const bottomPadding = 12.0;

    final right = size.width - rightPadding;
    final bottom = size.height - bottomPadding;
    final plotHeight = bottom - top;
    final plotWidth = right - left;
    final effectiveMax = maxValue <= 0 ? 1.0 : maxValue;

    final gridPaint = Paint()
      ..color = const Color(0xFFEDF0F5)
      ..strokeWidth = 1;

    const axisStyle = TextStyle(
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

    final averageY =
        bottom - (averageValue.clamp(0.0, effectiveMax).toDouble() / effectiveMax) * plotHeight;
    final averagePaint = Paint()
      ..color = _orange
      ..strokeWidth = 1.6;
    for (var x = left; x < right; x += 10) {
      canvas.drawLine(
        Offset(x, averageY),
        Offset((x + 5).clamp(left, right).toDouble(), averageY),
        averagePaint,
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

    final peakValue = values.reduce((a, b) => a > b ? a : b);
    final peakIndex = values.indexOf(peakValue);

    for (var i = 0; i < points.length; i++) {
      final point = points[i];
      final isLatest = i == points.length - 1;
      final isPeak = i == peakIndex;

      canvas.drawCircle(
        point,
        isLatest || isPeak ? 5.5 : 3.2,
        Paint()..color = Colors.white,
      );
      canvas.drawCircle(
        point,
        isLatest || isPeak ? 4 : 2.2,
        Paint()..color = isPeak ? _orange : _blue,
      );
    }

    final latestLabel = TextPainter(
      text: TextSpan(
        text: '${values.last.toStringAsFixed(0)} org',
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
        oldDelegate.averageValue != averageValue ||
        oldDelegate.values.length != values.length) {
      return true;
    }

    for (var i = 0; i < values.length; i++) {
      if (oldDelegate.values[i] != values[i]) return true;
    }

    return false;
  }
}
