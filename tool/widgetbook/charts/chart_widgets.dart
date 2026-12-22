import 'package:crubik/core/theme/app_theme.dart';
import 'package:crubik/features/practice/presentation/widgets/practice_panel.dart';
import 'package:flutter/material.dart';

import 'chart_config.dart';
import 'chart_data.dart';
import 'chart_plot.dart';

class PreviewSelect<T> extends StatelessWidget {
  const PreviewSelect({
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
  Widget build(BuildContext context) => InputDecorator(
    decoration: InputDecoration(
      labelText: label,
      isDense: true,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(9)),
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
    ),
    child: DropdownButtonHideUnderline(
      child: DropdownButton<T>(
        isExpanded: true,
        value: values.contains(value) ? value : null,
        items: [
          for (final item in values)
            DropdownMenuItem(
              value: item,
              child: Text(
                display(item),
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 13),
              ),
            ),
        ],
        onChanged: (item) {
          if (item != null) onChanged(item);
        },
      ),
    ),
  );
}

class FieldPair extends StatelessWidget {
  const FieldPair(this.first, this.second, {super.key});
  final Widget first;
  final Widget second;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      if (constraints.maxWidth < 300) {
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

Future<PreviewRange?> pickPreviewRange(
  BuildContext context,
  PreviewRange current, {
  required bool allowDashboard,
  required PreviewChartData data,
}) => showDialog<PreviewRange>(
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
  final PreviewRange current;
  final bool allowDashboard;
  final PreviewChartData data;

  @override
  State<_RangeDialog> createState() => _RangeDialogState();
}

class _RangeDialogState extends State<_RangeDialog> {
  late PreviewRange _draft = widget.current;
  int _presetRevision = 0;

  void _set(PreviewRange range, {bool preset = false}) => setState(() {
    _draft = range;
    if (preset) _presetRevision++;
  });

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
                    PreviewRange(
                      from: _draft.from,
                      to: _draft.to,
                      inheritsDashboard: value,
                    ),
                  ),
                ),
              if (!_draft.inheritsDashboard) ...[
                const PracticeSectionLabel('PRESETS'),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    for (final (label, range) in [
                      (
                        '30 days',
                        const PreviewRange(
                          from: RangeBound.relative(30, RelativeUnit.days),
                        ),
                      ),
                      ('12 months', const PreviewRange.lastYear()),
                      (
                        '100 solves',
                        const PreviewRange(
                          from: RangeBound(RangeBoundKind.recent, count: 100),
                        ),
                      ),
                      (
                        'All time',
                        const PreviewRange(from: RangeBound.first()),
                      ),
                    ])
                      ActionChip(
                        label: Text(label),
                        onPressed: () => _set(range, preset: true),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                _RangeBoundEditor(
                  key: ValueKey('from-$_presetRevision'),
                  label: 'FROM',
                  bound: _draft.from,
                  data: widget.data,
                  from: true,
                  onChanged: (bound) =>
                      _set(PreviewRange(from: bound, to: _draft.to)),
                ),
                const SizedBox(height: 10),
                _RangeBoundEditor(
                  key: ValueKey('to-$_presetRevision'),
                  label: 'TO',
                  bound: _draft.to,
                  data: widget.data,
                  from: false,
                  onChanged: (bound) =>
                      _set(PreviewRange(from: _draft.from, to: bound)),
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
  final PreviewChartData data;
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
        PreviewSelect(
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
                  ? 100
                  : 1,
              unit: bound.unit,
            ),
          ),
        ),
        if (bound.kind == RangeBoundKind.date) ...[
          const SizedBox(height: 8),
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
          const SizedBox(height: 8),
          if (bound.kind == RangeBoundKind.relative)
            Row(
              children: [
                Expanded(flex: 2, child: _countField()),
                const SizedBox(width: 8),
                Expanded(
                  flex: 3,
                  child: PreviewSelect(
                    label: 'Unit',
                    value: bound.unit,
                    values: RelativeUnit.values,
                    display: (unit) => unit.name,
                    onChanged: (unit) => onChanged(
                      RangeBound(bound.kind, count: bound.count, unit: unit),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                const Text('ago'),
              ],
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
    decoration: InputDecoration(
      labelText: bound.kind == RangeBoundKind.solve
          ? 'Solve # (1–${data.solves.length})'
          : 'Count',
      isDense: true,
      border: const OutlineInputBorder(),
    ),
    onChanged: (value) => onChanged(
      RangeBound(bound.kind, count: int.tryParse(value) ?? 0, unit: bound.unit),
    ),
  );
}

class ChartPanel extends StatelessWidget {
  const ChartPanel({
    required this.chart,
    required this.data,
    required this.range,
    required this.onChanged,
    this.onEdit,
    this.onRemove,
    this.onOpenResult,
    this.height = 178,
    super.key,
  });

  final PreviewChart chart;
  final PreviewChartData data;
  final PreviewRange range;
  final VoidCallback onChanged;
  final VoidCallback? onEdit;
  final VoidCallback? onRemove;
  final ValueChanged<PreviewResult>? onOpenResult;
  final double height;

  @override
  Widget build(BuildContext context) {
    final problem = chart.compatibilityIssue;
    final plot = problem == null
        ? data.evaluate(chart, range)
        : const PlotData(
            labels: [],
            series: [],
            unit: '',
            grouping: 'Incompatible units',
          );
    final isTrend = chart.showDailySwitch;
    final quickValues = chart
        .quickValues(data.segments)
        .where((value) => chart.quickOptions?.contains(value) ?? true);
    return PracticePanel(
      padding: const EdgeInsets.fromLTRB(13, 9, 13, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  chart.title,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (quickValues.isNotEmpty || isTrend)
                PopupMenuButton<String>(
                  key: ValueKey('quick-${chart.title}'),
                  tooltip: 'Quick chart settings',
                  icon: const Icon(Icons.tune, size: 19),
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
                    if (value.startsWith('axis:')) {
                      chart.grouping = value == 'axis:solve'
                          ? ChartGrouping.attempt
                          : ChartGrouping.day;
                      chart.statistic = chart.grouping == ChartGrouping.attempt
                          ? ChartStatistic.observed
                          : ChartStatistic.mean;
                    } else {
                      chart.selectQuickValue(value.substring(6));
                    }
                    onChanged();
                  },
                ),
              if (onEdit != null || onRemove != null)
                PopupMenuButton<String>(
                  tooltip: 'Chart actions',
                  icon: const Icon(Icons.more_vert, size: 20),
                  itemBuilder: (_) => [
                    if (onEdit != null)
                      const PopupMenuItem(
                        value: 'edit',
                        child: ListTile(
                          dense: true,
                          leading: Icon(Icons.edit_outlined),
                          title: Text('Edit chart'),
                        ),
                      ),
                    if (onRemove != null)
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
                      onEdit?.call();
                    } else {
                      onRemove?.call();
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
            Wrap(
              spacing: 5,
              runSpacing: 4,
              children: [
                for (final (index, series) in chart.series.indexed)
                  _LegendChip(
                    label:
                        series.segment == 'Entire solve' &&
                            series.filters.isEmpty
                        ? series.source.label
                        : series.label,
                    color: plotColor(index),
                    selected: series.visible,
                    onSelected: () {
                      series.visible = !series.visible;
                      onChanged();
                    },
                  ),
              ],
            )
          else if (plot.series.length > 1)
            Wrap(
              spacing: 10,
              runSpacing: 4,
              children: [
                for (final series in plot.series)
                  _LegendChip(
                    label: series.label.replaceAll(' · Single', ''),
                    color: plotColor(series.colorIndex),
                    selected: true,
                  ),
              ],
            ),
          const SizedBox(height: 4),
          if (problem != null)
            SizedBox(
              height: height,
              child: Center(
                child: Text(
                  problem,
                  style: const TextStyle(color: CrubikColors.warning),
                ),
              ),
            )
          else
            PreviewPlot(
              key: ValueKey('plot-${chart.title}'),
              data: plot,
              kind: chart.kind,
              height: height,
              onPoint: (series, point) =>
                  _showContributors(context, plot, series, point),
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
                    if (quickValues.isNotEmpty) chart.currentQuickValue,
                  ].join(' · '),
                  style: Theme.of(
                    context,
                  ).textTheme.bodySmall?.copyWith(color: CrubikColors.muted),
                ),
              ),
              if (!plot.isEmpty)
                Flexible(
                  child: Text(
                    chart.kind == ChartKind.histogram
                        ? 'Swipe · tap for details'
                        : 'Tap for details',
                    textAlign: TextAlign.end,
                    style: const TextStyle(
                      color: CrubikColors.muted,
                      fontSize: 10,
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  void _showContributors(
    BuildContext context,
    PlotData plot,
    int series,
    int point,
  ) {
    final line = plot.series[series];
    final value = line.values[point];
    if (value == null) return;
    final members = line.contributors[point].reversed.toList();
    showDialog<void>(
      context: context,
      useRootNavigator: false,
      builder: (dialogContext) => AlertDialog(
        title: Text(
          '${line.label} · ${(plot.bucketRanges.isEmpty ? plot.labels : plot.bucketRanges)[point]}',
        ),
        content: SizedBox(
          width: 350,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${value.toStringAsFixed(plot.unit == 'results' ? 0 : 2)} ${plot.unit}',
                style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                  color: CrubikColors.primaryAccent,
                ),
              ),
              Text(
                '${members.length} contributing ${members.length == 1 ? 'result' : 'results'}',
              ),
              const SizedBox(height: 8),
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: members.length,
                  itemBuilder: (_, index) {
                    final member = members[index];
                    return ListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      title: Text(member.label),
                      subtitle: Text(
                        '${shortDate(member.date)}.${member.date.year}',
                      ),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(member.resultLabel),
                          const SizedBox(width: 8),
                          if (onOpenResult != null)
                            const Icon(Icons.arrow_forward, size: 16),
                        ],
                      ),
                      onTap: onOpenResult == null
                          ? null
                          : () {
                              Navigator.pop(dialogContext);
                              onOpenResult!(member);
                            },
                    );
                  },
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('CLOSE'),
          ),
        ],
      ),
    );
  }
}

class _LegendChip extends StatelessWidget {
  const _LegendChip({
    required this.label,
    required this.color,
    required this.selected,
    this.onSelected,
  });
  final String label;
  final Color color;
  final bool selected;
  final VoidCallback? onSelected;

  @override
  Widget build(BuildContext context) => Semantics(
    button: onSelected != null,
    selected: selected,
    child: InkWell(
      onTap: onSelected,
      borderRadius: BorderRadius.circular(7),
      child: Container(
        padding: EdgeInsets.symmetric(
          horizontal: onSelected == null ? 0 : 7,
          vertical: 5,
        ),
        decoration: onSelected == null
            ? null
            : BoxDecoration(
                color: selected
                    ? color.withValues(alpha: .10)
                    : Colors.transparent,
                border: Border.all(
                  color: selected
                      ? color.withValues(alpha: .5)
                      : CrubikColors.border,
                ),
                borderRadius: BorderRadius.circular(7),
              ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 7,
              height: 7,
              decoration: BoxDecoration(
                color: selected ? color : CrubikColors.muted,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 5),
            Flexible(
              child: Text(
                label,
                style: TextStyle(
                  color: selected ? CrubikColors.text : CrubikColors.muted,
                  fontSize: 11,
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
