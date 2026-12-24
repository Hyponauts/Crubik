import 'dart:math' as math;

import 'package:crubik/core/theme/app_theme.dart';
import 'package:crubik/core/theme/chart_style.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../../application/charts/chart_config.dart';
import '../../application/charts/chart_data.dart';
import '../widgets/chart_zoom_viewport.dart';

const chartPalette = [
  CrubikColors.primaryAccent,
  Color(0xFF72C8E8),
  Color(0xFFFFAA89),
  Color(0xFFAF9AF8),
  Color(0xFFF4D078),
  Color(0xFF76D7B3),
  Color(0xFFF294BC),
];
Color plotColor(int index) => chartPalette[index % chartPalette.length];

class ChartPlot extends StatelessWidget {
  const ChartPlot({
    required this.data,
    required this.kind,
    this.height = 250,
    this.onPoint,
    this.onMiss,
    super.key,
  });
  final PlotData data;
  final ChartKind kind;
  final double height;
  final void Function(int series, int point)? onPoint;
  final VoidCallback? onMiss;

  ({double min, double max, double step}) get _axis {
    var low = double.infinity;
    var maxValue = 0.0;
    for (var index = 0; index < data.labels.length; index++) {
      final values = data.series
          .map((series) => series.values[index])
          .whereType<double>();
      if (kind == ChartKind.line) low = values.fold<double>(low, math.min);
      final value = kind == ChartKind.stacked
          ? values.fold<double>(0, (a, b) => a + b)
          : values.fold<double>(0, math.max);
      maxValue = math.max(maxValue, value);
    }
    if (maxValue <= 0) return (min: 0.0, max: 4.0, step: 1.0);
    final isLine = kind == ChartKind.line;
    final padding = isLine
        ? math.max((maxValue - low) * .06, maxValue * .01)
        : 0.0;
    final bottom = isLine ? math.max(0.0, low - padding) : 0.0;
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

  String _number(double value, double step) {
    var digits = 0;
    while (digits < 6 && (step - step.round()).abs() > 1e-8) {
      digits++;
      step *= 10;
    }
    return value.toStringAsFixed(digits);
  }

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
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (kind == ChartKind.pie) {
            return SizedBox(height: height, child: _pie());
          }
          final width = constraints.maxWidth;
          final axis = _axis;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.only(left: 34),
                child: Text(
                  data.unit,
                  style: const TextStyle(
                    color: CrubikColors.muted,
                    fontSize: 10,
                  ),
                ),
              ),
              SizedBox(
                height: height - 14,
                child: ChartZoomViewport(
                  key: ValueKey((
                    kind,
                    data.grouping,
                    data.labels.length,
                    data.labels.first,
                    data.labels.last,
                  )),
                  builder: (transformation, labelScale) {
                    final plotWidth = (width - 34) * labelScale + 34;
                    return kind == ChartKind.line
                        ? _line(plotWidth, axis, transformation)
                        : _bars(plotWidth, axis, transformation);
                  },
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  FlTitlesData _titles(double width, double step) {
    final count = data.labels.length;
    final labelWidth = kind == ChartKind.histogram ? 36.0 : 49.0;
    final every = math.max(
      1,
      (count / math.max(1, ((width - 34) / labelWidth).floor())).ceil(),
    );
    return CrubikChartStyle.titles(
      step: step,
      left: (value) => _number(value, step),
      bottom: (value, meta) {
        final index = value.round();
        if ((value - index).abs() > .001 ||
            index < 0 ||
            index >= count ||
            index % every != 0) {
          return const SizedBox.shrink();
        }
        return CrubikChartStyle.title(
          meta,
          data.labels[index],
          size: 9,
          width: labelWidth - 1,
        );
      },
    );
  }

  Widget _line(
    double width,
    ({double min, double max, double step}) axis,
    FlTransformationConfig transformation,
  ) => LineChart(
    LineChartData(
      minX: 0,
      maxX: math.max(1, data.labels.length - 1).toDouble(),
      minY: axis.min,
      maxY: axis.max,
      gridData: CrubikChartStyle.grid(axis.step),
      titlesData: _titles(width, axis.step),
      borderData: CrubikChartStyle.border,
      clipData: const FlClipData.all(),
      lineBarsData: [
        for (final series in data.series)
          LineChartBarData(
            spots: [
              for (final (index, value) in series.values.indexed)
                value == null
                    ? FlSpot.nullSpot
                    : FlSpot(index.toDouble(), value),
            ],
            color: plotColor(series.colorIndex).withValues(
              alpha: series.colorIndex == 0 && data.series.length > 1 ? .42 : 1,
            ),
            barWidth: series.colorIndex == 0 && data.series.length > 1 ? 1 : 2,
            isCurved: false,
            dotData: FlDotData(show: data.labels.length < 18),
          ),
      ],
      lineTouchData: LineTouchData(
        handleBuiltInTouches: false,
        touchSpotThreshold: 24,
        distanceCalculator: (a, b) => (a - b).distance,
        touchCallback: (event, response) {
          if (event is! FlTapUpEvent || onPoint == null) return;
          final hits = response?.lineBarSpots;
          if (hits == null || hits.isEmpty) {
            onMiss?.call();
            return;
          }
          onPoint!(hits.first.barIndex, hits.first.x.round());
        },
      ),
    ),
    transformationConfig: transformation,
    duration: Duration.zero,
  );

  Widget _bars(
    double width,
    ({double min, double max, double step}) axis,
    FlTransformationConfig transformation,
  ) {
    final count = data.labels.length;
    final stacked = kind == ChartKind.stacked;
    final rodWidth = math.min(
      30.0,
      math.max(
        1.0,
        (width - 36) / count * .76 / (stacked ? 1 : data.series.length),
      ),
    );
    final radius = BorderRadius.vertical(
      top: Radius.circular(math.min(3, rodWidth / 2)),
    );
    BarChartRodData stack(int point) {
      var base = 0.0;
      final parts = <BarChartRodStackItem>[];
      for (final series in data.series) {
        final end = base + (series.values[point] ?? 0);
        parts.add(
          BarChartRodStackItem(base, end, plotColor(series.colorIndex)),
        );
        base = end;
      }
      return BarChartRodData(
        toY: base,
        width: rodWidth,
        borderRadius: radius,
        color: Colors.transparent,
        rodStackItems: parts,
      );
    }

    return BarChart(
      BarChartData(
        minY: 0,
        maxY: axis.max,
        alignment: BarChartAlignment.spaceAround,
        gridData: CrubikChartStyle.grid(axis.step),
        titlesData: _titles(width, axis.step),
        borderData: CrubikChartStyle.border,
        barGroups: [
          for (var point = 0; point < count; point++)
            BarChartGroupData(
              x: point,
              barsSpace: 1,
              barRods: stacked
                  ? [stack(point)]
                  : [
                      for (final series in data.series)
                        BarChartRodData(
                          toY: series.values[point] ?? 0,
                          width: rodWidth,
                          borderRadius: radius,
                          color: plotColor(series.colorIndex),
                        ),
                    ],
            ),
        ],
        barTouchData: BarTouchData(
          handleBuiltInTouches: false,
          touchExtraThreshold: const EdgeInsets.all(5),
          touchCallback: (event, response) {
            final spot = response?.spot;
            if (event is! FlTapUpEvent || onPoint == null) return;
            if (spot == null) {
              onMiss?.call();
              return;
            }
            final series = stacked ? 0 : spot.touchedRodDataIndex;
            onPoint!(series, spot.touchedBarGroupIndex);
          },
        ),
      ),
      transformationConfig: transformation,
      duration: Duration.zero,
    );
  }

  Widget _pie() {
    final values = data.series
        .map((series) => series.values.firstOrNull ?? 0)
        .toList();
    if (values.every((value) => value == 0)) {
      return const Center(child: Text('No non-zero measurements'));
    }
    return PieChart(
      PieChartData(
        centerSpaceRadius: 0,
        sectionsSpace: 1,
        sections: [
          for (final (index, value) in values.indexed)
            PieChartSectionData(
              value: value,
              radius: height / 2 - 6,
              color: plotColor(data.series[index].colorIndex),
              showTitle: false,
            ),
        ],
        pieTouchData: PieTouchData(
          touchCallback: (event, response) {
            final section = response?.touchedSection?.touchedSectionIndex;
            if (event is! FlTapUpEvent) return;
            if (section != null && section >= 0) {
              onPoint?.call(section, 0);
            } else {
              onMiss?.call();
            }
          },
        ),
      ),
      duration: Duration.zero,
    );
  }
}
