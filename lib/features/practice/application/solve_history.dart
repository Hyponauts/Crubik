import 'dart:async';
import 'dart:convert';

import '../domain/solve_analysis.dart';
import '../domain/solve_average.dart';
import '../domain/solve_record.dart';
import '../domain/solve_recording.dart';
import '../domain/practice_session.dart';

/// Owns solve-history storage, statistics, and portable export.
///
/// Keeping persistence out of [PracticeController] lets that controller focus
/// on the live practice state machine. Writes are serialized so local history
/// remains authoritative even when solves are completed in quick succession.
final class SolveHistory {
  SolveHistory({
    required SolveHistoryRepository repository,
    required DateTime Function() now,
    void Function()? onPersistenceChanged,
  }) : this._(repository, now, onPersistenceChanged);

  SolveHistory._(this._repository, this._now, this._onPersistenceChanged);

  final SolveHistoryRepository _repository;
  final DateTime Function() _now;
  final void Function()? _onPersistenceChanged;
  final List<SolveRecord> _records = [];
  final List<SolveAverageRecord> _averages = [];
  Future<void> _persistenceQueue = Future.value();
  final List<({int sequence, Future<void> Function() operation})>
  _pendingWrites = [];
  Future<List<SolveRecord>>? _initializationFuture;
  final Set<String> _deletedDuringInitialization = {};
  final Set<String> _deletedSessionsDuringInitialization = {};
  int _lastWriteSequence = 0;
  bool _initializing = false;
  bool _mutatedDuringInitialization = false;
  Object? _persistenceError;
  int _revision = 0;

  int get revision => _revision;

  List<SolveRecord> get records => List.unmodifiable(_records);
  List<SolveAverageRecord> get averages => List.unmodifiable(_averages);

  List<SolveAverageRecord> averagesFor(
    String sessionId,
    SolveAverageKind kind,
  ) => List.unmodifiable(
    _averages.where(
      (average) => average.sessionId == sessionId && average.kind == kind,
    ),
  );

  SolveAverageWindow? windowFor(SolveAverageRecord average) {
    final sessionSolves = _averageEligibleSolves(average.sessionId);
    final anchorIndex = sessionSolves.indexWhere(
      (solve) => solve.id == average.endSolveId,
    );
    if (anchorIndex < 0) return null;
    return SolveAverageWindow.calculate(
      average.kind,
      sessionSolves.sublist(
        anchorIndex,
        (anchorIndex + average.kind.windowSize).clamp(0, sessionSolves.length),
      ),
    );
  }

  bool get hasRecords => _records.isNotEmpty;
  bool get hasPendingWrites => _pendingWrites.isNotEmpty;
  Object? get persistenceError => _persistenceError;

  Future<String> exportJson({String? sessionId}) async {
    final output = StringBuffer();
    await writeExportJson(output, sessionId: sessionId);
    return output.toString();
  }

  /// Exports the history visible at this call, including initial persisted data.
  ///
  /// Earlier writes finish before evidence is captured. Later writes can run
  /// while that immutable snapshot is decoded and written to [output].
  Future<void> writeExportJson(StringSink output, {String? sessionId}) async {
    final recordsAtRequest = [
      for (final solve in _records)
        if (sessionId == null || solve.sessionId == sessionId) solve,
    ];
    final averagesAtRequest = [
      for (final average in _averages)
        if (sessionId == null || average.sessionId == sessionId) average,
    ];
    final deletedAtRequest = Set<String>.of(_deletedDuringInitialization);
    final deletedSessionsAtRequest = Set<String>.of(
      _deletedSessionsDuringInitialization,
    );
    final needsPersistedHistory =
        _initializationFuture == null || _initializing;
    final exportedAt = _now().toUtc().toIso8601String();
    final writeSequence = _lastWriteSequence;
    final initialization = _loadInitialHistory();

    final snapshot = await _serialize(() async {
      final persisted = await initialization;
      final records = needsPersistedHistory
          ? _mergeRecords(
              recordsAtRequest,
              sessionId == null
                  ? persisted
                  : persisted
                        .where((solve) => solve.sessionId == sessionId)
                        .toList(),
              deletedAtRequest,
              deletedSessionsAtRequest,
            )
          : recordsAtRequest;
      final averages = needsPersistedHistory
          ? _calculateAllAverages(records)
          : averagesAtRequest;
      await _persistPending(writeSequence);
      if (_persistenceError case final error?) throw error;

      final evidence = <String, SolveExportEvidence>{};
      if (_repository case final SolveExportRepository repository) {
        evidence.addAll(
          await repository.loadExportEvidence(
            records.map((solve) => solve.id).toList(),
          ),
        );
      } else {
        for (final solve in records) {
          final recording = await _repository.loadRecording(solve.id);
          final analysisRepository = _repository is SolveAnalysisRepository
              ? _repository as SolveAnalysisRepository
              : null;
          final analysis = await analysisRepository?.loadAnalysis(solve.id);
          evidence[solve.id] = SolveExportEvidence(
            () => {
              if (recording != null) 'recording': recording.toJson(),
              if (analysis != null) 'analysis': analysis.toJson(),
            },
          );
        }
      }
      return (records: records, averages: averages, evidence: evidence);
    });

    output
      ..writeln('{')
      ..writeln('  "format": "crubik-solve-history",')
      ..writeln('  "version": 6,')
      ..writeln('  "exported_at": ${jsonEncode(exportedAt)},')
      ..writeln(
        '  "averages": ${jsonEncode([
          for (final average in snapshot.averages) {'kind': average.kind.name, 'end_solve_id': average.endSolveId, 'session_id': average.sessionId, 'created_at': average.createdAt.toUtc().toIso8601String(), 'status': average.status.name, 'elapsed_ms': average.elapsed?.inMilliseconds},
        ])},',
      )
      ..writeln('  "solves": [');
    for (var index = 0; index < snapshot.records.length; index++) {
      final solve = snapshot.records[index];
      _writeIndentedJson(output, {
        ...solve.toJson(),
        ...?snapshot.evidence[solve.id]?.toJson(),
      }, trailingComma: index != snapshot.records.length - 1);
      // Yield between solves so persistence and UI events need not wait for
      // a whole session's gzip decoding and JSON formatting.
      await Future<void>.delayed(Duration.zero);
    }
    output
      ..writeln('  ]')
      ..write('}');
  }

  Future<void> initialize() => _loadInitialHistory();

  Future<List<SolveRecord>> _loadInitialHistory() =>
      _initializationFuture ??= _initialize(_persistenceQueue);

  Future<List<SolveRecord>> _initialize(Future<void> pendingPersistence) async {
    _initializing = true;
    try {
      await pendingPersistence;
      final persisted = [...await _repository.load()]..sort(compareSolveOrder);
      if (_mutatedDuringInitialization) {
        final merged = _mergeRecords(
          _records,
          persisted,
          _deletedDuringInitialization,
          _deletedSessionsDuringInitialization,
        );
        _records
          ..clear()
          ..addAll(merged);
      } else {
        _records
          ..clear()
          ..addAll(persisted);
      }
      if (_repository case final SolveAverageRepository averageRepository) {
        final persistedAverages = await averageRepository.loadAverages();
        final expectedAnchors = _expectedAverageAnchors(_records);
        if (!_mutatedDuringInitialization &&
            persistedAverages.length == expectedAnchors.length &&
            persistedAverages.every(
              (average) => expectedAnchors.contains(average.id),
            )) {
          _averages
            ..clear()
            ..addAll(persistedAverages);
        } else {
          _averages
            ..clear()
            ..addAll(_calculateAllAverages(_records));
          final rebuilt = List<SolveAverageRecord>.of(_averages);
          _schedulePersistence(
            () => averageRepository.replaceAllAverages(rebuilt),
          );
        }
      } else {
        _averages
          ..clear()
          ..addAll(_calculateAllAverages(_records));
      }
      _sortAverages();
      _revision++;
      return persisted;
    } finally {
      _initializing = false;
      _mutatedDuringInitialization = false;
      _deletedDuringInitialization.clear();
      _deletedSessionsDuringInitialization.clear();
    }
  }

  void add(
    SolveRecord solve, {
    SolveRecording? recording,
    SolveAnalysis? analysis,
  }) {
    if (_initializing || _initializationFuture == null) {
      _mutatedDuringInitialization = true;
      _deletedDuringInitialization.remove(solve.id);
    }
    var insertionIndex = 0;
    while (insertionIndex < _records.length &&
        compareSolveOrder(_records[insertionIndex], solve) < 0) {
      insertionIndex++;
    }
    _records.insert(insertionIndex, solve);
    _revision++;
    final sessionSolves = _averageEligibleSolves(solve.sessionId);
    final sessionIndex = sessionSolves.indexWhere(
      (record) => record.id == solve.id,
    );
    final newAverages = [
      if (sessionIndex >= 0)
        for (final kind in SolveAverageKind.values)
          for (
            var anchorIndex = (sessionIndex - kind.windowSize + 1).clamp(
              0,
              sessionIndex,
            );
            anchorIndex <= sessionIndex &&
                anchorIndex + kind.windowSize <= sessionSolves.length;
            anchorIndex++
          )
            SolveAverageWindow.calculate(
              kind,
              sessionSolves.sublist(anchorIndex, anchorIndex + kind.windowSize),
            )!.record,
    ];
    final updatedIds = newAverages.map((average) => average.id).toSet();
    _averages.removeWhere((average) => updatedIds.contains(average.id));
    _averages.addAll(newAverages);
    _sortAverages();
    _schedulePersistence(() async {
      if (_repository case final SolveAverageRepository averageRepository) {
        await averageRepository.addWithAverages(
          solve,
          recording: recording,
          averages: newAverages,
        );
      } else {
        await _repository.add(solve, recording: recording);
      }
      if (analysis != null && _repository is SolveAnalysisRepository) {
        try {
          await (_repository as SolveAnalysisRepository).saveAnalysis(
            solve.id,
            analysis,
          );
        } on Object {
          // A rebuildable cache must not hold subsequent history writes.
        }
      }
    });
  }

  Future<SolveRecording?> loadRecording(String solveId) =>
      _repository.loadRecording(solveId);

  Future<SolveAnalysis?> loadAnalysis(String solveId) =>
      _repository is SolveAnalysisRepository
      ? (_repository as SolveAnalysisRepository).loadAnalysis(solveId)
      : Future.value();

  Future<void> saveAnalysis(String solveId, SolveAnalysis analysis) =>
      _repository is SolveAnalysisRepository
      ? (_repository as SolveAnalysisRepository).saveAnalysis(solveId, analysis)
      : Future.value();

  void delete(String id) {
    final solve = _records.where((record) => record.id == id).firstOrNull;
    if (solve == null) {
      if (_initializing || _initializationFuture == null) {
        _mutatedDuringInitialization = true;
        _deletedDuringInitialization.add(id);
        _schedulePersistence(() => _repository.delete(id));
      }
      return;
    }
    _revision++;
    final oldSessionSolves = _averageEligibleSolves(solve.sessionId);
    final deletedIndex = oldSessionSolves.indexWhere(
      (record) => record.id == id,
    );
    final affectedEndSolveIds = <String>{id};
    for (final kind in SolveAverageKind.values) {
      final firstAffected = deletedIndex - kind.windowSize + 1;
      for (
        var index = firstAffected < 0 ? 0 : firstAffected;
        index < deletedIndex;
        index++
      ) {
        affectedEndSolveIds.add(oldSessionSolves[index].id);
      }
    }
    if (_initializing || _initializationFuture == null) {
      _mutatedDuringInitialization = true;
      _deletedDuringInitialization.add(id);
    }
    _records.removeWhere((solve) => solve.id == id);
    _averages.removeWhere(
      (average) => affectedEndSolveIds.contains(average.endSolveId),
    );
    final sessionSolves = _averageEligibleSolves(solve.sessionId);
    final replacements = <SolveAverageRecord>[];
    for (final kind in SolveAverageKind.values) {
      for (var index = 0; index < sessionSolves.length; index++) {
        if (!affectedEndSolveIds.contains(sessionSolves[index].id)) continue;
        final window = SolveAverageWindow.calculate(
          kind,
          sessionSolves.sublist(
            index,
            (index + kind.windowSize).clamp(0, sessionSolves.length),
          ),
        );
        if (window != null) replacements.add(window.record);
      }
    }
    _averages.addAll(replacements);
    _sortAverages();
    _schedulePersistence(() async {
      if (_repository case final SolveAverageRepository averageRepository) {
        await averageRepository.deleteWithAverages(
          id,
          affectedEndSolveIds: affectedEndSolveIds,
          replacements: replacements,
        );
      } else {
        await _repository.delete(id);
      }
    });
  }

  /// Removes a whole session without recalculating averages for other sessions.
  void deleteSession(
    String sessionId, {
    required List<PracticeSession> remainingSessions,
    required String selectedSessionId,
    required PracticeSessionStore sessionStore,
  }) {
    final sessions = List<PracticeSession>.unmodifiable(remainingSessions);
    _revision++;
    if (_initializing || _initializationFuture == null) {
      _mutatedDuringInitialization = true;
      _deletedSessionsDuringInitialization.add(sessionId);
    }
    _records.removeWhere((solve) => solve.sessionId == sessionId);
    _averages.removeWhere((average) => average.sessionId == sessionId);
    _schedulePersistence(() async {
      if (_repository case final SessionHistoryRepository repository) {
        await repository.deleteSessionWithSettings(
          sessionId,
          sessions: sessions,
          selectedId: selectedSessionId,
        );
      } else {
        await _repository.deleteSession(sessionId);
        await sessionStore.save(sessions, selectedSessionId);
      }
    });
  }

  /// Keeps settings writes ordered with session deletion and its retries.
  void saveSessionSettings(Future<void> Function() save) =>
      _schedulePersistence(save);

  List<SolveRecord> _averageEligibleSolves(String sessionId) => _records
      .where((solve) => solve.sessionId == sessionId && solve.isAverageEligible)
      .toList();

  void _sortAverages() {
    final positions = {
      for (var index = 0; index < _records.length; index++)
        _records[index].id: index,
    };
    _averages.sort((first, second) {
      final anchorOrder = positions[first.endSolveId]!.compareTo(
        positions[second.endSolveId]!,
      );
      return anchorOrder != 0
          ? anchorOrder
          : first.kind.index.compareTo(second.kind.index);
    });
  }

  /// Attempts queued writes, including the startup rebuild if still loading.
  /// Failures stay in [persistenceError].
  Future<void> flush() {
    if (_initializing) {
      // Join the queue after startup so a flush cannot pull newer writes
      // ahead of an export snapshot already waiting in that queue.
      return _initializationFuture!.then((_) => flush());
    }
    final writeSequence = _lastWriteSequence;
    return _serialize(() => _persistPending(writeSequence));
  }

  void _schedulePersistence(Future<void> Function() operation) {
    final sequence = ++_lastWriteSequence;
    _pendingWrites.add((sequence: sequence, operation: operation));
    final initialization = _initializationFuture;
    unawaited(
      _serialize<void>(() async {
        if (initialization != null) await initialization;
        await _persistPending(sequence);
      }).onError((error, _) {
        _persistenceError = error;
        _onPersistenceChanged?.call();
      }),
    );
  }

  Future<void> _persistPending(int throughSequence) async {
    // Retries keep their original boundary so later writes cannot pass an export.
    final wasPending = hasPendingWrites;
    final previousError = _persistenceError;
    try {
      while (_pendingWrites.isNotEmpty &&
          _pendingWrites.first.sequence <= throughSequence) {
        await _pendingWrites.first.operation();
        _pendingWrites.removeAt(0);
      }
      _persistenceError = null;
    } catch (error) {
      _persistenceError = error;
    } finally {
      if (wasPending != hasPendingWrites ||
          previousError != _persistenceError) {
        _onPersistenceChanged?.call();
      }
    }
  }

  Future<T> _serialize<T>(Future<T> Function() operation) {
    final scheduled = _persistenceQueue.then((_) => operation());
    _persistenceQueue = scheduled.then<void>(
      (_) {},
      onError: (Object _, StackTrace __) {},
    );
    return scheduled;
  }
}

Map<String, List<SolveRecord>> _groupAverageEligibleSolves(
  List<SolveRecord> records,
) {
  final bySession = <String, List<SolveRecord>>{};
  for (final solve in records) {
    if (!solve.isAverageEligible) continue;
    bySession.putIfAbsent(solve.sessionId, () => []).add(solve);
  }
  return bySession;
}

Set<String> _expectedAverageAnchors(List<SolveRecord> records) {
  return {
    for (final solves in _groupAverageEligibleSolves(records).values)
      for (final kind in SolveAverageKind.values)
        for (var index = 0; index <= solves.length - kind.windowSize; index++)
          '${kind.name}:${solves[index].id}',
  };
}

List<SolveAverageRecord> _calculateAllAverages(List<SolveRecord> records) {
  return [
    for (final solves in _groupAverageEligibleSolves(records).values)
      for (final kind in SolveAverageKind.values)
        for (var index = 0; index <= solves.length - kind.windowSize; index++)
          SolveAverageWindow.calculate(
            kind,
            solves.sublist(index, index + kind.windowSize),
          )!.record,
  ];
}

List<SolveRecord> _mergeRecords(
  List<SolveRecord> local,
  List<SolveRecord> persisted,
  Set<String> deletedIds,
  Set<String> deletedSessionIds,
) {
  final localIds = local.map((solve) => solve.id).toSet();
  return [
    ...local.where((solve) => !deletedSessionIds.contains(solve.sessionId)),
    ...persisted.where(
      (solve) =>
          !localIds.contains(solve.id) &&
          !deletedIds.contains(solve.id) &&
          !deletedSessionIds.contains(solve.sessionId),
    ),
  ]..sort(compareSolveOrder);
}

void _writeIndentedJson(
  StringSink output,
  Object? value, {
  required bool trailingComma,
}) {
  final lines = const JsonEncoder.withIndent('  ').convert(value).split('\n');
  for (var index = 0; index < lines.length; index++) {
    output
      ..write('    ')
      ..write(lines[index]);
    if (index == lines.length - 1 && trailingComma) output.write(',');
    output.writeln();
  }
}
