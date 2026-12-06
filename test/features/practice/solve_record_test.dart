import 'package:crubik/features/cube/domain/cube_model.dart';
import 'package:crubik/features/practice/domain/solve_analysis.dart';
import 'package:crubik/features/practice/domain/solve_method.dart';
import 'package:crubik/features/practice/domain/solve_record.dart';
import 'package:crubik/features/practice/domain/solve_recording.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const legacyRecord = {
    'id': 'solve-1',
    'scramble': 'R U',
    'elapsed_ms': 12340,
    'move_count': 10,
    'created_at': '2026-01-01T00:00:00Z',
  };

  test('legacy elapsed time is restored as a verified result', () {
    final solve = SolveRecord.fromJson(legacyRecord);

    expect(solve.outcome, SolveOutcome.completed);
    expect(solve.elapsed, const Duration(milliseconds: 12340));
    expect(solve.hasVerifiedTime, isTrue);
    expect(solve.isAverageEligible, isTrue);
  });

  test('an unrecognized outcome is excluded from averages', () {
    final solve = SolveRecord.fromJson({
      ...legacyRecord,
      'outcome': 'future_outcome',
      'recorded_elapsed_ms': 12800,
    });

    expect(solve.outcome, SolveOutcome.unknown);
    expect(solve.hasVerifiedTime, isFalse);
    expect(solve.isAverageEligible, isFalse);
    expect(solve.toJson()['elapsed_ms'], isNull);
    expect(solve.toJson()['recorded_elapsed_ms'], 12800);
  });

  test(
    'an imported time bound does not replace the recorded timer reading',
    () {
      final solve = SolveRecord.fromJson({
        ...legacyRecord,
        'recorded_elapsed_ms': 13000,
        'elapsed_upper_bound_us': 13000001,
        'timing_issues': ['finish_not_observed', 'future_issue'],
      });

      final json = solve.toJson();
      expect(solve.hasVerifiedTime, isFalse);
      expect(solve.isAverageEligible, isFalse);
      expect(json['elapsed_ms'], isNull);
      expect(json['recorded_elapsed_ms'], 13000);
      expect(json['elapsed_upper_bound_us'], 13000001);
      expect(json['timing_issues'], ['finish_not_observed']);

      final restored = SolveRecord.fromJson(json);
      expect(restored.elapsed, const Duration(seconds: 13));
      expect(
        restored.elapsedUpperBound,
        const Duration(microseconds: 13000001),
      );
      expect(restored.timingIssues, {SolveTimingIssue.finishNotObserved});
    },
  );

  for (final (outcome, timingReliable, boundUs, eligible) in [
    (SolveOutcome.completed, true, 1, true),
    (SolveOutcome.completed, false, 0, false),
    (SolveOutcome.completed, false, -1, false),
    (SolveOutcome.dnf, false, 1, true),
    (SolveOutcome.dns, false, 1, true),
    (SolveOutcome.unknown, false, 1, false),
  ]) {
    test('rejects bound $boundUs for $outcome (reliable: $timingReliable)', () {
      final solve = SolveRecord.fromJson({
        ...legacyRecord,
        'outcome': outcome.name,
        'timing_reliable': timingReliable,
        'elapsed_upper_bound_us': boundUs,
      });

      expect(solve.elapsedUpperBound, isNull);
      expect(solve.toJson(), isNot(contains('elapsed_upper_bound_us')));
      expect(solve.isAverageEligible, eligible);
    });
  }

  test(
    'loaded recording issues qualify move metrics without changing time',
    () {
      final solve = SolveRecord.fromJson(legacyRecord);
      SolveAnalysis analysisWith(RecordingGapReason reason) => SolveAnalysis(
        analyzerVersion: currentSolveAnalyzerVersion,
        method: solve.method,
        protocolFamily: 'gan',
        createdAt: solve.createdAt,
        isComplete: true,
        recordingIssues: {reason},
        stages: [
          SolveStageAnalysis(
            kind: SolveStageKind.cross,
            recognitionTime: null,
            executionTime: null,
            totalTime: null,
            moves: [CubeMove.parse('R')],
            regripCount: null,
            skipped: false,
          ),
        ],
      );

      final clockReset = analysisWith(
        RecordingGapReason.cubeClockDiscontinuity,
      );
      final moveGap = analysisWith(RecordingGapReason.connectionDiscontinuity);

      expect(solve.measuredTurnCountFor(null), 10);
      expect(solve.measuredTurnCountFor(clockReset), 1);
      expect(solve.turnsPerSecondFor(clockReset), closeTo(1 / 12.34, 0.0001));
      expect(solve.measuredTurnCountFor(moveGap), isNull);
      expect(solve.turnsPerSecondFor(moveGap), isNull);
      expect(solve.hasVerifiedTime, isTrue);
    },
  );
}
