import 'package:crubik/core/theme/app_theme.dart';
import 'package:crubik/features/practice/application/practice_controller.dart';
import 'package:crubik/features/practice/presentation/sessions_view.dart';
import 'package:crubik/features/practice/presentation/widgets/practice_panel.dart';
import 'package:crubik/features/practice/presentation/widgets/solve_analysis_panel.dart';
import 'package:flutter/material.dart';

import 'chart_config.dart';
import 'chart_data.dart';
import 'chart_editor.dart';
import 'chart_widgets.dart';

enum ChartsStory {
  dashboard,
  explore,
  filtered,
  buckets,
  history,
  noTelemetry,
  empty,
}

class ChartsPreview extends StatefulWidget {
  const ChartsPreview({
    required this.practice,
    required this.mobile,
    required this.story,
    super.key,
  });

  final PracticeController practice;
  final bool mobile;
  final ChartsStory story;

  @override
  State<ChartsPreview> createState() => _ChartsPreviewState();
}

class _ChartsPreviewState extends State<ChartsPreview> {
  final _sharedCharts = defaultCharts();
  final _overrides = <String, List<PreviewChart>>{};
  final _dashboardScroll = ScrollController();
  PreviewRange _range = const PreviewRange(RangeKind.year);
  PreviewChartData? _data;
  String? _dataSession;
  int? _dataRevision;
  PreviewChart? _editor;
  int? _editIndex;
  PreviewResult? _focusedResult;
  var _history = false;
  var _singleColumn = false;

  String get _session => widget.practice.selectedSession.id;
  List<PreviewChart> get _charts => _overrides[_session] ?? _sharedCharts;

  @override
  void initState() {
    super.initState();
    _history = widget.story == ChartsStory.history;
    _editor = switch (widget.story) {
      ChartsStory.explore => trendChart(ChartMetric.time),
      ChartsStory.filtered => comparisonChart(),
      ChartsStory.buckets => defaultCharts()[1],
      _ => null,
    };
  }

  @override
  void dispose() {
    _dashboardScroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_dataSession != _session ||
        _dataRevision != widget.practice.historyRevision) {
      _data = PreviewChartData(widget.practice);
      _dataSession = _session;
      _dataRevision = widget.practice.historyRevision;
    }
    final data = _data!;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          widget.mobile ? 12 : 22,
          8,
          widget.mobile ? 12 : 22,
          10,
        ),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1200),
            child: _editor != null
                ? ChartEditor(
                    key: ObjectKey(_editor),
                    initial: _editor!,
                    data: data,
                    range: _range,
                    editing: _editIndex != null,
                    onCancel: () => setState(() {
                      _editor = null;
                      _editIndex = null;
                    }),
                    onSave: (chart) => setState(() {
                      if (_editIndex == null) {
                        _charts.add(chart);
                      } else {
                        _charts[_editIndex!] = chart;
                      }
                      _editor = null;
                      _editIndex = null;
                    }),
                  )
                : Column(
                    children: [
                      AnalyzeHeader(
                        practice: widget.practice,
                        exportLabel: 'EXPORT SESSION',
                        showSessionControl: !widget.mobile,
                      ),
                      const SizedBox(height: 5),
                      _navigation(),
                      const SizedBox(height: 10),
                      Expanded(
                        child: IndexedStack(
                          index: _history ? 1 : 0,
                          children: [_dashboard(data), _historyContent(data)],
                        ),
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }

  Widget _navigation() => Row(
    children: [
      for (final (label, history, icon) in [
        ('CHARTS', false, Icons.bar_chart_rounded),
        ('HISTORY', true, Icons.history),
      ])
        Expanded(
          child: InkWell(
            key: Key('charts-section-$label'),
            onTap: () => setState(() => _history = history),
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 10),
              decoration: BoxDecoration(
                border: Border(
                  bottom: BorderSide(
                    color: _history == history
                        ? CrubikColors.primaryAccent
                        : CrubikColors.border,
                    width: _history == history ? 3 : 1,
                  ),
                ),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    icon,
                    size: 17,
                    color: _history == history
                        ? CrubikColors.primaryAccent
                        : CrubikColors.muted,
                  ),
                  const SizedBox(width: 6),
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        label,
                        style: TextStyle(
                          color: _history == history
                              ? CrubikColors.primaryAccent
                              : CrubikColors.muted,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
    ],
  );

  Widget _dashboard(PreviewChartData data) => Column(
    children: [
      Row(
        children: [
          Expanded(
            child: OutlinedButton.icon(
              key: const Key('dashboard-period'),
              onPressed: () async {
                final next = await pickPreviewRange(
                  context,
                  _range,
                  allowDashboard: false,
                  first: data.firstDate,
                  last: data.lastDate,
                );
                if (mounted && next != null) setState(() => _range = next);
              },
              icon: const Icon(Icons.date_range_outlined, size: 18),
              label: Row(
                children: [
                  Expanded(
                    child: Text(_range.label, textAlign: TextAlign.left),
                  ),
                  const Icon(Icons.expand_more, size: 18),
                ],
              ),
            ),
          ),
          const SizedBox(width: 8),
          IconButton(
            tooltip: _overrides.containsKey(_session)
                ? 'Session dashboard'
                : 'Shared dashboard',
            onPressed: _editLayout,
            icon: Icon(
              _overrides.containsKey(_session)
                  ? Icons.person_outline
                  : Icons.dashboard_customize_outlined,
              color: CrubikColors.muted,
            ),
          ),
        ],
      ),
      const SizedBox(height: 6),
      Expanded(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final columns = !_singleColumn && constraints.maxWidth >= 700
                ? 2
                : 1;
            final width = (constraints.maxWidth - (columns - 1) * 12) / columns;
            return SingleChildScrollView(
              key: const PageStorageKey('charts-dashboard-scroll'),
              controller: _dashboardScroll,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_charts.isEmpty)
                    const PracticePanel(
                      child: Padding(
                        padding: EdgeInsets.all(18),
                        child: Text(
                          'No charts yet. Use Explore to create one.',
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ),
                  Wrap(
                    runSpacing: 12,
                    spacing: 12,
                    children: [
                      for (final (index, chart) in _charts.indexed)
                        SizedBox(
                          width: width,
                          child: ChartPanel(
                            key: ObjectKey(chart),
                            chart: chart,
                            data: data,
                            range: _range,
                            height: columns == 2 ? 190 : 170,
                            onChanged: () => setState(() {}),
                            onEdit: () => setState(() {
                              _editIndex = index;
                              _editor = chart;
                            }),
                            onRemove: () => _confirmRemove(chart),
                            onOpenResult: _openResult,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          key: const Key('dashboard-layout'),
                          icon: const Icon(
                            Icons.dashboard_customize_outlined,
                            size: 19,
                          ),
                          label: const Text('EDIT LAYOUT'),
                          onPressed: _editLayout,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: FilledButton.icon(
                          key: const Key('dashboard-explore'),
                          icon: const Icon(Icons.add_chart_rounded, size: 19),
                          label: const Text('EXPLORE'),
                          onPressed: () => setState(() {
                            _editIndex = null;
                            _editor = PreviewChart(
                              title: 'New chart',
                              series: [PreviewSeries()],
                            );
                          }),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                ],
              ),
            );
          },
        ),
      ),
    ],
  );

  void _openResult(PreviewResult result) => setState(() {
    _focusedResult = result;
    _history = true;
  });

  Widget _historyContent(PreviewChartData data) {
    final result = _focusedResult;
    if (result == null) {
      return SessionsView(
        practice: widget.practice,
        mobile: widget.mobile,
        showHeader: false,
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            IconButton(
              tooltip: 'All history',
              icon: const Icon(Icons.arrow_back),
              onPressed: () => setState(() => _focusedResult = null),
            ),
            Expanded(
              child: Text(
                '${result.label} · ${shortDate(result.date)}',
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            Text(
              result.resultLabel,
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ],
        ),
        Expanded(
          child: PracticePanel(
            padding: const EdgeInsets.all(12),
            child: result.average == null
                ? SolveAnalysisPanel(
                    key: ValueKey(result.anchor.id),
                    practice: widget.practice,
                    solve: result.anchor,
                    historical: true,
                    embedded: true,
                  )
                : AverageAnalysisPanel(
                    key: ValueKey(result.average!.id),
                    practice: widget.practice,
                    average: result.average!,
                    onOpenSolve: (id) {
                      final match = data.results[ChartSource.single]!
                          .where((item) => item.anchor.id == id)
                          .firstOrNull;
                      if (match != null) _openResult(match);
                    },
                  ),
          ),
        ),
      ],
    );
  }

  Future<void> _confirmRemove(PreviewChart chart) async {
    final remove = await showDialog<bool>(
      context: context,
      useRootNavigator: false,
      builder: (context) => AlertDialog(
        title: const Text('Remove chart?'),
        content: Text(
          'Remove ${chart.title} from this dashboard? Your solve history will not change.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('CANCEL'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('REMOVE'),
          ),
        ],
      ),
    );
    if (remove == true && mounted) setState(() => _charts.remove(chart));
  }

  Future<void> _editLayout() async {
    await showDialog<void>(
      context: context,
      useRootNavigator: false,
      builder: (context) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: const Text('Dashboard layout'),
          content: SizedBox(
            width: 420,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const PracticeSectionLabel('DASHBOARD SCOPE'),
                  const SizedBox(height: 8),
                  Text(
                    _overrides.containsKey(_session)
                        ? 'Custom for ${widget.practice.selectedSession.name}'
                        : 'Shared across sessions',
                  ),
                  OutlinedButton(
                    onPressed: () {
                      setState(() {
                        if (_overrides.containsKey(_session)) {
                          _overrides.remove(_session);
                        } else {
                          _overrides[_session] = _sharedCharts
                              .map((chart) => chart.copy())
                              .toList();
                        }
                      });
                      update(() {});
                    },
                    child: Text(
                      _overrides.containsKey(_session)
                          ? 'USE SHARED DASHBOARD'
                          : 'CUSTOMIZE FOR THIS SESSION',
                      textAlign: TextAlign.center,
                    ),
                  ),
                  const Divider(),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Single column'),
                    subtitle: const Text('On wider screens'),
                    value: _singleColumn,
                    onChanged: (value) {
                      setState(() => _singleColumn = value);
                      update(() {});
                    },
                  ),
                  const PracticeSectionLabel('CHART ORDER'),
                  const SizedBox(height: 8),
                  ReorderableListView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    buildDefaultDragHandles: false,
                    itemCount: _charts.length,
                    onReorderItem: (oldIndex, newIndex) {
                      setState(() {
                        _charts.insert(newIndex, _charts.removeAt(oldIndex));
                      });
                      update(() {});
                    },
                    itemBuilder: (_, index) => ListTile(
                      key: ObjectKey(_charts[index]),
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text(_charts[index].title),
                      leading: ReorderableDragStartListener(
                        index: index,
                        child: const Icon(Icons.drag_handle),
                      ),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            tooltip: 'Move up',
                            icon: const Icon(Icons.keyboard_arrow_up),
                            onPressed: index == 0
                                ? null
                                : () {
                                    setState(
                                      () => _charts.insert(
                                        index - 1,
                                        _charts.removeAt(index),
                                      ),
                                    );
                                    update(() {});
                                  },
                          ),
                          IconButton(
                            tooltip: 'Move down',
                            icon: const Icon(Icons.keyboard_arrow_down),
                            onPressed: index == _charts.length - 1
                                ? null
                                : () {
                                    setState(
                                      () => _charts.insert(
                                        index + 1,
                                        _charts.removeAt(index),
                                      ),
                                    );
                                    update(() {});
                                  },
                          ),
                        ],
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () {
                      setState(() {
                        _charts.clear();
                        _charts.addAll(defaultCharts());
                      });
                      update(() {});
                    },
                    child: const Text('RESET DEFAULT CHARTS'),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('DONE'),
            ),
          ],
        ),
      ),
    );
  }
}
