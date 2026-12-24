import 'dart:convert';
import 'dart:io';

import 'package:crubik/core/data/crubik_database.dart';
import 'package:crubik/core/data/drift_dashboard_settings_store.dart';
import 'package:crubik/features/cube/application/remembered_cube_store.dart';
import 'package:crubik/features/cube/domain/cube_model.dart';
import 'package:crubik/features/cube/domain/smart_cube_device.dart';
import 'package:crubik/features/cube/domain/smart_cube_event.dart';
import 'package:crubik/features/practice/application/charts/chart_config.dart';
import 'package:crubik/features/practice/application/charts/dashboard_settings.dart';
import 'package:crubik/features/practice/application/solve_history.dart';
import 'package:crubik/features/practice/domain/practice_session.dart';
import 'package:crubik/features/practice/domain/solve_analysis.dart';
import 'package:crubik/features/practice/domain/solve_average.dart';
import 'package:crubik/features/practice/domain/solve_method.dart';
import 'package:crubik/features/practice/domain/solve_record.dart';
import 'package:crubik/features/practice/domain/solve_recording.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite;

void main() {
  test('dashboard settings round trip separately from history', () async {
    final database = CrubikDatabase(NativeDatabase.memory());
    addTearDown(database.close);
    final store = DriftDashboardSettingsStore(database);
    final settings = DashboardSettings(store);
    await settings.load();
    settings.preferences.shared.charts.first.grouping = ChartGrouping.day;
    final firstWrite = settings.save();
    settings.preferences.customize('training');
    settings.preferences.overrides['training']!.charts.first.series[1].visible =
        true;
    await Future.wait([firstWrite, settings.save()]);

    final reopened = DashboardSettings(store);
    await reopened.load();

    expect(
      reopened.preferences.shared.charts.first.grouping,
      ChartGrouping.day,
    );
    expect(reopened.preferences.shared.charts.first.series[1].visible, isFalse);
    expect(
      reopened.preferences.profile('training').charts.first.series[1].visible,
      isTrue,
    );
    expect(await DriftSolveHistoryRepository(database).load(), isEmpty);
  });

  test('retains a time bound separately from the timer reading', () async {
    final database = CrubikDatabase(NativeDatabase.memory());
    addTearDown(database.close);
    final repository = DriftSolveHistoryRepository(database);
    const upperBound = Duration(seconds: 12, microseconds: 1);
    final solve = SolveRecord(
      id: 'bounded-solve',
      scramble: 'R U',
      elapsed: const Duration(seconds: 12),
      elapsedUpperBound: upperBound,
      moveCount: 2,
      createdAt: DateTime.utc(2026),
      timingIssues: {SolveTimingIssue.finishNotObserved},
    );

    await repository.add(solve);
    final restored = (await repository.load()).single;

    expect(restored.elapsedUpperBound, upperBound);
    expect(restored.elapsed, solve.elapsed);
    expect(restored.isAverageEligible, isFalse);
    expect(restored.toJson()['elapsed_ms'], isNull);
    expect(
      SolveRecord.fromJson(restored.toJson()).elapsedUpperBound,
      upperBound,
    );
  });

  test('retains multiple timing issues in a solve summary', () async {
    final database = CrubikDatabase(NativeDatabase.memory());
    addTearDown(database.close);
    final repository = DriftSolveHistoryRepository(database);
    final solve = SolveRecord(
      id: 'unverified-solve',
      scramble: 'R U',
      elapsed: const Duration(seconds: 12),
      moveCount: 2,
      createdAt: DateTime.utc(2026),
      timingIssues: {
        SolveTimingIssue.startNotObserved,
        SolveTimingIssue.finishNotObserved,
        SolveTimingIssue.cubeConnectionLost,
        SolveTimingIssue.cubeReconnectTimedOut,
        SolveTimingIssue.cubeStateChangedWhileDisconnected,
      },
    );

    await repository.add(solve);
    final restored = (await repository.load()).single;

    expect(restored.timingIssues, solve.timingIssues);
    expect(restored.hasVerifiedTime, isFalse);
    expect(restored.elapsed, solve.elapsed);
    expect(
      SolveRecord.fromJson(restored.toJson()).timingIssues,
      solve.timingIssues,
    );
  });

  test('precise attempt order and rolling membership survive reload', () async {
    final database = CrubikDatabase(NativeDatabase.memory());
    addTearDown(database.close);
    final repository = DriftSolveHistoryRepository(database);
    final history = SolveHistory(
      repository: repository,
      now: () => DateTime.utc(2026),
    );
    await history.initialize();
    for (final index in [0, 1, 2, 5, 4, 3, 6, 7]) {
      history.add(
        SolveRecord(
          id: 'solve-${7 - index}',
          scramble: 'R',
          elapsed: Duration(seconds: index + 10),
          moveCount: 1,
          createdAt: DateTime.utc(
            2026,
          ).add(Duration(microseconds: (index == 7 ? 6 : index) * 10)),
        ),
      );
    }
    await history.flush();
    final reloaded = SolveHistory(
      repository: repository,
      now: () => DateTime.utc(2026),
    );
    await reloaded.initialize();
    expect(
      reloaded.records.map((solve) => solve.id),
      history.records.map((solve) => solve.id),
    );
    expect(reloaded.records.first.createdAt.microsecond, 60);
    expect(reloaded.records.take(2).map((solve) => solve.id), [
      'solve-1',
      'solve-0',
    ]);
    expect(
      reloaded.averages.map((average) => average.id),
      history.averages.map((average) => average.id),
    );
    for (final average in reloaded.averages) {
      final window = reloaded.windowFor(average)!;
      expect(window.record.elapsed, average.elapsed);
      expect(
        window.solves.map((solve) => solve.id),
        history.windowFor(average)!.solves.map((solve) => solve.id),
      );
    }
  });
  test(
    'bulk export captures compressed evidence before deletion across chunks',
    () async {
      final database = CrubikDatabase(NativeDatabase.memory());
      addTearDown(database.close);
      final repository = DriftSolveHistoryRepository(database);
      final recording = SolveRecording(
        protocolFamily: CubeProtocolFamily.moyu32,
        cubeTimestampsAvailable: false,
        orientationAvailable: false,
        events: const [],
      );
      final ids = [for (var index = 0; index < 201; index++) 'snapshot-$index'];
      for (final id in ids) {
        await repository.add(
          SolveRecord(
            id: id,
            scramble: 'R',
            elapsed: const Duration(seconds: 1),
            moveCount: 1,
            createdAt: DateTime.utc(2026),
          ),
          recording: recording,
        );
      }

      final snapshot = await repository.loadExportEvidence(ids);
      await repository.deleteSession(defaultPracticeSessionId);

      expect(await repository.load(), isEmpty);
      expect(snapshot.length, 201);
      for (final id in [ids.first, ids.last]) {
        expect(snapshot[id]!.toJson()['recording'], recording.toJson());
      }
    },
  );

  test('stale selected session preserves the saved session list', () async {
    final database = CrubikDatabase(NativeDatabase.memory());
    addTearDown(database.close);
    final store = DriftPracticeSessionStore(database);
    final session = PracticeSession.defaultSession();
    await store.save([session], 'no-longer-present');

    final restored = (await store.load())!;
    expect(restored.selectedId, session.id);
    expect(restored.sessions.single.name, session.name);
  });

  test('unknown average kind or status does not hide solve history', () async {
    final database = CrubikDatabase(NativeDatabase.memory());
    addTearDown(database.close);
    final repository = DriftSolveHistoryRepository(database);
    await repository.add(
      SolveRecord(
        id: 'anchor',
        scramble: 'R',
        elapsed: const Duration(seconds: 1),
        moveCount: 1,
        createdAt: DateTime.utc(2026, 1, 1, 0, 0, 5),
      ),
    );
    for (var index = 0; index < 4; index++) {
      await repository.add(
        SolveRecord(
          id: 'earlier-$index',
          scramble: 'R',
          elapsed: const Duration(seconds: 2),
          moveCount: 1,
          createdAt: DateTime.utc(2026, 1, 1, 0, 0, index),
        ),
      );
    }
    await database.customStatement(
      "INSERT INTO solve_averages (kind,end_solve_id,session_id,created_at,status) VALUES ('ao1000','anchor','speedsolving',0,'completed'),('ao5','anchor','speedsolving',0,'future_status')",
    );
    final history = SolveHistory(
      repository: repository,
      now: () => DateTime.utc(2026),
    );

    await history.initialize();
    expect(history.records, hasLength(5));
    expect(history.averages.single.endSolveId, 'anchor');
    await history.flush();
    expect((await repository.loadAverages()).single.kind, SolveAverageKind.ao5);
    expect(await database.select(database.solveAverages).get(), hasLength(1));
  });

  test('persists and restores complete solve records', () async {
    final database = CrubikDatabase(NativeDatabase.memory());
    addTearDown(database.close);
    final repository = DriftSolveHistoryRepository(database);
    final records = [
      SolveRecord(
        id: 'solve-1',
        scramble: "R U R' U'",
        elapsed: const Duration(milliseconds: 9876),
        moveCount: 24,
        createdAt: DateTime.utc(2026, 1, 1),
        inputSource: SolveInputSource.smartCube,
        inspectionElapsed: const Duration(milliseconds: 4321),
        startTrigger: SolveStartTrigger.firstMove,
        sessionId: 'training',
        sessionName: 'Training',
        method: SolveMethodConfig.preset(SolveMethodPreset.twoLookCfop),
      ),
    ];

    await repository.add(records.single);
    final restored = await repository.load();

    expect(restored, hasLength(1));
    expect(restored.single.id, records.single.id);
    expect(restored.single.scramble, records.single.scramble);
    expect(restored.single.elapsed, records.single.elapsed);
    expect(restored.single.moveCount, records.single.moveCount);
    expect(restored.single.createdAt, records.single.createdAt);
    expect(restored.single.inputSource, records.single.inputSource);
    expect(restored.single.inspectionElapsed, records.single.inspectionElapsed);
    expect(restored.single.startTrigger, records.single.startTrigger);
    expect(restored.single.isTimingReliable, isTrue);
    expect(restored.single.sessionId, 'training');
    expect(restored.single.sessionName, 'Training');
    expect(restored.single.method.preset, SolveMethodPreset.twoLookCfop);
  });

  test('round trips every solve input source through Drift', () async {
    final database = CrubikDatabase(NativeDatabase.memory());
    addTearDown(database.close);
    final repository = DriftSolveHistoryRepository(database);
    final sources = [
      ...SolveInputSource.values,
      SolveInputSource.fromSerializedValue('future_sensor'),
    ];
    final records = [
      for (var index = 0; index < sources.length; index++)
        SolveRecord(
          id: 'source-$index',
          scramble: 'R U',
          elapsed: const Duration(seconds: 8),
          moveCount: index,
          createdAt: DateTime.utc(2026, 1, index + 1),
          inputSource: sources[index],
        ),
    ];

    for (final result in records) {
      await repository.add(result);
    }
    final restoredById = {
      for (final result in await repository.load()) result.id: result,
    };

    for (var index = 0; index < sources.length; index++) {
      final restored = restoredById['source-$index']!;
      expect(restored.inputSource, sources[index]);
      expect(restored.toJson()['input_source'], sources[index].serializedValue);
    }
  });

  test('delete removes a solve atomically', () async {
    final database = CrubikDatabase(NativeDatabase.memory());
    addTearDown(database.close);
    final repository = DriftSolveHistoryRepository(database);
    final result = SolveRecord(
      id: 'solve-1',
      scramble: 'R U',
      elapsed: const Duration(seconds: 10),
      moveCount: 2,
      createdAt: DateTime.utc(2026, 1, 1),
    );

    await repository.add(result);
    await repository.delete(result.id);

    expect(await repository.load(), isEmpty);
  });

  test('session deletion is atomic and cascades only its solve data', () async {
    final database = CrubikDatabase(NativeDatabase.memory());
    addTearDown(database.close);
    final repository = DriftSolveHistoryRepository(database);
    final store = DriftPracticeSessionStore(database);
    final targetSession = PracticeSession.defaultSession().copyWith(
      name: 'Target',
    );
    final keptSession = PracticeSession(
      id: 'kept',
      name: 'Kept',
      method: targetSession.method,
    );
    await store.save([targetSession, keptSession], targetSession.id);
    final target = SolveRecord(
      id: 'target-solve',
      scramble: 'R',
      elapsed: const Duration(seconds: 10),
      moveCount: 1,
      createdAt: DateTime.utc(2026),
      sessionId: targetSession.id,
    );
    final kept = SolveRecord(
      id: 'kept-solve',
      scramble: 'U',
      elapsed: const Duration(seconds: 11),
      moveCount: 1,
      createdAt: DateTime.utc(2026, 1, 2),
      sessionId: 'kept',
    );
    final recording = SolveRecording(
      protocolFamily: CubeProtocolFamily.gan,
      cubeTimestampsAvailable: false,
      orientationAvailable: false,
      events: const [],
    );
    final analysis = SolveAnalysis(
      analyzerVersion: currentSolveAnalyzerVersion,
      method: target.method,
      protocolFamily: 'gan',
      createdAt: DateTime.utc(2026),
      isComplete: true,
      stages: const [],
    );
    SolveAverageRecord averageFor(SolveRecord solve) => SolveAverageRecord(
      kind: SolveAverageKind.ao5,
      endSolveId: solve.id,
      sessionId: solve.sessionId,
      createdAt: solve.createdAt,
      status: SolveAverageStatus.completed,
      elapsed: solve.elapsed,
    );

    await repository.addWithAverages(
      target,
      recording: recording,
      averages: [averageFor(target)],
    );
    await repository.saveAnalysis(target.id, analysis);
    await repository.addWithAverages(kept, averages: [averageFor(kept)]);
    await database.customStatement('''
      CREATE TRIGGER reject_session_update BEFORE UPDATE ON app_settings
      WHEN OLD.key = 'practice_sessions_v1'
      BEGIN SELECT RAISE(ABORT, 'settings write failed'); END
    ''');

    Future<void> deleteTarget() => repository.deleteSessionWithSettings(
      targetSession.id,
      sessions: [keptSession],
      selectedId: keptSession.id,
    );
    await expectLater(deleteTarget(), throwsA(anything));
    expect(await repository.load(), hasLength(2));
    expect(await repository.loadAverages(), hasLength(2));
    expect(await repository.loadRecording(target.id), isNotNull);
    expect(await repository.loadAnalysis(target.id), isNotNull);
    expect((await store.load())?.selectedId, targetSession.id);

    await database.customStatement('DROP TRIGGER reject_session_update');
    await deleteTarget();

    expect((await repository.load()).map((solve) => solve.id), ['kept-solve']);
    expect(await repository.loadRecording(target.id), isNull);
    expect(await repository.loadAnalysis(target.id), isNull);
    expect((await store.load())?.sessions.map((session) => session.id), [
      keptSession.id,
    ]);
    expect((await store.load())?.selectedId, keptSession.id);
    expect(
      (await repository.loadAverages()).map((average) => average.endSolveId),
      [kept.id],
    );
  });

  test('round trips ordered recording after closing and reopening', () async {
    final directory = await Directory.systemTemp.createTemp(
      'crubik-recording-',
    );
    addTearDown(() => directory.delete(recursive: true));
    final file = File('${directory.path}/crubik.sqlite');
    final solve = SolveRecord(
      id: 'recording-solve',
      scramble: 'R U',
      elapsed: const Duration(seconds: 10),
      moveCount: 1,
      createdAt: DateTime.utc(2026, 1, 1),
      inputSource: SolveInputSource.smartCubeState,
      isTimingReliable: false,
    );
    final recording = SolveRecording(
      protocolFamily: CubeProtocolFamily.gan,
      cubeTimestampsAvailable: true,
      orientationAvailable: true,
      events: [
        const RecordedOrientation(
          sequence: 0,
          hostOffset: Duration(milliseconds: -5),
          orientation: CubeOrientation(x: 0, y: 0, z: 0, w: 1),
          angularVelocity: CubeAngularVelocity(
            x: 1,
            y: -2,
            z: 0,
            unit: 'gan_odr_step',
          ),
        ),
        RecordedMove(
          sequence: 1,
          hostOffset: Duration.zero,
          move: CubeMove.parse('R'),
          serial: 7,
          recovered: false,
          cubeTimestamp: const Duration(milliseconds: 100),
        ),
        RecordedState(
          sequence: 2,
          hostOffset: const Duration(milliseconds: 80),
          facelets: CubeState.solved().facelets,
          serial: 8,
        ),
        const RecordedDataGap(
          sequence: 3,
          hostOffset: Duration(milliseconds: 80),
          reason: RecordingGapReason.stateTransition,
          missingMoveCount: 1,
        ),
      ],
    );

    final firstDatabase = CrubikDatabase(NativeDatabase(file));
    await DriftSolveHistoryRepository(
      firstDatabase,
    ).add(solve, recording: recording);
    await firstDatabase.close();

    final reopenedDatabase = CrubikDatabase(NativeDatabase(file));
    addTearDown(reopenedDatabase.close);
    final repository = DriftSolveHistoryRepository(reopenedDatabase);
    final summaries = await repository.load();
    final restored = await repository.loadRecording(solve.id);

    expect(summaries.single.id, solve.id);
    expect(summaries.single.isTimingReliable, isFalse);
    final stored = await reopenedDatabase
        .select(reopenedDatabase.solveRecordings)
        .getSingle();
    final storedJson = utf8.decode(gzip.decode(stored.payload));
    expect(storedJson, isNot(contains('interval_us')));
    expect(
      jsonDecode(storedJson),
      recording.toJson(includeDerivedTiming: false),
    );
    expect(stored.payload.length, lessThan(utf8.encode(storedJson).length));
    final storageType = await reopenedDatabase
        .customSelect('SELECT typeof(payload) AS type FROM solve_recordings')
        .getSingle();
    expect(storageType.read<String>('type'), 'blob');
    expect(
      restored?.toJson(includeDerivedTiming: false),
      recording.toJson(includeDerivedTiming: false),
    );
    expect(restored?.protocolFamily, CubeProtocolFamily.gan);
    expect(restored?.orientationReduction, adaptiveQuaternionReduction);
    expect(
      restored?.events.map((event) => event.sequence),
      orderedEquals([0, 1, 2, 3]),
    );
    final orientation = restored?.events.first as RecordedOrientation;
    expect(orientation.angularVelocity?.y, -2);
    final move = restored?.events[1] as RecordedMove;
    expect(move.move.notation, 'R');
    expect(move.cubeTimestamp, const Duration(milliseconds: 100));
    expect(restored?.events[2], isA<RecordedState>());
    final gap = restored?.events[3] as RecordedDataGap;
    expect(gap.reason, RecordingGapReason.stateTransition);
    expect(gap.missingMoveCount, 1);

    final history = SolveHistory(
      repository: repository,
      now: () => DateTime.utc(2026),
    );
    final export =
        jsonDecode(await history.exportJson()) as Map<String, Object?>;
    final exportedSolve =
        (export['solves']! as List<Object?>).single as Map<String, Object?>;
    expect(export['version'], 6);
    expect((await repository.load()).single.hasRecording, isTrue);
    expect(exportedSolve['recording'], recording.toJson());
  });

  test('solve and recording insertion is atomic', () async {
    final database = CrubikDatabase(NativeDatabase.memory());
    addTearDown(database.close);
    final repository = DriftSolveHistoryRepository(database);
    final solve = SolveRecord(
      id: 'atomic-solve',
      scramble: 'R',
      elapsed: const Duration(seconds: 2),
      moveCount: 2,
      createdAt: DateTime.utc(2026),
    );
    final recording = SolveRecording(
      protocolFamily: CubeProtocolFamily.gan,
      cubeTimestampsAvailable: false,
      orientationAvailable: false,
      events: const [],
    );
    await database.customStatement("""
      CREATE TRIGGER reject_recording BEFORE INSERT ON solve_recordings
      BEGIN SELECT RAISE(ABORT, 'recording write failed'); END
    """);

    await expectLater(
      repository.add(solve, recording: recording),
      throwsA(anything),
    );

    expect(await repository.load(), isEmpty);
    expect(await repository.loadRecording(solve.id), isNull);
  });

  test('rolling averages persist atomically with their anchor solve', () async {
    final database = CrubikDatabase(NativeDatabase.memory());
    addTearDown(database.close);
    final repository = DriftSolveHistoryRepository(database);
    final history = SolveHistory(repository: repository, now: DateTime.now);
    await history.initialize();
    for (var index = 1; index <= 6; index++) {
      history.add(
        SolveRecord(
          id: 'average-$index',
          scramble: 'R',
          elapsed: Duration(seconds: index),
          moveCount: 1,
          createdAt: DateTime.utc(2026).add(Duration(seconds: index)),
        ),
      );
    }
    await history.flush();

    expect(
      (await repository.loadAverages()).map((average) => average.id),
      containsAll(['ao5:average-5', 'ao5:average-6']),
    );
    history.delete('average-2');
    await history.flush();

    final restored = SolveHistory(repository: repository, now: DateTime.now);
    await restored.initialize();
    expect(
      restored.averagesFor(defaultPracticeSessionId, SolveAverageKind.ao5),
      hasLength(1),
    );
    expect(restored.averages.single.endSolveId, 'average-6');
  });

  test('deleting a solve cascades to its recording', () async {
    final database = CrubikDatabase(NativeDatabase.memory());
    addTearDown(database.close);
    final repository = DriftSolveHistoryRepository(database);
    final solve = SolveRecord(
      id: 'cascade-solve',
      scramble: 'R',
      elapsed: const Duration(seconds: 2),
      moveCount: 1,
      createdAt: DateTime.utc(2026),
    );
    final recording = SolveRecording(
      protocolFamily: CubeProtocolFamily.moyu32,
      cubeTimestampsAvailable: true,
      orientationAvailable: false,
      events: [
        RecordedMove(
          sequence: 0,
          hostOffset: Duration.zero,
          move: CubeMove.parse('R'),
          serial: 1,
          recovered: false,
        ),
      ],
    );

    await repository.add(solve, recording: recording);
    await repository.delete(solve.id);

    expect(await repository.loadRecording(solve.id), isNull);
    final eventCount = await database
        .customSelect('SELECT COUNT(*) AS count FROM solve_recordings')
        .getSingle();
    expect(eventCount.read<int>('count'), 0);
  });

  test('persists versioned solve analysis separately from recording', () async {
    final database = CrubikDatabase(NativeDatabase.memory());
    addTearDown(database.close);
    final repository = DriftSolveHistoryRepository(database);
    final solve = SolveRecord(
      id: 'analyzed-solve',
      scramble: 'R',
      elapsed: const Duration(seconds: 2),
      moveCount: 1,
      createdAt: DateTime.utc(2026),
    );
    final analysis = SolveAnalysis(
      analyzerVersion: currentSolveAnalyzerVersion,
      method: solve.method,
      protocolFamily: 'gan',
      createdAt: DateTime.utc(2026),
      isComplete: true,
      stages: const [],
    );

    await repository.add(solve);
    await repository.saveAnalysis(solve.id, analysis);

    final restored = await repository.loadAnalysis(solve.id);
    expect(restored?.analyzerVersion, currentSolveAnalyzerVersion);
    expect(restored?.protocolFamily, 'gan');

    await repository.delete(solve.id);
    expect(await repository.loadAnalysis(solve.id), isNull);
  });

  test(
    'history summaries distinguish recordings from usable cached analysis',
    () async {
      final database = CrubikDatabase(NativeDatabase.memory());
      addTearDown(database.close);
      final repository = DriftSolveHistoryRepository(database);
      final recording = SolveRecording(
        protocolFamily: CubeProtocolFamily.gan,
        cubeTimestampsAvailable: false,
        orientationAvailable: false,
        events: const [],
      );
      for (final (id, rawEvidence, version, complete) in [
        ('recording-only', true, null, false),
        ('legacy-complete', false, 7, true),
        ('current-partial', true, currentSolveAnalyzerVersion, false),
        ('future-complete', true, currentSolveAnalyzerVersion + 1, true),
      ]) {
        final solve = SolveRecord(
          id: id,
          scramble: 'R',
          elapsed: const Duration(seconds: 2),
          moveCount: 1,
          createdAt: DateTime.utc(2026),
        );
        await repository.add(solve, recording: rawEvidence ? recording : null);
        if (version != null) {
          await repository.saveAnalysis(
            id,
            SolveAnalysis(
              analyzerVersion: version,
              method: solve.method,
              protocolFamily: 'gan',
              createdAt: solve.createdAt,
              isComplete: complete,
              stages: const [],
            ),
          );
        }
      }

      final summaries = await repository.load();

      expect(
        {
          for (final solve in summaries)
            solve.id: (solve.hasRecording, solve.hasUsableStepAnalysis),
        },
        {
          'recording-only': (true, false),
          'legacy-complete': (false, true),
          'current-partial': (true, false),
          'future-complete': (true, false),
        },
      );
    },
  );

  test('persists sessions and selected session in app settings', () async {
    final database = CrubikDatabase(NativeDatabase.memory());
    addTearDown(database.close);
    final store = DriftPracticeSessionStore(database);
    final defaultSession = PracticeSession.defaultSession();
    final custom = PracticeSession(
      id: 'custom',
      name: 'Custom training',
      method: SolveMethodConfig(
        preset: SolveMethodPreset.custom,
        customStages: const [
          SolveStageKind.cross,
          SolveStageKind.lastLayerPermuted,
        ],
      ),
    );

    await store.save([defaultSession, custom], custom.id);
    final restored = await store.load();

    expect(restored?.selectedId, custom.id);
    expect(restored?.sessions, hasLength(2));
    expect(restored?.sessions.last.method.preset, SolveMethodPreset.custom);
    expect(restored?.sessions.last.method.stages, [
      SolveStageKind.cross,
      SolveStageKind.lastLayerPermuted,
    ]);
  });

  test('persists the recently connected cube locally', () async {
    final database = CrubikDatabase(NativeDatabase.memory());
    addTearDown(database.close);
    final store = DriftRememberedCubeStore(database);

    expect(await store.load(), isNull);

    await store.save(
      const RememberedCube(deviceId: 'platform-cube-id', name: 'GAN12ui'),
    );
    var rememberedCube = await store.load();
    expect(rememberedCube?.deviceId, 'platform-cube-id');
    expect(rememberedCube?.name, 'GAN12ui');

    await store.save(
      const RememberedCube(deviceId: 'new-platform-cube-id', name: 'WCU_MY32'),
    );
    rememberedCube = await store.load();
    expect(rememberedCube?.deviceId, 'new-platform-cube-id');
    expect(rememberedCube?.name, 'WCU_MY32');

    await store.save(const RememberedCube(deviceId: 'unnamed-cube-id'));
    rememberedCube = await store.load();
    expect(rememberedCube?.deviceId, 'unnamed-cube-id');
    expect(rememberedCube?.name, isNull);
  });

  test('persists the expendable scramble pool in app settings', () async {
    final database = CrubikDatabase(NativeDatabase.memory());
    addTearDown(database.close);
    final store = DriftScrambleCacheStore(database);

    await store.save([CubeScramble.parse('R U'), CubeScramble.parse("F2 D'")]);

    expect((await store.load()).map((scramble) => scramble.toString()), [
      'R U',
      "F2 D'",
    ]);
  });

  for (final version in [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12]) {
    test('migrates version $version without losing legacy evidence', () async {
      final directory = await Directory.systemTemp.createTemp(
        'crubik-migration-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final file = File('${directory.path}/crubik.sqlite');
      final legacy = sqlite.sqlite3.open(file.path);
      final inspectionColumns = version >= 2
          ? ', inspection_elapsed_ms INTEGER, start_trigger TEXT'
          : '';
      final timingColumns = version >= 4
          ? ', timing_reliable INTEGER NOT NULL DEFAULT 1'
          : '';
      final sessionColumns = version >= 5
          ? ", session_id TEXT NOT NULL DEFAULT 'speedsolving', session_name TEXT NOT NULL DEFAULT 'SpeedSolving', method_json TEXT NOT NULL DEFAULT '{\"preset\":\"cfop\",\"stages\":[\"cross\"]}'"
          : '';
      final outcomeColumn = version >= 6
          ? ", outcome TEXT NOT NULL DEFAULT 'completed'"
          : '';
      final microsecondsColumn = version >= 8
          ? ', created_at_microseconds INTEGER NOT NULL DEFAULT 0'
          : '';
      final issuesColumn = version >= 10
          ? ', timing_issue_mask INTEGER NOT NULL DEFAULT 0'
          : '';
      final upperBoundColumn = version >= 11
          ? ', elapsed_upper_bound_us INTEGER'
          : '';
      legacy.execute("""
        CREATE TABLE solve_entries (
          id TEXT NOT NULL PRIMARY KEY, scramble TEXT NOT NULL, elapsed_ms INTEGER NOT NULL,
          move_count INTEGER NOT NULL, created_at INTEGER NOT NULL, input_source TEXT NOT NULL
          $inspectionColumns $timingColumns $sessionColumns $outcomeColumn $microsecondsColumn $issuesColumn $upperBoundColumn
        )
      """);
      legacy.execute(
        'INSERT INTO solve_entries (id, scramble, elapsed_ms, move_count, created_at, input_source) VALUES (?, ?, ?, ?, ?, ?)',
        [
          'legacy-solve',
          'R U',
          12000,
          2,
          DateTime.utc(2025).millisecondsSinceEpoch ~/ 1000,
          'smart_cube',
        ],
      );
      if (version >= 3) {
        legacy.execute(
          'CREATE TABLE app_settings (key TEXT NOT NULL PRIMARY KEY, value TEXT NOT NULL)',
        );
      }
      if (version >= 4) {
        legacy.execute('''
          CREATE TABLE solve_recordings (
            solve_id TEXT NOT NULL PRIMARY KEY REFERENCES solve_entries(id) ON DELETE CASCADE,
            payload BLOB NOT NULL
          )
        ''');
      }
      if (version >= 5) {
        final completeColumn = version >= 12
            ? ', is_complete INTEGER NOT NULL DEFAULT 0'
            : '';
        legacy.execute('''
          CREATE TABLE solve_analyses (
            solve_id TEXT NOT NULL PRIMARY KEY REFERENCES solve_entries(id) ON DELETE CASCADE,
            analyzer_version INTEGER NOT NULL, payload TEXT NOT NULL
            $completeColumn
          )
        ''');
        if (version >= 10) {
          final analysis = SolveAnalysis(
            analyzerVersion: oldestCompatibleFullAnalysisVersion,
            method: SolveMethodConfig.preset(SolveMethodPreset.cfop),
            protocolFamily: 'gan',
            createdAt: DateTime.utc(2025),
            isComplete: version == 11,
            recordingIssues: {
              if (version == 11) RecordingGapReason.cubeClockDiscontinuity,
              if (version == 12) RecordingGapReason.connectionDiscontinuity,
            },
            stages: const [],
          );
          legacy.execute(
            '''
            INSERT INTO solve_analyses (solve_id, analyzer_version, payload)
            VALUES (?, ?, ?)
          ''',
            [
              'legacy-solve',
              analysis.analyzerVersion,
              version >= 11 ? jsonEncode(analysis.toJson()) : 'invalid JSON',
            ],
          );
        }
      }
      if (version >= 6) {
        legacy.execute('''
          CREATE TABLE solve_averages (
            kind TEXT NOT NULL,
            end_solve_id TEXT NOT NULL REFERENCES solve_entries(id) ON DELETE CASCADE,
            session_id TEXT NOT NULL,
            created_at INTEGER NOT NULL,
            status TEXT NOT NULL,
            elapsed_ms INTEGER,
            PRIMARY KEY (kind, end_solve_id)
          )
        ''');
        legacy.execute(
          "INSERT INTO solve_averages VALUES ('ao5', 'legacy-solve', 'speedsolving', 0, 'completed', 1000)",
        );
      }
      if (version >= 7) {
        legacy.execute(
          'CREATE INDEX solve_averages_end_solve_id ON solve_averages (end_solve_id)',
        );
      }
      if (version >= 8) {
        legacy.execute(
          'UPDATE solve_entries SET created_at_microseconds = created_at * 1000000',
        );
      }
      if (version >= 2) {
        legacy.execute(
          "UPDATE solve_entries SET inspection_elapsed_ms = 4000, start_trigger = 'first_move'",
        );
      }
      if (version == 3) {
        legacy.execute(
          "INSERT INTO app_settings VALUES ('recent_cube_device_id', 'legacy-cube-id')",
        );
      }
      if (version == 4) {
        legacy.execute('''
          CREATE TRIGGER fail_backfill BEFORE UPDATE ON solve_entries
          BEGIN SELECT RAISE(ABORT, 'interrupted backfill'); END
        ''');
      }
      legacy
        ..userVersion = version
        ..dispose();

      if (version == 4) {
        final interrupted = CrubikDatabase(NativeDatabase(file));
        try {
          await expectLater(
            DriftSolveHistoryRepository(interrupted).load(),
            throwsA(
              isA<sqlite.SqliteException>().having(
                (error) => error.message,
                'message',
                contains('interrupted backfill'),
              ),
            ),
          );
        } finally {
          await interrupted.close();
        }
        final reopened = sqlite.sqlite3.open(file.path);
        try {
          expect(reopened.userVersion, 4);
          expect(
            reopened
                .select("PRAGMA table_info('solve_entries')")
                .map((column) => column['name']),
            isNot(contains('session_id')),
          );
          reopened.execute('DROP TRIGGER fail_backfill');
        } finally {
          reopened.dispose();
        }
      }

      final database = CrubikDatabase(NativeDatabase(file));
      addTearDown(database.close);
      final repository = DriftSolveHistoryRepository(database);
      final restored = (await repository.load()).single;
      final recording = await repository.loadRecording(restored.id);

      expect(database.schemaVersion, 13);
      expect(restored.createdAt, DateTime.utc(2025));
      expect(await repository.loadAverages(), hasLength(version >= 9 ? 1 : 0));
      expect(restored.id, 'legacy-solve');
      expect(restored.elapsed, const Duration(seconds: 12));
      expect(
        restored.inspectionElapsed,
        version >= 2 ? const Duration(seconds: 4) : null,
      );
      expect(
        restored.startTrigger,
        version >= 2 ? SolveStartTrigger.firstMove : null,
      );
      expect(restored.isTimingReliable, isTrue);
      expect(restored.isMoveCountReliable, version != 12);
      expect(restored.measuredTurnCountFor(null), version == 12 ? null : 2);
      expect(restored.timingIssues, isEmpty);
      expect(restored.elapsedUpperBound, isNull);
      expect(restored.canContributeStepData(), version == 11);
      expect(restored.outcome, SolveOutcome.completed);
      expect(restored.sessionId, defaultPracticeSessionId);
      expect(restored.method.preset, SolveMethodPreset.cfop);
      expect(recording, isNull);
      final rememberedCube = await DriftRememberedCubeStore(database).load();
      expect(rememberedCube?.deviceId, version == 3 ? 'legacy-cube-id' : null);

      final newSolve = SolveRecord(
        id: 'compressed-solve',
        scramble: 'R',
        elapsed: const Duration(seconds: 1),
        moveCount: 1,
        isMoveCountReliable: false,
        createdAt: DateTime.utc(2026),
        inputSource: SolveInputSource.smartCube,
      );
      final newRecording = SolveRecording(
        protocolFamily: CubeProtocolFamily.gan,
        cubeTimestampsAvailable: true,
        orientationAvailable: false,
        events: [
          RecordedMove(
            sequence: 0,
            hostOffset: Duration.zero,
            move: CubeMove.parse('R'),
            serial: 1,
            recovered: false,
            cubeTimestamp: const Duration(seconds: 1),
          ),
          const RecordedDataGap(
            sequence: 1,
            hostOffset: Duration(milliseconds: 300),
            reason: RecordingGapReason.connectionDiscontinuity,
          ),
        ],
      );

      await repository.add(newSolve, recording: newRecording);
      final savedRecording = await repository.loadRecording(newSolve.id);
      final savedSolve = (await repository.load()).firstWhere(
        (solve) => solve.id == newSolve.id,
      );
      expect(savedSolve.isMoveCountReliable, isFalse);
      expect(savedSolve.hasVerifiedTime, isTrue);

      expect(
        savedRecording?.toJson(includeDerivedTiming: false),
        newRecording.toJson(includeDerivedTiming: false),
      );
      final storageType = await database
          .customSelect('SELECT typeof(payload) AS type FROM solve_recordings')
          .getSingle();
      expect(storageType.read<String>('type'), 'blob');
    });
  }
}
