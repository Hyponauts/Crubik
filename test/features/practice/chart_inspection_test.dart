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
    'line scale fits all visible values without forcing a zero baseline',
    (tester) async {
      Future<LineChartData> render(List<double?> values) async {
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
      expect(find.text('22.00 s'), findsOneWidget);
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
      expect(find.text('23.00 s'), findsOneWidget);
      expect(find.text('22.00 s'), findsNothing);
      await tester.tapAt(bounds.topCenter + const Offset(0, 4));
      await tester.pumpAndSettle();
      expect(find.byType(ChartDetails), findsNothing);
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
