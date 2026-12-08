import '../../cube/domain/cube_model.dart';

/// Tracks preparation against an immutable scramble. Confirmed positions
/// survive detours; only the off-scramble path is shortened by loops.
final class ScrambleGuidance {
  ScrambleGuidance(this._scramble) {
    final state = CubeState.solved();
    _confirm(state.facelets, 0);
    for (final move in _scramble.moves) {
      final clockwise = CubeMove(move.face);
      final counterclockwise = clockwise.inverse;
      final clockwisePartial = move.turns == 2
          ? (state.copy()..apply(clockwise)).facelets
          : null;
      final counterclockwisePartial = move.turns == 2
          ? (state.copy()..apply(counterclockwise)).facelets
          : null;
      state.apply(move);
      _steps.add((
        facelets: state.facelets,
        clockwisePartial: clockwisePartial,
        counterclockwisePartial: counterclockwisePartial,
      ));
    }
  }

  final CubeScramble _scramble;
  final _steps =
      <
        ({
          String facelets,
          String? clockwisePartial,
          String? counterclockwisePartial,
        })
      >[];
  final _confirmed = <String, _Checkpoint>{};
  final _detour = <({CubeMove move, String facelets})>[];
  late _Checkpoint _checkpoint;

  int get completedMoves => _checkpoint.completedMoves;
  bool get isCorrecting => _detour.isNotEmpty;
  int get partialTurns =>
      !isCorrecting && _checkpoint.partialTurn != null ? 1 : 0;
  String get currentFacelets =>
      _detour.lastOrNull?.facelets ?? _checkpoint.facelets;

  List<CubeMove> get recoveryMoves => _reduce([
    for (final step in _detour.reversed) step.move.inverse,
    // The correction and visible scramble suffix use whole scramble tokens.
    if (_checkpoint.partialTurn case final turn? when isCorrecting)
      turn.inverse,
  ]);

  List<CubeMove> get moves => [
    if (isCorrecting) ...recoveryMoves,
    if (!isCorrecting && _checkpoint.partialTurn != null) ...[
      _checkpoint.partialTurn!,
      ..._scramble.moves.skip(completedMoves + 1),
    ] else
      ..._scramble.moves.skip(completedMoves),
  ];

  /// Seeds a finished preparation from exact live facelets without claiming
  /// that individual scramble turns were observed.
  void confirmTarget() {
    if (_steps.lastOrNull case final target?) {
      _confirm(target.facelets, _steps.length);
    }
  }

  void trackMove(CubeMove move, String facelets) {
    if (completedMoves < _steps.length) {
      final next = _steps[completedMoves];
      // Confirm the next prescribed position before restoring a repeated state.
      if (facelets == next.facelets) {
        _confirm(facelets, completedMoves + 1);
        return;
      }

      final face = _scramble.moves[completedMoves].face;
      if (facelets == next.clockwisePartial) {
        _confirm(facelets, completedMoves, CubeMove(face));
        return;
      }
      if (facelets == next.counterclockwisePartial) {
        _confirm(facelets, completedMoves, CubeMove(face, turns: 3));
        return;
      }
    }

    if (_confirmed[facelets] case final checkpoint?) {
      _checkpoint = checkpoint;
      _detour.clear();
      return;
    }

    final loopEnd = _detour.indexWhere((step) => step.facelets == facelets);
    if (loopEnd >= 0) {
      _detour.removeRange(loopEnd + 1, _detour.length);
    } else {
      _detour.add((move: move, facelets: facelets));
    }
  }

  void _confirm(String facelets, int completedMoves, [CubeMove? partialTurn]) {
    final candidate = _Checkpoint(facelets, completedMoves, partialTurn);
    final retained = _confirmed[facelets];
    _checkpoint = retained != null && retained.position > candidate.position
        ? retained
        : candidate;
    _confirmed[facelets] = _checkpoint;
    _detour.clear();
  }

  static List<CubeMove> _reduce(Iterable<CubeMove> moves) {
    final reduced = <CubeMove>[];
    for (final move in moves) {
      if (reduced.isEmpty || reduced.last.face != move.face) {
        reduced.add(move);
        continue;
      }
      final turns = (reduced.removeLast().turns + move.turns) % 4;
      if (turns != 0) reduced.add(CubeMove(move.face, turns: turns));
    }
    return reduced;
  }
}

final class _Checkpoint {
  const _Checkpoint(this.facelets, this.completedMoves, this.partialTurn);

  final String facelets;
  final int completedMoves;
  final CubeMove? partialTurn;

  int get position => 2 * completedMoves + (partialTurn == null ? 0 : 1);
}
