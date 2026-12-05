import 'package:crubik/features/cube/domain/cube_model.dart';
import 'package:crubik/features/practice/application/solve_history.dart';
import 'package:crubik/features/practice/domain/solve_analysis.dart';
import 'package:crubik/features/practice/domain/solve_average.dart';
import 'package:crubik/features/practice/domain/solve_method.dart';
import 'package:crubik/features/practice/domain/solve_record.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/practice_controller_factory.dart';

void main() {
  test('Ao5, Ao12 and Ao100 trim the requested counts', () {
    for (final (kind, expectedMilliseconds) in [
      (SolveAverageKind.ao5, 3000),
      (SolveAverageKind.ao12, 6500),
      (SolveAverageKind.ao100, 50500),
    ]) {
      final window = SolveAverageWindow.calculate(kind, [
        for (var index = kind.windowSize; index >= 1; index--) _solve(index),
      ])!;

      expect(window.record.status, SolveAverageStatus.completed);
      expect(window.record.elapsed!.inMilliseconds, expectedMilliseconds);
      expect(
        window.includedSolves.length,
        kind.windowSize - 2 * kind.trimCount,
      );
      expect(window.solves.length, kind.windowSize);
      expect(window.excludedBest.map((solve) => solve.id), [
        for (var index = 1; index <= kind.trimCount; index++) '$index',
      ]);
      expect(window.excludedWorst.map((solve) => solve.id), [
        for (
          var index = kind.windowSize;
          index > kind.windowSize - kind.trimCount;
          index--
        )
          '$index',
      ]);
    }
  });

  test('DNF and DNS count as worst results and overflow makes DNF', () {
    final base = [for (var index = 5; index >= 1; index--) _solve(index)];
    final oneDnf = [_solve(5, outcome: SolveOutcome.dnf), ...base.skip(1)];
    final twoDnf = [
      _solve(5, outcome: SolveOutcome.dnf),
      _solve(4, outcome: SolveOutcome.dns),
      ...base.skip(2),
    ];

    expect(
      SolveAverageWindow.calculate(
        SolveAverageKind.ao5,
        oneDnf,
      )!.record.elapsed,
      const Duration(seconds: 3),
    );
    final failed = SolveAverageWindow.calculate(SolveAverageKind.ao5, twoDnf)!;
    expect(failed.record.status, SolveAverageStatus.dnf);
    expect(failed.record.elapsed, isNull);
    expect(failed.includedSolves.map((solve) => solve.id), ['2', '3']);
    final twelve = [
      for (var index = 12; index >= 1; index--)
        _solve(
          index,
          outcome: index >= 11 ? SolveOutcome.dnf : SolveOutcome.completed,
        ),
    ];
    expect(
      SolveAverageWindow.calculate(
        SolveAverageKind.ao12,
        twelve,
      )!.record.status,
      SolveAverageStatus.dnf,
    );
    for (final dnfCount in [5, 6]) {
      final hundred = [
        for (var index = 100; index >= 1; index--)
          _solve(
            index,
            outcome: index > 100 - dnfCount
                ? SolveOutcome.dnf
                : SolveOutcome.completed,
          ),
      ];
      expect(
        SolveAverageWindow.calculate(
          SolveAverageKind.ao100,
          hundred,
        )!.record.status,
        dnfCount == 5 ? SolveAverageStatus.completed : SolveAverageStatus.dnf,
      );
    }
  });

  for (final kind in SolveAverageKind.values) {
    test(
      '${kind.label} skips unverified attempts before choosing its window',
      () {
        final solves = [
          _solve(
            kind.windowSize + 3,
            outcome: SolveOutcome.unknown,
            reliable: false,
          ),
          _solve(kind.windowSize + 2, reliable: false),
          _solve(
            kind.windowSize + 1,
            outcome: SolveOutcome.dnf,
            reliable: false,
          ),
          for (var index = kind.windowSize - 1; index >= 1; index--)
            _solve(index),
        ];
        expect(
          SolveAverageWindow.calculate(
            kind,
            solves.take(kind.windowSize).toList(),
          ),
          isNull,
        );

        final window = SolveAverageWindow.calculate(kind, solves)!;
        expect(window.solves, solves.skip(2));
        expect(window.record.endSolveId, solves[2].id);
        expect(window.record.status, SolveAverageStatus.completed);
        expect(window.excludedWorst, contains(solves[2]));
      },
    );
  }

  test('insertion, deletion and reload use eligible attempt order', () async {
    final repository = MemorySolveHistoryRepository();
    final history = SolveHistory(repository: repository, now: DateTime.now);
    await history.initialize();
    for (final second in [1, 2, 4, 6, 8, 10]) {
      history.add(_solve(second));
    }
    final initial = history.averages.first;
    history.add(_solve(9, reliable: false));
    history.add(_solve(12, outcome: SolveOutcome.unknown));
    expect(history.averages.first, same(initial));

    history.delete('8');
    final updated = history.averages.single;
    expect(history.windowFor(updated)!.solves.map((solve) => solve.id), [
      '10',
      '6',
      '4',
      '2',
      '1',
    ]);
    history.delete('9');
    expect(history.averages.single, same(updated));
    await history.flush();

    final restored = SolveHistory(repository: repository, now: DateTime.now);
    await restored.initialize();
    expect(restored.records.first.outcome, SolveOutcome.unknown);
    expect(
      restored
          .windowFor(restored.averages.single)!
          .solves
          .map((solve) => solve.id),
      history.windowFor(updated)!.solves.map((solve) => solve.id),
    );
  });

  test(
    'history persists windows and updates only overlapping anchors',
    () async {
      final repository = MemorySolveHistoryRepository();
      final history = SolveHistory(repository: repository, now: DateTime.now);
      await history.initialize();
      for (var index = 1; index <= 101; index++) {
        history.add(_solve(index));
      }
      await history.flush();
      expect(
        history.averages.where((item) => item.kind == SolveAverageKind.ao5),
        hasLength(97),
      );
      expect(
        history.averages.where((item) => item.kind == SolveAverageKind.ao12),
        hasLength(90),
      );
      expect(
        history.averages.where((item) => item.kind == SolveAverageKind.ao100),
        hasLength(2),
      );
      final older = history.averages.firstWhere(
        (average) => average.id == 'ao5:10',
      );
      final affected = history.averages.firstWhere(
        (average) => average.id == 'ao5:21',
      );

      history.delete('20');
      await history.flush();
      expect(
        history.averages.where((item) => item.kind == SolveAverageKind.ao5),
        hasLength(96),
      );
      expect(
        history.averages.where((item) => item.kind == SolveAverageKind.ao12),
        hasLength(89),
      );
      expect(
        history.averages.where((item) => item.kind == SolveAverageKind.ao100),
        hasLength(1),
      );
      expect(
        history.averages.firstWhere((average) => average.id == older.id),
        same(older),
      );
      expect(
        history.averages
            .firstWhere((average) => average.id == affected.id)
            .elapsed,
        isNot(affected.elapsed),
      );

      final restored = SolveHistory(repository: repository, now: DateTime.now);
      await restored.initialize();
      expect(restored.averages.length, history.averages.length);
      expect(
        restored.averages.map((average) => average.id),
        history.averages.map((average) => average.id),
      );
    },
  );

  test(
    'Ao100 stage detail counts only retained solves with usable same-method analysis',
    () async {
      final repository = MemorySolveHistoryRepository();
      for (var index = 1; index <= 100; index++) {
        final method = SolveMethodConfig.preset(
          index <= 80 ? SolveMethodPreset.twoLookCfop : SolveMethodPreset.cfop,
        );
        final solve = SolveRecord(
          id: '$index',
          scramble: 'R U',
          elapsed: Duration(seconds: index),
          moveCount: 2,
          createdAt: DateTime.utc(2026).add(Duration(seconds: index)),
          method: method,
        );
        await repository.add(solve);
        if (index == 82) continue;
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
                kind: SolveStageKind.cross,
                recognitionTime: Duration(seconds: index <= 80 ? 10 : 1),
                executionTime: const Duration(seconds: 1),
                totalTime: const Duration(seconds: 2),
                moves: [CubeMove.parse('R')],
                regripCount: 0,
                skipped: false,
              ),
            ],
          ),
        );
      }
      final practice = createTestPracticeController(repository: repository);
      addTearDown(practice.dispose);
      await practice.initialize();

      final average = practice.averagesFor(SolveAverageKind.ao100).single;
      expect(average.elapsed, const Duration(milliseconds: 50500));
      final details = await practice.detailsForAverage(average);

      expect(details?.eligibleSolveCount, 15);
      expect(details?.telemetryContributorIds, {
        for (var index = 81; index <= 95; index++)
          if (index != 82) '$index',
      });
      expect(details?.stages.single.sampleCount, 14);
      expect(
        details?.stages.single.recognitionTime,
        const Duration(seconds: 1),
      );
      expect(details?.stages.single.turnsPerSecond, 0.5);
    },
  );

  test('a DNF Ao window with no finishes has no numeric detail', () async {
    final repository = MemorySolveHistoryRepository();
    for (var index = 1; index <= 5; index++) {
      await repository.add(_solve(index, outcome: SolveOutcome.dnf));
    }
    final practice = createTestPracticeController(repository: repository);
    addTearDown(practice.dispose);
    await practice.initialize();
    final average = practice.averagesFor(SolveAverageKind.ao5).single;

    final details = (await practice.detailsForAverage(average))!;

    expect(average.status, SolveAverageStatus.dnf);
    expect(details.finishedSolveCount, 0);
    expect(details.stages, isEmpty);
    expect(details.metrics.turns, isNull);
    expect(details.metrics.turnsPerSecond, isNull);
  });
}

SolveRecord _solve(
  int seconds, {
  SolveOutcome outcome = SolveOutcome.completed,
  bool reliable = true,
}) => SolveRecord(
  id: '$seconds',
  scramble: 'R U',
  elapsed: Duration(seconds: seconds),
  moveCount: 2,
  createdAt: DateTime.utc(2026).add(Duration(seconds: seconds)),
  outcome: outcome,
  isTimingReliable: reliable,
);
