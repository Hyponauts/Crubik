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
  required DateTime first,
  required DateTime last,
}) => showDialog<PreviewRange>(
  context: context,
  useRootNavigator: false,
  builder: (context) => _RangeDialog(
    current: current,
    allowDashboard: allowDashboard,
    first: first,
    last: last,
  ),
);

class _RangeDialog extends StatefulWidget {
  const _RangeDialog({
    required this.current,
    required this.allowDashboard,
    required this.first,
    required this.last,
  });
  final PreviewRange current;
  final bool allowDashboard;
  final DateTime first;
  final DateTime last;

  @override
  State<_RangeDialog> createState() => _RangeDialogState();
}

class _RangeDialogState extends State<_RangeDialog> {
  late RangeKind _kind = widget.current.kind;
  late final _count = TextEditingController(text: '${widget.current.count}');
  late DateTime _start = widget.current.start ?? widget.first;
  late DateTime _end = widget.current.end ?? widget.last;

  @override
  void dispose() {
    _count.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Period'),
    content: SizedBox(
      width: 320,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            PreviewSelect(
              label: 'Range',
              value: _kind,
              values: RangeKind.values
                  .where(
                    (kind) =>
                        widget.allowDashboard || kind != RangeKind.dashboard,
                  )
                  .toList(),
              display: (kind) => kind.label,
              onChanged: (kind) => setState(() => _kind = kind),
            ),
            if ([
              RangeKind.days,
              RangeKind.weeks,
              RangeKind.months,
              RangeKind.attempts,
            ].contains(_kind)) ...[
              const SizedBox(height: 12),
              TextField(
                controller: _count,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: _kind.label.replaceFirst('Last N ', 'Number of '),
                  border: const OutlineInputBorder(),
                ),
              ),
            ],
            if (_kind == RangeKind.dates) ...[
              const SizedBox(height: 12),
              OutlinedButton.icon(
                icon: const Icon(Icons.calendar_today_outlined, size: 16),
                label: Text(
                  '${shortDate(_start)}.${_start.year} – ${shortDate(_end)}.${_end.year}',
                ),
                onPressed: () async {
                  final range = await showDateRangePicker(
                    context: context,
                    firstDate: DateTime(widget.first.year - 1),
                    lastDate: DateTime(widget.last.year + 1),
                    initialDateRange: DateTimeRange(start: _start, end: _end),
                    useRootNavigator: false,
                  );
                  if (mounted && range != null) {
                    setState(() {
                      _start = range.start;
                      _end = range.end;
                    });
                  }
                },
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
        onPressed: () => Navigator.pop(
          context,
          PreviewRange(
            _kind,
            count: (int.tryParse(_count.text) ?? 30).clamp(1, 10000),
            start: _start,
            end: _end,
          ),
        ),
        child: const Text('APPLY'),
      ),
    ],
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
    final plot = chart.compatibleUnits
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
          if (chart.range.kind != RangeKind.dashboard)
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
          if (quickValues.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Wrap(
                spacing: 5,
                runSpacing: 4,
                children: [
                  for (final value in quickValues)
                    _CompactChoice(
                      label: value,
                      selected: chart.currentQuickValue == value,
                      onTap: () {
                        chart.selectQuickValue(value);
                        onChanged();
                      },
                    ),
                ],
              ),
            ),
          if (isTrend)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Wrap(
                spacing: 5,
                children: [
                  for (final group in [
                    ChartGrouping.attempt,
                    ChartGrouping.day,
                  ])
                    _CompactChoice(
                      label: group == ChartGrouping.attempt
                          ? 'Solve no.'
                          : group == ChartGrouping.day && isTrend
                          ? 'By day'
                          : group.label,
                      selected: chart.grouping == group,
                      onTap: () {
                        chart.grouping = group;
                        chart.statistic = group == ChartGrouping.attempt
                            ? ChartStatistic.observed
                            : ChartStatistic.mean;
                        onChanged();
                      },
                    ),
                ],
              ),
            ),
          const SizedBox(height: 4),
          if (!chart.compatibleUnits)
            SizedBox(
              height: height,
              child: const Center(
                child: Text(
                  'Series must share compatible units.',
                  style: TextStyle(color: CrubikColors.warning),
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
                  plot.grouping,
                  style: Theme.of(
                    context,
                  ).textTheme.bodySmall?.copyWith(color: CrubikColors.muted),
                ),
              ),
              if (!plot.isEmpty)
                const Text(
                  'Tap for details',
                  style: TextStyle(color: CrubikColors.muted, fontSize: 10),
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
        title: Text('${line.label} · ${plot.labels[point]}'),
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

class _CompactChoice extends StatelessWidget {
  const _CompactChoice({
    required this.label,
    required this.selected,
    required this.onTap,
  });
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ChoiceChip(
    label: Text(label),
    selected: selected,
    onSelected: (_) => onTap(),
    showCheckmark: false,
    visualDensity: VisualDensity.compact,
    labelStyle: TextStyle(
      fontSize: 11,
      color: selected ? CrubikColors.primaryAccent : CrubikColors.muted,
    ),
  );
}
