import '../../domain/solve_method.dart';

// Chart definitions contain preferences, not solve data or computed results.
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

enum RelativeUnit {
  days,
  weeks,
  months,
  years;

  String ago(int count) =>
      "${count == 1 ? name.substring(0, name.length - 1) : name} ago";
}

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
    RangeBoundKind.relative => '$count ${unit.ago(count)}',
    RangeBoundKind.recent => 'Last $count solves',
    _ => kind.label,
  };
}

class ChartRange {
  const ChartRange({
    this.from = const RangeBound.relative(12, RelativeUnit.months),
    this.to = const RangeBound.now(),
    this.inheritsDashboard = false,
  });
  const ChartRange.dashboard() : this(inheritsDashboard: true);
  const ChartRange.lastYear() : this();

  final RangeBound from;
  final RangeBound to;
  final bool inheritsDashboard;

  String get label => inheritsDashboard
      ? 'Dashboard period'
      : '${from.label} – ${to.label}${from.kind == RangeBoundKind.recent || from.kind == RangeBoundKind.solve || to.kind == RangeBoundKind.solve ? " · Partial days possible" : ""}';
}

String shortDate(DateTime date) =>
    '${date.day.toString().padLeft(2, '0')}.${date.month.toString().padLeft(2, '0')}';

enum QuickFilter {
  excludeDnf('Exclude DNF', 'Outcome', '≠', 'dnf'),
  telemetry('With telemetry', 'Telemetry', '=', 'true'),
  verifiedTime('With verified time', 'Verified time', '=', 'true'),
  noSkippedSteps('No skipped steps', 'Steps skipped', '=', '0'),
  excludeWorst('Exclude worst 5%', 'Result rank', '=', 'excludeWorst'),
  excludeBest('Exclude best 5%', 'Result rank', '=', 'excludeBest');

  bool get ranksResults => this == excludeWorst || this == excludeBest;

  const QuickFilter(this.label, this.field, this.operator, this.value);
  final String label;
  final String field;
  final String operator;
  final String value;

  ChartFilter rule() =>
      ChartFilter(field: field, operator: operator, value: value);
  bool matches(ChartFilter rule) =>
      rule.field == field && rule.operator == operator && rule.value == value;
}

class ChartFilter {
  ChartFilter({
    this.field = 'Solve time',
    this.operator = '<',
    this.value = '40',
    this.allMembers = false,
    this.children,
    this.any = false,
  });

  String field;
  String operator;
  String value;
  bool allMembers;
  final List<ChartFilter>? children;
  bool any;
  String get summary {
    if (children case final rules?) {
      final expression = rules
          .map((r) => r.summary)
          .join(any ? ' OR ' : ' AND ');
      return rules.length > 1 ? '($expression)' : expression;
    }
    final preset = QuickFilter.values
        .where((item) => item.matches(this))
        .firstOrNull;
    final unit = numericMetrics[field]?.unit;
    final suffix = operator.startsWith('Is ')
        ? ''
        : ' $value${unit == null ? '' : ' $unit'}';
    final phrase = preset?.label ?? '$field $operator$suffix';
    return allMembers ? 'Every member: $phrase' : phrase;
  }

  // These names also occur in saved dashboards. Keep the editor and evaluator
  // on the same vocabulary and reject unknown keys instead of counting skips.
  static const numericMetrics = {
    'Solve time': ChartMetric.time,
    'Inspection time': ChartMetric.time,
    'TPS': ChartMetric.tps,
    'Turns': ChartMetric.turns,
    'Regrips': ChartMetric.regrips,
    'Steps skipped': ChartMetric.skipped,
  };
  static const outcomes = ['completed', 'dnf', 'dns', 'unknown', 'unavailable'];
  static const categories = [
    'Outcome',
    'Telemetry',
    'Verified time',
    'Recorded method',
  ];
  static const comparisons = ['=', '≠'];
  static const numericComparisons = [
    '<',
    '≤',
    '=',
    '≠',
    '≥',
    '>',
    'Is available',
    'Is missing',
  ];
  static List<String> operatorsFor(String field) => isStepFlag(field)
      ? stepComparisons
      : isCategory(field)
      ? comparisons
      : numericComparisons;
  static const stepComparisons = [...comparisons, 'Is available', 'Is missing'];
  QuickFilter? get rankFilter => QuickFilter.values
      .where((preset) => preset.ranksResults && preset.matches(this))
      .firstOrNull;

  bool get valid {
    if (rankFilter != null) return children == null && !allMembers;
    if (children case final rules?) {
      return rules.isNotEmpty &&
          rules.every((rule) => rule.rankFilter == null && rule.valid);
    }
    if (!numericMetrics.containsKey(field) && !isCategory(field)) return false;
    if (!operatorsFor(field).contains(operator)) return false;
    if (operator.startsWith('Is ')) return true;
    if (isBoolean(field)) return value == 'true' || value == 'false';
    if (field == 'Outcome') return outcomes.contains(value);
    if (field == 'Recorded method') return value.isNotEmpty;
    return double.tryParse(value)?.isFinite == true;
  }

  static final _stepFlags = {
    'F2L skipped',
    for (final step in SolveStageKind.values) '${step.shortLabel} skipped',
  };

  static bool isStepFlag(String field) => _stepFlags.contains(field);
  static bool isBoolean(String field) =>
      field == 'Telemetry' || field == 'Verified time' || isStepFlag(field);
  static bool isCategory(String field) =>
      field == 'Outcome' || field == 'Recorded method' || isBoolean(field);

  ChartFilter copy() => ChartFilter(
    field: field,
    operator: operator,
    value: value,
    allMembers: allMembers,
    children: children?.map((rule) => rule.copy()).toList(),
    any: any,
  );
}

class ChartSeries {
  ChartSeries({
    this.customName = '',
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
  String customName;
  String get displayName =>
      customName.trim().isEmpty ? filterLabel : customName.trim();
  ChartSource source;
  String segment;
  ChartComponent component;
  bool visible;
  List<ChartFilter> filters;
  bool matchAny;

  String get filterLabel {
    final parts = <String>[
      if (segment != 'Entire solve') segment,
      if (component != ChartComponent.full) component.label,
      if (metric != ChartMetric.time) metric.label,
      source.label,
    ];
    return parts.join(' · ');
  }

  String get label => filters.isEmpty ? filterLabel : '$filterLabel · filtered';

  ChartSeries copy() => ChartSeries(
    customName: customName,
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

class ChartDefinition {
  ChartDefinition({
    required this.title,
    required this.series,
    this.range = const ChartRange.dashboard(),
    this.filters = const [],
    this.matchAny = false,
    this.grouping = ChartGrouping.attempt,
    this.statistic = ChartStatistic.observed,
    this.kind = ChartKind.line,
    this.quickControl = QuickControl.none,
    this.bucketWidth,
    this.showDailySwitch = false,
    this.quickOptions,
  });

  String title;
  List<ChartSeries> series;
  ChartRange range;
  List<ChartFilter> filters;
  bool matchAny;
  ChartGrouping grouping;
  ChartStatistic statistic;
  ChartKind kind;
  QuickControl quickControl;
  double? bucketWidth;
  bool showDailySwitch;
  ChartComponent get componentSwitch => series.first.component;
  Set<String>? quickOptions;

  bool get supportsDailySwitch =>
      kind == ChartKind.line &&
      (grouping == ChartGrouping.attempt ||
          grouping == ChartGrouping.day ||
          (quickControl == QuickControl.grouping &&
              quickValuesForCalendar.contains(grouping)));

  static const quickValuesForCalendar = [
    ChartGrouping.auto,
    ChartGrouping.day,
    ChartGrouping.week,
    ChartGrouping.month,
  ];

  bool get hasSingles =>
      series.any((spec) => spec.source == ChartSource.single);

  void setGrouping(ChartGrouping value) {
    grouping = value;
    if (!statistics.contains(statistic)) statistic = statistics.first;
  }

  void restoreSeriesIfHidden() {
    if (quickControl != QuickControl.compare &&
        !series.any((spec) => spec.visible)) {
      for (final spec in series) {
        spec.visible = true;
      }
    }
  }

  bool get isValidConfiguration {
    final width = bucketWidth;
    return series.isNotEmpty &&
        validFilters &&
        title.trim().isNotEmpty &&
        compatibilityIssue == null &&
        statistics.contains(statistic) &&
        (!showDailySwitch || supportsDailySwitch) &&
        (width == null || (width.isFinite && width >= 0.000001));
  }

  int colorIndexFor(int index) {
    if (series.every((item) => item.measurement == series.first.measurement) &&
        series.map((item) => item.source).toSet().length == series.length &&
        series.length > 1) {
      return series[index].source.index;
    }

    // Reserve the execution and recognition palette slots before assigning
    // comparison colours, even when a series is temporarily hidden.
    final reserved = <int, int>{};
    for (final component in [
      ChartComponent.execution,
      ChartComponent.recognition,
    ]) {
      final matches = series.indexed.where(
        (entry) => entry.$2.component == component,
      );
      if (matches.length == 1) {
        reserved[matches.single.$1] = component == ChartComponent.execution
            ? 1
            : 2;
      }
    }
    if (reserved.containsKey(index)) return reserved[index]!;
    var next = 0;
    for (var i = 0; i < index; i++) {
      if (!reserved.containsKey(i)) next++;
    }
    for (final slot in reserved.values.toList()..sort()) {
      if (next >= slot) next++;
    }
    return next;
  }

  String seriesName(int index) {
    final item = series[index];
    final name = item.displayName;
    if (series.where((entry) => entry.displayName == name).length == 1) {
      return name;
    }
    final ordinal =
        series.take(index).where((entry) => entry.displayName == name).length +
        1;
    return '#$ordinal · $name';
  }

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
    bool overlap(ChartSeries a, ChartSeries b) {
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

  List<ChartStatistic> get statistics => switch (grouping) {
    ChartGrouping.attempt => [ChartStatistic.observed],
    ChartGrouping.buckets => [ChartStatistic.count],
    _ when series.every((item) => item.metric == ChartMetric.attempts) => [
      ChartStatistic.count,
      ChartStatistic.perDay,
    ],
    _ when !hasSingles => [ChartStatistic.last],
    _ => [
      ChartStatistic.mean,
      if (series
          .where((item) => item.source == ChartSource.single)
          .every((item) => item.metric != ChartMetric.tps))
        ChartStatistic.sum,
    ],
  };

  String get calendarSummary => statisticTitle(statistic);

  String statisticTitle(ChartStatistic value) {
    if (!series.any((item) => item.source != ChartSource.single) ||
        !hasSingles ||
        (value != ChartStatistic.mean && value != ChartStatistic.sum)) {
      return value.label;
    }
    return '${value.label} (Single) · ${ChartStatistic.last.label}';
  }

  bool get validFilters {
    bool validScope(List<ChartFilter> rules, bool any) =>
        rules.every((rule) => rule.valid) &&
        (!any || rules.every((rule) => rule.rankFilter == null));
    return validScope(filters, matchAny) &&
        series.every((spec) => validScope(spec.filters, spec.matchAny));
  }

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
        if ((copy().._applyQuickValue(value)).isValidConfiguration) value,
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
      if (showDailySwitch && supportsDailySwitch) ChartGrouping.attempt,
      ...quickValuesForCalendar,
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
    if (!candidate.isValidConfiguration) return;
    _applyQuickValue(value);
  }

  void _applyQuickValue(String value) {
    switch (quickControl) {
      case QuickControl.component:
        final selected = ChartComponent.values.firstWhere(
          (item) => item.label == value,
        );
        for (final item in series) {
          item.component = selected;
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
        setGrouping(
          ChartGrouping.values.firstWhere((item) => item.label == value),
        );
      default:
        break;
    }
    if (!statistics.contains(statistic)) statistic = statistics.first;
  }

  ChartDefinition copy() => ChartDefinition(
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
    quickOptions: quickOptions == null ? null : Set.of(quickOptions!),
  );
}

ChartDefinition trendChart(ChartMetric metric) => ChartDefinition(
  title: metric == ChartMetric.time ? 'Solve Time' : metric.label,
  filters: [QuickFilter.verifiedTime.rule()],
  series: [
    for (final source in ChartSource.values)
      ChartSeries(
        metric: metric,
        source: source,
        visible: source != ChartSource.ao5,
      ),
  ],
  quickControl: QuickControl.compare,
  showDailySwitch: true,
);

List<ChartDefinition> defaultCharts() => [
  trendChart(ChartMetric.time),
  ChartDefinition(
    title: 'Adaptive Solve Time Buckets',
    filters: [QuickFilter.verifiedTime.rule(), QuickFilter.excludeDnf.rule()],
    series: [ChartSeries()],
    grouping: ChartGrouping.buckets,
    statistic: ChartStatistic.count,
    kind: ChartKind.histogram,
  ),
  ChartDefinition(
    title: 'Practice Volume',
    range: const ChartRange.dashboard(),
    series: [ChartSeries(metric: ChartMetric.attempts)],
    grouping: ChartGrouping.week,
    statistic: ChartStatistic.perDay,
    kind: ChartKind.columns,
  ),
  trendChart(ChartMetric.tps),
  ChartDefinition(
    title: 'Step Time',
    filters: [
      QuickFilter.excludeDnf.rule(),
      QuickFilter.telemetry.rule(),
      QuickFilter.verifiedTime.rule(),
    ],
    series: [ChartSeries(segment: 'Method breakdown')],
    grouping: ChartGrouping.auto,
    statistic: ChartStatistic.mean,
    kind: ChartKind.stacked,
    quickControl: QuickControl.component,
  ),
  ChartDefinition(
    title: 'Recognition & Execution',
    filters: [
      QuickFilter.excludeDnf.rule(),
      QuickFilter.telemetry.rule(),
      QuickFilter.verifiedTime.rule(),
    ],
    series: [
      ChartSeries(component: ChartComponent.recognition),
      ChartSeries(measurement: 1, component: ChartComponent.execution),
    ],
    grouping: ChartGrouping.auto,
    statistic: ChartStatistic.mean,
    kind: ChartKind.stacked,
  ),
];
