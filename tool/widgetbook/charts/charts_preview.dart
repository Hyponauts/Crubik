import 'package:crubik/features/practice/application/charts/chart_config.dart';
import 'package:crubik/features/practice/application/charts/dashboard_settings.dart';

import 'dashboard_storage_stub.dart'
    if (dart.library.js_interop) 'dashboard_storage_web.dart'
    as storage;

enum ChartsStory {
  dashboard,
  explore,
  filtered,
  buckets,
  history,
  noTelemetry,
  empty,
}

class WidgetbookDashboardStore implements DashboardSettingsStore {
  WidgetbookDashboardStore(ChartsStory story)
    : _key =
          'crubik.widgetbook.dashboard.v2.${story == ChartsStory.history ? 'dashboard' : story.name}';

  final String _key;

  @override
  Future<String?> load() async => storage.readDashboard(_key);

  @override
  Future<void> save(String value) async => storage.writeDashboard(_key, value);
}

ChartDefinition comparisonChart() => ChartDefinition(
  title: 'F2L recognition',
  series: [
    ChartSeries(
      segment: 'All F2L pairs',
      component: ChartComponent.recognition,
    ),
    ChartSeries(
      measurement: 1,
      segment: 'All F2L pairs',
      component: ChartComponent.recognition,
      filters: [
        ChartFilter(),
        ChartFilter(field: 'Steps skipped', operator: '=', value: '0'),
      ],
    ),
  ],
  grouping: ChartGrouping.week,
  statistic: ChartStatistic.mean,
  quickControl: QuickControl.compare,
);
