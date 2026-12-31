import 'package:crubik/features/practice/application/charts/chart_config.dart';
import 'package:crubik/features/practice/application/charts/chart_data.dart';
import 'package:crubik/features/practice/application/charts/dashboard_preferences.dart';
import 'package:crubik/features/practice/application/charts/dashboard_settings.dart';
import 'package:crubik/features/practice/domain/solve_record.dart';
import 'package:crubik/features/practice/presentation/charts/analyze_view.dart';
import 'package:crubik/features/practice/presentation/charts/chart_editor.dart';
import 'package:crubik/features/practice/presentation/charts/chart_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/practice_controller_factory.dart';

extension on WidgetTester {
  Future<void> revealAndTap(Finder target) async {
    await ensureVisible(target);
    await pumpAndSettle();
    await tap(target);
    await pumpAndSettle();
  }

  Future<void> choose<T>(String field, T value, {int index = 0}) async {
    final select = widgetList<ChartSelect<T>>(
      find.byType(ChartSelect<T>),
    ).where((control) => control.label.startsWith(field)).elementAt(index);
    expect(select.values, contains(value), reason: field);
    select.onChanged(value);
    await pumpAndSettle();
  }
}

void main() {
  late ChartData data;
  late ChartDefinition draft;
  final saves = <ChartDefinition>[];
  setUp(saves.clear);

  Future<void> open(
    WidgetTester tester, {
    ChartDefinition? initial,
    Size size = const Size(1024, 800),
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
    final repository = MemorySolveHistoryRepository();
    for (var day = 1; day <= 7; day++) {
      await repository.add(
        SolveRecord(
          id: 'solve-$day',
          createdAt: DateTime(2026, 1, day, 12),
          scramble: 'R',
          elapsed: Duration(seconds: 20 + day),
          moveCount: 60,
        ),
      );
    }
    final practice = createTestPracticeController(repository: repository);
    addTearDown(practice.dispose);
    await practice.initialize();
    data = ChartData(practice, now: DateTime(2026, 1, 7));
    addTearDown(data.dispose);
    draft = initial ?? ChartDefinition(title: 'Time', series: [ChartSeries()]);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ChartEditor(
            initial: draft,
            editing: true,
            data: data,
            range: const ChartRange.lastYear(),
            onCancel: () {},
            onDraftChanged: (value) => draft = value,
            onSave: saves.add,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets(
    'A chart can narrow the dashboard period to a valid range of solves',
    (tester) async {
      await open(tester, size: const Size(360, 720));
      await tester.revealAndTap(find.text('Dashboard period').first);
      await tester.revealAndTap(find.text('Use dashboard period'));
      await tester.revealAndTap(find.text('All time'));
      await tester.choose('Boundary', RangeBoundKind.solve);
      await tester.choose('Boundary', RangeBoundKind.solve, index: 1);

      final bounds = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextFormField),
      );
      await tester.enterText(bounds.first, '5');
      await tester.enterText(bounds.last, '3');
      await tester.pumpAndSettle();
      final apply = find.widgetWithText(FilledButton, 'APPLY');
      expect(tester.widget<FilledButton>(apply).onPressed, isNull);
      await tester.enterText(bounds.last, '8');
      await tester.pumpAndSettle();
      expect(tester.widget<FilledButton>(apply).onPressed, isNull);
      await tester.enterText(bounds.last, '6');
      await tester.pumpAndSettle();
      await tester.revealAndTap(apply);
      await tester.revealAndTap(find.text('SAVE CHART'));
      final saved = saves.single;

      expect(saved.range.inheritsDashboard, isFalse);
      final plot = data.evaluate(saved, const ChartRange.lastYear());
      expect(plot.series.single.values, [25, 26]);
    },
  );

  testWidgets(
    'A date picked for the chart survives cancelling a later change',
    (tester) async {
      await open(tester);
      await tester.revealAndTap(find.text('Dashboard period').first);
      await tester.revealAndTap(find.text('Use dashboard period'));
      await tester.choose('Boundary', RangeBoundKind.date);
      await tester.revealAndTap(find.text('01.01.2026'));
      await tester.revealAndTap(find.text('3').hitTestable());
      await tester.revealAndTap(find.text('OK'));
      await tester.revealAndTap(find.text('APPLY'));
      expect(draft.range.from.date, DateTime(2026, 1, 3));

      await tester.revealAndTap(find.text(draft.range.label).first);
      await tester.choose('Boundary', RangeBoundKind.relative);
      await tester.choose('Unit', RelativeUnit.weeks);
      await tester.revealAndTap(find.text('CANCEL'));
      await tester.revealAndTap(find.text('SAVE CHART'));
      final saved = saves.single;
      expect(saved.range.from.date, DateTime(2026, 1, 3));
      expect(
        data.evaluate(saved, const ChartRange.lastYear()).series.single.values,
        [23, 24, 25, 26, 27],
      );
    },
  );

  testWidgets(
    'Changing a measurement updates all sources and removes only that comparison',
    (tester) async {
      await open(tester);
      await tester.revealAndTap(find.text('Add comparison'));
      await tester.revealAndTap(find.widgetWithText(FilterChip, 'Ao5'));
      await tester.choose('Component', ChartComponent.recognition);
      expect(
        draft.series.skip(1).map((s) => s.component),
        everyElement(ChartComponent.recognition),
      );
      await tester.choose('Segment', 'Inspection');
      expect(
        draft.series.skip(1).map((s) => s.component),
        everyElement(ChartComponent.full),
      );
      await tester.choose('Metric', ChartMetric.turns);
      expect(draft.series.map((s) => s.metric), [
        ChartMetric.time,
        ChartMetric.turns,
        ChartMetric.turns,
      ]);
      expect(draft.series.last.segment, 'Entire solve');

      await tester.choose('Metric', ChartMetric.attempts);
      expect(draft.series, hasLength(2));
      expect(draft.series.last.source, ChartSource.single);
      expect(find.widgetWithText(FilterChip, 'Ao5'), findsNothing);
      await tester.revealAndTap(find.text('REMOVE MEASUREMENT'));
      await tester.revealAndTap(find.text('SAVE CHART'));
      final saved = saves.single;
      expect(saved.series.single.metric, ChartMetric.time);
      expect(saved.series.single.source, ChartSource.single);
    },
  );

  testWidgets('Removing a comparison keeps the two OR groups joined by AND', (
    tester,
  ) async {
    await open(
      tester,
      initial: ChartDefinition(
        title: 'Time',
        matchAny: true,
        filters: [
          ChartFilter(value: '23'),
          ChartFilter(operator: '>', value: '25'),
        ],
        series: [
          ChartSeries(
            matchAny: true,
            filters: [
              ChartFilter(operator: '=', value: '21'),
              ChartFilter(operator: '=', value: '26'),
            ],
          ),
          ChartSeries(measurement: 1, customName: 'Comparison'),
        ],
      ),
    );
    await tester.revealAndTap(find.text('Data'));
    await tester.revealAndTap(find.widgetWithText(ChoiceChip, 'Comparison'));
    await tester.revealAndTap(find.text('REMOVE MEASUREMENT'));
    await tester.revealAndTap(find.text('SAVE CHART'));
    final saved = saves.single;

    expect(saved.series.single.filters, isEmpty);
    expect(saved.matchAny, isFalse);
    expect(saved.filters.map((rule) => rule.any), [true, true]);
    expect(
      data.evaluate(saved, const ChartRange.lastYear()).series.single.values,
      [21, null, null, null, null, 26, null],
    );
  });
  testWidgets(
    'Switching from pie to calendar or buckets keeps chart and statistic compatible',
    (tester) async {
      await open(
        tester,
        initial: ChartDefinition(
          title: 'Steps',
          series: [ChartSeries(segment: 'Method breakdown')],
          kind: ChartKind.stacked,
        ),
      );
      await tester.revealAndTap(find.text('Presentation'));
      await tester.choose('Chart type', ChartKind.pie);
      expect(draft.grouping, ChartGrouping.period);
      expect(draft.statistic, ChartStatistic.mean);

      await tester.revealAndTap(find.text('Aggregation'));
      await tester.choose('Group by', ChartGrouping.auto);
      expect(draft.kind, ChartKind.columns);
      await tester.choose('Group by', ChartGrouping.buckets);
      expect(draft.kind, ChartKind.histogram);
      expect(draft.statistic, ChartStatistic.count);
      await tester.choose('Group by', ChartGrouping.month);
      await tester.choose('Statistic', ChartStatistic.sum);
      await tester.revealAndTap(find.text('SAVE CHART'));
      final saved = saves.single;
      expect(saved.grouping, ChartGrouping.month);
      expect(saved.kind, ChartKind.columns);
      expect(saved.statistic, ChartStatistic.sum);
      expect(saved.isValidConfiguration, isTrue);
    },
  );

  testWidgets(
    'Changing a step breakdown to a rate drops stacking; attempt counts drop rank filters',
    (tester) async {
      final initial = defaultCharts()[4]
        ..filters = [QuickFilter.excludeWorst.rule()];
      await open(tester, initial: initial);
      await tester.revealAndTap(find.text('Data'));
      await tester.choose('Metric', ChartMetric.tps);
      expect(draft.kind, ChartKind.columns);
      expect(find.textContaining('cannot be stacked'), findsOneWidget);
      expect(draft.filters.single.rankFilter, QuickFilter.excludeWorst);
      await tester.choose('Metric', ChartMetric.attempts);
      await tester.revealAndTap(find.text('SAVE CHART'));
      final saved = saves.single;
      expect(saved.filters, isEmpty);
      expect(saved.statistic, ChartStatistic.count);
      expect(saved.isValidConfiguration, isTrue);
      expect(initial.kind, ChartKind.stacked);
      expect(initial.filters, hasLength(1));
    },
  );

  testWidgets(
    'Quick control choices keep a valid default when the selection is disabled',
    (tester) async {
      await open(tester);
      await tester.revealAndTap(find.text('Presentation'));
      await tester.choose('Quick controls', QuickControl.grouping);
      await tester.choose('Starting choice', 'Week');
      expect(draft.grouping, ChartGrouping.week);
      await tester.revealAndTap(find.widgetWithText(FilterChip, 'Week'));
      expect(draft.quickOptions, isNot(contains('Week')));
      expect(draft.quickOptions, contains(draft.currentQuickValue));
      await tester.revealAndTap(find.widgetWithText(FilterChip, 'Week'));
      expect(draft.quickOptions, contains('Week'));
      await tester.choose('Starting choice', 'Day');
      await tester.choose('Quick controls', QuickControl.none);
      await tester.revealAndTap(find.text('By solve / By day'));
      await tester.revealAndTap(find.text('SAVE CHART'));
      expect(saves.single.quickOptions, isNull);
      expect(saves.single.showDailySwitch, isTrue);
      expect(saves.single.grouping, ChartGrouping.day);
    },
  );
  testWidgets(
    'Typed conditions block invalid values and preserve OR separate from shortcuts',
    (tester) async {
      await open(tester);
      await tester.revealAndTap(find.text('Filters'));
      await tester.revealAndTap(find.text('Exclude DNF'));
      await tester.revealAndTap(find.text('+ Condition'));
      await tester.choose('Field', 'Turns');
      await tester.choose('Operator', '>');
      final value = find.byType(TextFormField);
      await tester.enterText(value, 'NaN');
      await tester.pumpAndSettle();
      expect(find.text('Enter a finite number'), findsOneWidget);
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'SAVE CHART'),
            )
            .onPressed,
        isNull,
      );
      await tester.enterText(value, '70');
      await tester.pumpAndSettle();
      await tester.revealAndTap(find.byTooltip('Done'));
      await tester.revealAndTap(find.text('+ Condition'));
      await tester.choose('Field', 'Recorded method');
      await tester.choose('Operator', '≠');
      await tester.choose('Value', 'CFOP 4-look LL');
      await tester.revealAndTap(find.byTooltip('Done'));
      await tester.revealAndTap(find.text('Any · OR'));
      await tester.revealAndTap(find.text('SAVE CHART'));
      final filters = saves.single.filters;
      expect(QuickFilter.excludeDnf.matches(filters.first), isTrue);
      expect(filters.last.any, isTrue);
      expect(filters.last.children!.map((rule) => rule.summary), [
        'Turns > 70 turns',
        'Recorded method ≠ CFOP 4-look LL',
      ]);
      expect(
        data
            .evaluate(saves.single, const ChartRange.lastYear())
            .series
            .single
            .values,
        [21, 22, 23, 24, 25, 26, 27],
      );
    },
  );

  testWidgets(
    'A missing value check needs no input and can be removed in both modes',
    (tester) async {
      await open(tester);
      await tester.revealAndTap(find.text('Filters'));
      await tester.revealAndTap(find.text('+ Condition'));
      await tester.choose('Field', 'Steps skipped');
      await tester.choose('Operator', 'Is missing');
      expect(find.byType(TextFormField), findsNothing);
      expect(draft.filters.single.valid, isTrue);
      await tester.choose('Operator', '=');
      expect(find.byType(TextFormField), findsOneWidget);
      await tester.revealAndTap(find.byTooltip('Remove filter'));
      expect(draft.filters, isEmpty);
      await tester.revealAndTap(find.text('+ Condition'));
      await tester.choose('Field', 'Outcome');
      await tester.choose('Value', 'dnf');
      await tester.revealAndTap(find.byTooltip('Done'));
      expect(draft.filters.single.value, 'dnf');
      await tester.revealAndTap(find.byTooltip('Remove condition'));
      await tester.revealAndTap(find.text('SAVE CHART'));
      expect(saves.single.filters, isEmpty);
    },
  );

  testWidgets(
    'Dashboard changes require confirmation and reset only the current session',
    (tester) async {
      final practice = createTestPracticeController(
        repository: MemorySolveHistoryRepository(),
      );
      addTearDown(practice.dispose);
      await practice.initialize();
      final settings = DashboardSettings();
      final preferences = settings.preferences;
      final session = practice.selectedSession.id;
      preferences.shared.charts.length = 2;
      preferences.customize(session);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AnalyzeView(
              practice: practice,
              mobile: false,
              settings: settings,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      Future<void> removeFirst() async {
        await tester.revealAndTap(find.byTooltip('Chart actions').first);
        await tester.revealAndTap(find.text('Remove chart'));
      }

      await removeFirst();
      await tester.revealAndTap(find.text('CANCEL'));
      expect(preferences.profile(session).charts, hasLength(2));
      await removeFirst();
      await tester.revealAndTap(find.text('REMOVE'));
      expect(
        preferences.profile(session).charts.single.kind,
        ChartKind.histogram,
      );

      await tester.revealAndTap(find.byKey(const Key('dashboard-layout')));
      await tester.revealAndTap(find.text('RESET TO DEFAULTS'));
      await tester.revealAndTap(find.text('CANCEL'));
      expect(preferences.profile(session).charts, hasLength(1));
      await tester.revealAndTap(find.text('RESET TO DEFAULTS'));
      await tester.revealAndTap(find.text('CONFIRM'));
      expect(
        preferences
            .profile(session)
            .hasSameSettings(DashboardProfile.defaults()),
        isTrue,
      );
      await tester.revealAndTap(find.byTooltip('Move down').first);
      await tester.revealAndTap(find.text('DONE'));
      expect(
        preferences.profile(session).charts.first.kind,
        ChartKind.histogram,
      );
      expect(preferences.shared.charts, hasLength(2));
      expect(preferences.shared.charts.first.title, 'Solve Time');
    },
  );
}
