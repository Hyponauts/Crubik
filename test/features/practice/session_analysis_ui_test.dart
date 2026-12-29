import 'dart:async';

import 'package:crubik/app/crubik_app.dart';
import 'package:crubik/features/cube/application/cube_connection_controller.dart';
import 'package:crubik/features/cube/application/cube_connection_gateway.dart';
import 'package:crubik/features/cube/domain/cube_model.dart';
import 'package:crubik/features/cube/domain/cube_connection_diagnostics.dart';
import 'package:crubik/features/cube/domain/smart_cube_device.dart';
import 'package:crubik/features/cube/domain/smart_cube_event.dart';
import 'package:crubik/features/practice/application/practice_controller.dart';
import 'package:crubik/features/practice/domain/solve_analysis.dart';
import 'package:crubik/features/practice/domain/solve_average.dart';
import 'package:crubik/features/practice/domain/solve_record.dart';
import 'package:crubik/features/practice/domain/solve_method.dart';
import 'package:crubik/features/practice/domain/solve_recording.dart';
import 'package:crubik/features/practice/presentation/widgets/practice_formatters.dart';
import 'package:flutter/material.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/practice_controller_factory.dart';
import '../../support/practice_test_clock.dart';

Future<void> _openHistory(WidgetTester tester) async {
  await tester.tap(find.text('Analyze').last);
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const Key('charts-section-HISTORY')));
}

void main() {
  testWidgets('rotation keeps History, the selected average and its tab', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    const portrait = Size(430, 932);
    tester.view.physicalSize = portrait;
    addTearDown(tester.view.reset);
    final repository = await _repositoryWithAnalysedSolves(count: 12);
    final practice = createTestPracticeController(repository: repository)
      ..activateDemoInput();
    final connection = CubeConnectionController(gateway: _SilentGateway());
    addTearDown(practice.dispose);
    addTearDown(connection.dispose);
    await tester.pumpWidget(
      CrubikApp(practiceController: practice, connectionController: connection),
    );
    await tester.pumpAndSettle();
    await _openHistory(tester);
    await tester.pumpAndSettle();
    await tester.tap(find.text('AO5').last);
    await tester.pumpAndSettle();
    final average = practice.averagesFor(SolveAverageKind.ao5).first;
    await tester.tap(find.byKey(Key('average-row-${average.id}')));
    await tester.pumpAndSettle();
    final detail = find.byKey(Key('average-detail-${average.id}'));
    await tester.tap(
      find.descendant(of: detail, matching: find.text('SOLVES')),
    );
    await tester.pumpAndSettle();
    for (final size in [const Size(932, 430), portrait]) {
      tester.view.physicalSize = size;
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('analyze-history-tabs')), findsOneWidget);
      expect(detail, findsOneWidget);
      expect(find.byKey(const Key('average-member-solves')), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });

  Finder liveAnnouncementFor(Finder message) => find.ancestor(
    of: message,
    matching: find.byWidgetPredicate(
      (widget) => widget is Semantics && widget.properties.liveRegion == true,
    ),
  );

  for (final size in [const Size(320, 568), const Size(1200, 800)]) {
    testWidgets('only a slow history write shows a notice at $size', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.reset);
      final repository = _GatedAnalysisRepository(
        MemorySolveHistoryRepository(),
        '',
      );
      final practice = createTestPracticeController(
        repository: repository,
        preInspectionDelay: Duration.zero,
        inspectionDuration: Duration.zero,
      )..activateDemoInput();
      final connection = CubeConnectionController(gateway: _SilentGateway());
      addTearDown(practice.dispose);
      addTearDown(connection.dispose);
      await tester.pumpWidget(
        CrubikApp(
          practiceController: practice,
          connectionController: connection,
        ),
      );
      await tester.pumpAndSettle();

      final review = find.byKey(const Key('finish-card'));
      final saving = find.text('Saving history…');

      final fastWrite = repository.writeGate = Completer<void>();
      practice.startSolve();
      practice.stopSolve();
      await tester.pump();
      final initialReview = tester.getRect(review);
      expect(practice.hasPendingHistoryWrites, isTrue);
      expect(saving, findsNothing);

      await tester.pump(const Duration(milliseconds: 100));
      fastWrite.complete();
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 500));
      expect(practice.hasPendingHistoryWrites, isFalse);
      expect(saving, findsNothing);
      expect(tester.getRect(review), initialReview);

      practice.continueAfterSolve();
      await tester.pumpAndSettle();
      final slowWrite = repository.writeGate = Completer<void>();
      practice.startSolve();
      practice.stopSolve();
      await tester.pump();
      final slowReview = tester.getRect(review);
      await tester.pump(const Duration(milliseconds: 499));
      expect(saving, findsNothing);

      await tester.pump(const Duration(milliseconds: 1));
      expect(saving, findsOneWidget);
      expect(liveAnnouncementFor(saving), findsNothing);
      expect(practice.hasPendingHistoryWrites, isTrue);
      expect(tester.getRect(review), slowReview);

      slowWrite.complete();
      await tester.pumpAndSettle();
      expect(saving, findsNothing);
      expect(tester.getRect(review), slowReview);
      expect(
        (await repository.load()).map((solve) => solve.id),
        unorderedEquals(practice.solves.map((solve) => solve.id)),
      );
    });
  }

  testWidgets('a history save failure appears immediately and can be retried', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 568);
    addTearDown(tester.view.reset);
    final repository = _GatedAnalysisRepository(
      MemorySolveHistoryRepository(),
      '',
    )..writeGate = Completer<void>();
    final practice = createTestPracticeController(
      repository: repository,
      preInspectionDelay: Duration.zero,
      inspectionDuration: Duration.zero,
    )..activateDemoInput();
    final connection = CubeConnectionController(gateway: _SilentGateway());
    addTearDown(practice.dispose);
    addTearDown(connection.dispose);
    await tester.pumpWidget(
      CrubikApp(practiceController: practice, connectionController: connection),
    );
    await tester.pumpAndSettle();

    practice.startSolve();
    practice.stopSolve();
    await tester.pump();
    final review = find.byKey(const Key('finish-card'));
    final initialReview = tester.getRect(review);
    expect(find.text('Saving history…'), findsNothing);
    expect(await repository.load(), isEmpty);

    final failure = find.textContaining('History changes not saved.');
    repository.failWrite = true;
    repository.writeGate!.complete();
    await tester.pump();
    expect(failure, findsOneWidget);
    expect(liveAnnouncementFor(failure), findsOneWidget);
    expect(find.text('Saving history…'), findsNothing);
    expect(tester.getRect(review), initialReview);

    repository.failWrite = false;
    await tester.tap(find.text('RETRY'));
    await tester.pumpAndSettle();
    expect(find.text('RETRY'), findsNothing);
    expect(find.text('Saving history…'), findsNothing);
    expect((await repository.load()).single.id, practice.solves.single.id);
  });

  for (final size in [const Size(320, 568), const Size(1200, 800)]) {
    testWidgets(
      'long histories align dates and retain DNF Ao12 details at $size',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = size;
        addTearDown(tester.view.reset);
        final repository = await _repositoryWithAnalysedSolves(
          count: 1012,
          failures: {1011, 1012},
        );
        final practice = createTestPracticeController(repository: repository)
          ..activateDemoInput();
        final connection = CubeConnectionController(gateway: _SilentGateway());
        addTearDown(practice.dispose);
        addTearDown(connection.dispose);
        await tester.pumpWidget(
          CrubikApp(
            practiceController: practice,
            connectionController: connection,
          ),
        );
        await tester.pumpAndSettle();
        await _openHistory(tester);
        await tester.pumpAndSettle();

        Finder inside(Finder parent, String label) =>
            find.descendant(of: parent, matching: find.text(label));
        double dateX(Finder row, String date, {bool single = false}) => tester
            .getTopLeft(
              single
                  ? find.descendant(
                      of: row,
                      matching: find.byWidgetPredicate(
                        (widget) =>
                            widget is Text && widget.semanticsLabel == date,
                      ),
                    )
                  : inside(row, date),
            )
            .dx;
        final solves = practice.solves;
        final first = find.byKey(Key('solve-row-${solves[0].id}'));
        final second = find.byKey(Key('solve-row-${solves[1].id}'));
        final firstDate = formatSolveDateTime(solves[0].createdAt);
        final secondDate = formatSolveDateTime(solves[1].createdAt);
        final firstDateX = dateX(first, firstDate, single: true);
        expect(firstDateX - tester.getRect(inside(first, '#1012')).right, 12);
        await tester.scrollUntilVisible(
          second,
          60,
          scrollable: find.descendant(
            of: find.byKey(const Key('recent-solves-list')),
            matching: find.byType(Scrollable),
          ),
        );
        expect(dateX(second, secondDate, single: true), firstDateX);

        await tester.tap(find.text('AO12').last);
        await tester.pumpAndSettle();
        final average = find.byKey(
          const Key('average-row-ao12:average-solve-1012'),
        );
        expect(inside(average, 'DNF'), findsOneWidget);
        expect(
          dateX(average, firstDate) -
              tester.getRect(inside(average, '#1001')).right,
          12,
        );
        await tester.tap(average);
        await tester.pumpAndSettle();
        expect(find.text('Metrics from 9 finished solves'), findsOneWidget);
        expect(find.text('Recognition'), findsOneWidget);

        final detail = find.byKey(
          const Key('average-detail-ao12:average-solve-1012'),
        );
        Future<void> openTab(String label) async {
          final tab = inside(detail, label);
          await tester.ensureVisible(tab);
          await tester.pumpAndSettle();
          await tester.tap(tab.hitTestable());
          await tester.pumpAndSettle();
        }

        await openTab('STATS');
        expect(inside(detail, 'DNF'), findsOneWidget);
        expect(inside(detail, '0.50S'), findsAtLeast(1));
        await openTab('SOLVES');
        final member = find.byKey(
          const Key('average-member-average-solve-1012'),
        );
        final memberDate = formatSolveDateTime(
          solves[0].createdAt,
          includeYear: false,
        );
        final memberPosition = tester.getRect(inside(member, '#1012'));
        final memberDateX = dateX(member, memberDate);
        if (size.width == 320) {
          expect(
            tester.getRect(inside(member, memberDate)).top,
            greaterThan(memberPosition.bottom),
          );
          final nextMember = find.byKey(
            const Key('average-member-average-solve-1011'),
          );
          await tester.ensureVisible(nextMember);
          await tester.pumpAndSettle();
          expect(
            dateX(
              nextMember,
              formatSolveDateTime(solves[1].createdAt, includeYear: false),
            ),
            memberDateX,
          );
        } else {
          expect(memberDateX - memberPosition.right, 12);
        }
        expect(tester.takeException(), isNull);
      },
    );
  }

  for (final (size, textScale) in [
    (const Size(320, 568), 1.0),
    (const Size(390, 844), 1.0),
    (const Size(1200, 800), 1.0),
    (const Size(320, 650), 1.5),
  ]) {
    testWidgets('Single keeps two aligned lines at $size and ${textScale}x', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.reset);
      tester.platformDispatcher.textScaleFactorTestValue = textScale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final repository = MemorySolveHistoryRepository();
      final outcomes = [
        SolveOutcome.unknown,
        SolveOutcome.completed,
        SolveOutcome.dnf,
        SolveOutcome.completed,
      ];
      final results = ['Result unavailable', '25.00', 'DNF', '≤ 1:23.45'];
      for (final (index, outcome) in outcomes.indexed) {
        await repository.add(
          SolveRecord(
            id: 'history-layout-$index',
            scramble: 'R U',
            elapsed: const Duration(seconds: 25),
            elapsedUpperBound: index == 3
                ? const Duration(seconds: 83, milliseconds: 450)
                : null,
            isTimingReliable: index != 3,
            moveCount: index == 1 ? 60 : 0,
            inputSource: index == 1
                ? SolveInputSource.smartCube
                : SolveInputSource.manual,
            createdAt: DateTime.utc(2026, 12, 6, 13, 30 - index),
            outcome: outcome,
          ),
        );
      }
      final practice = createTestPracticeController(repository: repository)
        ..activateDemoInput();
      final connection = CubeConnectionController(gateway: _SilentGateway());
      addTearDown(practice.dispose);
      addTearDown(connection.dispose);
      await tester.pumpWidget(
        CrubikApp(
          practiceController: practice,
          connectionController: connection,
        ),
      );
      await tester.pumpAndSettle();
      await _openHistory(tester);
      await tester.pumpAndSettle();

      final scrollable = find.descendant(
        of: find.byKey(const Key('recent-solves-list')),
        matching: find.byType(Scrollable),
      );
      final geometry = <(double, double, double, double, double, double)>[];
      for (final (index, result) in results.indexed) {
        final id = 'history-layout-$index';
        final row = find.byKey(Key('solve-row-$id'));
        await tester.scrollUntilVisible(row, 55, scrollable: scrollable);
        await tester.pumpAndSettle();
        Finder inside(Finder matching) =>
            find.descendant(of: row, matching: matching);
        final bounds = tester.getRect(row);
        final number = tester.getRect(find.byKey(Key('solve-position-$id')));
        final telemetry = tester.getCenter(
          find.byKey(Key('single-telemetry-$id')),
        );
        final timer = tester.getCenter(find.byKey(Key('single-timing-$id')));
        final delete = tester.getCenter(
          inside(find.byIcon(Icons.delete_outline)),
        );
        final resultRect = tester.getRect(inside(find.text(result)));
        final turnsLabel = tester.getRect(inside(find.text('TURNS')));
        final tpsLabel = tester.getRect(inside(find.text('TPS')));
        expect(resultRect.left, closeTo(number.left, 0.1));
        expect(telemetry.dy, closeTo(turnsLabel.center.dy, 0.1));
        expect(telemetry.dy, closeTo(tpsLabel.center.dy, 0.1));
        expect(delete.dy, closeTo(telemetry.dy, 0.1));
        expect(timer.dx, closeTo(telemetry.dx, 0.1));
        expect(timer.dy, closeTo(resultRect.center.dy, 0.1));
        expect(timer.dy, greaterThan(telemetry.dy));
        if (index == 1) {
          expect(
            tester.getRect(inside(find.text('60'))).right,
            closeTo(turnsLabel.right, 0.1),
          );
          expect(
            tester.getRect(inside(find.text('2.4'))).right,
            closeTo(tpsLabel.right, 0.1),
          );
        }
        geometry.add((
          bounds.height,
          resultRect.left,
          telemetry.dx,
          telemetry.dy - bounds.top,
          timer.dy - bounds.top,
          delete.dx,
        ));
      }
      expect(geometry, everyElement(geometry.first));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('clock issue stays visible in Info with a verified result', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);
    final repository = await _repositoryWithAnalysedSolves(count: 1);
    final solve = (await repository.load()).single;
    final previous = (await repository.loadAnalysis(solve.id))!;
    await repository.saveAnalysis(
      solve.id,
      SolveAnalysis(
        analyzerVersion: currentSolveAnalyzerVersion,
        method: previous.method,
        protocolFamily: previous.protocolFamily,
        createdAt: previous.createdAt,
        isComplete: true,
        stages: previous.stages,
        recordingIssues: {RecordingGapReason.cubeClockDiscontinuity},
      ),
    );
    final practice = createTestPracticeController(repository: repository)
      ..activateDemoInput();
    final connection = CubeConnectionController(gateway: _SilentGateway());
    addTearDown(practice.dispose);
    addTearDown(connection.dispose);
    await tester.pumpWidget(
      CrubikApp(practiceController: practice, connectionController: connection),
    );
    await tester.pumpAndSettle();
    await _openHistory(tester);
    await tester.pumpAndSettle();
    final row = find.byKey(Key('solve-row-${solve.id}'));
    Finder inRow(String label) =>
        find.descendant(of: row, matching: find.text(label));
    final sensor = tester.getCenter(
      find.byKey(Key('single-telemetry-${solve.id}')),
    );
    final timer = tester.getCenter(
      find.byKey(Key('single-timing-${solve.id}')),
    );
    final tpsLabel = tester.getCenter(inRow('TPS'));
    final tpsValue = tester.getCenter(inRow('2.0'));
    expect(sensor.dy, tpsLabel.dy);
    expect(timer.dy, tpsValue.dy);
    expect(sensor.dx - tester.getRect(inRow('TPS')).right, greaterThan(10));
    await tester.tap(row);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('overview-axis')), findsOneWidget);
    await tester.tap(find.text('INFO'));
    await tester.pumpAndSettle();
    expect(find.text('ISSUES'), findsOneWidget);
    expect(
      find.textContaining('The cube clock reset or jumped.'),
      findsOneWidget,
    );
    expect(find.byTooltip('Eligible for averages'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final size in [const Size(390, 844), const Size(1200, 800)]) {
    testWidgets('DNF shows recorded steps without averaging them at $size', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.reset);
      final solve = SolveRecord(
        id: 'dnf',
        scramble: "D R'",
        elapsed: const Duration(seconds: 3),
        moveCount: 2,
        createdAt: DateTime.utc(2026),
        outcome: SolveOutcome.dnf,
        method: SolveMethodConfig(
          preset: SolveMethodPreset.custom,
          customStages: [
            SolveStageKind.firstLayer,
            SolveStageKind.lastLayerCornersPermuted,
            SolveStageKind.lastLayerPermuted,
          ],
        ),
      );
      final repository = MemorySolveHistoryRepository();
      await repository.add(
        solve,
        recording: SolveRecording(
          protocolFamily: CubeProtocolFamily.gan,
          cubeTimestampsAvailable: false,
          orientationAvailable: false,
          events: [
            for (var index = 0; index < 2; index++)
              RecordedMove(
                sequence: index,
                serial: index,
                hostOffset: Duration(seconds: index + 1),
                move: CubeMove.parse('R'),
                recovered: false,
              ),
          ],
        ),
      );
      final practice = createTestPracticeController(repository: repository)
        ..activateDemoInput();
      final connection = CubeConnectionController(gateway: _SilentGateway());
      addTearDown(practice.dispose);
      addTearDown(connection.dispose);
      await tester.pumpWidget(
        CrubikApp(
          practiceController: practice,
          connectionController: connection,
        ),
      );
      await tester.pumpAndSettle();
      await _openHistory(tester);
      await tester.pumpAndSettle();
      expect(find.byTooltip('Eligible for averages'), findsOneWidget);
      expect(find.byTooltip('Not eligible for step averages'), findsOneWidget);
      await tester.tap(find.byKey(const Key('solve-row-dnf')));
      await tester.pumpAndSettle();
      expect(find.text('DNF · Partial breakdown'), findsOneWidget);

      final detail = find.byKey(const Key('historical-solve-analysis'));
      Future<void> openTab(String label) async {
        final tab = find.descendant(of: detail, matching: find.text(label));
        await tester.ensureVisible(tab);
        await tester.pumpAndSettle();
        await tester.tap(tab.hitTestable());
        await tester.pumpAndSettle();
      }

      await openTab('STEPS');
      final table = find.byKey(const Key('compact-steps-table'));
      final cells = tester
          .widgetList<Text>(
            find.descendant(of: table, matching: find.byType(Text)),
          )
          .map((text) => text.data)
          .toList();
      expect(cells.sublist(11, 13), ['1.00', '1.00']);
      expect(cells.sublist(19, 24), ['DNF', 'DNF', '1', '—', '—']);
      expect(cells.sublist(25), everyElement('—'));

      await openTab('SOLUTION');
      expect(find.text('RECORDED MOVES'), findsOneWidget);
      expect(find.text('R R'), findsOneWidget);

      await openTab('INFO');
      expect(
        find.text('Counts as DNF in Ao windows. Not used in step averages.'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });
  }

  for (final hasEmptyRecording in [false, true]) {
    testWidgets('DNF keeps cached moves and timing issues with '
        '${hasEmptyRecording ? 'an empty' : 'no'} recording', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);
      final repository = MemorySolveHistoryRepository();
      final solve = SolveRecord(
        id: 'cached-dnf',
        scramble: "R' D",
        elapsed: const Duration(seconds: 3),
        moveCount: 1,
        createdAt: DateTime.utc(2026),
        outcome: SolveOutcome.dnf,
        timingIssues: {SolveTimingIssue.startNotObserved},
      );
      await repository.add(
        solve,
        recording: hasEmptyRecording
            ? SolveRecording(
                protocolFamily: CubeProtocolFamily.gan,
                cubeTimestampsAvailable: false,
                orientationAvailable: false,
                events: const [],
              )
            : null,
      );
      await repository.saveAnalysis(
        solve.id,
        SolveAnalysis(
          analyzerVersion: currentSolveAnalyzerVersion,
          method: solve.method,
          protocolFamily: 'gan',
          createdAt: solve.createdAt,
          isComplete: false,
          stages: [
            SolveStageAnalysis(
              kind: SolveStageKind.cross,
              recognitionTime: null,
              executionTime: null,
              totalTime: null,
              moves: [CubeMove.parse('R')],
              regripCount: null,
              skipped: false,
              interrupted: true,
            ),
          ],
        ),
      );
      final practice = createTestPracticeController(repository: repository)
        ..activateDemoInput();
      final connection = CubeConnectionController(gateway: _SilentGateway());
      addTearDown(practice.dispose);
      addTearDown(connection.dispose);
      await tester.pumpWidget(
        CrubikApp(
          practiceController: practice,
          connectionController: connection,
        ),
      );
      await tester.pumpAndSettle();
      await _openHistory(tester);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('solve-row-cached-dnf')));
      await tester.pumpAndSettle();

      await tester.tap(find.text('SOLUTION'));
      await tester.pumpAndSettle();
      expect(find.text('CROSS'), findsOneWidget);
      expect(find.text('R'), findsOneWidget);
      expect(find.text('RECORDED MOVES'), findsNothing);

      await tester.tap(find.text('INFO'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Eligible for averages'), findsOneWidget);
      expect(find.text('ISSUES'), findsOneWidget);
      expect(find.text('Start was not observed.'), findsOneWidget);
    });
  }

  testWidgets('recovery timeout is explained once in Info', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);
    final repository = MemorySolveHistoryRepository();
    final solve = SolveRecord(
      id: 'recovery-timeout',
      scramble: 'R U',
      elapsed: const Duration(seconds: 6),
      moveCount: 1,
      createdAt: DateTime.utc(2026),
      outcome: SolveOutcome.unknown,
      timingIssues: {SolveTimingIssue.recoveryTimedOut},
    );
    await repository.add(
      solve,
      recording: SolveRecording(
        protocolFamily: CubeProtocolFamily.gan,
        cubeTimestampsAvailable: false,
        orientationAvailable: false,
        events: [
          RecordedMove(
            sequence: 0,
            serial: 1,
            hostOffset: const Duration(seconds: 1),
            move: CubeMove.parse("U'"),
            recovered: false,
          ),
          const RecordedDataGap(
            sequence: 1,
            hostOffset: Duration(seconds: 6),
            reason: RecordingGapReason.recoveryTimeout,
          ),
        ],
      ),
    );
    final practice = createTestPracticeController(repository: repository)
      ..activateDemoInput();
    final connection = CubeConnectionController(gateway: _SilentGateway());
    addTearDown(practice.dispose);
    addTearDown(connection.dispose);
    await tester.pumpWidget(
      CrubikApp(practiceController: practice, connectionController: connection),
    );
    await tester.pumpAndSettle();
    await _openHistory(tester);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('solve-row-recovery-timeout')));
    await tester.pumpAndSettle();

    await tester.tap(find.text('SOLUTION'));
    await tester.pumpAndSettle();
    expect(find.text('Some moves were not recorded.'), findsOneWidget);

    await tester.tap(find.text('INFO'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Excluded from averages'), findsOneWidget);
    expect(
      find.text('Telemetry recovery timed out; finish not confirmed.'),
      findsOneWidget,
    );
  });

  testWidgets('Single rounds a bound upwards but marks it excluded', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 568);
    addTearDown(tester.view.reset);
    final repository = MemorySolveHistoryRepository();
    await repository.add(
      SolveRecord(
        id: 'bounded-solve',
        scramble: 'R U',
        elapsed: const Duration(seconds: 8),
        elapsedUpperBound: const Duration(seconds: 8, microseconds: 1),
        moveCount: 1,
        createdAt: DateTime.utc(2026),
        timingIssues: {SolveTimingIssue.finishNotObserved},
      ),
    );
    final practice = createTestPracticeController(repository: repository)
      ..activateDemoInput();
    final connection = CubeConnectionController(gateway: _SilentGateway());
    addTearDown(practice.dispose);
    addTearDown(connection.dispose);
    await tester.pumpWidget(
      CrubikApp(practiceController: practice, connectionController: connection),
    );
    await tester.pumpAndSettle();
    await _openHistory(tester);
    await tester.pumpAndSettle();

    expect(find.text('≤ 8.01'), findsOneWidget);
    expect(find.byTooltip('Excluded from averages'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final (viewport, saveAsDnf) in [
    (const Size(320, 568), false),
    (const Size(1200, 800), true),
  ]) {
    testWidgets('Abort can cancel or confirm on $viewport', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = viewport;
      addTearDown(tester.view.reset);
      final clock = PracticeTestClock();
      final practice = createTestPracticeController(
        clock: clock,
        monotonicClock: clock,
        preInspectionDelay: Duration.zero,
        inspectionDuration: Duration.zero,
      )..activateDemoInput();
      final connection = CubeConnectionController(gateway: _SilentGateway());
      addTearDown(practice.dispose);
      addTearDown(connection.dispose);
      await tester.pumpWidget(
        CrubikApp(
          practiceController: practice,
          connectionController: connection,
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('timer-toggle')));
      await tester.pumpAndSettle();
      final abort = find.byKey(const Key('abort-solve'));
      await tester.tap(abort.hitTestable());
      await tester.pumpAndSettle();
      expect(find.text('Abort solve?'), findsOneWidget);
      final cancel = tester.getCenter(find.text('Cancel').hitTestable());
      final discard = tester.getCenter(find.text('Discard').hitTestable());
      final save = tester.getCenter(find.text('Save as DNF').hitTestable());
      expect(discard.dy, closeTo(cancel.dy, 0.5));
      expect(save.dy, closeTo(cancel.dy, 0.5));
      expect(discard.dx, greaterThan(cancel.dx));
      expect(save.dx, greaterThan(discard.dx));

      clock.value = const Duration(seconds: 5);
      await tester.tap(find.text('Cancel').hitTestable());
      await tester.pumpAndSettle();
      expect(practice.phase, PracticePhase.solving);
      expect(practice.elapsed, const Duration(seconds: 5));
      expect(practice.solves, isEmpty);

      await tester.tap(abort.hitTestable());
      await tester.pumpAndSettle();
      tester.view.physicalSize = viewport.width < 600
          ? const Size(740, 390)
          : const Size(390, 844);
      await tester.pumpAndSettle();
      await tester.tap(
        find.text(saveAsDnf ? 'Save as DNF' : 'Discard').hitTestable(),
      );
      await tester.pumpAndSettle();
      expect(find.text('Abort solve?'), findsNothing);
      expect(practice.attemptInProgress, isFalse);
      if (saveAsDnf) {
        expect(practice.solves.single.outcome, SolveOutcome.dnf);
        expect(practice.solves.single.elapsed, const Duration(seconds: 5));
        await _openHistory(tester);
        await tester.pumpAndSettle();
        expect(find.text('DNF').hitTestable(), findsOneWidget);
        expect(find.byTooltip('Eligible for averages'), findsOneWidget);
        await tester.tap(
          find.byKey(Key('solve-row-${practice.solves.single.id}')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('SOLUTION'));
        await tester.pumpAndSettle();
        expect(find.text('No moves recorded'), findsOneWidget);
      } else {
        expect(practice.solves, isEmpty);
      }
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('smart solve can finish while the Abort dialog is open', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);
    final practice = PracticeController(
      nextScramble: () => CubeScramble.parse('R U'),
      preInspectionDelay: Duration.zero,
    );
    final connection = CubeConnectionController(gateway: _SilentGateway());
    addTearDown(practice.dispose);
    addTearDown(connection.dispose);
    await tester.pumpWidget(
      CrubikApp(practiceController: practice, connectionController: connection),
    );
    await tester.pumpAndSettle();
    practice.activateSmartCubeInput();
    practice.syncCubeState(CubeState.solved());
    for (final move in practice.scramble.moves) {
      practice.applyMove(move, fromSmartCube: true);
    }
    practice.applyMove(CubeMove.parse("U'"), fromSmartCube: true);
    await tester.pumpAndSettle();
    final token = practice.activeSolveToken!;
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pumpAndSettle();
    expect(find.text('Abort solve?'), findsOneWidget);
    expect(practice.phase, PracticePhase.solving);

    practice.applyMove(CubeMove.parse("R'"), fromSmartCube: true);
    await tester.pumpAndSettle();
    expect(find.text('Abort solve?'), findsNothing);
    practice.abortSolve(token, saveAsDnf: true);
    expect(practice.solves.single.outcome, SolveOutcome.completed);
    expect(tester.takeException(), isNull);
  });

  for (final size in [const Size(568, 320), const Size(360, 640)]) {
    testWidgets('review charts fit a constrained viewport $size', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.reset);
      final clock = PracticeTestClock();
      final practice = createTestPracticeController(
        clock: clock,
        monotonicClock: clock,
        preInspectionDelay: Duration.zero,
      );
      final connection = CubeConnectionController(gateway: _SilentGateway());
      addTearDown(practice.dispose);
      addTearDown(connection.dispose);
      await tester.pumpWidget(
        CrubikApp(
          practiceController: practice,
          connectionController: connection,
        ),
      );
      await tester.pumpAndSettle();
      practice.updateSelectedSession(
        method: SolveMethodConfig(
          preset: SolveMethodPreset.custom,
          customStages: size.width > size.height
              ? [SolveStageKind.lastLayerPermuted]
              : SolveStageKind.values,
        ),
      );
      practice.activateSmartCubeInput();
      practice.syncCubeState(CubeState.solved());
      for (final move in [
        ...practice.scramble.moves,
        ...practice.scramble.inverse.moves,
      ]) {
        clock.value += const Duration(milliseconds: 100);
        practice.applyMove(move, fromSmartCube: true);
      }
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final expand = find.byKey(const Key('expand-compact-chart'));
      if (size.width > size.height) {
        expect(expand.hitTestable(), findsOneWidget);
        await tester.tap(expand);
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('overview-axis')), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.tap(find.byTooltip('Close chart'));
        await tester.pumpAndSettle();
      }
      await tester.tap(find.text('TPS').last);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'manual move metrics stay unavailable in review, Stats and history',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);
      final clock = PracticeTestClock();
      final practice = createTestPracticeController(
        clock: clock,
        monotonicClock: clock,
        preInspectionDelay: Duration.zero,
        inspectionDuration: Duration.zero,
      )..activateDemoInput();
      final connection = CubeConnectionController(gateway: _SilentGateway());
      addTearDown(practice.dispose);
      addTearDown(connection.dispose);
      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(
        CrubikApp(
          practiceController: practice,
          connectionController: connection,
        ),
      );
      await tester.pumpAndSettle();
      practice.startSolve();
      clock.value = const Duration(seconds: 8);
      practice.stopSolve();
      await tester.pumpAndSettle();
      expect(
        tester.widget<Text>(find.byKey(const Key('finish-moves'))).data,
        '—',
      );
      expect(
        tester.widget<Text>(find.byKey(const Key('finish-tps'))).data,
        '—',
      );
      expect(
        find.bySemanticsLabel(RegExp('Unavailable turns')),
        findsOneWidget,
      );
      await tester.tap(find.text('STATS'));
      await tester.pumpAndSettle();
      for (final label in ['TURNS', 'TPS']) {
        final metric = find
            .ancestor(of: find.text(label).last, matching: find.byType(Column))
            .first;
        final value = tester.widget<Text>(
          find.descendant(of: metric, matching: find.text('—')),
        );
        expect(value.semanticsLabel, 'Unavailable');
      }
      await _openHistory(tester);
      await tester.pumpAndSettle();
      final row = find.byKey(Key('solve-row-${practice.solves.single.id}'));
      final unavailableValues = find.descendant(
        of: row,
        matching: find.text('—'),
      );
      expect(unavailableValues, findsNWidgets(2));
      expect(find.byTooltip('Not eligible for step averages'), findsOneWidget);
      expect(find.byTooltip('Eligible for averages'), findsOneWidget);
      expect(
        tester
            .widgetList<Text>(unavailableValues)
            .map((value) => value.semanticsLabel),
        everyElement('Unavailable'),
      );
      expect(tester.takeException(), isNull);
      semantics.dispose();
    },
  );

  testWidgets(
    'an outdated stored analysis is visibly marked if recording is absent',
    (tester) async {
      final repository = await _repositoryWithAnalysedSolves(count: 1);
      final solve = (await repository.load()).single;
      final old = (await repository.loadAnalysis(solve.id))!;
      await repository.saveAnalysis(
        solve.id,
        SolveAnalysis(
          analyzerVersion: oldestCompatibleFullAnalysisVersion - 1,
          method: old.method,
          protocolFamily: old.protocolFamily,
          createdAt: old.createdAt,
          isComplete: true,
          stages: old.stages,
        ),
      );
      final practice = createTestPracticeController(repository: repository)
        ..activateDemoInput();
      final connection = CubeConnectionController(gateway: _SilentGateway());
      addTearDown(practice.dispose);
      addTearDown(connection.dispose);
      await tester.pumpWidget(
        CrubikApp(
          practiceController: practice,
          connectionController: connection,
        ),
      );
      await tester.pumpAndSettle();
      await _openHistory(tester);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(Key('solve-row-${solve.id}')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('outdated-analysis-warning')),
        findsOneWidget,
      );
      expect(find.text('OUTDATED ANALYSIS'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'comparison refresh ignores an older request after a member is deleted',
    (tester) async {
      final memory = await _repositoryWithAnalysedSolves(
        varyingRecognition: true,
      );
      final repository = _GatedAnalysisRepository(memory, 'average-solve-1');
      final practice = createTestPracticeController(repository: repository)
        ..activateDemoInput();
      final connection = CubeConnectionController(gateway: _SilentGateway());
      addTearDown(practice.dispose);
      addTearDown(connection.dispose);
      await tester.pumpWidget(
        CrubikApp(
          practiceController: practice,
          connectionController: connection,
        ),
      );
      await tester.pumpAndSettle();
      await _openHistory(tester);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('solve-row-average-solve-5')));
      await tester.pumpAndSettle();
      expect(repository.started.isCompleted, isTrue);
      practice.deleteSolve('average-solve-1');
      await tester.pumpAndSettle();
      String? tooltip() => tester
          .widget<Semantics>(find.byKey(const Key('stage-bar-cross')))
          .properties
          .label;
      expect(tooltip(), contains('Recognition Ao100 0.350s'));
      repository.gate.complete();
      await tester.pumpAndSettle();
      expect(tooltip(), contains('Recognition Ao100 0.350s'));
      expect(tester.takeException(), isNull);
    },
  );
  for (final size in [const Size(740, 360), const Size(1200, 800)]) {
    testWidgets('session form scrolls with keyboard at $size', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.reset);
      final practice = createTestPracticeController()..activateDemoInput();
      final connection = CubeConnectionController(gateway: _SilentGateway());
      addTearDown(practice.dispose);
      addTearDown(connection.dispose);
      await tester.pumpWidget(
        CrubikApp(
          practiceController: practice,
          connectionController: connection,
        ),
      );
      await tester.pumpAndSettle();
      practice.updateSelectedSession(
        method: SolveMethodConfig(
          preset: SolveMethodPreset.custom,
          customStages: SolveStageKind.values,
        ),
      );
      await tester.tap(find.byKey(const Key('session-settings-button')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byType(TextField).first);
      await tester.tap(find.byType(TextField).first);
      tester.view.viewInsets = const FakeViewPadding(bottom: 180);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byType(TextField).first,
        'A long session name that remains editable with the keyboard open',
      );
      expect(tester.takeException(), isNull);
      await tester.scrollUntilVisible(
        find.text('ADD STEP'),
        100,
        scrollable: find
            .descendant(
              of: find.byKey(const Key('session-settings-scroll')),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      expect(find.text('ADD STEP').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.ensureVisible(find.byIcon(Icons.close).first);
      await tester.tap(find.byIcon(Icons.close).first);
      await tester.pumpAndSettle();
    });
  }

  testWidgets(
    'desktop Analyze keeps the session control and identifies an older review',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1280, 800);
      addTearDown(tester.view.reset);
      final clock = PracticeTestClock();
      final practice = createTestPracticeController(
        clock: clock,
        monotonicClock: clock,
        preInspectionDelay: Duration.zero,
      )..activateDemoInput();
      final connection = CubeConnectionController(gateway: _SilentGateway());
      addTearDown(practice.dispose);
      addTearDown(connection.dispose);
      await tester.pumpWidget(
        CrubikApp(
          practiceController: practice,
          connectionController: connection,
        ),
      );
      await tester.pumpAndSettle();
      practice.startSolve();
      practice.applyMove(CubeMove.parse('R'));
      clock.value = const Duration(seconds: 5);
      practice.stopSolve();
      practice.createSession(name: 'Evening Practice');
      await tester.pumpAndSettle();
      expect(find.text('SESSION: SpeedSolving'), findsOneWidget);
      await _openHistory(tester);
      await tester.pumpAndSettle();
      final button = find.byKey(const Key('session-settings-button'));
      expect(button, findsOneWidget);
      expect(
        find.descendant(of: button, matching: find.text('Evening Practice')),
        findsOneWidget,
      );
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(find.text('SESSION SETTINGS'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'reset confirmation rechecks an attempt that starts behind the dialog',
    (tester) async {
      final practice = createTestPracticeController(
        preInspectionDelay: Duration.zero,
      );
      final gateway = _SelectableGateway();
      final connection = CubeConnectionController(gateway: gateway);
      addTearDown(practice.dispose);
      addTearDown(connection.dispose);
      addTearDown(gateway.close);
      await tester.pumpWidget(
        CrubikApp(
          practiceController: practice,
          connectionController: connection,
        ),
      );
      await tester.pumpAndSettle();
      await connection.connect(_SelectableGateway.device);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('connect-cube-button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('reset-cube-state-button')));
      await tester.pumpAndSettle();
      for (final move in practice.scramble.moves) {
        practice.applyMove(move, fromSmartCube: true);
      }
      expect(practice.attemptInProgress, isTrue);
      expect(find.text('RESET').hitTestable(), findsOneWidget);
      await tester.tap(find.text('RESET').hitTestable());
      await tester.pumpAndSettle();
      expect(find.text('Reset cube state?'), findsNothing);
      expect(gateway.session.resetCount, 0);
      expect(practice.solves, isEmpty);
      expect(practice.attemptInProgress, isTrue);
      practice.abortAttempt();
    },
  );
  testWidgets('connecting a selected cube closes the connection dialog', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);
    final practice = createTestPracticeController();
    final gateway = _SelectableGateway();
    final connection = CubeConnectionController(gateway: gateway);
    addTearDown(practice.dispose);
    addTearDown(connection.dispose);
    addTearDown(gateway.close);

    await tester.pumpWidget(
      CrubikApp(practiceController: practice, connectionController: connection),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('connect-smart-cube-choice')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Scan nearby'));
    await tester.pump();
    gateway.discover();
    await tester.pump();
    await tester.tap(find.byKey(const Key('connect-device-test-cube')));
    await tester.pumpAndSettle();

    expect(connection.isConnected, isTrue);
    expect(find.byType(Dialog), findsNothing);
    expect(find.byKey(const Key('practice-mobile-layout')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'a drag inside the device list reaches later cubes on a short phone',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(844, 390);
      addTearDown(tester.view.reset);
      final practice = createTestPracticeController();
      final gateway = _SelectableGateway();
      final connection = CubeConnectionController(gateway: gateway);
      addTearDown(practice.dispose);
      addTearDown(connection.dispose);
      addTearDown(gateway.close);
      await tester.pumpWidget(
        CrubikApp(
          practiceController: practice,
          connectionController: connection,
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('connect-smart-cube-choice')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Scan nearby'));
      await tester.pump();
      for (var i = 0; i < 12; i++) {
        final id = 'cube-${i.toString().padLeft(2, '0')}';
        gateway.discover(
          CubeDeviceCandidate(
            id: id,
            name: id,
            vendor: CubeVendor.gan,
            protocolFamily: CubeProtocolFamily.gan,
            supportStatus: CubeSupportStatus.supported,
            adapterId: 'test',
          ),
        );
      }
      await tester.pump();
      final list = find.byKey(const Key('discovered-device-list'));
      final visible = tester
          .getRect(list)
          .intersect(Offset.zero & tester.view.physicalSize);
      final initial = tester.getTopLeft(list).dy;
      await tester.dragFrom(visible.center, const Offset(0, -120));
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.getTopLeft(list).dy, lessThan(initial - 30));
      final last = find.byKey(const Key('connect-device-cube-11'));
      for (var i = 0; i < 15 && last.hitTestable().evaluate().isEmpty; i++) {
        await tester.dragFrom(visible.center, const Offset(0, -155));
        await tester.pump(const Duration(milliseconds: 250));
      }
      await tester.tap(last.hitTestable());
      await tester.pumpAndSettle();
      expect(connection.isConnected, isTrue);
      expect(tester.takeException(), isNull);
    },
  );

  for (final rotate in [false, true]) {
    testWidgets(
      'GAN state reset requires physical-solve confirmation (rotate: $rotate)',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(390, 844);
        addTearDown(tester.view.reset);
        final practice = createTestPracticeController();
        final gateway = _SelectableGateway();
        final connection = CubeConnectionController(gateway: gateway);
        addTearDown(practice.dispose);
        addTearDown(connection.dispose);
        addTearDown(gateway.close);

        await tester.pumpWidget(
          CrubikApp(
            practiceController: practice,
            connectionController: connection,
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('connect-smart-cube-choice')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Scan nearby'));
        await tester.pump();
        gateway.discover();
        await tester.pump();
        await tester.tap(find.byKey(const Key('connect-device-test-cube')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('connect-cube-button')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('reset-cube-state-button')));
        await tester.pumpAndSettle();

        expect(find.text('Reset cube state?'), findsOneWidget);
        expect(gateway.session.resetCount, 0);
        await tester.tap(find.text('CANCEL'));
        await tester.pumpAndSettle();
        expect(gateway.session.resetCount, 0);

        await tester.tap(find.byKey(const Key('reset-cube-state-button')));
        await tester.pumpAndSettle();
        if (rotate) {
          tester.view.physicalSize = const Size(844, 390);
          await tester.pumpAndSettle();
          gateway.session.resetGate = Completer<void>();
        }
        await tester.tap(find.text('RESET'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        expect(gateway.session.resetCount, 1);
        if (rotate) {
          tester.view.physicalSize = const Size(390, 844);
          await tester.pump();
          expect(find.byType(CircularProgressIndicator), findsWidgets);
          gateway.session.resetGate!.complete();
          await tester.pump();
        }
        expect(connection.latestStateEvent?.serial, 1);
        await tester.runAsync(pumpEventQueue);
        await tester.pump();
        expect(
          connection.diagnosticReport,
          contains('protocol.reset.confirmed'),
        );
        expect(
          find.byKey(const Key('reset-cube-state-button')),
          findsOneWidget,
        );
        expect(
          tester
              .widget<OutlinedButton>(
                find.byKey(const Key('reset-cube-state-button')),
              )
              .onPressed,
          isNotNull,
        );
        expect(find.text('Cube confirmed its solved state.'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }

  for (final viewport in const [Size(390, 844), Size(1200, 800)]) {
    testWidgets('Ao stage tabs fit $viewport', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = viewport;
      addTearDown(tester.view.reset);
      final repository = await _repositoryWithAnalysedSolves();
      final practice = createTestPracticeController(repository: repository)
        ..activateDemoInput();
      final connection = CubeConnectionController(gateway: _SilentGateway());
      addTearDown(practice.dispose);
      addTearDown(connection.dispose);

      await tester.pumpWidget(
        CrubikApp(
          practiceController: practice,
          connectionController: connection,
        ),
      );
      await tester.pumpAndSettle();
      await _openHistory(tester);
      await tester.pumpAndSettle();
      await tester.tap(find.text('AO5').last);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('average-history-ao5')), findsOneWidget);
      await tester.tap(
        find.byKey(const Key('average-row-ao5:average-solve-5')),
      );
      await tester.pumpAndSettle();
      final detail = find.byKey(
        const Key('average-detail-ao5:average-solve-5'),
      );
      expect(detail, findsOneWidget);
      expect(find.text('OVERVIEW'), findsOneWidget);
      final overview = tester
          .widget<BarChart>(
            find.descendant(of: detail, matching: find.byType(BarChart)),
          )
          .data;
      final parts = overview.barGroups.first.barRods.single.rodStackItems;
      expect(parts, hasLength(2));
      expect(parts.first.color, const Color(0xFFFFAA89));
      expect(parts.last.color, const Color(0xFF72C8E8));
      expect(parts.first.fromY, 0);
      expect(parts.first.toY, closeTo(parts.last.fromY, 0.00001));
      expect(parts.last.toY, greaterThan(parts.first.toY));
      expect(
        tester
            .widget<Text>(
              find.descendant(of: detail, matching: find.text('CROSS')),
            )
            .style
            ?.fontSize,
        9,
      );
      await tester.tap(
        find.descendant(of: detail, matching: find.text('STEPS')),
      );
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: detail, matching: find.text('REGRIP')),
        findsOneWidget,
      );
      await tester.tap(
        find.descendant(of: detail, matching: find.text('TPS')).first,
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('tps-axis')), findsOneWidget);
      expect(find.byKey(const Key('tps-bar-CROSS')), findsOneWidget);
      expect(
        tester
            .widget<Text>(
              find.descendant(of: detail, matching: find.text('CROSS')),
            )
            .style
            ?.fontSize,
        9,
      );
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('expanded Ao5 refreshes its stages when a member is deleted', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);
    final repository = await _repositoryWithAnalysedSolves(
      count: 6,
      varyingRecognition: true,
    );
    final practice = createTestPracticeController(repository: repository)
      ..activateDemoInput();
    final connection = CubeConnectionController(gateway: _SilentGateway());
    addTearDown(practice.dispose);
    addTearDown(connection.dispose);

    await tester.pumpWidget(
      CrubikApp(practiceController: practice, connectionController: connection),
    );
    await tester.pumpAndSettle();
    await _openHistory(tester);
    await tester.pumpAndSettle();
    await tester.tap(find.text('AO5').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('average-row-ao5:average-solve-6')));
    await tester.pumpAndSettle();
    final detail = find.byKey(const Key('average-detail-ao5:average-solve-6'));
    Finder within(String label) =>
        find.descendant(of: detail, matching: find.text(label));
    await tester.tap(within('STEPS'));
    await tester.pumpAndSettle();
    expect(within('0.40'), findsOneWidget);

    practice.deleteSolve('average-solve-4');
    await tester.pumpAndSettle();
    expect(within('0.33'), findsOneWidget);
    expect(within('0.40'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  for (final (size, textScale) in [
    (const Size(320, 568), 1.0),
    (const Size(320, 650), 1.5),
    (const Size(1200, 800), 1.0),
  ]) {
    testWidgets(
      'Ao members flag method differences and fit at $size and ${textScale}x',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = size;
        addTearDown(tester.view.reset);
        tester.platformDispatcher.textScaleFactorTestValue = textScale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final anchorMethod = SolveMethodConfig(
          preset: SolveMethodPreset.custom,
          customStages: [SolveStageKind.cross, SolveStageKind.f2lPair1],
        );
        final repository = await _repositoryWithAnalysedSolves(
          methods: {
            1: SolveMethodConfig.preset(SolveMethodPreset.layerByLayer),
            2: SolveMethodConfig(
              preset: SolveMethodPreset.custom,
              customStages: [SolveStageKind.f2lPair1, SolveStageKind.cross],
            ),
            for (final index in [3, 4, 5]) index: anchorMethod,
          },
        );
        final practice = createTestPracticeController(repository: repository)
          ..activateDemoInput();
        final connection = CubeConnectionController(gateway: _SilentGateway());
        addTearDown(practice.dispose);
        addTearDown(connection.dispose);
        await tester.pumpWidget(
          CrubikApp(
            practiceController: practice,
            connectionController: connection,
          ),
        );
        await tester.pumpAndSettle();
        await _openHistory(tester);
        await tester.pumpAndSettle();
        await tester.tap(find.text('AO5').last);
        await tester.pumpAndSettle();
        final row = find.byKey(const Key('average-row-ao5:average-solve-5'));
        expect(
          find.descendant(of: row, matching: find.text('3.00')),
          findsOneWidget,
        );
        await tester.tap(row);
        await tester.pumpAndSettle();
        final detail = find.byKey(
          const Key('average-detail-ao5:average-solve-5'),
        );
        Finder inside(Finder parent, String label) =>
            find.descendant(of: parent, matching: find.text(label));
        final solvesTab = inside(detail, 'SOLVES');
        await tester.ensureVisible(solvesTab);
        await tester.pumpAndSettle();
        await tester.tap(solvesTab.hitTestable());
        await tester.pumpAndSettle();

        final member = find.byKey(const Key('average-member-average-solve-2'));
        Finder methodIcon(int index) =>
            find.byKey(Key('average-different-method-average-solve-$index'));
        expect(methodIcon(2), findsOneWidget);
        expect(inside(member, 'BEST OUT'), findsNothing);
        expect(
          find.descendant(
            of: member,
            matching: find.byTooltip('Eligible for step averages'),
          ),
          findsOneWidget,
        );
        final best = find.byKey(const Key('average-member-average-solve-1'));
        await tester.ensureVisible(best);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(methodIcon(1), findsOneWidget);
        expect(inside(best, 'BEST OUT'), findsOneWidget);
        expect(
          find.descendant(
            of: best,
            matching: find.byTooltip('Eligible for step averages'),
          ),
          findsOneWidget,
        );
        expect(methodIcon(3), findsNothing);
        Finder telemetryIcon(int index) =>
            find.byKey(Key('average-telemetry-average-solve-$index'));
        expect(
          tester.getCenter(telemetryIcon(1)).dx,
          tester.getCenter(telemetryIcon(2)).dx,
        );
        expect(tester.getSize(best).height, tester.getSize(member).height);
        final bestStatus = tester.getCenter(inside(best, 'BEST OUT'));
        final bestEvidence = tester.getCenter(telemetryIcon(1));
        if (size.width == 320) {
          expect(bestStatus.dy, greaterThan(bestEvidence.dy));
        } else {
          expect(bestStatus.dx, lessThan(bestEvidence.dx));
        }

        for (final (index, time) in [(1, '1.00'), (5, '5.00')]) {
          final trimmed = find.byKey(
            Key('average-member-average-solve-$index'),
          );
          await tester.ensureVisible(trimmed);
          await tester.pumpAndSettle();
          final bounds = tester.getRect(trimmed);
          final arrow = find.descendant(
            of: trimmed,
            matching: find.byIcon(Icons.arrow_forward),
          );
          final result = inside(trimmed, time);
          expect(tester.getRect(arrow).right, lessThanOrEqualTo(bounds.right));
          expect(
            tester.getRect(result).right,
            lessThan(tester.getRect(arrow).left),
          );
          expect(trimmed.hitTestable(), findsOneWidget);
        }

        if (textScale > 1) {
          final worst = find.byKey(const Key('average-member-average-solve-5'));
          final arrow = find.descendant(
            of: worst,
            matching: find.byIcon(Icons.arrow_forward),
          );
          await tester.tapAt(tester.getCenter(arrow));
          await tester.pumpAndSettle();
          expect(
            find.byKey(const Key('solve-row-average-solve-5')),
            findsOneWidget,
          );
        } else {
          final infoTab = inside(detail, 'INFO');
          await tester.ensureVisible(infoTab);
          await tester.pumpAndSettle();
          await tester.tap(infoTab.hitTestable());
          await tester.pumpAndSettle();
          expect(inside(detail, '2 SOLVES'), findsNWidgets(2));
        }
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('average members show trimmed solves and open single history', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);
    final repository = await _repositoryWithAnalysedSolves(
      withoutAnalysis: {3},
    );
    final practice = createTestPracticeController(repository: repository)
      ..activateDemoInput();
    final connection = CubeConnectionController(gateway: _SilentGateway());
    addTearDown(practice.dispose);
    addTearDown(connection.dispose);

    await tester.pumpWidget(
      CrubikApp(practiceController: practice, connectionController: connection),
    );
    await tester.pumpAndSettle();
    await _openHistory(tester);
    await tester.pumpAndSettle();
    await tester.tap(find.text('AO5').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('average-row-ao5:average-solve-5')));
    await tester.pumpAndSettle();
    final detail = find.byKey(const Key('average-detail-ao5:average-solve-5'));
    await tester.tap(
      find.descendant(of: detail, matching: find.text('SOLVES')),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('average-member-solves')), findsOneWidget);
    expect(find.text('BEST OUT'), findsOneWidget);
    expect(find.text('WORST OUT'), findsOneWidget);
    expect(find.byTooltip('Eligible for step averages'), findsNWidgets(4));
    expect(find.byTooltip('Not eligible for step averages'), findsOneWidget);
    await tester.tap(find.descendant(of: detail, matching: find.text('INFO')));
    await tester.pumpAndSettle();
    expect(find.text('STEP DATA FROM'), findsOneWidget);
    expect(find.text('2 SOLVES'), findsOneWidget);
    await tester.tap(
      find.descendant(of: detail, matching: find.text('SOLVES')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('average-member-average-solve-1')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('solve-row-average-solve-1')), findsOneWidget);
    expect(find.byKey(const Key('historical-solve-analysis')), findsOneWidget);
    final singleDetail = find.byKey(const Key('historical-solve-analysis'));
    await tester.tap(
      find.descendant(of: singleDetail, matching: find.text('TPS')).first,
    );
    await tester.pumpAndSettle();
    expect(find.text('TPS Ao100'), findsOneWidget);
    expect(find.byKey(const Key('tps-bar-CROSS')), findsOneWidget);

    await tester.tap(find.text('AO5').last);
    await tester.pumpAndSettle();
    expect(detail, findsOneWidget);
    expect(find.byKey(const Key('average-member-solves')), findsOneWidget);

    await tester.tap(find.text('Practice'));
    await tester.pumpAndSettle();
    await _openHistory(tester);
    await tester.pumpAndSettle();
    await tester.tap(find.text('AO5').last);
    await tester.pumpAndSettle();
    expect(detail, findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('an old Ao100 member is focused in long single history', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);
    final repository = await _repositoryWithAnalysedSolves(count: 100);
    final practice = createTestPracticeController(repository: repository)
      ..activateDemoInput();
    final connection = CubeConnectionController(gateway: _SilentGateway());
    addTearDown(practice.dispose);
    addTearDown(connection.dispose);

    await tester.pumpWidget(
      CrubikApp(practiceController: practice, connectionController: connection),
    );
    await tester.pumpAndSettle();
    await _openHistory(tester);
    await tester.pumpAndSettle();
    await tester.tap(find.text('AO100').last);
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const Key('average-row-ao100:average-solve-100')),
    );
    await tester.pumpAndSettle();
    final detail = find.byKey(
      const Key('average-detail-ao100:average-solve-100'),
    );
    await tester.tap(
      find.descendant(of: detail, matching: find.text('SOLVES')),
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byKey(const Key('average-member-average-solve-1')),
      1000,
      scrollable: find
          .descendant(of: detail, matching: find.byType(Scrollable))
          .last,
    );
    await tester.tap(find.byKey(const Key('average-member-average-solve-1')));
    await tester.pumpAndSettle();

    final target = find.byKey(const Key('solve-row-average-solve-1'));
    expect(target, findsOneWidget);
    expect(find.byKey(const Key('historical-solve-analysis')), findsOneWidget);
    expect(tester.getTopLeft(target).dy, greaterThan(0));
    expect(tester.getBottomRight(target).dy, lessThan(844));
    expect(tester.takeException(), isNull);
  });

  for (final viewport in [const Size(320, 568), const Size(1440, 900)]) {
    testWidgets('renamed methods and stages fit settings at $viewport', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = viewport;
      addTearDown(tester.view.reset);
      final practice = createTestPracticeController()..activateDemoInput();
      final connection = CubeConnectionController(gateway: _SilentGateway());
      addTearDown(practice.dispose);
      addTearDown(connection.dispose);

      await tester.pumpWidget(
        CrubikApp(
          practiceController: practice,
          connectionController: connection,
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('session-settings-button')));
      await tester.pumpAndSettle();

      for (final label in ['CFOP 2-look OLL', 'CFOP 4-look LL', 'Custom']) {
        await tester.tap(find.byKey(const Key('solve-method-selector')));
        await tester.pumpAndSettle();
        await tester.tap(find.text(label).last);
        await tester.pumpAndSettle();

        expect(practice.selectedSession.method.displayName, label);
        expect(tester.takeException(), isNull);
      }

      await tester.ensureVisible(find.byKey(const Key('custom-stages-list')));
      await tester.pumpAndSettle();
      for (final label in [
        'Orientation of the Last Layer (OLL)',
        'Permutation of the Last Layer (PLL)',
      ]) {
        await tester.scrollUntilVisible(
          find.text(label),
          100,
          scrollable: find.descendant(
            of: find.byKey(const Key('custom-stages-list')),
            matching: find.byType(Scrollable),
          ),
        );
        expect(find.text(label), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    });
  }

  testWidgets('session settings changes the selected solve method', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);
    final practice = createTestPracticeController()..activateDemoInput();
    final connection = CubeConnectionController(gateway: _SilentGateway());
    addTearDown(practice.dispose);
    addTearDown(connection.dispose);

    await tester.pumpWidget(
      CrubikApp(practiceController: practice, connectionController: connection),
    );
    await tester.pumpAndSettle();
    final sessionButton = find.byKey(const Key('session-settings-button'));
    expect(
      find.descendant(of: sessionButton, matching: find.text('SpeedSolving')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: sessionButton, matching: find.byIcon(Icons.tune)),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const Key('session-settings-button')));
    await tester.pumpAndSettle();

    expect(find.text('SESSION SETTINGS'), findsOneWidget);
    expect(find.text('SpeedSolving'), findsWidgets);
    expect(find.text('CFOP'), findsOneWidget);

    await tester.tap(find.byKey(const Key('solve-method-selector')));
    await tester.pumpAndSettle();
    expect(find.text('CFOP 2-look OLL'), findsOneWidget);
    expect(find.text('CFOP 4-look LL'), findsOneWidget);
    await tester.tap(find.text('Layer by Layer').last);
    await tester.pumpAndSettle();

    expect(
      practice.selectedSession.method.preset,
      SolveMethodPreset.layerByLayer,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('custom solve stages can be reordered from their drag handles', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);
    final practice = createTestPracticeController()..activateDemoInput();
    final connection = CubeConnectionController(gateway: _SilentGateway());
    addTearDown(practice.dispose);
    addTearDown(connection.dispose);

    await tester.pumpWidget(
      CrubikApp(practiceController: practice, connectionController: connection),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('session-settings-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('solve-method-selector')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Custom').last);
    await tester.pumpAndSettle();

    expect(practice.selectedSession.method.stages.take(2), [
      SolveStageKind.cross,
      SolveStageKind.f2lPair1,
    ]);

    final dragHandle = find.byKey(const Key('stage-drag-cross'));
    final thirdStage = find.text('F2L pair 2');
    final gesture = await tester.startGesture(tester.getCenter(dragHandle));
    await tester.pump();
    await gesture.moveTo(tester.getCenter(thirdStage) + const Offset(0, 24));
    await tester.pump(const Duration(milliseconds: 500));
    await gesture.up();
    await tester.pumpAndSettle();

    expect(practice.selectedSession.method.stages.take(2), [
      SolveStageKind.f2lPair1,
      SolveStageKind.cross,
    ]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('creates a session without disposing dialog dependencies early', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);
    final practice = createTestPracticeController()..activateDemoInput();
    final connection = CubeConnectionController(gateway: _SilentGateway());
    addTearDown(practice.dispose);
    addTearDown(connection.dispose);

    await tester.pumpWidget(
      CrubikApp(practiceController: practice, connectionController: connection),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('session-settings-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('create-session-button')));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const Key('create-session-name')),
      'Blind practice',
    );
    await tester.tap(find.byKey(const Key('confirm-create-session')));
    await tester.pumpAndSettle();

    expect(practice.sessions, hasLength(2));
    expect(practice.selectedSession.name, 'Blind practice');
    expect(find.text('Blind practice'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Analyze expands tabs inline without duplicating solve summary', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);
    final clock = PracticeTestClock(wallTime: () => DateTime.utc(2026, 10, 28));
    final practice = createTestPracticeController(
      clock: clock,
      monotonicClock: clock,
      preInspectionDelay: Duration.zero,
    )..activateDemoInput();
    practice.startSolve();
    practice.applyMove(CubeMove.parse('R'));
    clock.value = const Duration(seconds: 12);
    practice.stopSolve();
    final solve = practice.solves.single;
    practice.continueAfterSolve();
    final connection = CubeConnectionController(gateway: _SilentGateway());
    addTearDown(practice.dispose);
    addTearDown(connection.dispose);

    await tester.pumpWidget(
      CrubikApp(practiceController: practice, connectionController: connection),
    );
    await _openHistory(tester);
    await tester.pump();
    final expandIcon = find.byKey(Key('solve-expand-${solve.id}'));
    final solvePosition = find.byKey(Key('solve-position-${solve.id}'));
    expect(
      tester.getCenter(expandIcon).dx,
      lessThan(tester.getCenter(solvePosition).dx),
    );
    expect(tester.widget<Icon>(expandIcon).icon, Icons.keyboard_arrow_right);
    await tester.tap(find.byKey(Key('solve-row-${solve.id}')));
    await tester.pump();

    expect(tester.widget<Icon>(expandIcon).icon, Icons.keyboard_arrow_down);
    expect(find.byKey(const Key('historical-solve-analysis')), findsOneWidget);
    expect(find.byKey(const Key('solve-analysis-panel')), findsOneWidget);
    final solveRow = find.byKey(Key('solve-row-${solve.id}'));
    expect(solveRow, findsOneWidget);
    expect(find.byKey(const Key('finish-time')), findsNothing);
    expect(find.text('12.00'), findsOneWidget);
    expect(
      find.descendant(of: solveRow, matching: find.text('TURNS')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: solveRow, matching: find.text('TPS')),
      findsOneWidget,
    );
    expect(find.text('SOLVE COMPLETE'), findsNothing);
    expect(find.byKey(const Key('session-summary-panel')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('deleting a solve from history requires confirmation', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);
    final clock = PracticeTestClock(wallTime: () => DateTime.utc(2026, 10, 28));
    final practice = createTestPracticeController(
      clock: clock,
      monotonicClock: clock,
      preInspectionDelay: Duration.zero,
    )..activateDemoInput();
    practice.startSolve();
    practice.applyMove(CubeMove.parse('R'));
    clock.value = const Duration(seconds: 12);
    practice.stopSolve();
    practice.continueAfterSolve();
    final connection = CubeConnectionController(gateway: _SilentGateway());
    addTearDown(practice.dispose);
    addTearDown(connection.dispose);

    await tester.pumpWidget(
      CrubikApp(practiceController: practice, connectionController: connection),
    );
    await _openHistory(tester);
    await tester.pump();
    await tester.tap(find.byTooltip('Delete solve'));
    await tester.pumpAndSettle();

    expect(find.text('Delete solve?'), findsOneWidget);
    expect(practice.solves, hasLength(1));
    await tester.tap(find.text('CANCEL'));
    await tester.pumpAndSettle();
    expect(practice.solves, hasLength(1));

    await tester.tap(find.byTooltip('Delete solve'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('confirm-delete-solve')));
    await tester.pumpAndSettle();

    expect(practice.solves, isEmpty);
    expect(find.text('Your first solve starts here'), findsOneWidget);
  });

  testWidgets('opening another solve collapses the previous inline analysis', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1200, 800);
    addTearDown(tester.view.reset);
    final clock = PracticeTestClock(wallTime: () => DateTime.utc(2026, 10, 28));
    final practice = createTestPracticeController(
      clock: clock,
      monotonicClock: clock,
      preInspectionDelay: Duration.zero,
    )..activateDemoInput();
    practice.startSolve();
    practice.applyMove(CubeMove.parse('R'));
    clock.value = const Duration(seconds: 12);
    practice.stopSolve();
    final firstSolve = practice.solves.single;
    practice.continueAfterSolve();
    clock.value = const Duration(seconds: 20);
    practice.startSolve();
    practice.applyMove(CubeMove.parse('R'));
    clock.value = const Duration(seconds: 35);
    practice.stopSolve();
    final secondSolve = practice.solves.first;
    practice.continueAfterSolve();
    final connection = CubeConnectionController(gateway: _SilentGateway());
    addTearDown(practice.dispose);
    addTearDown(connection.dispose);

    await tester.pumpWidget(
      CrubikApp(practiceController: practice, connectionController: connection),
    );
    await _openHistory(tester);
    await tester.pump();
    await tester.tap(find.byKey(Key('solve-row-${firstSolve.id}')));
    await tester.pump();

    expect(find.byKey(Key('solve-row-${firstSolve.id}')), findsOneWidget);
    expect(find.byKey(const Key('historical-solve-analysis')), findsOneWidget);
    await tester.tap(find.byKey(Key('solve-row-${secondSolve.id}')));
    await tester.pump();

    expect(find.byKey(Key('solve-row-${firstSolve.id}')), findsOneWidget);
    expect(find.byKey(Key('solve-row-${secondSolve.id}')), findsOneWidget);
    expect(find.byKey(const Key('historical-solve-analysis')), findsOneWidget);
    expect(tester.takeException(), isNull);
    expect(
      find.descendant(
        of: find.byKey(Key('solve-row-${firstSolve.id}')),
        matching: find.byIcon(Icons.keyboard_arrow_right),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(Key('solve-row-${secondSolve.id}')),
        matching: find.byIcon(Icons.keyboard_arrow_down),
      ),
      findsOneWidget,
    );
  });

  testWidgets('session settings remain available during solve review', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);
    final clock = PracticeTestClock();
    final practice = createTestPracticeController(
      clock: clock,
      monotonicClock: clock,
      preInspectionDelay: Duration.zero,
    )..activateDemoInput();
    practice.startSolve();
    practice.applyMove(CubeMove.parse('R'));
    clock.value = const Duration(seconds: 12);
    practice.stopSolve();
    final connection = CubeConnectionController(gateway: _SilentGateway());
    addTearDown(practice.dispose);
    addTearDown(connection.dispose);

    await tester.pumpWidget(
      CrubikApp(practiceController: practice, connectionController: connection),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('session-settings-button')));
    await tester.pumpAndSettle();

    expect(find.text('SESSION SETTINGS'), findsOneWidget);
    expect(practice.pendingSolveReview, isNotNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('deleting the reviewed solve’s session closes the review', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);
    final clock = PracticeTestClock(wallTime: () => DateTime.utc(2026, 10, 28));
    final practice = createTestPracticeController(
      clock: clock,
      monotonicClock: clock,
      preInspectionDelay: Duration.zero,
    )..activateDemoInput();
    final connection = CubeConnectionController(gateway: _SilentGateway());
    addTearDown(practice.dispose);
    addTearDown(connection.dispose);
    await tester.pumpWidget(
      CrubikApp(practiceController: practice, connectionController: connection),
    );
    await tester.pumpAndSettle();
    final session = practice.createSession(name: 'Temporary session');
    practice.startSolve();
    practice.applyMove(CubeMove.parse('R'));
    clock.value = const Duration(seconds: 12);
    practice.stopSolve();
    await tester.pumpAndSettle();
    expect(practice.pendingSolveReview?.sessionId, session.id);

    await tester.tap(find.byKey(const Key('session-settings-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('delete-session-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('DELETE'));
    await tester.pumpAndSettle();

    expect(practice.sessions, hasLength(1));
    expect(practice.pendingSolveReview, isNull);
    expect(practice.allSolves, isEmpty);
    expect(find.byKey(const Key('finish-card')), findsNothing);
    expect(tester.takeException(), isNull);
  });
}

final class _GatedAnalysisRepository
    implements SolveHistoryRepository, SolveAnalysisRepository {
  _GatedAnalysisRepository(this.memory, this.blockedId);
  final MemorySolveHistoryRepository memory;
  final String blockedId;
  final gate = Completer<void>();
  final started = Completer<void>();
  Completer<void>? writeGate;
  bool failWrite = false;
  @override
  Future<SolveAnalysis?> loadAnalysis(String id) async {
    final analysis = await memory.loadAnalysis(id);
    if (id == blockedId) {
      if (!started.isCompleted) started.complete();
      await gate.future;
    }
    return analysis;
  }

  @override
  Future<List<SolveRecord>> load() => memory.load();
  @override
  Future<void> saveAnalysis(String id, SolveAnalysis analysis) =>
      memory.saveAnalysis(id, analysis);
  @override
  Future<SolveRecording?> loadRecording(String id) => memory.loadRecording(id);
  @override
  Future<void> add(SolveRecord solve, {SolveRecording? recording}) async {
    if (writeGate case final gate?) await gate.future;
    if (failWrite) throw StateError('History write failed');
    await memory.add(solve, recording: recording);
  }

  @override
  Future<void> delete(String id) => memory.delete(id);
  @override
  Future<void> deleteSession(String id) => memory.deleteSession(id);
}

final class _SilentGateway implements CubeConnectionGateway {
  @override
  Stream<CubeDeviceCandidate> get scanResults => const Stream.empty();

  @override
  List<String> get supportedProtocolDisplayNames => const [];

  @override
  Future<bool> isBluetoothAvailable() async => true;

  @override
  Future<bool> hasPermissions() async => true;

  @override
  Future<void> requestPermissions() async {}

  @override
  Future<void> startScan() async {}

  @override
  Future<void> stopScan() async {}

  @override
  Future<SmartCubeSession> connect(
    CubeDeviceCandidate candidate, {
    CubeDiagnosticSink? onDiagnostic,
  }) => throw UnimplementedError();

  @override
  Future<void> close() async {}
}

Future<MemorySolveHistoryRepository> _repositoryWithAnalysedSolves({
  int count = 5,
  bool varyingRecognition = false,
  Set<int> withoutAnalysis = const {},
  Set<int> failures = const {},
  Map<int, SolveMethodConfig> methods = const {},
}) async {
  final repository = MemorySolveHistoryRepository();
  final defaultMethod = SolveMethodConfig.preset(SolveMethodPreset.cfop);
  for (var index = 1; index <= count; index++) {
    final method = methods[index] ?? defaultMethod;
    final solve = SolveRecord(
      id: 'average-solve-$index',
      scramble: 'R U',
      elapsed: Duration(seconds: index),
      moveCount: 2,
      createdAt: DateTime.utc(2026, 10, 28, 12, 0, index),
      method: method,
      outcome: failures.contains(index)
          ? SolveOutcome.dnf
          : SolveOutcome.completed,
    );
    await repository.add(solve);
    if (withoutAnalysis.contains(index) || failures.contains(index)) continue;
    await repository.saveAnalysis(
      solve.id,
      SolveAnalysis(
        analyzerVersion: currentSolveAnalyzerVersion,
        method: method,
        protocolFamily: 'gan',
        createdAt: solve.createdAt,
        isComplete: true,
        stages: [
          SolveStageAnalysis(
            kind: SolveStageKind.cross,
            recognitionTime: Duration(
              milliseconds: varyingRecognition ? index * 100 : 500,
            ),
            executionTime: const Duration(milliseconds: 500),
            totalTime: const Duration(seconds: 1),
            moves: [CubeMove.parse('R')],
            regripCount: 1,
            skipped: false,
          ),
        ],
      ),
    );
  }
  return repository;
}

final class _SelectableGateway implements CubeConnectionGateway {
  final _results = StreamController<CubeDeviceCandidate>.broadcast();
  final session = _ImmediateStateSession();

  static const device = CubeDeviceCandidate(
    id: 'test-cube',
    name: 'Test cube',
    vendor: CubeVendor.gan,
    protocolFamily: CubeProtocolFamily.gan,
    supportStatus: CubeSupportStatus.supported,
    adapterId: 'test',
  );

  void discover([CubeDeviceCandidate candidate = device]) =>
      _results.add(candidate);

  @override
  Stream<CubeDeviceCandidate> get scanResults => _results.stream;

  @override
  List<String> get supportedProtocolDisplayNames => const ['Test'];

  @override
  Future<bool> isBluetoothAvailable() async => true;

  @override
  Future<bool> hasPermissions() async => true;

  @override
  Future<void> requestPermissions() async {}

  @override
  Future<void> startScan() async {}

  @override
  Future<void> stopScan() async {}

  @override
  Future<SmartCubeSession> connect(
    CubeDeviceCandidate device, {
    CubeDiagnosticSink? onDiagnostic,
  }) async => session;

  @override
  Future<void> close() => _results.close();
}

final class _ImmediateStateSession
    implements SmartCubeSession, ResettableSmartCubeSession {
  final _events = StreamController<SmartCubeEvent>.broadcast();
  int resetCount = 0;
  Completer<void>? resetGate;

  @override
  CubeCapabilities get capabilities =>
      const CubeCapabilities(initialState: true);

  @override
  Stream<SmartCubeEvent> get events => _events.stream;

  @override
  Stream<int> get batteryLevels => const Stream.empty();

  @override
  Stream<bool> get connectionStates => const Stream.empty();

  @override
  Future<void> start() async {
    _events.add(
      SmartCubeStateEvent(
        state: CubeState.solved(),
        serial: 0,
        receivedAt: DateTime.utc(2026),
        hostTimestamp: Duration.zero,
      ),
    );
  }

  @override
  Future<void> requestState() async {}

  @override
  Future<void> resetStateToSolved() async {
    resetCount++;
    if (resetGate != null) await resetGate!.future;
    _events.add(
      SmartCubeStateEvent(
        state: CubeState.solved(),
        serial: resetCount,
        receivedAt: DateTime.utc(2026),
        hostTimestamp: Duration.zero,
      ),
    );
  }

  @override
  Future<void> close() => _events.close();
}
