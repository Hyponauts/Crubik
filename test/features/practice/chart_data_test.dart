import 'package:crubik/features/cube/domain/cube_model.dart';
import 'package:crubik/features/practice/application/charts/chart_config.dart';
import 'package:crubik/features/practice/application/charts/chart_data.dart';
import 'package:crubik/features/practice/domain/solve_analysis.dart';
import 'package:crubik/features/practice/domain/solve_average.dart';
import 'package:crubik/features/practice/domain/solve_method.dart';
import 'package:crubik/features/practice/domain/solve_record.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/practice_controller_factory.dart';

void main() {
  test('Auto uses the median solve count across active days only', () async {
    Future<String> group(List<int> counts) async {
      final repository = MemorySolveHistoryRepository();
      final start = DateTime(2026, 12, 7);
      for (final (day, count) in counts.indexed) {
        for (var i = 0; i < count; i++) {
          await repository.add(
            SolveRecord(
              id: '$day-$i',
              scramble: 'R',
              elapsed: const Duration(seconds: 20),
              moveCount: 30,
              createdAt: start.add(Duration(days: day, minutes: i)),
            ),
          );
        }
      }
      final practice = createTestPracticeController(repository: repository);
      addTearDown(practice.dispose);
      await practice.initialize();
      final data = ChartData(practice, now: DateTime(2026, 12, 14));
      addTearDown(data.dispose);
      final chart = ChartDefinition(
        title: 'Time',
        series: [ChartSeries()],
        grouping: ChartGrouping.auto,
        statistic: ChartStatistic.mean,
      );
      return data.evaluate(chart, const ChartRange.lastYear()).grouping;
    }

    expect(await group([1, 2, 3, 4]), 'Auto (Week)');
    expect(await group([1, 2, 4, 5]), 'Auto (Day)');
    expect(await group([1, 2, 3, 4, 5]), 'Auto (Day)');
    expect(await group([4, 5, 6]), 'Auto (Week)');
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
