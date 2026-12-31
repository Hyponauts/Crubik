import 'dart:async';
import 'dart:math';

import 'package:crubik/app/crubik_app.dart';
import 'package:crubik/core/theme/app_theme.dart';
import 'package:crubik/features/cube/application/cube_connection_controller.dart';
import 'package:crubik/features/cube/application/cube_connection_gateway.dart';
import 'package:crubik/features/cube/application/remembered_cube_store.dart';
import 'package:crubik/features/cube/domain/cube_connection_diagnostics.dart';
import 'package:crubik/features/cube/domain/cube_model.dart';
import 'package:crubik/features/cube/domain/smart_cube_device.dart';
import 'package:crubik/features/cube/domain/smart_cube_event.dart';
import 'package:crubik/features/practice/application/practice_controller.dart';
import 'package:crubik/features/practice/domain/solve_record.dart';
import 'package:crubik/features/practice/domain/solve_recording.dart';
import 'package:crubik/features/practice/presentation/practice_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/practice_controller_factory.dart';
import '../../support/practice_test_clock.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final (scenario, size) in [
    ('same state', const Size(320, 568)),
    ('changed state', const Size(390, 844)),
    ('already solved', const Size(1200, 800)),
    ('timeout', const Size(390, 844)),
    ('late report before timeout callback', const Size(390, 844)),
    ('stop scan', const Size(1200, 800)),
    ('use demo', const Size(1200, 800)),
    ('abort', const Size(390, 844)),
    ('manual disconnect', const Size(390, 844)),
    ('switch device', const Size(390, 844)),
    ('failed switch device', const Size(390, 844)),
    ('inspection', const Size(390, 844)),
  ]) {
    testWidgets('cube link recovery: $scenario', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.reset);
      var now = DateTime.utc(2026);
      final clock = PracticeTestClock(wallTime: () => now);
      final repository = MemorySolveHistoryRepository();
      final practice = PracticeController(
        nextScramble: () => CubeScramble.parse('R U F'),
        repository: repository,
        monotonicClock: clock,
        now: () => now,
        preInspectionDelay: Duration.zero,
      );
      final gateway = _SilentCubeConnectionGateway();
      final connection = CubeConnectionController(gateway: gateway);
      addTearDown(practice.dispose);
      addTearDown(connection.dispose);
      await tester.pumpWidget(
        CrubikApp(
          practiceController: practice,
          connectionController: connection,
        ),
      );
      await tester.pumpAndSettle();
      await connection.connect(_supportedGan);
      gateway.addEvent(
        SmartCubeStateEvent(
          state: CubeState.solved(),
          serial: 0,
          receivedAt: now,
          hostTimestamp: clock.now,
        ),
      );
      await tester.pumpAndSettle();

      Future<void> settleLinkChange() async {
        await tester.pumpAndSettle();
        // Stream subscription cancellation can finish outside the fake clock.
        await tester.runAsync(() => Future<void>.delayed(Duration.zero));
        await tester.pumpAndSettle();
      }

      var serial = 0;
      void turn(CubeMove move) {
        now = now.add(const Duration(seconds: 1));
        gateway.addEvent(
          SmartCubeMoveEvent(
            move: move,
            serial: ++serial,
            receivedAt: now,
            hostTimestamp: clock.now,
          ),
        );
      }

      for (final move in practice.scramble.moves) {
        turn(move);
      }
      await tester.pumpAndSettle();
      expect(practice.phase, PracticePhase.inspection);
      if (scenario != 'inspection') {
        turn(CubeMove.parse("F'"));
        await tester.pumpAndSettle();
        expect(practice.phase, PracticePhase.solving);
        now = now.add(const Duration(seconds: 2));
      }
      final previousState = practice.cubeState.copy();
      final elapsedAtLoss = practice.elapsed;
      if (scenario == 'manual disconnect') {
        unawaited(connection.disconnect());
      } else {
        gateway.loseConnection();
      }
      await settleLinkChange();

      if (scenario == 'inspection') {
        now = now.add(const Duration(seconds: 20));
        await tester.pump(const Duration(seconds: 20));
        expect(practice.phase, PracticePhase.awaitingCubeState);
        expect(practice.solves, isEmpty);
        expect(gateway.startScanCount, 0);
        return;
      }
      if (scenario == 'manual disconnect') {
        expect(practice.solves.single.outcome, SolveOutcome.unknown);
        expect(practice.solves.single.timingIssues, {
          SolveTimingIssue.cubeConnectionLost,
        });
        expect(gateway.startScanCount, 0);
        return;
      }
      expect(practice.isRecoveringCube, isTrue);
      expect(gateway.startScanCount, 1);
      expect(find.text('CUBE DISCONNECTED'), findsOneWidget);
      expect(find.text('ABORT').hitTestable(), findsOneWidget);
      gateway.addDevice(_supportedMoyu32);
      await tester.pumpAndSettle();
      expect(connection.status, CubeConnectionStatus.scanning);

      if (scenario == 'use demo') {
        await tester.tap(find.byKey(const Key('connect-cube-button')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('use-demo-cube-dialog')));
        await tester.pumpAndSettle();

        expect(practice.inputMode, PracticeInputMode.demo);
        expect(practice.isRecoveringCube, isFalse);
        expect(connection.status, CubeConnectionStatus.disconnected);
        final solve = practice.solves.single;
        expect(solve.outcome, SolveOutcome.unknown);
        expect(solve.timingIssues, {SolveTimingIssue.cubeConnectionLost});
        expect(solve.elapsed, elapsedAtLoss);
        expect(solve.isAverageEligible, isFalse);
        final recording = await repository.loadRecording(solve.id);
        expect(
          recording!.events.whereType<RecordedDataGap>().single.reason,
          RecordingGapReason.connectionDiscontinuity,
        );
        await tester.pump(PracticeController.cubeReconnectWindow);
        expect(gateway.startScanCount, 1);
        expect((await repository.load()).single.id, solve.id);
        return;
      }

      if (scenario == 'timeout') {
        // Let the first scan expire and allow the retry loop to start another.
        await tester.pump(const Duration(seconds: 8));
        await tester.pump(const Duration(seconds: 3));
        expect(gateway.startScanCount, greaterThan(1));
        now = now.add(PracticeController.cubeReconnectWindow);
        await tester.pump(PracticeController.cubeReconnectWindow);
        await tester.pumpAndSettle();
        final solve = practice.solves.single;
        expect(solve.outcome, SolveOutcome.unknown);
        expect(solve.timingIssues, {SolveTimingIssue.cubeReconnectTimedOut});
        expect(solve.elapsed, elapsedAtLoss);
        expect(solve.isAverageEligible, isFalse);
        expect(connection.status, CubeConnectionStatus.disconnected);
      } else if (scenario == 'abort') {
        await tester.tap(find.text('ABORT').hitTestable());
        await tester.pumpAndSettle();
        await tester.tap(find.text('Discard').hitTestable());
        await tester.pumpAndSettle();
        expect(practice.solves, isEmpty);
        expect(practice.isRecoveringCube, isFalse);
        expect(connection.status, CubeConnectionStatus.disconnected);
      } else if (scenario == 'stop scan') {
        await tester.tap(find.byKey(const Key('connect-cube-button')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));
        await tester.tap(find.text('Stop scan'));
        await tester.pumpAndSettle();
        await tester.pump(const Duration(seconds: 10));
        expect(gateway.startScanCount, 1);
        expect(connection.status, CubeConnectionStatus.disconnected);
        expect(practice.isRecoveringCube, isTrue);
      } else if (scenario == 'late report before timeout callback') {
        // The monotonic deadline passed, but the Dart timer has yet to fire.
        now = now.add(PracticeController.cubeReconnectWindow);
        expect(practice.isRecoveringCube, isTrue);
        expect(practice.solves, isEmpty);
      }

      now = now.add(const Duration(seconds: 10));
      final restoredState = switch (scenario) {
        'same state' || 'failed switch device' => previousState,
        'changed state' => previousState..apply(CubeMove.parse("U'")),
        _ => CubeState.solved(),
      };
      gateway.nextInitialEvent = SmartCubeStateEvent(
        state: restoredState,
        serial: ++serial,
        receivedAt: now,
        hostTimestamp: clock.now,
      );
      if (scenario == 'switch device' || scenario == 'failed switch device') {
        final coordinator = (tester.widget<PracticePage>(
          find.byType(PracticePage),
        )).inputCoordinator;
        if (scenario == 'failed switch device') {
          gateway.failedDeviceId = _supportedMoyu32.id;
        }
        await coordinator.connect(_supportedMoyu32);
        if (scenario == 'failed switch device') {
          await tester.pumpAndSettle();
          expect(connection.status, CubeConnectionStatus.error);
          expect(practice.isRecoveringCube, isTrue);
          expect(practice.solves, isEmpty);
          await tester.pump(const Duration(seconds: 3));
          expect(connection.status, CubeConnectionStatus.scanning);
          gateway.addDevice(_supportedGan);
        }
      } else if (['timeout', 'abort', 'stop scan'].contains(scenario)) {
        await connection.connect(_supportedGan);
      } else {
        gateway.addDevice(_supportedGan);
      }
      await tester.pumpAndSettle();
      expect(practice.isRecoveringCube, isFalse);

      if (scenario == 'same state' || scenario == 'failed switch device') {
        expect(practice.solves, isEmpty);
        expect(practice.phase, PracticePhase.solving);
        expect(practice.elapsed, elapsedAtLoss + const Duration(seconds: 10));
        turn(CubeMove.parse("U'"));
        turn(CubeMove.parse("R'"));
        await tester.pumpAndSettle();
        expect(practice.solves.single.hasVerifiedTime, isTrue);
        expect(practice.solves.single.isAverageEligible, isTrue);
        final solve = practice.solves.single;
        expect(solve.isMoveCountReliable, isFalse);
        expect(solve.measuredTurnCountFor(null), isNull);
        expect(solve.turnsPerSecond, isNull);
        expect(
          solve.canContributeStepData(practice.analysisForCached(solve.id)),
          isFalse,
        );
        final recording = await repository.loadRecording(solve.id);
        expect(
          recording!.events.whereType<RecordedDataGap>().single.reason,
          RecordingGapReason.connectionDiscontinuity,
        );
      } else if (scenario == 'changed state') {
        final solve = practice.solves.single;
        expect(solve.outcome, SolveOutcome.unknown);
        expect(solve.timingIssues, {
          SolveTimingIssue.cubeStateChangedWhileDisconnected,
        });
        expect(solve.isAverageEligible, isFalse);
        expect(solve.moveCount, 1);
        expect(practice.cubeState.facelets, restoredState.facelets);
        await tester.tap(find.text('INFO'));
        await tester.pumpAndSettle();
        expect(
          find.textContaining('The cube returned in a different state.'),
          findsOneWidget,
        );
      } else if (scenario == 'already solved') {
        final solve = practice.solves.single;
        expect(solve.outcome, SolveOutcome.completed);
        expect(solve.timingIssues, {SolveTimingIssue.finishNotObserved});
        expect(solve.isAverageEligible, isFalse);
        expect(solve.elapsedUpperBound, isNull);
      } else if (scenario == 'switch device') {
        expect(connection.connectedCube?.id, _supportedMoyu32.id);
        expect(practice.cubeState.isSolved, isTrue);
        expect(practice.solves.single.outcome, SolveOutcome.unknown);
        expect(practice.solves.single.timingIssues, {
          SolveTimingIssue.cubeConnectionLost,
        });
      } else {
        expect(connection.connectedCube?.id, _supportedGan.id);
        expect(practice.cubeState.isSolved, isTrue);
        if (scenario == 'abort') {
          expect(practice.solves, isEmpty);
        } else if (scenario == 'stop scan') {
          expect(practice.solves.single.outcome, SolveOutcome.completed);
          expect(practice.solves.single.hasVerifiedTime, isFalse);
        } else {
          final solve = practice.solves.single;
          expect(solve.outcome, SolveOutcome.unknown);
          expect(solve.timingIssues, {SolveTimingIssue.cubeReconnectTimedOut});
          expect(solve.isAverageEligible, isFalse);
        }
      }
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('mobile layout supports the core offline practice flow', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);

    final clock = PracticeTestClock();
    final practice = createTestPracticeController(
      clock: clock,
      preInspectionDelay: Duration.zero,
      monotonicClock: clock,
    );
    final connection = CubeConnectionController(
      gateway: _SilentCubeConnectionGateway(),
    );
    addTearDown(practice.dispose);
    addTearDown(connection.dispose);

    await tester.pumpWidget(
      CrubikApp(practiceController: practice, connectionController: connection),
    );
    await tester.pump();

    expect(find.byKey(const Key('practice-mobile-layout')), findsOneWidget);
    expect(find.byKey(const Key('input-mode-chooser')), findsOneWidget);
    expect(find.byKey(const Key('scramble-text')), findsNothing);
    expect(find.byKey(const Key('cube-3d-canvas')), findsNothing);
    expect(find.byKey(const Key('manual-moves-button')), findsNothing);
    expect(find.byKey(const Key('reset-scramble')), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump();
    expect(practice.phase, PracticePhase.manualReady);
    expect(practice.solves, isEmpty);

    await tester.tap(find.text('Analyze'));
    await tester.pump();
    expect(find.byKey(const Key('export-solves-button')), findsNothing);
    expect(find.byKey(const Key('session-settings-button')), findsOneWidget);
    await tester.tap(find.text('Practice'));
    await tester.pump();
    await tester.tap(find.byKey(const Key('use-demo-cube-choice')));
    await tester.pump();

    expect(practice.inputMode, PracticeInputMode.demo);
    expect(connection.isConnected, isFalse);
    expect(find.byKey(const Key('scramble-text')), findsOneWidget);
    expect(find.byKey(const Key('cube-3d-canvas')), findsOneWidget);
    expect(find.byKey(const Key('cube-3d-reset-view')), findsOneWidget);
    expect(find.byKey(const Key('manual-moves-button')), findsNothing);
    expect(find.byKey(const Key('reset-scramble')), findsNothing);
    expect(find.byKey(const Key('manual-move-input')), findsNothing);
    expect(find.byType(ListView), findsNothing);
    expect(find.byKey(const Key('scramble-content-scroll')), findsOneWidget);
    expect(find.byKey(const Key('review-details-scroll')), findsNothing);
    expect(find.byKey(const Key('ready-action-label')), findsOneWidget);
    expect(find.byKey(const Key('timer-display')), findsNothing);
    _expectCubePanelCaptionAnchors(tester);
    final compactScrambleToken = find.descendant(
      of: find.byKey(const Key('scramble-step-0')),
      matching: find.byType(Text),
    );
    expect(tester.widget<Text>(compactScrambleToken).style?.fontSize, 18);
    expect(tester.takeException(), isNull);

    final completedScramble = practice.scramble.toString();
    await tester.tap(find.byKey(const Key('timer-toggle')));
    await tester.pump();
    expect(practice.phase, PracticePhase.inspection);
    expect(find.text('INSPECTION'), findsOneWidget);
    expect(find.text('ABORT'), findsOneWidget);
    expect(find.byKey(const Key('timer-display')), findsOneWidget);
    expect(find.byKey(const Key('mobile-focus-layout')), findsOneWidget);
    expect(find.byKey(const Key('manual-move-input')), findsOneWidget);
    expect(find.byKey(const Key('cube-move-R')), findsOneWidget);
    expect(find.byKey(const Key('scramble-text')), findsNothing);
    expect(find.text('Analyze'), findsNothing);
    expect(
      tester.getTopLeft(find.byKey(const Key('timer-display'))).dy,
      lessThan(tester.getTopLeft(find.byKey(const Key('cube-3d-canvas'))).dy),
    );

    await tester.tap(find.byKey(const Key('cube-move-R')));
    await tester.pump();
    expect(practice.phase, PracticePhase.solving);
    expect(find.text('STOP & SAVE'), findsOneWidget);
    clock.value = const Duration(milliseconds: 12340);
    await tester.tap(find.byKey(const Key('timer-toggle')));
    await tester.pump();
    expect(practice.solves, hasLength(1));
    expect(find.byKey(const Key('timer-display')), findsNothing);
    expect(find.byKey(const Key('finish-card')), findsOneWidget);
    expect(find.byKey(const Key('mobile-review-layout')), findsOneWidget);
    expect(find.byKey(const Key('solve-analysis-panel')), findsOneWidget);
    expect(find.byKey(const Key('scramble-text')), findsOneWidget);
    expect(find.text('SCRAMBLE'), findsOneWidget);
    expect(find.byKey(const Key('cube-3d-canvas')), findsNothing);
    expect(find.text('DISMISS'), findsOneWidget);
    expect(
      tester.getTopLeft(find.byKey(const Key('continue-after-solve'))).dy,
      greaterThan(
        tester.getBottomRight(find.byKey(const Key('delete-solve-button'))).dy,
      ),
    );
    expect(
      tester.getTopLeft(find.byType(BottomNavigationBar)).dy -
          tester
              .getBottomRight(find.byKey(const Key('session-summary-panel')))
              .dy,
      lessThanOrEqualTo(16),
    );
    expect(find.byKey(const Key('manual-moves-button')), findsNothing);
    expect(find.text('Analyze'), findsOneWidget);
    expect(
      tester.widget<Text>(find.byKey(const Key('finish-time'))).data,
      '12.34',
    );
    expect(find.byKey(const Key('finish-moves')), findsOneWidget);
    expect(find.byKey(const Key('finish-tps')), findsOneWidget);
    expect(
      tester.widget<Text>(find.byKey(const Key('finish-moves'))).data,
      '1',
    );
    expect(
      tester.widget<Text>(find.byKey(const Key('finish-tps'))).data,
      '0.1',
    );
    expect(practice.solves.single.inspectionElapsed, isNotNull);
    expect(practice.pendingSolveReview?.scramble, completedScramble);
    expect(practice.scramble.toString(), isNot(completedScramble));

    await tester.tap(find.byKey(const Key('continue-after-solve')));
    await tester.pump();
    expect(practice.pendingSolveReview, isNull);
    expect(practice.phase, PracticePhase.manualReady);
    expect(find.byKey(const Key('scramble-text')), findsOneWidget);
    expect(find.byKey(const Key('cube-3d-canvas')), findsOneWidget);
    expect(find.byKey(const Key('timer-display')), findsNothing);

    await tester.tap(find.byKey(const Key('timer-toggle')));
    await tester.pump();
    expect(practice.phase, PracticePhase.inspection);
    expect(find.byKey(const Key('manual-move-input')), findsOneWidget);
    await tester.tap(find.byKey(const Key('cube-move-R')));
    await tester.pump();
    expect(practice.phase, PracticePhase.solving);
    expect(find.byKey(const Key('finish-card')), findsNothing);
    expect(find.byKey(const Key('timer-display')), findsOneWidget);
    practice.abortAttempt();
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('readiness hides the demo cube until inspection begins', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);

    var now = DateTime.utc(2026);
    final practice = createTestPracticeController(
      now: () => now,
      monotonicClock: PracticeTestClock(wallTime: () => now),
    )..activateDemoInput();
    final connection = CubeConnectionController(
      gateway: _SilentCubeConnectionGateway(),
    );
    addTearDown(practice.dispose);
    addTearDown(connection.dispose);

    await tester.pumpWidget(
      CrubikApp(practiceController: practice, connectionController: connection),
    );
    await tester.tap(find.byKey(const Key('timer-toggle')));
    await tester.pump();

    expect(practice.phase, PracticePhase.inspectionDelay);
    expect(find.byKey(const Key('readiness-stage')), findsOneWidget);
    expect(find.byKey(const Key('timer-display')), findsOneWidget);
    expect(find.byKey(const Key('cube-3d-canvas')), findsNothing);
    expect(find.byKey(const Key('manual-move-input')), findsNothing);
    expect(find.text('ABORT'), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(find.byKey(const Key('timer-toggle')))
          .onPressed,
      isNotNull,
    );

    now = now.add(PracticeController.defaultPreInspectionDelay);
    await tester.pump(const Duration(milliseconds: 31));

    expect(practice.phase, PracticePhase.inspection);
    expect(find.byKey(const Key('readiness-stage')), findsNothing);
    expect(find.byKey(const Key('cube-3d-canvas')), findsOneWidget);
    expect(find.byKey(const Key('manual-move-input')), findsOneWidget);
    expect(find.byKey(const Key('cube-move-R')), findsOneWidget);
    practice.abortAttempt();
  });

  testWidgets('mobile practice fits a compact landscape viewport', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(640, 360);
    addTearDown(tester.view.reset);

    final practice = createTestPracticeController(
      preInspectionDelay: Duration.zero,
    );
    final gateway = _SilentCubeConnectionGateway();
    final connection = CubeConnectionController(gateway: gateway);
    addTearDown(practice.dispose);
    addTearDown(connection.dispose);

    await tester.pumpWidget(
      CrubikApp(practiceController: practice, connectionController: connection),
    );
    await tester.pump();

    expect(find.byKey(const Key('practice-mobile-layout')), findsOneWidget);
    expect(find.byKey(const Key('input-mode-chooser')), findsOneWidget);
    expect(find.byKey(const Key('manual-moves-button')), findsNothing);
    await tester.tap(find.byKey(const Key('use-demo-cube-choice')));
    await tester.pump();
    expect(find.byKey(const Key('scramble-text')), findsOneWidget);
    expect(find.byKey(const Key('cube-3d-canvas')), findsOneWidget);
    expect(find.byKey(const Key('timer-toggle')), findsOneWidget);
    expect(find.byKey(const Key('timer-display')), findsNothing);
    expect(find.byKey(const Key('manual-moves-button')), findsNothing);
    expect(find.byKey(const Key('manual-move-input')), findsNothing);
    expect(find.byType(ListView), findsNothing);
    expect(find.byKey(const Key('scramble-content-scroll')), findsOneWidget);
    await tester.tap(find.byKey(const Key('timer-toggle')));
    await tester.pump();
    expect(
      find.byKey(const Key('mobile-focus-landscape-layout')),
      findsOneWidget,
    );
    expect(find.byKey(const Key('scramble-text')), findsNothing);
    expect(find.byKey(const Key('timer-display')), findsOneWidget);
    expect(practice.phase, PracticePhase.inspection);
    expect(find.byKey(const Key('manual-move-input')), findsOneWidget);
    expect(find.byKey(const Key('cube-move-R')), findsOneWidget);
    await tester.tap(find.byKey(const Key('cube-move-R')));
    await tester.pump();
    expect(practice.phase, PracticePhase.solving);
    await tester.tap(find.byKey(const Key('timer-toggle')));
    await tester.pump();
    expect(find.byKey(const Key('finish-card')), findsOneWidget);
    expect(find.byKey(const Key('mobile-review-layout')), findsOneWidget);
    expect(find.byKey(const Key('continue-after-solve')), findsOneWidget);
    expect(find.byKey(const Key('scramble-text')), findsOneWidget);
    expect(find.text('SCRAMBLE'), findsOneWidget);
    expect(find.byKey(const Key('cube-3d-canvas')), findsNothing);
    expect(tester.takeException(), isNull);
    await connection.connect(_supportedGan);
    practice.syncCubeState(CubeState.solved());
    await tester.pump();
    expect(find.byKey(const Key('scramble-guidance')), findsOneWidget);
    expect(find.byKey(const Key('next-scramble-move')), findsOneWidget);
    expect(find.byKey(const Key('timer-toggle')), findsNothing);
    expect(find.byKey(const Key('timer-display')), findsNothing);
    expect(find.byKey(const Key('manual-moves-button')), findsNothing);
    expect(find.byKey(const Key('reset-scramble')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('landscape solve keeps 48px controls at 568 by 320', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(568, 320);
    addTearDown(tester.view.reset);

    final practice = createTestPracticeController(
      preInspectionDelay: Duration.zero,
    )..activateDemoInput();
    final connection = CubeConnectionController(
      gateway: _SilentCubeConnectionGateway(),
    );
    addTearDown(practice.dispose);
    addTearDown(connection.dispose);

    await tester.pumpWidget(
      CrubikApp(practiceController: practice, connectionController: connection),
    );
    await tester.tap(find.byKey(const Key('timer-toggle')));
    await tester.pump();

    expect(
      find.byKey(const Key('mobile-focus-landscape-layout')),
      findsOneWidget,
    );
    expect(find.byKey(const Key('attempt-scroll-fallback')), findsNothing);
    expect(find.byKey(const Key('cube-3d-canvas')), findsOneWidget);
    expect(find.byKey(const Key('manual-move-input')), findsOneWidget);
    for (final notation in [
      'U',
      "U'",
      'R',
      "R'",
      'F',
      "F'",
      'D',
      "D'",
      'L',
      "L'",
      'B',
      "B'",
    ]) {
      final size = tester.getSize(find.byKey(Key('cube-move-$notation')));
      expect(size.width, greaterThanOrEqualTo(48));
      expect(size.height, greaterThanOrEqualTo(48));
    }
    expect(
      tester.getSize(find.byKey(const Key('timer-toggle'))).height,
      greaterThanOrEqualTo(48),
    );
    expect(
      tester.getBottomRight(find.byKey(const Key('focus-action-bar'))).dy,
      lessThanOrEqualTo(tester.view.physicalSize.height),
    );
    expect(tester.takeException(), isNull);
    practice.abortAttempt();
  });

  testWidgets('very short landscape uses a controlled scroll fallback', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(480, 270);
    addTearDown(tester.view.reset);

    final practice = createTestPracticeController(
      preInspectionDelay: Duration.zero,
    )..activateDemoInput();
    final connection = CubeConnectionController(
      gateway: _SilentCubeConnectionGateway(),
    );
    addTearDown(practice.dispose);
    addTearDown(connection.dispose);

    await tester.pumpWidget(
      CrubikApp(practiceController: practice, connectionController: connection),
    );
    await tester.tap(find.byKey(const Key('timer-toggle')));
    await tester.pump();

    final fallback = find.byKey(const Key('attempt-scroll-fallback'));
    expect(fallback, findsOneWidget);
    expect(find.byKey(const Key('cube-3d-canvas')), findsOneWidget);
    expect(find.byKey(const Key('manual-move-input')), findsOneWidget);
    final moveSize = tester.getSize(find.byKey(const Key('cube-move-R')));
    expect(moveSize.width, greaterThanOrEqualTo(48));
    expect(moveSize.height, greaterThanOrEqualTo(48));
    await tester.drag(fallback, const Offset(0, -500));
    await tester.pump();
    expect(find.byKey(const Key('timer-toggle')).hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
    practice.abortAttempt();
  });

  testWidgets('scaled landscape text falls back without shrinking moves', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(568, 320);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    final practice = createTestPracticeController(
      preInspectionDelay: Duration.zero,
    )..activateDemoInput();
    practice.startSolve();
    final connection = CubeConnectionController(
      gateway: _SilentCubeConnectionGateway(),
    );
    addTearDown(practice.dispose);
    addTearDown(connection.dispose);

    await tester.pumpWidget(
      CrubikApp(practiceController: practice, connectionController: connection),
    );
    expect(find.byKey(const Key('attempt-scroll-fallback')), findsOneWidget);
    final moveSize = tester.getSize(find.byKey(const Key('cube-move-R')));
    expect(moveSize.width, greaterThanOrEqualTo(48));
    expect(moveSize.height, greaterThanOrEqualTo(48));
    expect(tester.takeException(), isNull);
    practice.abortAttempt();
  });

  testWidgets(
    'smart cube completion shows the finish card with the prepared next scramble',
    (tester) async {
      final semantics = tester.ensureSemantics();
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);

      final now = DateTime.utc(2026);
      final clock = PracticeTestClock();
      final practice = createTestPracticeController(
        clock: clock,
        now: () => now,
        preInspectionDelay: Duration.zero,
        scrambleGenerator: TestScrambleGenerator(random: Random(7)),
        monotonicClock: clock,
      );
      final gateway = _SilentCubeConnectionGateway();
      final connection = CubeConnectionController(gateway: gateway);
      addTearDown(practice.dispose);
      addTearDown(connection.dispose);

      await tester.pumpWidget(
        CrubikApp(
          practiceController: practice,
          connectionController: connection,
        ),
      );
      await connection.connect(_supportedGan);
      gateway.addEvent(
        SmartCubeStateEvent(
          state: CubeState.solved(),
          serial: 0,
          receivedAt: now,
          hostTimestamp: now.difference(DateTime.utc(2026)),
        ),
      );
      await tester.pump();

      var serial = 1;
      for (final move in [...practice.scrambleGuidance]) {
        gateway.addEvent(
          SmartCubeMoveEvent(
            move: move,
            serial: serial++,
            receivedAt: now,
            hostTimestamp: now.difference(DateTime.utc(2026)),
          ),
        );
        await tester.pump();
      }
      expect(practice.phase, PracticePhase.inspection);
      expect(find.byKey(const Key('mobile-focus-layout')), findsOneWidget);
      expect(find.byKey(const Key('scramble-text')), findsNothing);
      expect(find.byKey(const Key('timer-display')), findsOneWidget);
      expect(find.text('ABORT'), findsOneWidget);
      expect(find.text('Analyze'), findsNothing);
      final completedScramble = practice.scramble.toString();
      final solution = [...practice.scramble.inverse.moves];

      gateway.addEvent(
        SmartCubeMoveEvent(
          move: solution.first,
          serial: serial++,
          receivedAt: now,
          hostTimestamp: now.difference(DateTime.utc(2026)),
        ),
      );
      await tester.pump();
      clock.value = const Duration(seconds: 8);
      for (final move in solution.skip(1)) {
        gateway.addEvent(
          SmartCubeMoveEvent(
            move: move,
            serial: serial++,
            receivedAt: now,
            hostTimestamp: now.difference(DateTime.utc(2026)),
          ),
        );
        await tester.pump();
      }

      expect(practice.phase, PracticePhase.scrambling);
      expect(practice.scramble.toString(), isNot(completedScramble));
      expect(find.byKey(const Key('finish-card')), findsOneWidget);
      expect(find.byKey(const Key('mobile-review-layout')), findsOneWidget);
      expect(find.byKey(const Key('scramble-text')), findsOneWidget);
      expect(find.text('SCRAMBLE'), findsOneWidget);
      expect(find.byKey(const Key('scramble-guidance')), findsOneWidget);
      expect(find.byKey(const Key('cube-3d-canvas')), findsNothing);
      expect(find.byKey(const Key('timer-display')), findsNothing);
      expect(find.byKey(const Key('timer-toggle')), findsNothing);
      expect(find.byKey(const Key('continue-after-solve')), findsOneWidget);
      expect(find.text('DISMISS'), findsOneWidget);
      expect(
        tester.widget<Text>(find.byKey(const Key('finish-time'))).data,
        '8.00',
      );
      expect(practice.pendingSolveReview?.scramble, completedScramble);
      expect(
        find.bySemanticsLabel(
          RegExp(r'Solve complete\. Result: 8\.00\. 20 turns\. TPS 2\.5\.'),
        ),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const Key('continue-after-solve')));
      await tester.pump();
      expect(practice.pendingSolveReview, isNull);
      expect(practice.phase, PracticePhase.scrambling);
      expect(find.byKey(const Key('scramble-text')), findsOneWidget);
      expect(find.byKey(const Key('cube-3d-canvas')), findsOneWidget);
      expect(find.byKey(const Key('scramble-guidance')), findsOneWidget);

      for (final move in [...practice.scrambleGuidance]) {
        gateway.addEvent(
          SmartCubeMoveEvent(
            move: move,
            serial: serial++,
            receivedAt: now,
            hostTimestamp: now.difference(DateTime.utc(2026)),
          ),
        );
        await tester.pump();
      }

      expect(practice.phase, PracticePhase.inspection);
      expect(find.byKey(const Key('finish-card')), findsNothing);
      expect(find.byKey(const Key('timer-display')), findsOneWidget);
      expect(find.text('ABORT'), findsOneWidget);
      practice.abortAttempt();
      await tester.pump();
      expect(tester.takeException(), isNull);
      semantics.dispose();
    },
  );

  testWidgets('mobile practice fits at 1.3 text scaling', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 640);
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    final practice = createTestPracticeController(
      preInspectionDelay: Duration.zero,
    );
    final connection = CubeConnectionController(
      gateway: _SilentCubeConnectionGateway(),
    );
    addTearDown(practice.dispose);
    addTearDown(connection.dispose);

    await tester.pumpWidget(
      CrubikApp(practiceController: practice, connectionController: connection),
    );
    await tester.pump();

    expect(find.byKey(const Key('input-mode-chooser')), findsOneWidget);
    expect(find.byKey(const Key('manual-moves-button')), findsNothing);
    expect(tester.takeException(), isNull);
    final demoChoice = find.byKey(const Key('use-demo-cube-choice'));
    await tester.ensureVisible(demoChoice);
    await tester.tap(demoChoice);
    await tester.pump();
    expect(find.byKey(const Key('scramble-text')), findsOneWidget);
    expect(find.byKey(const Key('cube-3d-canvas')), findsOneWidget);
    expect(find.byKey(const Key('timer-toggle')), findsOneWidget);
    expect(find.byKey(const Key('manual-moves-button')), findsNothing);
    expect(find.byKey(const Key('manual-move-input')), findsNothing);
    expect(find.byKey(const Key('scramble-content-scroll')), findsOneWidget);
    expect(find.byKey(const Key('review-details-scroll')), findsNothing);
    await tester.tap(find.byKey(const Key('timer-toggle')));
    await tester.pump();
    expect(find.byKey(const Key('mobile-focus-layout')), findsOneWidget);
    expect(find.byKey(const Key('scramble-content-scroll')), findsNothing);
    expect(find.byKey(const Key('timer-display')), findsOneWidget);
    expect(find.byKey(const Key('manual-move-input')), findsOneWidget);
    await tester.tap(find.byKey(const Key('cube-move-R')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('timer-toggle')));
    await tester.pump();
    expect(find.byKey(const Key('finish-card')), findsOneWidget);
    expect(find.byKey(const Key('mobile-review-layout')), findsOneWidget);
    expect(find.byKey(const Key('solve-analysis-panel')), findsOneWidget);
    expect(find.byKey(const Key('continue-after-solve')), findsOneWidget);
    expect(find.byKey(const Key('scramble-text')), findsOneWidget);
    expect(find.text('SCRAMBLE'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('mobile focus and review fit 320px at 2.0 text scaling', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 568);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    final practice = createTestPracticeController(
      preInspectionDelay: Duration.zero,
    )..activateDemoInput();
    final connection = CubeConnectionController(
      gateway: _SilentCubeConnectionGateway(),
    );
    addTearDown(practice.dispose);
    addTearDown(connection.dispose);

    await tester.pumpWidget(
      CrubikApp(practiceController: practice, connectionController: connection),
    );
    await tester.pump();

    expect(find.byKey(const Key('mobile-preparation-layout')), findsOneWidget);
    expect(find.byKey(const Key('scramble-content-scroll')), findsOneWidget);
    expect(find.byKey(const Key('cube-3d-canvas')), findsOneWidget);
    expect(find.byKey(const Key('timer-toggle')), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.byKey(const Key('timer-toggle')));
    await tester.pump();

    expect(find.byKey(const Key('mobile-focus-layout')), findsOneWidget);
    expect(find.byKey(const Key('scramble-text')), findsNothing);
    expect(find.byKey(const Key('timer-display')), findsOneWidget);
    expect(find.byKey(const Key('cube-3d-canvas')), findsOneWidget);
    expect(find.byKey(const Key('manual-moves-button')), findsNothing);
    expect(find.byKey(const Key('manual-move-input')), findsOneWidget);
    expect(find.text('Analyze'), findsNothing);
    expect(
      tester.getSize(find.byKey(const Key('timer-toggle'))).height,
      greaterThanOrEqualTo(48),
    );
    expect(
      tester.getSize(find.byKey(const Key('cube-move-R'))).height,
      greaterThanOrEqualTo(48),
    );
    expect(
      tester.getBottomRight(find.byKey(const Key('focus-action-bar'))).dy,
      lessThanOrEqualTo(tester.view.physicalSize.height),
    );
    expect(tester.takeException(), isNull);

    await tester.tap(find.byKey(const Key('cube-move-R')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('timer-toggle')));
    await tester.pump();

    expect(find.byKey(const Key('mobile-review-layout')), findsOneWidget);
    expect(find.byKey(const Key('solve-analysis-panel')), findsOneWidget);
    expect(find.byKey(const Key('scramble-text')), findsOneWidget);
    expect(find.text('SCRAMBLE'), findsOneWidget);
    expect(find.byKey(const Key('cube-3d-canvas')), findsNothing);
    expect(find.byKey(const Key('continue-after-solve')), findsOneWidget);
    expect(
      tester.getBottomRight(find.byKey(const Key('continue-after-solve'))).dy,
      lessThanOrEqualTo(tester.view.physicalSize.height),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('spacebar timing is scoped to the Practice destination', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);

    final practice = createTestPracticeController(
      preInspectionDelay: Duration.zero,
    )..activateDemoInput();
    final connection = CubeConnectionController(
      gateway: _SilentCubeConnectionGateway(),
    );
    addTearDown(practice.dispose);
    addTearDown(connection.dispose);

    await tester.pumpWidget(
      CrubikApp(practiceController: practice, connectionController: connection),
    );
    await tester.tap(find.text('Analyze'));
    await tester.pump();

    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump();
    expect(practice.phase, PracticePhase.manualReady);

    await tester.tap(find.text('Practice'));
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump();

    expect(practice.phase, PracticePhase.inspection);
    expect(find.byKey(const Key('mobile-focus-layout')), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump();
    expect(practice.phase, PracticePhase.manualReady);
  });

  testWidgets('mobile session fixes its summary above a bounded history list', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 640);
    addTearDown(tester.view.reset);

    final clock = PracticeTestClock();
    var timestamp = DateTime.utc(2026);
    final practice = createTestPracticeController(
      clock: clock,
      now: () => timestamp = timestamp.add(const Duration(seconds: 1)),
      preInspectionDelay: Duration.zero,
      monotonicClock: clock,
    );
    practice.activateDemoInput();
    for (var index = 0; index < 8; index++) {
      practice.startSolve();
      practice.applyMove(CubeMove.parse('R'));
      clock.value = Duration(seconds: 10 + index);
      practice.stopSolve();
    }
    final connection = CubeConnectionController(
      gateway: _SilentCubeConnectionGateway(),
    );
    addTearDown(practice.dispose);
    addTearDown(connection.dispose);

    await tester.pumpWidget(
      CrubikApp(practiceController: practice, connectionController: connection),
    );
    await tester.tap(find.text('Analyze'));
    await tester.pump();

    expect(find.byKey(const Key('export-solves-button')), findsNothing);
    expect(find.byKey(const Key('session-settings-button')), findsOneWidget);
    expect(find.text('BEST'), findsNothing);
    expect(find.text('MEAN'), findsNothing);
    await tester.tap(find.byKey(const Key('charts-section-HISTORY')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('analyze-history-tabs')), findsOneWidget);
    expect(find.byKey(const Key('recent-solves-list')), findsOneWidget);
    expect(find.byType(ListView), findsOneWidget);
    expect(find.byType(SingleChildScrollView), findsNothing);
    await tester.fling(
      find.byKey(const Key('recent-solves-list')),
      const Offset(0, -300),
      800,
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('export-solves-button')), findsNothing);
    expect(find.byKey(const Key('session-settings-button')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('desktop attempt remains focused at the 900px breakpoint', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(900, 600);
    addTearDown(tester.view.reset);

    final practice = createTestPracticeController(
      preInspectionDelay: Duration.zero,
    )..activateDemoInput();
    final connection = CubeConnectionController(
      gateway: _SilentCubeConnectionGateway(),
    );
    addTearDown(practice.dispose);
    addTearDown(connection.dispose);

    await tester.pumpWidget(
      CrubikApp(practiceController: practice, connectionController: connection),
    );
    expect(find.byKey(const Key('session-summary-panel')), findsOneWidget);

    await tester.tap(find.byKey(const Key('timer-toggle')));
    await tester.pump();

    expect(find.byKey(const Key('practice-desktop-layout')), findsOneWidget);
    expect(find.byKey(const Key('session-summary-panel')), findsNothing);
    expect(find.byKey(const Key('scramble-text')), findsNothing);
    expect(find.byKey(const Key('attempt-scroll-fallback')), findsNothing);
    expect(find.byKey(const Key('cube-3d-canvas')), findsOneWidget);
    expect(find.byKey(const Key('manual-move-input')), findsOneWidget);
    expect(
      tester.getSize(find.byKey(const Key('manual-move-input'))).height,
      lessThan(180),
    );
    for (final move in find.byType(OutlinedButton).evaluate()) {
      final key = move.widget.key;
      if (key is! ValueKey<String> || !key.value.startsWith('cube-move-')) {
        continue;
      }
      final size = tester.getSize(find.byKey(key));
      expect(size.width, greaterThanOrEqualTo(48));
      expect(size.height, greaterThanOrEqualTo(48));
    }
    expect(tester.takeException(), isNull);
    practice.abortAttempt();
  });

  testWidgets(
    'narrow desktop keeps ready controls at the bottom of the cube panel',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final practice = createTestPracticeController()..activateDemoInput();
      final connection = CubeConnectionController(
        gateway: _SilentCubeConnectionGateway(),
      );
      addTearDown(practice.dispose);
      addTearDown(connection.dispose);
      for (final size in [
        const Size(900, 700),
        const Size(900, 500),
        const Size(932, 430),
      ]) {
        tester.view.physicalSize = size;
        await tester.pumpWidget(
          CrubikApp(
            practiceController: practice,
            connectionController: connection,
          ),
        );
        await tester.pumpAndSettle();
        final bottom = tester
            .getBottomLeft(find.byKey(const Key('cube-panel')))
            .dy;
        final controls = tester.getRect(
          find.text('Spacebar also starts timing'),
        );
        expect(bottom - controls.bottom, closeTo(19, 1), reason: '$size');
        expect(tester.takeException(), isNull);
      }
      await tester.tap(find.byKey(const Key('timer-toggle')));
      await tester.pump();
      expect(find.text('START SOLVE'), findsNothing);
      practice.abortAttempt();
    },
  );

  testWidgets('desktop layout puts scramble and summary left of the cube', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1440, 900);
    addTearDown(tester.view.reset);

    final practice = createTestPracticeController();
    final gateway = _SilentCubeConnectionGateway();
    final connection = CubeConnectionController(gateway: gateway);
    addTearDown(practice.dispose);
    addTearDown(connection.dispose);

    await tester.pumpWidget(
      CrubikApp(practiceController: practice, connectionController: connection),
    );
    await tester.pump();
    expect(find.byKey(const Key('input-mode-chooser')), findsOneWidget);
    expect(find.byKey(const Key('timer-toggle')), findsNothing);
    expect(find.byKey(const Key('manual-moves-button')), findsNothing);
    await connection.connect(_supportedGan);
    await tester.pump();

    expect(find.byKey(const Key('practice-desktop-layout')), findsOneWidget);
    expect(find.byKey(const Key('session-summary-panel')), findsOneWidget);
    expect(find.text('SCRAMBLE'), findsOneWidget);
    expect(find.byKey(const Key('cube-3d-canvas')), findsOneWidget);
    final scramble = tester.getTopLeft(find.byKey(const Key('scramble-panel')));
    final summary = tester.getTopLeft(
      find.byKey(const Key('session-summary-panel')),
    );
    final cube = tester.getTopLeft(find.byKey(const Key('cube-panel')));
    expect(scramble.dx, lessThan(cube.dx));
    expect(summary.dx, lessThan(cube.dx));
    expect(summary.dy, greaterThan(scramble.dy));
    expect(find.text('MANUAL MOVE INPUT'), findsNothing);
    expect(find.byKey(const Key('reset-scramble')), findsNothing);
    expect(find.text('OFFLINE CUBE LAB'), findsNothing);
    expect(find.text('OFFLINE READY'), findsNothing);
    expect(find.text('OFFLINE · 20 MOVES'), findsNothing);
    expect(find.text('No account or internet needed'), findsNothing);
    expect(find.byIcon(Icons.cloud_off_outlined), findsNothing);
    _expectCubePanelCaptionAnchors(tester);

    gateway.addEvent(
      SmartCubeMoveEvent(
        move: CubeMove.parse('R'),
        serial: 1,
        receivedAt: DateTime.utc(2026),
        hostTimestamp: Duration.zero,
      ),
    );
    await tester.pump();
    expect(practice.currentMoves, isEmpty);

    gateway.addEvent(
      SmartCubeStateEvent(
        state: CubeState.solved(),
        serial: 1,
        receivedAt: DateTime.utc(2026),
        hostTimestamp: Duration.zero,
      ),
    );
    await tester.pump();
    expect(practice.cubeState.isSolved, isTrue);
    expect(practice.phase, PracticePhase.scrambling);
    expect(find.byKey(const Key('timer-display')), findsNothing);
    expect(find.byKey(const Key('timer-toggle')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('initial physical cube state is applied during connection', (
    tester,
  ) async {
    final physicalState = CubeState.solved()..apply(CubeMove.parse('R'));
    final practice = createTestPracticeController();
    final gateway = _SilentCubeConnectionGateway(
      initialEvent: SmartCubeStateEvent(
        state: physicalState,
        serial: 0,
        receivedAt: DateTime.utc(2026),
        hostTimestamp: Duration.zero,
      ),
    );
    final connection = CubeConnectionController(gateway: gateway);
    addTearDown(practice.dispose);
    addTearDown(connection.dispose);

    await tester.pumpWidget(
      CrubikApp(practiceController: practice, connectionController: connection),
    );
    await connection.connect(_supportedGan);
    await tester.pump();

    expect(practice.inputMode, PracticeInputMode.smartCube);
    expect(practice.cubeState.facelets, physicalState.facelets);
    expect(practice.phase, PracticePhase.needsSolvedCube);
  });

  testWidgets('connected state is replayed when practice attaches later', (
    tester,
  ) async {
    final physicalState = CubeState.solved()..apply(CubeMove.parse('U'));
    final stateEvent = SmartCubeStateEvent(
      state: physicalState,
      serial: 4,
      receivedAt: DateTime.utc(2026),
      hostTimestamp: Duration.zero,
    );
    final practice = createTestPracticeController();
    final gateway = _SilentCubeConnectionGateway(initialEvent: stateEvent);
    final connection = CubeConnectionController(gateway: gateway);
    addTearDown(practice.dispose);
    addTearDown(connection.dispose);

    await connection.connect(_supportedGan);
    await tester.pump();
    expect(connection.latestStateEvent, same(stateEvent));

    await tester.pumpWidget(
      CrubikApp(practiceController: practice, connectionController: connection),
    );
    await tester.pump();

    expect(practice.inputMode, PracticeInputMode.smartCube);
    expect(practice.cubeState.facelets, physicalState.facelets);
    expect(practice.phase, PracticePhase.needsSolvedCube);
    expect(find.text('Waiting for the physical cube state'), findsNothing);
  });

  testWidgets('desktop demo shows inline controls only during an attempt', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1440, 900);
    addTearDown(tester.view.reset);

    final practice = createTestPracticeController(
      preInspectionDelay: Duration.zero,
    );
    final connection = CubeConnectionController(
      gateway: _SilentCubeConnectionGateway(),
    );
    addTearDown(practice.dispose);
    addTearDown(connection.dispose);

    await tester.pumpWidget(
      CrubikApp(practiceController: practice, connectionController: connection),
    );
    await tester.tap(find.byKey(const Key('use-demo-cube-choice')));
    await tester.pump();

    expect(find.text('MANUAL MOVE INPUT'), findsNothing);
    expect(find.byKey(const Key('reset-scramble')), findsNothing);
    expect(find.byKey(const Key('manual-moves-button')), findsNothing);
    expect(find.byKey(const Key('connect-cube-button')), findsOneWidget);
    expect(find.byKey(const Key('timer-display')), findsNothing);
    expect(find.byKey(const Key('session-summary-panel')), findsOneWidget);
    final desktopScrambleToken = find.descendant(
      of: find.byKey(const Key('scramble-step-0')),
      matching: find.byType(Text),
    );
    expect(tester.widget<Text>(desktopScrambleToken).style?.fontSize, 20);

    await tester.tap(find.byKey(const Key('timer-toggle')));
    await tester.pump();
    expect(find.byKey(const Key('scramble-text')), findsNothing);
    expect(find.text('MANUAL MOVE INPUT'), findsOneWidget);
    expect(find.byKey(const Key('timer-display')), findsOneWidget);
    expect(find.byKey(const Key('session-summary-panel')), findsNothing);
    expect(
      tester.getSize(find.byKey(const Key('manual-move-input'))).height,
      lessThan(180),
    );
    expect(practice.phase, PracticePhase.inspection);
    await tester.tap(find.byKey(const Key('cube-move-R')));
    await tester.pump();
    expect(practice.phase, PracticePhase.solving);
    await tester.tap(find.byKey(const Key('timer-toggle')));
    await tester.pump();
    expect(find.byKey(const Key('finish-card')), findsOneWidget);
    expect(find.byKey(const Key('scramble-text')), findsOneWidget);
    expect(find.text('SCRAMBLE'), findsOneWidget);
    expect(find.byKey(const Key('cube-3d-canvas')), findsNothing);
    expect(find.text('MANUAL MOVE INPUT'), findsNothing);
    expect(find.byKey(const Key('continue-after-solve')), findsOneWidget);
    expect(find.text('DISMISS'), findsOneWidget);
    expect(find.byKey(const Key('timer-display')), findsNothing);
    expect(find.byKey(const Key('session-summary-panel')), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.byKey(const Key('continue-after-solve')));
    await tester.pump();
    expect(find.byKey(const Key('scramble-text')), findsOneWidget);
    expect(find.text('MANUAL MOVE INPUT'), findsNothing);

    await tester.tap(find.byKey(const Key('connect-cube-button')));
    await tester.pumpAndSettle();
    expect(find.text('Exit demo'), findsOneWidget);
    expect(
      find.text('Manual timer and virtual cube controls active'),
      findsOneWidget,
    );

    await tester.tap(find.text('Exit demo'));
    await tester.pumpAndSettle();
    expect(practice.inputMode, PracticeInputMode.unselected);
    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('input-mode-chooser')), findsOneWidget);
    expect(find.text('MANUAL MOVE INPUT'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('desktop cube and completed solve fill available height', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1440, 900);
    addTearDown(tester.view.reset);

    final clock = PracticeTestClock();
    final practice = createTestPracticeController(
      clock: clock,
      monotonicClock: clock,
      preInspectionDelay: Duration.zero,
    )..activateDemoInput();
    final connection = CubeConnectionController(
      gateway: _SilentCubeConnectionGateway(),
    );
    addTearDown(practice.dispose);
    addTearDown(connection.dispose);

    await tester.pumpWidget(
      CrubikApp(practiceController: practice, connectionController: connection),
    );
    final initialCubeHeight = tester
        .getSize(find.byKey(const Key('cube-panel')))
        .height;

    tester.view.physicalSize = const Size(1440, 1100);
    await tester.pump();
    expect(
      tester.getSize(find.byKey(const Key('cube-panel'))).height,
      greaterThan(initialCubeHeight + 150),
    );

    practice.startSolve();
    practice.applyMove(CubeMove.parse('R'));
    clock.value = const Duration(seconds: 12);
    practice.stopSolve();
    await tester.pump();
    final initialReviewHeight = tester
        .getSize(find.byKey(const Key('finish-card')))
        .height;

    tester.view.physicalSize = const Size(1440, 1300);
    await tester.pump();
    expect(
      tester.getSize(find.byKey(const Key('finish-card'))).height,
      greaterThan(initialReviewHeight + 150),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('short desktop practice keeps both panels within the viewport', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 575);
    addTearDown(tester.view.reset);

    final clock = PracticeTestClock();
    final practice = createTestPracticeController(
      clock: clock,
      monotonicClock: clock,
      preInspectionDelay: Duration.zero,
    )..activateDemoInput();
    final connection = CubeConnectionController(
      gateway: _SilentCubeConnectionGateway(),
    );
    addTearDown(practice.dispose);
    addTearDown(connection.dispose);

    await tester.pumpWidget(
      CrubikApp(practiceController: practice, connectionController: connection),
    );
    expect(find.byKey(const Key('session-summary-panel')), findsOneWidget);
    expect(
      tester.getCenter(find.byKey(const Key('timer-toggle'))).dx,
      greaterThan(tester.getCenter(find.byKey(const Key('cube-3d-canvas'))).dx),
    );
    expect(tester.takeException(), isNull);

    practice.startSolve();
    practice.applyMove(CubeMove.parse('R'));
    clock.value = const Duration(seconds: 12);
    practice.stopSolve();
    await tester.pump();
    await tester.tap(find.text('INFO'));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('finish-card')), findsOneWidget);
    expect(find.byKey(const Key('session-summary-panel')), findsOneWidget);
    final infoScroll = tester.state<ScrollableState>(
      find.descendant(
        of: find.byKey(const Key('solve-info-scroll')),
        matching: find.byType(Scrollable),
      ),
    );
    expect(infoScroll.position.maxScrollExtent, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('connected mode guides scrambling and starts on the first move', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);

    var now = DateTime.utc(2026);
    final practice = createTestPracticeController(
      scrambleGenerator: TestScrambleGenerator(random: _DoubleTurnRandom()),
      now: () => now,
      monotonicClock: PracticeTestClock(wallTime: () => now),
    );
    final gateway = _SilentCubeConnectionGateway();
    final connection = CubeConnectionController(gateway: gateway);
    addTearDown(practice.dispose);
    addTearDown(connection.dispose);

    await tester.pumpWidget(
      CrubikApp(practiceController: practice, connectionController: connection),
    );
    await connection.connect(_supportedGan);
    gateway.addEvent(
      SmartCubeStateEvent(
        state: CubeState.solved(),
        serial: 0,
        receivedAt: DateTime.utc(2026),
        hostTimestamp: Duration.zero,
      ),
    );
    await tester.pump();

    expect(practice.phase, PracticePhase.scrambling);
    expect(find.byKey(const Key('scramble-text')), findsOneWidget);
    expect(find.byKey(const Key('next-scramble-move')), findsOneWidget);
    expect(find.byKey(const Key('timer-toggle')), findsNothing);
    expect(find.byKey(const Key('timer-display')), findsNothing);
    expect(find.byKey(const Key('manual-moves-button')), findsNothing);
    expect(find.byKey(const Key('reset-scramble')), findsNothing);
    expect(
      tester.getTopLeft(find.byType(BottomNavigationBar)).dy -
          tester
              .getBottomRight(find.byKey(const Key('session-summary-panel')))
              .dy,
      lessThanOrEqualTo(16),
    );

    final first = practice.scramble.moves.first;
    expect(first.turns, 2);
    final initialScrambleRect = tester.getRect(
      find.byKey(const Key('scramble-text')),
    );
    final initialFirstTokenRect = tester.getRect(
      find.byKey(const Key('next-scramble-move')),
    );
    final initialSecondTokenRect = tester.getRect(
      find.byKey(const Key('scramble-step-1')),
    );
    final initialCaptions = _scrambleCaptions(tester);
    gateway.addEvent(
      SmartCubeMoveEvent(
        move: CubeMove(first.face, turns: 3),
        serial: 1,
        receivedAt: DateTime.utc(2026),
        hostTimestamp: Duration.zero,
      ),
    );
    await tester.pump();

    expect(practice.completedScrambleMoveCount, 0);
    expect(practice.partialScrambleMoveTurnCount, 1);
    expect(practice.guidanceIsCorrection, isFalse);
    expect(practice.nextScrambleMove, CubeMove(first.face, turns: 3));
    expect(find.byKey(const Key('partial-scramble-progress')), findsNothing);
    expect(find.text('1/2'), findsNothing);
    expect(_scrambleCaptions(tester), initialCaptions);
    expect(
      tester.getRect(find.byKey(const Key('scramble-text'))),
      initialScrambleRect,
    );
    expect(
      tester.getRect(find.byKey(const Key('next-scramble-move'))),
      initialFirstTokenRect,
    );
    expect(
      tester.getRect(find.byKey(const Key('scramble-step-1'))),
      initialSecondTokenRect,
    );
    final partialStep = tester.widget<Container>(
      find.byKey(const Key('next-scramble-move')),
    );
    final partialDecoration = partialStep.decoration! as BoxDecoration;
    final partialGradient = partialDecoration.gradient! as LinearGradient;
    expect(partialGradient.stops, [0, 0.5, 0.5, 1]);
    expect(find.textContaining('current step 1 of 2 turns'), findsOneWidget);
    expect(
      find.bySemanticsLabel(
        '${first.notation}, next move, partially completed, 1 of 2 turns',
      ),
      findsOneWidget,
    );
    expect(find.textContaining('Wrong turn detected'), findsNothing);

    gateway.addEvent(
      SmartCubeMoveEvent(
        move: CubeMove(first.face, turns: 3),
        serial: 2,
        receivedAt: DateTime.utc(2026),
        hostTimestamp: Duration.zero,
      ),
    );
    await tester.pump();

    expect(practice.completedScrambleMoveCount, 1);
    expect(practice.partialScrambleMoveTurnCount, 0);
    expect(find.byKey(const Key('partial-scramble-progress')), findsNothing);
    final completedStep = find.byKey(const Key('scramble-step-0'));
    expect(completedStep, findsOneWidget);
    final completedStepText = tester.widget<Text>(
      find.descendant(of: completedStep, matching: find.byType(Text)),
    );
    expect(completedStepText.style?.decoration, TextDecoration.lineThrough);

    final expectedNext = practice.scrambleGuidance.first;
    final wrong = CubeMove(
      CubeFace.values.firstWhere(
        (face) => face != expectedNext.face && face != first.face,
      ),
    );
    gateway.addEvent(
      SmartCubeMoveEvent(
        move: wrong,
        serial: 3,
        receivedAt: DateTime.utc(2026),
        hostTimestamp: Duration.zero,
      ),
    );
    await tester.pump();

    final secondWrong = CubeMove(
      CubeFace.values.firstWhere(
        (face) =>
            face != expectedNext.face &&
            face != first.face &&
            face != wrong.face,
      ),
    );
    gateway.addEvent(
      SmartCubeMoveEvent(
        move: secondWrong,
        serial: 4,
        receivedAt: DateTime.utc(2026),
        hostTimestamp: Duration.zero,
      ),
    );
    await tester.pump();

    expect(practice.scrambleRecoveryMoves, [
      secondWrong.inverse,
      wrong.inverse,
    ]);
    expect(
      find.text('Wrong turn detected · 2 recovery moves needed'),
      findsOneWidget,
    );
    expect(find.textContaining('CORRECT'), findsNothing);
    expect(practice.completedScrambleMoveCount, 1);
    expect(find.byKey(const Key('scramble-recovery-step-0')), findsOneWidget);
    expect(find.byKey(const Key('scramble-recovery-step-1')), findsOneWidget);

    final inlineMoveText = tester
        .widgetList<Text>(
          find.descendant(
            of: find.byKey(const Key('scramble-text')),
            matching: find.byType(Text),
          ),
        )
        .map((text) => text.data)
        .whereType<String>()
        .toList();
    expect(inlineMoveText.take(4), [
      first.notation,
      secondWrong.inverse.notation,
      wrong.inverse.notation,
      expectedNext.notation,
    ]);

    final nextRecovery = tester.widget<Container>(
      find.byKey(const Key('next-scramble-move')),
    );
    final nextRecoveryDecoration = nextRecovery.decoration! as BoxDecoration;
    expect(
      nextRecoveryDecoration.color,
      CrubikColors.warning.withValues(alpha: 0.22),
    );
    expect(nextRecoveryDecoration.border!.top.width, 1.5);
    expect(
      find.bySemanticsLabel(
        RegExp(
          'Wrong turn detected.*Recovery sequence: '
          '${secondWrong.inverse.notation} ${wrong.inverse.notation}',
        ),
      ),
      findsOneWidget,
    );
    semantics.dispose();

    var serial = 5;
    gateway.addEvent(
      SmartCubeMoveEvent(
        move: secondWrong.inverse,
        serial: serial++,
        receivedAt: DateTime.utc(2026),
        hostTimestamp: Duration.zero,
      ),
    );
    await tester.pump();
    expect(practice.scrambleRecoveryMoves, [wrong.inverse]);
    expect(
      find.text('Wrong turn detected · 1 recovery move needed'),
      findsOneWidget,
    );
    expect(find.byKey(const Key('scramble-recovery-step-0')), findsOneWidget);
    expect(find.byKey(const Key('scramble-recovery-step-1')), findsNothing);

    tester.view.physicalSize = const Size(1200, 800);
    await tester.pump();
    expect(find.byKey(const Key('practice-desktop-layout')), findsOneWidget);
    expect(find.byKey(const Key('scramble-recovery-step-0')), findsOneWidget);
    expect(tester.takeException(), isNull);

    gateway.addEvent(
      SmartCubeMoveEvent(
        move: wrong.inverse,
        serial: serial++,
        receivedAt: DateTime.utc(2026),
        hostTimestamp: Duration.zero,
      ),
    );
    await tester.pump();
    expect(practice.scrambleRecoveryMoves, isEmpty);
    expect(practice.guidanceIsCorrection, isFalse);
    expect(practice.nextScrambleMove, expectedNext);
    expect(find.textContaining('Wrong turn detected'), findsNothing);
    expect(find.byKey(const Key('scramble-recovery-step-0')), findsNothing);
    expect(find.byKey(const Key('next-scramble-move')), findsOneWidget);

    for (final move in [...practice.scrambleGuidance]) {
      gateway.addEvent(
        SmartCubeMoveEvent(
          move: move,
          serial: serial++,
          receivedAt: DateTime.utc(2026),
          hostTimestamp: Duration.zero,
        ),
      );
      await tester.pump();
    }

    expect(practice.phase, PracticePhase.inspectionDelay);
    expect(practice.completedScrambleMoveCount, practice.scramble.moves.length);
    expect(find.byKey(const Key('practice-desktop-layout')), findsOneWidget);
    expect(find.byKey(const Key('scramble-text')), findsNothing);
    expect(find.byKey(const Key('scramble-guidance')), findsNothing);
    expect(find.text('GET READY'), findsWidgets);
    expect(find.text('ABORT'), findsOneWidget);
    expect(find.byKey(const Key('timer-display')), findsOneWidget);
    expect(find.byKey(const Key('readiness-stage')), findsOneWidget);
    expect(find.byKey(const Key('cube-3d-canvas')), findsNothing);
    expect(find.byKey(const Key('manual-move-input')), findsNothing);
    expect(
      tester
          .widget<FilledButton>(find.byKey(const Key('timer-toggle')))
          .onPressed,
      isNotNull,
    );
    now = now.add(PracticeController.defaultPreInspectionDelay);
    await tester.pump(const Duration(milliseconds: 31));

    expect(practice.phase, PracticePhase.inspection);
    expect(find.text('INSPECTION'), findsOneWidget);
    expect(find.text('ABORT'), findsOneWidget);
    expect(find.byKey(const Key('cube-3d-canvas')), findsOneWidget);
    expect(find.byKey(const Key('manual-move-input')), findsNothing);
    expect(find.byKey(const Key('session-summary-panel')), findsNothing);
    final cubeRect = tester.getRect(find.byKey(const Key('cube-panel')));
    final timerRect = tester.getRect(
      find.byKey(const Key('focus-timer-panel')),
    );
    final actionRect = tester.getRect(
      find.byKey(const Key('focus-action-bar')),
    );
    expect(
      timerRect.top - cubeRect.top,
      closeTo(cubeRect.bottom - actionRect.bottom, 1),
    );
    expect(practice.currentMoves, isEmpty);

    gateway.addEvent(
      SmartCubeMoveEvent(
        move: CubeMove.parse('R'),
        serial: serial,
        receivedAt: now,
        hostTimestamp: now.difference(DateTime.utc(2026)),
      ),
    );
    await tester.pump();
    expect(practice.phase, PracticePhase.solving);
    expect(practice.currentMoves, [CubeMove.parse('R')]);

    await tester.tap(find.byKey(const Key('timer-toggle')));
    await tester.pumpAndSettle();
    expect(find.text('Abort solve?'), findsOneWidget);
    expect(practice.phase, PracticePhase.solving);
    await tester.tap(find.text('Discard').hitTestable());
    await tester.pumpAndSettle();
    expect(practice.solves, isEmpty);
    expect(practice.phase, PracticePhase.needsSolvedCube);
    expect(
      find.text('Solve the physical cube before scrambling'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('connection dialog offers supported scan and demo mode', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);

    final practice = createTestPracticeController();
    final gateway = _SilentCubeConnectionGateway(
      supportedProtocolDisplayNames: const [
        'Test protocol A',
        'Test protocol B',
      ],
    );
    final connection = CubeConnectionController(gateway: gateway);
    addTearDown(practice.dispose);
    addTearDown(connection.dispose);

    await tester.pumpWidget(
      CrubikApp(practiceController: practice, connectionController: connection),
    );
    await tester.tap(find.byKey(const Key('connect-smart-cube-choice')));
    await tester.pumpAndSettle();

    expect(
      find.text('Supported protocols: Test protocol A and Test protocol B'),
      findsOneWidget,
    );
    expect(find.text('Scan nearby'), findsOneWidget);
    expect(find.byKey(const Key('use-demo-cube-dialog')), findsOneWidget);
    expect(gateway.startScanCount, 0);
    expect(
      find.text(
        'Cube turns update the live model and timer. Use the demo cube to practice without hardware.',
      ),
      findsOneWidget,
    );
    expect(find.textContaining('timer locally'), findsNothing);

    await tester.tap(find.byKey(const Key('use-demo-cube-dialog')));
    await tester.pumpAndSettle();
    expect(practice.inputMode, PracticeInputMode.demo);
    expect(connection.isConnected, isFalse);
    expect(find.byKey(const Key('manual-moves-button')), findsNothing);
    expect(find.byKey(const Key('reset-scramble')), findsNothing);
    expect(find.byKey(const Key('manual-move-input')), findsNothing);
  });

  for (final size in [const Size(390, 844), const Size(1200, 800)]) {
    testWidgets(
      'start view shows and stops automatic reconnect at ${size.width.toInt()}px',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = size;
        addTearDown(tester.view.reset);

        final practice = createTestPracticeController();
        final gateway = _SilentCubeConnectionGateway();
        final connection = CubeConnectionController(
          gateway: gateway,
          rememberedCubeStore: _FakeRememberedCubeStore(
            _supportedGan.id,
            name: _supportedGan.name,
          ),
        );
        addTearDown(practice.dispose);
        addTearDown(connection.dispose);

        await tester.pumpWidget(
          CrubikApp(
            practiceController: practice,
            connectionController: connection,
          ),
        );
        await tester.pump();
        await tester.pump();

        expect(
          connection.automaticReconnectPhase,
          AutomaticReconnectPhase.searching,
        );
        expect(
          find.byKey(const Key('automatic-reconnect-status')),
          findsOneWidget,
        );
        expect(find.text('Looking for GAN12ui'), findsOneWidget);
        expect(
          find.byKey(const Key('stop-automatic-reconnect')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);

        await tester.tap(find.byKey(const Key('stop-automatic-reconnect')));
        await tester.pump();

        expect(gateway.stopScanCount, 1);
        expect(connection.status, CubeConnectionStatus.disconnected);
        expect(
          connection.automaticReconnectPhase,
          AutomaticReconnectPhase.inactive,
        );
        expect(
          find.byKey(const Key('automatic-reconnect-status')),
          findsNothing,
        );
      },
    );
  }

  testWidgets('automatic reconnect cannot be stopped after connecting begins', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);

    final connectGate = Completer<void>();
    final practice = createTestPracticeController();
    final gateway = _SilentCubeConnectionGateway(connectGate: connectGate);
    final connection = CubeConnectionController(
      gateway: gateway,
      rememberedCubeStore: _FakeRememberedCubeStore(
        _supportedGan.id,
        name: _supportedGan.name,
      ),
    );
    addTearDown(practice.dispose);
    addTearDown(connection.dispose);

    await tester.pumpWidget(
      CrubikApp(practiceController: practice, connectionController: connection),
    );
    await tester.pump();
    await tester.pump();
    gateway.addDevice(_supportedGan);
    await tester.pump();
    await tester.pump();

    expect(
      connection.automaticReconnectPhase,
      AutomaticReconnectPhase.connecting,
    );
    expect(find.text('Connecting to GAN12ui'), findsOneWidget);
    expect(find.byKey(const Key('stop-automatic-reconnect')), findsNothing);
    expect(tester.takeException(), isNull);

    connectGate.complete();
    await tester.pumpAndSettle();

    expect(connection.isConnected, isTrue);
    expect(
      connection.automaticReconnectPhase,
      AutomaticReconnectPhase.inactive,
    );
  });

  testWidgets('connection dialog groups cubes and other BLE devices', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);

    final practice = createTestPracticeController();
    final gateway = _SilentCubeConnectionGateway();
    final connection = CubeConnectionController(gateway: gateway);
    addTearDown(practice.dispose);
    addTearDown(connection.dispose);

    await tester.pumpWidget(
      CrubikApp(practiceController: practice, connectionController: connection),
    );
    await tester.tap(find.byKey(const Key('connect-cube-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Scan nearby'));
    await tester.pump();

    gateway
      ..addDevice(
        const CubeDeviceCandidate(
          id: 'moyu-wcu',
          name: 'WCU_MY32',
          vendor: CubeVendor.moyu,
          protocolFamily: CubeProtocolFamily.moyu32,
          supportStatus: CubeSupportStatus.supported,
          adapterId: 'moyu32',
          rssi: -35,
        ),
      )
      ..addDevice(
        const CubeDeviceCandidate(
          id: 'speaker',
          name: 'Desk speaker',
          rssi: -20,
        ),
      );
    await tester.pump();

    expect(find.text('Cubes'), findsOneWidget);
    expect(find.text('Other available devices'), findsOneWidget);
    expect(find.text('WCU_MY32'), findsOneWidget);
    expect(find.text('MOYU · -35 dBm'), findsOneWidget);
    final connect = find.byKey(const Key('connect-device-moyu-wcu'));
    final tile = find
        .ancestor(of: connect, matching: find.byType(Container))
        .first;
    expect(
      tester.getRect(connect).right,
      closeTo(tester.getRect(tile).right - 12, 2),
    );
    expect(
      tester.getRect(connect).left -
          tester.getRect(find.text('WCU_MY32')).right,
      greaterThanOrEqualTo(12),
    );
    expect(
      tester.getTopLeft(find.text('WCU_MY32')).dy,
      lessThan(tester.getTopLeft(find.text('Other available devices')).dy),
    );

    await tester.drag(
      find.byKey(const Key('discovered-device-list')),
      const Offset(0, -220),
    );
    await tester.pumpAndSettle();

    expect(find.text('Desk speaker'), findsOneWidget);
    expect(
      find.textContaining('Not identified as a smart cube'),
      findsOneWidget,
    );
    expect(find.text('Connect'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await connection.stopScan();
    await tester.pump();
  });

  testWidgets('only the selected cube shows a connecting label', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);

    final connectGate = Completer<void>();
    final practice = createTestPracticeController();
    final gateway = _SilentCubeConnectionGateway(connectGate: connectGate);
    final connection = CubeConnectionController(gateway: gateway);
    addTearDown(practice.dispose);
    addTearDown(connection.dispose);

    await tester.pumpWidget(
      CrubikApp(practiceController: practice, connectionController: connection),
    );
    await tester.tap(find.byKey(const Key('connect-cube-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Scan nearby'));
    await tester.pump();

    gateway
      ..addDevice(_supportedMoyu32)
      ..addDevice(
        const CubeDeviceCandidate(
          id: 'gan-test',
          name: 'GAN12ui',
          vendor: CubeVendor.gan,
          protocolFamily: CubeProtocolFamily.gan,
          supportStatus: CubeSupportStatus.supported,
          adapterId: 'gan-family',
          rssi: -50,
        ),
      );
    await tester.pump();

    await tester.tap(find.byKey(const Key('connect-device-moyu32-test')));
    await tester.pump();

    expect(find.text('Connecting…'), findsOneWidget);
    expect(find.text('Connect'), findsOneWidget);
    expect(connection.connectingDeviceId, _supportedMoyu32.id);
    expect(
      tester
          .widget<FilledButton>(
            find.byKey(const Key('connect-device-gan-test')),
          )
          .onPressed,
      isNull,
    );

    connectGate.complete();
    await tester.pumpAndSettle();
    expect(connection.isConnected, isTrue);
    expect(connection.connectingDeviceId, isNull);
  });

  for (final size in [const Size(390, 844), const Size(1200, 800)]) {
    testWidgets(
      'connected MoYu32 battery fits ${size.width.toInt()}px viewport',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = size;
        addTearDown(tester.view.reset);

        final practice = createTestPracticeController();
        final gateway = _SilentCubeConnectionGateway();
        final connection = CubeConnectionController(gateway: gateway);
        addTearDown(practice.dispose);
        addTearDown(connection.dispose);
        await connection.connect(_supportedMoyu32);
        gateway.addBatteryLevel(64);
        await tester.pump();

        await tester.pumpWidget(
          CrubikApp(
            practiceController: practice,
            connectionController: connection,
          ),
        );
        await tester.tap(find.byKey(const Key('connect-cube-button')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));

        expect(find.text('BLE link active · 64% battery'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('connection dialog explains unsupported legacy MoYu MHC cubes', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);

    final practice = createTestPracticeController();
    final gateway = _SilentCubeConnectionGateway();
    final connection = CubeConnectionController(gateway: gateway);
    addTearDown(practice.dispose);
    addTearDown(connection.dispose);

    await tester.pumpWidget(
      CrubikApp(practiceController: practice, connectionController: connection),
    );
    await tester.tap(find.byKey(const Key('connect-cube-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Scan nearby'));
    await tester.pump();

    gateway.addDevice(
      const CubeDeviceCandidate(
        id: 'moyu-v10',
        name: 'MHC-AB12',
        vendor: CubeVendor.moyu,
        protocolFamily: CubeProtocolFamily.moyuMhc,
        supportStatus: CubeSupportStatus.detectedUnsupported,
        rssi: -35,
        supportMessage:
            'Legacy MoYu MHC cubes are detected, but their protocol is not supported yet.',
      ),
    );
    await tester.pump();

    expect(find.text('MHC-AB12'), findsOneWidget);
    expect(find.text('MOYU · Detected, not supported yet'), findsOneWidget);
    expect(find.textContaining('Legacy MoYu MHC'), findsOneWidget);
    expect(find.text('Connect'), findsNothing);
    expect(tester.takeException(), isNull);

    await connection.stopScan();
    await tester.pump();
  });

  testWidgets('unsupported cubes without curated copy use a safe fallback', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);

    final practice = createTestPracticeController();
    final gateway = _SilentCubeConnectionGateway();
    final connection = CubeConnectionController(gateway: gateway);
    addTearDown(practice.dispose);
    addTearDown(connection.dispose);

    await tester.pumpWidget(
      CrubikApp(practiceController: practice, connectionController: connection),
    );
    await tester.tap(find.byKey(const Key('connect-cube-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Scan nearby'));
    await tester.pump();

    gateway.addDevice(
      const CubeDeviceCandidate(
        id: 'unsupported-cube',
        name: 'Unsupported cube',
        vendor: CubeVendor.moyu,
        protocolFamily: CubeProtocolFamily.moyuMhc,
        supportStatus: CubeSupportStatus.detectedUnsupported,
        rssi: -40,
      ),
    );
    await tester.pump();

    expect(
      find.text('This smart-cube protocol is not supported yet.'),
      findsOneWidget,
    );
    expect(find.text('Connect'), findsNothing);
    expect(tester.takeException(), isNull);

    await connection.stopScan();
    await tester.pump();
  });

  testWidgets('failed connection offers redacted diagnostics export', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);

    final practice = createTestPracticeController();
    final gateway = _SilentCubeConnectionGateway(
      connectError: const CubeConnectionFailure(
        CubeConnectionFailureCode.handshakeFailed,
        'Handshake timed out.',
      ),
    );
    final connection = CubeConnectionController(gateway: gateway);
    addTearDown(practice.dispose);
    addTearDown(connection.dispose);
    String? copiedDiagnostics;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'Clipboard.setData') {
            copiedDiagnostics =
                (call.arguments as Map<Object?, Object?>)['text'] as String;
          }
          return null;
        });
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null),
    );

    await tester.pumpWidget(
      CrubikApp(practiceController: practice, connectionController: connection),
    );
    await tester.tap(find.byKey(const Key('connect-cube-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Scan nearby'));
    await tester.pump();
    gateway.addDevice(_supportedMoyu32);
    await tester.pump();
    await tester.tap(find.text('Connect'));
    await tester.pumpAndSettle();

    expect(
      find.textContaining('did not return a valid initial state'),
      findsOneWidget,
    );
    expect(find.text('Copy diagnostics'), findsOneWidget);
    await tester.tap(find.text('Copy diagnostics'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.takeException(), isNull);
    expect(copiedDiagnostics, contains('protocol=moyu32'));
    expect(copiedDiagnostics, isNot(contains(_supportedMoyu32.name)));
    expect(find.text('Redacted Bluetooth diagnostics copied'), findsOneWidget);
  });
}

void _expectCubePanelCaptionAnchors(WidgetTester tester) {
  final cubePanelRect = tester.getRect(find.byKey(const Key('cube-panel')));
  final scramblePanelRect = tester.getRect(
    find.byKey(const Key('scramble-panel')),
  );
  final headerRect = tester.getRect(find.byKey(const Key('cube-stage-header')));
  final labelRect = tester.getRect(find.byKey(const Key('cube-stage-label')));
  final statusRect = tester.getRect(
    find.byKey(const Key('cube-connection-status')),
  );
  final scrambleLabelRect = tester.getRect(find.text('SCRAMBLE'));
  final referenceInset = scrambleLabelRect.left - scramblePanelRect.left;

  expect(headerRect.left - cubePanelRect.left, closeTo(referenceInset, 0.01));
  expect(labelRect.left - cubePanelRect.left, closeTo(referenceInset, 0.01));
  expect(cubePanelRect.right - statusRect.right, closeTo(referenceInset, 0.01));
  expect(labelRect.center.dy, closeTo(statusRect.center.dy, 0.01));
}

List<String> _scrambleCaptions(WidgetTester tester) => tester
    .widgetList<Text>(
      find.descendant(
        of: find.byKey(const Key('scramble-text')),
        matching: find.byType(Text),
      ),
    )
    .map((text) => text.data)
    .whereType<String>()
    .toList();

final class _DoubleTurnRandom implements Random {
  int _faceIndex = 0;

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

const _supportedGan = CubeDeviceCandidate(
  id: 'gan-test',
  name: 'GAN12ui',
  vendor: CubeVendor.gan,
  protocolFamily: CubeProtocolFamily.gan,
  supportStatus: CubeSupportStatus.supported,
  adapterId: 'gan-family',
);

const _supportedMoyu32 = CubeDeviceCandidate(
  id: 'moyu32-test',
  name: 'WCU_MY32_ABCD',
  vendor: CubeVendor.moyu,
  protocolFamily: CubeProtocolFamily.moyu32,
  supportStatus: CubeSupportStatus.supported,
  adapterId: 'moyu32',
);

final class _SilentCubeConnectionGateway implements CubeConnectionGateway {
  _SilentCubeConnectionGateway({
    this.connectError,
    this.connectGate,
    this.supportedProtocolDisplayNames = const [
      'GAN Gen2–4',
      'MoYu AI 2023',
      'MoYu32',
    ],
    SmartCubeEvent? initialEvent,
  }) : _session = _SilentSmartCubeSession(stateOnRequest: initialEvent);

  final Object? connectError;
  String? failedDeviceId;
  final Completer<void>? connectGate;
  @override
  final List<String> supportedProtocolDisplayNames;
  final _scanController = StreamController<CubeDeviceCandidate>.broadcast();
  _SilentSmartCubeSession _session;
  SmartCubeEvent? nextInitialEvent;
  bool _closed = false;
  int startScanCount = 0;
  int stopScanCount = 0;

  @override
  Stream<CubeDeviceCandidate> get scanResults => _scanController.stream;

  @override
  Future<bool> isBluetoothAvailable() async => true;

  @override
  Future<SmartCubeSession> connect(
    CubeDeviceCandidate device, {
    CubeDiagnosticSink? onDiagnostic,
  }) async {
    onDiagnostic?.call('adapter.selected', device.adapterId);
    await connectGate?.future;
    final error = connectError;
    if (error != null) throw error;
    if (device.id == failedDeviceId) throw StateError('Handshake failed');
    if (_session._closed) {
      _session = _SilentSmartCubeSession(stateOnRequest: nextInitialEvent);
    }
    return _session;
  }

  @override
  Future<bool> hasPermissions() async => true;

  @override
  Future<void> requestPermissions() async {}

  @override
  Future<void> startScan() async {
    startScanCount++;
  }

  @override
  Future<void> stopScan() async {
    stopScanCount++;
  }

  void addEvent(SmartCubeEvent event) => _session.addEvent(event);

  void loseConnection() => _session._linkStates.add(false);

  void addBatteryLevel(int batteryLevel) =>
      _session.addBatteryLevel(batteryLevel);

  void addDevice(CubeDeviceCandidate device) => _scanController.add(device);

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    await _scanController.close();
    await _session.close();
  }
}

final class _SilentSmartCubeSession implements SmartCubeSession {
  _SilentSmartCubeSession({this.stateOnRequest});

  final SmartCubeEvent? stateOnRequest;
  final _eventController = StreamController<SmartCubeEvent>();
  final _batteryController = StreamController<int>.broadcast();
  final _linkStates = StreamController<bool>.broadcast();
  bool _closed = false;

  @override
  CubeCapabilities get capabilities =>
      const CubeCapabilities(initialState: true, battery: true);

  @override
  Stream<bool> get connectionStates => _linkStates.stream;

  @override
  Stream<int> get batteryLevels => _batteryController.stream;

  @override
  Stream<SmartCubeEvent> get events => _eventController.stream;

  void addEvent(SmartCubeEvent event) => _eventController.add(event);

  void addBatteryLevel(int batteryLevel) =>
      _batteryController.add(batteryLevel);

  @override
  Future<void> start() async {
    final event = stateOnRequest;
    if (event != null) _eventController.add(event);
  }

  @override
  Future<void> requestState() async {}

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    unawaited(_eventController.close());
    unawaited(_batteryController.close());
    unawaited(_linkStates.close());
  }
}

final class _FakeRememberedCubeStore implements RememberedCubeStore {
  _FakeRememberedCubeStore(this.deviceId, {this.name});

  String? deviceId;
  String? name;

  @override
  Future<RememberedCube?> load() async {
    final id = deviceId;
    return id == null ? null : RememberedCube(deviceId: id, name: name);
  }

  @override
  Future<void> save(RememberedCube cube) async {
    deviceId = cube.deviceId;
    name = cube.name;
  }
}
