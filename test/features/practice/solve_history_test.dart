import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:crubik/features/cube/domain/smart_cube_device.dart';
import 'package:crubik/features/practice/application/solve_history.dart';
import 'package:crubik/features/practice/domain/practice_session.dart';
import 'package:crubik/features/practice/domain/solve_analysis.dart';
import 'package:crubik/features/practice/domain/solve_record.dart';
import 'package:crubik/features/practice/domain/solve_average.dart';
import 'package:crubik/features/practice/domain/solve_recording.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('flush during startup waits for the average cache rebuild', () async {
    final cacheGate = Completer<void>();
    final repository = _AverageRepository()
      ..loadGate = Completer<void>()
      ..cacheGate = cacheGate;
    for (var index = 1; index <= 5; index++) {
      await repository.memory.add(_solve('S$index', index));
    }
    final history = SolveHistory(
      repository: repository,
      now: () => DateTime.utc(2026),
    );
    final loading = history.initialize();
    await repository.loadStarted.future;

    var flushed = false;
    final flushing = history.flush().then((_) => flushed = true);
    repository.loadGate!.complete();
    await loading;
    await pumpEventQueue();
    expect(flushed, isFalse);

    cacheGate.complete();
    await flushing;
    expect((await repository.loadAverages()).single.endSolveId, 'S5');
  });

  test(
    'a failed derived cache write is retried without poisoning startup',
    () async {
      final repository = _AverageRepository()..failCacheWrite = true;
      for (var index = 1; index <= 6; index++) {
        await repository.memory.add(_solve('S$index', index));
      }
      final history = SolveHistory(
        repository: repository,
        now: () => DateTime.utc(2026),
      );
      await history.initialize();
      await history.flush();
      expect(history.persistenceError, isNotNull);
      expect(history.hasPendingWrites, isTrue);
      repository.failCacheWrite = false;
      history.add(_solve('new', 7));
      await history.flush();
      expect(history.persistenceError, isNull);
      expect(history.hasPendingWrites, isFalse);
      expect(
        (await repository.load()).map((solve) => solve.id),
        contains('new'),
      );
      expect(repository.cacheWrites, greaterThanOrEqualTo(2));
    },
  );

  test('failed step analysis does not block a later deletion', () async {
    final repository = _ControlledRepository()..failAnalysis = true;
    final oldSolve = _solve('old-solve', 1, sessionId: 'old-session');
    final dnf = _solve('aborted-solve', 2, outcome: SolveOutcome.dnf);
    await repository.add(oldSolve);
    final history = SolveHistory(
      repository: repository,
      now: () => DateTime.utc(2026),
    );
    await history.initialize();

    history.add(
      dnf,
      recording: _recording(),
      analysis: SolveAnalysis(
        analyzerVersion: currentSolveAnalyzerVersion,
        method: dnf.method,
        protocolFamily: 'gan',
        createdAt: dnf.createdAt,
        isComplete: false,
        stages: const [],
      ),
    );
    history.delete(oldSolve.id);
    expect(history.hasPendingWrites, isTrue);
    await history.flush();

    expect(history.persistenceError, isNull);
    expect(history.hasPendingWrites, isFalse);
    expect(repository.analysisWriteAttempts, 1);
    expect((await repository.load()).single.id, dnf.id);
    expect(await repository.loadRecording(dnf.id), isNotNull);
    expect(await repository.loadAnalysis(dnf.id), isNull);
  });

  test(
    'startup mutations rebuild windows even when anchor IDs are unchanged',
    () async {
      final repository = _AverageRepository();
      for (var index = 1; index <= 6; index++) {
        await repository.memory.add(
          SolveRecord(
            id: 'S$index',
            scramble: 'R',
            elapsed: Duration(seconds: index * 10),
            moveCount: 1,
            createdAt: DateTime.utc(2026).add(Duration(seconds: index)),
          ),
        );
      }
      final seed = SolveHistory(
        repository: repository.memory,
        now: () => DateTime.utc(2026),
      );
      await seed.initialize();
      await seed.flush();
      repository.loadGate = Completer<void>();
      final history = SolveHistory(
        repository: repository,
        now: () => DateTime.utc(2026),
      );
      final loading = history.initialize();
      await repository.loadStarted.future;
      history.delete('S1');
      history.add(
        SolveRecord(
          id: 'T',
          scramble: 'R',
          elapsed: const Duration(seconds: 100),
          moveCount: 1,
          createdAt: DateTime.utc(2025),
        ),
      );
      repository.loadGate!.complete();
      await loading;
      await history.flush();
      final average = history.averages.firstWhere(
        (average) => average.endSolveId == 'S5',
      );
      expect(average.elapsed, const Duration(seconds: 40));
      expect(history.windowFor(average)!.record.elapsed, average.elapsed);
      final reopened = SolveHistory(
        repository: repository.memory,
        now: () => DateTime.utc(2026),
      );
      await reopened.initialize();
      expect(
        reopened.averages.firstWhere((entry) => entry.id == average.id).elapsed,
        average.elapsed,
      );
    },
  );
  test(
    'new solves persist while an export snapshot is being encoded',
    () async {
      final repository = MemorySolveHistoryRepository();
      final history = SolveHistory(
        repository: repository,
        now: () => DateTime.utc(2026),
      );
      for (var index = 0; index < 3; index++) {
        history.add(_solve('original-$index', index));
      }
      await history.flush();
      var queued = false;
      final completionOrder = <String>[];
      Future<void>? persistence;
      final sink = _ObservingSink((text) {
        if (queued || !text.contains('"solves": [')) return;
        queued = true;
        history.add(_solve('later', 4));
        persistence = history.flush().then(
          (_) => completionOrder.add('persisted'),
        );
      });

      await history.writeExportJson(sink);
      completionOrder.add('exported');
      await persistence;

      expect(completionOrder, ['persisted', 'exported']);
      expect(
        (await repository.load()).map((solve) => solve.id),
        contains('later'),
      );
      expect(sink.output.toString(), isNot(contains('"later"')));
    },
  );

  test('merges a solve completed while persisted history is loading', () async {
    final repository = _DelayedSolveHistoryRepository([_solve('persisted', 1)]);
    final history = SolveHistory(
      repository: repository,
      now: () => DateTime.utc(2026),
    );

    final initialization = history.initialize();
    await repository.loadStarted.future;
    history.add(_solve('new', 2));
    repository.completeLoad();

    await initialization;
    await history.flush();

    expect(history.records.map((solve) => solve.id), ['new', 'persisted']);
    expect(repository.stored.map((solve) => solve.id), ['new', 'persisted']);
  });

  test('preserves a deletion requested while history is loading', () async {
    final repository = _DelayedSolveHistoryRepository([_solve('persisted', 1)]);
    final history = SolveHistory(
      repository: repository,
      now: () => DateTime.utc(2026),
    );

    final initialization = history.initialize();
    await repository.loadStarted.future;
    history.delete('persisted');
    repository.completeLoad();

    await initialization;
    await history.flush();

    expect(history.records, isEmpty);
    expect(repository.stored, isEmpty);
  });

  test(
    'preserves a session deletion requested while history is loading',
    () async {
      final repository = _DelayedSolveHistoryRepository([
        _solve('target', 1, sessionId: 'target'),
        _solve('kept', 2, sessionId: 'kept'),
      ]);
      final history = SolveHistory(
        repository: repository,
        now: () => DateTime.utc(2026),
      );

      final initialization = history.initialize();
      await repository.loadStarted.future;
      _deleteSession(history, 'target');
      repository.completeLoad();

      await initialization;
      await history.flush();

      expect(history.records.map((solve) => solve.id), ['kept']);
      expect(repository.stored.map((solve) => solve.id), ['kept']);
    },
  );

  test('deletes a large session in one storage operation', () async {
    final repository = _ControlledRepository();
    for (var index = 0; index < 1000; index++) {
      await repository._memory.add(
        _solve('target-$index', index, sessionId: 'target'),
      );
    }
    for (var index = 0; index < 6; index++) {
      await repository._memory.add(
        _solve('kept-$index', index, sessionId: 'kept'),
      );
    }
    final history = SolveHistory(
      repository: repository,
      now: () => DateTime.utc(2026),
    );
    await history.initialize();

    _deleteSession(history, 'target');
    await history.flush();

    expect(repository.deleteSessionCalls, 1);
    expect(repository.deleteCalls, 0);
    expect(history.records, hasLength(6));
    expect(
      history.averages.every((average) => average.sessionId == 'kept'),
      isTrue,
    );
    expect((await repository.load()).length, 6);
  });

  test('flush waits for an in-flight history initialization', () async {
    final repository = _DelayedSolveHistoryRepository(const []);
    final history = SolveHistory(
      repository: repository,
      now: () => DateTime.utc(2026),
    );
    var flushed = false;

    history.initialize();
    await repository.loadStarted.future;
    final flush = history.flush().then((_) => flushed = true);
    await Future<void>.delayed(Duration.zero);

    expect(flushed, isFalse);
    repository.completeLoad();
    await flush;
    expect(flushed, isTrue);
  });

  test(
    'retains failed writes and retries them in order before export',
    () async {
      final repository = _ControlledRepository()..failWrites = true;
      final history = SolveHistory(
        repository: repository,
        now: () => DateTime.utc(2026),
      );
      history.add(_solve('one', 1));
      history.add(_solve('two', 2));
      await history.flush();

      expect(history.persistenceError, isNotNull);
      expect(await repository.load(), isEmpty);
      await expectLater(history.exportJson(), throwsStateError);
      expect(history.records, hasLength(2));

      repository.failWrites = false;
      final export = await history.exportJson();
      expect(export, contains('one'));
      expect(export, contains('two'));
      expect(history.persistenceError, isNull);
      expect(repository.addedIds, ['one', 'two']);
      expect(repository.maximumConcurrentWrites, 1);
      expect(await repository.load(), hasLength(2));
    },
  );

  test(
    'export holds one snapshot while deletion waits for its recording',
    () async {
      final repository = _ControlledRepository();
      final history = SolveHistory(
        repository: repository,
        now: () => DateTime.utc(2026),
      );
      history.add(
        _solve('one', 1),
        recording: SolveRecording(
          protocolFamily: CubeProtocolFamily.gan,
          cubeTimestampsAvailable: false,
          orientationAvailable: false,
          events: const [],
        ),
      );
      await history.flush();
      repository.readGate = Completer<void>();
      final export = history.exportJson();
      await repository.readStarted.future;
      history.delete('one');
      repository.readGate!.complete();

      expect(await export, contains('recording'));
      await history.flush();
      expect(await repository.load(), isEmpty);
      expect(await repository.loadRecording('one'), isNull);
    },
  );

  test('session deletion waits behind an export snapshot', () async {
    final repository = _ControlledRepository();
    final history = SolveHistory(
      repository: repository,
      now: () => DateTime.utc(2026),
    );
    history.add(
      _solve('target', 1, sessionId: 'target'),
      recording: _recording(),
    );
    await history.flush();
    repository.readGate = Completer<void>();

    final export = history.exportJson();
    await repository.readStarted.future;
    _deleteSession(history, 'target');
    expect(history.records, isEmpty);
    repository.readGate!.complete();

    expect(await export, contains('target'));
    await history.flush();
    expect(await repository.load(), isEmpty);
    expect(repository.deleteSessionCalls, 1);
  });

  test('queued exports retain their own records and recordings', () async {
    final repository = _ControlledRepository();
    var now = DateTime.utc(2026);
    final history = SolveHistory(repository: repository, now: () => now);
    await history.initialize();
    repository.writeGate = Completer<void>();
    history.add(_solve('one', 1), recording: _recording());
    history.add(_solve('two', 2), recording: _recording());
    await repository.writeStarted.future;

    final firstExport = history.exportJson();
    history.delete('one');
    history.add(_solve('three', 3));
    now = now.add(const Duration(seconds: 1));
    final secondExport = history.exportJson();
    history.delete('two');
    history.add(_solve('four', 4));
    now = now.add(const Duration(seconds: 1));
    repository.writeGate!.complete();

    final firstPayload = jsonDecode(await firstExport) as Map<String, Object?>;
    final firstSolves = (firstPayload['solves']! as List<Object?>)
        .cast<Map<String, Object?>>();
    final secondPayload =
        jsonDecode(await secondExport) as Map<String, Object?>;
    final secondSolves = (secondPayload['solves']! as List<Object?>)
        .cast<Map<String, Object?>>();
    await history.flush();

    expect(firstPayload['exported_at'], DateTime.utc(2026).toIso8601String());
    expect(firstSolves.map((solve) => solve['id']), ['two', 'one']);
    expect(firstSolves.every((solve) => solve['recording'] != null), isTrue);
    expect(
      secondPayload['exported_at'],
      DateTime.utc(2026, 1, 1, 0, 0, 1).toIso8601String(),
    );
    expect(secondSolves.map((solve) => solve['id']), ['three', 'two']);
    expect(secondSolves.last['recording'], isNotNull);
    expect(history.records.map((solve) => solve.id), ['four', 'three']);
    expect((await repository.load()).map((solve) => solve.id), [
      'three',
      'four',
    ]);
    expect(await repository.loadRecording('one'), isNull);
    expect(await repository.loadRecording('two'), isNull);
    expect(repository.maximumConcurrentWrites, 1);
  });

  for (final initializesFirst in [false, true]) {
    test(
      'export freezes changes ${initializesFirst ? 'during' : 'before'} initialization',
      () async {
        final repository = _DelayedSolveHistoryRepository([
          _solve('persisted', 1),
          _solve('deleted-before-export', 2),
        ]);
        repository.recordingsBySolveId['persisted'] = _recording();
        final history = SolveHistory(
          repository: repository,
          now: () => DateTime.utc(2026),
        );
        if (initializesFirst) {
          history.initialize();
          await repository.loadStarted.future;
        }
        history.add(_solve('before-export', 3));
        history.delete('deleted-before-export');

        final export = history.exportJson();
        history.delete('persisted');
        history.delete('before-export');
        history.add(_solve('after-export', 4));
        repository.completeLoad();

        final payload = jsonDecode(await export) as Map<String, Object?>;
        final solves = (payload['solves']! as List<Object?>)
            .cast<Map<String, Object?>>();
        await history.flush();

        expect(solves.map((solve) => solve['id']), [
          'before-export',
          'persisted',
        ]);
        expect(solves.last['recording'], isNotNull);
        expect(history.records.single.id, 'after-export');
        expect(repository.stored.single.id, 'after-export');
      },
    );
  }
}

SolveRecording _recording() => SolveRecording(
  protocolFamily: CubeProtocolFamily.gan,
  cubeTimestampsAvailable: false,
  orientationAvailable: false,
  events: const [],
);

SolveRecord _solve(
  String id,
  int second, {
  String? sessionId,
  SolveOutcome outcome = SolveOutcome.completed,
}) => SolveRecord(
  id: id,
  scramble: 'R U',
  elapsed: const Duration(seconds: 10),
  moveCount: 2,
  createdAt: DateTime.utc(2026, 1, 1).add(Duration(seconds: second)),
  sessionId: sessionId ?? defaultPracticeSessionId,
  outcome: outcome,
);

final class _AverageRepository
    implements SolveHistoryRepository, SolveAverageRepository {
  final memory = MemorySolveHistoryRepository();
  Completer<void>? loadGate;
  Completer<void>? cacheGate;
  final loadStarted = Completer<void>();
  bool failCacheWrite = false;
  int cacheWrites = 0;
  @override
  Future<List<SolveRecord>> load() async {
    final records = await memory.load();
    if (!loadStarted.isCompleted) loadStarted.complete();
    await loadGate?.future;
    return records;
  }

  @override
  Future<List<SolveAverageRecord>> loadAverages() => memory.loadAverages();
  @override
  Future<void> replaceAllAverages(List<SolveAverageRecord> averages) async {
    cacheWrites++;
    if (failCacheWrite) throw StateError('Cache unavailable');
    await cacheGate?.future;
    await memory.replaceAllAverages(averages);
  }

  @override
  Future<void> add(SolveRecord solve, {SolveRecording? recording}) =>
      memory.add(solve, recording: recording);
  @override
  Future<void> addWithAverages(
    SolveRecord solve, {
    SolveRecording? recording,
    required List<SolveAverageRecord> averages,
  }) => memory.addWithAverages(solve, recording: recording, averages: averages);
  @override
  Future<void> delete(String id) => memory.delete(id);
  @override
  Future<void> deleteSession(String id) => memory.deleteSession(id);
  @override
  Future<SolveRecording?> loadRecording(String id) => memory.loadRecording(id);
  @override
  Future<void> deleteWithAverages(
    String id, {
    required Set<String> affectedEndSolveIds,
    required List<SolveAverageRecord> replacements,
  }) => memory.deleteWithAverages(
    id,
    affectedEndSolveIds: affectedEndSolveIds,
    replacements: replacements,
  );
}

final class _DelayedSolveHistoryRepository implements SolveHistoryRepository {
  _DelayedSolveHistoryRepository(List<SolveRecord> solves)
    : stored = List.of(solves);

  final Completer<void> loadStarted = Completer<void>();
  final Completer<void> _loadGate = Completer<void>();
  List<SolveRecord> stored;
  final Map<String, SolveRecording> recordingsBySolveId = {};

  void completeLoad() => _loadGate.complete();

  @override
  Future<List<SolveRecord>> load() async {
    loadStarted.complete();
    await _loadGate.future;
    return List.of(stored);
  }

  @override
  Future<void> add(SolveRecord solve, {SolveRecording? recording}) async {
    stored.removeWhere((result) => result.id == solve.id);
    stored.add(solve);
    stored.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    if (recording != null) recordingsBySolveId[solve.id] = recording;
  }

  @override
  Future<void> delete(String id) async {
    stored.removeWhere((solve) => solve.id == id);
    recordingsBySolveId.remove(id);
  }

  @override
  Future<void> deleteSession(String sessionId) async {
    final deletedIds = {
      for (final solve in stored)
        if (solve.sessionId == sessionId) solve.id,
    };
    stored.removeWhere((solve) => solve.sessionId == sessionId);
    for (final id in deletedIds) {
      recordingsBySolveId.remove(id);
    }
  }

  @override
  Future<SolveRecording?> loadRecording(String solveId) async =>
      recordingsBySolveId[solveId];
}

void _deleteSession(SolveHistory history, String id) => history.deleteSession(
  id,
  remainingSessions: [PracticeSession.defaultSession()],
  selectedSessionId: defaultPracticeSessionId,
  sessionStore: MemoryPracticeSessionStore(),
);

final class _ObservingSink implements StringSink {
  _ObservingSink(this.onWrite);
  final void Function(String) onWrite;
  final output = StringBuffer();

  @override
  void write(Object? object) {
    final value = object.toString();
    onWrite(value);
    output.write(value);
  }

  @override
  void writeln([Object? object = '']) => write('$object\n');
  @override
  void writeCharCode(int charCode) => write(String.fromCharCode(charCode));
  @override
  void writeAll(Iterable<Object?> objects, [String separator = '']) =>
      write(objects.join(separator));
}

final class _ControlledRepository
    implements SolveHistoryRepository, SolveAnalysisRepository {
  final _memory = MemorySolveHistoryRepository();
  int deleteCalls = 0;
  int deleteSessionCalls = 0;
  bool failWrites = false;
  bool failAnalysis = false;
  int analysisWriteAttempts = 0;
  int _activeWrites = 0;
  int maximumConcurrentWrites = 0;
  final List<String> addedIds = [];
  final readStarted = Completer<void>();
  Completer<void>? readGate;
  final writeStarted = Completer<void>();
  Completer<void>? writeGate;

  @override
  Future<List<SolveRecord>> load() => _memory.load();

  @override
  Future<SolveAnalysis?> loadAnalysis(String solveId) =>
      _memory.loadAnalysis(solveId);

  @override
  Future<void> saveAnalysis(String solveId, SolveAnalysis analysis) async {
    analysisWriteAttempts++;
    if (failAnalysis) throw StateError('Analysis cache unavailable');
    await _memory.saveAnalysis(solveId, analysis);
  }

  @override
  Future<SolveRecording?> loadRecording(String solveId) async {
    if (readGate case final gate?) {
      if (!readStarted.isCompleted) readStarted.complete();
      await gate.future;
    }
    return _memory.loadRecording(solveId);
  }

  @override
  Future<void> add(SolveRecord solve, {SolveRecording? recording}) async {
    _activeWrites++;
    maximumConcurrentWrites = math.max(maximumConcurrentWrites, _activeWrites);
    try {
      if (writeGate case final gate?) {
        if (!writeStarted.isCompleted) writeStarted.complete();
        await gate.future;
      }
      await Future<void>.delayed(Duration.zero);
      if (failWrites) throw StateError('temporary write failure');
      await _memory.add(solve, recording: recording);
      addedIds.add(solve.id);
    } finally {
      _activeWrites--;
    }
  }

  @override
  Future<void> delete(String id) {
    deleteCalls++;
    return _memory.delete(id);
  }

  @override
  Future<void> deleteSession(String sessionId) {
    deleteSessionCalls++;
    return _memory.deleteSession(sessionId);
  }
}
