import 'package:crubik/features/cube/domain/cube_model.dart';
import 'package:crubik/features/practice/domain/scramble_guidance.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final (first, second) in [('U', 'D2'), ("L'", 'R'), ('F2', "B'")]) {
    test('accepts $first $second in either order', () {
      for (final reversed in [false, true]) {
        final scramble = CubeScramble.parse('$first $second');
        final tracker = _Tracker(scramble);
        final early = reversed ? 1 : 0;
        final late = 1 - early;

        tracker.turn(scramble.moves[early].notation);
        expect(tracker.guidance.completedMoves, 1);
        expect(tracker.guidance.isMoveCompleted(early), isTrue);
        expect(tracker.guidance.isMoveCompleted(late), isFalse);
        expect(tracker.guidance.nextMoveIndex, late);
        expect(tracker.guidance.recoveryMoves, isEmpty);
        tracker.turn(scramble.moves[late].notation);

        expect(tracker.guidance.completedMoves, 2);
        expect(tracker.guidance.moves, isEmpty);
        expect(
          tracker.live.facelets,
          (CubeState.solved()..applyAll(scramble.moves)).facelets,
        );
      }
    });
  }

  test('keeps split half-turns independently across the pair', () {
    final tracker = _Tracker(CubeScramble.parse('U2 D2 F'));

    tracker.turn("D' U D'");
    expect(tracker.guidance.isMoveCompleted(1), isTrue);
    expect(tracker.guidance.partialTurnsAt(0), 1);
    expect(tracker.guidance.moves, CubeScramble.parse('U F').moves);
    expect(tracker.guidance.recoveryMoves, isEmpty);

    tracker.turn('U');
    expect(tracker.guidance.completedMoves, 2);
    expect(tracker.guidance.nextMoveIndex, 2);
  });

  for (final (scramble, turns, completed, pending, remaining) in [
    ('U2 D2 R', "U D2 U'", 1, 0, 'U2 R'),
    ('U D2 F', "D' U D", 0, 1, 'D2 F'),
  ]) {
    test('undoes a partial half-turn in $scramble with $turns', () {
      final tracker = _Tracker(CubeScramble.parse(scramble));

      tracker.turn(turns);

      expect(tracker.guidance.isCorrecting, isFalse);
      expect(tracker.guidance.recoveryMoves, isEmpty);
      expect(tracker.guidance.completedMoves, 1);
      expect(tracker.guidance.isMoveCompleted(completed), isTrue);
      expect(tracker.guidance.partialTurnsAt(pending), 0);
      expect(tracker.guidance.nextMoveIndex, pending);
      expect(tracker.guidance.moves, CubeScramble.parse(remaining).moves);

      tracker.turn(remaining);
      expect(tracker.guidance.moves, isEmpty);
    });
  }

  test('recovery handles two partial half-turns in opposite directions', () {
    final scramble = CubeScramble.parse('U2 D2 R');
    final tracker = _Tracker(scramble);
    tracker.turn("U D' F");

    expect(tracker.guidance.isCorrecting, isTrue);
    expect(tracker.guidance.nextMoveIndex, isNull);
    expect(tracker.guidance.recoveryMoves, CubeScramble.parse("F' U' D").moves);
    expect(
      (tracker.live.copy()..applyAll(tracker.guidance.moves)).facelets,
      (CubeState.solved()..applyAll(scramble.moves)).facelets,
    );

    tracker.turn("F'");
    expect(tracker.guidance.isCorrecting, isFalse);
    expect(tracker.guidance.partialTurnsAt(0), 1);
    expect(tracker.guidance.partialTurnsAt(1), 1);
    expect(tracker.guidance.moves, CubeScramble.parse("U D' R").moves);

    tracker.turn("D' U R");
    expect(tracker.guidance.completedMoves, scramble.moves.length);
    expect(tracker.guidance.moves, isEmpty);
  });

  test('does not credit a later group, the wrong direction, or duplicates', () {
    final tracker = _Tracker(CubeScramble.parse("L' R F U"));

    tracker.turn('R F');
    expect(tracker.guidance.completedMoves, 1);
    expect(tracker.guidance.recoveryMoves, CubeScramble.parse("F'").moves);
    tracker.turn("F' L");
    expect(tracker.guidance.completedMoves, 1);
    expect(tracker.guidance.recoveryMoves, CubeScramble.parse("L'").moves);
    tracker.turn("L' R");
    expect(tracker.guidance.completedMoves, 1);
    expect(tracker.guidance.recoveryMoves, CubeScramble.parse("R'").moves);
    tracker.turn("R' L'");
    expect(tracker.guidance.moves, CubeScramble.parse('F U').moves);
  });

  test(
    'returns from closed detours without dropping out-of-order progress',
    () {
      final tracker = _Tracker(CubeScramble.parse('U D2 F R'));
      tracker.turn('D2');
      final checkpoint = tracker.live.facelets;

      tracker.turn("L R L' R'");
      expect(tracker.live.facelets, checkpoint);
      expect(tracker.guidance.isMoveCompleted(1), isTrue);
      expect(tracker.guidance.moves, CubeScramble.parse('U F R').moves);

      tracker.turn('D2');
      expect(tracker.guidance.completedMoves, 0);
      tracker.turn('D2');
      expect(tracker.guidance.isMoveCompleted(1), isTrue);
      expect(tracker.guidance.recoveryMoves, isEmpty);
    },
  );
}

final class _Tracker {
  _Tracker(CubeScramble scramble) : guidance = ScrambleGuidance(scramble);

  final live = CubeState.solved();
  final ScrambleGuidance guidance;

  void turn(String notation) {
    for (final move in CubeScramble.parse(notation).moves) {
      live.apply(move);
      guidance.trackMove(move, live.facelets);
    }
  }
}
