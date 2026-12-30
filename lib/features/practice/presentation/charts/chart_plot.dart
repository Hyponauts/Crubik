import 'dart:math' as math;

import 'package:crubik/core/theme/app_theme.dart';
import 'package:crubik/core/theme/chart_style.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../application/charts/chart_config.dart';
import '../../application/charts/chart_data.dart';
import '../widgets/chart_zoom_viewport.dart';

const chartPalette = [
  CrubikColors.primaryAccent,
  CrubikChartStyle.execution,
  CrubikChartStyle.recognition,
  Color(0xFFF4D078),
  Color(0xFFAF9AF8),
  Color(0xFF76D7B3),
  Color(0xFFE99ABA),
];
Color plotColor(int index) => switch (index) {
  -1 => CrubikChartStyle.recognition,
  -2 => CrubikChartStyle.execution,
  _ => chartPalette[index % chartPalette.length],
};

class ChartPlot extends StatelessWidget {
  const ChartPlot({
    required this.data,
    required this.kind,
    this.height = 250,
    this.emptyMessage = 'No matching data',
    this.selected,
    this.onPoint,
    this.onMiss,
    super.key,
  });
  final PlotData data;
  final String emptyMessage;
  final ChartKind kind;
  final double height;
  final int? selected;
  final void Function(int series, int point)? onPoint;
  final VoidCallback? onMiss;

  ChartAxis get _axis {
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
    return CrubikChartStyle.axis(low, maxValue, fit: kind == ChartKind.line);
  }

  @override
  Widget build(BuildContext context) {
    if (data.isEmpty || data.labels.isEmpty) {
      return SizedBox(
        height: height,
        child: Center(
          child: Text(
            emptyMessage,
            textAlign: TextAlign.center,
            style: const TextStyle(color: CrubikColors.muted),
          ),
        ),
      );
    }
    final size = kind == ChartKind.pie
        ? data.series.length
        : data.labels.length;
    final index = selected ?? 0;
    String describe(int position) {
      String describeValue(PlotSeries series, int index) {
        final value = series.values[index]?.toStringAsFixed(2) ?? 'No value';
        return '${series.label}: $value ${data.unit}';
      }

      if (kind == ChartKind.pie) return describeValue(data.series[position], 0);
      final label = data.bucketRanges.isNotEmpty
          ? '${data.bucketRanges[position]} ${data.grouping.split(" ").last}'
          : data.weekRanges.isNotEmpty
          ? data.weekRanges[position]
          : data.labels[position];
      return [
        label,
        for (final series in data.series) describeValue(series, position),
      ].join(', ');
    }

    void open(int i) {
      if (kind == ChartKind.pie) {
        onPoint?.call(i, 0);
      } else {
        onPoint?.call(0, i);
      }
    }

    return Focus(
      canRequestFocus: onPoint != null,
      onKeyEvent: (node, event) {
        if (event is KeyUpEvent || onPoint == null) {
          return KeyEventResult.ignored;
        }
        final key = event.logicalKey;
        if (key == LogicalKeyboardKey.escape && selected != null) {
          onMiss?.call();
        } else if (!node.hasPrimaryFocus) {
          return KeyEventResult.ignored;
        } else if (key == LogicalKeyboardKey.enter ||
            key == LogicalKeyboardKey.space) {
          open(index);
        } else if (key == LogicalKeyboardKey.arrowRight ||
            key == LogicalKeyboardKey.arrowLeft) {
          final delta = key == LogicalKeyboardKey.arrowRight ? 1 : -1;
          open(
            selected == null
                ? (delta > 0 ? 0 : size - 1)
                : (index + delta).clamp(0, size - 1),
          );
        } else {
          return KeyEventResult.ignored;
        }
        return KeyEventResult.handled;
      },
      child: Semantics(
        container: true,
        liveRegion: selected != null,
        value: onPoint == null ? null : describe(index),
        hint: onPoint == null
            ? null
            : 'Open details or use the arrow keys to browse results.',
        onTap: onPoint == null ? null : () => open(index),
        onIncrease: onPoint == null || index + 1 >= size
            ? null
            : () => open(index + 1),
        onDecrease: onPoint == null || index == 0
            ? null
            : () => open(index - 1),
        increasedValue: onPoint == null || index + 1 >= size
            ? null
            : describe(index + 1),
        decreasedValue: onPoint == null || index == 0
            ? null
            : describe(index - 1),
        label: kind == ChartKind.pie
            ? '${kind.label}, $size slices, ${data.unit}'
            : '${kind.label}, $size groups, ${data.unit}',
        child: LayoutBuilder(
          builder: (context, constraints) {
            if (kind == ChartKind.pie) {
              return SizedBox(height: height, child: _pie());
            }
            final width = constraints.maxWidth;
            final axis = _axis;
            return SizedBox(
              height: height,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(left: 34),
                    child: Text(
                      data.unit,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: CrubikColors.muted,
                        fontSize: 11,
                      ),
                    ),
                  ),
                  Expanded(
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
                        final tickWidth = MediaQuery.textScalerOf(
                          context,
                        ).scale(kind == ChartKind.histogram ? 44 : 60);
                        return kind == ChartKind.line
                            ? _line(plotWidth, axis, transformation, tickWidth)
                            : _bars(plotWidth, axis, transformation, tickWidth);
                      },
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  FlTitlesData _titles(double width, double step, double labelWidth) {
    final count = data.labels.length;
    final every = math.max(
      1,
      (count / math.max(1, ((width - 34) / labelWidth).floor())).ceil(),
    );
    return CrubikChartStyle.titles(
      step: step,
      left: (value) => CrubikChartStyle.tick(value, step),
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
          data.bucketRanges.isNotEmpty &&
                  (width - 34) / math.max(1, count) * every > 110
              ? '${data.bucketRanges[index]} ${data.grouping.split(" ").last}'
              : data.labels[index],
          size: 11,
          width: index == 0 ? null : labelWidth - 1,
        );
      },
    );
  }

  Widget _line(
    double width,
    ChartAxis axis,
    FlTransformationConfig transformation,
    double tickWidth,
  ) => LineChart(
    LineChartData(
      minX: 0,
      maxX: math.max(1, data.labels.length - 1).toDouble(),
      minY: axis.min,
      maxY: axis.max,
      gridData: CrubikChartStyle.grid(axis.step),
      titlesData: _titles(width, axis.step, tickWidth),
      borderData: CrubikChartStyle.border,
      clipData: const FlClipData.all(),
      lineBarsData: [
        for (final series in data.series)
          LineChartBarData(
            showingIndicators: [
              if (selected != null &&
                  selected! < series.values.length &&
                  series.values[selected!] != null)
                selected!,
            ],
            spots: [
              for (final (index, value) in series.values.indexed)
                value == null
                    ? FlSpot.nullSpot
                    : FlSpot(index.toDouble(), value),
            ],
            color: plotColor(series.colorIndex),
            barWidth: series.colorIndex == 0 && data.series.length > 1
                ? 1.25
                : 2,
            isCurved: false,
            dotData: FlDotData(
              checkToShowDot: (spot, bar) {
                final i = spot.x.toInt();
                return data.labels.length < 18 ||
                    ((i == 0 || series.values[i - 1] == null) &&
                        (i + 1 == series.values.length ||
                            series.values[i + 1] == null));
              },
            ),
          ),
      ],
      lineTouchData: LineTouchData(
        handleBuiltInTouches: false,
        getTouchedSpotIndicator: (bar, indices) => [
          for (final _ in indices)
            TouchedSpotIndicatorData(
              const FlLine(color: Colors.transparent, strokeWidth: 0),
              FlDotData(
                getDotPainter: (spot, percent, barData, index) =>
                    FlDotCirclePainter(
                      radius: 4,
                      color: barData.color!.withValues(alpha: 1),
                      strokeWidth: 1.6,
                      strokeColor: Colors.white,
                    ),
              ),
            ),
        ],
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
    ChartAxis axis,
    FlTransformationConfig transformation,
    double tickWidth,
  ) {
    final count = data.labels.length;
    final stacked = kind == ChartKind.stacked;
    final rodWidth = math.min(
      88.0 / (stacked ? 1 : data.series.length),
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
        titlesData: _titles(width, axis.step, tickWidth),
        borderData: CrubikChartStyle.border,
        barGroups: [
          for (var point = 0; point < count; point++)
            CrubikChartStyle.highlightGroup(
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
              selected,
            ),
        ],
        barTouchData: BarTouchData(
          handleBuiltInTouches: false,
          touchExtraThreshold: const EdgeInsets.symmetric(vertical: 5),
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

  Widget _pie() => BreakdownPie(
    values: [for (final series in data.series) series.values.firstOrNull ?? 0],
    colors: [for (final series in data.series) plotColor(series.colorIndex)],
    selected: selected,
    onSelect: (index) => onPoint?.call(index, 0),
    onMiss: onMiss,
  );
}

class BreakdownPie extends StatelessWidget {
  const BreakdownPie({
    required this.values,
    required this.colors,
    this.onSelect,
    this.selected,
    this.onMiss,
    super.key,
  });
  final List<double> values;
  final List<Color> colors;
  final int? selected;
  final ValueChanged<int>? onSelect;
  final VoidCallback? onMiss;

  @override
  Widget build(BuildContext context) {
    final total = values.fold<double>(0, (sum, v) => sum + v);
    if (total <= 0) {
      return const Center(child: Text('No non-zero measurements'));
    }
    return LayoutBuilder(
      builder: (context, box) {
        final showLabels = onSelect != null;
        final diameter = math
            .min(box.maxHeight - 4, box.maxWidth * (showLabels ? 0.49 : 1))
            .clamp(0.0, box.maxWidth);
        final radius = diameter / 2;
        final pie = PieChart(
          PieChartData(
            centerSpaceRadius: 0,
            sectionsSpace: 1,
            sections: [
              for (final (i, value) in values.indexed)
                PieChartSectionData(
                  value: value,
                  radius: selected == null || selected == i
                      ? radius
                      : radius * .94,
                  color: selected == null || selected == i
                      ? colors[i]
                      : colors[i].withValues(alpha: .5),
                  showTitle: false,
                ),
            ],
            pieTouchData: PieTouchData(
              enabled: showLabels,
              touchCallback: (event, response) {
                if (event is! FlTapUpEvent) return;
                final index = response?.touchedSection?.touchedSectionIndex;
                if (index != null && index >= 0 && index < values.length) {
                  onSelect?.call(index);
                } else {
                  onMiss?.call();
                }
              },
            ),
          ),
          duration: Duration.zero,
        );
        if (!showLabels) return IgnorePointer(child: pie);
        final middle = box.maxWidth / 2;
        final sideWidth = middle - radius - 3;
        final labels = <Widget>[];
        var start = 0.0;
        final sides = [
          <({int index, double y})>[],
          <({int index, double y})>[],
        ];
        for (final (index, value) in values.indexed) {
          if (value <= 0) continue;
          final angle = (start + value / 2) * 2 * math.pi / total;
          start += value;
          sides[math.cos(angle) < 0 ? 0 : 1].add((
            index: index,
            y: box.maxHeight / 2 + radius * math.sin(angle),
          ));
        }
        for (final (side, items) in sides.indexed) {
          if (items.isEmpty) continue;
          items.sort((a, b) => a.y.compareTo(b.y));
          // Keep labels in angular order even when several small slices touch.
          final line = math.min(
            MediaQuery.textScalerOf(context).scale(22),
            box.maxHeight / items.length,
          );
          var next = 0.0;
          for (final (i, item) in items.indexed) {
            final top = (item.y - line / 2)
                .clamp(
                  next,
                  math.max(next, box.maxHeight - (items.length - i) * line),
                )
                .toDouble();
            next = top + line;
            final value = values[item.index];
            final number = value.toStringAsFixed(
              value == value.roundToDouble() ? 0 : 2,
            );
            final percent = 100 * value / total;
            final fraction = percent.toStringAsFixed(
              percent == percent.roundToDouble() ? 0 : 1,
            );
            labels.add(
              Positioned(
                left: side == 0 ? 0 : middle + radius + 3,
                top: top,
                width: sideWidth,
                height: line,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => onSelect!(item.index),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: side == 0
                        ? Alignment.centerRight
                        : Alignment.centerLeft,
                    child: Text(
                      '$number ($fraction%)',
                      style: TextStyle(
                        color: colors[item.index],
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ),
            );
          }
        }
        return Stack(
          children: [
            Positioned.fill(child: pie),
            ...labels,
          ],
        );
      },
    );
  }
}
