import 'package:crubik/features/practice/application/charts/chart_config.dart';
import 'package:crubik/features/practice/application/charts/chart_data.dart';
import 'package:crubik/features/practice/presentation/charts/chart_plot.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('Pie describes every slice using a single period', (
    tester,
  ) async {
    int? selected;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, change) => ChartPlot(
              kind: ChartKind.pie,
              data: const PlotData(
                labels: ['Period'],
                series: [
                  PlotSeries('Recognition', [3], [[]], 0),
                  PlotSeries('Execution', [7], [[]], 1),
                ],
                unit: 's',
                grouping: 'Entire period',
              ),
              selected: selected,
              onPoint: (series, point) => change(() => selected = series),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(PieChart), findsOneWidget);
    final description = find.bySemanticsLabel(RegExp('Pie, 2 slices'));
    expect(
      tester.getSemantics(description).value,
      contains('Recognition: 3.00 s'),
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(selected, 1);
    expect(
      tester.getSemantics(description).value,
      contains('Execution: 7.00 s'),
    );
    expect(tester.takeException(), isNull);
  });
  testWidgets(
    'A narrow histogram selects each actual rod and supports keyboard navigation',
    (tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final labels = List.generate(34, (i) => '$i');
      final plot = PlotData(
        labels: labels,
        series: [
          PlotSeries(
            'Time',
            List.filled(34, 12),
            List.generate(34, (_) => []),
            0,
          ),
        ],
        unit: 'results',
        grouping: 'Fixed · 1 s',
        bucketRanges: List.generate(34, (i) => '$i–${i + 1}'),
      );
      int? selected;
      final seen = <int>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, change) => ChartPlot(
                kind: ChartKind.histogram,
                data: plot,
                selected: selected,
                onPoint: (bar, point) {
                  seen.add(point);
                  change(() => selected = point);
                },
                onMiss: () => change(() => selected = null),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final rect = tester.getRect(find.byType(BarChart));
      final step = (rect.width - 34) / labels.length;
      for (var i = 0; i < labels.length; i++) {
        await tester.tapAt(
          Offset(rect.left + 34 + (i + .5) * step, rect.bottom - 30),
        );
        await tester.pumpAndSettle();
        expect(selected, i, reason: 'Bar $i');
      }
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pumpAndSettle();
      expect(selected, 32);
      expect(find.bySemanticsLabel(RegExp('.*34 groups.*')), findsWidgets);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(selected, isNull);
      expect(seen, hasLength(35));
    },
  );

  for (final kind in [ChartKind.line, ChartKind.histogram]) {
    testWidgets('${kind.name} pinches, pans and resets without losing taps', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);
      final pageScroll = ScrollController();
      addTearDown(pageScroll.dispose);
      final labels = [for (var index = 0; index < 48; index++) '$index'];
      int? selectedPoint;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              controller: pageScroll,
              child: Column(
                children: [
                  const SizedBox(height: 120),
                  ChartPlot(
                    kind: kind,
                    data: PlotData(
                      labels: labels,
                      series: [
                        PlotSeries(
                          'Time',
                          List.filled(labels.length, 3),
                          List.generate(labels.length, (_) => []),
                          0,
                        ),
                      ],
                      unit: 'results',
                      grouping: 'Auto',
                    ),
                    onPoint: (_, point) => selectedPoint = point,
                  ),
                  const SizedBox(height: 1100),
                ],
              ),
            ),
          ),
        ),
      );
      final line = kind == ChartKind.line;
      final chart = find.byType(line ? LineChart : BarChart);
      FlTransformationConfig configuration() => line
          ? tester.widget<LineChart>(chart).transformationConfig
          : tester.widget<BarChart>(chart).transformationConfig;
      final reset = find.byTooltip('Reset chart zoom');
      expect(configuration().panEnabled, isFalse);
      expect(reset, findsNothing);
      await tester.dragFrom(tester.getCenter(chart), const Offset(0, -83));
      await tester.pumpAndSettle();
      expect(pageScroll.offset, greaterThan(0));
      pageScroll.jumpTo(0);
      await tester.pumpAndSettle();

      final center = tester.getCenter(chart) - const Offset(0, 20);
      final first = await tester.startGesture(center - const Offset(32, 0));
      final second = await tester.startGesture(center + const Offset(32, 0));
      for (var index = 0; index < 8; index++) {
        await first.moveBy(const Offset(-9, 0));
        await second.moveBy(const Offset(9, 0));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await first.up();
      await second.up();
      await tester.pumpAndSettle();

      final transform = configuration().transformationController!;
      expect(transform.value.getMaxScaleOnAxis(), greaterThan(1.5));
      expect(configuration().panEnabled, isTrue);
      expect(pageScroll.offset, 0);
      expect(reset, findsOneWidget);

      final beforePan = transform.value.getTranslation().x;
      final swipe = await tester.startGesture(center);
      for (var index = 0; index < 8; index++) {
        await swipe.moveBy(const Offset(-10, 0));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await swipe.up();
      await tester.pumpAndSettle();
      expect(transform.value.getTranslation().x, lessThan(beforePan));
      expect(pageScroll.offset, 0);

      final bounds = tester.getRect(chart);
      final translation = transform.value.getTranslation().x;
      final plotWidth =
          (bounds.width - 34) * transform.value.getMaxScaleOnAxis();
      final sceneFraction =
          (center.dx - bounds.left - 34 - translation) / plotWidth;
      final groupCount = labels.length;
      final hit = (sceneFraction * (line ? groupCount - 1 : groupCount))
          .floor();
      final x =
          bounds.left +
          34 +
          translation +
          plotWidth * (line ? hit / (groupCount - 1) : (hit + .5) / groupCount);
      await tester.tapAt(Offset(x, center.dy));
      expect(selectedPoint, hit);

      final zoomBeforePageScroll = transform.value.getMaxScaleOnAxis();
      await tester.dragFrom(center, const Offset(0, -83));
      await tester.pumpAndSettle();
      expect(pageScroll.offset, greaterThan(0));
      expect(transform.value.getMaxScaleOnAxis(), zoomBeforePageScroll);
      pageScroll.jumpTo(0);
      await tester.pumpAndSettle();

      for (final key in [LogicalKeyboardKey.enter, LogicalKeyboardKey.space]) {
        final zoom = transform.value.clone();
        selectedPoint = null;
        Focus.of(
          tester.element(find.byIcon(Icons.zoom_out_map)),
        ).requestFocus();
        await tester.pumpAndSettle();
        await tester.sendKeyEvent(key);
        await tester.pumpAndSettle();
        expect(selectedPoint, isNull);
        expect(transform.value.getMaxScaleOnAxis(), 1);
        expect(reset, findsNothing);

        transform.value = zoom;
        await tester.pumpAndSettle();
        expect(reset, findsOneWidget);
      }

      await tester.tap(reset);
      await tester.pumpAndSettle();
      expect(transform.value.getMaxScaleOnAxis(), 1);
      expect(transform.value.getTranslation().x, 0);
      expect(reset, findsNothing);
      expect(configuration().panEnabled, isFalse);
      expect(tester.takeException(), isNull);
    });
  }
}
