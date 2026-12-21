// In-memory configuration for the design prototype, not a persistence format.
enum ChartSource {
  single('Single'),
  ao5('Ao5'),
  ao12('Ao12'),
  ao100('Ao100');

  const ChartSource(this.label);
  final String label;
}

enum ChartMetric {
  time('Time', 's'),
  tps('TPS', 'turns/s'),
  turns('Turns', 'turns'),
  regrips('Regrips', 'regrips'),
  skipped('Steps skipped', 'steps'),
  attempts('Attempt count', 'attempts');

  const ChartMetric(this.label, this.unit);
  final String label;
  final String unit;
}

enum ChartComponent {
  full('Full'),
  recognition('Recognition'),
  execution('Execution');

  const ChartComponent(this.label);
  final String label;
}

enum ChartGrouping {
  attempt('Attempt'),
  auto('Auto (Day/Week)'),
  day('Day'),
  week('Week'),
  month('Month'),
  period('Entire period'),
  buckets('Value buckets');

  const ChartGrouping(this.label);
  final String label;
}

enum ChartStatistic {
  observed('Observed value'),
  mean('Mean'),
  sum('Sum'),
  last('Last ending Ao'),
  count('Count'),
  perDay('Attempts per calendar day');

  const ChartStatistic(this.label);
  final String label;
}

enum ChartKind {
  line('Line'),
  columns('Columns'),
  stacked('Stacked columns'),
  pie('Pie'),
  histogram('Histogram');

  const ChartKind(this.label);
  final String label;
}

enum QuickControl {
  none('None'),
  compare('Compare series'),
  component('Switch component'),
  grouping('Switch grouping'),
  source('Switch source'),
  metric('Switch metric'),
  segment('Switch segment');

  const QuickControl(this.label);
  final String label;
}

enum RangeKind {
  dashboard('Dashboard period'),
  all('All time'),
  year('Last 12 months'),
  days('Last N days'),
  weeks('Last N weeks'),
  months('Last N months'),
  attempts('Last N attempts'),
  dates('Date range');

  const RangeKind(this.label);
  final String label;
}

class PreviewRange {
  const PreviewRange(this.kind, {this.count = 30, this.start, this.end});

  final RangeKind kind;
  final int count;
  final DateTime? start;
  final DateTime? end;

  String get label => switch (kind) {
    RangeKind.days => 'Last $count days',
    RangeKind.weeks => 'Last $count weeks',
    RangeKind.months => 'Last $count months',
    RangeKind.attempts => 'Last $count attempts',
    RangeKind.dates =>
      start == null || end == null
          ? 'Date range'
          : '${shortDate(start!)} – ${shortDate(end!)}',
    _ => kind.label,
  };
}

String shortDate(DateTime date) =>
    '${date.day.toString().padLeft(2, '0')}.${date.month.toString().padLeft(2, '0')}';

class PreviewFilter {
  PreviewFilter({
    this.field = 'Solve time',
    this.operator = '<',
    this.value = '40',
    this.allMembers = false,
  });

  String field;
  String operator;
  String value;
  bool allMembers;

  PreviewFilter copy() => PreviewFilter(
    field: field,
    operator: operator,
    value: value,
    allMembers: allMembers,
  );
}

class PreviewSeries {
  PreviewSeries({
    this.metric = ChartMetric.time,
    this.source = ChartSource.single,
    this.segment = 'Entire solve',
    this.component = ChartComponent.full,
    this.visible = true,
    this.filters = const [],
    this.matchAny = false,
  });

  ChartMetric metric;
  ChartSource source;
  String segment;
  ChartComponent component;
  bool visible;
  List<PreviewFilter> filters;
  bool matchAny;

  String get label {
    final parts = <String>[
      if (segment != 'Entire solve') segment,
      if (component != ChartComponent.full) component.label,
      if (metric != ChartMetric.time) metric.label,
      source.label,
    ];
    if (filters.isNotEmpty) parts.add('filtered');
    return parts.join(' · ');
  }

  PreviewSeries copy() => PreviewSeries(
    metric: metric,
    source: source,
    segment: segment,
    component: component,
    visible: visible,
    filters: filters.map((filter) => filter.copy()).toList(),
    matchAny: matchAny,
  );
}

class PreviewChart {
  PreviewChart({
    required this.title,
    required this.series,
    this.range = const PreviewRange(RangeKind.dashboard),
    this.filters = const [],
    this.matchAny = false,
    this.grouping = ChartGrouping.attempt,
    this.statistic = ChartStatistic.observed,
    this.kind = ChartKind.line,
    this.quickControl = QuickControl.none,
    this.bucketWidth,
    this.showDailySwitch = false,
    this.componentSwitch = ChartComponent.full,
    this.quickOptions,
  });

  String title;
  List<PreviewSeries> series;
  PreviewRange range;
  List<PreviewFilter> filters;
  bool matchAny;
  ChartGrouping grouping;
  ChartStatistic statistic;
  ChartKind kind;
  QuickControl quickControl;
  double? bucketWidth;
  bool showDailySwitch;
  ChartComponent componentSwitch;
  Set<String>? quickOptions;

  bool get compatibleUnits =>
      series.map((item) => item.metric.unit).toSet().length == 1;

  List<String> quickValues(List<String> segments) => switch (quickControl) {
    QuickControl.component =>
      series.every(
            (item) =>
                item.metric == ChartMetric.time && item.segment != 'Inspection',
          )
          ? ChartComponent.values.map((value) => value.label).toList()
          : ['Full'],
    QuickControl.source =>
      series.any((item) => item.metric == ChartMetric.attempts)
          ? ['Single']
          : ChartSource.values.map((value) => value.label).toList(),
    QuickControl.metric =>
      ChartMetric.values
          .where((value) => value != ChartMetric.attempts)
          .map((value) => value.label)
          .toList(),
    QuickControl.segment =>
      series.any(
            (item) => [
              ChartMetric.attempts,
              ChartMetric.skipped,
            ].contains(item.metric),
          )
          ? ['Entire solve']
          : segments
                .where(
                  (segment) =>
                      segment != 'Inspection' ||
                      series.every((item) => item.metric == ChartMetric.time),
                )
                .toList(),
    QuickControl.grouping => [
      ChartGrouping.auto,
      ChartGrouping.day,
      ChartGrouping.week,
      ChartGrouping.month,
    ].map((value) => value.label).toList(),
    _ => [],
  };

  String get currentQuickValue => switch (quickControl) {
    QuickControl.component => series.first.component.label,
    QuickControl.source => series.first.source.label,
    QuickControl.metric => series.first.metric.label,
    QuickControl.segment => series.first.segment,
    QuickControl.grouping => grouping.label,
    _ => '',
  };

  void selectQuickValue(String value) {
    switch (quickControl) {
      case QuickControl.component:
        componentSwitch = ChartComponent.values.firstWhere(
          (item) => item.label == value,
        );
        for (final item in series) {
          item.component = componentSwitch;
        }
      case QuickControl.source:
        for (final item in series) {
          item.source = ChartSource.values.firstWhere(
            (source) => source.label == value,
          );
        }
      case QuickControl.metric:
        for (final item in series) {
          item.metric = ChartMetric.values.firstWhere(
            (metric) => metric.label == value,
          );
          if (item.metric != ChartMetric.time) {
            item.component = ChartComponent.full;
            if (item.segment == 'Inspection') item.segment = 'Entire solve';
          }
          if (item.metric == ChartMetric.skipped) item.segment = 'Entire solve';
        }
      case QuickControl.segment:
        for (final item in series) {
          item.segment = value;
          if (value == 'Inspection') item.component = ChartComponent.full;
        }
      case QuickControl.grouping:
        grouping = ChartGrouping.values.firstWhere(
          (item) => item.label == value,
        );
        statistic = ChartStatistic.mean;
      default:
        break;
    }
  }

  PreviewChart copy() => PreviewChart(
    title: title,
    series: series.map((item) => item.copy()).toList(),
    range: range,
    filters: filters.map((filter) => filter.copy()).toList(),
    matchAny: matchAny,
    grouping: grouping,
    statistic: statistic,
    kind: kind,
    quickControl: quickControl,
    bucketWidth: bucketWidth,
    showDailySwitch: showDailySwitch,
    componentSwitch: componentSwitch,
    quickOptions: quickOptions == null ? null : Set.of(quickOptions!),
  );
}

PreviewChart trendChart(ChartMetric metric) => PreviewChart(
  title: metric == ChartMetric.time ? 'Solve Time' : metric.label,
  series: [
    for (final source in ChartSource.values)
      PreviewSeries(
        metric: metric,
        source: source,
        visible: source != ChartSource.ao5,
      ),
  ],
  quickControl: QuickControl.compare,
  showDailySwitch: true,
);

List<PreviewChart> defaultCharts() => [
  trendChart(ChartMetric.time),
  PreviewChart(
    title: 'Adaptive Solve Time Buckets',
    series: [PreviewSeries()],
    grouping: ChartGrouping.buckets,
    statistic: ChartStatistic.count,
    kind: ChartKind.histogram,
  ),
  PreviewChart(
    title: 'Practice Volume',
    series: [PreviewSeries(metric: ChartMetric.attempts)],
    grouping: ChartGrouping.week,
    statistic: ChartStatistic.perDay,
    kind: ChartKind.columns,
  ),
  trendChart(ChartMetric.tps),
  PreviewChart(
    title: 'Step Time',
    series: [PreviewSeries(segment: 'Method breakdown')],
    grouping: ChartGrouping.auto,
    statistic: ChartStatistic.mean,
    kind: ChartKind.stacked,
    quickControl: QuickControl.component,
  ),
  PreviewChart(
    title: 'Recognition & Execution',
    series: [
      PreviewSeries(component: ChartComponent.recognition),
      PreviewSeries(component: ChartComponent.execution),
    ],
    grouping: ChartGrouping.auto,
    statistic: ChartStatistic.mean,
    kind: ChartKind.stacked,
  ),
];

PreviewChart comparisonChart() => PreviewChart(
  title: 'F2L recognition',
  series: [
    PreviewSeries(
      segment: 'All F2L pairs',
      component: ChartComponent.recognition,
    ),
    PreviewSeries(
      segment: 'All F2L pairs',
      component: ChartComponent.recognition,
      filters: [
        PreviewFilter(),
        PreviewFilter(field: 'Steps skipped', operator: '=', value: '0'),
      ],
    ),
  ],
  grouping: ChartGrouping.week,
  statistic: ChartStatistic.mean,
  quickControl: QuickControl.compare,
);
