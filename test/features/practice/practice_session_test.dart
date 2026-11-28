import 'dart:convert';

import 'package:crubik/features/cube/domain/cube_model.dart';
import 'package:crubik/features/practice/application/practice_controller.dart';
import 'package:crubik/features/practice/domain/practice_session.dart';
import 'package:crubik/features/practice/domain/solve_method.dart';
import 'package:crubik/features/practice/domain/solve_record.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'rejects session creation before initialization and during an attempt',
    () async {
      final controller = PracticeController(
        nextScramble: () => CubeScramble.parse('R U'),
      );
      addTearDown(controller.dispose);

      expect(
        () => controller.createSession(name: 'Too early'),
        throwsStateError,
      );
      await controller.initialize();
      final original = controller.selectedSession;
      controller.activateDemoInput();
      controller.startSolve();
      expect(controller.attemptInProgress, isTrue);

      expect(
        () => controller.createSession(name: 'Too late'),
        throwsStateError,
      );
      expect(controller.selectedSession, same(original));
      expect(controller.sessions, hasLength(1));
      controller.abortAttempt();
    },
  );

  test('recovers missing sessions from their newest saved solve', () async {
    final repository = MemorySolveHistoryRepository();
    final store = MemoryPracticeSessionStore();
    final old = PracticeSession(
      id: 'lost',
      name: 'Old name',
      method: SolveMethodConfig.preset(SolveMethodPreset.cfop),
    );
    final latest = old.copyWith(
      name: 'Recovered name',
      method: SolveMethodConfig.preset(SolveMethodPreset.layerByLayer),
    );
    await repository.add(_solve('old', old, 10));
    await repository.add(_solve('new', latest, 20));
    final controller = PracticeController(
      nextScramble: () => CubeScramble.parse('R'),
      repository: repository,
      sessionStore: store,
    );
    addTearDown(controller.dispose);

    await controller.initialize();
    await controller.flushPersistence();
    controller.selectSession('lost');

    expect(controller.selectedSession.name, latest.name);
    expect(controller.selectedSession.method.preset, latest.method.preset);
    expect(controller.solves, hasLength(2));
    expect(
      (await store.load())!.sessions.map((session) => session.id),
      contains('lost'),
    );
  });

  test('filters history and statistics by selected session', () async {
    final repository = MemorySolveHistoryRepository();
    final sessionStore = MemoryPracticeSessionStore();
    final speed = PracticeSession.defaultSession();
    final layerByLayer = PracticeSession(
      id: 'lbl',
      name: 'Layer practice',
      method: SolveMethodConfig.preset(SolveMethodPreset.layerByLayer),
    );
    await sessionStore.save([speed, layerByLayer], speed.id);
    await repository.add(_solve('speed-1', speed, 20));
    await repository.add(_solve('speed-2', speed, 15));
    await repository.add(_solve('lbl-1', layerByLayer, 40));
    final controller = PracticeController(
      nextScramble: () => CubeScramble.parse('R U'),
      repository: repository,
      sessionStore: sessionStore,
      now: () => DateTime.utc(2026, 10, 28),
    );

    await controller.initialize();

    expect(controller.selectedSession.id, speed.id);
    expect(controller.solves.map((solve) => solve.id), ['speed-1', 'speed-2']);
    expect(controller.bestTime, const Duration(seconds: 15));

    controller.selectSession(layerByLayer.id);

    expect(controller.solves.single.id, 'lbl-1');
    expect(controller.bestTime, const Duration(seconds: 40));
    controller.dispose();
  });

  test('session deletion removes only that session and its solves', () async {
    final repository = MemorySolveHistoryRepository();
    final sessionStore = MemoryPracticeSessionStore();
    final speed = PracticeSession.defaultSession();
    final other = PracticeSession(
      id: 'other',
      name: 'Other',
      method: SolveMethodConfig.preset(SolveMethodPreset.twoLookCfop),
    );
    await sessionStore.save([speed, other], other.id);
    await repository.add(_solve('speed', speed, 10));
    await repository.add(_solve('other', other, 20));
    final controller = PracticeController(
      nextScramble: () => CubeScramble.parse('R U'),
      repository: repository,
      sessionStore: sessionStore,
    );
    await controller.initialize();

    controller.deleteSelectedSession();
    await controller.flushPersistence();

    expect(controller.sessions.map((session) => session.id), [speed.id]);
    expect(controller.solves.single.id, 'speed');
    expect((await repository.load()).map((solve) => solve.id), ['speed']);
    expect((await sessionStore.load())?.selectedId, speed.id);
    controller.dispose();
  });

  test('exports only the selected session and its rolling averages', () async {
    final repository = MemorySolveHistoryRepository();
    final sessionStore = MemoryPracticeSessionStore();
    final speed = PracticeSession.defaultSession();
    final other = PracticeSession(
      id: 'other',
      name: 'Other',
      method: speed.method,
    );
    await sessionStore.save([speed, other], speed.id);
    for (final session in [speed, other]) {
      for (var index = 1; index <= 5; index++) {
        await repository.add(_solve('${session.id}-$index', session, index));
      }
    }
    final controller = PracticeController(
      nextScramble: () => CubeScramble.parse('R U'),
      repository: repository,
      sessionStore: sessionStore,
    );
    addTearDown(controller.dispose);
    await controller.initialize();
    controller.selectSession(other.id);

    final export = controller.exportJson();
    controller.selectSession(speed.id);
    final payload = jsonDecode(await export) as Map<String, dynamic>;

    expect(payload['solves'], hasLength(5));
    expect(payload['averages'], hasLength(1));
    for (final entry in [
      ...payload['solves'] as List,
      ...payload['averages'] as List,
    ]) {
      expect(entry['session_id'], other.id);
    }
  });
}

SolveRecord _solve(String id, PracticeSession session, int seconds) =>
    SolveRecord(
      id: id,
      scramble: 'R U',
      elapsed: Duration(seconds: seconds),
      moveCount: 20,
      createdAt: DateTime.utc(2026, 10, 28).add(Duration(seconds: seconds)),
      sessionId: session.id,
      sessionName: session.name,
      method: session.method,
    );
