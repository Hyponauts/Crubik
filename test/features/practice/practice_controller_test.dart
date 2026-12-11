import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:crubik/features/cube/domain/cube_model.dart';
import 'package:crubik/features/cube/domain/smart_cube_event.dart';
import 'package:crubik/features/practice/application/practice_controller.dart';
import 'package:crubik/features/practice/domain/practice_session.dart';
import 'package:crubik/features/practice/domain/solve_analysis.dart';
import 'package:crubik/features/practice/domain/solve_average.dart';
import 'package:crubik/features/practice/domain/solve_method.dart';
import 'package:crubik/features/practice/domain/solve_record.dart';
import 'package:crubik/features/practice/domain/solve_recording.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/practice_controller_factory.dart';
import '../../support/practice_test_clock.dart';

void main() {
  test(
    'explicit abort saves an eligible DNF and the partial recording',
    () async {
      var now = DateTime.utc(2026, 12, 3);
      final clock = PracticeTestClock(wallTime: () => now);
      final repository = MemorySolveHistoryRepository();
      for (var index = 1; index <= 5; index++) {
        await repository.add(
          SolveRecord(
            id: 'old-$index',
            scramble: 'R',
            elapsed: Duration(seconds: 10 + index),
            moveCount: 0,
            createdAt: now.subtract(Duration(minutes: 6 - index)),
            outcome: index == 5 ? SolveOutcome.unknown : SolveOutcome.completed,
            isTimingReliable: index < 5,
          ),
        );
      }
      final practice = createTestPracticeController(
        repository: repository,
        now: () => now,
        clock: MonotonicSolveClock(clock),
        monotonicClock: clock,
        preInspectionDelay: Duration.zero,
      );
      addTearDown(practice.dispose);
      await practice.initialize();
      expect(practice.averagesFor(SolveAverageKind.ao5), isEmpty);
      expect(practice.lastTime, const Duration(seconds: 14));
      _prepareConnectedCube(practice, now);
      final scramble = practice.scramble.toString();
      now = now.add(const Duration(seconds: 1));
      practice.applyMove(
        CubeMove.parse('R'),
        fromSmartCube: true,
        recovered: true,
        hostTimestamp: clock.now,
      );
      final token = practice.activeSolveToken!;
      now = now.add(const Duration(seconds: 4));

      practice.abortSolve(token, saveAsDnf: true);
      practice.abortSolve(token, saveAsDnf: true);
      await practice.flushPersistence();

      final dnf = practice.solves.first;
      expect(practice.solves, hasLength(6));
      expect(dnf.outcome, SolveOutcome.dnf);
      expect(dnf.isTimingReliable, isFalse);
      expect(dnf.elapsed, const Duration(seconds: 4));
      expect(dnf.scramble, scramble);
      expect(dnf.inputSource, SolveInputSource.smartCube);
      expect(
        (await repository.loadRecording(dnf.id))!.moves.single.move.notation,
        'R',
      );
      final average = practice.averagesFor(SolveAverageKind.ao5).single;
      expect(average.endSolveId, dnf.id);
      expect(
        practice.windowForAverage(average)!.excludedWorst.single.id,
        dnf.id,
      );
      final exported = jsonDecode(await practice.exportJson()) as Map;
      final exportedDnf = (exported['solves'] as List).first as Map;
      expect(exportedDnf['outcome'], 'dnf');
      expect(exportedDnf['elapsed_ms'], isNull);
      expect(exportedDnf['recorded_elapsed_ms'], 4000);
    },
  );

  test(
    'reset rejects an active attempt and blocks starts while pending',
    () async {
      final controller = createTestPracticeController(
        preInspectionDelay: Duration.zero,
      );
      addTearDown(controller.dispose);
      controller.activateSmartCubeInput();
      controller.syncCubeState(CubeState.solved());
      final pending = Completer<void>();
      var resetCalls = 0;
      final reset = controller.resetCubeState(() {
        resetCalls++;
        return pending.future;
      });
      for (final move in controller.scramble.moves) {
        controller.applyMove(move, fromSmartCube: true);
      }
      expect(controller.attemptInProgress, isFalse);
      expect(controller.isResettingCubeState, isTrue);
      controller.syncCubeState(CubeState.solved());
      pending.complete();
      await reset;
      expect(controller.isResettingCubeState, isFalse);
      expect(controller.solves, isEmpty);
      for (final move in controller.scramble.moves) {
        controller.applyMove(move, fromSmartCube: true);
      }
      expect(controller.attemptInProgress, isTrue);
      await expectLater(
        controller.resetCubeState(() async {
          resetCalls++;
        }),
        throwsStateError,
      );
      expect(resetCalls, 1);
      controller.abortAttempt();
      await expectLater(
        controller.resetCubeState(() async {
          throw StateError('failed');
        }),
        throwsStateError,
      );
      expect(controller.isResettingCubeState, isFalse);
    },
  );
  test('round trips every solve input source through JSON', () {
    final sources = [
      ...SolveInputSource.values,
      SolveInputSource.fromSerializedValue('future_sensor'),
    ];

    for (var index = 0; index < sources.length; index++) {
      final source = sources[index];
      final result = SolveRecord(
        id: 'solve-$index',
        scramble: 'R U',
        elapsed: const Duration(seconds: 1),
        moveCount: index,
        createdAt: DateTime.utc(2026, 1, index + 1),
        inputSource: source,
      );
      final json = result.toJson();
      final restored = SolveRecord.fromJson(json);

      expect(json['input_source'], source.serializedValue);
      expect(restored.inputSource, source);
      expect(restored.toJson()['input_source'], source.serializedValue);
    }
  });

  test('stage timing averages respect the comparison window', () async {
    final repository = MemorySolveHistoryRepository();
    final createdAt = DateTime.utc(2026);
    for (var index = 0; index <= 101; index++) {
      final solve = SolveRecord(
        id: 'solve-$index',
        scramble: 'R U',
        elapsed: const Duration(seconds: 10),
        moveCount: 2,
        createdAt: createdAt.add(Duration(minutes: index)),
        outcome: index == 100 ? SolveOutcome.dnf : SolveOutcome.completed,
        isTimingReliable: index < 100,
      );
      await repository.add(solve);
      await repository.saveAnalysis(
        solve.id,
        SolveAnalysis(
          analyzerVersion: currentSolveAnalyzerVersion,
          method: SolveMethodConfig.preset(SolveMethodPreset.cfop),
          protocolFamily: 'test',
          createdAt: solve.createdAt,
          isComplete: true,
          stages: [
            SolveStageAnalysis(
              kind: SolveStageKind.cross,
              recognitionTime: Duration(milliseconds: index + 1),
              executionTime: Duration(milliseconds: (index + 1) * 2),
              totalTime: Duration(milliseconds: (index + 1) * 3),
              moves: [CubeMove.parse('R')],
              regripCount: 0,
              skipped: false,
            ),
          ],
        ),
      );
    }
    final controller = createTestPracticeController(repository: repository);
    addTearDown(controller.dispose);
    await controller.initialize();

    final averages = await controller.stageTimingAverages(
      sessionId: defaultPracticeSessionId,
    );

    final cross = averages[SolveStageKind.cross]!;
    expect(cross.sampleCount, 90);
    expect(
      cross.recognitionTime,
      const Duration(milliseconds: 51, microseconds: 500),
    );
    expect(cross.executionTime, const Duration(milliseconds: 103));

    final recent = await controller.stageTimingAverages(
      sessionId: defaultPracticeSessionId,
      maximumSolveCount: 3,
    );

    final recentCross = recent[SolveStageKind.cross]!;
    expect(recentCross.sampleCount, 2);
    expect(
      recentCross.recognitionTime,
      const Duration(milliseconds: 99, microseconds: 500),
    );
  });

  test('can be disposed while solve history is still loading', () async {
    final repository = _DelayedSolveHistoryRepository();
    final controller = createTestPracticeController(repository: repository);

    final initialization = controller.initialize();
    await repository.loadStarted.future;
    controller.dispose();
    repository.completeLoad();

    await expectLater(initialization, completes);
  });

  test('starts unselected and ignores manual practice actions', () {
    final controller = createTestPracticeController();
    final scramble = controller.scramble.toString();
    final facelets = controller.cubeState.facelets;

    controller.startSolve();
    controller.toggleTimer();
    controller.applyMove(CubeMove.parse('R'));
    controller.newScramble();

    expect(controller.inputMode, PracticeInputMode.unselected);
    expect(controller.primaryActionEnabled, isFalse);
    expect(controller.phase, PracticePhase.manualReady);
    expect(controller.attemptInProgress, isFalse);
    expect(controller.scramble.toString(), scramble);
    expect(controller.cubeState.facelets, facelets);
    expect(controller.currentMoves, isEmpty);
    expect(controller.solves, isEmpty);
    controller.dispose();
  });

  test('demo mode enables manual timing and virtual moves', () {
    final clock = PracticeTestClock();
    final controller = createTestPracticeController(
      clock: clock,
      preInspectionDelay: Duration.zero,
      scrambleGenerator: TestScrambleGenerator(random: Random(7)),
      monotonicClock: clock,
    );

    controller.activateDemoInput();
    final completedScramble = controller.scramble.toString();
    controller.startSolve();
    controller.applyMove(CubeMove.parse('R'));
    clock.value = const Duration(seconds: 12);
    controller.stopSolve();

    expect(controller.inputMode, PracticeInputMode.demo);
    expect(controller.solves.single.elapsed, const Duration(seconds: 12));
    expect(controller.solves.single.moveCount, 1);
    expect(controller.solves.single.inputSource, SolveInputSource.manual);
    expect(controller.solves.single.scramble, completedScramble);
    expect(controller.pendingSolveReview, same(controller.solves.single));
    expect(controller.scramble.toString(), isNot(completedScramble));
    expect(controller.phase, PracticePhase.manualReady);
    expect(controller.elapsed, Duration.zero);

    final nextScramble = controller.scramble.toString();
    final nextCubeState = controller.cubeState.facelets;
    var continuationNotifications = 0;
    controller.addListener(() => continuationNotifications++);
    controller.continueAfterSolve();

    expect(controller.pendingSolveReview, isNull);
    expect(controller.scramble.toString(), nextScramble);
    expect(controller.cubeState.facelets, nextCubeState);
    expect(controller.phase, PracticePhase.manualReady);
    expect(continuationNotifications, 1);

    controller.continueAfterSolve();
    expect(continuationNotifications, 1);
    controller.dispose();
  });

  test('completed solve counts two equal quarter turns as one turn', () {
    final clock = PracticeTestClock();
    final controller = createTestPracticeController(
      clock: clock,
      preInspectionDelay: Duration.zero,
      monotonicClock: clock,
    )..activateDemoInput();
    addTearDown(controller.dispose);

    controller.startSolve();
    controller.applyMove(CubeMove.parse('B'));
    controller.applyMove(CubeMove.parse('B'));
    expect(controller.currentMoves.map((move) => move.notation), ['B', 'B']);

    clock.value = const Duration(seconds: 2);
    controller.stopSolve();

    expect(controller.solves.single.moveCount, 1);
    expect(controller.solves.single.turnsPerSecond, 0.5);
  });

  test(
    'demo mode shares readiness, inspection, and first-move timing',
    () async {
      var now = DateTime.utc(2026);
      final clock = PracticeTestClock(wallTime: () => now);
      final controller = createTestPracticeController(
        clock: clock,
        now: () => now,
        monotonicClock: clock,
      );
      controller.activateDemoInput();
      final scrambledFacelets = controller.cubeState.facelets;

      controller.startSolve();

      expect(controller.phase, PracticePhase.inspectionDelay);
      expect(controller.attemptInProgress, isTrue);
      expect(controller.primaryActionEnabled, isTrue);
      expect(
        controller.preInspectionRemaining,
        PracticeController.defaultPreInspectionDelay,
      );
      controller.applyMove(CubeMove.parse('R'));
      expect(controller.cubeState.facelets, scrambledFacelets);
      expect(controller.currentMoves, isEmpty);
      expect(controller.cubeMoveRevision, 0);

      now = now.add(PracticeController.defaultPreInspectionDelay);
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(controller.phase, PracticePhase.inspection);
      expect(controller.attemptInProgress, isTrue);

      now = now.add(const Duration(seconds: 4));
      controller.applyMove(
        CubeMove.parse('R'),
        hostTimestamp: _hostTimestamp(now),
      );

      expect(controller.phase, PracticePhase.solving);
      expect(controller.attemptInProgress, isTrue);
      expect(controller.currentMoves, [CubeMove.parse('R')]);
      clock.value = const Duration(seconds: 8);
      controller.stopSolve();
      expect(controller.attemptInProgress, isFalse);
      expect(
        controller.solves.single.inspectionElapsed,
        const Duration(seconds: 4),
      );
      expect(
        controller.solves.single.startTrigger,
        SolveStartTrigger.firstMove,
      );
      controller.dispose();
    },
  );

  test('demo readiness can be aborted from the primary action', () {
    final controller = createTestPracticeController()..activateDemoInput();
    final scrambledFacelets = controller.cubeState.facelets;
    controller.startSolve();

    controller.toggleTimer();

    expect(controller.phase, PracticePhase.manualReady);
    expect(controller.cubeState.facelets, scrambledFacelets);
    expect(controller.solves, isEmpty);
    controller.dispose();
  });

  test(
    'demo inspection timeout starts solving with timeout metadata',
    () async {
      final controller = createTestPracticeController(
        preInspectionDelay: Duration.zero,
        inspectionDuration: const Duration(milliseconds: 20),
      );
      controller.activateDemoInput();
      controller.startSolve();

      await Future<void>.delayed(const Duration(milliseconds: 80));

      expect(controller.phase, PracticePhase.solving);
      controller.stopSolve();
      expect(
        controller.solves.single.inspectionElapsed,
        const Duration(milliseconds: 20),
      );
      expect(
        controller.solves.single.startTrigger,
        SolveStartTrigger.inspectionTimeout,
      );
      controller.dispose();
    },
  );

  test('aborting a demo attempt restores the current scramble', () {
    final controller = createTestPracticeController(
      preInspectionDelay: Duration.zero,
    );
    controller.activateDemoInput();
    final scrambledFacelets = controller.cubeState.facelets;
    controller.startSolve();
    controller.applyMove(CubeMove.parse('R'));

    expect(controller.cubeState.facelets, isNot(scrambledFacelets));
    controller.abortAttempt();

    expect(controller.phase, PracticePhase.manualReady);
    expect(controller.cubeState.facelets, scrambledFacelets);
    expect(controller.currentMoves, isEmpty);
    expect(controller.solves, isEmpty);
    controller.dispose();
  });

  test('timer ticks do not emit structural practice changes', () async {
    final controller = createTestPracticeController();
    controller.activateDemoInput();
    var structuralChanges = 0;
    var clockTicks = 0;
    void countStructuralChange() => structuralChanges++;
    void countClockTick() => clockTicks++;
    controller.addListener(countStructuralChange);
    controller.clockTicks.addListener(countClockTick);

    controller.startSolve();
    structuralChanges = 0;
    clockTicks = 0;
    await Future<void>.delayed(const Duration(milliseconds: 100));

    expect(clockTicks, greaterThan(0));
    expect(structuralChanges, 0);

    controller.abortAttempt();
    controller.removeListener(countStructuralChange);
    controller.clockTicks.removeListener(countClockTick);
    controller.dispose();
  });

  test('leaving demo cancels an unsaved attempt and returns unselected', () {
    final clock = PracticeTestClock();
    final controller = createTestPracticeController(
      clock: clock,
      monotonicClock: clock,
    );
    controller.activateDemoInput();
    controller.startSolve();
    clock.value = const Duration(seconds: 5);
    controller.applyMove(CubeMove.parse('R'));

    controller.clearDemoInput();

    expect(controller.inputMode, PracticeInputMode.unselected);
    expect(controller.phase, PracticePhase.manualReady);
    expect(controller.elapsed, Duration.zero);
    expect(controller.currentMoves, isEmpty);
    expect(controller.solves, isEmpty);
    expect(controller.primaryActionEnabled, isFalse);
    controller.dispose();
  });

  test('records a manual solve and calculates basic statistics', () {
    var timestamp = DateTime.utc(2026, 1, 1);
    final clock = PracticeTestClock(wallTime: () => timestamp);
    final controller = createTestPracticeController(
      clock: clock,
      now: () => timestamp,
      preInspectionDelay: Duration.zero,
      monotonicClock: clock,
    );
    controller.activateDemoInput();

    for (final seconds in [12, 10, 15, 11, 13]) {
      controller.startSolve();
      controller.applyMove(CubeMove.parse('R'));
      clock.value = Duration(seconds: seconds);
      controller.stopSolve();
      timestamp = timestamp.add(const Duration(seconds: 1));
    }

    expect(controller.solves, hasLength(5));
    expect(controller.bestTime, const Duration(seconds: 10));
    expect(controller.sessionAverage, const Duration(milliseconds: 12200));
    expect(controller.averageOfFive, const Duration(seconds: 12));
    expect(controller.solves.first.moveCount, 1);
    expect(controller.solves.first.startTrigger, SolveStartTrigger.firstMove);
    expect(controller.solves.first.inspectionElapsed, Duration.zero);

    controller.dispose();
  });

  test('new scramble preserves a pending solve review', () {
    final clock = PracticeTestClock();
    final controller = createTestPracticeController(
      clock: clock,
      preInspectionDelay: Duration.zero,
      scrambleGenerator: TestScrambleGenerator(random: Random(7)),
      monotonicClock: clock,
    );
    controller.activateDemoInput();
    controller.startSolve();
    controller.applyMove(CubeMove.parse('R'));
    controller.stopSolve();
    final review = controller.pendingSolveReview;
    final preparedScramble = controller.scramble.toString();

    controller.newScramble();

    expect(controller.phase, PracticePhase.manualReady);
    expect(controller.currentMoves, isEmpty);
    expect(controller.scramble.toString(), isNot(preparedScramble));
    expect(controller.elapsed, Duration.zero);
    expect(controller.pendingSolveReview, same(review));

    controller.startSolve();
    expect(controller.pendingSolveReview, isNull);

    controller.dispose();
  });

  test('deleting the reviewed solve clears the finish review', () {
    final controller = createTestPracticeController(
      preInspectionDelay: Duration.zero,
    );
    controller.activateDemoInput();
    controller.startSolve();
    controller.applyMove(CubeMove.parse('R'));
    controller.stopSolve();
    final reviewedSolve = controller.pendingSolveReview!;

    controller.deleteSolve(reviewedSolve.id);

    expect(controller.solves, isEmpty);
    expect(controller.pendingSolveReview, isNull);
    controller.dispose();
  });

  test('publishes monotonic move metadata only for applied moves', () {
    final controller = createTestPracticeController(
      preInspectionDelay: Duration.zero,
    );
    controller.activateDemoInput();

    expect(controller.lastAppliedMove, isNull);
    expect(controller.cubeMoveRevision, 0);

    controller.syncCubeState(CubeState.solved());
    expect(controller.cubeMoveRevision, 0);

    controller.applyMove(CubeMove.parse('R'));
    expect(controller.lastAppliedMove, isNull);
    expect(controller.cubeMoveRevision, 0);

    controller.startSolve();
    controller.applyMove(CubeMove.parse('R'));
    expect(controller.lastAppliedMove, CubeMove.parse('R'));
    expect(controller.cubeMoveRevision, 1);

    controller.applyMove(CubeMove.parse("U'"));
    expect(controller.lastAppliedMove, CubeMove.parse("U'"));
    expect(controller.cubeMoveRevision, 2);

    controller.dispose();
  });

  test(
    'exports version 6 solve history while retaining manual metadata',
    () async {
      final exportedAt = DateTime.utc(2026, 1, 1, 12);
      final clock = PracticeTestClock(wallTime: () => exportedAt);
      final controller = createTestPracticeController(
        clock: clock,
        now: () => exportedAt,
        preInspectionDelay: Duration.zero,
        monotonicClock: clock,
      );
      controller.activateDemoInput();

      controller.startSolve();
      controller.applyMove(CubeMove.parse('R'));
      clock.value = const Duration(milliseconds: 12345);
      controller.stopSolve(inputSource: SolveInputSource.manual);

      final payload =
          jsonDecode(await controller.exportJson()) as Map<String, Object?>;
      final solves = payload['solves']! as List<Object?>;
      final solve = solves.single! as Map<String, Object?>;

      expect(payload['format'], 'crubik-solve-history');
      expect(payload['version'], 6);
      expect(solve['elapsed_ms'], 12345);
      expect(solve['move_count'], 1);
      expect(solve['input_source'], 'manual');
      expect(solve['start_trigger'], 'first_move');
      expect(solve['inspection_elapsed_ms'], 0);
      expect(solve['scramble'], isNotEmpty);
      expect(solve, isNot(contains('recording')));

      controller.dispose();
    },
  );

  test(
    'preserves the physical state when a smart cube gets a new scramble',
    () {
      final controller = createTestPracticeController();
      final physicalState = CubeState.solved()..apply(CubeMove.parse('R'));
      controller.activateSmartCubeInput();
      controller.syncCubeState(physicalState);

      controller.newScramble();

      expect(controller.cubeState.facelets, physicalState.facelets);
      expect(controller.phase, PracticePhase.needsSolvedCube);
      controller.dispose();
    },
  );

  test('connected cube waits for state and requires a solved baseline', () {
    final controller = createTestPracticeController();

    controller.activateSmartCubeInput();
    expect(controller.phase, PracticePhase.awaitingCubeState);
    expect(controller.primaryActionEnabled, isFalse);

    controller.syncCubeState(CubeState.solved()..apply(CubeMove.parse('R')));
    expect(controller.phase, PracticePhase.needsSolvedCube);

    controller.syncCubeState(CubeState.solved());
    expect(controller.phase, PracticePhase.scrambling);
    expect(controller.scrambleGuidance, controller.scramble.moves);

    controller.dispose();
  });

  test('wrong turns create a corrective route to the exact target', () {
    final controller = createTestPracticeController(
      scrambleGenerator: TestScrambleGenerator(random: Random(7)),
    );
    controller.activateSmartCubeInput();
    controller.syncCubeState(CubeState.solved());

    final first = controller.scramble.moves.first;
    final wrongFace = first.face == CubeFace.up ? CubeFace.right : CubeFace.up;
    controller.applyMove(
      CubeMove(wrongFace),
      fromSmartCube: true,
      hostTimestamp: Duration.zero,
    );

    expect(controller.guidanceIsCorrection, isTrue);
    expect(controller.completedScrambleMoveCount, 0);
    final corrected = controller.cubeState.copy()
      ..applyAll(controller.scrambleGuidance);
    final target = CubeState.solved()..applyAll(controller.scramble.moves);
    expect(corrected.facelets, target.facelets);

    for (final move in [...controller.scrambleGuidance]) {
      controller.applyMove(
        move,
        fromSmartCube: true,
        hostTimestamp: Duration.zero,
      );
    }

    expect(controller.phase, PracticePhase.inspectionDelay);
    expect(
      controller.completedScrambleMoveCount,
      controller.scramble.moves.length,
    );
    expect(controller.currentMoves, isEmpty);
    controller.dispose();
  });

  test('recovery moves stay ahead of the original suffix and replan live', () {
    final controller = createTestPracticeController(
      scrambleGenerator: TestScrambleGenerator(random: Random(7)),
    );
    final occurredAt = DateTime.utc(2026);
    controller.activateSmartCubeInput();
    controller.syncCubeState(CubeState.solved());

    final first = controller.scramble.moves.first;
    final expectedNext = controller.scramble.moves[1];
    controller.applyMove(
      first,
      fromSmartCube: true,
      hostTimestamp: _hostTimestamp(occurredAt),
    );

    final wrongFace = CubeFace.values.firstWhere(
      (face) => face != first.face && face != expectedNext.face,
    );
    final secondWrongFace = CubeFace.values.firstWhere(
      (face) =>
          face != first.face && face != expectedNext.face && face != wrongFace,
    );
    final wrong = CubeMove(wrongFace);
    final secondWrong = CubeMove(secondWrongFace);
    controller.applyMove(
      wrong,
      fromSmartCube: true,
      hostTimestamp: _hostTimestamp(occurredAt),
    );
    controller.applyMove(
      secondWrong,
      fromSmartCube: true,
      hostTimestamp: _hostTimestamp(occurredAt),
    );

    expect(controller.completedScrambleMoveCount, 1);
    expect(controller.scrambleRecoveryMoves, [
      secondWrong.inverse,
      wrong.inverse,
    ]);
    expect(controller.scrambleGuidance, [
      secondWrong.inverse,
      wrong.inverse,
      ...controller.scramble.moves.skip(1),
    ]);
    expect(
      () => controller.scrambleRecoveryMoves.add(CubeMove.parse('R')),
      throwsUnsupportedError,
    );

    controller.applyMove(
      secondWrong.inverse,
      fromSmartCube: true,
      hostTimestamp: _hostTimestamp(occurredAt),
    );
    expect(controller.scrambleRecoveryMoves, [wrong.inverse]);

    final replanningFace = CubeFace.values.firstWhere(
      (face) => face != first.face && face != wrongFace,
    );
    final replanningWrong = CubeMove(replanningFace);
    controller.applyMove(
      replanningWrong,
      fromSmartCube: true,
      hostTimestamp: _hostTimestamp(occurredAt),
    );
    expect(controller.scrambleRecoveryMoves, [
      replanningWrong.inverse,
      wrong.inverse,
    ]);

    for (final move in [...controller.scrambleRecoveryMoves]) {
      controller.applyMove(
        move,
        fromSmartCube: true,
        hostTimestamp: _hostTimestamp(occurredAt),
      );
    }
    expect(controller.scrambleRecoveryMoves, isEmpty);
    expect(controller.guidanceIsCorrection, isFalse);
    expect(controller.nextScrambleMove, expectedNext);

    for (final move in [...controller.scrambleGuidance]) {
      controller.applyMove(
        move,
        fromSmartCube: true,
        hostTimestamp: _hostTimestamp(occurredAt),
      );
    }
    expect(controller.phase, PracticePhase.inspectionDelay);
    final target = CubeState.solved()..applyAll(controller.scramble.moves);
    expect(controller.cubeState.facelets, target.facelets);
    controller.dispose();
  });

  test('same-face recovery does not merge with the original next move', () {
    final controller = createTestPracticeController(
      scrambleGenerator: TestScrambleGenerator(random: Random(7)),
    );
    final occurredAt = DateTime.utc(2026);
    controller.activateSmartCubeInput();
    controller.syncCubeState(CubeState.solved());

    final expectedIndex = controller.scramble.moves.indexWhere(
      (move) => move.turns != 2,
    );
    expect(expectedIndex, isNonNegative);
    for (final move in controller.scramble.moves.take(expectedIndex)) {
      controller.applyMove(
        move,
        fromSmartCube: true,
        hostTimestamp: _hostTimestamp(occurredAt),
      );
    }
    final expected = controller.scramble.moves[expectedIndex];
    controller.applyMove(
      expected.inverse,
      fromSmartCube: true,
      hostTimestamp: _hostTimestamp(occurredAt),
    );

    expect(controller.scrambleRecoveryMoves, [expected]);
    expect(controller.scrambleGuidance.take(2), [expected, expected]);

    controller.applyMove(
      expected,
      fromSmartCube: true,
      hostTimestamp: _hostTimestamp(occurredAt),
    );
    expect(controller.scrambleRecoveryMoves, isEmpty);
    expect(controller.guidanceIsCorrection, isFalse);
    expect(controller.nextScrambleMove, expected);
    controller.dispose();
  });

  for (final (label, prefix, loop, completed, partial, recovery) in [
    ('solved baseline', '', "U D U' D'", 0, 0, ''),
    (
      'six sexy moves after two scramble moves',
      'F2 U',
      List.filled(6, "U R U' R'").join(' '),
      2,
      0,
      '',
    ),
    ('during an unfinished half-turn', 'F', "U D U' D'", 0, 1, ''),
    ('after an earlier wrong turn', 'F2 U L', "U D U' D'", 2, 0, "L'"),
  ]) {
    test('closed scramble detour: $label', () {
      final controller = PracticeController(
        nextScramble: () => CubeScramble.parse("F2 U R2 D'"),
      );
      addTearDown(controller.dispose);
      controller.activateSmartCubeInput();
      controller.syncCubeState(CubeState.solved());
      void turn(CubeMove move) =>
          controller.applyMove(move, fromSmartCube: true);

      for (final move in CubeScramble.parse(prefix).moves) {
        turn(move);
      }
      final stateBeforeLoop = controller.cubeState.facelets;
      final guidanceBeforeLoop = controller.scrambleGuidance;
      final detour = CubeScramble.parse(loop).moves;
      turn(detour.first);
      expect(controller.guidanceIsCorrection, isTrue);
      for (final move in detour.skip(1)) {
        turn(move);
      }

      expect(controller.cubeState.facelets, stateBeforeLoop);
      expect(controller.phase, PracticePhase.scrambling);
      expect(controller.completedScrambleMoveCount, completed);
      expect(controller.partialScrambleMoveTurnCount, partial);
      expect(
        controller.scrambleRecoveryMoves,
        CubeScramble.parse(recovery).moves,
      );
      expect(controller.guidanceIsCorrection, recovery.isNotEmpty);
      expect(controller.scrambleGuidance, guidanceBeforeLoop);

      for (final move in controller.scrambleGuidance) {
        turn(move);
      }
      expect(controller.phase, PracticePhase.inspectionDelay);
    });
  }

  group('verified scramble checkpoints', () {
    CubeState faceletsFor(String notation) =>
        CubeState.solved()..applyAll(CubeScramble.parse(notation).moves);

    PracticeController start(String scramble, {bool syncSolved = true}) {
      final controller = PracticeController(
        nextScramble: () => CubeScramble.parse(scramble),
      );
      addTearDown(controller.dispose);
      controller.activateSmartCubeInput();
      if (syncSolved) controller.syncCubeState(CubeState.solved());
      return controller;
    }

    void turn(PracticeController controller, String notation) {
      for (final move in CubeScramble.parse(notation).moves) {
        controller.applyMove(move, fromSmartCube: true);
      }
    }

    for (final prefix in ["F U D U' D'", "U D U' D'", "F U U'"]) {
      test('following $prefix does not cut the prescribed loop', () {
        final controller = start('$prefix R2');
        final moves = CubeScramble.parse(prefix).moves;
        for (final (index, move) in moves.indexed) {
          controller.applyMove(move, fromSmartCube: true);
          expect(controller.completedScrambleMoveCount, index + 1);
          expect(controller.guidanceIsCorrection, isFalse);
        }
        expect(controller.scrambleGuidance, CubeScramble.parse('R2').moves);
        turn(controller, 'R2');
        expect(controller.phase, PracticePhase.inspectionDelay);
      });
    }

    test('a later verified prefix survives a rollback', () {
      final controller = start('R U D F');
      turn(controller, "R U D U' D'");
      expect(controller.cubeState.facelets, faceletsFor('R').facelets);
      expect(controller.completedScrambleMoveCount, 1);

      turn(controller, 'D U');
      expect(controller.cubeState.facelets, faceletsFor('R U D').facelets);
      expect(controller.completedScrambleMoveCount, 3);
      expect(controller.scrambleRecoveryMoves, isEmpty);
      expect(controller.scrambleGuidance, CubeScramble.parse('F').moves);
    });

    for (final (prefix, completed) in [("F U U'", 3), ("F2 F'", 2)]) {
      test(
        'restores the furthest verified prefix after revisiting $prefix',
        () {
          final controller = start('$prefix R2');
          turn(controller, prefix);
          final verifiedFacelets = controller.cubeState.facelets;
          expect(controller.completedScrambleMoveCount, completed);

          turn(controller, "F'");
          expect(controller.cubeState.isSolved, isTrue);
          expect(controller.completedScrambleMoveCount, 0);

          turn(controller, 'F');
          expect(controller.cubeState.facelets, verifiedFacelets);
          expect(controller.completedScrambleMoveCount, completed);
          expect(controller.partialScrambleMoveTurnCount, 0);
          expect(controller.scrambleRecoveryMoves, isEmpty);
          expect(controller.scrambleGuidance, CubeScramble.parse('R2').moves);
          turn(controller, 'R2');
          expect(controller.phase, PracticePhase.inspectionDelay);
        },
      );
    }

    for (final initialSnapshot in [false, true]) {
      test(
        'can leave and return to the target (snapshot: $initialSnapshot)',
        () {
          final controller = start('U R2 F', syncSolved: !initialSnapshot);
          if (initialSnapshot) {
            controller.syncCubeState(faceletsFor('U R2 F'));
          } else {
            turn(controller, 'U R2 F');
          }
          expect(controller.phase, PracticePhase.inspectionDelay);

          turn(controller, 'U');
          expect(controller.phase, PracticePhase.scrambling);
          expect(controller.completedScrambleMoveCount, 3);
          expect(controller.scrambleGuidance, CubeScramble.parse("U'").moves);
          expect(controller.currentMoves, isEmpty);

          turn(controller, "U'");
          expect(controller.phase, PracticePhase.inspectionDelay);
          expect(controller.currentMoves, isEmpty);
        },
      );
    }

    test('can close a detour after reconnecting to its exact position', () {
      final controller = start('F R2');
      turn(controller, 'F U');
      controller.markSmartCubeDisconnected();
      expect(controller.phase, PracticePhase.awaitingCubeState);

      controller.syncCubeState(faceletsFor('F U'));
      expect(controller.phase, PracticePhase.scrambling);
      expect(controller.scrambleRecoveryMoves, CubeScramble.parse("U'").moves);
      turn(controller, "D U' D'");
      expect(controller.completedScrambleMoveCount, 1);
      expect(controller.scrambleRecoveryMoves, isEmpty);
      expect(controller.scrambleGuidance, CubeScramble.parse('R2').moves);
    });

    test('reconnect preserves a commuting move done ahead of its partner', () {
      final controller = start('U D2 F');
      turn(controller, 'D2');
      controller.markSmartCubeDisconnected();

      controller.syncCubeState(faceletsFor('D2'));
      expect(controller.phase, PracticePhase.scrambling);
      expect(controller.completedScrambleMoveCount, 1);
      expect(controller.isScrambleMoveCompleted(1), isTrue);
      expect(controller.nextScrambleMoveIndex, 0);
      expect(controller.scrambleRecoveryMoves, isEmpty);

      turn(controller, 'U F');
      expect(controller.phase, PracticePhase.inspectionDelay);
      expect(controller.currentMoves, isEmpty);
    });

    test('a move from the next group still needs correction', () {
      final controller = start('U D2 F');

      turn(controller, 'D2 F');

      expect(controller.phase, PracticePhase.scrambling);
      expect(controller.completedScrambleMoveCount, 1);
      expect(controller.isScrambleMoveCompleted(1), isTrue);
      expect(controller.isScrambleMoveCompleted(2), isFalse);
      expect(controller.scrambleRecoveryMoves, CubeScramble.parse("F'").moves);
      expect(controller.currentMoves, isEmpty);

      turn(controller, "F' U F");
      expect(controller.phase, PracticePhase.inspectionDelay);
    });

    for (final samePosition in [false, true]) {
      test(
        'checks the tracked position at reconnect (match: $samePosition)',
        () {
          final controller = start('R U F');
          turn(controller, 'R');
          controller.markSmartCubeDisconnected();
          controller.handleSmartCubeEvent(
            SmartCubeMoveEvent(
              move: CubeMove.parse('L'),
              serial: 2,
              receivedAt: DateTime.utc(2026),
              hostTimestamp: const Duration(seconds: 1),
              recovered: true,
            ),
          );
          expect(controller.phase, PracticePhase.awaitingCubeState);

          controller.syncCubeState(faceletsFor(samePosition ? 'R' : 'R L'));
          if (samePosition) {
            expect(controller.phase, PracticePhase.scrambling);
            expect(controller.completedScrambleMoveCount, 1);
            expect(
              controller.scrambleGuidance,
              CubeScramble.parse('U F').moves,
            );
          } else {
            expect(controller.phase, PracticePhase.needsSolvedCube);
            expect(controller.completedScrambleMoveCount, 0);
            expect(controller.scrambleGuidance, isEmpty);
          }
        },
      );
    }
  });

  test('authoritative state changes discard old scramble checkpoints', () {
    final controller = PracticeController(
      nextScramble: () => CubeScramble.parse("R U"),
    );
    addTearDown(controller.dispose);
    controller.activateSmartCubeInput();
    controller.syncCubeState(CubeState.solved());
    void turn(String notation) =>
        controller.applyMove(CubeMove.parse(notation), fromSmartCube: true);

    turn('R');
    turn('U');
    expect(controller.phase, PracticePhase.inspectionDelay);
    controller.syncCubeState(CubeState.solved()..apply(CubeMove.parse('F')));
    expect(controller.phase, PracticePhase.needsSolvedCube);
    turn("F'");
    expect(controller.phase, PracticePhase.scrambling);
    controller.syncCubeState(CubeState.solved());
    expect(controller.completedScrambleMoveCount, 0);
    expect(controller.scrambleGuidance, controller.scramble.moves);

    turn('R');
    turn('U');
    expect(controller.phase, PracticePhase.inspectionDelay);
  });

  test('either turn direction satisfies a double-turn scramble move', () {
    for (final quarterTurns in [1, 3]) {
      final controller = createTestPracticeController(
        scrambleGenerator: TestScrambleGenerator(random: Random(7)),
      );
      controller.activateSmartCubeInput();
      controller.syncCubeState(CubeState.solved());
      var splitDoubleTurn = false;

      for (final move in controller.scramble.moves) {
        if (!splitDoubleTurn && move.turns == 2) {
          splitDoubleTurn = true;
          final completedBeforeDoubleTurn =
              controller.completedScrambleMoveCount;
          final quarterMove = CubeMove(move.face, turns: quarterTurns);
          controller.applyMove(
            quarterMove,
            fromSmartCube: true,
            hostTimestamp: Duration.zero,
          );
          expect(controller.guidanceIsCorrection, isFalse);
          expect(controller.nextScrambleMove, quarterMove);
          expect(
            controller.completedScrambleMoveCount,
            completedBeforeDoubleTurn,
          );
          expect(controller.partialScrambleMoveTurnCount, 1);
          controller.applyMove(
            quarterMove,
            fromSmartCube: true,
            hostTimestamp: Duration.zero,
          );
          expect(
            controller.completedScrambleMoveCount,
            completedBeforeDoubleTurn + 1,
          );
          expect(controller.partialScrambleMoveTurnCount, 0);
        } else {
          controller.applyMove(
            move,
            fromSmartCube: true,
            hostTimestamp: Duration.zero,
          );
        }
      }

      expect(splitDoubleTurn, isTrue);
      expect(controller.phase, PracticePhase.inspectionDelay);
      controller.dispose();
    }
  });

  test('double turns accept either direction on every cube face', () {
    for (final face in CubeFace.values) {
      for (final quarterTurns in [1, 3]) {
        final controller = createTestPracticeController(
          scrambleGenerator: TestScrambleGenerator(
            random: _FaceFirstDoubleTurnRandom(face),
          ),
        );
        controller.activateSmartCubeInput();
        controller.syncCubeState(CubeState.solved());

        final doubleTurn = controller.scramble.moves.first;
        expect(doubleTurn, CubeMove(face, turns: 2));
        final quarterMove = CubeMove(face, turns: quarterTurns);

        controller.applyMove(
          quarterMove,
          fromSmartCube: true,
          hostTimestamp: Duration.zero,
        );

        expect(
          controller.guidanceIsCorrection,
          isFalse,
          reason: '${doubleTurn.notation} must accept $quarterMove first',
        );
        expect(controller.partialScrambleMoveTurnCount, 1);
        expect(controller.nextScrambleMove, quarterMove);

        controller.applyMove(
          quarterMove,
          fromSmartCube: true,
          hostTimestamp: Duration.zero,
        );

        expect(controller.completedScrambleMoveCount, 1);
        expect(controller.partialScrambleMoveTurnCount, 0);
        expect(controller.guidanceIsCorrection, isFalse);
        controller.dispose();
      }
    }
  });

  test('verified scramble waits three seconds before inspection', () {
    var now = DateTime.utc(2026);
    final controller = createTestPracticeController(
      scrambleGenerator: TestScrambleGenerator(random: Random(7)),
      now: () => now,
      monotonicClock: PracticeTestClock(wallTime: () => now),
    );

    _matchConnectedScramble(controller, now);

    expect(controller.phase, PracticePhase.inspectionDelay);
    expect(
      controller.preInspectionRemaining,
      PracticeController.defaultPreInspectionDelay,
    );

    now = now.add(const Duration(seconds: 1));
    controller.applyMove(
      CubeMove.parse('R'),
      fromSmartCube: true,
      hostTimestamp: _hostTimestamp(now),
    );
    expect(controller.phase, PracticePhase.scrambling);
    controller.applyMove(
      CubeMove.parse("R'"),
      fromSmartCube: true,
      hostTimestamp: _hostTimestamp(now),
    );

    expect(controller.phase, PracticePhase.inspectionDelay);
    expect(
      controller.preInspectionRemaining,
      PracticeController.defaultPreInspectionDelay,
    );
    controller.dispose();
  });

  test('pre-inspection delay automatically enters inspection', () async {
    final controller = createTestPracticeController(
      scrambleGenerator: TestScrambleGenerator(random: Random(7)),
      preInspectionDelay: const Duration(milliseconds: 20),
      inspectionDuration: const Duration(days: 1),
    );
    _matchConnectedScramble(controller, DateTime.now());

    await Future<void>.delayed(const Duration(milliseconds: 80));

    expect(controller.phase, PracticePhase.inspection);
    controller.dispose();
  });

  test('mismatching authoritative resync requires a solved cube', () {
    final controller = createTestPracticeController(
      scrambleGenerator: TestScrambleGenerator(random: Random(7)),
    );
    controller.activateSmartCubeInput();
    controller.syncCubeState(CubeState.solved());
    controller.applyMove(
      controller.scramble.moves.first,
      fromSmartCube: true,
      hostTimestamp: Duration.zero,
    );

    final unexpected = CubeState.solved()
      ..apply(CubeMove(controller.scramble.moves.first.face.inverseFace));
    controller.syncCubeState(unexpected);

    expect(controller.phase, PracticePhase.needsSolvedCube);
    expect(controller.scrambleGuidance, isEmpty);
    controller.dispose();
  });

  test('first inspection move starts timing and is captured', () {
    var now = DateTime.utc(2026);
    final clock = PracticeTestClock(wallTime: () => now);
    final controller = createTestPracticeController(
      clock: clock,
      now: () => now,
      preInspectionDelay: Duration.zero,
      scrambleGenerator: TestScrambleGenerator(random: Random(7)),
      monotonicClock: clock,
    );
    _prepareConnectedCube(controller, now);
    final completedScramble = controller.scramble.toString();

    now = now.add(const Duration(seconds: 4));
    controller.applyMove(
      CubeMove.parse('R'),
      fromSmartCube: true,
      hostTimestamp: _hostTimestamp(now),
    );

    expect(controller.phase, PracticePhase.solving);
    expect(controller.currentMoves, [CubeMove.parse('R')]);
    clock.value = const Duration(seconds: 8);
    controller.syncCubeState(
      CubeState.solved(),
      hostTimestamp: _hostTimestamp(now),
    );

    expect(controller.phase, PracticePhase.scrambling);
    expect(controller.cubeState.isSolved, isTrue);
    expect(controller.scramble.toString(), isNot(completedScramble));
    expect(controller.pendingSolveReview, same(controller.solves.single));
    expect(controller.pendingSolveReview!.scramble, completedScramble);
    expect(
      controller.solves.single.inspectionElapsed,
      const Duration(seconds: 4),
    );
    expect(controller.solves.single.startTrigger, SolveStartTrigger.firstMove);
    expect(controller.solves.single.moveCount, 1);

    for (final move in [...controller.scrambleGuidance]) {
      controller.applyMove(
        move,
        fromSmartCube: true,
        hostTimestamp: _hostTimestamp(now),
      );
    }
    expect(controller.phase, PracticePhase.inspection);
    expect(controller.pendingSolveReview, isNull);
    controller.dispose();
  });

  test(
    'a recovery timeout saves an interrupted attempt without inventing a DNF',
    () async {
      final now = DateTime.utc(2026);
      final clock = PracticeTestClock(wallTime: () => now);
      final controller = createTestPracticeController(
        clock: MonotonicSolveClock(clock),
        now: () => now,
        preInspectionDelay: Duration.zero,
        scrambleGenerator: TestScrambleGenerator(random: Random(7)),
        monotonicClock: clock,
      );
      addTearDown(controller.dispose);
      _prepareConnectedCube(controller, now);
      controller.applyMove(
        CubeMove.parse('R'),
        fromSmartCube: true,
        hostTimestamp: const Duration(seconds: 1),
      );
      expect(controller.phase, PracticePhase.solving);

      controller.handleSmartCubeEvent(
        SmartCubeDataGapEvent(
          reason: SmartCubeDataGapReason.missedMoves,
          receivedAt: now,
          hostTimestamp: const Duration(seconds: 2),
        ),
      );
      expect(controller.phase, PracticePhase.solving);

      controller.handleSmartCubeEvent(
        SmartCubeDataGapEvent(
          reason: SmartCubeDataGapReason.recoveryTimeout,
          receivedAt: now.add(const Duration(minutes: 2)),
          hostTimestamp: const Duration(minutes: 2, seconds: 1),
        ),
      );
      final solve = controller.solves.single;
      expect(solve.outcome, SolveOutcome.unknown);
      expect(solve.isTimingReliable, isFalse);
      expect(solve.timingIssues, {SolveTimingIssue.recoveryTimedOut});
      expect(solve.elapsedUpperBound, isNull);
      expect(solve.isAverageEligible, isFalse);
      expect(solve.hasRecording, isTrue);
      expect(controller.pendingSolveReview?.outcome, SolveOutcome.unknown);
      final export = jsonDecode(await controller.exportJson()) as Map;
      final recorded = (export['solves'] as List).single as Map;
      expect(recorded['elapsed_ms'], isNull);
      expect(recorded['recorded_elapsed_ms'], 120000);
      expect(recorded['outcome'], 'unknown');
      expect(recorded['timing_issues'], ['recovery_timed_out']);
      expect(recorded['recording'], isNotNull);
    },
  );

  test('an overdue inspection starts at the deadline', () {
    var now = DateTime.utc(2026);
    final clock = PracticeTestClock(wallTime: () => now);
    final controller = createTestPracticeController(
      clock: clock,
      now: () => now,
      preInspectionDelay: Duration.zero,
      monotonicClock: clock,
    );
    _prepareConnectedCube(controller, now);

    now = now.add(const Duration(seconds: 17));
    controller.applyMove(
      CubeMove.parse('R'),
      fromSmartCube: true,
      hostTimestamp: _hostTimestamp(now),
    );

    expect(controller.phase, PracticePhase.solving);
    expect(controller.elapsed, const Duration(seconds: 2));
    controller.syncCubeState(
      CubeState.solved(),
      hostTimestamp: _hostTimestamp(now),
    );
    expect(
      controller.solves.single.inspectionElapsed,
      PracticeController.defaultInspectionDuration,
    );
    expect(
      controller.solves.single.startTrigger,
      SolveStartTrigger.inspectionTimeout,
    );
    expect(controller.solves.single.elapsedUpperBound, isNull);
    controller.dispose();
  });

  for (final hasGap in [false, true]) {
    testWidgets(
      'bounds state-confirmed finish from timer deadline, gap=$hasGap',
      (tester) async {
        var now = DateTime.utc(2026);
        final clock = PracticeTestClock(wallTime: () => now);
        final controller = createTestPracticeController(
          clock: MonotonicSolveClock(clock),
          monotonicClock: clock,
          now: () => now,
          preInspectionDelay: Duration.zero,
        );
        addTearDown(controller.dispose);
        _prepareConnectedCube(controller, now);
        now = now.add(PracticeController.defaultInspectionDuration);
        await tester.pump(const Duration(milliseconds: 32));
        expect(controller.phase, PracticePhase.solving);

        const untilReport = Duration(seconds: 8, microseconds: 1);
        now = now.add(untilReport);
        if (hasGap) {
          controller.handleSmartCubeEvent(
            SmartCubeDataGapEvent(
              reason: SmartCubeDataGapReason.missedMoves,
              receivedAt: now,
              hostTimestamp: clock.now,
            ),
          );
        }
        controller.syncCubeState(CubeState.solved(), hostTimestamp: clock.now);

        final solve = controller.solves.single;
        expect(solve.outcome, SolveOutcome.completed);
        expect(solve.elapsedUpperBound, hasGap ? null : untilReport);
        expect(solve.isAverageEligible, isFalse);
        expect(solve.turnsPerSecond, isNull);
        expect(controller.lastTime, isNull);
        expect(controller.bestTime, isNull);
        expect(solve.toJson()['elapsed_ms'], isNull);
        expect(
          solve.toJson()['elapsed_upper_bound_us'],
          hasGap ? null : untilReport.inMicroseconds,
        );
      },
    );
  }

  test('inspection timeout automatically enters solving', () async {
    final clock = PracticeTestClock();
    final controller = createTestPracticeController(
      clock: clock,
      preInspectionDelay: Duration.zero,
      inspectionDuration: const Duration(milliseconds: 20),
      monotonicClock: clock,
    );
    _prepareConnectedCube(controller, DateTime.now());

    await Future<void>.delayed(const Duration(milliseconds: 80));

    expect(controller.phase, PracticePhase.solving);
    controller.syncCubeState(CubeState.solved());
    expect(
      controller.solves.single.startTrigger,
      SolveStartTrigger.inspectionTimeout,
    );
    controller.dispose();
  });

  test('changed state packet during inspection starts the solve', () {
    var now = DateTime.utc(2026);
    final controller = createTestPracticeController(
      now: () => now,
      preInspectionDelay: Duration.zero,
      monotonicClock: PracticeTestClock(wallTime: () => now),
    );
    _prepareConnectedCube(controller, now);
    now = now.add(const Duration(seconds: 3));
    final changedState = controller.cubeState.copy()
      ..apply(CubeMove.parse('R'));

    controller.syncCubeState(changedState, hostTimestamp: _hostTimestamp(now));

    expect(controller.phase, PracticePhase.solving);
    expect(controller.currentMoves, isEmpty);
    controller.syncCubeState(
      CubeState.solved(),
      hostTimestamp: _hostTimestamp(now),
    );
    expect(controller.phase, PracticePhase.scrambling);
    expect(controller.pendingSolveReview, same(controller.solves.single));
    expect(
      controller.solves.single.inspectionElapsed,
      const Duration(seconds: 3),
    );
    expect(controller.solves.single.startTrigger, SolveStartTrigger.firstMove);
    controller.dispose();
  });

  test('smart cube move completion immediately prepares the next scramble', () {
    final now = DateTime.utc(2026);
    final clock = PracticeTestClock(wallTime: () => now);
    final controller = createTestPracticeController(
      clock: clock,
      now: () => now,
      preInspectionDelay: Duration.zero,
      scrambleGenerator: TestScrambleGenerator(random: Random(7)),
      monotonicClock: clock,
    );
    _prepareConnectedCube(controller, now);
    final completedScramble = controller.scramble.toString();
    final solution = [...controller.scramble.inverse.moves];

    for (final move in solution) {
      controller.applyMove(
        move,
        fromSmartCube: true,
        hostTimestamp: _hostTimestamp(now),
      );
    }

    expect(controller.phase, PracticePhase.scrambling);
    expect(controller.cubeState.isSolved, isTrue);
    expect(controller.currentMoves, isEmpty);
    expect(controller.scramble.toString(), isNot(completedScramble));
    expect(controller.solves.single.scramble, completedScramble);
    expect(controller.solves.single.moveCount, solution.length);
    expect(controller.solves.single.inputSource, SolveInputSource.smartCube);
    expect(controller.pendingSolveReview, same(controller.solves.single));

    final nextScramble = controller.scramble.toString();
    final nextGuidance = [...controller.scrambleGuidance];
    controller.continueAfterSolve();

    expect(controller.pendingSolveReview, isNull);
    expect(controller.phase, PracticePhase.scrambling);
    expect(controller.scramble.toString(), nextScramble);
    expect(controller.scrambleGuidance, nextGuidance);
    controller.dispose();
  });

  test('aborting a connected attempt does not save a solve', () {
    final controller = createTestPracticeController(
      preInspectionDelay: Duration.zero,
    );
    _prepareConnectedCube(controller, DateTime.now());

    controller.abortAttempt();

    expect(controller.solves, isEmpty);
    expect(controller.currentMoves, isEmpty);
    expect(controller.phase, PracticePhase.needsSolvedCube);
    controller.dispose();
  });

  test('disconnect preserves an active attempt for state-based completion', () {
    final clock = PracticeTestClock();
    final controller = createTestPracticeController(
      clock: clock,
      preInspectionDelay: Duration.zero,
      monotonicClock: clock,
    );
    final now = DateTime.utc(2026);
    _prepareConnectedCube(controller, now);
    controller.applyMove(
      CubeMove.parse('R'),
      fromSmartCube: true,
      hostTimestamp: _hostTimestamp(now),
    );
    clock.value = const Duration(seconds: 8);

    controller.markSmartCubeDisconnected();
    expect(controller.inputMode, PracticeInputMode.smartCube);
    expect(controller.phase, PracticePhase.solving);
    final faceletsBeforeReconnect = controller.cubeState.facelets;
    final moveCountBeforeReconnect = controller.currentMoves.length;
    controller.applyMove(CubeMove.parse('U'), fromSmartCube: true);
    expect(controller.cubeState.facelets, faceletsBeforeReconnect);
    expect(controller.currentMoves, hasLength(moveCountBeforeReconnect));
    controller.activateSmartCubeInput();
    controller.syncCubeState(
      CubeState.solved(),
      hostTimestamp: _hostTimestamp(now),
    );

    expect(controller.phase, PracticePhase.scrambling);
    expect(
      controller.solves.single.inputSource,
      SolveInputSource.smartCubeState,
    );
    expect(controller.pendingSolveReview, same(controller.solves.single));
    controller.dispose();
  });

  test(
    'a solved report at the reconnect deadline cannot finish the attempt',
    () {
      var now = DateTime.utc(2026);
      final clock = PracticeTestClock(wallTime: () => now);
      final controller = createTestPracticeController(
        clock: MonotonicSolveClock(clock),
        now: () => now,
        preInspectionDelay: Duration.zero,
        monotonicClock: clock,
      );
      addTearDown(controller.dispose);
      _prepareConnectedCube(controller, now);
      controller.applyMove(
        CubeMove.parse('R'),
        fromSmartCube: true,
        hostTimestamp: clock.now,
      );
      now = now.add(const Duration(seconds: 8));
      controller.markSmartCubeDisconnected();

      now = now.add(PracticeController.cubeReconnectWindow);
      controller.activateSmartCubeInput();
      controller.syncCubeState(CubeState.solved());

      final solve = controller.solves.single;
      expect(solve.outcome, SolveOutcome.unknown);
      expect(solve.timingIssues, {SolveTimingIssue.cubeReconnectTimedOut});
      expect(solve.elapsed, const Duration(seconds: 8));
      expect(solve.isAverageEligible, isFalse);
      expect(controller.isRecoveringCube, isFalse);
      expect(controller.cubeState.isSolved, isTrue);
    },
  );

  test('exposes async scramble preparation without a fallback', () async {
    final next = Completer<CubeScramble>();
    final controller = PracticeController(nextScramble: () => next.future);
    addTearDown(controller.dispose);

    expect(controller.hasScramble, isFalse);
    expect(controller.isPreparingScramble, isTrue);
    expect(controller.primaryActionEnabled, isFalse);

    next.complete(CubeScramble.parse('R U'));
    await next.future;
    await Future<void>.delayed(Duration.zero);

    expect(controller.hasScramble, isTrue);
    expect(controller.scramble.toString(), 'R U');
    expect(controller.isPreparingScramble, isFalse);
  });

  test('retries scramble preparation after a solver error', () async {
    var attempts = 0;
    final controller = PracticeController(
      nextScramble: () {
        if (attempts++ == 0) {
          return Future<CubeScramble>.error(StateError('solver failed'));
        }
        return CubeScramble.parse('R U');
      },
    );
    addTearDown(controller.dispose);
    await Future<void>.delayed(Duration.zero);

    expect(controller.hasScramble, isFalse);
    expect(controller.scramblePreparationError, isA<StateError>());

    controller.retryScramble();

    expect(controller.hasScramble, isTrue);
    expect(controller.scramble.toString(), 'R U');
    expect(controller.scramblePreparationError, isNull);
  });
}

void _prepareConnectedCube(PracticeController controller, DateTime occurredAt) {
  _matchConnectedScramble(controller, occurredAt);
  expect(controller.phase, PracticePhase.inspection);
}

void _matchConnectedScramble(
  PracticeController controller,
  DateTime occurredAt,
) {
  controller.activateSmartCubeInput();
  controller.syncCubeState(
    CubeState.solved(),
    hostTimestamp: _hostTimestamp(occurredAt),
  );
  for (final move in [...controller.scramble.moves]) {
    controller.applyMove(
      move,
      fromSmartCube: true,
      hostTimestamp: _hostTimestamp(occurredAt),
    );
  }
}

extension on CubeFace {
  CubeFace get inverseFace => switch (this) {
    CubeFace.up => CubeFace.down,
    CubeFace.right => CubeFace.left,
    CubeFace.front => CubeFace.back,
    CubeFace.down => CubeFace.up,
    CubeFace.left => CubeFace.right,
    CubeFace.back => CubeFace.front,
  };
}

final class _DelayedSolveHistoryRepository implements SolveHistoryRepository {
  final Completer<void> loadStarted = Completer<void>();
  final Completer<void> _loadGate = Completer<void>();

  void completeLoad() => _loadGate.complete();

  @override
  Future<List<SolveRecord>> load() async {
    loadStarted.complete();
    await _loadGate.future;
    return const [];
  }

  @override
  Future<void> add(SolveRecord solve, {SolveRecording? recording}) async {}

  @override
  Future<void> delete(String id) async {}

  @override
  Future<void> deleteSession(String sessionId) async {}

  @override
  Future<SolveRecording?> loadRecording(String solveId) async => null;
}

final class _FaceFirstDoubleTurnRandom implements Random {
  _FaceFirstDoubleTurnRandom(CubeFace firstFace) : _faceIndex = firstFace.index;

  int _faceIndex;

  @override
  bool nextBool() => false;

  @override
  double nextDouble() => 0.5;

  @override
  int nextInt(int max) {
    if (max == CubeFace.values.length) {
      return _faceIndex++ % CubeFace.values.length;
    }
    if (max == 3) return 1;
    return 0;
  }
}

Duration _hostTimestamp(DateTime timestamp) =>
    timestamp.difference(DateTime.utc(2026));
