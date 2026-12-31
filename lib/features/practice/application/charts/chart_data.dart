import 'dart:math' as math;

import 'package:flutter/foundation.dart' show visibleForTesting;

import 'package:crubik/features/practice/application/practice_controller.dart';
import 'package:crubik/features/practice/domain/solve_analysis.dart';
import 'package:crubik/features/practice/domain/solve_average.dart';
import 'package:crubik/features/practice/domain/solve_method.dart';
import 'package:crubik/features/practice/domain/solve_record.dart';

import 'chart_config.dart';
import 'dashboard_preferences.dart';

double? _mean(Iterable<double?> numbers) {
  final values = numbers.whereType<double>().toList();
  return values.isEmpty ? null : values.reduce((a, b) => a + b) / values.length;
}

double _medianOfSorted(List<num> values) =>
    (values[(values.length - 1) ~/ 2] + values[values.length ~/ 2]) / 2;

double? _seconds(Duration? duration) =>
    duration == null ? null : duration.inMicroseconds / 1000000;

class ChartResult {
  ChartResult(
    this.source,
    this.position,
    this.anchor, {
    this.average,
    this.sourcePosition,
    this.readWindow,
  });

  final ChartSource source;
  final int position;
  final SolveRecord anchor;
  final SolveAverageRecord? average;
  final int? sourcePosition;
  final SolveAverageWindow? Function()? readWindow;
  late final _window = readWindow?.call();

  List<SolveRecord> get members => _window?.solves ?? [anchor];
  List<SolveRecord> get retained => _window?.includedSolves ?? [anchor];

  late final DateTime date = anchor.createdAt.toLocal();
  // A valid trimmed average may end on a DNF, so use the window's outcome.
  bool get isDnf => average == null
      ? anchor.outcome.isFailure
      : average!.status == SolveAverageStatus.dnf;

  double? get time => average == null
      ? (anchor.hasVerifiedTime ? _seconds(anchor.elapsed) : null)
      : _seconds(average!.elapsed);
  String get label => '${source.label} #${sourcePosition ?? position}';
  String get resultLabel =>
      average == null && anchor.outcome == SolveOutcome.dns
      ? 'DNS'
      : time?.toStringAsFixed(2) ?? (isDnf ? 'DNF' : 'Result unavailable');
}

class PlotSeries {
  const PlotSeries(this.label, this.values, this.contributors, this.colorIndex);

  final String label;
  final List<double?> values;
  final List<List<ChartResult>> contributors;
  final int colorIndex;
}

class PlotData {
  const PlotData({
    required this.labels,
    required this.series,
    required this.unit,
    required this.grouping,
    this.bucketRanges = const [],
    this.weekRanges = const [],
  });

  final List<String> labels;
  final List<PlotSeries> series;
  final String unit;
  final String grouping;
  final List<String> bucketRanges;
  final List<String> weekRanges;

  bool get isEmpty =>
      series.every((item) => item.values.every((value) => value == null));
}

typedef ResolvedChartRange = ({
  DateTime start,
  DateTime end,
  int minPosition,
  int maxPosition,
});
typedef _Point = ({ChartResult result, double? value});
typedef _Part = ({ChartSeries series, String label, int color, bool byStep});
typedef _StageMetrics = ({
  String name,
  bool skipped,
  double? recognition,
  double? execution,
  double? time,
  int? regrips,
  int turns,
});

class ChartData {
  ChartData(this._practice, {DateTime? now, ChartData? previous})
    : method = _practice.selectedSession.method,
      referenceDate = (now ?? DateTime.now()).toLocal() {
    _analysisRevision = _practice.analysisRevision;
    solves = _practice.solves.reversed.toList();
    // Only an unchanged chronological prefix preserves earlier rolling windows.
    previous?._syncAnalysis();
    if (previous != null &&
        previous.method.matches(method) &&
        identical(previous._practice, _practice) &&
        previous.solves.length < solves.length &&
        previous.solves.indexed.every(
          (entry) => identical(entry.$2, solves[entry.$1]),
        )) {
      _measurements.addAll(previous._measurements);
      _metrics.addAll(previous._metrics);
    }
    results = {for (final source in ChartSource.values) source: []};
    final byId = <String, ChartResult>{};
    final eligibleIndex = <String, int>{};
    final eligible = <SolveRecord>[];
    for (final (index, solve) in solves.indexed) {
      final result = ChartResult(ChartSource.single, index + 1, solve);
      results[ChartSource.single]!.add(result);
      byId[solve.id] = result;
      if (solve.isAverageEligible) {
        eligibleIndex[solve.id] = eligible.length;
        eligible.add(solve);
      }
    }

    for (final kind in SolveAverageKind.values) {
      final source = ChartSource.values[kind.index + 1];
      final averages = _practice.averagesFor(kind).reversed;
      for (final (index, average) in averages.indexed) {
        final anchor = byId[average.endSolveId];
        final end = eligibleIndex[average.endSolveId];
        if (anchor == null || end == null || end + 1 < kind.windowSize) {
          continue;
        }
        results[source]!.add(
          ChartResult(
            source,
            anchor.position,
            anchor.anchor,
            average: average,
            sourcePosition: index + 1,
            readWindow: () => SolveAverageWindow.calculate(
              kind,
              eligible
                  .sublist(end + 1 - kind.windowSize, end + 1)
                  .reversed
                  .toList(),
            ),
          ),
        );
      }
    }
  }

  /// Transfers reusable rolling metrics before releasing the old snapshot.
  factory ChartData.refresh(
    PracticeController practice, {
    ChartData? previous,
    DateTime? now,
  }) {
    final next = ChartData(practice, now: now, previous: previous);
    previous?.dispose();
    return next;
  }

  @visibleForTesting
  int get cachedMetricCount =>
      _metrics.values.fold<int>(0, (total, entries) => total + entries.length);

  final PracticeController _practice;
  late int _analysisRevision;

  void _syncAnalysis() {
    if (_analysisRevision == _practice.analysisRevision) return;
    _analysisRevision = _practice.analysisRevision;
    _measurements.clear();
    _plots.clear();
    _metrics.clear();
  }

  final SolveMethodConfig method;
  final DateTime referenceDate;
  late final List<SolveRecord> solves;
  late final Map<ChartSource, List<ChartResult>> results;
  final _measurements = <String, List<_StageMetrics>?>{};
  final _pending = <String, Future<void>>{};
  bool _disposed = false;

  DateTime get firstDate =>
      solves.isEmpty ? lastDate : solves.first.createdAt.toLocal();
  DateTime get lastDate =>
      solves.isEmpty ? referenceDate : solves.last.createdAt.toLocal();

  List<String> get methodSteps {
    final names = <String>[];
    for (final kind in method.stages) {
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
    ...method.stages.map((step) => step.shortLabel),
  ];

  ResolvedChartRange resolveRange(ChartRange range) {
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
        RangeBoundKind.relative => _relativeBoundary(
          today,
          bound,
          inclusive:
              identical(bound, range.from) &&
              range.to.kind == RangeBoundKind.now,
        ),
        _ => first,
      };
    }

    final start = date(range.from);
    final endDate =
        range.from.kind == RangeBoundKind.recent &&
            range.to.kind == RangeBoundKind.now &&
            solves.isNotEmpty
        ? date(RangeBound(RangeBoundKind.solve, count: solves.length))
        : date(range.to);
    return (
      start: start.isBefore(first) ? first : start,
      end: DateTime(endDate.year, endDate.month, endDate.day + 1),
      minPosition: position(range.from) ?? 1,
      maxPosition: position(range.to) ?? solves.length,
    );
  }

  bool _isInRange(ChartResult result, ResolvedChartRange range) =>
      result.position >= range.minPosition &&
      result.position <= range.maxPosition &&
      !result.date.isBefore(range.start) &&
      result.date.isBefore(range.end);

  bool needsStepData(ChartDefinition chart) {
    bool needsSteps(ChartFilter filter) =>
        (filter.children?.any(needsSteps) ?? false) ||
        filter.field == 'Steps skipped' ||
        filter.field == 'Telemetry' ||
        filter.field == 'Regrips' ||
        ChartFilter.isStepFlag(filter.field);
    return chart.filters.any(needsSteps) ||
        chart.series
            .where((series) => series.visible)
            .any(
              (series) =>
                  series.filters.any(needsSteps) || _usesStepData(series),
            );
  }

  /// Read evidence only for visible results and, for averages, the earlier
  /// members of those windows. The dashboard never loads raw history in bulk.
  Future<void> loadStepData(
    ChartDefinition chart,
    ChartRange dashboardRange,
  ) async {
    _syncAnalysis();
    if (!needsStepData(chart)) return;
    final range = resolveRange(
      chart.range.inheritsDashboard ? dashboardRange : chart.range,
    );
    final eligible = <String, SolveRecord>{};
    for (final source
        in chart.series
            .where((series) => series.visible)
            .map((series) => series.source)
            .toSet()) {
      for (final result in results[source]!) {
        if (!_isInRange(result, range)) continue;
        for (final solve in result.members) {
          if (solve.hasVerifiedTime &&
              solve.method.matches(method) &&
              (solve.hasRecording || solve.hasUsableStepAnalysis) &&
              !_measurements.containsKey(solve.id)) {
            eligible[solve.id] = solve;
          }
        }
      }
    }

    final candidates = eligible.values.toList(growable: false);
    for (var start = 0; start < candidates.length && !_disposed; start += 8) {
      await Future.wait(candidates.skip(start).take(8).map(_loadMeasurement));
    }
  }

  Future<void> _loadMeasurement(SolveRecord solve) async {
    if (_measurements.containsKey(solve.id)) return;
    await _pending.putIfAbsent(solve.id, () async {
      try {
        final analysis = await _practice.analysisForChart(solve);
        if (!_disposed) {
          _measurements[solve.id] = _stageMetrics(analysis);
          _plots.clear();
          _metrics.clear();
        }
      } finally {
        _pending.remove(solve.id);
      }
    });
  }

  void dispose() {
    _disposed = true;
    _plots.clear();
    _metrics.clear();
  }

  List<_StageMetrics>? _stageMetrics(SolveAnalysis? analysis) =>
      analysis == null || !analysis.supportsStepAverages
      ? null
      : [
          for (final step in analysis.stages)
            (
              name: step.kind.shortLabel,
              skipped: step.skipped,
              recognition: _seconds(step.recognitionTime),
              execution: _seconds(step.executionTime),
              time: _seconds(step.stepTime),
              regrips: step.regripCount,
              turns: step.moves.length,
            ),
        ];

  List<_StageMetrics>? _steps(SolveRecord solve, String segment) {
    if (!solve.hasVerifiedTime || !solve.method.matches(method)) return null;
    final analysis = _measurements.containsKey(solve.id)
        ? _measurements[solve.id]
        : _stageMetrics(_practice.analysisForCached(solve.id));
    if (analysis == null) return null;
    final steps = analysis
        .where(
          (step) => switch (segment) {
            'Entire solve' => true,
            'All F2L pairs' || 'F2L' => step.name.startsWith('F2L '),
            _ => step.name == segment,
          },
        )
        .toList();
    return steps.isEmpty ? null : steps;
  }

  double? _single(SolveRecord solve, ChartSeries spec) {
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
        return solve
            .measuredTurnCountFor(_practice.analysisForCached(solve.id))
            ?.toDouble();
      }
      if (spec.metric == ChartMetric.tps) {
        return solve.turnsPerSecondFor(_practice.analysisForCached(solve.id));
      }
    }
    final steps = _steps(solve, spec.segment);
    if (steps == null) return null;
    if (spec.metric == ChartMetric.skipped) {
      return steps.where((step) => step.skipped).length.toDouble();
    }
    if (spec.metric == ChartMetric.regrips) {
      if (steps.any((step) => step.regrips == null && !step.skipped)) {
        return null;
      }
      return steps.fold<double>(
        0,
        (total, step) => total + (step.regrips ?? 0),
      );
    }
    final turns = steps.fold<int>(0, (total, step) => total + step.turns);
    if (spec.metric == ChartMetric.turns) return turns.toDouble();
    final times = steps
        .map(
          (step) => step.skipped
              ? 0.0
              : switch (spec.component) {
                  ChartComponent.full => step.time,
                  ChartComponent.recognition => step.recognition,
                  ChartComponent.execution => step.execution,
                },
        )
        .toList();
    if (times.any((value) => value == null)) return null;
    final duration = times.whereType<double>().fold<double>(0, (a, b) => a + b);
    return spec.metric == ChartMetric.tps
        ? (duration > 0 ? turns / duration : null)
        : duration;
  }

  final _metrics =
      <
        (ChartSource, ChartMetric, String, ChartComponent),
        Map<String, double?>
      >{};

  double? _measure(ChartResult result, ChartSeries spec) {
    final key = (result.source, spec.metric, spec.segment, spec.component);
    if (!_metrics.containsKey(key) && _metrics.length >= 32) {
      _metrics.remove(_metrics.keys.first);
    }
    final values = _metrics.putIfAbsent(key, () => {});
    return values.putIfAbsent(
      result.anchor.id,
      () => _computeMetric(result, spec),
    );
  }

  bool _usesStepData(ChartSeries spec) =>
      spec.metric == ChartMetric.skipped ||
      spec.metric == ChartMetric.regrips ||
      spec.component != ChartComponent.full ||
      (spec.segment != 'Entire solve' && spec.segment != 'Inspection');

  bool _isSolveTime(ChartSeries spec) =>
      spec.metric == ChartMetric.time &&
      spec.segment == 'Entire solve' &&
      spec.component == ChartComponent.full;

  double? _computeMetric(ChartResult result, ChartSeries spec) {
    if (_isSolveTime(spec)) return result.time;
    if (result.average != null &&
        _usesStepData(spec) &&
        !result.anchor.method.matches(method)) {
      return null;
    }
    return _mean(result.retained.map((solve) => _single(solve, spec)));
  }

  bool _matches(ChartResult result, List<ChartFilter> filters, bool any) {
    if (filters.isEmpty) return true;
    bool matches(ChartFilter filter) {
      if (filter.rankFilter != null) return true;
      if (filter.children case final children?) {
        return _matches(result, children, filter.any);
      }
      bool compare(ChartResult value) {
        if (filter.field == 'Verified time' || filter.field == 'Telemetry') {
          final present = filter.field == 'Verified time'
              ? value.average == null
                    ? value.anchor.isAverageEligible
                    : value.average!.status != SolveAverageStatus.unavailable
              : value.retained.any(
                  (solve) => _measurements.containsKey(solve.id)
                      ? solve.hasVerifiedTime && _measurements[solve.id] != null
                      : solve.canContributeStepData(
                          _practice.analysisForCached(solve.id),
                        ),
                );
          return filter.operator == '≠'
              ? present != (filter.value == 'true')
              : present == (filter.value == 'true');
        }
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
        if (ChartFilter.isStepFlag(filter.field)) {
          final segment = filter.field.replaceFirst(' skipped', '');
          if (segment != 'Steps') {
            final metric = _measure(
              value,
              ChartSeries(metric: ChartMetric.skipped, segment: segment),
            );
            if (filter.operator == 'Is missing') return metric == null;
            if (filter.operator == 'Is available') return metric != null;
            if (metric == null) return false;
            final expected = filter.value == 'true';
            return (metric > 0) ==
                (filter.operator == '≠' ? !expected : expected);
          }
        }
        final metric = ChartFilter.numericMetrics[filter.field];
        if (metric == null) return false;
        final number = _measure(
          value,
          ChartSeries(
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
              (solve) => compare(ChartResult(ChartSource.single, 0, solve)),
            )
          : compare(result);
    }

    return any ? filters.any(matches) : filters.every(matches);
  }

  List<ChartResult> _matchingResults(
    _Part part,
    ChartDefinition chart,
    ResolvedChartRange range,
  ) {
    final spec = part.series;
    final matches = <ChartResult>[
      for (final result in results[spec.source]!)
        if (_isInRange(result, range) &&
            _matches(result, chart.filters, chart.matchAny) &&
            _matches(result, spec.filters, spec.matchAny))
          result,
    ];
    final ranks = {
      for (final rule in [...chart.filters, ...spec.filters])
        if (rule.rankFilter != null) rule.rankFilter!,
    };
    if (ranks.isEmpty) return matches;

    // Rank whole measurements, never individual slices of the same stack.
    final ranking = spec.copy();
    if (part.byStep) {
      ranking.segment = 'Entire solve';
    }
    final scores = <ChartResult, double>{};
    for (final result in matches) {
      final score = _measure(result, ranking);
      if (score != null && score.isFinite) scores[result] = score;
    }
    if (scores.isEmpty) return [];
    final sorted = scores.values.toList()..sort();
    final higherIsBetter = spec.metric == ChartMetric.tps;
    // Keep boundary ties. With fewer than twenty numeric results no tail is removed.
    final trim = sorted.length ~/ 20;
    final dropLow = ranks.contains(
      higherIsBetter ? QuickFilter.excludeWorst : QuickFilter.excludeBest,
    );
    final dropHigh = ranks.contains(
      higherIsBetter ? QuickFilter.excludeBest : QuickFilter.excludeWorst,
    );
    final lower = sorted[dropLow ? trim : 0];
    final upper = sorted[sorted.length - 1 - (dropHigh ? trim : 0)];
    return matches.where((result) {
      final score = scores[result];
      return score != null && score >= lower && score <= upper;
    }).toList();
  }

  List<List<_Point>> _breakdownPoints(
    List<_Part> parts,
    List<List<ChartResult>> matches,
  ) {
    final points = [for (final _ in parts) <_Point>[]];
    if (parts.isEmpty) return points;

    // All parts share a History source. Intersect filters, not measurements:
    // an incomplete final Ao must not promote an earlier, complete window.
    final common = matches.first.toSet();
    for (final results in matches.skip(1)) {
      common.retainAll(results.toSet());
    }

    // Overlapping Ao windows reuse many retained solves. Measure each
    // solve once per breakdown, without mixing samples from different charts.
    final samples = <SolveRecord, List<double?>>{};
    for (final result in common) {
      final values = result.average == null
          ? [for (final part in parts) _measure(result, part.series)]
          : _averageBreakdown(result, parts, samples);
      if (result.average == null && values.contains(null)) continue;
      for (final (index, value) in values.indexed) {
        points[index].add((result: result, value: value));
      }
    }
    return points;
  }

  List<double?> _averageBreakdown(
    ChartResult result,
    List<_Part> parts,
    Map<SolveRecord, List<double?>> samples,
  ) {
    // Full solve time can only stack with inspection. Retained finishes
    // alone cannot reproduce History's DNF status or centisecond rounding.
    if (parts.any((part) => _isSolveTime(part.series))) {
      final values = [for (final part in parts) _measure(result, part.series)];
      return values.contains(null) ? List.filled(parts.length, null) : values;
    }

    if (!result.anchor.method.matches(method) &&
        parts.any((part) => _usesStepData(part.series))) {
      return List.filled(parts.length, null);
    }
    final totals = List.filled(parts.length, 0.0);
    var count = 0;
    for (final solve in result.retained) {
      final values = samples.putIfAbsent(
        solve,
        () => [for (final part in parts) _single(solve, part.series)],
      );
      if (values.contains(null)) continue;
      for (final (index, value) in values.indexed) {
        totals[index] += value!;
      }
      count++;
    }
    return [for (final total in totals) count == 0 ? null : total / count];
  }

  // ChartData owns one history snapshot. Compare copies because quick controls
  // mutate the original definitions in place. Bound retention during editing.
  final _plots = <int, (DashboardProfile, PlotData)>{};

  PlotData evaluate(ChartDefinition chart, ChartRange dashboardRange) {
    _syncAnalysis();
    final settings = DashboardProfile(charts: [chart], range: dashboardRange);
    final key = identityHashCode(chart);
    final cached = _plots[key];
    if (cached != null && cached.$1.hasSameSettings(settings)) return cached.$2;
    final plot = _evaluate(chart, dashboardRange);
    if (_plots.length >= 16) _plots.remove(_plots.keys.first);
    _plots[key] = (settings.copy(), plot);
    return plot;
  }

  PlotData _evaluate(ChartDefinition chart, ChartRange dashboardRange) {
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
                byStep: true,
                label:
                    chart.series.length == 1 && spec.customName.trim().isEmpty
                    ? step
                    : '${chart.seriesName(index)} · $step',
                color: index * methodSteps.length + stepIndex,
              )
          else
            (
              series: spec,
              byStep: false,
              label: chart.series.length == 1 && spec.customName.trim().isEmpty
                  ? spec.metric.label
                  : chart.seriesName(index),
              color: chart.colorIndexFor(index),
            ),
    ];
    final matches = [
      for (final part in parts) _matchingResults(part, chart, range),
    ];
    final List<List<_Point>> points =
        chart.kind == ChartKind.stacked || chart.kind == ChartKind.pie
        ? _breakdownPoints(parts, matches)
        : [
            for (final (index, part) in parts.indexed)
              [
                for (final result in matches[index])
                  if (_measure(result, part.series) case final value?)
                    (result: result, value: value)
                  else if (chart.grouping != ChartGrouping.buckets &&
                      chart.statistic != ChartStatistic.count &&
                      (result.average != null ||
                          (chart.grouping == ChartGrouping.attempt &&
                              result.isDnf)))
                    (result: result, value: null),
              ],
          ];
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
      final days = math.max(1, _calendarDays(range.start, range.end));
      final active = counts.values.toList()..sort();
      grouping =
          days <= 7 ||
              (active.length * 2 >= days && _medianOfSorted(active) >= 3)
          ? ChartGrouping.day
          : ChartGrouping.week;
    }
    if (chart.kind == ChartKind.pie) grouping = ChartGrouping.period;
    String key(ChartResult result) => grouping == ChartGrouping.attempt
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
        if (_isInRange(result, range)) {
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
      weekRanges: grouping == ChartGrouping.week
          ? [
              for (final key in orderedKeys)
                _weekTitle(DateTime.parse(key), range),
            ]
          : const [],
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
    String Function(ChartResult) key,
    ChartGrouping grouping,
    ChartDefinition chart,
    ResolvedChartRange range,
  ) {
    final groups = <String, List<_Point>>{};
    for (final point in points) {
      (groups[key(point.result)] ??= []).add(point);
    }
    final values = <double?>[];
    final contributors = <List<ChartResult>>[];
    for (final key in keys) {
      final matches = groups[key] ?? <_Point>[];
      // Rolling windows are already aggregates. Pick their final anchor before
      // removing non-numeric values, so a trailing DNF stays a gap.
      final group =
          part.series.source != ChartSource.single &&
              grouping != ChartGrouping.attempt &&
              matches.isNotEmpty
          ? [matches.last]
          : matches;
      final items =
          grouping == ChartGrouping.attempt ||
              chart.statistic == ChartStatistic.count ||
              part.series.source != ChartSource.single
          ? group
          : group.where((point) => point.value != null).toList();
      if (chart.statistic == ChartStatistic.perDay) {
        final start = grouping == ChartGrouping.period
            ? range.start
            : DateTime.parse(key);
        final end = grouping == ChartGrouping.period
            ? range.end
            : _nextCalendar(start, grouping);
        final from = start.isBefore(range.start) ? range.start : start;
        final to = end.isAfter(range.end) ? range.end : end;
        values.add(items.length / math.max(1, _calendarDays(from, to)));
      } else if (chart.statistic == ChartStatistic.count) {
        values.add(items.length.toDouble());
      } else if (items.isEmpty) {
        values.add(null);
      } else if (grouping == ChartGrouping.attempt ||
          part.series.source != ChartSource.single) {
        values.add(items.last.value);
      } else if (chart.statistic == ChartStatistic.sum) {
        values.add(
          items.fold<double>(0, (total, point) => total + point.value!),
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
        points.expand((list) => list.map((point) => point.value!)).toList()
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
    final median = _medianOfSorted(values);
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
      start = ((values.first + 1e-9) / fine).floor() * fine;
      end = (((values.last + 1e-9) / fine).floor() + 1) * fine;
      if (((end - start) / fine).round() > 100) {
        return const PlotData(
          labels: [],
          series: [],
          unit: 'results',
          grouping: 'Fixed · More than 100 buckets. Increase bucket width.',
        );
      }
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
      index <= math.min(100.0, (end - start) / fine).round();
      index++
    ) {
      boundaries.add(start + index * fine);
    }
    if (fixedWidth == null && values.last >= end) {
      boundaries.addAll([end + wide, end + 2 * wide]);
    }
    if (fixedWidth == null) boundaries.add(double.infinity);
    if (fixedWidth != null) boundaries.add(end);
    final edges = boundaries.toSet().toList()..sort();
    final buckets = [
      for (var index = 0; index < edges.length - 1; index++)
        (edges[index], edges[index + 1]),
    ];
    int bucketIndex(double value) {
      var left = 0;
      var right = edges.length - 1;
      while (left + 1 < right) {
        final middle = (left + right) ~/ 2;
        // Decimal widths are binary doubles; an exact decimal boundary can
        // differ from the observed value by a fraction of a nanosecond.
        if (value >= edges[middle] - 1e-9) {
          left = middle;
        } else {
          right = middle;
        }
      }
      return left;
    }

    final first = bucketIndex(values.first);
    final last = bucketIndex(values.last);
    final used = buckets.sublist(first, last + 1);
    final contributors = List.generate(
      points.length,
      (_) => List.generate(used.length, (_) => <ChartResult>[]),
    );
    for (final (index, series) in points.indexed) {
      for (final point in series) {
        contributors[index][bucketIndex(point.value!) - first].add(
          point.result,
        );
      }
    }
    String number(double value) => value == value.roundToDouble()
        ? value.toStringAsFixed(0)
        : value.toStringAsFixed(6).replaceFirst(RegExp(r'0+$'), '');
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
              for (final results in contributors[index])
                results.length.toDouble(),
            ],
            contributors[index],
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
int _calendarDays(DateTime start, DateTime end) => DateTime.utc(
  end.year,
  end.month,
  end.day,
).difference(DateTime.utc(start.year, start.month, start.day)).inDays;

DateTime _relativeBoundary(
  DateTime today,
  RangeBound bound, {
  required bool inclusive,
}) {
  final earlier = _ago(today, bound.count.clamp(0, 10000), bound.unit);
  return inclusive &&
          (bound.unit == RelativeUnit.days || bound.unit == RelativeUnit.weeks)
      ? DateTime(earlier.year, earlier.month, earlier.day + 1)
      : earlier;
}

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

String _weekTitle(DateTime monday, ResolvedChartRange range) {
  final next = _nextCalendar(monday, ChartGrouping.week);
  final first = monday.isBefore(range.start) ? range.start : monday;
  final end = next.isAfter(range.end) ? range.end : next;
  final last = end.subtract(const Duration(microseconds: 1));
  final partial = range.minPosition > 1 && first == range.start;
  return '${shortDate(first)}.${first.year} – ${shortDate(last)}.${last.year}${partial ? " · Partial first day possible" : ""}';
}

DateTime _nextCalendar(DateTime date, ChartGrouping grouping) =>
    switch (grouping) {
      ChartGrouping.week => DateTime(date.year, date.month, date.day + 7),
      ChartGrouping.month => DateTime(date.year, date.month + 1),
      _ => DateTime(date.year, date.month, date.day + 1),
    };
