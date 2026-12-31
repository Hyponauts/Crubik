import 'package:crubik/core/theme/app_theme.dart';
import 'package:crubik/features/practice/application/charts/chart_config.dart';
import 'package:crubik/features/practice/application/charts/chart_data.dart';
import 'package:crubik/features/practice/domain/solve_record.dart';
import 'package:crubik/features/practice/presentation/charts/chart_plot.dart';
import 'package:crubik/features/practice/presentation/charts/chart_widgets.dart';
import 'package:crubik/features/practice/presentation/widgets/chart_inspector.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/practice_controller_factory.dart';

void main() {
  testWidgets(
    'details start at the top after dashboard scrolling without animating the text',
    (tester) async {
      final dashboard = ScrollController();
      addTearDown(dashboard.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ListView(
              key: const PageStorageKey('dashboard'),
              controller: dashboard,
              children: [
                const SizedBox(height: 650),
                ChartInspector(
                  builder: (show, hide, selected) => SizedBox(
                    height: 180,
                    child: TextButton(
                      onPressed: () => show(
                        0,
                        ChartDetails(
                          title: 'Steps',
                          rows: [
                            for (var i = 1; i <= 24; i++)
                              ChartReading(label: 'Step $i', value: '$i s'),
                          ],
                        ),
                      ),
                      child: const Text('Column'),
                    ),
                  ),
                ),
                const SizedBox(height: 640),
              ],
            ),
          ),
        ),
      );
      dashboard.jumpTo(500);
      await tester.pumpAndSettle();
      final close = find.byTooltip('Close chart details');
      for (var i = 0; i < 2; i++) {
        await tester.tap(find.text('Column'));
        await tester.pump();
        final row = find.text('Step 1');
        final initial = tester.getTopLeft(row);
        expect(initial.dy, greaterThan(tester.getBottomLeft(close).dy));
        await tester.pump(const Duration(milliseconds: 90));
        expect(tester.getTopLeft(row), initial);
        await tester.drag(row, const Offset(0, -153));
        await tester.pumpAndSettle();
        await tester.tap(close);
        await tester.pumpAndSettle();
        expect(dashboard.offset, 500);
      }
    },
  );

  testWidgets('pie shows values and percentages for visible non-zero slices', (
    tester,
  ) async {
    int? chosen;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 280,
            height: 210,
            child: BreakdownPie(
              values: const [1.25, 0, 3.75],
              colors: chartPalette,
              onSelect: (index) => chosen = index,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('1.25 (25%)'), findsOneWidget);
    expect(find.text('3.75 (75%)'), findsOneWidget);
    expect(find.text('0 (0%)'), findsNothing);
    await tester.tap(find.text('3.75 (75%)'));
    expect(chosen, 2);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'line scale fits all visible values without forcing a zero baseline',
    (tester) async {
      Future<LineChartData> render(
        List<double?> values, {
        int? selected,
      }) async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: ChartPlot(
                data: PlotData(
                  labels: ['1', '2', '3'],
                  series: [
                    PlotSeries('Single', values, [[], [], []], 0),
                    PlotSeries('Ao5', [null, 34, 45], [[], [], []], 1),
                  ],
                  unit: 's',
                  grouping: 'Attempt',
                ),
                selected: selected,
                kind: ChartKind.line,
              ),
            ),
          ),
        );
        return tester.widget<LineChart>(find.byType(LineChart)).data;
      }

      final times = await render([27, null, 39]);
      expect(times.minY, inInclusiveRange(20, 27));
      expect(times.maxY, inInclusiveRange(45, 55));
      final selected = await render([27, null, 39], selected: 2);
      for (final line in selected.lineBarsData) {
        expect(line.showingIndicators, [2]);
      }
      final missing = await render([27, null, 39], selected: 1);
      expect(missing.lineBarsData.first.showingIndicators, isEmpty);
      expect(missing.lineBarsData.last.showingIndicators, [1]);
      final outlier = await render([0, 100, null]);
      expect(outlier.minY, 0);
      expect(outlier.maxY, greaterThanOrEqualTo(100));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'a tap anywhere on a stack shows all parts and deduplicated results',
    (tester) async {
      final repository = MemorySolveHistoryRepository();
      final start = DateTime(2026, 12, 1);
      for (final index in [0, 1]) {
        await repository.add(
          SolveRecord(
            id: 's-$index',
            scramble: 'F',
            elapsed: Duration(seconds: 20 + index),
            inspectionElapsed: const Duration(seconds: 2),
            moveCount: 30,
            createdAt: start.add(Duration(minutes: index)),
          ),
        );
      }
      final practice = createTestPracticeController(repository: repository);
      addTearDown(practice.dispose);
      await practice.initialize();
      final chart = ChartDefinition(
        title: 'Steps',
        kind: ChartKind.stacked,
        series: [
          ChartSeries(),
          ChartSeries(segment: 'Inspection', measurement: 1),
        ],
      );
      ChartResult? opened;
      await tester.pumpWidget(
        MaterialApp(
          theme: CrubikTheme.dark,
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 340,
                child: ChartPanel(
                  chart: chart,
                  data: ChartData(practice, now: start),
                  range: const ChartRange.lastYear(),
                  onChanged: () {},
                  onOpenResult: (result) => opened = result,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Tap for details'), findsNothing);
      final bounds = tester.getRect(find.byType(BarChart));
      final x = (bounds.width - 34) / 4;
      final first = bounds.topLeft + Offset(34 + x, 120);
      final second = first + Offset(2 * x, 0);
      await tester.tapAt(first);
      await tester.pumpAndSettle();
      List<BarChartRodData> rods() => tester
          .widget<BarChart>(find.byType(BarChart))
          .data
          .barGroups
          .map((group) => group.barRods.first)
          .toList();
      expect(rods().first.borderSide.width, greaterThan(0));
      expect(rods().last.rodStackItems.first.color!.a, lessThan(1));
      expect(find.text('22.00 s'), findsOneWidget);
      expect(find.text('90.9%'), findsOneWidget);
      expect(find.text('9.1%'), findsOneWidget);
      expect(tester.getSize(find.byType(PieChart)).width, greaterThan(120));
      final pie = tester.widget<PieChart>(find.byType(PieChart));
      expect(pie.data.sections.map((slice) => slice.value), [20, 2]);
      expect(pie.data.sections.map((slice) => slice.color), [
        plotColor(0),
        plotColor(1),
      ]);
      expect(find.text('20.00 s'), findsOneWidget);
      expect(find.text('2.00 s'), findsOneWidget);
      expect(find.text('1 contributing result'), findsOneWidget);
      await tester.pump(const Duration(seconds: 6));
      expect(find.byType(ChartDetails), findsOneWidget);
      final panel = tester.element(find.byType(ChartDetails));
      final repeat = await tester.startGesture(first);
      await tester.pump();
      expect(find.byType(ChartDetails), findsOneWidget);
      await repeat.up();
      await tester.pumpAndSettle();
      expect(tester.element(find.byType(ChartDetails)), same(panel));
      await tester.tapAt(second);
      await tester.pumpAndSettle();
      expect(rods().last.borderSide.width, greaterThan(0));
      expect(rods().first.borderSide.width, 0);
      expect(find.text('23.00 s'), findsOneWidget);
      expect(find.text('22.00 s'), findsNothing);
      await tester.tapAt(bounds.topCenter + const Offset(0, 4));
      await tester.pumpAndSettle();
      expect(find.byType(ChartDetails), findsNothing);
      expect(rods().last.borderSide.width, 0);
      expect(rods().first.rodStackItems.first.color!.a, 1);
      await tester.tapAt(first);
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('contributing'));
      await tester.pumpAndSettle();
      await tester.tapAt(first);
      await tester.pumpAndSettle();
      expect(find.text('Single #1'), findsOneWidget);
      await tester.ensureVisible(find.text('Single #1'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Single #1'));
      await tester.pumpAndSettle();
      expect(opened?.anchor.id, 's-0');
      expect(find.byType(ChartDetails), findsNothing);
    },
  );
}
