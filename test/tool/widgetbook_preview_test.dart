import 'package:crubik/features/practice/application/practice_controller.dart';
import 'package:crubik/features/practice/domain/solve_average.dart';
import 'package:crubik/features/practice/presentation/practice_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../tool/widgetbook/preview.dart';
import '../../tool/widgetbook/preview_data.dart';

void main() {
  test('preview advertises its battery and orientation streams', () async {
    final session = PreviewCubeSession(PreviewClock(live: false));
    addTearDown(session.close);
    expect(session.capabilities.battery, isTrue);
    expect(session.capabilities.gyroscope, isTrue);
    expect(await session.batteryLevels.first, 84);
  });

  for (final (size, scale) in [
    (const Size(320, 568), 1.0),
    (const Size(320, 568), 2.0),
    (const Size(390, 844), 2.0),
    (const Size(844, 390), 2.0),
    (const Size(932, 430), 2.0),
    (const Size(1366, 900), 2.0),
  ]) {
    for (final scenario in [
      PreviewScenario.discovery,
      if (scale == 2 && [320, 932].contains(size.width)) ...[
        PreviewScenario.history,
        PreviewScenario.emptyHistory,
        PreviewScenario.demo,
        PreviewScenario.sessions,
      ],
    ]) {
      testWidgets('accessible ${scenario.name} at $size × $scale', (
        tester,
      ) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = size;
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.view.reset);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await tester.pumpWidget(CrubikPreview(scenario: scenario));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        if (scenario == PreviewScenario.discovery) {
          await _connectPreview(tester);
        }
        expect(tester.takeException(), isNull);
      });
    }
  }
  for (final size in [
    const Size(390, 844),
    const Size(844, 390),
    const Size(932, 430),
    const Size(1366, 900),
  ]) {
    for (final scenario in PreviewScenario.values) {
      testWidgets('${scenario.name} renders at $size', (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = size;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(CrubikPreview(scenario: scenario));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));

        final page = tester.widget<PracticePage>(find.byType(PracticePage));
        final practice = page.practiceController;
        switch (scenario) {
          case PreviewScenario.input:
            expect(practice.inputMode, PracticeInputMode.unselected);
          case PreviewScenario.demo:
            expect(find.text('START SOLVE'), findsOneWidget);
          case PreviewScenario.scramble:
            expect(practice.phase, PracticePhase.scrambling);
            expect(find.textContaining('7 of'), findsOneWidget);
          case PreviewScenario.wrongTurn:
            expect(find.textContaining('Wrong turn detected'), findsOneWidget);
          case PreviewScenario.unsolved:
            expect(practice.phase, PracticePhase.needsSolvedCube);
          case PreviewScenario.inspection:
            expect(practice.phase, PracticePhase.inspection);
            expect(
              practice.inspectionRemaining,
              lessThanOrEqualTo(const Duration(seconds: 11)),
            );
          case PreviewScenario.solving:
            expect(practice.phase, PracticePhase.solving);
            practice.abortSolve(practice.activeSolveToken!, saveAsDnf: true);
            expect(
              practice.pendingSolveReview!.inspectionElapsed,
              const Duration(milliseconds: 5350),
            );
          case PreviewScenario.finish:
            final solve = practice.pendingSolveReview!;
            final analysis = practice.analysisForCached(solve.id)!;
            expect(solve.inspectionElapsed, const Duration(milliseconds: 4630));
            expect(solve.hasVerifiedTime, isTrue);
            expect(solve.moveCount, 66);
            expect(solve.turnsPerSecond, inInclusiveRange(2, 4));
            expect(analysis.isComplete, isTrue);
            expect(analysis.stages, hasLength(7));
            expect(analysis.stages.every((stage) => !stage.skipped), isTrue);
            expect(analysis.stages.map((stage) => stage.regripCount), [
              0,
              1,
              0,
              1,
              0,
              0,
              1,
            ]);
            expect(find.text('OVERVIEW'), findsOneWidget);
          case PreviewScenario.history:
          case PreviewScenario.emptyHistory:
            expect(
              find.byKey(const Key('analyze-history-tabs')),
              findsOneWidget,
            );
            final total = find.text('${practice.solves.length} TOTAL');
            expect(
              tester.getRect(total).right,
              closeTo(
                tester
                    .getRect(
                      find
                          .ancestor(of: total, matching: find.byType(Column))
                          .first,
                    )
                    .right,
                1,
              ),
            );
            expect(
              practice.solves.isEmpty,
              scenario == PreviewScenario.emptyHistory,
            );
          case PreviewScenario.discovery:
            await _connectPreview(tester);
          case PreviewScenario.connected:
            expect(page.connectionController.isConnected, isTrue);
            expect(find.textContaining('GAN preview cube'), findsWidgets);
          case PreviewScenario.sessions:
            expect(find.text('SESSION SETTINGS'), findsOneWidget);
        }
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('Solve Complete shows the replay across all detail tabs', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      const CrubikPreview(scenario: PreviewScenario.finish),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('overview-axis')), findsOneWidget);
    for (final (tab, expected) in [
      ('STEPS', find.text('F2L 1')),
      ('SOLUTION', find.text("B L' B2 U2 F2 B'")),
      ('STATS', find.text('INSPECTION')),
      ('TPS', find.byKey(const Key('tps-axis'))),
      ('INFO', find.byKey(const Key('completed-scramble'))),
    ]) {
      await tester.tap(find.widgetWithText(Tab, tab));
      await tester.pumpAndSettle();
      expect(expected, findsWidgets, reason: tab);
    }
  });

  testWidgets('session dialogs stay inside the preview navigator', (
    tester,
  ) async {
    const previewKey = Key('embedded-preview');
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              key: previewKey,
              width: 390,
              height: 550,
              child: CrubikPreview(scenario: PreviewScenario.sessions),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final viewport = tester.getRect(find.byKey(previewKey));
    final settings = tester.getRect(find.byType(Dialog));
    expect(settings.left, greaterThanOrEqualTo(viewport.left));
    expect(settings.right, lessThanOrEqualTo(viewport.right));
    await tester.tap(find.byKey(const Key('create-session-button')));
    await tester.pumpAndSettle();
    final confirm = tester.getRect(find.byType(AlertDialog));
    expect(confirm.left, greaterThanOrEqualTo(viewport.left));
    expect(confirm.right, lessThanOrEqualTo(viewport.right));
  });

  testWidgets('Single and every Ao window expose their detail tabs', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      const CrubikPreview(scenario: PreviewScenario.history),
    );
    await tester.pumpAndSettle();
    final practice = tester
        .widget<PracticePage>(find.byType(PracticePage))
        .practiceController;

    final single = find.byKey(Key('solve-row-${practice.solves.first.id}'));
    await tester.tap(single);
    await tester.pumpAndSettle();
    for (final tab in [
      'OVERVIEW',
      'STEPS',
      'SOLUTION',
      'STATS',
      'TPS',
      'INFO',
    ]) {
      await tester.tap(find.widgetWithText(Tab, tab));
      await tester.pumpAndSettle();
    }

    for (final kind in SolveAverageKind.values) {
      await tester.tap(find.widgetWithText(Tab, kind.label));
      await tester.pumpAndSettle();
      final averageId = practice.averagesFor(kind).first.id;
      await tester.tap(find.byKey(Key('average-row-$averageId')));
      await tester.pumpAndSettle();
      final detail = find.byKey(Key('average-detail-$averageId'));
      for (final tab in [
        'OVERVIEW',
        'STEPS',
        'STATS',
        'TPS',
        'SOLVES',
        'INFO',
      ]) {
        await tester.tap(
          find.descendant(of: detail, matching: find.widgetWithText(Tab, tab)),
        );
        await tester.pumpAndSettle();
      }
    }
    expect(tester.takeException(), isNull);
  });
}

Future<void> _connectPreview(WidgetTester tester) async {
  final connect = find.byKey(const Key('connect-device-widgetbook-cube'));
  await tester.scrollUntilVisible(
    connect,
    70,
    scrollable: find.descendant(
      of: find.byKey(const Key('discovered-device-list')),
      matching: find.byType(Scrollable),
    ),
  );
  await tester.pump(const Duration(milliseconds: 300));
  await tester.ensureVisible(connect);
  await tester.pump();
  expect(find.text('GAN preview cube'), findsOneWidget);
  await tester.tap(connect);
  await tester.pumpAndSettle();
  final page = tester.widget<PracticePage>(find.byType(PracticePage));
  expect(page.connectionController.isConnected, isTrue);
  expect(find.byKey(const Key('discovered-device-list')), findsNothing);
}
