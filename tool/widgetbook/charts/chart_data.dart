import 'dart:math' as math;

import 'package:crubik/features/practice/application/practice_controller.dart';
import 'package:crubik/features/practice/domain/solve_analysis.dart';
import 'package:crubik/features/practice/domain/solve_average.dart';
import 'package:crubik/features/practice/domain/solve_record.dart';

import 'chart_config.dart';

double? _mean(Iterable<double?> numbers) {
  final values = numbers.whereType<double>().toList();
  return values.isEmpty ? null : values.reduce((a, b) => a + b) / values.length;
}

double? _seconds(Duration? duration) =>
    duration == null ? null : duration.inMicroseconds / 1000000;

class PreviewResult {
  const PreviewResult(
    this.source,
    this.position,
    this.anchor,
    this.members,
    this.retained, {
    this.average,
  });

  final ChartSource source;
  final int position;
  final SolveRecord anchor;
  final List<SolveRecord> members;
  final List<SolveRecord> retained;
  final SolveAverageRecord? average;

  DateTime get date => anchor.createdAt.toLocal();
  double? get time => average == null
      ? (anchor.hasVerifiedTime ? _seconds(anchor.elapsed) : null)
      : _seconds(average!.elapsed);
  String get label => '${source.label} #$position';
  String get resultLabel =>
      time?.toStringAsFixed(2) ??
      ((average?.status == SolveAverageStatus.dnf || anchor.outcome.isFailure)
          ? 'DNF'
          : 'Result unavailable');
}

class PlotSeries {
  const PlotSeries(this.label, this.values, this.contributors, this.colorIndex);

  final String label;
  final List<double?> values;
  final List<List<PreviewResult>> contributors;
  final int colorIndex;
}

class PlotData {
  const PlotData({
    required this.labels,
    required this.series,
    required this.unit,
    required this.grouping,
    this.bucketRanges = const [],
  });

  final List<String> labels;
  final List<PlotSeries> series;
  final String unit;
  final String grouping;
  final List<String> bucketRanges;

  bool get isEmpty =>
      series.every((item) => item.values.every((value) => value == null));
}

typedef ResolvedPreviewRange = ({
  DateTime start,
  DateTime end,
  int minPosition,
  int maxPosition,
});
typedef _Point = ({PreviewResult result, double value});
typedef _Part = ({PreviewSeries series, String label, int color});

// The preview uses the existing history and official Ao window calculation.
// It is deliberately local to Widgetbook and does not change session storage.
class PreviewChartData {
  PreviewChartData(this.practice) {
    solves = practice.solves.reversed.toList();
    results = {for (final source in ChartSource.values) source: []};
    for (final (index, solve) in solves.indexed) {
      results[ChartSource.single]!.add(
        PreviewResult(ChartSource.single, index + 1, solve, [solve], [solve]),
      );
      if (!solve.isAverageEligible) continue;
      for (final (source, kind) in [
        (ChartSource.ao5, SolveAverageKind.ao5),
        (ChartSource.ao12, SolveAverageKind.ao12),
        (ChartSource.ao100, SolveAverageKind.ao100),
      ]) {
        final window = SolveAverageWindow.calculate(
          kind,
          solves.take(index + 1).toList().reversed.toList(),
        );
        if (window == null) continue;
        results[source]!.add(
          PreviewResult(
            source,
            index + 1,
            solve,
            window.solves,
            window.includedSolves,
            average: window.record,
          ),
        );
      }
    }
  }

  final PracticeController practice;
  late final List<SolveRecord> solves;
  late final Map<ChartSource, List<PreviewResult>> results;

  DateTime get firstDate =>
      solves.isEmpty ? lastDate : solves.first.createdAt.toLocal();
  DateTime get lastDate =>
      solves.isEmpty ? DateTime(2026, 12, 21) : solves.last.createdAt.toLocal();

  List<String> get methodSteps {
    final names = <String>[];
    for (final kind in practice.selectedSession.method.stages) {
      final name = kind.shortLabel;
      if (name.startsWith('F2L ')) {
        if (!names.contains('F2L')) names.add('F2L');
      } else {
        names.add(name);
      }
    }
    return names;
  }

  List<String> get segments => [
    'Entire solve',
    'Inspection',
    'Method breakdown',
    if (methodSteps.contains('F2L')) 'All F2L pairs',
    ...practice.selectedSession.method.stages.map((step) => step.shortLabel),
  ];

  DateTime get referenceDate =>
      DateTime.now().isBefore(lastDate) ? lastDate : DateTime.now();

  ResolvedPreviewRange resolveRange(PreviewRange range) {
    final today = _day(referenceDate);
    final first = _day(firstDate);
    int? position(RangeBound bound) => switch (bound.kind) {
      RangeBoundKind.solve => bound.count,
      RangeBoundKind.recent => math.max(1, solves.length - bound.count + 1),
      RangeBoundKind.first => 1,
      _ => null,
    };
    DateTime date(RangeBound bound) {
      final index = position(bound);
      if (index != null && solves.isNotEmpty) {
        return _day(
          solves[(index - 1).clamp(0, solves.length - 1)].createdAt.toLocal(),
        );
      }
      return switch (bound.kind) {
        RangeBoundKind.now => today,
        RangeBoundKind.date => _day(bound.date ?? today),
        RangeBoundKind.relative => _ago(
          today,
          bound.count.clamp(0, 10000),
          bound.unit,
        ),
        _ => first,
      };
    }

    final start = date(range.from);
    final endDate = date(range.to);
    return (
      start: start.isBefore(first) ? first : start,
      end: DateTime(endDate.year, endDate.month, endDate.day + 1),
      minPosition: position(range.from) ?? 1,
      maxPosition: position(range.to) ?? solves.length,
    );
  }

  List<SolveStageAnalysis>? _steps(SolveRecord solve, String segment) {
    final analysis = practice.analysisForCached(solve.id);
    if (analysis == null ||
        !analysis.supportsStepAverages ||
        !solve.hasVerifiedTime ||
        !solve.method.matches(practice.selectedSession.method)) {
      return null;
    }
    final steps = analysis.stages
        .where(
          (step) => switch (segment) {
            'Entire solve' => true,
            'All F2L pairs' || 'F2L' => step.kind.shortLabel.startsWith('F2L '),
            _ => step.kind.shortLabel == segment,
          },
        )
        .toList();
    return steps.isEmpty ? null : steps;
  }

  double? _single(SolveRecord solve, PreviewSeries spec) {
    if (spec.metric == ChartMetric.attempts) return 1;
    if (!solve.hasVerifiedTime) return null;
    if (spec.segment == 'Inspection') {
      return spec.metric == ChartMetric.time
          ? _seconds(solve.inspectionElapsed)
          : null;
    }
    if (spec.segment == 'Entire solve' &&
        spec.component == ChartComponent.full) {
      if (spec.metric == ChartMetric.time) return _seconds(solve.elapsed);
      if (spec.metric == ChartMetric.turns) {
        return solve.isMoveCountReliable ? solve.moveCount.toDouble() : null;
      }
      if (spec.metric == ChartMetric.tps) return solve.turnsPerSecond;
    }
    final steps = _steps(solve, spec.segment);
    if (steps == null) return null;
    if (spec.metric == ChartMetric.skipped) {
      return steps.where((step) => step.skipped).length.toDouble();
    }
    if (spec.metric == ChartMetric.regrips) {
      if (steps.any((step) => step.regripCount == null && !step.skipped)) {
        return null;
      }
      return steps.fold<double>(
        0,
        (total, step) => total + (step.regripCount ?? 0),
      );
    }
    final turns = steps.fold<int>(
      0,
      (total, step) => total + step.moves.length,
    );
    if (spec.metric == ChartMetric.turns) return turns.toDouble();
    final times = steps
        .map(
          (step) => step.skipped
              ? 0.0
              : _seconds(switch (spec.component) {
                  ChartComponent.full => step.stepTime,
                  ChartComponent.recognition => step.recognitionTime,
                  ChartComponent.execution => step.executionTime,
                }),
        )
        .toList();
    if (times.any((value) => value == null)) return null;
    final duration = times.whereType<double>().fold<double>(0, (a, b) => a + b);
    return spec.metric == ChartMetric.tps
        ? (duration > 0 ? turns / duration : null)
        : duration;
  }

  double? _measure(PreviewResult result, PreviewSeries spec) {
    if (spec.metric == ChartMetric.time &&
        spec.segment == 'Entire solve' &&
        spec.component == ChartComponent.full) {
      return result.time;
    }
    if (result.average != null &&
        spec.segment != 'Entire solve' &&
        !result.anchor.method.matches(practice.selectedSession.method)) {
      return null;
    }
    return _mean(result.retained.map((solve) => _single(solve, spec)));
  }

  bool _matches(PreviewResult result, List<PreviewFilter> filters, bool any) {
    if (filters.isEmpty) return true;
    bool matches(PreviewFilter filter) {
      bool compare(PreviewResult value) {
        if (filter.field == 'Outcome') {
          final outcome = value.average == null
              ? value.anchor.outcome.name
              : value.average!.status.name;
          return filter.operator == '≠'
              ? outcome != filter.value
              : outcome == filter.value;
        }
        if (filter.field == 'Recorded method') {
          final method = value.anchor.method.displayName;
          return filter.operator == '≠'
              ? method != filter.value
              : method == filter.value;
        }
        if (filter.field.endsWith(' skipped')) {
          final segment = filter.field.replaceFirst(' skipped', '');
          if (segment != 'Steps') {
            final metric = _measure(
              value,
              PreviewSeries(metric: ChartMetric.skipped, segment: segment),
            );
            if (metric == null) return false;
            return (metric > 0) == (filter.value == 'true');
          }
        }
        final metric = switch (filter.field) {
          'Solve time' || 'Inspection time' => ChartMetric.time,
          'TPS' => ChartMetric.tps,
          'Turns' => ChartMetric.turns,
          'Regrips' => ChartMetric.regrips,
          _ => ChartMetric.skipped,
        };
        final number = _measure(
          value,
          PreviewSeries(
            metric: metric,
            segment: filter.field == 'Inspection time'
                ? 'Inspection'
                : 'Entire solve',
          ),
        );
        if (filter.operator == 'Is missing') return number == null;
        if (filter.operator == 'Is available') return number != null;
        final threshold = double.tryParse(filter.value);
        if (number == null || threshold == null) return false;
        return switch (filter.operator) {
          '<' => number < threshold,
          '≤' => number <= threshold,
          '>' => number > threshold,
          '≥' => number >= threshold,
          '≠' => number != threshold,
          _ => number == threshold,
        };
      }

      return filter.allMembers
          ? result.members.every(
              (solve) => compare(
                PreviewResult(ChartSource.single, 0, solve, [solve], [solve]),
              ),
            )
          : compare(result);
    }

    return any ? filters.any(matches) : filters.every(matches);
  }

  List<_Point> _points(
    _Part part,
    PreviewChart chart,
    ResolvedPreviewRange range,
  ) => [
    for (final result in results[part.series.source]!)
      if (result.position >= range.minPosition &&
          result.position <= range.maxPosition &&
          !result.date.isBefore(range.start) &&
          result.date.isBefore(range.end) &&
          _matches(result, chart.filters, chart.matchAny) &&
          _matches(result, part.series.filters, part.series.matchAny))
        if (_measure(result, part.series) case final double value)
          (result: result, value: value),
  ];

  PlotData evaluate(PreviewChart chart, PreviewRange dashboardRange) {
    if (solves.isEmpty) {
      return PlotData(
        labels: const [],
        series: const [],
        unit: chart.series.first.metric.unit,
        grouping: chart.grouping.label,
      );
    }
    final range = resolveRange(
      chart.range.inheritsDashboard ? dashboardRange : chart.range,
    );
    final parts = <_Part>[
      for (final (index, spec) in chart.series.indexed)
        if (spec.visible)
          if (spec.segment == 'Method breakdown')
            for (final (stepIndex, step) in methodSteps.indexed)
              (
                series: spec.copy()..segment = step,
                label: step,
                color: stepIndex,
              )
          else
            (
              series: spec,
              label: chart.series.length == 1 ? spec.metric.label : spec.label,
              color:
                  chart.series.length == 2 &&
                      chart.kind == ChartKind.stacked &&
                      spec.component != ChartComponent.full
                  ? (spec.component == ChartComponent.recognition ? 2 : 1)
                  : index,
            ),
    ];
    var points = [for (final part in parts) _points(part, chart, range)];
    if ((chart.kind == ChartKind.stacked || chart.kind == ChartKind.pie) &&
        parts.length > 1) {
      // Only stack parts measured for the same attempt or window.
      final common = points.first
          .map((point) => point.result.anchor.id)
          .toSet();
      for (final values in points.skip(1)) {
        common.retainAll(values.map((point) => point.result.anchor.id).toSet());
      }
      points = [
        for (final values in points)
          values
              .where((point) => common.contains(point.result.anchor.id))
              .toList(),
      ];
    }
    if (chart.grouping == ChartGrouping.buckets) {
      return _buckets(parts, points, chart.bucketWidth);
    }
    var grouping = chart.grouping;
    if (grouping == ChartGrouping.auto) {
      final counts = <DateTime, int>{};
      for (final point in points.firstOrNull ?? <_Point>[]) {
        final day = _day(point.result.date);
        counts[day] = (counts[day] ?? 0) + 1;
      }
      final days = math.max(1, range.end.difference(range.start).inDays);
      final active = counts.values.toList()..sort();
      final median = active.isEmpty ? 0 : active[active.length ~/ 2];
      grouping = days <= 7 || (active.length * 2 >= days && median >= 3)
          ? ChartGrouping.day
          : ChartGrouping.week;
    }
    if (chart.kind == ChartKind.pie) grouping = ChartGrouping.period;
    String key(PreviewResult result) => grouping == ChartGrouping.attempt
        ? '${result.position}'
        : grouping == ChartGrouping.period
        ? 'Period'
        : _calendar(result.date, grouping).toIso8601String();
    final keys = <String>{
      for (final values in points)
        for (final point in values) key(point.result),
    };
    if (grouping == ChartGrouping.attempt) {
      for (final result in results[ChartSource.single]!) {
        if (result.position >= range.minPosition &&
            result.position <= range.maxPosition &&
            !result.date.isBefore(range.start) &&
            result.date.isBefore(range.end)) {
          keys.add('${result.position}');
        }
      }
    } else if (grouping != ChartGrouping.period) {
      var date = _calendar(range.start, grouping);
      while (date.isBefore(range.end)) {
        keys.add(date.toIso8601String());
        date = _nextCalendar(date, grouping);
      }
    }
    final orderedKeys = keys.toList()
      ..sort(
        grouping == ChartGrouping.attempt
            ? (a, b) => int.parse(a).compareTo(int.parse(b))
            : null,
      );
    final series = [
      for (final (index, part) in parts.indexed)
        _aggregate(
          part,
          points[index],
          orderedKeys,
          key,
          grouping,
          chart,
          range,
        ),
    ];
    return PlotData(
      labels: [
        for (final label in orderedKeys)
          grouping == ChartGrouping.attempt
              ? '#$label'
              : grouping == ChartGrouping.period
              ? 'Period'
              : shortDate(DateTime.parse(label)),
      ],
      series: series,
      unit: chart.statistic == ChartStatistic.perDay
          ? 'attempts/day'
          : parts.firstOrNull?.series.metric.unit ?? '',
      grouping: chart.grouping == ChartGrouping.auto
          ? 'Auto (${grouping.label})'
          : grouping.label,
    );
  }

  PlotSeries _aggregate(
    _Part part,
    List<_Point> points,
    List<String> keys,
    String Function(PreviewResult) key,
    ChartGrouping grouping,
    PreviewChart chart,
    ResolvedPreviewRange range,
  ) {
    final groups = <String, List<_Point>>{};
    for (final point in points) {
      (groups[key(point.result)] ??= []).add(point);
    }
    final values = <double?>[];
    final contributors = <List<PreviewResult>>[];
    for (final key in keys) {
      final items = groups[key] ?? <_Point>[];
      if (chart.statistic == ChartStatistic.perDay) {
        final start = grouping == ChartGrouping.period
            ? range.start
            : DateTime.parse(key);
        final end = grouping == ChartGrouping.period
            ? range.end
            : _nextCalendar(start, grouping);
        final from = start.isBefore(range.start) ? range.start : start;
        final to = end.isAfter(range.end) ? range.end : end;
        values.add(items.length / math.max(1, to.difference(from).inDays));
      } else if (chart.statistic == ChartStatistic.count) {
        values.add(items.length.toDouble());
      } else if (items.isEmpty) {
        values.add(null);
      } else if (grouping == ChartGrouping.attempt ||
          part.series.source != ChartSource.single ||
          chart.statistic == ChartStatistic.last) {
        values.add(items.last.value);
      } else if (chart.statistic == ChartStatistic.sum) {
        values.add(
          items.fold<double>(0, (total, point) => total + point.value),
        );
      } else {
        values.add(_mean(items.map((point) => point.value)));
      }
      contributors.add([for (final point in items) point.result]);
    }
    return PlotSeries(part.label, values, contributors, part.color);
  }

  PlotData _buckets(
    List<_Part> parts,
    List<List<_Point>> points,
    double? fixedWidth,
  ) {
    final values =
        points.expand((list) => list.map((point) => point.value)).toList()
          ..sort();
    if (values.isEmpty) {
      return const PlotData(
        labels: [],
        series: [],
        unit: 'attempts',
        grouping: 'Value buckets',
      );
    }
    final integer = parts.every(
      (part) =>
          [
            ChartMetric.turns,
            ChartMetric.regrips,
            ChartMetric.skipped,
            ChartMetric.attempts,
          ].contains(part.series.metric) &&
          part.series.source == ChartSource.single,
    );
    final widths = <double>[
      if (!integer) ...[0.1, 0.2, 0.5],
      1,
      2,
      5,
      10,
      20,
      30,
      60,
      120,
    ];
    final median =
        (values[(values.length - 1) ~/ 2] + values[values.length ~/ 2]) / 2;
    final low = values[(values.length * .05).ceil() - 1];
    final high = values[(values.length * .95).ceil() - 1];
    double fine =
        fixedWidth ??
        widths.lastWhere(
          (width) => width <= median / 30,
          orElse: () => widths.first,
        );
    double coarse() => widths.firstWhere(
      (width) => width >= fine * 10,
      orElse: () => widths.last,
    );
    double start = 0;
    double end = 0;
    if (fixedWidth != null) {
      start = (values.first / fine).floor() * fine;
      end = (values.last / fine).floor() * fine + fine;
    } else {
      var wide = coarse();
      final lower = median > 0
          ? low.clamp(median / 2, median * 2).toDouble()
          : low;
      final upper = median > 0
          ? high.clamp(median / 2, median * 2).toDouble()
          : high;
      while (true) {
        start = (lower / wide).floor() * wide;
        end = math.max(start + wide, (upper / wide).ceil() * wide);
        if ((end - start) / fine <= 40) break;
        if (fine == widths.last) {
          start = math.max(0, ((median / fine).floor() - 20) * fine);
          end = start + 40 * fine;
          break;
        }
        fine = widths[widths.indexOf(fine) + 1];
        wide = coarse();
      }
    }
    final boundaries = <double>[];
    final wide = coarse();
    if (fixedWidth == null && values.first < start) {
      boundaries.addAll([
        0,
        math.max(0, start - 2 * wide),
        math.max(0, start - wide),
      ]);
    }
    for (
      var index = 0;
      index <= math.min(100, ((end - start) / fine).round());
      index++
    ) {
      boundaries.add(start + index * fine);
    }
    if (fixedWidth == null && values.last >= end) {
      boundaries.addAll([end + wide, end + 2 * wide]);
    }
    boundaries.add(double.infinity);
    final edges = boundaries.toSet().toList()..sort();
    final buckets = [
      for (var index = 0; index < edges.length - 1; index++)
        (edges[index], edges[index + 1]),
    ];
    bool contains(_Point point, (double, double) bucket) =>
        point.value >= bucket.$1 - 1e-9 && point.value < bucket.$2 - 1e-9;
    final used = buckets
        .where((bucket) => values.last >= bucket.$1 && values.first < bucket.$2)
        .toList();
    String number(double value) => value == value.roundToDouble()
        ? value.toStringAsFixed(0)
        : value.toStringAsFixed(1);
    final ranges = [
      for (final bucket in used)
        bucket.$2.isInfinite
            ? '≥${number(bucket.$1)}'
            : '${number(bucket.$1)}–${number(bucket.$2)}',
    ];
    return PlotData(
      labels: [
        for (final bucket in used)
          bucket.$2.isInfinite ? '≥${number(bucket.$1)}' : number(bucket.$1),
      ],
      bucketRanges: ranges,
      series: [
        for (final (index, part) in parts.indexed)
          PlotSeries(
            part.label,
            [
              for (final bucket in used)
                points[index]
                    .where((point) => contains(point, bucket))
                    .length
                    .toDouble(),
            ],
            [
              for (final bucket in used)
                [
                  for (final point in points[index])
                    if (contains(point, bucket)) point.result,
                ],
            ],
            part.color,
          ),
      ],
      unit: 'results',
      grouping: fixedWidth == null
          ? 'Auto · ${number(fine)} / ${number(wide)} ${parts.first.series.metric.unit}'
          : 'Fixed · ${number(fine)} ${parts.first.series.metric.unit}',
    );
  }
}

DateTime _day(DateTime date) => DateTime(date.year, date.month, date.day);
DateTime _ago(DateTime date, int count, RelativeUnit unit) {
  if (unit == RelativeUnit.days || unit == RelativeUnit.weeks) {
    return DateTime(
      date.year,
      date.month,
      date.day - count * (unit == RelativeUnit.weeks ? 7 : 1),
    );
  }
  final month = DateTime(
    date.year,
    date.month - count * (unit == RelativeUnit.years ? 12 : 1),
    1,
  );
  return DateTime(
    month.year,
    month.month,
    math.min(date.day, DateTime(month.year, month.month + 1, 0).day),
  );
}

DateTime _calendar(DateTime value, ChartGrouping grouping) {
  final date = _day(value);
  return switch (grouping) {
    ChartGrouping.week => DateTime(
      date.year,
      date.month,
      date.day - date.weekday + 1,
    ),
    ChartGrouping.month => DateTime(date.year, date.month),
    _ => date,
  };
}

DateTime _nextCalendar(DateTime date, ChartGrouping grouping) =>
    switch (grouping) {
      ChartGrouping.week => DateTime(date.year, date.month, date.day + 7),
      ChartGrouping.month => DateTime(date.year, date.month + 1),
      _ => DateTime(date.year, date.month, date.day + 1),
    };
