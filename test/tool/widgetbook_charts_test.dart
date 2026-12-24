import 'package:crubik/features/practice/presentation/practice_page.dart';
import 'package:crubik/features/practice/presentation/charts/analyze_view.dart';
import 'package:crubik/features/practice/presentation/charts/chart_plot.dart';
import 'package:crubik/features/practice/presentation/widgets/chart_inspector.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:crubik/features/practice/application/charts/chart_config.dart';
import 'package:crubik/features/practice/application/charts/chart_data.dart';
import '../../tool/widgetbook/charts/charts_preview.dart';
import 'package:crubik/features/practice/application/charts/dashboard_preferences.dart';
import '../../tool/widgetbook/preview.dart';

void main() {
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
          expect(find.text('EXPLORE'), findsOneWidget);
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
    expect(find.text('FROM'), findsOneWidget);
    expect(find.text('TO'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.ensureVisible(find.text('1000 solves'));
    await tester.tap(find.text('1000 solves'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('APPLY'));
    await tester.pumpAndSettle();
    expect(find.text('Last 1000 solves – Now'), findsOneWidget);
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
