import 'package:crubik/features/practice/presentation/practice_page.dart';
import 'package:crubik/features/practice/presentation/charts/analyze_view.dart';
import 'package:crubik/features/practice/presentation/charts/chart_editor.dart';
import 'package:crubik/features/practice/presentation/charts/chart_plot.dart';
import 'package:crubik/features/practice/presentation/charts/chart_widgets.dart';
import 'package:crubik/features/practice/presentation/widgets/chart_inspector.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:crubik/core/theme/chart_style.dart';
import 'package:crubik/features/practice/presentation/widgets/chart_legend.dart';
import 'dart:convert';
import '../support/practice_controller_factory.dart';
import 'package:crubik/features/practice/domain/solve_record.dart';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:crubik/features/practice/application/charts/chart_config.dart';
import 'package:crubik/features/practice/application/charts/chart_data.dart';
import '../../tool/widgetbook/charts/charts_preview.dart';
import 'package:crubik/features/practice/application/charts/dashboard_preferences.dart';
import 'package:crubik/features/practice/application/charts/dashboard_settings.dart';
import '../../tool/widgetbook/preview.dart';

class _UnstableStore implements DashboardSettingsStore {
  var attempts = 0;
  final writes = <String>[];
  @override
  Future<String?> load() async {
    if (attempts++ == 0) throw StateError('offline');
    final settings = DashboardPreferences()..customize('guest');
    settings.shared.charts.first.title = 'My chart';
    settings.profile('guest').charts.first.title = 'Guest chart';
    return settings.encode();
  }

  @override
  Future<void> save(String value) async {
    writes.add(value);
  }
}

void main() {
  testWidgets(
    'Analyze refreshes relative periods at local midnight and on resume',
    (tester) async {
      var now = DateTime(2026, 12, 31, 23, 59, 55);
      final practice = createTestPracticeController(
        repository: MemorySolveHistoryRepository(),
      );
      addTearDown(practice.dispose);
      await practice.initialize();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AnalyzeView(
              practice: practice,
              mobile: true,
              settings: DashboardSettings(),
              now: () => now,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      ChartData data() =>
          tester.widget<ChartPanel>(find.byType(ChartPanel).first).data;
      final before = data();
      expect(before.referenceDate, now);
      now = DateTime(2027);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(data(), isNot(same(before)));
      expect(data().referenceDate, now);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      now = DateTime(2027, 1, 3, 11);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(data().referenceDate, now);
      expect(tester.takeException(), isNull);
    },
  );
  test(
    'Only a successful dashboard read enables writes, including after a retry',
    () async {
      final store = _UnstableStore();
      final settings = DashboardSettings(store);
      await expectLater(settings.load(), throwsStateError);
      expect(settings.isLoaded, isFalse);
      await expectLater(settings.save(), throwsStateError);
      expect(store.writes, isEmpty);
      await settings.load();
      expect(settings.isLoaded, isTrue);
      await settings.save();
      final restored = DashboardPreferences.decode(store.writes.single);
      expect(restored.shared.charts.first.title, 'My chart');
      expect(restored.profile('guest').charts.first.title, 'Guest chart');
      expect(store.attempts, 2);
    },
  );

  testWidgets(
    'By day shows only the last Ao5 even when the last window is DNF',
    (tester) async {
      final start = DateTime(2026, 12, 1);
      for (final endsInDnf in [false, true]) {
        final repository = MemorySolveHistoryRepository();
        for (var i = 0; i < 6; i++) {
          await repository.add(
            SolveRecord(
              id: 'solve-$i',
              scramble: 'R',
              elapsed: Duration(seconds: (i + 1) * 10),
              moveCount: 15,
              createdAt: start.add(Duration(minutes: i)),
              outcome: endsInDnf && i >= 4
                  ? SolveOutcome.dnf
                  : SolveOutcome.completed,
            ),
          );
        }
        final practice = createTestPracticeController(repository: repository);
        addTearDown(practice.dispose);
        await practice.initialize();
        final data = ChartData(practice, now: start);
        addTearDown(data.dispose);
        final chart = trendChart(ChartMetric.time);
        for (final series in chart.series) {
          series.visible = series.source == ChartSource.ao5;
        }
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: StatefulBuilder(
                builder: (context, change) => ChartPanel(
                  chart: chart,
                  data: data,
                  range: const ChartRange.lastYear(),
                  onChanged: () => change(() {}),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('quick-Solve Time')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('By day'));
        await tester.pumpAndSettle();

        final plot = tester.widget<ChartPlot>(find.byType(ChartPlot)).data;
        expect(
          plot.series.single.values.single,
          endsInDnf ? isNull : equals(40),
        );
        expect(
          plot.series.single.contributors.single.single.anchor.id,
          'solve-5',
        );
      }
    },
  );

  testWidgets('Dashboard retry keeps History usable and unlocks saved charts', (
    tester,
  ) async {
    final practice = createTestPracticeController(
      repository: MemorySolveHistoryRepository(),
    );
    addTearDown(practice.dispose);
    await practice.initialize();
    final store = _UnstableStore();
    final settings = DashboardSettings(store);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AnalyzeView(
            practice: practice,
            mobile: true,
            settings: settings,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Retry'), findsOneWidget);
    expect(find.byKey(const Key('dashboard-period')), findsNothing);
    final history = find.byKey(const Key('charts-section-HISTORY'));
    await tester.tap(history);
    await tester.pumpAndSettle();
    expect(find.text('SINGLE'), findsOneWidget);
    await tester.tap(find.byKey(const Key('charts-section-CHARTS')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.text('MY CHART'), findsOneWidget);
    expect(store.writes, isEmpty);
    expect(tester.takeException(), isNull);
  });

  test('hidden series and legacy histogram controls preserve the profile', () {
    final prefs = DashboardPreferences();
    prefs.shared.singleColumn = true;
    final trend = prefs.shared.charts.first;
    for (final item in trend.series) {
      item.visible = false;
    }
    final histogram = prefs.shared.charts.firstWhere(
      (item) => item.kind == ChartKind.histogram,
    );
    histogram.showDailySwitch = true;
    histogram.grouping = ChartGrouping.day;
    prefs.customize('session');

    final restored = DashboardPreferences.decode(prefs.encode());
    for (final profile in [restored.shared, restored.profile('session')]) {
      expect(profile.singleColumn, isTrue);
      expect(
        profile.charts.first.series.every((item) => !item.visible),
        isTrue,
      );
      final buckets = profile.charts.firstWhere(
        (item) => item.kind == ChartKind.histogram,
      );
      expect(buckets.showDailySwitch, isFalse);
      expect(buckets.grouping, ChartGrouping.buckets);
      expect(buckets.isValidConfiguration, isTrue);
    }
  });

  test('series stay identifiable with filters and mixed components', () {
    final chart = defaultCharts().last;
    chart.series.first.component = ChartComponent.full;
    chart.series.first.segment = 'Entire solve';
    chart.series.last.segment = 'Entire solve';
    expect(chart.seriesName(0), isNot(chart.seriesName(1)));
    expect(
      plotColor(chart.colorIndexFor(0)),
      isNot(plotColor(chart.colorIndexFor(1))),
    );
    for (final item in chart.series) {
      item.component = ChartComponent.full;
      item.filters = [QuickFilter.telemetry.rule()];
    }
    expect(chart.seriesName(0), startsWith('#1 · '));
    expect(chart.seriesName(1), startsWith('#2 · '));
  });

  testWidgets('Removing a nested group keeps its parent', (tester) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      const CrubikPreview(
        scenario: PreviewScenario.history,
        chartsStory: ChartsStory.explore,
      ),
    );
    await tester.pumpAndSettle();
    Future<void> press(Finder target) async {
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    expect(find.text('QUICK FILTERS'), findsOneWidget);
    await press(find.text('+ Group'));
    await press(find.text('+ Group').first);
    expect(find.byTooltip('Remove group'), findsNWidgets(2));
    await press(find.byTooltip('Remove group').last);
    expect(find.byTooltip('Remove group'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Practice and independent sessions preserve edits to the original chart',
    (tester) async {
      tester.view.physicalSize = const Size(1040, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        const CrubikPreview(
          scenario: PreviewScenario.history,
          chartsStory: ChartsStory.dashboard,
        ),
      );
      await tester.pumpAndSettle();
      final view = tester.widget<AnalyzeView>(find.byType(AnalyzeView));
      final practice = view.practice;
      final first = practice.selectedSession.id;
      final second = practice.createSession(name: 'Review session');
      practice.selectSession(first);
      await tester.pumpAndSettle();
      view.settings.preferences.customize(second.id);
      view.settings.preferences.profile(second.id).charts.clear();
      final charts = view.settings.preferences.shared.charts;
      final count = charts.length;
      Future<void> tap(Finder target) async {
        await tester.ensureVisible(target);
        await tester.pumpAndSettle();
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      Future<void> roundTrip() async {
        practice.selectSession(second.id);
        await tester.pumpAndSettle();
        expect(find.text('EDIT CHART'), findsNothing);
        practice.selectSession(first);
        await tester.pumpAndSettle();
        expect(find.text('EDIT CHART'), findsOneWidget);
      }

      await tap(find.byTooltip('Chart actions').last);
      await tap(find.text('Edit chart'));

      expect(find.text('QUICK FILTERS'), findsOneWidget);
      await tap(find.text('No skipped steps'));
      await tap(find.text('Practice').last);
      expect(find.text('EDIT CHART'), findsNothing);
      await tap(find.text('Analyze').last);
      expect(find.text('EDIT CHART'), findsOneWidget);
      await roundTrip();
      expect(
        tester
            .widget<FilterChip>(
              find.widgetWithText(FilterChip, 'No skipped steps'),
            )
            .selected,
        isTrue,
      );
      await tap(find.text('Filters').last);
      await roundTrip();
      await roundTrip();
      await tap(find.text('SAVE CHART'));
      expect(charts, hasLength(count));
      expect(
        charts.last.filters.any(QuickFilter.noSkippedSteps.matches),
        isTrue,
      );
    },
  );

  testWidgets(
    'Inspecting a rule does not require Apply before leaving filters',
    (tester) async {
      await tester.pumpWidget(
        const CrubikPreview(
          scenario: PreviewScenario.history,
          chartsStory: ChartsStory.filtered,
        ),
      );
      await tester.pumpAndSettle();
      Future<void> press(Finder target) async {
        await tester.ensureVisible(target);
        await tester.pumpAndSettle();
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      await press(
        find.ancestor(
          of: find.textContaining('#2 ·'),
          matching: find.byType(ChoiceChip),
        ),
      );
      await press(find.text(ChartFilter().summary).last);
      await press(find.byTooltip('Done'));
      await press(find.text('Data').last);
      expect(find.text('QUICK FILTERS'), findsNothing);
      expect(find.text('MEASUREMENTS'), findsOneWidget);
    },
  );

  testWidgets(
    'Large text starts with a collapsed preview and permits manual expansion',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(
        const CrubikPreview(
          scenario: PreviewScenario.history,
          chartsStory: ChartsStory.explore,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byTooltip('Expand preview'), findsOneWidget);
      await tester.tap(find.byTooltip('Expand preview'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Collapse preview'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Named series have independent live filters without an Apply step',
    (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        const CrubikPreview(
          scenario: PreviewScenario.history,
          chartsStory: ChartsStory.filtered,
        ),
      );
      await tester.pumpAndSettle();
      Future<void> tap(Finder target) async {
        await tester.ensureVisible(target);
        await tester.pumpAndSettle();
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      await tap(find.text('Data').last);
      final names = find.byWidgetPredicate(
        (widget) =>
            widget is TextField &&
            (widget.decoration?.labelText ?? '').startsWith('Series name'),
      );
      expect(names, findsOneWidget);
      await tester.enterText(names.first, 'Normal');
      await tester.pumpAndSettle();
      await tap(
        find.widgetWithText(ChoiceChip, 'Time · All F2L pairs · Recognition'),
      );
      await tester.enterText(names.last, 'Fast');
      await tester.pumpAndSettle();
      await tap(find.text('Filters').last);
      await tap(find.widgetWithText(ChoiceChip, 'Normal'));
      await tap(find.text('Exclude best 5%'));
      expect(find.widgetWithText(ChoiceChip, 'Normal (1)'), findsOneWidget);
      expect(find.text('APPLY'), findsNothing);
      await tap(find.text('Data').last);
      expect(find.text('QUICK FILTERS'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  test('nested filters are copied independently and survive a round trip', () {
    final preferences = DashboardPreferences();
    final group = ChartFilter(
      children: [
        ChartFilter(),
        ChartFilter(field: 'Turns', value: '75'),
      ],
      any: true,
    );
    final chart = preferences.shared.charts.first;
    chart.filters = [QuickFilter.telemetry.rule(), group];
    final original = chart.filters.map((rule) => rule.summary).join(' AND ');
    final copy = chart.copy();
    copy.filters.last.children!.first.value = '10';
    expect(group.children!.first.value, '40');
    final saved = DashboardPreferences.decode(
      preferences.encode(),
    ).shared.charts.first;
    expect(saved.filters.map((rule) => rule.summary).join(' AND '), original);
    expect(original, contains(' AND ('));
    expect(original, contains(' OR '));
    expect(saved.filters.last.any, isTrue);
  });

  test('Dashboard uses the solve analysis colours for matching metrics', () {
    final split = defaultCharts().last;
    expect(plotColor(split.colorIndexFor(0)), CrubikChartStyle.recognition);
    expect(plotColor(split.colorIndexFor(1)), CrubikChartStyle.execution);
    final tps = trendChart(ChartMetric.tps);
    expect(plotColor(tps.colorIndexFor(0)), CrubikChartStyle.tps);
    final solveTime = trendChart(ChartMetric.time);
    for (final (index, item) in tps.series.indexed) {
      expect(
        plotColor(tps.colorIndexFor(index)),
        plotColor(solveTime.colorIndexFor(index)),
        reason: item.source.label,
      );
    }
    final before = plotColor(tps.colorIndexFor(2));
    tps.series.first.visible = false;
    expect(plotColor(tps.colorIndexFor(2)), before);
    expect({
      for (var i = 0; i < tps.series.length; i++)
        plotColor(tps.colorIndexFor(i)),
    }, hasLength(tps.series.length));
  });

  testWidgets(
    'Legend wraps and toggles a hidden series without losing its place',
    (tester) async {
      final visible = [true, false];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 150,
                child: MediaQuery(
                  data: const MediaQueryData(textScaler: TextScaler.linear(2)),
                  child: StatefulBuilder(
                    builder: (context, update) => ChartLegend(
                      items: const [
                        (
                          label: 'Recognition',
                          color: CrubikChartStyle.recognition,
                        ),
                        (label: 'Execution', color: CrubikChartStyle.execution),
                      ],
                      isVisible: (i) => visible[i],
                      onToggle: (i) => update(() => visible[i] = !visible[i]),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Execution'));
      await tester.pumpAndSettle();
      expect(visible, [true, true]);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Changing the filter scope updates the draft immediately per series',
    (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        const CrubikPreview(
          scenario: PreviewScenario.history,
          chartsStory: ChartsStory.explore,
        ),
      );
      await tester.pumpAndSettle();
      Future<void> choose(String label) async {
        final target = find.text(label).last;
        await tester.ensureVisible(target);
        await tester.pumpAndSettle();
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      bool noSkips() => tester
          .widget<FilterChip>(
            find.widgetWithText(FilterChip, 'No skipped steps'),
          )
          .selected;
      expect(find.text('All series'), findsNothing);
      await choose('Filter per series');
      await choose(ChartSource.single.label);
      expect(
        tester
            .widget<ChoiceChip>(
              find.widgetWithText(ChoiceChip, ChartSource.single.label),
            )
            .showCheckmark,
        isFalse,
      );
      await choose('No skipped steps');
      expect(noSkips(), isTrue);
      await choose(ChartSource.ao5.label);
      expect(noSkips(), isFalse);
      await choose('All series (1)');
      expect(noSkips(), isFalse);
      await choose('${ChartSource.single.label} (1)');
      expect(noSkips(), isTrue);
      await choose('Filters');
      expect(
        find.textContaining('${ChartSource.single.label}: No skipped steps'),
        findsOneWidget,
      );
      await choose('Filters');
      await choose('Filter per series');
      expect(
        find.widgetWithText(ChoiceChip, ChartSource.single.label),
        findsNothing,
      );
      await choose('Filters');
      expect(
        find.textContaining('${ChartSource.single.label}: No skipped steps'),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Explore shortcuts are independent and update the underlying conditions',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        const CrubikPreview(
          scenario: PreviewScenario.history,
          chartsStory: ChartsStory.explore,
        ),
      );
      await tester.pumpAndSettle();
      Finder chip(String label) => find.widgetWithText(FilterChip, label);
      bool active(String label) =>
          tester.widget<FilterChip>(chip(label)).selected;
      Future<void> tapFilter(String label) async {
        await tester.ensureVisible(chip(label));
        await tester.pumpAndSettle();
        await tester.tap(chip(label));
        await tester.pumpAndSettle();
      }

      expect(active('With verified time'), isTrue);
      expect(active('Exclude DNF'), isFalse);
      await tapFilter('Exclude DNF');
      expect(active('Exclude DNF'), isTrue);
      expect(find.text('Outcome'), findsNothing);
      expect(find.text('Target'), findsNothing);
      expect(find.text('Filter scope'), findsNothing);
      await tapFilter('With verified time');
      expect(active('With verified time'), isFalse);
      expect(active('Exclude DNF'), isTrue);
      await tapFilter('With telemetry');
      expect(active('With telemetry'), isTrue);
      expect(find.text('APPLY'), findsNothing);
      await tapFilter('Exclude best 5%');
      expect(active('Exclude best 5%'), isTrue);
      await tapFilter('Exclude worst 5%');
      expect(active('Exclude best 5%'), isFalse);
      await tapFilter('Exclude worst 5%');
      await tester.ensureVisible(find.text('Filters').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Filters').last);
      await tester.pumpAndSettle();
      expect(find.text('Exclude DNF AND With telemetry'), findsOneWidget);
      expect(find.text('QUICK FILTERS'), findsNothing);
      expect(find.text('Outcome'), findsNothing);
      expect(find.text('Target'), findsNothing);
      expect(find.text('Filter scope'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  test(
    'starter charts expose their evidence rules and preserve them when saved',
    () {
      final defaults = DashboardPreferences.decode(
        DashboardPreferences().encode(),
      ).shared.charts;
      final flags = [
        for (final chart in defaults)
          [
            for (final quick in QuickFilter.values)
              if (chart.filters.any(quick.matches)) quick,
          ],
      ];
      const verified = QuickFilter.verifiedTime;
      expect(flags, [
        [verified],
        [QuickFilter.excludeDnf, verified],
        <QuickFilter>[],
        [verified],
        [QuickFilter.excludeDnf, QuickFilter.telemetry, verified],
        [QuickFilter.excludeDnf, QuickFilter.telemetry, verified],
      ]);
    },
  );

  testWidgets(
    'dashboard actions match session scope and enabled reset targets',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1024, 1800);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        const CrubikPreview(
          scenario: PreviewScenario.history,
          chartsStory: ChartsStory.dashboard,
        ),
      );
      await tester.pumpAndSettle();
      final layout = find.byKey(const Key('dashboard-layout'));
      await tester.ensureVisible(layout);
      await tester.tap(layout);
      await tester.pumpAndSettle();
      bool enabled(String label) =>
          tester
              .widget<OutlinedButton>(
                find.widgetWithText(OutlinedButton, label),
              )
              .onPressed !=
          null;
      Future<void> tapAction(String label) async {
        await tester.ensureVisible(find.text(label));
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
      }

      void checkSpacing() {
        final buttons = find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byType(OutlinedButton),
        );
        final description = find.textContaining(
          'The profile dashboard is used',
        );
        var bottom = tester.getBottomLeft(description).dy;
        for (var index = 0; index < buttons.evaluate().length; index++) {
          final rect = tester.getRect(buttons.at(index));
          expect(rect.top - bottom, greaterThanOrEqualTo(index == 0 ? 16 : 10));
          bottom = rect.bottom;
        }
      }

      expect(find.text('Editing the profile dashboard'), findsOneWidget);
      checkSpacing();
      expect(find.textContaining('shared dashboard'), findsNothing);
      expect(enabled('RESET TO DEFAULTS'), isFalse);
      await tapAction('CUSTOMIZE FOR THIS SESSION');
      checkSpacing();
      expect(find.text('EDIT SHARED DASHBOARD'), findsNothing);
      expect(enabled('REMOVE SESSION DASHBOARD'), isTrue);
      expect(enabled('RESET TO PROFILE DASHBOARD'), isFalse);
      expect(enabled('RESET TO DEFAULTS'), isFalse);
      await tapAction('Single column');
      expect(enabled('RESET TO PROFILE DASHBOARD'), isTrue);
      expect(enabled('RESET TO DEFAULTS'), isTrue);
      await tapAction('RESET TO PROFILE DASHBOARD');
      await tapAction('CONFIRM');
      expect(enabled('RESET TO PROFILE DASHBOARD'), isFalse);
      expect(enabled('REMOVE SESSION DASHBOARD'), isTrue);
      await tapAction('REMOVE SESSION DASHBOARD');
      await tapAction('CONFIRM');
      expect(enabled('CUSTOMIZE FOR THIS SESSION'), isTrue);
      expect(enabled('RESET TO DEFAULTS'), isFalse);
    },
  );

  test(
    'resetting an override copies the source and only removal restores inheritance',
    () {
      final prefs = DashboardPreferences();
      expect(prefs.differsFromDefaults('a'), isFalse);
      prefs.shared.singleColumn = true;
      prefs.customize('a');
      expect(prefs.differsFromShared('a'), isFalse);
      prefs.profile('a').charts.first.series.first.visible = false;
      expect(prefs.differsFromShared('a'), isTrue);
      prefs.resetToShared('a');
      expect(prefs.differsFromShared('a'), isFalse);
      prefs.resetToDefaults('a');
      expect(prefs.differsFromDefaults('a'), isFalse);
      expect(prefs.differsFromDefaults('b'), isTrue);
      prefs.resetToShared('a');
      prefs.shared.charts.removeLast();
      expect(prefs.differsFromShared('a'), isTrue);
      prefs.useShared('a');
      expect(prefs.profile('a'), same(prefs.shared));
    },
  );

  for (final size in [
    const Size(320, 568),
    const Size(390, 844),
    const Size(844, 390),
    const Size(1366, 900),
  ]) {
    for (final story in [
      ChartsStory.dashboard,
      ChartsStory.explore,
      ChartsStory.filtered,
      ChartsStory.buckets,
      ChartsStory.noTelemetry,
      ChartsStory.empty,
    ]) {
      testWidgets('${story.name} renders at $size', (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = size;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          CrubikPreview(scenario: PreviewScenario.history, chartsStory: story),
        );
        await tester.pumpAndSettle();
        expect(find.byType(AnalyzeView), findsOneWidget);
        if ([
          ChartsStory.explore,
          ChartsStory.filtered,
          ChartsStory.buckets,
        ].contains(story)) {
          expect(find.text('CREATE CHART'), findsOneWidget);
          expect(find.text('ADD TO DASHBOARD'), findsOneWidget);
        } else {
          expect(find.text('CHARTS'), findsOneWidget);
          expect(find.text('HISTORY'), findsOneWidget);
          expect(find.text('SOLVE TIME'), findsOneWidget);
        }
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets(
    'landscape aligns panels and opens contributors in regular history',
    (tester) async {
      tester.view.physicalSize = const Size(1024, 460);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        const CrubikPreview(
          scenario: PreviewScenario.history,
          chartsStory: ChartsStory.dashboard,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('ANALYZE'), findsNothing);
      expect(find.byKey(const Key('export-solves-button')), findsNothing);
      expect(
        tester.getRect(find.byKey(const Key('dashboard-period'))).center.dy,
        closeTo(tester.getRect(find.text('CHARTS')).center.dy, 2),
      );
      final panels = find.byType(ChartPanel);
      expect(
        tester.getSize(panels.first).height,
        tester.getSize(panels.at(1)).height,
      );
      final navBefore = tester.getRect(
        find.byKey(const Key('charts-section-CHARTS')),
      );
      final periodBounds = tester.getRect(
        find.byKey(const Key('dashboard-period')),
      );
      final panel = tester.widget<ChartPanel>(panels.first);
      for (final source in [ChartSource.ao5, ChartSource.single]) {
        final result = panel.data.results[source]!.first;
        panel.onOpenResult!(result);
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('analyze-history-tabs')), findsOneWidget);
        expect(
          tester.getRect(find.byKey(const Key('charts-section-CHARTS'))),
          navBefore,
        );
        expect(
          tester.getRect(find.byKey(const Key('analyze-history-tabs'))).center,
          periodBounds.center,
        );
        final target = result.average == null
            ? 'solve-row-${result.anchor.id}'
            : 'average-detail-${result.average!.id}';
        expect(find.byKey(Key(target)), findsOneWidget);
        expect(tester.takeException(), isNull);
        final sections = tester.widget<TabBar>(
          find.ancestor(of: find.text('CHARTS'), matching: find.byType(TabBar)),
        );
        final history = tester.widget<TabBar>(
          find.descendant(
            of: find.byKey(const Key('analyze-history-tabs')),
            matching: find.byType(TabBar),
          ),
        );
        expect(sections.labelStyle?.fontSize, 13);
        expect(history.labelStyle, sections.labelStyle);
        expect(sections.controller!.index, 1);
        await tester.tap(find.text('CHARTS'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 80));
        expect(sections.controller!.animation!.value, inExclusiveRange(0, 1));
        await tester.pumpAndSettle();
      }
    },
  );

  testWidgets('portrait phone fits two full chart panels including captions', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(864, 1920);
    tester.view.devicePixelRatio = 2;
    tester.view.padding = const FakeViewPadding(top: 90, bottom: 56);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      const CrubikPreview(
        scenario: PreviewScenario.history,
        chartsStory: ChartsStory.dashboard,
      ),
    );
    await tester.pumpAndSettle();
    final list = tester.getRect(
      find.byKey(const PageStorageKey('charts-dashboard-scroll')),
    );
    final panels = find.byType(ChartPanel);
    expect(
      tester.getBottomLeft(panels.at(1)).dy,
      lessThanOrEqualTo(list.bottom),
    );
    expect(
      tester.getSize(find.byType(LineChart).first).height,
      greaterThan(150),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Discard confirmation keeps edited sources until explicitly discarded',
    (tester) async {
      await tester.pumpWidget(
        const CrubikPreview(
          scenario: PreviewScenario.history,
          chartsStory: ChartsStory.explore,
        ),
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Data'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Data'));
      await tester.pumpAndSettle();
      final source = find.widgetWithText(FilterChip, ChartSource.ao5.label);
      await tester.ensureVisible(source);
      await tester.pumpAndSettle();
      final before = tester.widget<FilterChip>(source).selected;
      await tester.tap(source);
      await tester.pumpAndSettle();
      expect(tester.widget<FilterChip>(source).selected, !before);
      final back = find.byTooltip('Back to dashboard');
      await tester.tap(back);
      await tester.pumpAndSettle();
      await tester.tap(find.text('KEEP EDITING'));
      await tester.pumpAndSettle();
      expect(tester.widget<FilterChip>(source).selected, !before);
      await tester.tap(back);
      await tester.pumpAndSettle();
      await tester.tap(find.text('DISCARD'));
      await tester.pumpAndSettle();
      expect(find.text('CHARTS'), findsOneWidget);
    },
  );

  test(
    'invalid filter entries are isolated by profile, including nested rules',
    () {
      final prefs = DashboardPreferences()
        ..customize('valid')
        ..customize('broken');
      prefs.shared.singleColumn = true;
      prefs.shared.charts.first.title = 'Profile title';
      prefs.profile('valid').charts.first.title = 'Preserved';
      final damaged = jsonDecode(prefs.encode()) as Map;
      damaged['overrides']['broken']['charts'][0]['filters'] = [null];
      final loaded = DashboardPreferences.decode(jsonEncode(damaged));
      loaded.shared.singleColumn = false;
      final reloaded = DashboardPreferences.decode(loaded.encode());
      expect(reloaded.shared.singleColumn, isFalse);
      expect(reloaded.shared.charts.first.title, 'Profile title');
      expect(reloaded.profile('valid').charts.first.title, 'Preserved');
      expect(reloaded.overrides.containsKey('broken'), isFalse);

      for (final entry in [
        null,
        12,
        'invalid',
        [null],
      ]) {
        final json = jsonDecode(prefs.encode()) as Map;
        json['overrides']['broken']['charts'][0]['filters'] = [
          {
            'field': 'Result',
            'operator': '=',
            'value': '1',
            'children': [entry],
          },
        ];
        final restored = DashboardPreferences.decode(jsonEncode(json));
        expect(restored.shared.singleColumn, isTrue);
        expect(restored.profile('valid').charts.first.title, 'Preserved');
        expect(restored.overrides.containsKey('broken'), isFalse);
      }
    },
  );

  testWidgets('Dashboard buttons and reorder controls fit compact phones', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      const CrubikPreview(
        scenario: PreviewScenario.history,
        chartsStory: ChartsStory.dashboard,
      ),
    );
    await tester.pumpAndSettle();
    final layout = find.byKey(const Key('dashboard-layout'));
    final add = find.byKey(const Key('dashboard-explore'));
    await tester.scrollUntilVisible(
      layout,
      260,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(
      tester.getRect(add).top,
      greaterThanOrEqualTo(tester.getRect(layout).bottom),
    );
    await tester.ensureVisible(layout);
    await tester.pumpAndSettle();
    await tester.tap(layout);
    await tester.pumpAndSettle();
    expect(find.byTooltip('Move down'), findsWidgets);
    expect(tester.takeException(), isNull);
  });
  testWidgets(
    'A chart changed from another session is not implicitly duplicated',
    (tester) async {
      tester.view.physicalSize = const Size(1040, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        const CrubikPreview(
          scenario: PreviewScenario.history,
          chartsStory: ChartsStory.dashboard,
        ),
      );
      await tester.pumpAndSettle();
      final view = tester.widget<AnalyzeView>(find.byType(AnalyzeView));
      final practice = view.practice;
      final first = practice.selectedSession.id;
      final other = practice.createSession(name: 'Other');
      practice.selectSession(first);
      await tester.pumpAndSettle();
      final charts = view.settings.preferences.shared.charts;
      final count = charts.length;
      Future<void> tap(Finder target) async {
        await tester.ensureVisible(target);
        await tester.pumpAndSettle();
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      await tap(find.byTooltip('Chart actions').first);
      await tap(find.text('Edit chart'));
      await tap(find.text('Exclude DNF'));
      practice.selectSession(other.id);
      await tester.pumpAndSettle();
      charts.first = charts.first.copy()..title = 'Updated';
      practice.selectSession(first);
      await tester.pumpAndSettle();
      await tap(find.text('SAVE CHART'));
      expect(find.text('Chart changed or removed'), findsOneWidget);
      await tap(find.text('KEEP EDITING'));
      expect(charts, hasLength(count));
      expect(charts.first.title, 'Updated');
      await tap(find.text('SAVE CHART'));
      await tap(find.text('SAVE AS NEW'));
      expect(charts, hasLength(count + 1));
      expect(charts[1].title, 'Updated');
    },
  );

  testWidgets(
    'Invalid histogram text survives a destination change and blocks saving',
    (tester) async {
      await tester.pumpWidget(
        const CrubikPreview(
          scenario: PreviewScenario.history,
          chartsStory: ChartsStory.buckets,
        ),
      );
      await tester.pumpAndSettle();
      Future<void> tap(Finder target) async {
        await tester.ensureVisible(target);
        await tester.pumpAndSettle();
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      await tap(find.text('Auto').last);
      await tap(find.text('Fixed').last);
      final width = find.byWidgetPredicate(
        (w) =>
            w is TextField &&
            (w.decoration?.labelText ?? '').startsWith('Width ('),
      );
      await tester.enterText(width, '-4');
      await tester.pumpAndSettle();
      await tap(find.text('Practice').last);
      await tap(find.text('Analyze').last);
      expect(find.text('-4'), findsOneWidget);
      final save = find.widgetWithText(FilledButton, 'ADD TO DASHBOARD');
      expect(tester.widget<FilledButton>(save).onPressed, isNull);
      await tester.enterText(width, '1.5');
      await tester.pumpAndSettle();
      expect(tester.widget<FilledButton>(save).onPressed, isNotNull);
    },
  );

  testWidgets(
    'History restores Ao rows after returning from a dashboard edit',
    (tester) async {
      await tester.pumpWidget(
        const CrubikPreview(
          scenario: PreviewScenario.history,
          chartsStory: ChartsStory.dashboard,
        ),
      );
      await tester.pumpAndSettle();
      Future<void> tap(Finder target) async {
        await tester.ensureVisible(target);
        await tester.pumpAndSettle();
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      final history = find.byKey(const Key('charts-section-HISTORY'));
      await tap(history);
      await tap(find.widgetWithText(Tab, 'AO5'));
      expect(find.text('AO5'), findsAtLeastNWidgets(2));
      await tap(find.byKey(const Key('charts-section-CHARTS')));
      await tap(find.byTooltip('Chart actions').first);
      await tap(find.text('Edit chart'));
      await tap(find.byTooltip('Back to dashboard'));
      await tap(history);
      expect(find.text('AO5'), findsAtLeastNWidgets(2));
      expect(find.text('SOLVES'), findsNothing);
    },
  );

  testWidgets('Create draft keeps its baseline after visiting Practice', (
    tester,
  ) async {
    await tester.pumpWidget(
      const CrubikPreview(
        scenario: PreviewScenario.history,
        chartsStory: ChartsStory.explore,
      ),
    );
    await tester.pumpAndSettle();
    Future<void> tap(Finder target) async {
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    await tap(find.text('Presentation').last);
    final field = find.byWidgetPredicate(
      (item) =>
          item is TextField && item.decoration?.labelText == 'Chart title',
    );
    await tester.enterText(field, 'Custom solve time');
    await tester.pumpAndSettle();
    await tap(find.text('Practice').last);
    await tap(find.text('Analyze').last);
    await tap(find.byTooltip('Back to dashboard'));
    expect(find.text('Discard chart changes?'), findsOneWidget);
    await tap(find.text('KEEP EDITING'));
    await tap(find.text('Presentation').last);
    expect(find.text('Custom solve time'), findsOneWidget);
  });

  test('invalid profiles cannot replace valid session overrides', () {
    final prefs = DashboardPreferences();
    prefs.customize('keep');
    prefs.profile('keep').singleColumn = true;
    final broken = prefs.shared.charts.first;
    for (final rule in [
      ChartFilter(field: 'Ghost field'),
      ChartFilter(field: 'Ghost field', operator: 'Is missing'),
      ChartFilter(field: 'Ghost skipped', operator: 'Is available'),
      ChartFilter(field: 'Outcome', operator: '>', value: 'completed'),
      ChartFilter(value: 'NaN'),
    ]) {
      broken.filters = [rule];
      final restored = DashboardPreferences.decode(prefs.encode());
      expect(
        restored.shared.hasSameSettings(DashboardProfile.defaults()),
        isTrue,
      );
      expect(restored.profile('keep').singleColumn, isTrue);
    }
    broken.filters = [];
    broken.series.clear();
    expect(
      DashboardPreferences.decode(prefs.encode()).shared.charts.first.series,
      isNotEmpty,
    );
  });

  testWidgets(
    'Switching to a previously disabled metric keeps the starting choice valid',
    (tester) async {
      await tester.pumpWidget(
        const CrubikPreview(
          scenario: PreviewScenario.history,
          chartsStory: ChartsStory.explore,
        ),
      );
      await tester.pumpAndSettle();
      final view = tester.widget<AnalyzeView>(find.byType(AnalyzeView));
      final data = ChartData(view.practice);
      addTearDown(data.dispose);
      final initial = ChartDefinition(
        title: 'Compare',
        series: [ChartSeries()],
        quickControl: QuickControl.metric,
        quickOptions: {'Time', 'Turns'},
      );
      ChartDefinition? changed;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ChartEditor(
              initial: initial,
              editing: false,
              data: data,
              range: const ChartRange.lastYear(),
              onCancel: () {},
              onSave: (_) {},
              onDraftChanged: (value) => changed = value,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      tester
          .widget<ChartSelect<ChartMetric>>(
            find.byType(ChartSelect<ChartMetric>),
          )
          .onChanged(ChartMetric.tps);
      await tester.pumpAndSettle();
      expect(changed!.quickOptions, containsAll(['Time', 'Turns', 'TPS']));
      expect(changed!.currentQuickValue, 'TPS');
      await tester.ensureVisible(find.text('Presentation').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Presentation').last);
      await tester.pumpAndSettle();
      final choice = tester.widget<ChartSelect<String>>(
        find.byWidgetPredicate(
          (w) => w is ChartSelect<String> && w.label == 'Starting choice',
        ),
      );
      expect(choice.values, contains(choice.value));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Back exits an unchanged editor without asking to discard', (
    tester,
  ) async {
    await tester.pumpWidget(
      const CrubikPreview(
        scenario: PreviewScenario.history,
        chartsStory: ChartsStory.explore,
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Back to dashboard'));
    await tester.pumpAndSettle();
    expect(find.text('Discard chart changes?'), findsNothing);
    expect(find.text('CHARTS'), findsOneWidget);
  });

  testWidgets('dashboard uses real preview history and official windows', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      const CrubikPreview(
        scenario: PreviewScenario.history,
        chartsStory: ChartsStory.dashboard,
      ),
    );
    await tester.pumpAndSettle();
    final practice = tester
        .widget<PracticePage>(find.byType(PracticePage))
        .practiceController;
    final data = ChartData(practice);
    const range = ChartRange.lastYear();
    for (final chart in defaultCharts()) {
      expect(data.evaluate(chart, range).isEmpty, isFalse, reason: chart.title);
    }
    final histogram = data.evaluate(defaultCharts()[1], range);
    expect(
      histogram.series.single.values.whereType<double>().fold<double>(
        0,
        (a, b) => a + b,
      ),
      practice.solves.where((solve) => solve.hasVerifiedTime).length,
    );
    final integer = ChartDefinition(
      title: 'Skips',
      series: [ChartSeries(metric: ChartMetric.skipped)],
      filters: [ChartFilter(field: 'Steps skipped', operator: '=', value: '0')],
      grouping: ChartGrouping.buckets,
      statistic: ChartStatistic.count,
      kind: ChartKind.histogram,
    );
    expect(data.evaluate(integer, range).labels.first, '0');
    expect(data.evaluate(integer, range).bucketRanges.first, '0–1');
    final volume = defaultCharts()[2];
    expect(volume.range.inheritsDashboard, isTrue);
    final limited = ChartRange(
      from: const RangeBound(RangeBoundKind.solve, count: 10),
      to: const RangeBound(RangeBoundKind.solve, count: 15),
    );
    final resolved = data.resolveRange(limited);
    expect(resolved.minPosition, 10);
    expect(resolved.maxPosition, 15);
    expect(
      data
          .evaluate(volume, limited)
          .series
          .single
          .contributors
          .expand((items) => items)
          .length,
      6,
    );

    final stacked = defaultCharts()[4]..quickControl = QuickControl.metric;
    final options = stacked.quickValues(data.segments);
    expect(options, containsAll(['Time', 'Turns', 'Regrips']));
    expect(options, isNot(contains('TPS')));
    expect(options, isNot(contains('Steps skipped')));
    stacked.selectQuickValue('Steps skipped');
    expect(stacked.series.single.segment, 'Method breakdown');
    expect(stacked.series.single.metric, ChartMetric.time);
    stacked.selectQuickValue('Turns');
    expect(stacked.kind, ChartKind.stacked);
    expect(data.evaluate(stacked, range).series.length, greaterThan(1));

    await tester.tap(find.byKey(const Key('charts-section-HISTORY')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('analyze-history-tabs')), findsOneWidget);
    await tester.tap(find.byKey(const Key('charts-section-CHARTS')));
    await tester.pumpAndSettle();
    expect(find.text('SOLVE TIME'), findsOneWidget);
  });

  testWidgets('Explore saves a chart and returns to the dashboard', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      const CrubikPreview(
        scenario: PreviewScenario.history,
        chartsStory: ChartsStory.filtered,
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('ADD TO DASHBOARD'));
    await tester.pumpAndSettle();
    expect(find.text('F2L RECOGNITION'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Compact phone with larger text can open and close chart details',
    (tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 1.5;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(
        const CrubikPreview(
          scenario: PreviewScenario.history,
          chartsStory: ChartsStory.dashboard,
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final plot = find.byKey(const ValueKey('plot-Solve Time'));
      await tester.ensureVisible(plot);
      await tester.pumpAndSettle();
      await tester.tap(plot);
      await tester.pumpAndSettle();
      expect(find.textContaining('contributing'), findsOneWidget);
      final details = tester.widget<ChartDetails>(find.byType(ChartDetails));
      expect(details.rows.map((row) => row.label), ['Single', 'Ao12', 'Ao100']);
      await tester.tap(find.byTooltip('Close chart details'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Missing telemetry leaves time charts available', (tester) async {
    await tester.pumpWidget(
      const CrubikPreview(
        scenario: PreviewScenario.history,
        chartsStory: ChartsStory.noTelemetry,
      ),
    );
    await tester.pumpAndSettle();
    final practice = tester
        .widget<PracticePage>(find.byType(PracticePage))
        .practiceController;
    final data = ChartData(practice);
    const range = ChartRange.lastYear();
    final charts = defaultCharts();
    for (final chart in charts.take(3)) {
      expect(data.evaluate(chart, range).isEmpty, isFalse);
    }
    for (final chart in charts.skip(3)) {
      expect(data.evaluate(chart, range).isEmpty, isTrue);
    }
  });

  testWidgets('a dense histogram retains every bar while thinning labels', (
    tester,
  ) async {
    final labels = [for (var index = 0; index < 40; index++) 'bin$index'];
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox(
            width: 280,
            child: ChartPlot(
              data: PlotData(
                labels: labels,
                series: [
                  PlotSeries(
                    'Time',
                    List.filled(labels.length, 1),
                    List.generate(labels.length, (_) => []),
                    0,
                  ),
                ],
                unit: 'results',
                grouping: 'Auto',
              ),
              kind: ChartKind.histogram,
            ),
          ),
        ),
      ),
    );

    expect(
      tester.widget<BarChart>(find.byType(BarChart)).data.barGroups,
      hasLength(labels.length),
    );
    expect(find.text('bin0'), findsOneWidget);
    expect(find.text('bin1'), findsNothing);
    expect(find.byType(Scrollable), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Period keeps aligned count and unit on wide screens', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1366, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      const CrubikPreview(
        scenario: PreviewScenario.history,
        chartsStory: ChartsStory.dashboard,
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('dashboard-period')));
    await tester.pumpAndSettle();
    final count = tester.getRect(find.byType(TextFormField).first);
    final unit = tester.getRect(find.widgetWithText(InputDecorator, 'Unit'));
    expect(count.center.dy, closeTo(unit.center.dy, 1));
    expect(count.right, lessThan(unit.left));
    expect(tester.takeException(), isNull);
  });

  testWidgets('Period and quick controls fit a compact phone with large text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      const CrubikPreview(
        scenario: PreviewScenario.history,
        chartsStory: ChartsStory.dashboard,
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('dashboard-period')));
    await tester.pumpAndSettle();
    final selected = find.widgetWithText(ChoiceChip, '12 months');
    expect(tester.widget<ChoiceChip>(selected).selected, isTrue);
    expect(tester.widget<ChoiceChip>(selected).showCheckmark, isFalse);
    for (final period in ['1 day', '1 week', '12 months']) {
      final chip = find.widgetWithText(ChoiceChip, period);
      await tester.ensureVisible(chip);
      await tester.pumpAndSettle();
      await tester.tap(chip);
      await tester.pumpAndSettle();
      expect(tester.widget<ChoiceChip>(chip).selected, isTrue);
      expect(tester.widget<ChoiceChip>(chip).showCheckmark, isFalse);
    }
    final count = find.byType(TextFormField).first;
    final unit = find.widgetWithText(InputDecorator, 'Unit');
    final countRect = tester.getRect(count);
    final unitRect = tester.getRect(unit);
    expect(unitRect.top, greaterThan(countRect.bottom));
    expect(unitRect.left, closeTo(countRect.left, 1));
    expect(unitRect.width, closeTo(countRect.width, 1));
    expect(unitRect.width, greaterThan(160));
    expect(
      tester.getSize(count).height,
      closeTo(tester.getSize(unit).height, 1),
    );
    await tester.enterText(count, '3');
    await tester.pumpAndSettle();
    expect(tester.widget<ChoiceChip>(selected).selected, isFalse);
    expect(find.text('FROM'), findsOneWidget);
    expect(find.text('TO'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.ensureVisible(find.text('1000 solves'));
    await tester.tap(find.text('1000 solves'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('APPLY'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Last 1000 solves – Now'), findsOneWidget);
    expect(find.textContaining('Partial days possible'), findsOneWidget);
    final quick = find.byKey(const ValueKey('quick-Solve Time'));
    await tester.ensureVisible(quick);
    await tester.tap(quick);
    await tester.pumpAndSettle();
    await tester.tap(
      find.ancestor(
        of: find.text('By day'),
        matching: find.byType(CheckedPopupMenuItem<String>),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('By day'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('dashboard scope and quick choices survive a persisted round trip', () {
    final preferences = DashboardPreferences();
    preferences.shared.charts.first.series[1].visible = true;
    preferences.shared.charts.first.grouping = ChartGrouping.day;
    preferences.shared.charts[4].selectQuickValue('Recognition');
    preferences.customize('training');
    final training = preferences.profile('training');
    training.charts.first.series[1].visible = false;
    training.range = const ChartRange(
      from: RangeBound.relative(3, RelativeUnit.weeks),
      to: RangeBound.relative(1, RelativeUnit.weeks),
    );
    training.singleColumn = true;
    final restored = DashboardPreferences.decode(preferences.encode());
    expect(restored.profile('other').charts.first.series[1].visible, isTrue);
    expect(
      restored.profile('training').charts.first.series[1].visible,
      isFalse,
    );
    expect(restored.shared.charts.first.grouping, ChartGrouping.day);
    expect(
      restored.shared.charts[4].series.single.component,
      ChartComponent.recognition,
    );
    expect(
      restored.profile('training').range.label,
      '3 weeks ago – 1 week ago',
    );
    expect(restored.profile('training').singleColumn, isTrue);
    restored.resetShared();
    expect(
      restored.shared.charts[4].series.single.component,
      ChartComponent.full,
    );
    expect(restored.profile('training').singleColumn, isTrue);
    restored.useShared('training');
    expect(identical(restored.profile('training'), restored.shared), isTrue);
  });
}
