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
    'calendar Ao does not replace a latest DNF with an earlier success',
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
    },
  );
}
