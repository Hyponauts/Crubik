import 'package:crubik/features/practice/presentation/practice_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../tool/widgetbook/charts/chart_config.dart';
import '../../tool/widgetbook/charts/chart_data.dart';
import '../../tool/widgetbook/charts/charts_preview.dart';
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
        expect(find.byType(ChartsPreview), findsOneWidget);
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
          expect(find.text('Solve Time'), findsOneWidget);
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
    final data = PreviewChartData(practice);
    const range = PreviewRange(RangeKind.year);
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
    final integer = PreviewChart(
      title: 'Skips',
      series: [PreviewSeries(metric: ChartMetric.skipped)],
      filters: [
        PreviewFilter(field: 'Steps skipped', operator: '=', value: '0'),
      ],
      grouping: ChartGrouping.buckets,
      statistic: ChartStatistic.count,
      kind: ChartKind.histogram,
    );
    expect(data.evaluate(integer, range).labels.first, '0–1');

    await tester.tap(find.byKey(const Key('charts-section-HISTORY')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('analyze-history-tabs')), findsOneWidget);
    await tester.tap(find.byKey(const Key('charts-section-CHARTS')));
    await tester.pumpAndSettle();
    expect(find.text('Solve Time'), findsOneWidget);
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
    expect(find.text('F2L recognition'), findsOneWidget);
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
      await tester.tap(plot);
      await tester.pumpAndSettle();
      expect(find.textContaining('contributing'), findsOneWidget);
      await tester.tap(find.text('CLOSE'));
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
    final data = PreviewChartData(practice);
    const range = PreviewRange(RangeKind.year);
    final charts = defaultCharts();
    for (final chart in charts.take(3)) {
      expect(data.evaluate(chart, range).isEmpty, isFalse);
    }
    for (final chart in charts.skip(3)) {
      expect(data.evaluate(chart, range).isEmpty, isTrue);
    }
  });
}
