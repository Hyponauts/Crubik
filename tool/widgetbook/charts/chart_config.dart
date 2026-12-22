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

  bool get additiveByStep => this == time || this == turns || this == regrips;

  bool supports(String segment, ChartComponent component) {
    if (component != ChartComponent.full && this != time) return false;
    if (segment == 'Inspection') {
      return this == time && component == ChartComponent.full;
    }
    if (this == skipped || this == attempts) return segment == 'Entire solve';
    return true;
  }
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

enum RangeBoundKind {
  first('First solve'),
  now('Now'),
  date('Date'),
  solve('Solve number'),
  relative('Time ago'),
  recent('Last N solves');

  const RangeBoundKind(this.label);
  final String label;
}

enum RelativeUnit { days, weeks, months, years }

class RangeBound {
  const RangeBound(
    this.kind, {
    this.date,
    this.count = 1,
    this.unit = RelativeUnit.days,
  });
  const RangeBound.now() : this(RangeBoundKind.now);
  const RangeBound.first() : this(RangeBoundKind.first);
  const RangeBound.relative(int count, RelativeUnit unit)
    : this(RangeBoundKind.relative, count: count, unit: unit);

  final RangeBoundKind kind;
  final DateTime? date;
  final int count;
  final RelativeUnit unit;

  String get label => switch (kind) {
    RangeBoundKind.date =>
      date == null ? 'Select date' : '${shortDate(date!)}.${date!.year}',
    RangeBoundKind.solve => 'Solve #$count',
    RangeBoundKind.relative =>
      '$count ${count == 1 ? unit.name.substring(0, unit.name.length - 1) : unit.name} ago',
    RangeBoundKind.recent => 'Last $count solves',
    _ => kind.label,
  };
}

class PreviewRange {
  const PreviewRange({
    this.from = const RangeBound.relative(12, RelativeUnit.months),
    this.to = const RangeBound.now(),
    this.inheritsDashboard = false,
  });
  const PreviewRange.dashboard() : this(inheritsDashboard: true);
  const PreviewRange.lastYear() : this();

  final RangeBound from;
  final RangeBound to;
  final bool inheritsDashboard;

  String get label =>
      inheritsDashboard ? 'Dashboard period' : '${from.label} – ${to.label}';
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
    this.measurement = 0,
    this.metric = ChartMetric.time,
    this.source = ChartSource.single,
    this.segment = 'Entire solve',
    this.component = ChartComponent.full,
    this.visible = true,
    this.filters = const [],
    this.matchAny = false,
  });

  ChartMetric metric;
  int measurement;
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
    measurement: measurement,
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
    this.range = const PreviewRange.dashboard(),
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

  // A stack represents non-overlapping parts of the same measurement; rates,
  // overlapping rolling windows and whole-solve counters are not additive.
  bool get canStack {
    if (series.isEmpty ||
        !compatibleUnits ||
        series.any(
          (item) =>
              !item.metric.additiveByStep || item.source != series.first.source,
        )) {
      return false;
    }
    if (series.length == 1) return series.single.segment == 'Method breakdown';
    if (series.any((item) => item.segment == 'Method breakdown')) return false;
    bool overlap(PreviewSeries a, PreviewSeries b) {
      final segmentsOverlap =
          a.segment == b.segment ||
          (a.segment == 'Entire solve' && b.segment != 'Inspection') ||
          (b.segment == 'Entire solve' && a.segment != 'Inspection') ||
          (a.segment == 'All F2L pairs' && b.segment.startsWith('F2L ')) ||
          (b.segment == 'All F2L pairs' && a.segment.startsWith('F2L '));
      final componentsOverlap =
          a.component == b.component ||
          a.component == ChartComponent.full ||
          b.component == ChartComponent.full;
      return segmentsOverlap && componentsOverlap;
    }

    for (var i = 0; i < series.length; i++) {
      for (var j = i + 1; j < series.length; j++) {
        if (overlap(series[i], series[j])) return false;
      }
    }
    return true;
  }

  List<ChartKind> get availableKinds => grouping == ChartGrouping.buckets
      ? [ChartKind.histogram]
      : [
          ChartKind.line,
          ChartKind.columns,
          if (canStack) ...[ChartKind.stacked, ChartKind.pie],
        ];

  String? get compatibilityIssue {
    if (!compatibleUnits) return 'Series must share compatible units.';
    if (series.any(
      (item) => !item.metric.supports(item.segment, item.component),
    )) {
      return 'Choose a compatible metric, segment and component.';
    }
    if (!availableKinds.contains(kind)) {
      return 'Stacked columns and pie charts require non-overlapping additive parts (time, turns or regrips).';
    }
    return null;
  }

  List<String> quickValues(List<String> segments) {
    final candidates = _quickCandidates(segments);
    return [
      for (final value in candidates)
        if ((copy().._applyQuickValue(value)).compatibilityIssue == null) value,
    ];
  }

  List<String> _quickCandidates(
    List<String> segments,
  ) => switch (quickControl) {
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
    final candidate = copy().._applyQuickValue(value);
    if (candidate.compatibilityIssue != null) return;
    _applyQuickValue(value);
  }

  void _applyQuickValue(String value) {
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
        }
      case QuickControl.segment:
        for (final item in series) {
          item.segment = value;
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
    range: const PreviewRange.dashboard(),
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
      PreviewSeries(measurement: 1, component: ChartComponent.execution),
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
      measurement: 1,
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
