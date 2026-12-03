import 'package:crubik/features/practice/domain/solve_record.dart';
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
}
