import 'practice_session.dart';
import 'solve_average.dart';
import 'solve_analysis.dart';
import 'solve_method.dart';
import 'solve_recording.dart';

enum SolveStartTrigger {
  manual('manual'),
  firstMove('first_move'),
  inspectionTimeout('inspection_timeout');

  const SolveStartTrigger(this.serializedValue);

  final String serializedValue;

  static SolveStartTrigger? fromSerializedValue(String? value) {
    if (value == null) return null;
    for (final trigger in values) {
      if (trigger.serializedValue == value) return trigger;
    }
    return null;
  }
}

enum SolveOutcome {
  completed,
  dnf,
  dns,
  unknown;

  bool get isFailure => this == dnf || this == dns;

  static SolveOutcome fromSerializedValue(String? value) => value == null
      ? completed
      : values.firstWhere(
          (outcome) => outcome.name == value,
          orElse: () => unknown,
        );
}

enum SolveTimingIssue {
  startNotObserved('start_not_observed', 1),
  finishNotObserved('finish_not_observed', 2),
  recoveryTimedOut('recovery_timed_out', 4),
  finishBeforeStart('finish_before_start', 8),
  cubeConnectionLost('cube_connection_lost', 16),
  cubeReconnectTimedOut('cube_reconnect_timed_out', 32),
  cubeStateChangedWhileDisconnected(
    'cube_state_changed_while_disconnected',
    64,
  );

  const SolveTimingIssue(this.code, this.storageBit);

  final String code;

  /// Stable flag in the solve summary, independent of enum ordering.
  final int storageBit;
}

/// The normalized source that completed a solve.
///
/// Known sources are constants so application code cannot persist accidental
/// spelling variants. Unknown serialized values are retained verbatim to keep
/// imported history forward-compatible and lossless.
final class SolveInputSource {
  const SolveInputSource._(this.serializedValue);

  static const manual = SolveInputSource._('manual');
  static const manualMoves = SolveInputSource._('manual_moves');
  static const smartCube = SolveInputSource._('smart_cube');
  static const smartCubeState = SolveInputSource._('smart_cube_state');

  static const values = [manual, manualMoves, smartCube, smartCubeState];

  factory SolveInputSource.fromSerializedValue(String value) {
    for (final source in values) {
      if (source.serializedValue == value) return source;
    }
    return SolveInputSource._(value);
  }

  final String serializedValue;

  String get displayLabel => switch (this) {
    manual => 'manual',
    manualMoves => 'manual moves',
    smartCube => 'smart cube',
    smartCubeState => 'smart cube state',
    _ => serializedValue.replaceAll('_', ' '),
  };

  @override
  bool operator ==(Object other) =>
      other is SolveInputSource && other.serializedValue == serializedValue;

  @override
  int get hashCode => serializedValue.hashCode;

  @override
  String toString() => serializedValue;
}

final class SolveRecord {
  SolveRecord({
    required this.id,
    required this.scramble,
    required this.elapsed,
    Duration? elapsedUpperBound,
    required this.moveCount,
    this.isMoveCountReliable = true,
    required this.createdAt,
    this.inputSource = SolveInputSource.manual,
    this.inspectionElapsed,
    this.startTrigger,
    bool isTimingReliable = true,
    Set<SolveTimingIssue> timingIssues = const {},
    this.hasRecording = false,
    this.hasUsableStepAnalysis = false,
    this.outcome = SolveOutcome.completed,
    this.sessionId = defaultPracticeSessionId,
    this.sessionName = 'SpeedSolving',
    SolveMethodConfig? method,
  }) : elapsedUpperBound =
           outcome == SolveOutcome.completed &&
               (!isTimingReliable || timingIssues.isNotEmpty) &&
               elapsedUpperBound != null &&
               elapsedUpperBound > Duration.zero
           ? elapsedUpperBound
           : null,
       isTimingReliable = isTimingReliable && timingIssues.isEmpty,
       timingIssues = Set.unmodifiable(timingIssues),
       method = method ?? SolveMethodConfig.preset(SolveMethodPreset.cfop);

  final String id;
  final String scramble;

  /// The observed elapsed time, which may end at an abort or interruption.
  final Duration elapsed;

  /// Conservative upper bound, never used as a measured result.
  final Duration? elapsedUpperBound;

  /// Face-turn count for new solves; older saved summaries retain their count.
  final int moveCount;
  final bool isMoveCountReliable;
  final DateTime createdAt;
  final SolveInputSource inputSource;
  final Duration? inspectionElapsed;
  final SolveStartTrigger? startTrigger;
  final String sessionId;
  final String sessionName;
  final SolveMethodConfig method;

  /// False when recovery or a state report leaves a solve boundary unobserved.
  final bool isTimingReliable;
  final Set<SolveTimingIssue> timingIssues;
  final bool hasRecording;
  final bool hasUsableStepAnalysis;
  final SolveOutcome outcome;

  bool get hasVerifiedTime =>
      outcome == SolveOutcome.completed && isTimingReliable;

  /// A confirmed failure occupies a window slot regardless of timing evidence.
  bool get isAverageEligible => hasVerifiedTime || outcome.isFailure;

  /// Eligibility before the method filter and time trim of any particular window.
  bool canContributeStepData([SolveAnalysis? analysis]) =>
      hasVerifiedTime &&
      (analysis?.supportsStepAverages ?? hasUsableStepAnalysis);

  SolveRecord copyWith({
    int? moveCount,
    bool? hasRecording,
    bool? hasUsableStepAnalysis,
  }) => SolveRecord(
    id: id,
    scramble: scramble,
    elapsed: elapsed,
    elapsedUpperBound: elapsedUpperBound,
    moveCount: moveCount ?? this.moveCount,
    isMoveCountReliable: isMoveCountReliable,
    createdAt: createdAt,
    inputSource: inputSource,
    inspectionElapsed: inspectionElapsed,
    startTrigger: startTrigger,
    isTimingReliable: isTimingReliable,
    timingIssues: timingIssues,
    hasRecording: hasRecording ?? this.hasRecording,
    hasUsableStepAnalysis: hasUsableStepAnalysis ?? this.hasUsableStepAnalysis,
    outcome: outcome,
    sessionId: sessionId,
    sessionName: sessionName,
    method: method,
  );

  /// A current analysis can correct the count of an older recorded solve.
  int turnCountFor(SolveAnalysis? analysis) =>
      analysis != null && analysis.isComplete && !analysis.isOutdated
      ? analysis.moveCount
      : moveCount;

  int? measuredTurnCountFor(SolveAnalysis? analysis) =>
      hasMoveMetrics &&
          !(analysis?.recordingIssues.any(
                (issue) => issue.interruptsMoveSequence,
              ) ??
              false)
      ? turnCountFor(analysis)
      : null;

  double? turnsPerSecondFor(SolveAnalysis? analysis) {
    if (!hasVerifiedTime || elapsed.inMilliseconds == 0) return null;
    final turns = measuredTurnCountFor(analysis);
    return turns == null ? null : turns / (elapsed.inMilliseconds / 1000);
  }

  double? get turnsPerSecond => turnsPerSecondFor(null);

  bool get hasMoveMetrics =>
      isMoveCountReliable &&
      (moveCount > 0 || inputSource != SolveInputSource.manual);

  Map<String, Object?> toJson() => {
    'id': id,
    'scramble': scramble,
    'elapsed_ms': hasVerifiedTime ? elapsed.inMilliseconds : null,
    'recorded_elapsed_ms': elapsed.inMilliseconds,
    if (elapsedUpperBound case final bound?)
      'elapsed_upper_bound_us': bound.inMicroseconds,
    'timing_reliable': isTimingReliable,
    if (timingIssues.isNotEmpty)
      'timing_issues': [for (final issue in timingIssues) issue.code],
    'outcome': outcome.name,
    'move_count': moveCount,
    if (!isMoveCountReliable) 'move_count_reliable': false,
    'created_at': createdAt.toIso8601String(),
    'input_source': inputSource.serializedValue,
    'inspection_elapsed_ms': inspectionElapsed?.inMilliseconds,
    'start_trigger': startTrigger?.serializedValue,
    'session_id': sessionId,
    'session_name': sessionName,
    'method': method.toJson(),
  };

  factory SolveRecord.fromJson(Map<String, Object?> json) => SolveRecord(
    id: json['id']! as String,
    scramble: json['scramble']! as String,
    elapsed: Duration(
      milliseconds:
          (json['recorded_elapsed_ms'] as int?) ??
          (json['elapsed_ms'] as int?) ??
          0,
    ),
    elapsedUpperBound: switch (json['elapsed_upper_bound_us']) {
      final int microseconds => Duration(microseconds: microseconds),
      _ => null,
    },
    isTimingReliable:
        (json['timing_reliable'] as bool?) ?? json['elapsed_ms'] != null,
    timingIssues: {
      if (json['timing_issues'] case final List<Object?> codes)
        for (final issue in SolveTimingIssue.values)
          if (codes.contains(issue.code)) issue,
    },
    outcome: SolveOutcome.fromSerializedValue(json['outcome'] as String?),
    hasRecording: json['recording'] is Map,
    moveCount: json['move_count']! as int,
    isMoveCountReliable: json['move_count_reliable'] != false,
    createdAt: DateTime.parse(json['created_at']! as String),
    inputSource: SolveInputSource.fromSerializedValue(
      (json['input_source'] as String?) ??
          SolveInputSource.manual.serializedValue,
    ),
    inspectionElapsed: switch (json['inspection_elapsed_ms']) {
      final int milliseconds => Duration(milliseconds: milliseconds),
      _ => null,
    },
    startTrigger: SolveStartTrigger.fromSerializedValue(
      json['start_trigger'] as String?,
    ),
    sessionId: (json['session_id'] as String?) ?? defaultPracticeSessionId,
    sessionName: (json['session_name'] as String?) ?? 'SpeedSolving',
    method: switch (json['method']) {
      final Map<String, Object?> value => SolveMethodConfig.fromJson(value),
      final Map value => SolveMethodConfig.fromJson(
        value.cast<String, Object?>(),
      ),
      _ => SolveMethodConfig.preset(SolveMethodPreset.cfop),
    },
  );
}

/// Newest first, including a stable tie-breaker for equal timestamps.
int compareSolveOrder(SolveRecord first, SolveRecord second) {
  final timeOrder = second.createdAt.compareTo(first.createdAt);
  return timeOrder != 0 ? timeOrder : second.id.compareTo(first.id);
}

abstract interface class SolveHistoryRepository {
  Future<List<SolveRecord>> load();

  Future<SolveRecording?> loadRecording(String solveId);

  Future<void> add(SolveRecord solve, {SolveRecording? recording});

  Future<void> delete(String id);

  Future<void> deleteSession(String sessionId);
}

/// Persistent repositories atomically delete a session and save its replacement
/// selection without accepting a callback that could use another connection.
abstract interface class SessionHistoryRepository {
  Future<void> deleteSessionWithSettings(
    String sessionId, {
    required List<PracticeSession> sessions,
    required String selectedId,
  });
}

abstract interface class SolveAnalysisRepository {
  Future<SolveAnalysis?> loadAnalysis(String solveId);

  Future<void> saveAnalysis(String solveId, SolveAnalysis analysis);
}

/// A captured, immutable export payload whose decoding may be deferred until
/// after the history write queue has been released.
final class SolveExportEvidence {
  const SolveExportEvidence(this._encode);

  final Map<String, Object?> Function() _encode;

  Map<String, Object?> toJson() => _encode();
}

/// Captures evidence in bulk before later deletes can remove its source rows.
abstract interface class SolveExportRepository {
  Future<Map<String, SolveExportEvidence>> loadExportEvidence(
    List<String> solveIds,
  );
}

/// Keeps rolling averages and their anchor solve changes atomic with history.
abstract interface class SolveAverageRepository {
  Future<List<SolveAverageRecord>> loadAverages();

  Future<void> addWithAverages(
    SolveRecord solve, {
    SolveRecording? recording,
    required List<SolveAverageRecord> averages,
  });

  Future<void> deleteWithAverages(
    String solveId, {
    required Set<String> affectedEndSolveIds,
    required List<SolveAverageRecord> replacements,
  });

  Future<void> replaceAllAverages(List<SolveAverageRecord> averages);
}

final class MemorySolveHistoryRepository
    implements
        SolveHistoryRepository,
        SolveAnalysisRepository,
        SolveAverageRepository {
  final List<SolveRecord> _solves = [];
  final Map<String, SolveRecording> _recordingsBySolveId = {};
  final Map<String, SolveAnalysis> _analysesBySolveId = {};
  final Map<String, SolveAverageRecord> _averagesById = {};

  @override
  Future<List<SolveAverageRecord>> loadAverages() async =>
      List.unmodifiable(_averagesById.values);

  @override
  Future<void> addWithAverages(
    SolveRecord solve, {
    SolveRecording? recording,
    required List<SolveAverageRecord> averages,
  }) async {
    await add(solve, recording: recording);
    for (final average in averages) {
      _averagesById[average.id] = average;
    }
  }

  @override
  Future<void> deleteWithAverages(
    String solveId, {
    required Set<String> affectedEndSolveIds,
    required List<SolveAverageRecord> replacements,
  }) async {
    await delete(solveId);
    _averagesById.removeWhere(
      (_, average) => affectedEndSolveIds.contains(average.endSolveId),
    );
    for (final average in replacements) {
      _averagesById[average.id] = average;
    }
  }

  @override
  Future<void> replaceAllAverages(List<SolveAverageRecord> averages) async {
    _averagesById.clear();
    for (final average in averages) {
      _averagesById[average.id] = average;
    }
  }

  @override
  Future<List<SolveRecord>> load() async => List.unmodifiable([
    for (final solve in _solves)
      solve.copyWith(
        hasUsableStepAnalysis:
            _analysesBySolveId[solve.id]?.supportsStepAverages ?? false,
      ),
  ]);

  @override
  Future<SolveRecording?> loadRecording(String solveId) async =>
      _recordingsBySolveId[solveId];

  @override
  Future<SolveAnalysis?> loadAnalysis(String solveId) async =>
      _analysesBySolveId[solveId];

  @override
  Future<void> add(SolveRecord solve, {SolveRecording? recording}) async {
    _solves.removeWhere((stored) => stored.id == solve.id);
    _solves.add(solve.copyWith(hasRecording: recording != null));
    if (recording == null) {
      _recordingsBySolveId.remove(solve.id);
    } else {
      _recordingsBySolveId[solve.id] = recording;
    }
  }

  @override
  Future<void> saveAnalysis(String solveId, SolveAnalysis analysis) async {
    _analysesBySolveId[solveId] = analysis;
  }

  @override
  Future<void> delete(String id) async {
    _solves.removeWhere((solve) => solve.id == id);
    _recordingsBySolveId.remove(id);
    _analysesBySolveId.remove(id);
    _averagesById.removeWhere((_, average) => average.endSolveId == id);
  }

  @override
  Future<void> deleteSession(String sessionId) async {
    final deletedIds = {
      for (final solve in _solves)
        if (solve.sessionId == sessionId) solve.id,
    };
    _solves.removeWhere((solve) => solve.sessionId == sessionId);
    for (final id in deletedIds) {
      _recordingsBySolveId.remove(id);
      _analysesBySolveId.remove(id);
    }
    _averagesById.removeWhere((_, average) => average.sessionId == sessionId);
  }
}
