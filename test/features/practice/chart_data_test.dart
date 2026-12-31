import 'package:crubik/features/cube/domain/cube_model.dart';
import 'package:crubik/features/practice/application/charts/chart_config.dart';
import 'package:crubik/features/practice/application/charts/chart_data.dart';
import 'package:crubik/features/practice/application/charts/dashboard_preferences.dart';
import 'package:crubik/features/practice/domain/solve_analysis.dart';
import 'package:crubik/features/practice/domain/solve_average.dart';
import 'package:crubik/features/practice/domain/solve_method.dart';
import 'package:crubik/features/practice/domain/solve_record.dart';
import 'package:crubik/features/practice/domain/solve_recording.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/practice_controller_factory.dart';

class _RetryHistory extends Fake
    implements SolveHistoryRepository, SolveAnalysisRepository {
  final history = MemorySolveHistoryRepository();
  var reads = 0;
  var failNext = false;

  @override
  Future<List<SolveRecord>> load() async => [
    for (final solve in await history.load())
      solve.copyWith(hasRecording: true),
  ];

  @override
  Future<SolveAnalysis?> loadAnalysis(String solveId) async {
    reads++;
    if (failNext) {
      failNext = false;
      throw StateError('Transient read error');
    }
    return history.loadAnalysis(solveId);
  }

  @override
  Future<SolveRecording?> loadRecording(String solveId) =>
      history.loadRecording(solveId);
}

void main() {
  test(
    'chart evidence retries a failed read but caches a confirmed missing recording',
    () async {
      final repo = _RetryHistory();
      final day = DateTime(2026, 1, 4);
      await repo.history.add(
        SolveRecord(
          id: 'missing',
          hasRecording: true,
          scramble: 'R',
          createdAt: day,
          elapsed: const Duration(seconds: 10),
          moveCount: 3,
        ),
      );
      final practice = createTestPracticeController(repository: repo);
      addTearDown(practice.dispose);
      await practice.initialize();
      final data = ChartData(practice, now: day);
      addTearDown(data.dispose);
      final chart = ChartDefinition(
        title: 'Steps',
        series: [ChartSeries(segment: 'PLL')],
      );
      const range = ChartRange.lastYear();
      final before = repo.reads;
      repo.failNext = true;
      await expectLater(data.loadStepData(chart, range), throwsStateError);
      await data.loadStepData(chart, range);
      await data.loadStepData(chart, range);
      expect(repo.reads, before + 2);
    },
  );

  test(
    'Day and week presets are inclusive; recent attempts end at the last attempt',
    () async {
      final repo = MemorySolveHistoryRepository();
      final now = DateTime(2026, 12, 30, 18);
      for (final offset in [0, 1, 6, 7, 29, 30]) {
        await repo.add(
          SolveRecord(
            id: 'day-$offset',
            scramble: 'R',
            elapsed: const Duration(seconds: 11),
            moveCount: 1,
            createdAt: DateTime(now.year, now.month, now.day - offset, 11),
          ),
        );
      }
      final practice = createTestPracticeController(repository: repo);
      addTearDown(practice.dispose);
      await practice.initialize();
      final data = ChartData(practice, now: now);
      addTearDown(data.dispose);
      final chart = ChartDefinition(
        title: 'Time',
        series: [ChartSeries()],
        grouping: ChartGrouping.period,
        statistic: ChartStatistic.mean,
      );
      for (final (n, unit, ids) in [
        (1, RelativeUnit.days, [0]),
        (1, RelativeUnit.weeks, [6, 1, 0]),
        (30, RelativeUnit.days, [29, 7, 6, 1, 0]),
      ]) {
        final range = ChartRange(from: RangeBound.relative(n, unit));
        final values = data.evaluate(chart, range).series.single;
        expect(values.contributors.single.map((result) => result.anchor.id), [
          for (final id in ids) 'day-$id',
        ]);
      }
      final later = ChartData(practice, now: DateTime(2027, 1, 11));
      addTearDown(later.dispose);
      const recent = ChartRange(
        from: RangeBound(RangeBoundKind.recent, count: 1),
      );
      expect(later.resolveRange(recent).end, DateTime(2026, 12, 31));
      final volume = defaultCharts()[2]..grouping = ChartGrouping.period;
      expect(later.evaluate(volume, recent).series.single.values, [1]);
      final tpsChart = trendChart(ChartMetric.tps)
        ..quickControl = QuickControl.grouping;
      for (final group in [
        ChartGrouping.week,
        ChartGrouping.month,
        ChartGrouping.day,
        ChartGrouping.attempt,
      ]) {
        expect(tpsChart.quickValues(data.segments), contains(group.label));
        tpsChart.selectQuickValue(group.label);
        expect(tpsChart.grouping, group);
        expect(tpsChart.isValidConfiguration, isTrue);
      }
    },
  );

  test(
    'Rank quick filters use the selected metric after ordinary conditions and before daily means',
    () async {
      final repository = MemorySolveHistoryRepository();
      final start = DateTime(2026, 12, 1);
      for (var n = 1; n <= 40; n++) {
        await repository.add(
          SolveRecord(
            id: 'rank$n',
            scramble: 'R',
            elapsed: Duration(seconds: n),
            moveCount: n * n,
            inputSource: SolveInputSource.manual,
            createdAt: start.add(Duration(minutes: n)),
          ),
        );
      }
      final practice = createTestPracticeController(repository: repository);
      addTearDown(practice.dispose);
      await practice.initialize();
      final data = ChartData(practice, now: start);
      addTearDown(data.dispose);
      final chart = ChartDefinition(
        title: 'Ranked',
        series: [ChartSeries()],
        grouping: ChartGrouping.day,
        statistic: ChartStatistic.mean,
      );
      double? mean() => data
          .evaluate(chart, const ChartRange.lastYear())
          .series
          .single
          .values
          .single;
      chart.filters = [QuickFilter.excludeWorst.rule()];
      expect(mean(), 19.5);
      final hist = ChartDefinition(
        title: 'Rank buckets',
        series: [ChartSeries()],
        kind: ChartKind.histogram,
        grouping: ChartGrouping.buckets,
        statistic: ChartStatistic.count,
        bucketWidth: .1,
      );
      expect(
        data.evaluate(hist, const ChartRange.lastYear()).grouping,
        contains('Increase bucket width'),
      );
      hist.bucketWidth = .5;
      final buckets = data.evaluate(hist, const ChartRange.lastYear());
      expect(
        buckets.series.single.values.whereType<double>().reduce(
          (a, b) => a + b,
        ),
        40,
      );
      expect(buckets.bucketRanges.last, '40–40.5');
      hist.filters = [ChartFilter(operator: '>', value: '35')];
      expect(
        data.evaluate(hist, const ChartRange.lastYear()).bucketRanges.last,
        '40–40.5',
      );
      chart.filters = [QuickFilter.excludeBest.rule()];
      expect(mean(), 21.5);
      chart.filters = [QuickFilter.excludeWorst.rule()];
      chart.series.single.filters = [QuickFilter.excludeBest.rule()];
      expect(mean(), 20.5);
      expect(
        data
            .evaluate(chart, const ChartRange.lastYear())
            .series
            .single
            .contributors
            .single,
        hasLength(36),
      );
      chart.series.single.filters = [];
      chart.filters = [
        ChartFilter(value: '21'),
        QuickFilter.excludeBest.rule(),
      ];
      expect(mean(), 11);
      chart.filters = [
        ChartFilter(value: "20"),
        QuickFilter.excludeBest.rule(),
      ];
      expect(mean(), 10);
      chart.filters = [
        ChartFilter(value: "21"),
        QuickFilter.excludeBest.rule(),
      ];
      chart.series.single.metric = ChartMetric.tps;
      expect(mean(), 10);
      chart.filters = [];
      chart.series.single.filters = [QuickFilter.excludeBest.rule()];
      expect(mean(), 19.5);

      chart.series.single.metric = ChartMetric.time;
      chart.series.single.filters = [QuickFilter.excludeBest.rule()];
      chart.filters = [ChartFilter(value: '2')];
      expect(mean(), 1);
      chart.filters = [ChartFilter(value: '0')];
      expect(
        data
            .evaluate(chart, const ChartRange.lastYear())
            .series
            .expand((s) => s.values)
            .whereType<double>(),
        isEmpty,
      );
      chart.filters = [];
      chart.series.single.metric = ChartMetric.tps;
      chart.series.single.customName = 'Fastest';
      final preferences = DashboardPreferences();
      preferences.shared.charts.first = chart;
      final restored = DashboardPreferences.decode(
        preferences.encode(),
      ).shared.charts.first;
      expect(restored.seriesName(0), 'Fastest');
      expect(
        data
            .evaluate(restored, const ChartRange.lastYear())
            .series
            .single
            .label,
        'Fastest',
      );
    },
  );

  test(
    'calendar Ao uses the last matching window, independent of Single statistics',
    () async {
      final repository = MemorySolveHistoryRepository();
      final start = DateTime(2026, 12, 1);
      for (final (i, seconds) in [10, 20, 30, 40, 50, 60].indexed) {
        await repository.add(
          SolveRecord(
            id: 's$i',
            scramble: 'R',
            elapsed: Duration(seconds: seconds),
            moveCount: i == 0 ? 50 : 0,
            inputSource: SolveInputSource.manual,
            createdAt: start.add(Duration(minutes: i)),
          ),
        );
      }
      final practice = createTestPracticeController(
        repository: repository,
        preInspectionDelay: Duration.zero,
        inspectionDuration: Duration.zero,
      );
      addTearDown(practice.dispose);
      await practice.initialize();
      final data = ChartData(practice, now: start);
      addTearDown(data.dispose);
      const range = ChartRange.lastYear();
      final chart = ChartDefinition(
        title: 'Ao',
        series: [ChartSeries(source: ChartSource.ao5)],
        grouping: ChartGrouping.day,
        statistic: ChartStatistic.mean,
      );
      for (final (stat, expected, count) in [
        (ChartStatistic.mean, 40, 1),
        (ChartStatistic.sum, 40, 1),
        (ChartStatistic.last, 40, 1),
      ]) {
        chart.statistic = stat;
        final plot = data.evaluate(chart, range);
        expect(plot.series.single.values, [expected]);
        expect(plot.series.single.contributors.single, hasLength(count));
        expect(data.evaluate(chart, range), same(plot));
      }
      final mixed = trendChart(ChartMetric.time);
      for (final item in mixed.series) {
        item.visible =
            item.source == ChartSource.single || item.source == ChartSource.ao5;
      }
      mixed.setGrouping(ChartGrouping.day);
      expect(mixed.statistics, isNot(contains(ChartStatistic.last)));
      final daily = data.evaluate(mixed, range);
      expect(daily.series.first.values, [35]);
      expect(daily.series.last.values, [40]);
      expect(daily.series.last.contributors.single.single.anchor.id, 's5');
      expect(mixed.statistics, contains(ChartStatistic.sum));
      mixed.statistic = ChartStatistic.sum;
      final summed = data.evaluate(mixed, range);
      expect(summed.series.first.values, [210]);
      expect(summed.series.last.values, [40]);
      expect(summed.series.last.contributors.single, hasLength(1));
      expect(chart.statistics, [ChartStatistic.last]);
      final noHistory = data.evaluate(
        (mixed.copy()..filters = [ChartFilter(value: '0')]),
        range,
      );
      expect(noHistory.isEmpty, isTrue);
      final validChart = mixed.copy()..quickControl = QuickControl.source;
      validChart.selectQuickValue(ChartSource.ao5.label);
      expect(validChart.statistic, ChartStatistic.last);
      expect(
        (trendChart(
          ChartMetric.tps,
        )..setGrouping(ChartGrouping.day)).statistics,
        isNot(contains(ChartStatistic.sum)),
      );
      chart.series = [ChartSeries(metric: ChartMetric.turns)];
      chart.statistic = ChartStatistic.mean;
      expect(data.evaluate(chart, range).series.single.values, [50]);

      final cached = data.cachedMetricCount;
      expect(cached, greaterThan(0));
      practice.activateDemoInput();
      practice.startSolve();
      practice.abortSolve(practice.activeSolveToken!, saveAsDnf: true);
      final next = ChartData.refresh(practice, previous: data, now: start);
      addTearDown(next.dispose);
      expect(next.solves.length, data.solves.length + 1);
      expect(next.cachedMetricCount, cached);
      expect(data.cachedMetricCount, 0);
    },
  );

  test('practice volume keeps its count unit when switching periods', () {
    final chart = defaultCharts()[2]..quickControl = QuickControl.grouping;
    chart.selectQuickValue(ChartGrouping.month.label);
    expect(chart.statistic, ChartStatistic.perDay);
    chart.statistic = ChartStatistic.count;
    chart.selectQuickValue(ChartGrouping.day.label);
    expect(chart.statistic, ChartStatistic.count);
  });

  test(
    'Auto groups by the visible calendar span even with sparse practice',
    () async {
      final repository = MemorySolveHistoryRepository();
      for (final date in [DateTime(2023), DateTime(2024, 12, 31)]) {
        await repository.add(
          SolveRecord(
            id: date.toIso8601String(),
            scramble: 'R',
            elapsed: const Duration(seconds: 20),
            moveCount: 30,
            createdAt: date,
          ),
        );
      }
      final practice = createTestPracticeController(repository: repository);
      addTearDown(practice.dispose);
      await practice.initialize();
      final data = ChartData(practice, now: DateTime(2024, 12, 31));
      addTearDown(data.dispose);
      final charts = defaultCharts();
      final volume = charts[2];
      PlotData plot(DateTime start, DateTime last) => data.evaluate(
        volume,
        ChartRange(
          from: RangeBound(RangeBoundKind.date, date: start),
          to: RangeBound(RangeBoundKind.date, date: last),
        ),
      );

      for (final index in [2, 4, 5]) {
        expect(charts[index].grouping, ChartGrouping.auto);
      }
      final week = data.evaluate(
        volume,
        const ChartRange(from: RangeBound.relative(1, RelativeUnit.weeks)),
      );
      expect(week.grouping, 'Auto (Day)');
      expect(week.series.single.values, [0, 0, 0, 0, 0, 0, 1]);
      expect(plot(DateTime(2023), DateTime(2023, 1, 50)).labels, hasLength(50));
      expect(
        plot(DateTime(2023), DateTime(2023, 1, 51)).grouping,
        'Auto (Week)',
      );
      for (final year in [2023, 2024]) {
        expect(
          plot(DateTime(year), DateTime(year, 12, 31)).grouping,
          'Auto (Week)',
        );
        expect(
          plot(DateTime(year), DateTime(year + 1)).grouping,
          'Auto (Month)',
        );
      }
      expect(
        data.evaluate(volume, const ChartRange.lastYear()).grouping,
        'Auto (Week)',
      );
      expect(
        data
            .evaluate(
              volume,
              const ChartRange(
                from: RangeBound.relative(1, RelativeUnit.years),
              ),
            )
            .grouping,
        'Auto (Week)',
      );
      final months = plot(DateTime(2023), DateTime(2024, 12, 31));
      expect(months.labels, hasLength(24));
      expect(months.series.single.values.last, closeTo(1 / 31, 1e-9));

      volume.grouping = ChartGrouping.week;
      expect(plot(DateTime(2023), DateTime(2023, 1, 7)).grouping, 'Week');
    },
  );

  test('saved grouping shortcuts keep Auto and explicit Week', () {
    final volume = defaultCharts()[2]
      ..grouping = ChartGrouping.week
      ..quickControl = QuickControl.grouping
      ..quickOptions = {'Auto (Day/Week)', 'Week'};
    final saved = DashboardProfile(charts: [volume]).toJson();
    final restored = DashboardProfile.fromJson(saved).charts.single;
    expect(restored.grouping, ChartGrouping.week);
    expect(restored.quickOptions, {ChartGrouping.auto.label, 'Week'});
  });

  test(
    'week details use inclusive dates across New Year and respect the selected period',
    () async {
      final repository = MemorySolveHistoryRepository();
      for (final date in [DateTime(2026, 12, 28), DateTime(2027, 1, 1)]) {
        await repository.add(
          SolveRecord(
            id: date.toIso8601String(),
            scramble: 'R',
            elapsed: const Duration(seconds: 25),
            moveCount: 30,
            createdAt: date,
          ),
        );
      }
      final practice = createTestPracticeController(repository: repository);
      addTearDown(practice.dispose);
      await practice.initialize();
      final data = ChartData(practice, now: DateTime(2027, 1, 8));
      final chart = ChartDefinition(
        title: 'Time',
        series: [ChartSeries()],
        grouping: ChartGrouping.week,
        statistic: ChartStatistic.mean,
      );
      final week = data.evaluate(chart, const ChartRange.lastYear());
      expect(week.labels, ['28.12', '04.01']);
      expect(week.weekRanges, [
        '28.12.2026 – 03.01.2027',
        '04.01.2027 – 08.01.2027',
      ]);
      final clipped = data.evaluate(
        chart,
        ChartRange(
          from: RangeBound(RangeBoundKind.date, date: DateTime(2026, 12, 30)),
          to: RangeBound(RangeBoundKind.date, date: DateTime(2027, 1, 1)),
        ),
      );
      expect(clipped.weekRanges, ['30.12.2026 – 01.01.2027']);
      expect(
        clipped.series.single.contributors.single.map((item) => item.anchor.id),
        [DateTime(2027, 1, 1).toIso8601String()],
      );
    },
  );

  test(
    'practice volume counts DNF unless excluded; a missing duration is not zero',
    () async {
      final repository = MemorySolveHistoryRepository();
      final start = DateTime(2026, 12, 1);
      for (final (index, seconds) in [30, 100, 40, 120].indexed) {
        await repository.add(
          SolveRecord(
            id: 'r-$index',
            scramble: 'R',
            elapsed: Duration(seconds: seconds),
            moveCount: 30,
            createdAt: start.add(Duration(minutes: index == 3 ? 1440 : index)),
            outcome: index.isOdd ? SolveOutcome.dnf : SolveOutcome.completed,
          ),
        );
      }
      final practice = createTestPracticeController(repository: repository);
      addTearDown(practice.dispose);
      await practice.initialize();
      final data = ChartData(practice, now: DateTime(2026, 12, 2));
      const range = ChartRange.lastYear();
      final chart = ChartDefinition(
        title: 'Time',
        series: [ChartSeries()],
        grouping: ChartGrouping.day,
        statistic: ChartStatistic.mean,
      );
      final days = data.evaluate(chart, range);
      expect(days.series.single.values, [35, null]);
      expect(
        days.series.single.contributors.first.map((result) => result.anchor.id),
        ['r-0', 'r-2'],
      );
      final trend = data.evaluate(trendChart(ChartMetric.time), range);
      expect(trend.series.first.values, [30, null, 40, null]);
      expect(trend.series.first.contributors.last.single.resultLabel, 'DNF');
      chart.series.single.metric = ChartMetric.attempts;
      chart.statistic = ChartStatistic.count;
      expect(data.evaluate(chart, range).series.single.values, [3, 1]);
      chart.filters = [QuickFilter.verifiedTime.rule()];
      expect(data.evaluate(chart, range).series.single.values, [3, 1]);
      chart.filters.add(QuickFilter.excludeDnf.rule());
      expect(data.evaluate(chart, range).series.single.values, [2, 0]);
      chart.filters = [];
      chart.grouping = ChartGrouping.week;
      chart.statistic = ChartStatistic.perDay;
      expect(data.evaluate(chart, range).series.single.values, [2]);
      chart.grouping = ChartGrouping.attempt;
      chart.statistic = ChartStatistic.observed;
      expect(data.evaluate(chart, range).series.single.values, [1, 1, 1, 1]);
    },
  );

  test(
    'verified time matches stopwatch eligibility for unreliable timing, DNF and DNS',
    () async {
      final repository = MemorySolveHistoryRepository();
      final now = DateTime(2026, 12, 1, 16);
      for (final outcome in SolveOutcome.values) {
        await repository.add(
          SolveRecord(
            id: outcome.name,
            createdAt: now.add(Duration(minutes: outcome.index)),
            elapsed: const Duration(seconds: 11),
            scramble: 'R',
            moveCount: 5,
            outcome: outcome,
            isTimingReliable: false,
          ),
        );
      }
      final practice = createTestPracticeController(repository: repository);
      addTearDown(practice.dispose);
      await practice.initialize();
      final data = ChartData(practice, now: now);
      final chart = ChartDefinition(
        title: 'Eligible attempts',
        series: [ChartSeries(metric: ChartMetric.attempts)],
        grouping: ChartGrouping.day,
        statistic: ChartStatistic.count,
        filters: [QuickFilter.verifiedTime.rule()],
      );
      final plot = data.evaluate(chart, const ChartRange.lastYear());
      expect(
        plot.series.single.contributors.single.map(
          (result) => result.anchor.outcome,
        ),
        unorderedEquals([SolveOutcome.dnf, SolveOutcome.dns]),
      );
      expect(
        plot.series.single.contributors.single.map(
          (result) => result.resultLabel,
        ),
        unorderedEquals(['DNF', 'DNS']),
      );
      chart.filters.add(QuickFilter.excludeDnf.rule());
      expect(
        data
            .evaluate(chart, const ChartRange.lastYear())
            .series
            .single
            .contributors
            .single
            .single
            .anchor
            .outcome,
        SolveOutcome.dns,
      );
    },
  );

  test('decimal bucket boundaries count every solve once', () async {
    final repository = MemorySolveHistoryRepository();
    final start = DateTime(2026, 12, 1);
    for (final (index, milliseconds) in [200, 299, 300].indexed) {
      await repository.add(
        SolveRecord(
          id: 'solve-$index',
          scramble: 'R',
          elapsed: Duration(milliseconds: milliseconds),
          moveCount: 1,
          createdAt: start.add(Duration(minutes: index)),
        ),
      );
    }
    final practice = createTestPracticeController(repository: repository);
    addTearDown(practice.dispose);
    await practice.initialize();
    final data = ChartData(practice, now: start);
    final chart = ChartDefinition(
      title: 'Time buckets',
      series: [ChartSeries()],
      grouping: ChartGrouping.buckets,
      statistic: ChartStatistic.count,
      kind: ChartKind.histogram,
      bucketWidth: .1,
    );

    final plot = data.evaluate(chart, const ChartRange.lastYear());
    expect(plot.labels, ['0.2', '0.3']);
    expect(plot.bucketRanges, ['0.2–0.3', '0.3–0.4']);
    expect(plot.series.single.values, [2.0, 1.0]);
  });

  test(
    'Ao chart uses official anchors and retains pre-period members',
    () async {
      final repository = MemorySolveHistoryRepository();
      final start = DateTime(2026, 12, 1);
      for (final (index, seconds) in [25, 30, 35, 45, 50, 42].indexed) {
        await repository.add(
          SolveRecord(
            id: 'solve-$index',
            scramble: 'R',
            elapsed: Duration(seconds: seconds),
            moveCount: 15,
            createdAt: start.add(Duration(minutes: index)),
            outcome: index == 5 ? SolveOutcome.unknown : SolveOutcome.completed,
          ),
        );
      }
      final practice = createTestPracticeController(repository: repository);
      addTearDown(practice.dispose);
      await practice.initialize();
      final data = ChartData(practice, now: start);
      final chart = ChartDefinition(
        title: 'Ao5',
        series: [ChartSeries(source: ChartSource.ao5)],
        filters: [ChartFilter()],
      );
      const range = ChartRange(
        from: RangeBound(RangeBoundKind.solve, count: 5),
      );

      final plot = data.evaluate(chart, range);
      expect(plot.labels, ['#5', '#6']);
      expect(plot.series.single.values, [36.67, null]);
      final result = plot.series.single.contributors.first.single;
      expect(
        result.average!.id,
        practice.averagesFor(SolveAverageKind.ao5).single.id,
      );
      expect(result.members, hasLength(5));

      chart.filters = [ChartFilter(allMembers: true)];
      expect(data.evaluate(chart, range).isEmpty, isTrue);
    },
  );

  test(
    'Ao outcome, time eligibility and all-members filters do not rebuild windows',
    () async {
      final repository = MemorySolveHistoryRepository();
      final start = DateTime(2026, 12, 1);
      for (var index = 0; index < 7; index++) {
        await repository.add(
          SolveRecord(
            id: 'solve-$index',
            scramble: 'R',
            elapsed: const Duration(seconds: 25),
            moveCount: 15,
            createdAt: start.add(Duration(minutes: index)),
            outcome: index >= 5 ? SolveOutcome.dnf : SolveOutcome.completed,
          ),
        );
      }
      final practice = createTestPracticeController(repository: repository);
      addTearDown(practice.dispose);
      await practice.initialize();
      final data = ChartData(practice, now: start);
      final chart = ChartDefinition(
        title: 'Ao5',
        series: [ChartSeries(source: ChartSource.ao5)],
        grouping: ChartGrouping.day,
        statistic: ChartStatistic.last,
      );

      final plot = data.evaluate(chart, const ChartRange.lastYear());
      expect(plot.series.single.values, [null]);
      expect(plot.series.single.contributors.single.single.resultLabel, 'DNF');
      final mixed = trendChart(ChartMetric.time);
      for (final spec in mixed.series) {
        spec.visible =
            spec.source == ChartSource.single || spec.source == ChartSource.ao5;
      }
      mixed.setGrouping(ChartGrouping.day);
      final daily = data.evaluate(mixed, const ChartRange.lastYear());
      expect(daily.series.last.values, [null]);
      expect(daily.series.last.contributors.single.single.resultLabel, 'DNF');
      chart.filters = [
        QuickFilter.verifiedTime.rule(),
        QuickFilter.excludeDnf.rule(),
      ];
      final valid = data.evaluate(chart, const ChartRange.lastYear());
      expect(valid.series.single.values, [25]);
      expect(
        valid.series.single.contributors.single.single.anchor.id,
        'solve-5',
      );
      // Filter official Ao values, never the individual attempts of an Ao.
      chart.filters = [
        QuickFilter.excludeDnf.rule(),
        ChartFilter(
          children: [
            ChartFilter(value: '20'),
            ChartFilter(value: '26'),
          ],
          any: true,
        ),
      ];
      final plotWithGroup = data.evaluate(chart, const ChartRange.lastYear());
      expect(
        plotWithGroup.series.single.contributors.single.single.anchor.id,
        'solve-5',
      );
      chart.filters.last.any = false;
      expect(data.evaluate(chart, const ChartRange.lastYear()).isEmpty, isTrue);
      chart.filters = [
        QuickFilter.verifiedTime.rule(),
        QuickFilter.excludeDnf.rule(),
      ];
      chart.filters.last.allMembers = true;
      final clean = data.evaluate(chart, const ChartRange.lastYear());
      expect(
        clean.series.single.contributors.single.single.anchor.id,
        'solve-4',
      );
      chart.filters = [QuickFilter.verifiedTime.rule()];
      chart.grouping = ChartGrouping.attempt;
      final attempts = data.evaluate(chart, const ChartRange.lastYear());
      expect(attempts.series.single.values.whereType<double>(), [25, 25]);
      expect(
        attempts.series.single.contributors.last.single.resultLabel,
        'DNF',
      );
      expect(
        practice.averagesFor(SolveAverageKind.ao5).first.status,
        SolveAverageStatus.dnf,
      );
    },
  );

  for (final dnfCount in [1, 2]) {
    test(
      'Ao5 solve + inspection uses History time with $dnfCount DNF',
      () async {
        final repository = MemorySolveHistoryRepository();
        final start = DateTime(2026, 12, 1);
        const timesMs = [10000, 20000, 30000, 40020, 50000];
        for (final (index, time) in timesMs.indexed) {
          await repository.add(
            SolveRecord(
              id: 's$index',
              scramble: 'R',
              elapsed: Duration(milliseconds: time),
              inspectionElapsed: const Duration(seconds: 2),
              moveCount: 15,
              createdAt: start.add(Duration(minutes: index)),
              outcome: index >= timesMs.length - dnfCount
                  ? SolveOutcome.dnf
                  : SolveOutcome.completed,
            ),
          );
        }
        final practice = createTestPracticeController(repository: repository);
        addTearDown(practice.dispose);
        await practice.initialize();
        final data = ChartData(practice, now: start);
        addTearDown(data.dispose);
        final history = practice.averagesFor(SolveAverageKind.ao5).single;
        expect(
          history.status,
          dnfCount == 2 ? SolveAverageStatus.dnf : SolveAverageStatus.completed,
        );
        expect(
          history.elapsed,
          dnfCount == 2 ? null : const Duration(milliseconds: 30010),
        );

        for (final kind in [ChartKind.stacked, ChartKind.pie]) {
          final chart = ChartDefinition(
            title: 'Solve + inspection',
            series: [
              ChartSeries(source: ChartSource.ao5),
              ChartSeries(source: ChartSource.ao5, segment: 'Inspection'),
            ],
            grouping: ChartGrouping.day,
            statistic: ChartStatistic.last,
            kind: kind,
          );
          final plot = data.evaluate(chart, const ChartRange.lastYear());
          expect(
            plot.series.map((s) => s.values.single),
            dnfCount == 2 ? [null, null] : [30.01, 2.0],
            reason: kind.name,
          );
          expect(plot.isEmpty, dnfCount == 2);
          for (final series in plot.series) {
            expect(series.contributors.single.single.average!.id, history.id);
          }
        }
      },
    );
  }

  test(
    'Ao stacks and pies use the last filtered window and one retained sample',
    () async {
      final repository = MemorySolveHistoryRepository();
      final start = DateTime(2026, 12, 1);
      SolveStageAnalysis stage(
        SolveStageKind kind,
        int? regrips, {
        bool skipped = false,
      }) => SolveStageAnalysis(
        kind: kind,
        recognitionTime: null,
        executionTime: null,
        totalTime: null,
        moves: skipped ? [] : [CubeMove.parse('R')],
        regripCount: regrips,
        skipped: skipped,
      );

      for (var index = 0; index < 6; index++) {
        final solve = SolveRecord(
          id: 's$index',
          scramble: 'R',
          elapsed: Duration(seconds: (index + 1) * 10),
          moveCount: 15,
          createdAt: start.add(Duration(minutes: index)),
          method: SolveMethodConfig.preset(
            index == 5
                ? SolveMethodPreset.layerByLayer
                : SolveMethodPreset.cfop,
          ),
        );
        await repository.add(solve);
        if (index == 5) continue;
        final missing = index == 1;
        await repository.saveAnalysis(
          solve.id,
          SolveAnalysis(
            analyzerVersion: currentSolveAnalyzerVersion,
            method: solve.method,
            protocolFamily: 'gan',
            createdAt: solve.createdAt,
            isComplete: true,
            stages: [
              stage(SolveStageKind.cross, const [0, null, 2, 4, 0][index]),
              stage(SolveStageKind.lastLayerOriented, missing ? 1 : null),
              stage(
                SolveStageKind.lastLayerPermuted,
                const [0, null, 3, 6, 0][index],
                skipped: missing,
              ),
            ],
          ),
        );
      }
      final practice = createTestPracticeController(repository: repository);
      addTearDown(practice.dispose);
      await practice.initialize();
      final data = ChartData(practice, now: start);
      addTearDown(data.dispose);
      const range = ChartRange.lastYear();
      final chart = ChartDefinition(
        title: 'Regrips',
        series: [
          for (final segment in ['CROSS', 'PLL'])
            ChartSeries(
              metric: ChartMetric.regrips,
              segment: segment,
              source: ChartSource.ao5,
            ),
        ],
        grouping: ChartGrouping.day,
        statistic: ChartStatistic.last,
        kind: ChartKind.stacked,
      );
      await data.loadStepData(chart, range);
      for (final kind in [ChartKind.stacked, ChartKind.pie]) {
        chart.kind = kind;
        final last = data.evaluate(chart, range);
        expect(last.isEmpty, isTrue);
        for (final series in last.series) {
          expect(series.contributors.single.single.anchor.id, 's5');
        }

        final filtered = chart.copy()
          ..filters = [ChartFilter(operator: '<', value: '35')];
        final comparable = data.evaluate(filtered, range);
        expect(comparable.series.map((part) => part.values.single), [3, 4.5]);
        for (final series in comparable.series) {
          expect(series.contributors.single.single.anchor.id, 's4');
        }

        filtered.series.last.segment = 'OLL';
        expect(data.evaluate(filtered, range).isEmpty, isTrue);
      }
    },
  );

  test(
    'step charts load saved evidence lazily; skips are zero, missing is not',
    () async {
      final repository = MemorySolveHistoryRepository();
      final start = DateTime(2026, 12, 1);
      final method = SolveMethodConfig.preset(SolveMethodPreset.cfop);
      for (var index = 0; index < 3; index++) {
        final solve = SolveRecord(
          id: 'solve-$index',
          scramble: 'R',
          elapsed: const Duration(seconds: 21),
          moveCount: 15,
          createdAt: start.add(Duration(minutes: index)),
        );
        await repository.add(solve);
        if (index == 2) continue;
        final skipped = index == 1;
        await repository.saveAnalysis(
          solve.id,
          SolveAnalysis(
            analyzerVersion: currentSolveAnalyzerVersion,
            method: method,
            protocolFamily: 'gan',
            createdAt: solve.createdAt,
            isComplete: true,
            stages: [
              SolveStageAnalysis(
                kind: SolveStageKind.lastLayerPermuted,
                recognitionTime: const Duration(seconds: 1),
                executionTime: const Duration(seconds: 3),
                totalTime: const Duration(seconds: 4),
                moves: skipped ? [] : [CubeMove.parse('R')],
                regripCount: null,
                skipped: skipped,
              ),
            ],
          ),
        );
      }
      final practice = createTestPracticeController(repository: repository);
      addTearDown(practice.dispose);
      await practice.initialize();
      final data = ChartData(practice, now: start);
      final chart = ChartDefinition(
        title: 'PLL',
        series: [ChartSeries(segment: 'PLL')],
        grouping: ChartGrouping.day,
        statistic: ChartStatistic.mean,
      );
      const range = ChartRange.lastYear();
      expect(data.evaluate(chart, range).isEmpty, isTrue);

      await data.loadStepData(chart, range);

      final plot = data.evaluate(chart, range);
      expect(plot.series.single.values, [2.0]);
      expect(plot.series.single.contributors.single, hasLength(2));
      expect(practice.analysisForCached('solve-0'), isNull);
      final turns = ChartDefinition(
        title: 'Turns',
        series: [ChartSeries(metric: ChartMetric.turns)],
        grouping: ChartGrouping.day,
        statistic: ChartStatistic.mean,
      );
      final tps = turns.copy()..series.single.metric = ChartMetric.tps;
      final before = data.evaluate(turns, range);
      final oldTps = data.evaluate(tps, range);
      await practice.analysisFor(
        practice.solves.firstWhere((item) => item.id == 'solve-0'),
      );
      final after = data.evaluate(turns, range);
      expect(after, isNot(same(before)));
      expect(before.series.single.values, [15]);
      expect(after.series.single.values.single, closeTo(31 / 3, 0.00001));
      expect(
        data.evaluate(tps, range).series.single.values.single,
        closeTo(31 / 63, 0.00001),
      );
      expect(data.evaluate(tps, range), isNot(same(oldTps)));
      final refreshed = ChartData(practice, now: start);
      addTearDown(refreshed.dispose);
      expect(
        after.series.single.values,
        refreshed.evaluate(turns, range).series.single.values,
      );
      expect(
        data.evaluate(tps, range).series.single.values,
        refreshed.evaluate(tps, range).series.single.values,
      );
      await data.loadStepData(chart, range);
      final comparisons = ChartDefinition(
        title: 'Stages',
        series: [
          ChartSeries(segment: 'Method breakdown', customName: 'All'),
          ChartSeries(
            measurement: 1,
            segment: 'Method breakdown',
            customName: 'Sample',
          ),
          ChartSeries(
            measurement: 2,
            segment: 'PLL',
            filters: [QuickFilter.excludeBest.rule()],
            customName: 'Final',
          ),
        ],
        grouping: ChartGrouping.day,
        statistic: ChartStatistic.mean,
      );
      final lines = data.evaluate(comparisons, range).series;
      expect(lines.map((s) => s.label).toSet(), hasLength(lines.length));
      expect(lines.first.label, startsWith('All · '));
      expect(lines.last.label, 'Final');
      expect(lines.last.contributors.single, hasLength(2));
      final skip = ChartFilter(
        field: 'PLL skipped',
        operator: '=',
        value: 'true',
      );
      chart.filters = [skip];
      expect(data.evaluate(chart, range).series.single.values, [0]);
      skip.operator = '≠';
      expect(data.evaluate(chart, range).series.single.values, [4]);
      chart.series.single.segment = 'Entire solve';
      skip.operator = 'Is missing';
      expect(skip.valid, isTrue);
      expect(data.evaluate(chart, range).series.single.values, [21]);
      skip.operator = 'Is available';
      expect(data.evaluate(chart, range).series.single.values, [21]);
      expect(
        data.evaluate(chart, range).series.single.contributors.single,
        hasLength(2),
      );
      chart.series.single.segment = 'PLL';
      final noSkips = ChartDefinition(
        title: 'Only solves with no skipped steps',
        series: [ChartSeries()],
        grouping: ChartGrouping.day,
        statistic: ChartStatistic.count,
        filters: [QuickFilter.noSkippedSteps.rule()],
      );
      final fresh = ChartData(practice, now: start);
      addTearDown(fresh.dispose);
      expect(fresh.needsStepData(noSkips), isTrue);
      await fresh.loadStepData(noSkips, range);
      final included = fresh.evaluate(noSkips, range).series.single;
      expect(included.values, [1]);
      expect(included.contributors.single.single.anchor.id, 'solve-0');

      final telemetry = ChartDefinition(
        title: 'Training',
        series: [
          ChartSeries(
            metric: ChartMetric.attempts,
            filters: [QuickFilter.telemetry.rule()],
          ),
        ],
        grouping: ChartGrouping.day,
        statistic: ChartStatistic.count,
      );
      expect(data.evaluate(telemetry, range).series.single.values, [2]);
    },
  );
}
