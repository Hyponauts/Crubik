import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import 'app_theme.dart';

abstract final class CrubikChartStyle {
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
