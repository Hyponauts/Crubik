import 'package:crubik/core/theme/app_theme.dart';
import 'package:crubik/features/practice/presentation/widgets/practice_panel.dart';
import 'package:flutter/material.dart';

import '../../application/charts/chart_config.dart';
import '../../application/charts/chart_data.dart';
import '../../application/charts/dashboard_preferences.dart';
import '../../domain/solve_method.dart';
import 'chart_widgets.dart';

class ChartFilterDraft {
  ChartDefinition? creationBaseline;
  String? bucketText;
  bool invalidWidth = false;
  final quick = <QuickFilter>{};
  ChartFilter? pending;
  ChartDefinition? filterDraft;
  bool perSeries = false;
  int scope = -1;
  ChartFilter? editingRule;
}

class ChartEditor extends StatefulWidget {
  const ChartEditor({
    this.original,
    this.onDraftChanged,
    this.filterDraft,
    required this.initial,
    required this.data,
    required this.range,
    required this.editing,
    required this.onCancel,
    required this.onSave,
    super.key,
  });

  final ValueChanged<ChartDefinition>? onDraftChanged;
  final ChartFilterDraft? filterDraft;
  final ChartDefinition? original;
  final ChartDefinition initial;
  final ChartData data;
  final ChartRange range;
  final bool editing;
  final VoidCallback onCancel;
  final ValueChanged<ChartDefinition> onSave;

  @override
  State<ChartEditor> createState() => _ChartEditorState();
}

class _ChartEditorState extends State<ChartEditor> {
  late final _filterState = widget.filterDraft ?? ChartFilterDraft();
  late final ChartDefinition _draft = widget.initial.copy();
  late ChartDefinition _preview = _draft.copy();
  var _seriesIndex = 0;
  late String? _expandedSection = _draft.grouping == ChartGrouping.buckets
      ? '3'
      : _draft.filters.isNotEmpty ||
            _draft.series.any((series) => series.filters.isNotEmpty)
      ? '2'
      : '1';

  bool _confirming = false;
  bool? _previewExpanded;
  String? _adjustment;

  ChartSeries get _series => _draft.series[_seriesIndex];
  List<ChartSeries> get _measurementSeries => _draft.series
      .where((item) => item.measurement == _series.measurement)
      .toList();
  List<int> get _measurementIndexes {
    final seen = <int>{};
    return [
      for (final (index, series) in _draft.series.indexed)
        if (seen.add(series.measurement)) index,
    ];
  }

  void _editMeasurement(void Function(ChartSeries) edit) {
    final items = _measurementSeries;
    for (final item in items) {
      edit(item);
    }
    if (_series.metric == ChartMetric.attempts) {
      final keep = _series;
      _draft.series.removeWhere(
        (item) =>
            item.measurement == keep.measurement && !identical(item, keep),
      );
      _seriesIndex = _draft.series.indexOf(keep);
    }
  }

  Future<void> _cancel() async {
    if (_confirming) return;
    final original = DashboardProfile(
      charts: [
        widget.original ?? _filterState.creationBaseline ?? widget.initial,
      ],
    );
    if (_filterState.invalidWidth ||
        !original.hasSameSettings(DashboardProfile(charts: [_draft]))) {
      final initial = widget.initial;
      _confirming = true;
      final discard = await showDialog<bool>(
        context: context,
        useRootNavigator: false,
        builder: (context) => AlertDialog(
          title: const Text('Discard chart changes?'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('KEEP EDITING'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('DISCARD'),
            ),
          ],
        ),
      );
      _confirming = false;
      if (!mounted || initial != widget.initial || discard != true) return;
    }
    widget.onCancel();
  }

  void _change(VoidCallback mutation) => setState(() {
    mutation();
    // When a comparison is removed, keep the remaining series' restrictions
    // editable in the common section, preserving each group's match mode.
    if (_draft.series.length == 1 && _draft.series.single.filters.isNotEmpty) {
      _mergeSingle(_draft);
    }
    if (_draft.grouping != ChartGrouping.buckets ||
        _draft.bucketWidth == null) {
      _filterState.invalidWidth = false;
      _filterState.bucketText = null;
    }
    _adjustment = null;
    if (!_draft.availableKinds.contains(_draft.kind)) {
      _draft.kind = _draft.grouping == ChartGrouping.buckets
          ? ChartKind.histogram
          : ChartKind.columns;
      _adjustment =
          'Changed to ${_draft.kind.label.toLowerCase()}: this selection cannot be stacked.';
    }
    if (!_statistics.contains(_draft.statistic)) {
      _draft.statistic = _statistics.first;
    }
    if (_draft.series.any((item) => item.metric == ChartMetric.attempts)) {
      _draft.filters.removeWhere((rule) => rule.rankFilter != null);
      for (final series in _draft.series) {
        if (series.metric == ChartMetric.attempts) {
          series.filters.removeWhere((rule) => rule.rankFilter != null);
        }
      }
    }
    _draft.restoreSeriesIfHidden();
    if (!_draft.supportsDailySwitch) _draft.showDailySwitch = false;
    final choices = _draft.quickValues(widget.data.segments);
    _draft.quickOptions?.retainAll(choices);
    if (_draft.quickOptions?.isEmpty == true) _draft.quickOptions = null;
    if (choices.contains(_draft.currentQuickValue)) {
      _draft.quickOptions?.add(_draft.currentQuickValue);
    }
    if (_draft.validFilters) {
      _preview = _draft.copy();
    }
    widget.onDraftChanged?.call(_draft.copy());
  });

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !TickerMode.valuesOf(context).enabled,
    onPopInvokedWithResult: (didPop, result) {
      if (!didPop && TickerMode.valuesOf(context).enabled) _cancel();
    },
    child: Column(
      children: [
        Row(
          children: [
            IconButton(
              tooltip: 'Back to dashboard',
              icon: const Icon(Icons.arrow_back),
              onPressed: _cancel,
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.editing ? 'EDIT CHART' : 'CREATE CHART',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (_adjustment != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text(
              _adjustment!,
              style: const TextStyle(color: CrubikColors.muted, fontSize: 12),
            ),
          ),
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final showPreview =
                  _previewExpanded ??
                  constraints.maxHeight >=
                      520 * MediaQuery.textScalerOf(context).scale(16) / 16;
              final preview = Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Expanded(
                        child: Padding(
                          padding: EdgeInsets.only(left: 3),
                          child: PracticeSectionLabel('LIVE PREVIEW'),
                        ),
                      ),
                      IconButton(
                        tooltip: showPreview
                            ? 'Collapse preview'
                            : 'Expand preview',
                        visualDensity: VisualDensity.compact,
                        onPressed: () =>
                            setState(() => _previewExpanded = !showPreview),
                        icon: Icon(
                          showPreview
                              ? Icons.keyboard_arrow_up
                              : Icons.keyboard_arrow_down,
                        ),
                      ),
                    ],
                  ),
                  if (showPreview)
                    ChartPanel(
                      chart: _preview,
                      data: widget.data,
                      range: widget.range,
                      onChanged: () => setState(() {}),
                      height: constraints.maxWidth >= 760 ? 270 : 220,
                    ),
                  if (showPreview) const SizedBox(height: 8),
                  if (showPreview)
                    const Text(
                      'Preview controls do not change saved defaults.',
                      style: TextStyle(color: CrubikColors.muted, fontSize: 12),
                    ),
                ],
              );
              final fields = Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _data(),
                  const SizedBox(height: 10),
                  _filters(),
                  const SizedBox(height: 10),
                  _aggregation(),
                  const SizedBox(height: 10),
                  _presentation(),
                  const SizedBox(height: 8),
                ],
              );
              if (constraints.maxWidth >= 760 && !showPreview) {
                return SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [preview, fields],
                  ),
                );
              }
              if (constraints.maxWidth >= 760) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      flex: 5,
                      child: SingleChildScrollView(child: fields),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      flex: 5,
                      child: SingleChildScrollView(child: preview),
                    ),
                  ],
                );
              }
              return SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [preview, const SizedBox(height: 12), fields],
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 8),
        if (!_draft.validFilters)
          const Text(
            'Fix the invalid filter in Filters. Preview shows the last valid settings.',
            style: TextStyle(color: CrubikColors.warning),
          ),
        if (_draft.compatibilityIssue != null)
          Padding(
            padding: EdgeInsets.only(bottom: 6),
            child: Text(
              _draft.compatibilityIssue!,
              style: const TextStyle(color: CrubikColors.warning, fontSize: 12),
            ),
          ),
        Align(
          alignment: MediaQuery.sizeOf(context).width >= 760
              ? Alignment.centerLeft
              : Alignment.center,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed:
                    _filterState.invalidWidth ||
                        !_draft.validFilters ||
                        _draft.title.trim().isEmpty ||
                        _draft.compatibilityIssue != null
                    ? null
                    : () => widget.onSave(_draft.copy()),
                child: Text(
                  widget.editing ? 'SAVE CHART' : 'ADD TO DASHBOARD',
                  textAlign: TextAlign.center,
                ),
              ),
            ),
          ),
        ),
      ],
    ),
  );

  Widget _section(
    String number,
    String title,
    String subtitle,
    List<Widget> children,
  ) => PracticePanel(
    padding: const EdgeInsets.all(14),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: () {
              setState(() {
                _closeFilters();
                _expandedSection = _expandedSection == number ? null : number;
                if (_expandedSection == '2') {
                  _openFilters();
                }
              });
            },
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 26,
                  height: 26,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: CrubikColors.accentIconBackground,
                    borderRadius: BorderRadius.circular(7),
                  ),
                  child: Text(
                    number,
                    style: const TextStyle(
                      color: CrubikColors.primaryAccent,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      Text(
                        subtitle,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: CrubikColors.muted,
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(
                  _expandedSection == number
                      ? Icons.expand_less
                      : Icons.expand_more,
                  color: CrubikColors.muted,
                ),
              ],
            ),
          ),
        ),
        if (_expandedSection == number) const SizedBox(height: 16),
        if (_expandedSection == number)
          for (final (index, child) in children.indexed) ...[
            if (index > 0) const SizedBox(height: 12),
            child,
          ],
      ],
    ),
  );

  Widget _data() => _section(
    '1',
    'Data',
    '${_draft.series.length} series · ${_draft.range.label}',
    [
      OutlinedButton.icon(
        onPressed: () async {
          final selected = await pickChartRange(
            context,
            _draft.range,
            allowDashboard: true,
            data: widget.data,
          );
          if (mounted && selected != null) {
            _change(() => _draft.range = selected);
          }
        },
        icon: const Icon(Icons.date_range_outlined, size: 18),
        label: Text(_draft.range.label),
      ),
      const PracticeSectionLabel('MEASUREMENTS'),
      Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 5,
        runSpacing: 4,
        children: [
          for (final index in _measurementIndexes)
            ChoiceChip(
              showCheckmark: false,
              label: Text(
                _draft.series[index].customName.trim().isEmpty
                    ? '${_draft.series[index].metric.label} · ${_draft.series[index].segment} · ${_draft.series[index].component.label}'
                    : _draft.series[index].customName.trim(),
              ),
              selected: _series.measurement == _draft.series[index].measurement,
              onSelected: (_) => setState(() => _seriesIndex = index),
              visualDensity: VisualDensity.compact,
            ),
          ActionChip(
            avatar: const Icon(Icons.add, size: 16),
            visualDensity: VisualDensity.compact,
            label: const Text('Add comparison'),
            onPressed: () => _change(() {
              final nextId =
                  _draft.series
                      .map((item) => item.measurement)
                      .reduce((a, b) => a > b ? a : b) +
                  1;
              _draft.series.add(
                _series.copy()
                  ..customName = ''
                  ..measurement = nextId,
              );
              _seriesIndex = _draft.series.length - 1;
            }),
          ),
        ],
      ),
      if (_draft.series.length > 1)
        for (final item in _measurementSeries)
          TextFormField(
            key: ObjectKey(item),
            initialValue: item.customName,
            decoration: chartFieldDecoration(
              'Series name · ${item.source.label}',
            ).copyWith(hintText: item.filterLabel),
            onChanged: (value) => _change(() => item.customName = value.trim()),
          ),
      ChartSelect(
        label: 'Metric',
        value: _series.metric,
        values: ChartMetric.values,
        display: (value) => value.label,
        onChanged: (value) => _change(
          () => _editMeasurement((series) {
            series.metric = value;
            if (value != ChartMetric.time) {
              series.component = ChartComponent.full;
            }
            if ([ChartMetric.skipped, ChartMetric.attempts].contains(value)) {
              series.segment = 'Entire solve';
            }
            if (value == ChartMetric.attempts) {
              series.source = ChartSource.single;
            }
            if (series.segment == 'Inspection' && value != ChartMetric.time) {
              series.segment = 'Entire solve';
            }
          }),
        ),
      ),
      const PracticeSectionLabel('SOURCE · HISTORY'),
      Wrap(
        spacing: 6,
        runSpacing: 4,
        children: [
          for (final source
              in _series.metric == ChartMetric.attempts
                  ? [ChartSource.single]
                  : ChartSource.values)
            FilterChip(
              label: Text(source.label),
              selected: _matchingSources.contains(source),
              onSelected: (checked) => _change(() {
                final index = _draft.series.indexWhere(
                  (item) =>
                      item.measurement == _series.measurement &&
                      item.source == source,
                );
                if (checked && index < 0) {
                  _draft.series.add(
                    _series.copy()
                      ..source = source
                      ..customName = ''
                      ..filters = []
                      ..matchAny = false,
                  );
                }
                if (!checked && index >= 0 && _measurementSeries.length > 1) {
                  final measurement = _series.measurement;
                  _draft.series.removeAt(index);
                  _seriesIndex = _draft.series.indexWhere(
                    (item) => item.measurement == measurement,
                  );
                }
              }),
              visualDensity: VisualDensity.compact,
            ),
        ],
      ),
      const Text(
        'Each selected history source produces a series for this measurement. Add a comparison to choose another metric or segment.',
        style: TextStyle(color: CrubikColors.muted, fontSize: 12),
      ),
      ChartSelect(
        label: 'Segment · ${widget.data.method.displayName}',
        value: _series.segment,
        values:
            [ChartMetric.attempts, ChartMetric.skipped].contains(_series.metric)
            ? ['Entire solve']
            : widget.data.segments
                  .where(
                    (item) =>
                        _series.metric == ChartMetric.time ||
                        item != 'Inspection',
                  )
                  .toList(),
        display: (value) => value,
        onChanged: (value) => _change(
          () => _editMeasurement((series) {
            series.segment = value;
            if (value == 'Inspection') series.component = ChartComponent.full;
          }),
        ),
      ),
      if (_series.metric == ChartMetric.time && _series.segment != 'Inspection')
        ChartSelect(
          label: 'Component',
          value: _series.component,
          values: ChartComponent.values,
          display: (value) => value.label,
          onChanged: (value) => _change(
            () => _editMeasurement((series) => series.component = value),
          ),
        ),
      if (_measurementIndexes.length > 1)
        Align(
          alignment: Alignment.centerRight,
          child: TextButton.icon(
            onPressed: () => _change(() {
              final measurement = _series.measurement;
              _draft.series.removeWhere(
                (series) => series.measurement == measurement,
              );
              _seriesIndex = 0;
            }),
            icon: const Icon(Icons.remove_circle_outline, size: 17),
            label: const Text('REMOVE MEASUREMENT'),
          ),
        ),
    ],
  );

  Set<ChartSource> get _matchingSources => {
    for (final item in _draft.series)
      if (item.measurement == _series.measurement) item.source,
  };

  ChartSeries? get _local => _filterState.scope < 0
      ? null
      : _filterState.filterDraft!.series[_filterState.scope];

  void _mergeSingle(ChartDefinition chart) {
    final item = chart.series.single;
    List<ChartFilter> andTerms(List<ChartFilter> rules, bool any) =>
        any && rules.length > 1
        ? [ChartFilter(children: rules, any: true)]
        : rules;
    chart.filters = [
      ...andTerms(chart.filters, chart.matchAny),
      ...andTerms(item.filters, item.matchAny),
    ];
    chart.matchAny = false;
    item.filters = [];
    item.matchAny = false;
  }

  void _updateFilter(VoidCallback action) => _change(() {
    action();
    _stageFilters();
    final pending = _filterState.filterDraft!;
    _draft.filters = pending.filters;
    _draft.matchAny = pending.matchAny;
    for (final (index, series) in _draft.series.indexed) {
      series.filters = _filterState.perSeries
          ? pending.series[index].filters
          : [];
      series.matchAny =
          _filterState.perSeries && pending.series[index].matchAny;
    }
  });

  @override
  void initState() {
    super.initState();
    if (widget.original == null) {
      _filterState.creationBaseline ??= widget.initial.copy();
    }
    if (_filterState.invalidWidth) _expandedSection = '3';
    if (!_filterState.invalidWidth && _filterState.pending != null) {
      _filterState.filterDraft = _draft.copy();
      _expandedSection = '2';
    } else if (_expandedSection == '2') {
      _openFilters();
    }
  }

  void _openFilters() {
    final draft = _filterState.filterDraft = _draft.copy();
    if (draft.series.length == 1 && draft.series.single.filters.isNotEmpty) {
      _mergeSingle(draft);
    }
    _filterState.perSeries =
        draft.series.length > 1 &&
        draft.series.any((item) => item.filters.isNotEmpty);
    _selectScope(-1);
  }

  void _selectScope(int index) {
    _filterState.scope = index;
    final series = _local;
    _filterState.quick.clear();
    _filterState.editingRule = null;
    final rules = series?.filters ?? _filterState.filterDraft!.filters;
    final any = series?.matchAny ?? _filterState.filterDraft!.matchAny;
    final children = <ChartFilter>[];
    for (final rule in rules) {
      final preset = QuickFilter.values
          .where((p) => p.matches(rule))
          .firstOrNull;
      // Never turn legacy (preset OR condition) into (preset AND condition).
      if (!any && !rule.allMembers && rule.children == null && preset != null) {
        _filterState.quick.add(preset);
      } else {
        children.add(rule.copy());
      }
    }
    if (!any &&
        children.length == 1 &&
        children.first.children != null &&
        children.first.any) {
      _filterState.pending = children.first;
    } else {
      _filterState.pending = ChartFilter(children: children, any: any);
    }
  }

  void _closeFilters() {
    _filterState.pending = null;
    _filterState.filterDraft = null;
    _filterState.scope = -1;
    _filterState.perSeries = false;
    _filterState.editingRule = null;
    _filterState.quick.clear();
  }

  void _stageFilters() {
    final root = _filterState.pending!;
    final rules = <ChartFilter>[
      for (final preset in _filterState.quick) preset.rule(),
      if (root.any && root.children!.length > 1) root else ...root.children!,
    ];
    final local = _local;
    if (local == null) {
      _filterState.filterDraft!.filters = rules;
      _filterState.filterDraft!.matchAny = false;
    } else {
      local.filters = rules;
      local.matchAny = false;
    }
  }

  String _summary(List<ChartFilter> rules, bool any) => rules.isEmpty
      ? 'No filters'
      : rules.map((rule) => rule.summary).join(any ? ' OR ' : ' AND ');

  Widget _filters() => _section(
    '2',
    'Filters',
    [
      if (_draft.filters.isNotEmpty) _summary(_draft.filters, _draft.matchAny),
      if (_draft.filters.isEmpty &&
          _draft.series.every((s) => s.filters.isEmpty))
        'All series · No common filters',
      for (final (i, series) in _draft.series.indexed)
        if (series.filters.isNotEmpty)
          '${_draft.seriesName(i)}: ${_summary(series.filters, series.matchAny)}',
    ].join(' · '),
    [if (_expandedSection == '2') ..._builder()],
  );

  String _scopeName(ChartDefinition chart, int index) {
    int count(ChartFilter rule) =>
        rule.children?.fold<int>(0, (n, r) => n + count(r)) ?? 1;
    final rules = index < 0 ? chart.filters : chart.series[index].filters;
    final total = rules.fold<int>(0, (n, r) => n + count(r));
    final label = index < 0 ? 'All series' : chart.seriesName(index);
    return total == 0 ? label : '$label ($total)';
  }

  List<Widget> _builder() {
    final root = _filterState.pending!;
    final draft = _filterState.filterDraft!;
    final valid = root.children!.every((r) => r.valid);
    return [
      if (draft.series.length > 1) ...[
        Material(
          color: Colors.transparent,
          child: CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            title: const Text('Filter per series'),
            subtitle:
                _filterState.perSeries &&
                    draft.series.any((item) => item.filters.isNotEmpty)
                ? const Text(
                    'Turning this off removes individual filters when you save.',
                  )
                : null,
            value: _filterState.perSeries,
            onChanged: !valid
                ? null
                : (enabled) => _updateFilter(() {
                    _stageFilters();
                    _filterState.perSeries = enabled == true;
                    _selectScope(-1);
                  }),
          ),
        ),
        if (_filterState.perSeries) ...[
          Wrap(
            spacing: 6,
            runSpacing: 5,
            children: [
              for (var i = -1; i < draft.series.length; i++)
                ChoiceChip(
                  showCheckmark: false,
                  selected: i == _filterState.scope,
                  label: Text(_scopeName(draft, i)),
                  onSelected: !valid
                      ? null
                      : (_) => setState(() {
                          _stageFilters();
                          _selectScope(i);
                        }),
                ),
            ],
          ),
        ],
      ],
      Text(
        _local == null
            ? 'Applies to all series. Ao uses the final result.'
            : '${_local!.metric.label} · ${_local!.segment} · ${_local!.component.label} · ${_local!.source.label}. Also requires the common filters.',
        style: Theme.of(context).textTheme.bodySmall,
      ),
      const PracticeSectionLabel('QUICK FILTERS'),
      Wrap(
        spacing: 6,
        runSpacing: 5,
        children: [
          for (final preset in QuickFilter.values)
            if (!preset.ranksResults ||
                (_local?.metric != ChartMetric.attempts &&
                    (_local != null ||
                        draft.series.every(
                          (s) => s.metric != ChartMetric.attempts,
                        ))) ||
                _filterState.quick.contains(preset))
              FilterChip(
                label: Text(preset.label),
                selected: _filterState.quick.contains(preset),
                onSelected: (enabled) => _updateFilter(() {
                  if (enabled) {
                    if (preset.ranksResults) {
                      _filterState.quick.removeWhere((p) => p.ranksResults);
                    }
                    _filterState.quick.add(preset);
                  } else {
                    _filterState.quick.remove(preset);
                  }
                }),
              ),
        ],
      ),
      const Text(
        'Quick filters use AND. Verified time includes confirmed DNF.',
        style: TextStyle(color: CrubikColors.muted, fontSize: 12),
      ),
      if (_filterState.quick.any((preset) => preset.ranksResults))
        const Text(
          'Ranked within each series after other filters, before grouping. Ties are kept.',
          style: TextStyle(color: CrubikColors.muted, fontSize: 12),
        ),
      if (_filterState.quick.isNotEmpty && root.children!.isNotEmpty)
        const Center(
          child: Text(
            'AND',
            style: TextStyle(
              color: CrubikColors.primaryAccent,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
      _conditions(root, 0),
    ];
  }

  Widget _conditions(ChartFilter node, int depth, {VoidCallback? onRemove}) {
    final rules = node.children!;
    final color = depth == 0
        ? CrubikColors.primaryAccent
        : const Color(0xFF72C8E8);
    void add(bool group) => _updateFilter(() {
      final next = ChartFilter();
      rules.add(group ? ChartFilter(children: [next], any: true) : next);
      _filterState.editingRule = next;
    });
    return Container(
      key: ObjectKey(node),
      padding: EdgeInsets.all(depth == 0 ? 0 : 8),
      decoration: depth == 0
          ? null
          : BoxDecoration(
              color: color.withValues(alpha: .04),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: color.withValues(alpha: .4)),
            ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (depth > 0 || rules.length > 1)
            Row(
              children: [
                Expanded(
                  child: Text(
                    depth == 0 ? 'Conditions' : 'Group',
                    style: TextStyle(color: color, fontWeight: FontWeight.bold),
                  ),
                ),
                if (depth > 0)
                  IconButton(
                    tooltip: 'Remove group',
                    onPressed: onRemove,
                    icon: const Icon(Icons.close, size: 17),
                  ),
              ],
            ),
          if (rules.length > 1)
            Row(
              children: [
                for (final any in [false, true])
                  Expanded(
                    child: TextButton(
                      style: TextButton.styleFrom(
                        backgroundColor: node.any == any
                            ? color.withValues(alpha: .13)
                            : Colors.transparent,
                        foregroundColor: node.any == any
                            ? color
                            : CrubikColors.muted,
                      ),
                      onPressed: () => _updateFilter(() => node.any = any),
                      child: Text(
                        any ? 'Any · OR' : 'All · AND',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ),
              ],
            ),
          for (final (index, filter) in rules.indexed) ...[
            if (index != 0)
              Row(
                children: [
                  Text(
                    node.any ? 'OR' : 'AND',
                    style: TextStyle(
                      fontSize: 11,
                      color: color,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(width: 8),
                  const Expanded(child: Divider()),
                ],
              ),
            if (filter.children != null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: _conditions(
                  filter,
                  depth + 1,
                  onRemove: () => _updateFilter(() => rules.remove(filter)),
                ),
              )
            else if (identical(filter, _filterState.editingRule))
              KeyedSubtree(
                key: ObjectKey(filter),
                child: _filterRule(
                  index,
                  filter,
                  () => _updateFilter(() => rules.remove(filter)),
                ),
              )
            else
              Row(
                children: [
                  Expanded(
                    child: TextButton(
                      style: TextButton.styleFrom(
                        alignment: Alignment.centerLeft,
                        foregroundColor: CrubikColors.text,
                      ),
                      onPressed: () =>
                          setState(() => _filterState.editingRule = filter),
                      child: Text(filter.summary),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Remove condition',
                    onPressed: () => _updateFilter(() => rules.remove(filter)),
                    icon: const Icon(Icons.close, size: 17),
                  ),
                ],
              ),
          ],
          Wrap(
            spacing: 6,
            children: [
              TextButton(
                onPressed: () => add(false),
                child: const Text('+ Condition'),
              ),
              if (depth < 2)
                TextButton(
                  onPressed: () => add(true),
                  child: const Text('+ Group'),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _filterRule(int index, ChartFilter filter, VoidCallback remove) {
    final categorical = ChartFilter.isCategory(filter.field);
    final operators = ChartFilter.operatorsFor(filter.field);
    final hasValue = !filter.operator.startsWith('Is ');
    final categories = filter.field == 'Outcome'
        ? ChartFilter.outcomes
        : filter.field == 'Recorded method'
        ? SolveMethodPreset.values.map((preset) => preset.label).toList()
        : ['true', 'false'];
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: CrubikColors.background,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: CrubikColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  filter.summary,
                  style: const TextStyle(
                    color: CrubikColors.muted,
                    fontSize: 12,
                    letterSpacing: .5,
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Done',
                onPressed: filter.valid
                    ? () => setState(() => _filterState.editingRule = null)
                    : null,
                icon: const Icon(Icons.check, size: 18),
              ),
              IconButton(
                tooltip: 'Remove filter',
                onPressed: remove,
                icon: const Icon(Icons.close, size: 17),
                visualDensity: VisualDensity.compact,
              ),
            ],
          ),
          if (filter.allMembers)
            const Text(
              'Existing rule: every member of this average',
              style: TextStyle(color: CrubikColors.warning),
            ),
          ChartSelect(
            label: 'Field',
            value: filter.field,
            values: [
              ...ChartFilter.numericMetrics.keys,
              ...ChartFilter.categories,
              ...widget.data.methodSteps.map((step) => '$step skipped'),
            ],
            display: (value) => value,
            onChanged: (value) => _updateFilter(() {
              filter.field = value;
              final isCategory = ChartFilter.isCategory(value);
              filter.operator = isCategory ? '=' : '<';
              filter.value = value == 'Outcome'
                  ? 'completed'
                  : value == 'Recorded method'
                  ? 'CFOP'
                  : isCategory
                  ? 'true'
                  : value == 'Steps skipped'
                  ? '0'
                  : '40';
            }),
          ),
          const SizedBox(height: 9),
          if (hasValue)
            FieldPair(
              ChartSelect(
                label: 'Operator',
                value: filter.operator,
                values: operators,
                display: (value) => value,
                onChanged: (value) =>
                    _updateFilter(() => filter.operator = value),
              ),
              categorical
                  ? ChartSelect(
                      label: 'Value',
                      value: filter.value,
                      values: categories,
                      display: (value) => value,
                      onChanged: (value) =>
                          _updateFilter(() => filter.value = value),
                    )
                  : TextFormField(
                      key: ValueKey(
                        '${identityHashCode(filter)}-${filter.field}',
                      ),
                      initialValue: filter.value,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: chartFieldDecoration('Value').copyWith(
                        errorText: filter.valid
                            ? null
                            : 'Enter a finite number',
                      ),
                      onChanged: (value) =>
                          _updateFilter(() => filter.value = value),
                    ),
            )
          else
            ChartSelect(
              label: 'Operator',
              value: filter.operator,
              values: operators,
              display: (value) => value,
              onChanged: (value) =>
                  _updateFilter(() => filter.operator = value),
            ),
        ],
      ),
    );
  }

  List<ChartStatistic> get _statistics => _draft.statistics;

  Widget _aggregation() => _section(
    '3',
    'Aggregation',
    '${_draft.grouping.label} · ${_draft.calendarSummary}',
    [
      ChartSelect(
        label: 'Group by',
        value: _draft.grouping,
        values: ChartGrouping.values,
        display: (value) => value.label,
        onChanged: (value) => _change(() {
          _draft.grouping = value;
          if (value == ChartGrouping.buckets) {
            _draft.kind = ChartKind.histogram;
          } else if (_draft.kind == ChartKind.histogram) {
            _draft.kind = ChartKind.columns;
          } else if (_draft.kind == ChartKind.pie &&
              value != ChartGrouping.period) {
            _draft.kind = ChartKind.columns;
          }
        }),
      ),
      ChartSelect(
        label: 'Statistic',
        value: _draft.statistic,
        values: _statistics,
        display: _draft.statisticTitle,
        onChanged: (value) => _change(() => _draft.statistic = value),
      ),
      if (_draft.grouping == ChartGrouping.buckets) ...[
        ChartSelect(
          label: 'Bucket width',
          value: _draft.bucketWidth == null ? 'Auto' : 'Fixed',
          values: const ['Auto', 'Fixed'],
          display: (value) => value,
          onChanged: (value) =>
              _change(() => _draft.bucketWidth = value == 'Auto' ? null : 1),
        ),
        if (_draft.bucketWidth != null)
          TextFormField(
            initialValue: _filterState.bucketText ?? '${_draft.bucketWidth}',
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: chartFieldDecoration('Width (${_series.metric.unit})')
                .copyWith(
                  errorText: _filterState.invalidWidth
                      ? 'Enter a finite width of at least 0.000001'
                      : null,
                ),
            onChanged: (value) {
              _filterState.bucketText = value;
              final width = double.tryParse(value);
              if (width != null && width.isFinite && width >= 0.000001) {
                _change(() {
                  _filterState.invalidWidth = false;
                  _draft.bucketWidth = width;
                });
              } else {
                setState(() => _filterState.invalidWidth = true);
                widget.onDraftChanged?.call(_draft.copy());
              }
            },
          ),
        const Text(
          'Auto uses fine intervals around typical results and wider tails.',
          style: TextStyle(color: CrubikColors.muted, fontSize: 12),
        ),
      ],
    ],
  );

  Widget _presentation() => _section(
    '4',
    'Presentation',
    '${_draft.kind.label} · ${_draft.quickControl.label}',
    [
      TextFormField(
        initialValue: _draft.title,
        decoration: chartFieldDecoration('Chart title'),
        onChanged: (value) => _change(() => _draft.title = value),
      ),
      ChartSelect(
        label: 'Chart type',
        value: _draft.kind,
        values: _draft.availableKinds,
        display: (value) => value.label,
        onChanged: (value) => _change(() {
          _draft.kind = value;
          if (value == ChartKind.pie) {
            _draft.grouping = ChartGrouping.period;
            _draft.statistic = ChartStatistic.mean;
          }
        }),
      ),
      if (!_draft.canStack && _draft.grouping != ChartGrouping.buckets)
        const Text(
          'Stacked columns and pie require non-overlapping parts of one additive metric (time, turns or regrips).',
          style: TextStyle(color: CrubikColors.muted, fontSize: 12),
        ),
      InputDecorator(
        decoration: chartFieldDecoration('Axis'),
        child: Text(switch (_draft.grouping) {
          ChartGrouping.attempt => 'Solve number',
          ChartGrouping.buckets => 'Value ranges',
          ChartGrouping.period => 'Entire period',
          _ => 'Calendar period',
        }),
      ),
      ChartSelect(
        label: 'Quick controls',
        value: _draft.quickControl,
        values: QuickControl.values,
        display: (value) => value.label,
        onChanged: (value) => _change(() {
          _draft.quickControl = value;
          _draft.restoreSeriesIfHidden();
          _draft.quickOptions = null;
        }),
      ),
      if (_draft.quickControl == QuickControl.compare) ...[
        const PracticeSectionLabel('INITIALLY VISIBLE SERIES'),
        Wrap(
          spacing: 5,
          children: [
            for (final (index, series) in _draft.series.indexed)
              FilterChip(
                label: Text(_draft.seriesName(index)),
                selected: series.visible,
                onSelected: (value) => _change(() => series.visible = value),
              ),
          ],
        ),
      ],
      if (_draft.quickValues(widget.data.segments).isNotEmpty) ...[
        const PracticeSectionLabel('AVAILABLE CHOICES · ALL SERIES'),
        Wrap(
          spacing: 5,
          runSpacing: 4,
          children: [
            for (final value in _draft.quickValues(widget.data.segments))
              FilterChip(
                label: Text(value),
                selected: _draft.quickOptions?.contains(value) ?? true,
                onSelected: (checked) => _change(() {
                  final options =
                      _draft.quickOptions ??
                      _draft.quickValues(widget.data.segments).toSet();
                  if (checked) {
                    options.add(value);
                  } else if (options.length > 1) {
                    options.remove(value);
                  }
                  _draft.quickOptions = options;
                  if (!options.contains(_draft.currentQuickValue)) {
                    _draft.selectQuickValue(options.first);
                  }
                }),
              ),
          ],
        ),
        ChartSelect(
          label: 'Starting choice',
          value: _draft.currentQuickValue,
          values: _draft
              .quickValues(widget.data.segments)
              .where((value) => _draft.quickOptions?.contains(value) ?? true)
              .toList(),
          display: (value) => value,
          onChanged: (value) => _change(() => _draft.selectQuickValue(value)),
        ),
      ],
      if (_draft.supportsDailySwitch)
        Material(
          color: Colors.transparent,
          child: SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('By solve / By day'),
            subtitle: const Text('Expose axis switch in quick settings'),
            value: _draft.showDailySwitch,
            onChanged: (value) => _change(() => _draft.showDailySwitch = value),
          ),
        ),
    ],
  );
}
