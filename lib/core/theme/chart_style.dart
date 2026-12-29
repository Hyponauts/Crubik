import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import 'app_theme.dart';

typedef ChartAxis = ({double min, double max, double step});

abstract final class CrubikChartStyle {
  static const recognition = Color(0xFFFFAA89);
  static const execution = Color(0xFF72C8E8);
  static const tps = CrubikColors.primaryAccent;

  static ChartAxis axis(double low, double maxValue, {required bool fit}) {
    if (maxValue <= 0) return (min: 0.0, max: 4.0, step: 1.0);

    final padding = fit
        ? math.max((maxValue - low) * .06, maxValue * .01)
        : 0.0;
    final bottom = fit ? math.max(0.0, low - padding) : 0.0;
    final top = maxValue + padding;
    final target = (top - bottom) / 5;
    final magnitude = math
        .pow(10, (math.log(target) / math.ln10).floor())
        .toDouble();
    final step =
        [
          1.0,
          2.0,
          2.5,
          5.0,
          10.0,
        ].firstWhere((value) => magnitude * value >= target, orElse: () => 10) *
        magnitude;
    return (
      min: (bottom / step).floor() * step,
      max: (top / step).ceil() * step,
      step: step,
    );
  }

  static String tick(double value, double step) {
    var digits = 0;
    while (digits < 6 && (step - step.round()).abs() > 1e-8) {
      digits++;
      step *= 10;
    }
    return value.toStringAsFixed(digits);
  }

  static BarChartGroupData highlightGroup(
    BarChartGroupData group,
    int? selected,
  ) {
    if (selected == null) return group;
    final active = group.x == selected;
    Color tint(Color color) =>
        active ? color : color.withValues(alpha: color.a * .47);
    return group.copyWith(
      barRods: [
        for (final rod in group.barRods)
          rod.copyWith(
            color: rod.color == null ? null : tint(rod.color!),
            borderSide: active && rod.toY > rod.fromY
                ? const BorderSide(color: Colors.white, width: 1.6)
                : rod.borderSide,
            rodStackItems: [
              for (final part in rod.rodStackItems)
                part.color == null
                    ? part
                    : part.copyWith(color: tint(part.color!)),
            ],
          ),
      ],
    );
  }

  static final border = FlBorderData(show: false);

  static FlGridData grid(double step) => FlGridData(
    drawVerticalLine: false,
    horizontalInterval: step,
    getDrawingHorizontalLine: (_) =>
        const FlLine(color: CrubikColors.border, strokeWidth: 1),
  );

  static FlTitlesData titles({
    required double step,
    required Widget Function(double, TitleMeta) bottom,
    required String Function(double) left,
    double leftSize = 34,
    double bottomSize = 24,
  }) => FlTitlesData(
    topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
    rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
    leftTitles: AxisTitles(
      sideTitles: SideTitles(
        showTitles: true,
        reservedSize: leftSize,
        interval: step,
        getTitlesWidget: (value, meta) => title(meta, left(value)),
      ),
    ),
    bottomTitles: AxisTitles(
      sideTitles: SideTitles(
        showTitles: true,
        reservedSize: bottomSize,
        interval: 1,
        getTitlesWidget: bottom,
      ),
    ),
  );

  static Widget title(
    TitleMeta meta,
    String label, {
    double size = 10,
    double? width,
  }) => SideTitleWidget(
    meta: meta,
    space: 4,
    fitInside: SideTitleFitInsideData.fromTitleMeta(meta, distanceFromEdge: 0),
    child: SizedBox(
      width: width,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          label,
          maxLines: 1,
          style: TextStyle(color: CrubikColors.muted, fontSize: size),
        ),
      ),
    ),
  );
}
