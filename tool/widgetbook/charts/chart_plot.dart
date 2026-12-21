import 'dart:math' as math;

import 'package:crubik/core/theme/app_theme.dart';
import 'package:flutter/material.dart';

import 'chart_config.dart';
import 'chart_data.dart';

const previewChartColors = [
  CrubikColors.primaryAccent,
  Color(0xFF72C8E8),
  Color(0xFFFFAA89),
  Color(0xFFAF9AF8),
  Color(0xFFF4D078),
  Color(0xFF76D7B3),
  Color(0xFFF294BC),
];

Color plotColor(int index) =>
    previewChartColors[index % previewChartColors.length];

class PreviewPlot extends StatelessWidget {
  const PreviewPlot({
    required this.data,
    required this.kind,
    this.height = 178,
    this.onPoint,
    super.key,
  });

  final PlotData data;
  final ChartKind kind;
  final double height;
  final void Function(int series, int point)? onPoint;

  @override
  Widget build(BuildContext context) {
    if (data.isEmpty || data.labels.isEmpty) {
      return SizedBox(
        height: height,
        child: const Center(
          child: Text(
            'No matching data',
            style: TextStyle(color: CrubikColors.muted),
          ),
        ),
      );
    }
    return Semantics(
      label: '${kind.label}, ${data.labels.length} groups, ${data.unit}',
      child: SizedBox(
        height: height,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final size = Size(constraints.maxWidth, height);
            final painter = _PlotPainter(data, kind);
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapUp: onPoint == null
                  ? null
                  : (details) {
                      final point = painter.hitTestPoint(
                        size,
                        details.localPosition,
                      );
                      if (point != null) onPoint!(point.$1, point.$2);
                    },
              child: CustomPaint(size: size, painter: painter),
            );
          },
        ),
      ),
    );
  }
}

class _PlotPainter extends CustomPainter {
  const _PlotPainter(this.data, this.kind);

  final PlotData data;
  final ChartKind kind;

  Rect _area(Size size) =>
      Rect.fromLTRB(32, 18, math.max(33, size.width - 6), size.height - 25);

  double get _step {
    var maxValue = 0.0;
    for (var index = 0; index < data.labels.length; index++) {
      final values = data.series.map((series) => series.values[index] ?? 0);
      final value = kind == ChartKind.stacked
          ? values.fold<double>(0, (a, b) => a + b)
          : values.fold<double>(0, math.max);
      maxValue = math.max(maxValue, value);
    }
    if (maxValue <= 0) return 1;
    final target = maxValue / 4;
    final magnitude = math
        .pow(10, (math.log(target) / math.ln10).floor())
        .toDouble();
    return [
          1.0,
          2.0,
          2.5,
          5.0,
          10.0,
        ].firstWhere((value) => magnitude * value >= target) *
        magnitude;
  }

  void _text(
    Canvas canvas,
    String text,
    Offset position, {
    bool center = false,
    bool right = false,
    double fontSize = 10,
    Color color = CrubikColors.muted,
    double? maxWidth,
  }) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(color: color, fontSize: fontSize),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
      ellipsis: '…',
    )..layout(maxWidth: maxWidth ?? double.infinity);
    painter.paint(
      canvas,
      position.translate(
        center
            ? -painter.width / 2
            : right
            ? -painter.width
            : 0,
        0,
      ),
    );
  }

  double _x(Rect area, int index) =>
      area.left + (index + .5) * area.width / data.labels.length;

  @override
  void paint(Canvas canvas, Size size) {
    if (kind == ChartKind.pie) {
      _pie(canvas, size);
      return;
    }
    final area = _area(size);
    final step = _step;
    final maxValue = step * 4;
    final grid = Paint()
      ..color = CrubikColors.border
      ..strokeWidth = 1;
    _text(canvas, data.unit, Offset(area.left, 0), fontSize: 10);
    for (var i = 0; i <= 4; i++) {
      final y = area.bottom - i * area.height / 4;
      canvas.drawLine(Offset(area.left, y), Offset(area.right, y), grid);
      final value = i * step;
      _text(
        canvas,
        value == value.roundToDouble()
            ? value.toStringAsFixed(0)
            : value.toStringAsFixed(step < .1 ? 2 : 1),
        Offset(area.left - 5, y - 6),
        right: true,
      );
    }
    final labelStep = math.max(
      1,
      (data.labels.length / math.max(2, (area.width / 48).floor())).ceil(),
    );
    for (var index = 0; index < data.labels.length; index += labelStep) {
      _text(
        canvas,
        data.labels[index],
        Offset(
          _x(area, index).clamp(area.left + 12, area.right - 12).toDouble(),
          area.bottom + 5,
        ),
        center: true,
        fontSize: 9,
        maxWidth: 48,
      );
    }
    canvas.save();
    canvas.clipRect(area.inflate(1));
    if (kind == ChartKind.line) {
      for (final series in data.series) {
        final color = plotColor(series.colorIndex);
        final path = Path();
        var started = false;
        for (final (point, value) in series.values.indexed) {
          if (value == null) {
            started = false;
            continue;
          }
          final x = _x(area, point);
          final y = area.bottom - value / maxValue * area.height;
          if (started) {
            path.lineTo(x, y);
          } else {
            path.moveTo(x, y);
            canvas.drawCircle(
              Offset(x, y),
              data.labels.length > 100 ? 1 : 2,
              Paint()..color = color.withValues(alpha: .8),
            );
          }
          started = true;
        }
        canvas.drawPath(
          path,
          Paint()
            ..color = color.withValues(
              alpha: series.colorIndex == 0 && data.series.length > 1 ? .42 : 1,
            )
            ..style = PaintingStyle.stroke
            ..strokeWidth = series.colorIndex == 0 && data.series.length > 1
                ? 1.1
                : 2.1
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round,
        );
      }
    } else {
      final cell = area.width / data.labels.length;
      for (var point = 0; point < data.labels.length; point++) {
        var base = 0.0;
        final barWidth = math.min(
          32.0,
          cell * .76 / (kind == ChartKind.stacked ? 1 : data.series.length),
        );
        for (final (index, series) in data.series.indexed) {
          final value = series.values[point];
          if (value == null || value <= 0) continue;
          final center =
              _x(area, point) +
              (kind == ChartKind.stacked
                  ? 0
                  : (index - (data.series.length - 1) / 2) * barWidth);
          final bottom = area.bottom - base / maxValue * area.height;
          final top = bottom - value / maxValue * area.height;
          final rect = Rect.fromLTRB(
            center - barWidth / 2,
            top,
            center + barWidth / 2,
            bottom,
          );
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              rect,
              Radius.circular(math.min(2.0, barWidth / 3)),
            ),
            Paint()..color = plotColor(series.colorIndex),
          );
          if (kind == ChartKind.stacked) base += value;
        }
      }
    }
    canvas.restore();
  }

  void _pie(Canvas canvas, Size size) {
    final values = data.series
        .map((series) => series.values.firstOrNull ?? 0)
        .toList();
    final total = values.fold<double>(0, (a, b) => a + b);
    if (total <= 0) return;
    final radius = math.min(size.height, size.width) / 2 - 9;
    final rect = Rect.fromCircle(
      center: size.center(Offset.zero),
      radius: radius,
    );
    var start = -math.pi / 2;
    for (final (index, value) in values.indexed) {
      final sweep = 2 * math.pi * value / total;
      canvas.drawArc(
        rect,
        start,
        sweep,
        true,
        Paint()..color = plotColor(data.series[index].colorIndex),
      );
      start += sweep;
    }
  }

  (int, int)? hitTestPoint(Size size, Offset offset) {
    if (kind == ChartKind.pie) {
      final vector = offset - size.center(Offset.zero);
      var angle = math.atan2(vector.dy, vector.dx) + math.pi / 2;
      if (angle < 0) angle += 2 * math.pi;
      final total = data.series.fold<double>(
        0,
        (sum, series) => sum + (series.values.firstOrNull ?? 0),
      );
      if (total <= 0) return null;
      for (final (index, series) in data.series.indexed) {
        angle -= 2 * math.pi * (series.values.firstOrNull ?? 0) / total;
        if (angle <= 0) return (index, 0);
      }
      return null;
    }
    final area = _area(size);
    final point = ((offset.dx - area.left) / area.width * data.labels.length)
        .floor()
        .clamp(0, data.labels.length - 1);
    var bestDistance = double.infinity;
    int? best;
    var base = 0.0;
    for (final (index, series) in data.series.indexed) {
      final value = series.values[point];
      if (value == null) continue;
      final top = area.bottom - (base + value) / (_step * 4) * area.height;
      if (kind == ChartKind.stacked) {
        final bottom = area.bottom - base / (_step * 4) * area.height;
        if (offset.dy >= top && offset.dy <= bottom) return (index, point);
        base += value;
      }
      final distance = (offset.dy - top).abs();
      if (distance < bestDistance) {
        bestDistance = distance;
        best = index;
      }
    }
    return best == null ? null : (best, point);
  }

  @override
  bool shouldRepaint(covariant _PlotPainter oldDelegate) =>
      oldDelegate.data != data || oldDelegate.kind != kind;
}
