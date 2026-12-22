import 'dart:convert';

import 'chart_config.dart';
import 'dashboard_storage_stub.dart'
    if (dart.library.js_interop) 'dashboard_storage_web.dart'
    as storage;

/// The catalog persists configuration only, in browser-local storage. No solve
/// records or database settings are written by the prototype.
class DashboardProfile {
  DashboardProfile({
    required this.charts,
    this.range = const PreviewRange.lastYear(),
    this.singleColumn = false,
  });
  factory DashboardProfile.defaults() =>
      DashboardProfile(charts: defaultCharts());

  final List<PreviewChart> charts;
  PreviewRange range;
  bool singleColumn;

  DashboardProfile copy() => DashboardProfile(
    charts: charts.map((chart) => chart.copy()).toList(),
    range: range,
    singleColumn: singleColumn,
  );

  Map<String, Object?> toJson() => {
    'charts': charts.map(_chartJson).toList(),
    'range': _rangeJson(range),
    'singleColumn': singleColumn,
  };
  factory DashboardProfile.fromJson(Map<String, dynamic> json) =>
      DashboardProfile(
        charts: (json['charts'] as List)
            .map((item) => _readChart((item as Map).cast<String, dynamic>()))
            .toList(),
        range: _readRange((json['range'] as Map).cast<String, dynamic>()),
        singleColumn: json['singleColumn'] == true,
      );
}

class DashboardPreferences {
  DashboardPreferences({
    DashboardProfile? shared,
    Map<String, DashboardProfile>? overrides,
  }) : shared = shared ?? DashboardProfile.defaults(),
       overrides = overrides ?? {};
  DashboardProfile shared;
  final Map<String, DashboardProfile> overrides;

  DashboardProfile profile(String session, {bool editShared = false}) =>
      editShared ? shared : overrides[session] ?? shared;
  void customize(String session) => overrides.putIfAbsent(session, shared.copy);
  void useShared(String session) => overrides.remove(session);
  void resetShared() => shared = DashboardProfile.defaults();

  String encode() => jsonEncode({
    'shared': shared.toJson(),
    'overrides': {
      for (final entry in overrides.entries) entry.key: entry.value.toJson(),
    },
  });
  factory DashboardPreferences.decode(String value) {
    final json = jsonDecode(value) as Map<String, dynamic>;
    return DashboardPreferences(
      shared: DashboardProfile.fromJson(
        (json['shared'] as Map).cast<String, dynamic>(),
      ),
      overrides: {
        for (final entry in (json['overrides'] as Map).entries)
          entry.key as String: DashboardProfile.fromJson(
            (entry.value as Map).cast<String, dynamic>(),
          ),
      },
    );
  }

  static DashboardPreferences load(String scope) {
    try {
      final saved = storage.readDashboard(
        'crubik.widgetbook.dashboard.v2.$scope',
      );
      return saved == null
          ? DashboardPreferences()
          : DashboardPreferences.decode(saved);
    } on Object {
      return DashboardPreferences();
    }
  }

  void save(String scope) {
    try {
      storage.writeDashboard('crubik.widgetbook.dashboard.v2.$scope', encode());
    } on Object {
      /* Storage may be unavailable in embedded testing contexts. */
    }
  }
}

Map<String, Object?> _boundJson(RangeBound bound) => {
  'kind': bound.kind.name,
  'date': bound.date?.toIso8601String(),
  'count': bound.count,
  'unit': bound.unit.name,
};
RangeBound _readBound(Map<String, dynamic> json) => RangeBound(
  RangeBoundKind.values.byName(json['kind'] as String),
  date: json['date'] == null ? null : DateTime.parse(json['date'] as String),
  count: json['count'] as int,
  unit: RelativeUnit.values.byName(json['unit'] as String),
);
Map<String, Object?> _rangeJson(PreviewRange range) => {
  'inheritsDashboard': range.inheritsDashboard,
  'from': _boundJson(range.from),
  'to': _boundJson(range.to),
};
PreviewRange _readRange(Map<String, dynamic> json) => PreviewRange(
  inheritsDashboard: json['inheritsDashboard'] == true,
  from: _readBound((json['from'] as Map).cast<String, dynamic>()),
  to: _readBound((json['to'] as Map).cast<String, dynamic>()),
);
Map<String, Object?> _filterJson(PreviewFilter filter) => {
  'field': filter.field,
  'operator': filter.operator,
  'value': filter.value,
  'allMembers': filter.allMembers,
};
List<PreviewFilter> _readFilters(List<dynamic> filters) => [
  for (final filter in filters)
    PreviewFilter(
      field: filter['field'] as String,
      operator: filter['operator'] as String,
      value: filter['value'] as String,
      allMembers: filter['allMembers'] == true,
    ),
];
Map<String, Object?> _seriesJson(PreviewSeries series) => {
  'measurement': series.measurement,
  'metric': series.metric.name,
  'source': series.source.name,
  'segment': series.segment,
  'component': series.component.name,
  'visible': series.visible,
  'matchAny': series.matchAny,
  'filters': series.filters.map(_filterJson).toList(),
};
PreviewSeries _readSeries(Map<String, dynamic> json) => PreviewSeries(
  measurement: json['measurement'] as int,
  metric: ChartMetric.values.byName(json['metric'] as String),
  source: ChartSource.values.byName(json['source'] as String),
  segment: json['segment'] as String,
  component: ChartComponent.values.byName(json['component'] as String),
  visible: json['visible'] == true,
  matchAny: json['matchAny'] == true,
  filters: _readFilters(json['filters'] as List),
);
Map<String, Object?> _chartJson(PreviewChart chart) => {
  'title': chart.title,
  'series': chart.series.map(_seriesJson).toList(),
  'range': _rangeJson(chart.range),
  'filters': chart.filters.map(_filterJson).toList(),
  'matchAny': chart.matchAny,
  'grouping': chart.grouping.name,
  'statistic': chart.statistic.name,
  'kind': chart.kind.name,
  'quickControl': chart.quickControl.name,
  'bucketWidth': chart.bucketWidth,
  'showDailySwitch': chart.showDailySwitch,
  'componentSwitch': chart.componentSwitch.name,
  'quickOptions': chart.quickOptions?.toList(),
};
PreviewChart _readChart(Map<String, dynamic> json) => PreviewChart(
  title: json['title'] as String,
  series: [
    for (final item in json['series'] as List)
      _readSeries((item as Map).cast<String, dynamic>()),
  ],
  range: _readRange((json['range'] as Map).cast<String, dynamic>()),
  filters: _readFilters(json['filters'] as List),
  matchAny: json['matchAny'] == true,
  grouping: ChartGrouping.values.byName(json['grouping'] as String),
  statistic: ChartStatistic.values.byName(json['statistic'] as String),
  kind: ChartKind.values.byName(json['kind'] as String),
  quickControl: QuickControl.values.byName(json['quickControl'] as String),
  bucketWidth: (json['bucketWidth'] as num?)?.toDouble(),
  showDailySwitch: json['showDailySwitch'] == true,
  componentSwitch: ChartComponent.values.byName(
    json['componentSwitch'] as String,
  ),
  quickOptions: (json['quickOptions'] as List?)?.cast<String>().toSet(),
);
