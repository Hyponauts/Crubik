import 'dart:math' as math;

import 'package:crubik/core/theme/app_theme.dart';
import 'package:crubik/core/theme/chart_style.dart';
import 'package:fl_chart/fl_chart.dart';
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
        ].firstWhere((value) => magnitude * value >= target, orElse: () => 10) *
        magnitude;
  }

  String _number(double value, double step) => value == value.roundToDouble()
      ? value.toStringAsFixed(0)
      : value.toStringAsFixed(step < .1 ? 2 : 1);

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
            if (kind == ChartKind.pie) return _pie();
            final histogram = kind == ChartKind.histogram;
            final width = histogram
                ? math.max(constraints.maxWidth, 38 + data.labels.length * 30.0)
                : constraints.maxWidth;
            final plot = Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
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
                Expanded(
                  child: kind == ChartKind.line ? _line(width) : _bars(width),
                ),
              ],
            );
            return width > constraints.maxWidth
                ? SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: SizedBox(width: width, child: plot),
                  )
                : plot;
          },
        ),
      ),
    );
  }

  FlTitlesData _titles(double width) {
    final count = data.labels.length;
    final every = kind == ChartKind.histogram
        ? 1
        : math.max(
            1,
            (count / math.max(2, ((width - 34) / 49).floor())).ceil(),
          );
    return CrubikChartStyle.titles(
      step: _step,
      left: (value) => _number(value, _step),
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
          width: kind == ChartKind.histogram ? 29 : 48,
        );
      },
    );
  }

  Widget _line(double width) => LineChart(
    LineChartData(
      minX: 0,
      maxX: math.max(1, data.labels.length - 1).toDouble(),
      minY: 0,
      maxY: _step * 4,
      gridData: CrubikChartStyle.grid(_step),
      titlesData: _titles(width),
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
        touchSpotThreshold: 35,
        touchCallback: (event, response) {
          if (event is! FlTapUpEvent || onPoint == null) return;
          final hits = response?.lineBarSpots;
          if (hits == null || hits.isEmpty) return;
          onPoint!(hits.first.barIndex, hits.first.x.round());
        },
      ),
    ),
    duration: Duration.zero,
  );

  Widget _bars(double width) {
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
        maxY: _step * 4,
        alignment: BarChartAlignment.spaceAround,
        gridData: CrubikChartStyle.grid(_step),
        titlesData: _titles(width),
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
            if (event is! FlTapUpEvent || spot == null || onPoint == null) {
              return;
            }
            final series = stacked
                ? math.max(0, spot.touchedStackItemIndex)
                : spot.touchedRodDataIndex;
            onPoint!(series, spot.touchedBarGroupIndex);
          },
        ),
      ),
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
            if (event is FlTapUpEvent && section != null && section >= 0) {
              onPoint?.call(section, 0);
            }
          },
        ),
      ),
      duration: Duration.zero,
    );
  }
}
