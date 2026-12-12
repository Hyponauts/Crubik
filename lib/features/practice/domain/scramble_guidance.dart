import '../../cube/domain/cube_model.dart';

/// Tracks preparation against an immutable scramble. Confirmed positions
/// survive detours; only the off-scramble path is shortened by loops.
final class ScrambleGuidance {
  ScrambleGuidance(this._scramble) {
    final state = CubeState.solved();
    _confirm(state.facelets, 0);
    for (var start = 0; start < _scramble.moves.length;) {
      final first = _scramble.moves[start];
      final next = _scramble.moves.elementAtOrNull(start + 1);
      final isOppositePair =
          next != null && first.face != next.face && first.axis == next.axis;
      final moves = [first, if (isOppositePair) next];
      _groups.add(_MoveGroup(start, moves, state));
      state.applyAll(moves);
      start += moves.length;
    }
    _targetFacelets = state.facelets;
  }

  final CubeScramble _scramble;
  final _groups = <_MoveGroup>[];
  final _confirmed = <String, _Checkpoint>{};
  final _detour = <({CubeMove move, String facelets})>[];
  late _Checkpoint _checkpoint;
  late final String _targetFacelets;

  _MoveGroup? get _group => _groups.elementAtOrNull(_checkpoint.groupIndex);
  bool get isCorrecting => _detour.isNotEmpty;
  String get currentFacelets =>
      _detour.lastOrNull?.facelets ?? _checkpoint.facelets;

  int get completedMoves {
    final group = _group;
    if (group == null) return _scramble.moves.length;
    return group.start + group.completedIn(_checkpoint.amounts);
  }

  bool isMoveCompleted(int index) {
    final group = _group;
    if (group == null || index < group.start) return true;
    final slot = index - group.start;
    return slot < group.moves.length &&
        _checkpoint.amounts[slot] == group.moves[slot].turns;
  }

  /// Visible progress inside an unfinished half-turn, in either direction.
  int partialTurnsAt(int index) {
    final group = _group;
    if (isCorrecting || group == null) return 0;
    final slot = index - group.start;
    return slot >= 0 && slot < group.moves.length && _isPartial(group, slot)
        ? 1
        : 0;
  }

  int? get nextMoveIndex {
    final group = _group;
    if (isCorrecting || group == null) return null;
    // Prefer finishing a half-turn already in progress before starting another.
    for (final slot in group.slots) {
      if (_isPartial(group, slot)) return group.start + slot;
    }
    return group.start +
        group.slots.firstWhere((slot) => !isMoveCompleted(group.start + slot));
  }

  List<CubeMove> get recoveryMoves {
    final group = _group;
    return _reduce([
      for (final step in _detour.reversed) step.move.inverse,
      // The visible suffix during a correction retains whole scramble tokens.
      if (isCorrecting && group != null)
        for (final slot in group.slots)
          if (_isPartial(group, slot))
            CubeMove(
              group.moves[slot].face,
              turns: _checkpoint.amounts[slot],
            ).inverse,
    ]);
  }

  List<CubeMove> get moves {
    final group = _group;
    if (group == null) return recoveryMoves;
    final next = nextMoveIndex;
    return [
      if (isCorrecting) ...recoveryMoves,
      if (next != null) _remainingMove(group, next - group.start),
      for (final slot in group.slots)
        if (group.start + slot != next && !isMoveCompleted(group.start + slot))
          _remainingMove(group, slot),
      ..._scramble.moves.skip(group.start + group.moves.length),
    ];
  }

  bool _isPartial(_MoveGroup group, int slot) {
    final amount = _checkpoint.amounts[slot];
    return amount != 0 && amount != group.moves[slot].turns;
  }

  CubeMove _remainingMove(_MoveGroup group, int slot) {
    final move = group.moves[slot];
    return !isCorrecting && _isPartial(group, slot)
        ? CubeMove(move.face, turns: _checkpoint.amounts[slot])
        : move;
  }

  /// Seeds a finished preparation from exact live facelets without claiming
  /// that individual scramble turns were observed.
  void confirmTarget() => _confirm(_targetFacelets, _groups.length);

  void trackMove(CubeMove move, String facelets) {
    final group = _group;
    if (group != null) {
      for (final slot in group.slots) {
        if (isMoveCompleted(group.start + slot)) continue;
        for (final amount in _MoveGroup.possibleAmounts(group.moves[slot])) {
          if (amount == _checkpoint.amounts[slot]) continue;
          final first = slot == 0 ? amount : _checkpoint.amounts[0];
          final second = slot == 1 ? amount : _checkpoint.amounts[1];
          if (group.facelets[(first, second)] != facelets) continue;

          // A partial half-turn can return to zero without undoing its partner.
          // A later group is never inferred from an unverified position.
          if (group.isComplete(first, second)) {
            _confirm(facelets, _checkpoint.groupIndex + 1);
          } else {
            _confirm(facelets, _checkpoint.groupIndex, [first, second]);
          }
          return;
        }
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

  void _confirm(
    String facelets,
    int groupIndex, [
    List<int> amounts = const [0, 0],
  ]) {
    final candidate = _Checkpoint(facelets, groupIndex, amounts);
    final retained = _confirmed[facelets];
    _checkpoint = retained != null && _position(retained) > _position(candidate)
        ? retained
        : candidate;
    _confirmed[facelets] = _checkpoint;
    _detour.clear();
  }

  int _position(_Checkpoint checkpoint) {
    final group = _groups.elementAtOrNull(checkpoint.groupIndex);
    if (group == null) return _scramble.moves.length * 3;
    final completed = group.completedIn(checkpoint.amounts);
    final started = checkpoint.amounts.where((amount) => amount != 0).length;
    // A full move outranks either or both partial half-turns in one group.
    return (group.start + completed) * 3 + started - completed;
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

final class _MoveGroup {
  _MoveGroup(this.start, this.moves, CubeState base) {
    final secondAmounts = moves.length == 2
        ? possibleAmounts(moves.last)
        : const [0];
    for (final first in possibleAmounts(moves.first)) {
      for (final second in secondAmounts) {
        final state = base.copy();
        if (first != 0) state.apply(CubeMove(moves.first.face, turns: first));
        if (second != 0) state.apply(CubeMove(moves.last.face, turns: second));
        facelets[(first, second)] = state.facelets;
      }
    }
  }

  final int start;
  final List<CubeMove> moves;
  final facelets = <(int, int), String>{};

  Iterable<int> get slots => Iterable<int>.generate(moves.length);

  int completedIn(List<int> amounts) =>
      slots.where((slot) => amounts[slot] == moves[slot].turns).length;

  bool isComplete(int first, int second) =>
      first == moves.first.turns &&
      (moves.length == 1 || second == moves.last.turns);

  static List<int> possibleAmounts(CubeMove move) =>
      move.turns == 2 ? const [0, 2, 1, 3] : [0, move.turns];
}

final class _Checkpoint {
  const _Checkpoint(this.facelets, this.groupIndex, this.amounts);

  final String facelets;
  final int groupIndex;
  final List<int> amounts;
}
