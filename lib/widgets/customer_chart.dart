import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../services/realtime_service.dart';

class CustomerChart extends StatefulWidget {
  const CustomerChart({super.key, this.maxValue = 40});

  /// Kapasitas toko menjadi acuan minimum skala sumbu Y.
  /// Skala otomatis bertambah jika jumlah pengunjung melewati kapasitas.
  final double maxValue;

  @override
  State<CustomerChart> createState() => _CustomerChartState();
}

class _CustomerChartState extends State<CustomerChart> {
  int? _selectedIndex;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<VisitorTrendPoint>>(
      stream: RealtimeService().watchChartValues(),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return const Center(
            child: Text('Gagal mengambil data grafik.'),
          );
        }

        if (snapshot.connectionState == ConnectionState.waiting &&
            !snapshot.hasData) {
          return const Center(
            child: CircularProgressIndicator(),
          );
        }

        final points = snapshot.data ?? const <VisitorTrendPoint>[];

        if (points.isEmpty) {
          return const Center(
            child: Text(
              'Belum ada snapshot pengunjung. Data grafik akan muncul setelah '
              'sistem menyimpan snapshot pertama.',
              textAlign: TextAlign.center,
            ),
          );
        }

        return LayoutBuilder(
          builder: (context, constraints) {
            final size = Size(
              constraints.maxWidth,
              constraints.maxHeight,
            );

            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapDown: (details) {
                final index = CustomerChartPainter.indexForPosition(
                  details.localPosition.dx,
                  size,
                  points.length,
                );
                setState(() => _selectedIndex = index);
              },
              child: CustomPaint(
                size: Size.infinite,
                painter: CustomerChartPainter(
                  points: points,
                  maxValue: widget.maxValue,
                  selectedIndex: _selectedIndex,
                ),
              ),
            );
          },
        );
      },
    );
  }
}

class CustomerChartPainter extends CustomPainter {
  const CustomerChartPainter({
    required this.points,
    this.maxValue = 40,
    this.selectedIndex,
  });

  final List<VisitorTrendPoint> points;
  final double maxValue;
  final int? selectedIndex;

  static const _blue = Color(0xFF4267B2);
  static const _muted = Color(0xFF7A8494);
  static const _grid = Color(0xFFE7EBF1);

  static const double _left = 43;
  static const double _right = 12;
  static const double _top = 14;
  static const double _bottom = 34;

  static int indexForPosition(double dx, Size size, int count) {
    if (count <= 1 || size.width <= _left + _right) return 0;
    final chartWidth = size.width - _left - _right;
    final fraction = ((dx - _left) / chartWidth).clamp(0.0, 1.0);
    return (fraction * (count - 1)).round();
  }

  double _niceStep(double range) {
    final safeRange = range <= 0 ? 1.0 : range;
    final rawStep = safeRange / 4;
    final magnitude = math.pow(
      10,
      (math.log(rawStep) / math.ln10).floor(),
    ).toDouble();
    final normalized = rawStep / magnitude;

    final factor = normalized <= 1
        ? 1.0
        : normalized <= 2
            ? 2.0
            : normalized <= 5
                ? 5.0
                : 10.0;

    return factor * magnitude;
  }

  String _timeLabel(DateTime time) {
    final hour = time.hour.toString().padLeft(2, '0');
    final minute = time.minute.toString().padLeft(2, '0');
    return '$hour:$minute';
  }

  void _drawText(
    Canvas canvas,
    String text,
    Offset position, {
    required double width,
    TextAlign align = TextAlign.left,
    Color color = _muted,
    FontWeight weight = FontWeight.w400,
    double fontSize = 10,
  }) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: color,
          fontSize: fontSize,
          fontWeight: weight,
          height: 1.1,
        ),
      ),
      textDirection: TextDirection.ltr,
      textAlign: align,
      maxLines: 1,
    )..layout(maxWidth: width);

    painter.paint(canvas, position);
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (points.isEmpty ||
        size.width <= _left + _right ||
        size.height <= _top + _bottom) {
      return;
    }

    final chartLeft = _left;
    final chartRight = size.width - _right;
    final chartTop = _top;
    final chartBottom = size.height - _bottom;
    final chartWidth = chartRight - chartLeft;
    final chartHeight = chartBottom - chartTop;

    final highestValue = points
        .map((point) => point.visitors.isFinite ? point.visitors : 0.0)
        .fold<double>(0.0, (a, b) => a > b ? a : b);
    final safeMaxValue = maxValue.isFinite ? maxValue : 40.0;
    final targetMax = math.max(1.0, math.max(safeMaxValue, highestValue));
    final step = _niceStep(targetMax);
    final axisMax = (targetMax / step).ceil() * step;
    final tickCount = (axisMax / step).round();

    final gridPaint = Paint()
      ..color = _grid
      ..strokeWidth = 1;

    // Sumbu Y: garis bantu dan angka jumlah pengunjung.
    for (var tick = 0; tick <= tickCount; tick++) {
      final value = tick * step;
      final y = chartBottom - (value / axisMax) * chartHeight;

      canvas.drawLine(
        Offset(chartLeft, y),
        Offset(chartRight, y),
        gridPaint,
      );

      _drawText(
        canvas,
        value.round().toString(),
        Offset(0, y - 6),
        width: chartLeft - 8,
        align: TextAlign.right,
      );
    }

    final plottedValues = points
        .map((point) => (point.visitors.isFinite ? point.visitors : 0.0)
            .clamp(0.0, axisMax)
            .toDouble())
        .toList();

    final chartPoints = <Offset>[];
    for (var i = 0; i < plottedValues.length; i++) {
      final x = points.length == 1
          ? chartLeft + chartWidth / 2
          : chartLeft + chartWidth * i / (points.length - 1);
      final y = chartBottom - (plottedValues[i] / axisMax) * chartHeight;
      chartPoints.add(Offset(x, y));
    }

    final linePath = Path()..moveTo(chartPoints.first.dx, chartPoints.first.dy);
    for (var i = 1; i < chartPoints.length; i++) {
      linePath.lineTo(chartPoints[i].dx, chartPoints[i].dy);
    }

    // Area tipis membantu pembaca melihat perubahan tren.
    final areaPath = Path.from(linePath)
      ..lineTo(chartPoints.last.dx, chartBottom)
      ..lineTo(chartPoints.first.dx, chartBottom)
      ..close();

    canvas.drawPath(
      areaPath,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color(0x334267B2),
            Color(0x004267B2),
          ],
        ).createShader(
          Rect.fromLTRB(chartLeft, chartTop, chartRight, chartBottom),
        ),
    );

    canvas.drawPath(
      linePath,
      Paint()
        ..color = _blue
        ..strokeWidth = 2.8
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );

    // Titik kecil menjaga seluruh sampel terlihat tanpa membuat grafik ramai.
    for (var i = 0; i < chartPoints.length; i++) {
      final selected = i == selectedIndex;
      if (selected) {
        canvas.drawCircle(
          chartPoints[i],
          9,
          Paint()..color = _blue.withValues(alpha: 0.16),
        );
      }
      canvas.drawCircle(
        chartPoints[i],
        selected ? 5.5 : 3.2,
        Paint()..color = _blue,
      );
    }

    // Label waktu: maksimal lima label agar tidak bertumpuk.
    final labelIndexes = <int>{
      0,
      (points.length - 1) ~/ 4,
      (points.length - 1) ~/ 2,
      ((points.length - 1) * 3) ~/ 4,
      points.length - 1,
    }.toList()
      ..sort();

    for (final index in labelIndexes) {
      final x = chartPoints[index].dx;
      const labelWidth = 46.0;
      final left = (x - labelWidth / 2)
          .clamp(0.0, size.width - labelWidth)
          .toDouble();

      _drawText(
        canvas,
        _timeLabel(points[index].timestamp),
        Offset(left, chartBottom + 10),
        width: labelWidth,
        align: TextAlign.center,
      );
    }

    // Tooltip muncul saat titik grafik disentuh atau diklik.
    if (selectedIndex != null &&
        selectedIndex! >= 0 &&
        selectedIndex! < chartPoints.length) {
      final index = selectedIndex!;
      final point = chartPoints[index];
      final label = '${plottedValues[index].round()} orang';
      final time = _timeLabel(points[index].timestamp);
      const tooltipWidth = 104.0;
      const tooltipHeight = 42.0;

      final tooltipLeft = (point.dx - tooltipWidth / 2)
          .clamp(2.0, size.width - tooltipWidth - 2)
          .toDouble();
      final tooltipTop = (point.dy - tooltipHeight - 12)
          .clamp(2.0, chartBottom - tooltipHeight - 2)
          .toDouble();

      final tooltipRect = RRect.fromRectAndRadius(
        Rect.fromLTWH(
          tooltipLeft,
          tooltipTop,
          tooltipWidth,
          tooltipHeight,
        ),
        const Radius.circular(8),
      );

      canvas.drawRRect(
        tooltipRect,
        Paint()..color = const Color(0xFF23334D),
      );

      _drawText(
        canvas,
        label,
        Offset(tooltipLeft + 8, tooltipTop + 7),
        width: tooltipWidth - 16,
        color: Colors.white,
        weight: FontWeight.w700,
        fontSize: 11,
        align: TextAlign.center,
      );
      _drawText(
        canvas,
        time,
        Offset(tooltipLeft + 8, tooltipTop + 23),
        width: tooltipWidth - 16,
        color: Colors.white70,
        fontSize: 10,
        align: TextAlign.center,
      );
    }
  }

  @override
  bool shouldRepaint(covariant CustomerChartPainter oldDelegate) {
    if (oldDelegate.maxValue != maxValue ||
        oldDelegate.selectedIndex != selectedIndex ||
        oldDelegate.points.length != points.length) {
      return true;
    }

    for (var i = 0; i < points.length; i++) {
      if (oldDelegate.points[i].visitors != points[i].visitors ||
          oldDelegate.points[i].timestamp != points[i].timestamp) {
        return true;
      }
    }

    return false;
  }
}
