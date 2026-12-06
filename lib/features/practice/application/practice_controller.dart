import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../core/time/monotonic_clock.dart';
import '../../cube/domain/cube_model.dart';
import '../../cube/domain/smart_cube_device.dart';
import '../../cube/domain/smart_cube_event.dart';
import '../domain/countable_solve.dart';
import '../domain/practice_session.dart';
import '../domain/solve_analysis.dart';
import '../domain/solve_average.dart';
import '../domain/solve_method.dart';
import '../domain/solve_record.dart';
import '../domain/solve_recording.dart';
import 'solve_analyzer.dart';
import 'solve_history.dart';
import 'solve_recording_builder.dart';
import 'solve_statistics.dart';

enum PracticePhase {
  manualReady,
  awaitingCubeState,
  needsSolvedCube,
  scrambling,
  inspectionDelay,
  inspection,
  solving,
}

enum PracticeInputMode { unselected, demo, smartCube }

extension PracticePhaseState on PracticePhase {
  bool get isAttemptInProgress => switch (this) {
    PracticePhase.inspectionDelay ||
    PracticePhase.inspection ||
    PracticePhase.solving => true,
    _ => false,
  };

  bool get isBeforeSolve => switch (this) {
    PracticePhase.awaitingCubeState ||
    PracticePhase.needsSolvedCube ||
    PracticePhase.scrambling => true,
    _ => false,
  };
}

abstract interface class SolveClock {
  Duration get elapsed;

  void reset();

  void startAt(Duration hostTimestamp);

  void stopAt(Duration hostTimestamp);
}

final class MonotonicSolveClock implements SolveClock {
  MonotonicSolveClock(this._monotonicClock);

  final MonotonicClock _monotonicClock;
  Duration? _startedAt;
  Duration? _stoppedAt;

  @override
  Duration get elapsed {
    final startedAt = _startedAt;
    if (startedAt == null) return Duration.zero;
    final end = _stoppedAt ?? _monotonicClock.now;
    if (end < startedAt) return Duration.zero;
    return end - startedAt;
  }

  @override
  void reset() {
    _startedAt = null;
    _stoppedAt = null;
  }

  @override
  void startAt(Duration hostTimestamp) {
    _startedAt = hostTimestamp;
    _stoppedAt = null;
  }

  @override
  void stopAt(Duration hostTimestamp) {
    final startedAt = _startedAt;
    if (startedAt == null) return;
    _stoppedAt = hostTimestamp < startedAt ? startedAt : hostTimestamp;
  }
}

final class PracticeController extends ChangeNotifier {
  static const defaultPreInspectionDelay = Duration(seconds: 3);
  static const defaultInspectionDuration = Duration(seconds: 15);
  static const cubeReconnectWindow = Duration(minutes: 2);

  PracticeController({
    required FutureOr<CubeScramble> Function() nextScramble,
    SolveHistoryRepository? repository,
    PracticeSessionStore? sessionStore,
    SolveAnalyzer analyzer = const SolveAnalyzer(),
    SolveClock? clock,
    MonotonicClock? monotonicClock,
    DateTime Function()? now,
    Duration preInspectionDelay = defaultPreInspectionDelay,
    Duration inspectionDuration = defaultInspectionDuration,
  }) : this._(
         nextScramble,
         repository,
         sessionStore,
         analyzer,
         clock,
         monotonicClock,
         now,
         preInspectionDelay,
         inspectionDuration,
       );

  PracticeController._(
    this._nextScramble,
    SolveHistoryRepository? repository,
    PracticeSessionStore? sessionStore,
    this._analyzer,
    SolveClock? clock,
    MonotonicClock? monotonicClock,
    DateTime Function()? now,
    this.preInspectionDelay,
    this.inspectionDuration,
  ) : _now = now ?? DateTime.now {
    _monotonicClock = monotonicClock ?? StopwatchMonotonicClock();
    _clock = clock ?? MonotonicSolveClock(_monotonicClock);
    _history = SolveHistory(
      repository: repository ?? MemorySolveHistoryRepository(),
      now: _now,
      onPersistenceChanged: () {
        if (!_disposed) notifyListeners();
      },
    );
    _sessionStore = sessionStore ?? MemoryPracticeSessionStore();
    final defaultSession = PracticeSession.defaultSession();
    _sessions.add(defaultSession);
    _selectedSessionId = defaultSession.id;
    _requestNextScramble(notify: false);
  }

  final FutureOr<CubeScramble> Function() _nextScramble;
  late final SolveClock _clock;
  late final MonotonicClock _monotonicClock;
  final DateTime Function() _now;
  final SolveAnalyzer _analyzer;
  late final SolveHistory _history;
  late final PracticeSessionStore _sessionStore;
  final List<PracticeSession> _sessions = [];
  late String _selectedSessionId;
  final Map<String, SolveAnalysis> _analyses = {};
  final Map<String, Future<SolveAnalysis?>> _analysisRequests = {};
  bool _sessionsInitialized = false;
  PracticeSession? _attemptSession;
  ({List<PracticeSession> sessions, String selectedId, bool persist})?
  _deferredSessionSettings;
  bool _isResettingCubeState = false;
  final Duration preInspectionDelay;
  final Duration inspectionDuration;
  final ChangeNotifier _clockTicks = ChangeNotifier();

  CubeScramble? _scramble;
  CubeState? _scrambleTarget;
  CubeState _cubeState = CubeState.solved();
  final List<CubeMove> _preparationMoves = [];
  final List<CubeMove> _currentMoves = [];
  final SolveRecordingBuilder _recordingBuilder = SolveRecordingBuilder();
  PracticePhase _phase = PracticePhase.manualReady;
  PracticeInputMode _inputMode = PracticeInputMode.unselected;
  Timer? _ticker;
  Timer? _cubeReconnectTimer;
  Duration? _cubeLinkLostAt;
  bool _hasAuthoritativeCubeState = false;
  PracticeInputMode? _attemptInputMode;
  Duration? _preInspectionDeadline;
  Duration? _inspectionStartedAt;
  Duration? _inspectionDeadline;
  Duration? _inspectionElapsed;
  Duration? _solveStartedAt;
  bool _canBoundFromInspectionDeadline = false;
  Object? _activeSolveToken;
  final Set<SolveTimingIssue> _timingIssues = {};
  SolveStartTrigger? _startTrigger;
  CubeMove? _lastAppliedMove;
  int _cubeMoveRevision = 0;
  SolveRecord? _pendingSolveReview;
  bool _isPreparingScramble = false;
  Object? _scramblePreparationError;
  int _scrambleRequest = 0;
  bool _disposed = false;

  CubeScramble get scramble => _scramble!;

  /// The latest generated sequence, including while a replacement is prepared.
  CubeScramble? get displayedScramble => _scramble;

  bool get hasScramble =>
      _scramble != null &&
      _scrambleTarget != null &&
      !_isPreparingScramble &&
      _scramblePreparationError == null;
  bool get isPreparingScramble => _isPreparingScramble;
  Object? get scramblePreparationError => _scramblePreparationError;
  CubeState get cubeState => _cubeState;
  List<CubeMove> get currentMoves => List.unmodifiable(_currentMoves);
  List<SolveRecord> get allSolves => _history.records;
  List<SolveAverageRecord> averagesFor(SolveAverageKind kind) =>
      _history.averagesFor(_selectedSessionId, kind);
  SolveAverageWindow? windowForAverage(SolveAverageRecord average) =>
      _history.windowFor(average);

  /// Loads only the trimmed window when an average is expanded.
  Future<SolveAverageDetails?> detailsForAverage(
    SolveAverageRecord average,
  ) async {
    final window = _history.windowFor(average);
    if (window == null) return null;
    final anchorMethod = window.anchor.method;
    final sameMethodSolves = window.includedSolves
        .where((solve) => solve.method.matches(anchorMethod))
        .toList();
    final analyses = await _analysesFor(window.includedSolves);
    final analysesById = {
      for (var index = 0; index < window.includedSolves.length; index++)
        window.includedSolves[index].id: analyses[index],
    };
    final telemetryContributors = {
      for (final solve in sameMethodSolves)
        if (analysesById[solve.id] case final analysis?
            when solve.canContributeStepData(analysis))
          solve.id: analysis,
    };
    return SolveAverageDetails(
      finishedSolveCount: window.includedSolves.length,
      eligibleSolveCount: sameMethodSolves.length,
      telemetryContributorIds: telemetryContributors.keys.toSet(),
      stages: SolveStatistics.averageStages(
        telemetryContributors.values,
        order: anchorMethod.stages,
      ),
      metrics: SolveStatistics.averageMetrics(
        includedSolves: window.includedSolves,
        sameMethodSolves: sameMethodSolves,
        analysesById: analysesById,
      ),
    );
  }

  List<SolveRecord> get solves => List.unmodifiable(
    _history.records.where((solve) => solve.sessionId == _selectedSessionId),
  );
  SolveRecord? get lastEligibleSolve => _history.records
      .where(
        (solve) =>
            solve.sessionId == _selectedSessionId && solve.isAverageEligible,
      )
      .firstOrNull;
  List<PracticeSession> get sessions => List.unmodifiable(_sessions);
  PracticeSession get selectedSession =>
      _sessions.firstWhere((session) => session.id == _selectedSessionId);
  PracticePhase get phase => _phase;
  PracticeInputMode get inputMode => _inputMode;
  Duration get elapsed => _clock.elapsed;
  bool get attemptInProgress => _phase.isAttemptInProgress;
  Object? get activeSolveToken =>
      _phase == PracticePhase.solving ? _activeSolveToken : null;
  bool get isResettingCubeState => _isResettingCubeState;
  bool get canChangeScramble =>
      hasScramble &&
      !_isPreparingScramble &&
      _inputMode != PracticeInputMode.unselected &&
      !attemptInProgress &&
      !_isResettingCubeState;
  bool get smartCubeWorkflowActive => _inputMode == PracticeInputMode.smartCube;
  bool get isRecoveringCube => _cubeLinkLostAt != null;
  CubeMove? get lastAppliedMove => _lastAppliedMove;
  int get cubeMoveRevision => _cubeMoveRevision;
  SolveRecord? get pendingSolveReview => _pendingSolveReview;
  Listenable get clockTicks => _clockTicks;
  Object? get persistenceError => _history.persistenceError;
  bool get hasPendingHistoryWrites => _history.hasPendingWrites;
  int get historyRevision => _history.revision;

  Duration get preInspectionRemaining {
    if (_phase != PracticePhase.inspectionDelay) return Duration.zero;
    final deadline = _preInspectionDeadline;
    if (deadline == null) return Duration.zero;
    final remaining = deadline - _monotonicClock.now;
    return remaining.isNegative ? Duration.zero : remaining;
  }

  Duration get inspectionRemaining {
    if (_phase != PracticePhase.inspection) return Duration.zero;
    final deadline = _inspectionDeadline;
    if (deadline == null) return Duration.zero;
    final remaining = deadline - _monotonicClock.now;
    return remaining.isNegative ? Duration.zero : remaining;
  }

  List<CubeMove> get scrambleGuidance {
    if (_phase != PracticePhase.scrambling) return const [];
    return List.unmodifiable(_buildScrambleGuidance());
  }

  CubeMove? get nextScrambleMove => scrambleGuidance.firstOrNull;

  int get completedScrambleMoveCount => _scrambleProgress.completedMoves;

  int get partialScrambleMoveTurnCount => _scrambleProgress.partialTurns;

  List<CubeMove> get scrambleRecoveryMoves {
    if (_phase != PracticePhase.scrambling || !guidanceIsCorrection) {
      return const [];
    }
    return List.unmodifiable(_buildScrambleRecoveryMoves());
  }

  ({int completedMoves, int partialTurns, bool isCorrection})
  get _scrambleProgress {
    final scramble = _scramble;
    if (!smartCubeWorkflowActive || scramble == null) {
      return (completedMoves: 0, partialTurns: 0, isCorrection: false);
    }
    if (_phase.isAttemptInProgress) {
      return (
        completedMoves: scramble.moves.length,
        partialTurns: 0,
        isCorrection: false,
      );
    }

    var preparationIndex = 0;
    var completedMoves = 0;
    for (final expected in scramble.moves) {
      if (preparationIndex >= _preparationMoves.length) break;
      final actual = _preparationMoves[preparationIndex];
      if (actual == expected) {
        preparationIndex++;
        completedMoves++;
        continue;
      }

      final isDirectionNeutralDoublePartial =
          expected.turns == 2 &&
          actual.face == expected.face &&
          actual.turns != 2 &&
          preparationIndex == _preparationMoves.length - 1;
      if (isDirectionNeutralDoublePartial) {
        return (
          completedMoves: completedMoves,
          partialTurns: 1,
          isCorrection: false,
        );
      }

      return (
        completedMoves: completedMoves,
        partialTurns: 0,
        isCorrection: true,
      );
    }

    return (
      completedMoves: completedMoves,
      partialTurns: 0,
      isCorrection: preparationIndex < _preparationMoves.length,
    );
  }

  bool get guidanceIsCorrection {
    if (_phase != PracticePhase.scrambling) return false;
    return _scrambleProgress.isCorrection;
  }

  bool get primaryActionEnabled {
    if (!hasScramble || _isPreparingScramble || _isResettingCubeState) {
      return false;
    }
    if (_inputMode == PracticeInputMode.smartCube) {
      return attemptInProgress;
    }
    if (_inputMode != PracticeInputMode.demo) return false;
    return _phase == PracticePhase.manualReady ||
        _phase == PracticePhase.inspectionDelay ||
        _phase == PracticePhase.inspection ||
        _phase == PracticePhase.solving;
  }

  bool get hasSolves => solves.isNotEmpty;

  Duration? get lastTime {
    final solve = lastEligibleSolve;
    return solve != null && solve.hasVerifiedTime ? solve.elapsed : null;
  }

  Duration? get bestTime => _bestTime(solves);

  Duration? get sessionAverage => _meanTime(solves);

  Duration? get averageOfFive =>
      averagesFor(SolveAverageKind.ao5).firstOrNull?.elapsed;

  Duration? get averageOfTwelve =>
      averagesFor(SolveAverageKind.ao12).firstOrNull?.elapsed;

  Duration? get averageOfOneHundred =>
      averagesFor(SolveAverageKind.ao100).firstOrNull?.elapsed;

  Duration? get bestAverageOfFive => _bestAverage(SolveAverageKind.ao5);

  Duration? get bestAverageOfTwelve => _bestAverage(SolveAverageKind.ao12);

  Duration? get bestAverageOfOneHundred => _bestAverage(SolveAverageKind.ao100);

  Duration? _bestAverage(SolveAverageKind kind) {
    final times = averagesFor(
      kind,
    ).where((average) => average.status == SolveAverageStatus.completed);
    Duration? best;
    for (final average in times) {
      final elapsed = average.elapsed!;
      if (best == null || elapsed < best) best = elapsed;
    }
    return best;
  }

  SolveAnalysis? analysisForCached(String solveId) => _analyses[solveId];

  Future<SolveRecording?> recordingFor(SolveRecord solve) =>
      _history.loadRecording(solve.id);

  Future<SolveAnalysis?> analysisFor(SolveRecord solve) {
    final cached = _analyses[solve.id];
    if (cached != null && !cached.isOutdated) return Future.value(cached);
    return _analysisRequests.putIfAbsent(
      solve.id,
      () => _loadOrCreateAnalysis(solve).whenComplete(() {
        _analysisRequests.remove(solve.id);
      }),
    );
  }

  /// Calculates per-stage means from the newest recorded analyses in a session.
  ///
  /// Skipped and unavailable stages do not contribute to their stage mean.
  Future<Map<SolveStageKind, SolveStageTimingAverage>> stageTimingAverages({
    required String sessionId,
    SolveMethodConfig? method,
    int maximumSolveCount = 100,
  }) async {
    assert(maximumSolveCount > 0);
    final recentSolves = _history.records
        .where(
          (solve) => solve.sessionId == sessionId && solve.isAverageEligible,
        )
        .take(maximumSolveCount)
        .toList();
    final included = maximumSolveCount == SolveAverageKind.ao100.windowSize
        ? SolveAverageWindow.comparisonSolves(recentSolves)
        : recentSolves.where((solve) => solve.hasVerifiedTime);
    final comparable = method == null
        ? included
        : included.where((solve) => solve.method.matches(method));
    final analyses = await _analysesFor(comparable.toList());

    return Map.unmodifiable({
      for (final stage in SolveStatistics.averageStages(analyses))
        stage.kind: SolveStageTimingAverage(
          recognitionTime: stage.recognitionTime,
          executionTime: stage.executionTime,
          stepTime: stage.stepTime,
          sampleCount: stage.sampleCount,
          turnsPerSecond: stage.turnsPerSecond,
        ),
    });
  }

  Future<List<SolveAnalysis?>> _analysesFor(List<SolveRecord> solves) async {
    final analyses = <SolveAnalysis?>[];
    for (var start = 0; start < solves.length; start += 8) {
      analyses.addAll(
        await Future.wait(solves.skip(start).take(8).map(analysisFor)),
      );
    }
    return analyses;
  }

  Future<String> exportJson() =>
      _history.exportJson(sessionId: _selectedSessionId);

  Future<void> writeExportJson(
    StringSink output, {
    required String sessionId,
  }) => _history.writeExportJson(output, sessionId: sessionId);

  Future<void> flushPersistence() => _history.flush();

  Future<void> initialize() async {
    final results = await Future.wait([
      _history.initialize(),
      _sessionStore.load(),
    ]);
    final stored =
        results[1] as ({List<PracticeSession> sessions, String selectedId})?;
    final sessions = List<PracticeSession>.of(stored?.sessions ?? _sessions);
    final selectedId = stored?.selectedId ?? _selectedSessionId;
    var recoveredSessions = false;
    final knownIds = sessions.map((session) => session.id).toSet();
    for (final solve in _history.records) {
      if (solve.sessionId.isEmpty || !knownIds.add(solve.sessionId)) continue;
      sessions.add(
        PracticeSession(
          id: solve.sessionId,
          name: solve.sessionName.trim().isEmpty
              ? 'Recovered session'
              : solve.sessionName,
          method: solve.method,
        ),
      );
      recoveredSessions = true;
    }
    final attemptSession = _attemptSession;
    if (attemptSession != null && knownIds.add(attemptSession.id)) {
      sessions.add(attemptSession);
      recoveredSessions = true;
    }
    _sessionsInitialized = true;
    _deferredSessionSettings = (
      sessions: sessions,
      selectedId: selectedId,
      persist: recoveredSessions,
    );
    if (!attemptInProgress) _restoreSessionSettings();
    if (!_disposed) notifyListeners();
  }

  bool get canConfigureSession => _sessionsInitialized && !attemptInProgress;

  void selectSession(String id) {
    if (!canConfigureSession || id == _selectedSessionId) return;
    if (!_sessions.any((session) => session.id == id)) return;
    _selectedSessionId = id;
    _persistSessions();
    notifyListeners();
  }

  PracticeSession createSession({
    required String name,
    SolveMethodConfig? method,
  }) {
    if (!canConfigureSession) {
      throw StateError(
        'Sessions cannot be created before loading or during an attempt.',
      );
    }
    final normalizedName = name.trim();
    if (normalizedName.isEmpty) {
      throw ArgumentError.value(name, 'name', 'Session name cannot be empty.');
    }
    final timestamp = _now().microsecondsSinceEpoch;
    var id = 'session-$timestamp';
    var suffix = 2;
    while (_sessions.any((session) => session.id == id)) {
      id = 'session-$timestamp-${suffix++}';
    }
    final session = PracticeSession(
      id: id,
      name: normalizedName,
      method: method ?? SolveMethodConfig.preset(SolveMethodPreset.cfop),
    );
    _sessions.add(session);
    _selectedSessionId = session.id;
    _persistSessions();
    notifyListeners();
    return session;
  }

  void updateSelectedSession({String? name, SolveMethodConfig? method}) {
    if (!canConfigureSession) return;
    final index = _sessions.indexWhere(
      (session) => session.id == _selectedSessionId,
    );
    if (index < 0) return;
    final normalizedName = name?.trim();
    if (normalizedName != null && normalizedName.isEmpty) return;
    _sessions[index] = _sessions[index].copyWith(
      name: normalizedName,
      method: method,
    );
    _persistSessions();
    notifyListeners();
  }

  void deleteSelectedSession() {
    if (!canConfigureSession || _sessions.length == 1) return;
    final deletedId = _selectedSessionId;
    _sessions.removeWhere((session) => session.id == deletedId);
    _selectedSessionId = _sessions.first.id;
    for (final solve in _history.records) {
      if (solve.sessionId != deletedId) continue;
      _analyses.remove(solve.id);
    }
    if (_pendingSolveReview?.sessionId == deletedId) _pendingSolveReview = null;
    _history.deleteSession(
      deletedId,
      remainingSessions: _sessions,
      selectedSessionId: _selectedSessionId,
      sessionStore: _sessionStore,
    );
    notifyListeners();
  }

  void newScramble() {
    if (!canChangeScramble) return;
    _requestNextScramble();
  }

  void retryScramble() {
    if (_isPreparingScramble || _scramblePreparationError == null) return;
    _requestNextScramble();
  }

  void activateDemoInput() {
    if (_inputMode == PracticeInputMode.demo) return;
    _cancelAttemptForModeChange();
    _inputMode = PracticeInputMode.demo;
    _recordingBuilder.resetSource();
    _hasAuthoritativeCubeState = false;
    _cubeState = _scrambleTarget?.copy() ?? CubeState.solved();
    _phase = PracticePhase.manualReady;
    notifyListeners();
  }

  void clearDemoInput() {
    if (_inputMode != PracticeInputMode.demo) return;
    _cancelAttemptForModeChange();
    _inputMode = PracticeInputMode.unselected;
    _recordingBuilder.resetSource();
    _hasAuthoritativeCubeState = false;
    _cubeState = _scrambleTarget?.copy() ?? CubeState.solved();
    _phase = PracticePhase.manualReady;
    notifyListeners();
  }

  void activateSmartCubeInput({
    CubeProtocolFamily? protocolFamily,
    CubeCapabilities? capabilities,
  }) {
    _recordingBuilder.configureSource(
      protocolFamily: protocolFamily,
      capabilities: capabilities,
    );
    if (smartCubeWorkflowActive) return;
    _cancelAttemptForModeChange();
    _inputMode = PracticeInputMode.smartCube;
    _hasAuthoritativeCubeState = false;
    _phase = PracticePhase.awaitingCubeState;
    notifyListeners();
  }

  void markSmartCubeDisconnected({bool allowRecovery = true}) {
    if (!smartCubeWorkflowActive) return;
    _canBoundFromInspectionDeadline = false;
    _recordingBuilder.clearPose();
    _hasAuthoritativeCubeState = false;
    if (_phase == PracticePhase.solving) {
      if (!isRecoveringCube) {
        final lostAt = _monotonicClock.now;
        _cubeLinkLostAt = lostAt;
        _recordingBuilder.recordGap(
          RecordingGapReason.connectionDiscontinuity,
          lostAt,
        );
      }
      if (!allowRecovery) {
        endCubeRecovery();
        return;
      }
      _cubeReconnectTimer ??= Timer(
        cubeReconnectWindow,
        () =>
            _interruptDisconnectedSolve(SolveTimingIssue.cubeReconnectTimedOut),
      );
    } else if (attemptInProgress) {
      abortAttempt();
      return;
    } else {
      _phase = PracticePhase.awaitingCubeState;
    }
    notifyListeners();
  }

  /// Stops waiting for the original cube without treating the attempt as DNF.
  void endCubeRecovery() =>
      _interruptDisconnectedSolve(SolveTimingIssue.cubeConnectionLost);

  void _interruptDisconnectedSolve(SolveTimingIssue reason) {
    final lostAt = _cubeLinkLostAt;
    if (lostAt == null) return;
    _timingIssues.add(reason);
    _completeSolve(
      inputSource: SolveInputSource.smartCube,
      completedAtHostTimestamp: lostAt,
      outcome: SolveOutcome.unknown,
    );
  }

  void _clearCubeRecovery() {
    _cubeReconnectTimer?.cancel();
    _cubeReconnectTimer = null;
    _cubeLinkLostAt = null;
  }

  void handleSmartCubeEvent(SmartCubeEvent event) {
    if (!smartCubeWorkflowActive) return;
    if (isRecoveringCube && event is! SmartCubeUpdate) return;
    switch (event) {
      case SmartCubeUpdate():
        _processSmartCubeUpdate(event);
      case SmartCubeOrientationEvent():
        _recordingBuilder.observeOrientation(event);
      case SmartCubeCapabilitiesEvent(:final capabilities):
        _recordingBuilder.configureSource(capabilities: capabilities);
      case SmartCubeDataGapEvent():
        _canBoundFromInspectionDeadline = false;
        if (_phase == PracticePhase.solving) {
          _recordingBuilder.recordSmartCubeGap(event);
          if (event.reason == SmartCubeDataGapReason.recoveryTimeout) {
            _timingIssues.add(SolveTimingIssue.recoveryTimedOut);
            _completeSolve(
              inputSource: SolveInputSource.smartCube,
              completedAtHostTimestamp: event.hostTimestamp,
              outcome: SolveOutcome.unknown,
            );
          }
        } else if (_phase == PracticePhase.inspectionDelay ||
            _phase == PracticePhase.inspection) {
          _recordingBuilder.queueSmartCubeGap(event);
        }
    }
  }

  /// Keeps physical reset reports from starting or completing an attempt.
  Future<void> resetCubeState(Future<void> Function() reset) async {
    if (attemptInProgress || _isResettingCubeState) {
      throw StateError('Cube state cannot be reset during an attempt.');
    }
    _isResettingCubeState = true;
    try {
      notifyListeners();
      await reset();
    } finally {
      _isResettingCubeState = false;
      if (smartCubeWorkflowActive) {
        _preparationMoves.clear();
        _phase = !_hasAuthoritativeCubeState
            ? PracticePhase.awaitingCubeState
            : _cubeState.isSolved
            ? PracticePhase.scrambling
            : PracticePhase.needsSolvedCube;
      }
      if (!_disposed) notifyListeners();
    }
  }

  void syncCubeState(
    CubeState state, {
    Duration? hostTimestamp,
    int serial = 0,
  }) {
    if (!smartCubeWorkflowActive) return;
    _processSmartCubeUpdate(
      SmartCubeStateEvent(
        state: state,
        serial: serial,
        receivedAt: _now(),
        hostTimestamp: hostTimestamp ?? _monotonicClock.now,
      ),
    );
  }

  void _processSmartCubeUpdate(SmartCubeUpdate update) {
    if (_cubeLinkLostAt case final lostAt?) {
      // A new connection can deliver events before its initial facelets.
      // Never apply those moves to the pre-disconnect state.
      if (update is! SmartCubeStateEvent) return;
      if (_monotonicClock.now >= lostAt + cubeReconnectWindow) {
        _interruptDisconnectedSolve(SolveTimingIssue.cubeReconnectTimedOut);
      } else if (!update.state.isSolved &&
          update.state.facelets != _cubeState.facelets) {
        _cubeState = update.state.copy();
        _hasAuthoritativeCubeState = true;
        _interruptDisconnectedSolve(
          SolveTimingIssue.cubeStateChangedWhileDisconnected,
        );
        return;
      } else {
        _clearCubeRecovery();
      }
    }

    final previousFacelets = _cubeState.facelets;
    switch (update) {
      case SmartCubeMoveEvent(:final move):
        _lastAppliedMove = move;
        _cubeMoveRevision++;
        _cubeState.apply(move);
      case SmartCubeStateEvent(:final state):
        _cubeState = state.copy();
        _hasAuthoritativeCubeState = true;
    }

    if (!hasScramble || _isResettingCubeState) {
      notifyListeners();
      return;
    }

    final completedInternally = switch (_phase) {
      PracticePhase.inspectionDelay => _handleReadinessUpdate(update),
      PracticePhase.inspection => _handleInspectionUpdate(update),
      PracticePhase.solving => _handleSolvingUpdate(update, previousFacelets),
      PracticePhase.awaitingCubeState ||
      PracticePhase.needsSolvedCube ||
      PracticePhase.scrambling => _handlePreparationUpdate(
        update,
        previousFacelets,
      ),
      PracticePhase.manualReady => false,
    };
    if (!completedInternally) notifyListeners();
  }

  bool _handleReadinessUpdate(SmartCubeUpdate update) {
    final scrambleTarget = _scrambleTarget!;
    switch (update) {
      case SmartCubeStateEvent():
        if (_cubeState.facelets == scrambleTarget.facelets) return false;
        _cancelPreInspectionDelay();
        _preparationMoves.clear();
        _phase = _cubeState.isSolved
            ? PracticePhase.scrambling
            : PracticePhase.needsSolvedCube;
      case SmartCubeMoveEvent(:final move):
        _cancelPreInspectionDelay();
        _recordPreparationMove(move);
        if (_cubeState.isSolved) _preparationMoves.clear();
        _phase = PracticePhase.scrambling;
    }
    return false;
  }

  bool _handleInspectionUpdate(SmartCubeUpdate update) {
    final scrambleTarget = _scrambleTarget!;
    switch (update) {
      case SmartCubeStateEvent():
        if (_cubeState.facelets == scrambleTarget.facelets) return false;
      case SmartCubeMoveEvent(:final move):
        _currentMoves.add(move);
    }
    if (update
        case SmartCubeStateEvent() || SmartCubeMoveEvent(recovered: true)) {
      _timingIssues.add(SolveTimingIssue.startNotObserved);
    }
    _startSolvingFromInspection(update.hostTimestamp);
    if (update is SmartCubeStateEvent) {
      _recordingBuilder.recordGap(
        RecordingGapReason.stateTransition,
        update.hostTimestamp,
      );
    }
    _recordSmartCubeUpdate(update);
    return _completeSmartCubeSolveIfSolved(update);
  }

  bool _handleSolvingUpdate(SmartCubeUpdate update, String previousFacelets) {
    if (update.hostTimestamp < _solveStartedAt!) {
      _canBoundFromInspectionDeadline = false;
    }
    if (update case SmartCubeMoveEvent(:final move)) {
      _currentMoves.add(move);
    }
    if (update case SmartCubeStateEvent(
      :final state,
    ) when state.facelets != previousFacelets) {
      _recordingBuilder.recordGap(
        RecordingGapReason.stateTransition,
        update.hostTimestamp,
      );
    }
    _recordSmartCubeUpdate(update);
    return _completeSmartCubeSolveIfSolved(update);
  }

  bool _handlePreparationUpdate(
    SmartCubeUpdate update,
    String previousFacelets,
  ) {
    final scrambleTarget = _scrambleTarget!;
    switch (update) {
      case SmartCubeMoveEvent(:final move):
        if (_phase == PracticePhase.scrambling) {
          _recordPreparationMove(move);
          if (_cubeState.facelets == scrambleTarget.facelets) {
            _beginPreInspectionDelay();
            return true;
          }
        } else if (_phase == PracticePhase.needsSolvedCube &&
            _cubeState.isSolved) {
          _preparationMoves.clear();
          _phase = PracticePhase.scrambling;
        }
      case SmartCubeStateEvent():
        if (_cubeState.facelets == scrambleTarget.facelets) {
          _beginPreInspectionDelay();
          return true;
        }
        switch (_phase) {
          case PracticePhase.awaitingCubeState:
            if (_cubeState.isSolved) {
              _preparationMoves.clear();
              _phase = PracticePhase.scrambling;
            } else if (_preparationMoves.isNotEmpty &&
                _cubeState.facelets == previousFacelets) {
              _phase = PracticePhase.scrambling;
            } else {
              _preparationMoves.clear();
              _phase = PracticePhase.needsSolvedCube;
            }
          case PracticePhase.needsSolvedCube:
            if (_cubeState.isSolved) {
              _preparationMoves.clear();
              _phase = PracticePhase.scrambling;
            }
          case PracticePhase.scrambling:
            if (_cubeState.isSolved) {
              _preparationMoves.clear();
            } else if (_cubeState.facelets != previousFacelets) {
              _preparationMoves.clear();
              _phase = PracticePhase.needsSolvedCube;
            }
          case _:
            break;
        }
    }
    return false;
  }

  bool _completeSmartCubeSolveIfSolved(SmartCubeUpdate update) {
    if (!_cubeState.isSolved) return false;
    if (update
        case SmartCubeStateEvent() || SmartCubeMoveEvent(recovered: true)) {
      _timingIssues.add(SolveTimingIssue.finishNotObserved);
    }
    _completeSolve(
      inputSource: update is SmartCubeMoveEvent
          ? SolveInputSource.smartCube
          : SolveInputSource.smartCubeState,
      completedAtHostTimestamp: update.hostTimestamp,
      elapsedUpperBound: _trySolveTimeUpperBound(update),
    );
    return true;
  }

  Duration? _trySolveTimeUpperBound(SmartCubeUpdate finish) {
    // A first-move receipt is not a lower bound on the physical start. Only
    // use the deadline when the timer itself started the attempt without any
    // known discontinuity. The solved state's receipt bounds the finish.
    if (!_canBoundFromInspectionDeadline || finish is! SmartCubeStateEvent) {
      return null;
    }
    final receipt = finish.hostTimestamp;
    final elapsed = receipt - _solveStartedAt!;
    if (elapsed <= Duration.zero || receipt > _monotonicClock.now) return null;
    return elapsed;
  }

  void _recordPreparationMove(CubeMove move) {
    final reducedPreparation = _reduceMoves([..._preparationMoves, move]);
    _preparationMoves
      ..clear()
      ..addAll(reducedPreparation);
  }

  void toggleTimer() {
    if (!primaryActionEnabled) return;
    if (_phase == PracticePhase.inspectionDelay ||
        _phase == PracticePhase.inspection) {
      abortAttempt();
      return;
    }
    if (_phase == PracticePhase.solving) {
      if (_attemptInputMode == PracticeInputMode.smartCube) {
        abortAttempt();
      } else {
        stopSolve();
      }
    } else {
      startSolve();
    }
  }

  void startSolve() {
    if (_isResettingCubeState ||
        !hasScramble ||
        _inputMode != PracticeInputMode.demo ||
        _phase != PracticePhase.manualReady) {
      return;
    }
    _beginPreInspectionDelay();
  }

  void stopSolve({SolveInputSource inputSource = SolveInputSource.manual}) {
    if (_phase != PracticePhase.solving ||
        _attemptInputMode != PracticeInputMode.demo) {
      return;
    }
    _completeSolve(
      inputSource: inputSource,
      completedAtHostTimestamp: _monotonicClock.now,
    );
  }

  void continueAfterSolve() {
    if (_pendingSolveReview == null) return;
    _pendingSolveReview = null;
    notifyListeners();
  }

  /// Confirms an abort only for the solve that opened the prompt. Live input
  /// may have completed that solve or already started another one.
  void abortSolve(Object token, {required bool saveAsDnf}) {
    if (_disposed || !identical(activeSolveToken, token)) return;
    if (!saveAsDnf) {
      abortAttempt();
      return;
    }

    _completeSolve(
      inputSource: _attemptInputMode == PracticeInputMode.smartCube
          ? SolveInputSource.smartCube
          : _currentMoves.isEmpty
          ? SolveInputSource.manual
          : SolveInputSource.manualMoves,
      completedAtHostTimestamp: _monotonicClock.now,
      outcome: SolveOutcome.dnf,
    );
  }

  void abortAttempt() {
    if (!attemptInProgress) return;
    final attemptInputMode = _attemptInputMode;
    _ticker?.cancel();
    _ticker = null;
    _clock.reset();
    _currentMoves.clear();
    _clearAttemptTiming();
    if (attemptInputMode == PracticeInputMode.smartCube &&
        smartCubeWorkflowActive) {
      _preparationMoves.clear();
      _phase = !_hasAuthoritativeCubeState
          ? PracticePhase.awaitingCubeState
          : _cubeState.isSolved
          ? PracticePhase.scrambling
          : PracticePhase.needsSolvedCube;
    } else {
      _cubeState = _scrambleTarget?.copy() ?? CubeState.solved();
      _phase = PracticePhase.manualReady;
    }
    notifyListeners();
  }

  void _completeSolve({
    required SolveInputSource inputSource,
    required Duration completedAtHostTimestamp,
    SolveOutcome outcome = SolveOutcome.completed,
    Duration? elapsedUpperBound,
  }) {
    if (_phase != PracticePhase.solving) return;
    if (completedAtHostTimestamp < _solveStartedAt!) {
      _timingIssues.add(SolveTimingIssue.finishBeforeStart);
    }
    _clock.stopAt(completedAtHostTimestamp);
    _ticker?.cancel();
    _ticker = null;

    final createdAt = _now();
    final session = _attemptSession ?? selectedSession;
    final recording = _recordingBuilder.finish();
    var solve = SolveRecord(
      id: createdAt.microsecondsSinceEpoch.toString(),
      scramble: _scramble!.toString(),
      elapsed: _clock.elapsed,
      elapsedUpperBound: elapsedUpperBound,
      moveCount: CountableSolve.fromMoves(_currentMoves).moves.length,
      isMoveCountReliable:
          !(recording?.events.whereType<RecordedDataGap>().any(
                (gap) => gap.reason.interruptsMoveSequence,
              ) ??
              false),
      createdAt: createdAt,
      inputSource: inputSource,
      inspectionElapsed: _inspectionElapsed,
      startTrigger: _startTrigger,
      timingIssues: _timingIssues,
      hasRecording: recording != null,
      outcome: outcome,
      sessionId: session.id,
      sessionName: session.name,
      method: session.method,
    );
    final analysis = recording == null
        ? null
        : _analyzer.analyze(
            solve: solve,
            recording: recording,
            analyzedAt: createdAt,
          );
    if (analysis != null) {
      _analyses[solve.id] = analysis;
      if (analysis.isComplete) {
        solve = solve.copyWith(moveCount: analysis.moveCount);
      }
    }
    _history.add(solve, recording: recording, analysis: analysis);
    _pendingSolveReview = solve;
    _requestNextScramble(notify: false);
    notifyListeners();
  }

  void applyMove(
    CubeMove move, {
    bool fromSmartCube = false,
    Duration? hostTimestamp,
    int serial = 0,
    Duration? cubeTimestamp,
    bool recovered = false,
  }) {
    if (fromSmartCube) {
      if (!smartCubeWorkflowActive) return;
      _processSmartCubeUpdate(
        SmartCubeMoveEvent(
          move: move,
          serial: serial,
          receivedAt: _now(),
          recovered: recovered,
          hostTimestamp: hostTimestamp ?? _monotonicClock.now,
          cubeTimestamp: cubeTimestamp,
        ),
      );
      return;
    }
    if (_inputMode != PracticeInputMode.demo ||
        (_phase != PracticePhase.inspection &&
            _phase != PracticePhase.solving)) {
      return;
    }

    _lastAppliedMove = move;
    _cubeMoveRevision++;

    if (_phase == PracticePhase.inspection) {
      _startSolvingFromInspection(hostTimestamp ?? _monotonicClock.now);
    }
    _cubeState.apply(move);
    _currentMoves.add(move);
    if (_cubeState.isSolved) {
      _completeSolve(
        inputSource: SolveInputSource.manualMoves,
        completedAtHostTimestamp: hostTimestamp ?? _monotonicClock.now,
      );
      return;
    }
    notifyListeners();
  }

  void _beginPreInspectionDelay() {
    _pendingSolveReview = null;
    _currentMoves.clear();
    _clock.reset();
    _clearAttemptTiming();
    _attemptInputMode = _inputMode;
    _attemptSession = selectedSession;
    _canBoundFromInspectionDeadline =
        smartCubeWorkflowActive && _hasAuthoritativeCubeState;
    final startedAt = _monotonicClock.now;
    if (preInspectionDelay == Duration.zero) {
      _beginInspection(startedAt: startedAt);
      return;
    }
    _preInspectionDeadline = startedAt + preInspectionDelay;
    _phase = PracticePhase.inspectionDelay;
    _startTicker();
    notifyListeners();
  }

  void _beginInspection({Duration? startedAt}) {
    _currentMoves.clear();
    _clock.reset();
    _preInspectionDeadline = null;
    _inspectionStartedAt = startedAt ?? _monotonicClock.now;
    _inspectionDeadline = _inspectionStartedAt! + inspectionDuration;
    _inspectionElapsed = null;
    _startTrigger = null;
    _phase = PracticePhase.inspection;
    final now = _monotonicClock.now;
    if (now >= _inspectionDeadline!) {
      _startSolvingFromInspection(now, triggeredByDeadline: true);
      notifyListeners();
      return;
    }
    _startTicker();
    notifyListeners();
  }

  void _startSolvingFromInspection(
    Duration hostTimestamp, {
    bool triggeredByDeadline = false,
  }) {
    if (_phase != PracticePhase.inspection) return;
    final startedAt = _inspectionStartedAt!;
    final deadline = _inspectionDeadline!;
    final solveStartedAt = hostTimestamp >= deadline ? deadline : hostTimestamp;
    _canBoundFromInspectionDeadline &= triggeredByDeadline;
    if (hostTimestamp >= deadline) {
      _inspectionElapsed = inspectionDuration;
      _startTrigger = SolveStartTrigger.inspectionTimeout;
    } else {
      final inspectedFor = hostTimestamp - startedAt;
      _inspectionElapsed = inspectedFor.isNegative
          ? Duration.zero
          : inspectedFor;
      _startTrigger = SolveStartTrigger.firstMove;
    }
    _solveStartedAt = solveStartedAt;
    _activeSolveToken = Object();
    _clock.startAt(solveStartedAt);
    _phase = PracticePhase.solving;
    if (_attemptInputMode == PracticeInputMode.smartCube) {
      _recordingBuilder.start(solveStartedAt);
    }
    _startTicker();
  }

  void _startTicker() {
    _ticker?.cancel();
    _ticker = Timer.periodic(const Duration(milliseconds: 31), (_) {
      if (_phase == PracticePhase.inspectionDelay) {
        final now = _monotonicClock.now;
        final deadline = _preInspectionDeadline!;
        if (now >= deadline) {
          _beginInspection(startedAt: deadline);
          return;
        }
      } else if (_phase == PracticePhase.inspection) {
        final now = _monotonicClock.now;
        final deadline = _inspectionDeadline!;
        if (now >= deadline) {
          _startSolvingFromInspection(now, triggeredByDeadline: true);
          notifyListeners();
          return;
        }
      }
      _clockTicks.notifyListeners();
    });
  }

  void _cancelAttemptForModeChange() {
    _ticker?.cancel();
    _ticker = null;
    _clock.reset();
    _preparationMoves.clear();
    _currentMoves.clear();
    _clearAttemptTiming();
    _pendingSolveReview = null;
  }

  void _requestNextScramble({bool notify = true}) {
    final request = ++_scrambleRequest;
    _scrambleTarget = null;
    _isPreparingScramble = true;
    _scramblePreparationError = null;
    _preparationMoves.clear();
    _currentMoves.clear();
    _clock.reset();
    _clearAttemptTiming();
    if (smartCubeWorkflowActive) {
      _phase = PracticePhase.awaitingCubeState;
    } else {
      _cubeState = CubeState.solved();
      _phase = PracticePhase.manualReady;
    }

    FutureOr<CubeScramble> result;
    try {
      result = _nextScramble();
    } catch (error) {
      _failScrambleRequest(request, error, notify: notify);
      return;
    }
    if (result is CubeScramble) {
      _completeScrambleRequest(request, result, notify: notify);
      return;
    }
    if (notify) notifyListeners();
    result.then(
      (scramble) => _completeScrambleRequest(request, scramble),
      onError: (Object error, StackTrace _) =>
          _failScrambleRequest(request, error),
    );
  }

  void _completeScrambleRequest(
    int request,
    CubeScramble scramble, {
    bool notify = true,
  }) {
    if (_disposed || request != _scrambleRequest) return;
    _scramble = scramble;
    _scrambleTarget = _stateForScramble(scramble);
    _isPreparingScramble = false;
    _scramblePreparationError = null;
    if (smartCubeWorkflowActive) {
      _phase = !_hasAuthoritativeCubeState
          ? PracticePhase.awaitingCubeState
          : _cubeState.isSolved
          ? PracticePhase.scrambling
          : PracticePhase.needsSolvedCube;
    } else {
      _cubeState = _scrambleTarget!.copy();
      _phase = PracticePhase.manualReady;
    }
    if (notify) notifyListeners();
  }

  void _failScrambleRequest(int request, Object error, {bool notify = true}) {
    if (_disposed || request != _scrambleRequest) return;
    _isPreparingScramble = false;
    _scramblePreparationError = error;
    if (notify) notifyListeners();
  }

  List<CubeMove> _buildScrambleGuidance() {
    final scramble = _scramble;
    if (scramble == null) return const [];
    final progress = _scrambleProgress;
    if (progress.isCorrection) {
      return [
        ..._buildScrambleRecoveryMoves(completedMoves: progress.completedMoves),
        ...scramble.moves.skip(progress.completedMoves),
      ];
    }
    return _reduceMoves([
      ..._preparationMoves.reversed.map((move) => move.inverse),
      ...scramble.moves,
    ]);
  }

  List<CubeMove> _buildScrambleRecoveryMoves({int? completedMoves}) {
    final scramble = _scramble;
    if (scramble == null) return const [];
    final completed = completedMoves ?? _scrambleProgress.completedMoves;
    return _reduceMoves([
      ..._preparationMoves.reversed.map((move) => move.inverse),
      ...scramble.moves.take(completed),
    ]);
  }

  static List<CubeMove> _reduceMoves(Iterable<CubeMove> moves) {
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

  void _recordSmartCubeUpdate(SmartCubeUpdate update) {
    switch (update) {
      case SmartCubeMoveEvent():
        _recordingBuilder.recordMove(update);
      case SmartCubeStateEvent():
        _recordingBuilder.recordState(update);
    }
  }

  static CubeState _stateForScramble(CubeScramble scramble) =>
      CubeState.solved()..applyAll(scramble.moves);

  void _clearAttemptTiming() {
    _clearCubeRecovery();
    _recordingBuilder.discardAttempt();
    _preInspectionDeadline = null;
    _inspectionStartedAt = null;
    _inspectionDeadline = null;
    _inspectionElapsed = null;
    _startTrigger = null;
    _solveStartedAt = null;
    _canBoundFromInspectionDeadline = false;
    _activeSolveToken = null;
    _timingIssues.clear();
    _attemptInputMode = null;
    _attemptSession = null;
    _restoreSessionSettings();
  }

  void _cancelPreInspectionDelay() {
    _ticker?.cancel();
    _ticker = null;
    _preInspectionDeadline = null;
    _attemptInputMode = null;
    _attemptSession = null;
    _restoreSessionSettings();
    _recordingBuilder.discardAttempt();
  }

  void _restoreSessionSettings() {
    final restored = _deferredSessionSettings;
    if (restored == null) return;
    _deferredSessionSettings = null;
    _sessions
      ..clear()
      ..addAll(restored.sessions);
    _selectedSessionId = restored.selectedId;
    if (restored.persist) _persistSessions();
  }

  void deleteSolve(String id) {
    _history.delete(id);
    _analyses.remove(id);
    if (_pendingSolveReview?.id == id) _pendingSolveReview = null;
    notifyListeners();
  }

  Future<SolveAnalysis?> _loadOrCreateAnalysis(SolveRecord solve) async {
    try {
      final stored = await _history.loadAnalysis(solve.id);
      if (stored != null && !stored.isOutdated) {
        _analyses[solve.id] = stored;
        if (!_disposed) notifyListeners();
        return stored;
      }

      final recording = await _history.loadRecording(solve.id);
      if (recording == null) {
        if (stored != null) _analyses[solve.id] = stored;
        if (!_disposed) notifyListeners();
        return stored;
      }

      final analysis = _analyzer.analyze(solve: solve, recording: recording);
      _analyses[solve.id] = analysis;
      try {
        await _history.saveAnalysis(solve.id, analysis);
      } on Object {
        // Analysis remains usable in memory and can be regenerated later.
      }
      if (!_disposed) notifyListeners();
      return analysis;
    } on Object {
      return null;
    }
  }

  void _persistSessions() =>
      _history.saveSessionSettings(_sessionSettingsWrite());

  Future<void> Function() _sessionSettingsWrite() {
    final sessions = List<PracticeSession>.of(_sessions);
    final selectedId = _selectedSessionId;
    return () => _sessionStore.save(sessions, selectedId);
  }

  @override
  void dispose() {
    _disposed = true;
    _scrambleRequest++;
    _ticker?.cancel();
    _clearCubeRecovery();
    _clockTicks.dispose();
    super.dispose();
  }
}

Duration? _bestTime(List<SolveRecord> solves) {
  final reliable = solves.where((solve) => solve.hasVerifiedTime).toList();
  if (reliable.isEmpty) return null;
  return reliable
      .map((solve) => solve.elapsed)
      .reduce((first, second) => first <= second ? first : second);
}

Duration? _meanTime(List<SolveRecord> solves) {
  final reliable = solves.where((solve) => solve.hasVerifiedTime).toList();
  if (reliable.isEmpty) return null;
  final microseconds = reliable.fold<int>(
    0,
    (sum, solve) => sum + solve.elapsed.inMicroseconds,
  );
  return Duration(microseconds: microseconds ~/ reliable.length);
}
