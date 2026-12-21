import 'package:crubik/core/theme/app_theme.dart';
import 'package:crubik/features/practice/presentation/widgets/practice_panel.dart';
import 'package:flutter/material.dart';

import 'chart_config.dart';
import 'chart_data.dart';
import 'chart_widgets.dart';

class ChartEditor extends StatefulWidget {
  const ChartEditor({
    required this.initial,
    required this.data,
    required this.range,
    required this.editing,
    required this.onCancel,
    required this.onSave,
    super.key,
  });

  final PreviewChart initial;
  final PreviewChartData data;
  final PreviewRange range;
  final bool editing;
  final VoidCallback onCancel;
  final ValueChanged<PreviewChart> onSave;

  @override
  State<ChartEditor> createState() => _ChartEditorState();
}

class _ChartEditorState extends State<ChartEditor> {
  late final PreviewChart _draft = widget.initial.copy();
  late PreviewChart _preview = _draft.copy();
  var _seriesIndex = 0;
  late int _filterScope = _draft.filters.isEmpty
      ? _draft.series.indexWhere((series) => series.filters.isNotEmpty)
      : -1;
  late String? _expandedSection = _draft.grouping == ChartGrouping.buckets
      ? '3'
      : _draft.filters.isNotEmpty ||
            _draft.series.any((series) => series.filters.isNotEmpty)
      ? '2'
      : '1';
  var _previewExpanded = true;

  PreviewSeries get _series => _draft.series[_seriesIndex];

  void _change(VoidCallback mutation) => setState(() {
    mutation();
    _preview = _draft.copy();
  });

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Row(
        children: [
          IconButton(
            tooltip: 'Back to dashboard',
            icon: const Icon(Icons.arrow_back),
            onPressed: widget.onCancel,
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('EXPLORE', style: Theme.of(context).textTheme.titleLarge),
                Text(
                  widget.editing ? 'Edit chart' : 'Create chart',
                  style: Theme.of(
                    context,
                  ).textTheme.bodySmall?.copyWith(color: CrubikColors.muted),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Cancel changes',
            onPressed: widget.onCancel,
            icon: const Icon(Icons.close),
          ),
        ],
      ),
      const SizedBox(height: 8),
      Expanded(
        child: LayoutBuilder(
          builder: (context, constraints) {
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
                      tooltip: _previewExpanded
                          ? 'Collapse preview'
                          : 'Expand preview',
                      visualDensity: VisualDensity.compact,
                      onPressed: () =>
                          setState(() => _previewExpanded = !_previewExpanded),
                      icon: Icon(
                        _previewExpanded
                            ? Icons.keyboard_arrow_up
                            : Icons.keyboard_arrow_down,
                      ),
                    ),
                  ],
                ),
                if (_previewExpanded)
                  ChartPanel(
                    chart: _preview,
                    data: widget.data,
                    range: widget.range,
                    onChanged: () => setState(() {}),
                    height: constraints.maxWidth >= 760 ? 250 : 160,
                  ),
                if (_previewExpanded) const SizedBox(height: 8),
                if (_previewExpanded)
                  const Text(
                    'Preview controls do not change saved defaults.',
                    style: TextStyle(color: CrubikColors.muted, fontSize: 11),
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
      if (!_draft.compatibleUnits)
        const Padding(
          padding: EdgeInsets.only(bottom: 6),
          child: Text(
            'Choose series with compatible units before saving.',
            style: TextStyle(color: CrubikColors.warning, fontSize: 12),
          ),
        ),
      Row(
        children: [
          Expanded(
            child: OutlinedButton(
              onPressed: widget.onCancel,
              child: const Text('CANCEL'),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            flex: 2,
            child: FilledButton(
              onPressed: _draft.title.trim().isEmpty || !_draft.compatibleUnits
                  ? null
                  : () => widget.onSave(_draft.copy()),
              child: Text(
                widget.editing ? 'SAVE CHART' : 'ADD TO DASHBOARD',
                textAlign: TextAlign.center,
              ),
            ),
          ),
        ],
      ),
    ],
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
            onTap: () => setState(
              () =>
                  _expandedSection = _expandedSection == number ? null : number,
            ),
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

  Widget _data() => _section('1', 'Data', 'Choose what you want to measure.', [
    OutlinedButton.icon(
      onPressed: () async {
        final selected = await pickPreviewRange(
          context,
          _draft.range,
          allowDashboard: true,
          first: widget.data.firstDate,
          last: widget.data.lastDate,
        );
        if (mounted && selected != null) _change(() => _draft.range = selected);
      },
      icon: const Icon(Icons.date_range_outlined, size: 18),
      label: Text(_draft.range.label),
    ),
    const PracticeSectionLabel('SERIES'),
    Wrap(
      spacing: 5,
      runSpacing: 4,
      children: [
        for (final (index, series) in _draft.series.indexed)
          ChoiceChip(
            label: Text('${index + 1} · ${series.source.label}'),
            selected: _seriesIndex == index,
            onSelected: (_) => setState(() => _seriesIndex = index),
            visualDensity: VisualDensity.compact,
          ),
        ActionChip(
          avatar: const Icon(Icons.add, size: 16),
          label: const Text('Add series'),
          onPressed: () => _change(() {
            _draft.series.add(_series.copy());
            _seriesIndex = _draft.series.length - 1;
          }),
        ),
      ],
    ),
    PreviewSelect(
      label: 'Metric',
      value: _series.metric,
      values: ChartMetric.values,
      display: (value) => value.label,
      onChanged: (value) => _change(() {
        _series.metric = value;
        if (value != ChartMetric.time) _series.component = ChartComponent.full;
        if ([ChartMetric.skipped, ChartMetric.attempts].contains(value)) {
          _series.segment = 'Entire solve';
        }
        if (value == ChartMetric.attempts) _series.source = ChartSource.single;
        if (_series.segment == 'Inspection' && value != ChartMetric.time) {
          _series.segment = 'Entire solve';
        }
      }),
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
                (item) => _sameMeasure(item, _series) && item.source == source,
              );
              if (checked && index < 0) {
                _draft.series.add(_series.copy()..source = source);
              }
              if (!checked && index >= 0 && _draft.series.length > 1) {
                _draft.series.removeAt(index);
                _seriesIndex = _seriesIndex.clamp(0, _draft.series.length - 1);
                _filterScope = -1;
              }
            }),
            visualDensity: VisualDensity.compact,
          ),
      ],
    ),
    PreviewSelect(
      label: 'Edit selected source',
      value: _series.source,
      values: _series.metric == ChartMetric.attempts
          ? [ChartSource.single]
          : ChartSource.values,
      display: (value) => value.label,
      onChanged: (value) => _change(() => _series.source = value),
    ),
    PreviewSelect(
      label:
          'Segment · ${widget.data.practice.selectedSession.method.displayName}',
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
      onChanged: (value) => _change(() {
        _series.segment = value;
        if (value == 'Inspection') _series.component = ChartComponent.full;
      }),
    ),
    if (_series.metric == ChartMetric.time && _series.segment != 'Inspection')
      PreviewSelect(
        label: 'Component',
        value: _series.component,
        values: ChartComponent.values,
        display: (value) => value.label,
        onChanged: (value) => _change(() => _series.component = value),
      ),
    if (_draft.series.length > 1)
      Align(
        alignment: Alignment.centerRight,
        child: TextButton.icon(
          onPressed: () => _change(() {
            _draft.series.removeAt(_seriesIndex);
            _seriesIndex = _seriesIndex.clamp(0, _draft.series.length - 1);
            _filterScope = -1;
          }),
          icon: const Icon(Icons.remove_circle_outline, size: 17),
          label: const Text('REMOVE SERIES'),
        ),
      ),
  ]);

  bool _sameMeasure(PreviewSeries a, PreviewSeries b) =>
      a.metric == b.metric &&
      a.segment == b.segment &&
      a.component == b.component &&
      a.filters.length == b.filters.length;
  Set<ChartSource> get _matchingSources => {
    for (final item in _draft.series)
      if (_sameMeasure(item, _series)) item.source,
  };

  Widget _filters() {
    final filters = _filterScope < 0
        ? _draft.filters
        : _draft.series[_filterScope].filters;
    final matchAny = _filterScope < 0
        ? _draft.matchAny
        : _draft.series[_filterScope].matchAny;
    return _section('2', 'Filters', 'Select results before aggregation.', [
      FieldPair(
        PreviewSelect(
          label: 'Applies to',
          value: _filterScope,
          values: [
            -1,
            for (var index = 0; index < _draft.series.length; index++) index,
          ],
          display: (value) => value < 0
              ? 'Whole chart'
              : 'Series ${value + 1} · ${_draft.series[value].source.label}',
          onChanged: (value) => setState(() => _filterScope = value),
        ),
        PreviewSelect(
          label: 'Match',
          value: matchAny,
          values: const [false, true],
          display: (value) => value ? 'Any (OR)' : 'All (AND)',
          onChanged: (value) => _change(() {
            if (_filterScope < 0) {
              _draft.matchAny = value;
            } else {
              _draft.series[_filterScope].matchAny = value;
            }
          }),
        ),
      ),
      if (filters.isEmpty)
        const Text(
          'No filters. All available results are included.',
          style: TextStyle(color: CrubikColors.muted, fontSize: 13),
        ),
      for (final (index, filter) in filters.indexed)
        _filterRule(
          index,
          filter,
          () => _change(() => filters.removeAt(index)),
        ),
      OutlinedButton.icon(
        onPressed: () => _change(() => filters.add(PreviewFilter())),
        icon: const Icon(Icons.add, size: 18),
        label: const Text('ADD FILTER'),
      ),
      const Text(
        'Ao filters never recalculate official windows. All window members includes trimmed solves.',
        style: TextStyle(color: CrubikColors.muted, fontSize: 11),
      ),
    ]);
  }

  Widget _filterRule(int index, PreviewFilter filter, VoidCallback remove) {
    final boolean =
        filter.field.endsWith(' skipped') && filter.field != 'Steps skipped';
    final categorical =
        ['Outcome', 'Recorded method'].contains(filter.field) || boolean;
    final operators = categorical
        ? ['=', '≠']
        : ['<', '≤', '=', '≠', '≥', '>', 'Is available', 'Is missing'];
    final hasValue = !filter.operator.startsWith('Is ');
    final categories = filter.field == 'Outcome'
        ? ['completed', 'dnf', 'dns', 'unknown', 'unavailable']
        : filter.field == 'Recorded method'
        ? ['CFOP', 'CFOP 2-look OLL', 'CFOP 4-look LL', 'Custom']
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
                  'CONDITION ${index + 1}',
                  style: const TextStyle(
                    color: CrubikColors.muted,
                    fontSize: 11,
                    letterSpacing: .5,
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Remove filter',
                onPressed: remove,
                icon: const Icon(Icons.close, size: 17),
                visualDensity: VisualDensity.compact,
              ),
            ],
          ),
          PreviewSelect(
            label: 'Target',
            value: filter.allMembers,
            values: const [false, true],
            display: (value) => value ? 'All window members' : 'Result',
            onChanged: (value) => _change(() => filter.allMembers = value),
          ),
          const SizedBox(height: 9),
          PreviewSelect(
            label: 'Field',
            value: filter.field,
            values: [
              'Solve time',
              'Inspection time',
              'TPS',
              'Turns',
              'Regrips',
              'Steps skipped',
              'Outcome',
              'Recorded method',
              ...widget.data.methodSteps.map((step) => '$step skipped'),
            ],
            display: (value) => value,
            onChanged: (value) => _change(() {
              filter.field = value;
              final isCategory =
                  ['Outcome', 'Recorded method'].contains(value) ||
                  (value.endsWith(' skipped') && value != 'Steps skipped');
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
              PreviewSelect(
                label: 'Operator',
                value: filter.operator,
                values: operators,
                display: (value) => value,
                onChanged: (value) => _change(() => filter.operator = value),
              ),
              categorical
                  ? PreviewSelect(
                      label: 'Value',
                      value: filter.value,
                      values: categories,
                      display: (value) => value,
                      onChanged: (value) => _change(() => filter.value = value),
                    )
                  : TextFormField(
                      key: ValueKey(
                        '${identityHashCode(filter)}-${filter.field}',
                      ),
                      initialValue: filter.value,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: const InputDecoration(
                        labelText: 'Value',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                      onChanged: (value) => _change(() => filter.value = value),
                    ),
            )
          else
            PreviewSelect(
              label: 'Operator',
              value: filter.operator,
              values: operators,
              display: (value) => value,
              onChanged: (value) => _change(() => filter.operator = value),
            ),
        ],
      ),
    );
  }

  List<ChartStatistic> get _statistics => switch (_draft.grouping) {
    ChartGrouping.attempt => [ChartStatistic.observed],
    ChartGrouping.buckets => [ChartStatistic.count],
    _ when _draft.series.every((item) => item.metric == ChartMetric.attempts) =>
      [ChartStatistic.count, ChartStatistic.perDay],
    _ => [
      ChartStatistic.mean,
      ChartStatistic.sum,
      if (_draft.series.any((item) => item.source != ChartSource.single))
        ChartStatistic.last,
    ],
  };

  Widget _aggregation() => _section(
    '3',
    'Aggregation',
    'Group selected results and calculate a value.',
    [
      PreviewSelect(
        label: 'Group by',
        value: _draft.grouping,
        values: ChartGrouping.values,
        display: (value) => value.label,
        onChanged: (value) => _change(() {
          _draft.grouping = value;
          if (!_statistics.contains(_draft.statistic)) {
            _draft.statistic = _statistics.first;
          }
          if (value == ChartGrouping.buckets) {
            _draft.kind = ChartKind.histogram;
          } else if (_draft.kind == ChartKind.histogram) {
            _draft.kind = ChartKind.columns;
          }
        }),
      ),
      PreviewSelect(
        label: 'Statistic',
        value: _draft.statistic,
        values: _statistics,
        display: (value) => value.label,
        onChanged: (value) => _change(() => _draft.statistic = value),
      ),
      if (_draft.grouping == ChartGrouping.buckets) ...[
        PreviewSelect(
          label: 'Bucket width',
          value: _draft.bucketWidth == null ? 'Auto' : 'Fixed',
          values: const ['Auto', 'Fixed'],
          display: (value) => value,
          onChanged: (value) =>
              _change(() => _draft.bucketWidth = value == 'Auto' ? null : 1),
        ),
        if (_draft.bucketWidth != null)
          TextFormField(
            initialValue: '${_draft.bucketWidth}',
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: 'Width (${_series.metric.unit})',
              border: const OutlineInputBorder(),
            ),
            onChanged: (value) {
              final width = double.tryParse(value);
              if (width != null && width > 0) {
                _change(() => _draft.bucketWidth = width);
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
    'Decide how your chart looks and behaves.',
    [
      TextFormField(
        initialValue: _draft.title,
        decoration: const InputDecoration(
          labelText: 'Chart title',
          border: OutlineInputBorder(),
        ),
        onChanged: (value) => _change(() => _draft.title = value),
      ),
      PreviewSelect(
        label: 'Chart type',
        value: _draft.kind,
        values: _draft.grouping == ChartGrouping.buckets
            ? [ChartKind.histogram]
            : [
                ChartKind.line,
                ChartKind.columns,
                ChartKind.stacked,
                ChartKind.pie,
              ],
        display: (value) => value.label,
        onChanged: (value) => _change(() {
          _draft.kind = value;
          if (value == ChartKind.pie) {
            _draft.grouping = ChartGrouping.period;
            _draft.statistic = ChartStatistic.mean;
          }
        }),
      ),
      InputDecorator(
        decoration: const InputDecoration(
          labelText: 'Axis',
          border: OutlineInputBorder(),
          isDense: true,
        ),
        child: Text(switch (_draft.grouping) {
          ChartGrouping.attempt => 'Solve number',
          ChartGrouping.buckets => 'Value ranges',
          ChartGrouping.period => 'Entire period',
          _ => 'Calendar period',
        }),
      ),
      PreviewSelect(
        label: 'Quick controls',
        value: _draft.quickControl,
        values: QuickControl.values,
        display: (value) => value.label,
        onChanged: (value) => _change(() {
          _draft.quickControl = value;
          _draft.quickOptions = null;
        }),
      ),
      if (_draft.quickControl == QuickControl.compare) ...[
        const PracticeSectionLabel('INITIALLY VISIBLE SERIES'),
        Wrap(
          spacing: 5,
          children: [
            for (final series in _draft.series)
              FilterChip(
                label: Text(series.label),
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
        PreviewSelect(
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
      if (_draft.kind == ChartKind.line)
        Material(
          color: Colors.transparent,
          child: SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Solve number / By day'),
            subtitle: const Text('Show axis switch on chart'),
            value: _draft.showDailySwitch,
            onChanged: (value) => _change(() => _draft.showDailySwitch = value),
          ),
        ),
    ],
  );
}
