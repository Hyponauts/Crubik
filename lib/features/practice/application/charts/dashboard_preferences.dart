import 'dart:convert';

import 'chart_config.dart';

/// One shared or session-specific dashboard, without derived data.
class DashboardProfile {
  DashboardProfile({
    required this.charts,
    this.range = const ChartRange.lastYear(),
    this.singleColumn = false,
  });
  factory DashboardProfile.defaults() =>
      DashboardProfile(charts: defaultCharts());

  final List<ChartDefinition> charts;
  ChartRange range;
  bool singleColumn;

  bool hasSameSettings(DashboardProfile other) =>
      jsonEncode(toJson()) == jsonEncode(other.toJson());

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
  factory DashboardProfile.fromJson(Map<String, dynamic> json) {
    final profile = DashboardProfile(
      charts: (json['charts'] as List)
          .map((item) => _readChart((item as Map).cast<String, dynamic>()))
          .toList(),
      range: _readRange((json['range'] as Map).cast<String, dynamic>()),
      singleColumn: json['singleColumn'] == true,
    );
    for (final chart in profile.charts) {
      // A stale trend switch could change a histogram's axis on the dashboard.
      if (chart.kind == ChartKind.histogram && chart.showDailySwitch) {
        chart.grouping = ChartGrouping.buckets;
      }
      if (chart.quickControl == QuickControl.grouping &&
          (chart.quickOptions?.remove('Auto (Day/Week)') ?? false)) {
        chart.quickOptions!.add(ChartGrouping.auto.label);
      }
      chart.restoreSeriesIfHidden();
      if (!chart.supportsDailySwitch) chart.showDailySwitch = false;
      if (chart.series.isEmpty) throw const FormatException('Empty chart');
      // Older quick controls could persist Mean for a volume chart.
      if (!chart.statistics.contains(chart.statistic)) {
        chart.statistic = chart.statistics.first;
      }
      if (!chart.isValidConfiguration) {
        throw const FormatException('Invalid saved chart');
      }
    }
    return profile;
  }
}

class DashboardPreferences {
  DashboardPreferences({
    DashboardProfile? shared,
    Map<String, DashboardProfile>? overrides,
  }) : shared = shared ?? DashboardProfile.defaults(),
       overrides = overrides ?? {};
  DashboardProfile shared;
  final Map<String, DashboardProfile> overrides;

  DashboardProfile profile(String session) => overrides[session] ?? shared;
  bool differsFromDefaults(String session) =>
      !profile(session).hasSameSettings(DashboardProfile.defaults());
  bool differsFromShared(String session) =>
      !profile(session).hasSameSettings(shared);
  void resetToShared(String session) {
    if (overrides.containsKey(session)) overrides[session] = shared.copy();
  }

  void resetToDefaults(String session) {
    if (overrides.containsKey(session)) {
      overrides[session] = DashboardProfile.defaults();
    } else {
      resetShared();
    }
  }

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
    DashboardProfile? read(Object? entry) {
      try {
        return DashboardProfile.fromJson(
          (entry as Map).cast<String, dynamic>(),
        );
      } on FormatException {
        return null;
      } on ArgumentError {
        return null;
      } on TypeError {
        return null;
      }
    }

    return DashboardPreferences(
      shared: read(json['shared']),
      overrides: {
        for (final entry in (json['overrides'] as Map).entries)
          if (entry.key is String)
            if (read(entry.value) case final profile?)
              entry.key as String: profile,
      },
    );
  }
}

Map<String, Object?> _boundJson(RangeBound bound) => {
  'kind': bound.kind.name,
  'date': bound.date?.toIso8601String(),
  'count': bound.count,
  'unit': bound.unit.name,
};
RangeBound _readBound(Map<String, dynamic> json) {
  final bound = RangeBound(
    RangeBoundKind.values.byName(json['kind'] as String),
    date: json['date'] == null ? null : DateTime.parse(json['date'] as String),
    count: json['count'] as int,
    unit: RelativeUnit.values.byName(json['unit'] as String),
  );
  if (bound.kind == RangeBoundKind.date && bound.date == null ||
      const {
            RangeBoundKind.solve,
            RangeBoundKind.relative,
            RangeBoundKind.recent,
          }.contains(bound.kind) &&
          bound.count < 1) {
    throw const FormatException('Invalid period boundary');
  }
  return bound;
}

Map<String, Object?> _rangeJson(ChartRange range) => {
  'inheritsDashboard': range.inheritsDashboard,
  'from': _boundJson(range.from),
  'to': _boundJson(range.to),
};
ChartRange _readRange(Map<String, dynamic> json) => ChartRange(
  inheritsDashboard: json['inheritsDashboard'] == true,
  from: _readBound((json['from'] as Map).cast<String, dynamic>()),
  to: _readBound((json['to'] as Map).cast<String, dynamic>()),
);
Map<String, Object?> _filterJson(ChartFilter filter) => {
  'field': filter.field,
  'operator': filter.operator,
  'value': filter.value,
  'allMembers': filter.allMembers,
  if (filter.children != null) ...{
    'children': filter.children!.map(_filterJson).toList(),
    'any': filter.any,
  },
};
List<ChartFilter> _readFilters(List<dynamic> filters, [int depth = 0]) {
  if (depth > 10) throw const FormatException('Too many filter groups');
  return [for (final item in filters) _readRule(item, depth)];
}

ChartFilter _readRule(Object? item, int depth) {
  if (item is! Map) throw const FormatException('Invalid filter entry');
  final filter = item.cast<String, dynamic>();
  return ChartFilter(
    field: filter['field'] as String,
    operator: filter['operator'] as String,
    value: filter['value'] == 'bestOnly' && filter['field'] == 'Result rank'
        ? 'excludeBest'
        : filter['value'] as String,
    allMembers: filter['allMembers'] == true,
    children: filter['children'] == null
        ? null
        : _readFilters(filter['children'] as List, depth + 1),
    any: filter['any'] == true,
  );
}

Map<String, Object?> _seriesJson(ChartSeries series) => {
  if (series.customName.isNotEmpty) 'customName': series.customName,
  'measurement': series.measurement,
  'metric': series.metric.name,
  'source': series.source.name,
  'segment': series.segment,
  'component': series.component.name,
  'visible': series.visible,
  'matchAny': series.matchAny,
  'filters': series.filters.map(_filterJson).toList(),
};
ChartSeries _readSeries(Map<String, dynamic> json) => ChartSeries(
  customName: json['customName'] as String? ?? '',
  measurement: json['measurement'] as int,
  metric: ChartMetric.values.byName(json['metric'] as String),
  source: ChartSource.values.byName(json['source'] as String),
  segment: json['segment'] as String,
  component: ChartComponent.values.byName(json['component'] as String),
  visible: json['visible'] == true,
  matchAny: json['matchAny'] == true,
  filters: _readFilters(json['filters'] as List),
);
Map<String, Object?> _chartJson(ChartDefinition chart) => {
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
  // Keep the legacy key readable by earlier builds; series are authoritative.
  'componentSwitch':
      chart.series.firstOrNull?.component.name ?? ChartComponent.full.name,
  'quickOptions': chart.quickOptions?.toList(),
};
ChartDefinition _readChart(Map<String, dynamic> json) => ChartDefinition(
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
  quickOptions: (json['quickOptions'] as List?)?.cast<String>().toSet(),
);
