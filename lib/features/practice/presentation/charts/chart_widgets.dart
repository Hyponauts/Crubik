import 'package:crubik/core/theme/app_theme.dart';
import 'package:crubik/features/practice/presentation/widgets/practice_panel.dart';
import 'package:flutter/material.dart';

import '../../application/charts/chart_config.dart';
import '../../application/charts/chart_data.dart';
import '../widgets/chart_inspector.dart';
import '../widgets/chart_legend.dart';
import '../widgets/history_position.dart';
import '../widgets/practice_formatters.dart';
import 'chart_plot.dart';

class ChartSelect<T> extends StatelessWidget {
  const ChartSelect({
    required this.label,
    required this.value,
    required this.values,
    required this.display,
    required this.onChanged,
    super.key,
  });

  final String label;
  final T value;
  final List<T> values;
  final String Function(T) display;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) => DropdownButtonFormField<T>(
    initialValue: values.contains(value) ? value : null,
    isExpanded: true,
    focusColor: Colors.transparent,
    decoration: chartFieldDecoration(label),
    items: [
      for (final item in values)
        DropdownMenuItem(
          value: item,
          child: Text(display(item), overflow: TextOverflow.ellipsis),
        ),
    ],
    onChanged: (item) {
      if (item != null) onChanged(item);
    },
  );
}

InputDecoration chartFieldDecoration(String label) => InputDecoration(
  labelText: label,
  isDense: true,
  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
  border: OutlineInputBorder(borderRadius: BorderRadius.circular(9)),
  focusedBorder: OutlineInputBorder(
    borderRadius: BorderRadius.circular(9),
    borderSide: const BorderSide(color: CrubikColors.primaryAccent, width: 1.5),
  ),
);

class FieldPair extends StatelessWidget {
  const FieldPair(this.first, this.second, {super.key});
  final Widget first;
  final Widget second;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      if (constraints.maxWidth < MediaQuery.textScalerOf(context).scale(300)) {
        return Column(children: [first, const SizedBox(height: 10), second]);
      }
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: first),
          const SizedBox(width: 10),
          Expanded(child: second),
        ],
      );
    },
  );
}

Future<ChartRange?> pickChartRange(
  BuildContext context,
  ChartRange current, {
  required bool allowDashboard,
  required ChartData data,
}) => showDialog<ChartRange>(
  context: context,
  useRootNavigator: false,
  builder: (context) => _RangeDialog(
    current: current,
    allowDashboard: allowDashboard,
    data: data,
  ),
);

class _RangeDialog extends StatefulWidget {
  const _RangeDialog({
    required this.current,
    required this.allowDashboard,
    required this.data,
  });
  final ChartRange current;
  final bool allowDashboard;
  final ChartData data;

  @override
  State<_RangeDialog> createState() => _RangeDialogState();
}

class _RangeDialogState extends State<_RangeDialog> {
  late ChartRange _draft = widget.current;
  int _presetRevision = 0;

  void _set(ChartRange range, {bool preset = false}) => setState(() {
    _draft = range;
    if (preset) _presetRevision++;
  });

  bool _matchesPreset(ChartRange preset) {
    final from = _draft.from;
    if (_draft.to.kind != RangeBoundKind.now || from.kind != preset.from.kind) {
      return false;
    }
    return switch (from.kind) {
      RangeBoundKind.relative =>
        from.count == preset.from.count && from.unit == preset.from.unit,
      RangeBoundKind.recent => from.count == preset.from.count,
      RangeBoundKind.first => true,
      _ => false,
    };
  }

  bool _validBound(RangeBound bound) => switch (bound.kind) {
    RangeBoundKind.date => bound.date != null,
    RangeBoundKind.solve =>
      bound.count > 0 && bound.count <= widget.data.solves.length,
    RangeBoundKind.relative ||
    RangeBoundKind.recent => bound.count > 0 && bound.count <= 10000,
    _ => true,
  };

  @override
  Widget build(BuildContext context) {
    final resolved = widget.data.resolveRange(_draft);
    final valid =
        _draft.inheritsDashboard ||
        (_validBound(_draft.from) &&
            _validBound(_draft.to) &&
            resolved.start.isBefore(resolved.end) &&
            (widget.data.solves.isEmpty ||
                resolved.minPosition <= resolved.maxPosition));
    return AlertDialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      title: Text(widget.allowDashboard ? 'Chart period' : 'Dashboard period'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (widget.allowDashboard)
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Use dashboard period'),
                  value: _draft.inheritsDashboard,
                  onChanged: (value) => _set(
                    ChartRange(
                      from: _draft.from,
                      to: _draft.to,
                      inheritsDashboard: value,
                    ),
                  ),
                ),
              if (!_draft.inheritsDashboard) ...[
                const PracticeSectionLabel('PRESETS'),
                const SizedBox(height: 6),
                LayoutBuilder(
                  builder: (context, constraints) {
                    final width =
                        constraints.maxWidth <
                            MediaQuery.textScalerOf(context).scale(290)
                        ? constraints.maxWidth
                        : (constraints.maxWidth - 8) / 2;
                    return Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final (label, range) in [
                          (
                            '1 day',
                            const ChartRange(
                              from: RangeBound.relative(1, RelativeUnit.days),
                            ),
                          ),
                          (
                            '1 week',
                            const ChartRange(
                              from: RangeBound.relative(1, RelativeUnit.weeks),
                            ),
                          ),
                          (
                            '30 days',
                            const ChartRange(
                              from: RangeBound.relative(30, RelativeUnit.days),
                            ),
                          ),
                          ('12 months', const ChartRange.lastYear()),
                          (
                            '1000 solves',
                            const ChartRange(
                              from: RangeBound(
                                RangeBoundKind.recent,
                                count: 1000,
                              ),
                            ),
                          ),
                          (
                            'All time',
                            const ChartRange(from: RangeBound.first()),
                          ),
                        ])
                          SizedBox(
                            width: width,
                            child: ChoiceChip(
                              label: Text(label, textAlign: TextAlign.center),
                              selected: _matchesPreset(range),
                              showCheckmark: false,
                              onSelected: (_) => _set(range, preset: true),
                            ),
                          ),
                      ],
                    );
                  },
                ),
                const SizedBox(height: 12),
                _RangeBoundEditor(
                  key: ValueKey('from-$_presetRevision'),
                  label: 'FROM',
                  bound: _draft.from,
                  data: widget.data,
                  from: true,
                  onChanged: (bound) =>
                      _set(ChartRange(from: bound, to: _draft.to)),
                ),
                const SizedBox(height: 10),
                _RangeBoundEditor(
                  key: ValueKey('to-$_presetRevision'),
                  label: 'TO',
                  bound: _draft.to,
                  data: widget.data,
                  from: false,
                  onChanged: (bound) =>
                      _set(ChartRange(from: _draft.from, to: bound)),
                ),
                const SizedBox(height: 12),
                Text(
                  valid
                      ? '${shortDate(resolved.start)}.${resolved.start.year} → ${shortDate(resolved.end.subtract(const Duration(days: 1)))}.${resolved.end.subtract(const Duration(days: 1)).year}'
                      : 'Choose a valid range: start must not be after end.',
                  style: TextStyle(
                    color: valid ? CrubikColors.muted : CrubikColors.warning,
                    fontSize: 12,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('CANCEL'),
        ),
        FilledButton(
          onPressed: valid ? () => Navigator.pop(context, _draft) : null,
          child: const Text('APPLY'),
        ),
      ],
    );
  }
}

class _RangeBoundEditor extends StatelessWidget {
  const _RangeBoundEditor({
    required this.label,
    required this.bound,
    required this.data,
    required this.from,
    required this.onChanged,
    super.key,
  });
  final String label;
  final RangeBound bound;
  final ChartData data;
  final bool from;
  final ValueChanged<RangeBound> onChanged;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      border: Border.all(color: CrubikColors.border),
      borderRadius: BorderRadius.circular(12),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PracticeSectionLabel(label),
        const SizedBox(height: 8),
        ChartSelect(
          label: 'Boundary',
          value: bound.kind,
          values: RangeBoundKind.values
              .where(
                (kind) =>
                    (from || kind != RangeBoundKind.recent) &&
                    (data.solves.isNotEmpty || kind != RangeBoundKind.solve),
              )
              .toList(),
          display: (kind) => kind.label,
          onChanged: (kind) => onChanged(
            RangeBound(
              kind,
              date: bound.date ?? (from ? data.firstDate : data.referenceDate),
              count: kind == RangeBoundKind.solve
                  ? (from ? 1 : data.solves.length)
                  : kind == RangeBoundKind.recent
                  ? 1000
                  : 1,
              unit: bound.unit,
            ),
          ),
        ),
        if (bound.kind == RangeBoundKind.date) ...[
          const SizedBox(height: 16),
          OutlinedButton.icon(
            icon: const Icon(Icons.calendar_today_outlined, size: 17),
            label: Text(bound.label),
            onPressed: () async {
              final today = data.referenceDate;
              final earliest = DateTime(data.firstDate.year - 10);
              final date = await showDatePicker(
                context: context,
                initialDate: bound.date ?? today,
                firstDate: earliest,
                lastDate: DateTime(today.year + 1),
                useRootNavigator: false,
              );
              if (context.mounted && date != null) {
                onChanged(RangeBound(RangeBoundKind.date, date: date));
              }
            },
          ),
        ],
        if ([
          RangeBoundKind.solve,
          RangeBoundKind.recent,
          RangeBoundKind.relative,
        ].contains(bound.kind)) ...[
          const SizedBox(height: 16),
          if (bound.kind == RangeBoundKind.relative)
            FieldPair(
              _countField(),
              ChartSelect(
                label: 'Unit',
                value: bound.unit,
                values: RelativeUnit.values,
                display: (unit) => unit.ago(bound.count),
                onChanged: (unit) => onChanged(
                  RangeBound(bound.kind, count: bound.count, unit: unit),
                ),
              ),
            )
          else
            _countField(),
        ],
      ],
    ),
  );

  Widget _countField() => TextFormField(
    key: ValueKey(bound.kind),
    initialValue: '${bound.count}',
    keyboardType: TextInputType.number,
    decoration: chartFieldDecoration(
      bound.kind == RangeBoundKind.solve
          ? 'Solve # (1–${data.solves.length})'
          : 'Count',
    ),
    onChanged: (value) => onChanged(
      RangeBound(bound.kind, count: int.tryParse(value) ?? 0, unit: bound.unit),
    ),
  );
}

class ChartPanel extends StatefulWidget {
  const ChartPanel({
    required this.chart,
    required this.data,
    required this.range,
    required this.onChanged,
    this.onEdit,
    this.onRemove,
    this.onOpenResult,
    this.height = 250,
    this.alignPlot = false,
    super.key,
  });

  final ChartDefinition chart;
  final ChartData data;
  final ChartRange range;
  final VoidCallback onChanged;
  final VoidCallback? onEdit;
  final VoidCallback? onRemove;
  final ValueChanged<ChartResult>? onOpenResult;
  final double height;
  final bool alignPlot;

  @override
  State<ChartPanel> createState() => _ChartPanelState();
}

class _ChartPanelState extends State<ChartPanel> {
  ChartDefinition get chart => widget.chart;
  ChartData get data => widget.data;
  late Future<void> _evidence;
  (ChartData, ChartRange, Set<ChartSource>)? _evidenceScope;

  void _updateEvidence() {
    final range = chart.range.inheritsDashboard ? widget.range : chart.range;
    final sources = data.needsStepData(chart)
        ? chart.series
              .where((item) => item.visible)
              .map((item) => item.source)
              .toSet()
        : <ChartSource>{};
    final previous = _evidenceScope;
    if (previous != null &&
        previous.$1 == data &&
        previous.$2 == range &&
        previous.$3.length == sources.length &&
        previous.$3.containsAll(sources)) {
      return;
    }
    _evidenceScope = (data, range, sources);
    _evidence = data.loadStepData(chart, widget.range);
  }

  @override
  Widget build(BuildContext context) {
    _updateEvidence();
    return FutureBuilder<void>(
      future: _evidence,
      builder: (context, snapshot) => snapshot.hasError
          ? SizedBox(
              height: widget.height,
              child: Center(
                child: TextButton.icon(
                  icon: const Icon(Icons.refresh),
                  label: const Text('Retry loading step data'),
                  onPressed: () => setState(() => _evidenceScope = null),
                ),
              ),
            )
          : _buildChart(
              context,
              loading:
                  _evidenceScope!.$3.isNotEmpty &&
                  snapshot.connectionState != ConnectionState.done,
            ),
    );
  }

  String _emptyMessage() {
    if (data.solves.isEmpty) return 'No solves in this session yet.';
    if (!chart.series.any((item) => item.visible)) {
      return 'Select a series in the legend.';
    }
    final range = data.resolveRange(
      chart.range.inheritsDashboard ? widget.range : chart.range,
    );
    final attempts = data.results[ChartSource.single]!.where(
      (item) =>
          item.position >= range.minPosition &&
          item.position <= range.maxPosition &&
          !item.date.isBefore(range.start) &&
          item.date.isBefore(range.end),
    );
    if (attempts.isEmpty) {
      return 'No solves in this period. Try a wider period.';
    }
    if (data.needsStepData(chart) &&
        !attempts.any(
          (item) =>
              item.anchor.hasRecording || item.anchor.hasUsableStepAnalysis,
        )) {
      return 'No step telemetry in this period.';
    }
    if (chart.filters.isNotEmpty ||
        chart.series.any((item) => item.filters.isNotEmpty)) {
      return 'No matching values. Check the filters and data availability.';
    }
    return 'No values for this metric in the selected period.';
  }

  Widget _buildChart(BuildContext context, {required bool loading}) {
    final problem = chart.compatibilityIssue;
    final plot = problem == null && !loading
        ? data.evaluate(chart, widget.range)
        : PlotData(
            labels: const [],
            series: const [],
            unit: '',
            grouping: chart.grouping.label,
          );

    final isTrend =
        chart.supportsDailySwitch &&
        chart.showDailySwitch &&
        chart.quickControl != QuickControl.grouping;
    final quickValues = chart
        .quickValues(data.segments)
        .where((value) => chart.quickOptions?.contains(value) ?? true);
    return PracticePanel(
      padding: const EdgeInsets.fromLTRB(
        PracticePanel.compactInset,
        0,
        PracticePanel.compactInset,
        PracticePanel.compactInset,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(
                    top: PracticePanel.compactInset,
                    bottom: 10,
                  ),
                  child: Text(
                    chart.title.toUpperCase(),
                    style: Theme.of(context).textTheme.labelLarge?.copyWith(
                      color: CrubikColors.muted,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 1.1,
                    ),
                  ),
                ),
              ),
              if (quickValues.isNotEmpty || isTrend)
                PopupMenuButton<String>(
                  key: ValueKey('quick-${chart.title}'),
                  tooltip: 'Quick chart settings',
                  child: const SizedBox.square(
                    dimension: 40,
                    child: Icon(Icons.tune, size: 19),
                  ),
                  itemBuilder: (_) => [
                    if (isTrend) ...[
                      CheckedPopupMenuItem(
                        value: 'axis:solve',
                        checked: chart.grouping == ChartGrouping.attempt,
                        child: const Text('By solve'),
                      ),
                      CheckedPopupMenuItem(
                        value: 'axis:day',
                        checked: chart.grouping == ChartGrouping.day,
                        child: const Text('By day'),
                      ),
                    ],
                    if (isTrend && quickValues.isNotEmpty)
                      const PopupMenuDivider(),
                    for (final value in quickValues)
                      CheckedPopupMenuItem(
                        value: 'quick:$value',
                        checked: chart.currentQuickValue == value,
                        child: Text(value),
                      ),
                  ],
                  onSelected: (value) {
                    void apply(ChartDefinition chart) {
                      if (value.startsWith('axis:')) {
                        chart.setGrouping(
                          value == 'axis:solve'
                              ? ChartGrouping.attempt
                              : ChartGrouping.day,
                        );
                      } else {
                        chart.selectQuickValue(value.substring(6));
                      }
                    }

                    final candidate = chart.copy();
                    apply(candidate);
                    if (!candidate.isValidConfiguration) return;
                    apply(chart);
                    widget.onChanged();
                  },
                ),
              if (widget.onEdit != null || widget.onRemove != null)
                PopupMenuButton<String>(
                  tooltip: 'Chart actions',
                  child: const SizedBox.square(
                    dimension: 40,
                    child: Icon(Icons.more_vert, size: 20),
                  ),
                  itemBuilder: (_) => [
                    if (widget.onEdit != null)
                      const PopupMenuItem(
                        value: 'edit',
                        child: ListTile(
                          dense: true,
                          leading: Icon(Icons.edit_outlined),
                          title: Text('Edit chart'),
                        ),
                      ),
                    if (widget.onRemove != null)
                      const PopupMenuItem(
                        value: 'remove',
                        child: ListTile(
                          dense: true,
                          leading: Icon(Icons.delete_outline),
                          title: Text('Remove chart'),
                        ),
                      ),
                  ],
                  onSelected: (action) {
                    if (action == 'edit') {
                      widget.onEdit?.call();
                    } else {
                      widget.onRemove?.call();
                    }
                  },
                ),
            ],
          ),
          if (!chart.range.inheritsDashboard)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text(
                chart.range.label,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: CrubikColors.secondaryAccent,
                ),
              ),
            ),
          if (chart.quickControl == QuickControl.compare)
            ChartLegend(
              items: [
                for (var index = 0; index < chart.series.length; index++)
                  (
                    label: chart.seriesName(index),
                    color: plotColor(chart.colorIndexFor(index)),
                  ),
              ],
              isVisible: (index) => chart.series[index].visible,
              onToggle: (index) {
                if (!chart.isValidConfiguration) return;
                final series = chart.series[index];
                series.visible = !series.visible;
                widget.onChanged();
              },
            )
          else if (plot.series.length > 1)
            ChartLegend(
              items: [
                for (final series in plot.series)
                  (label: series.label, color: plotColor(series.colorIndex)),
              ],
            ),
          if (widget.alignPlot) const Spacer(),
          const SizedBox(height: 4),
          if (problem != null)
            SizedBox(
              height: widget.height,
              child: Center(
                child: Text(
                  problem,
                  style: const TextStyle(color: CrubikColors.warning),
                ),
              ),
            )
          else if (loading)
            SizedBox(
              height: widget.height,
              child: const Center(child: Text('Loading step data…')),
            )
          else
            SizedBox(
              height: widget.height,
              child: ChartInspector(
                key: ObjectKey(plot),
                builder: (show, hide, selected) => ChartPlot(
                  selected: selected,
                  key: ValueKey('plot-${chart.title}'),
                  data: plot,
                  emptyMessage: plot.grouping.startsWith('Fixed · More')
                      ? 'Increase the bucket width to show the full distribution.'
                      : plot.isEmpty
                      ? _emptyMessage()
                      : '',
                  kind: chart.kind,
                  height: widget.height,
                  onMiss: hide,
                  onPoint: (series, point) => show(
                    chart.kind == ChartKind.pie ? series : point,
                    _details(plot, series, point),
                  ),
                ),
              ),
            ),
          Row(
            children: [
              Expanded(
                child: Text(
                  [
                    if (isTrend)
                      chart.grouping == ChartGrouping.attempt
                          ? 'By solve'
                          : 'By day'
                    else
                      plot.grouping,
                    if (quickValues.isNotEmpty &&
                        chart.quickControl != QuickControl.grouping)
                      chart.currentQuickValue,
                  ].join(' · '),
                  style: Theme.of(
                    context,
                  ).textTheme.bodySmall?.copyWith(color: CrubikColors.muted),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  ChartDetails _details(PlotData plot, int selected, int point) {
    final parts = chart.kind == ChartKind.pie
        ? [plot.series[selected]]
        : plot.series;
    final results = <(ChartSource, String), ChartResult>{};
    for (final part in parts) {
      for (final result in part.contributors[point]) {
        results[(result.source, result.anchor.id)] = result;
      }
    }
    final members = results.values.toList()
      ..sort((a, b) => b.position.compareTo(a.position));
    String format(double? value) {
      if (value == null) return '—';
      final precision =
          [
                'results',
                'attempts',
                'turns',
                'steps',
                'regrips',
              ].contains(plot.unit) &&
              value == value.roundToDouble()
          ? 0
          : 2;
      return '${value.toStringAsFixed(precision)} ${plot.unit}';
    }

    final stacked = chart.kind == ChartKind.stacked;
    final total = parts.fold<double>(
      0,
      (sum, part) => sum + (part.values[point] ?? 0),
    );
    return ChartDetails(
      title: plot.weekRanges.isNotEmpty
          ? plot.weekRanges[point]
          : plot.bucketRanges.isEmpty
          ? plot.labels[point]
          : '${plot.bucketRanges[point]} ${chart.series.first.metric.unit}',
      total: stacked && parts.every((part) => part.values[point] != null)
          ? format(total)
          : null,
      rows: [
        for (final part in parts)
          ChartReading(
            label: part.label,
            value: part.values[point] == null
                ? part.contributors[point].lastOrNull?.time == null
                      ? part.contributors[point].lastOrNull?.resultLabel ?? '—'
                      : '—'
                : format(part.values[point]),
            color: plotColor(part.colorIndex),
            share: stacked && total > 0 && part.values[point] != null
                ? '${(100 * part.values[point]! / total).toStringAsFixed(1)}%'
                : null,
          ),
      ],
      breakdown:
          stacked && parts.where((p) => (p.values[point] ?? 0) > 0).length > 1
          ? BreakdownPie(
              values: [for (final part in parts) part.values[point] ?? 0],
              colors: [for (final part in parts) plotColor(part.colorIndex)],
            )
          : null,
      memberCount: members.length,
      memberBuilder: (context, index) {
        final member = members[index];
        return HistoryResultRow(
          onTap: widget.onOpenResult == null
              ? null
              : () {
                  ChartInspector.dismiss(context);
                  widget.onOpenResult!(member);
                },
          position: Text(
            member.label,
            style: Theme.of(context).textTheme.labelMedium,
          ),
          date: Text(
            formatSolveDateTime(member.date, includeYear: false),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.labelSmall,
          ),
          result: member.average == null
              ? formatSolveResult(member.anchor)
              : member.average!.elapsed == null
              ? member.resultLabel
              : formatPracticeDuration(member.average!.elapsed!),
        );
      },
    );
  }
}
