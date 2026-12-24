import 'dart:async';

import 'package:crubik/core/theme/app_theme.dart';
import 'package:crubik/features/practice/application/charts/chart_config.dart';
import 'package:crubik/features/practice/application/charts/chart_data.dart';
import 'package:crubik/features/practice/application/charts/dashboard_preferences.dart';
import 'package:crubik/features/practice/application/charts/dashboard_settings.dart';
import 'package:crubik/features/practice/application/practice_controller.dart';
import 'package:crubik/features/practice/domain/solve_method.dart';
import 'package:crubik/features/practice/presentation/sessions_view.dart';
import 'package:crubik/features/practice/presentation/widgets/practice_panel.dart';
import 'package:crubik/features/practice/presentation/widgets/solve_analysis_panel.dart';
import 'package:flutter/material.dart';

import 'chart_editor.dart';
import 'chart_widgets.dart';

class AnalyzeView extends StatefulWidget {
  const AnalyzeView({
    required this.practice,
    required this.mobile,
    required this.settings,
    this.startsInHistory = false,
    this.initialChart,
    super.key,
  });

  final PracticeController practice;
  final bool mobile;
  final DashboardSettings settings;
  final bool startsInHistory;
  final ChartDefinition? initialChart;

  @override
  State<AnalyzeView> createState() => _AnalyzeViewState();
}

class _AnalyzeViewState extends State<AnalyzeView> {
  late final _settingsLoad = widget.settings.load();
  DashboardPreferences get _preferences => widget.settings.preferences;
  bool _editingShared = false;
  final _dashboardScroll = ScrollController();
  ChartData? _data;
  String? _dataSession;
  int? _dataRevision;
  SolveMethodConfig? _dataMethod;
  ChartDefinition? _editor;
  int? _editIndex;
  ChartResult? _focusedResult;
  late bool _history = widget.startsInHistory;
  late bool _visitedCharts = !_history;
  late bool _visitedHistory = _history;
  String get _session => widget.practice.selectedSession.id;
  DashboardProfile get _profile =>
      _preferences.profile(_session, editShared: _editingShared);
  bool get _hasOverride => _preferences.overrides.containsKey(_session);
  List<ChartDefinition> get _charts => _profile.charts;
  ChartRange get _range => _profile.range;

  void _save(VoidCallback change) {
    setState(change);
    unawaited(_saveSettings());
  }

  Future<void> _saveSettings() async {
    try {
      await widget.settings.save();
    } on Object {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('Dashboard settings could not be saved'),
          action: SnackBarAction(label: 'Retry', onPressed: _saveSettings),
        ),
      );
    }
  }

  @override
  void initState() {
    super.initState();
    _editor = widget.initialChart;
  }

  @override
  void dispose() {
    _data?.dispose();
    _dashboardScroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.settings.isLoaded) {
      return FutureBuilder<void>(
        future: _settingsLoad,
        builder: (context, _) => widget.settings.isLoaded
            ? _buildAnalyze()
            : const Center(child: CircularProgressIndicator()),
      );
    }
    return _buildAnalyze();
  }

  Widget _buildAnalyze() {
    final method = widget.practice.selectedSession.method;
    if (_dataSession != _session ||
        _dataRevision != widget.practice.historyRevision ||
        _dataMethod?.matches(method) != true) {
      if (_dataSession != _session) {
        _editingShared = false;
        _focusedResult = null;
        if (_dataSession != null) {
          _editor = null;
          _editIndex = null;
        }
      }
      _data?.dispose();
      _data = ChartData(widget.practice);
      _dataSession = _session;
      _dataRevision = widget.practice.historyRevision;
      _dataMethod = method;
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
                    onSave: (chart) => _save(() {
                      if (_editIndex == null) {
                        _charts.insert(0, chart);
                        WidgetsBinding.instance.addPostFrameCallback((_) {
                          if (mounted && _dashboardScroll.hasClients) {
                            _dashboardScroll.jumpTo(0);
                          }
                        });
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
                        exportLabel: widget.mobile
                            ? 'EXPORT SESSION'
                            : 'COPY SESSION JSON',
                        showSessionControl: !widget.mobile,
                      ),
                      const SizedBox(height: 5),
                      _navigation(),
                      const SizedBox(height: 10),
                      Expanded(
                        child: IndexedStack(
                          index: _history ? 1 : 0,
                          children: [
                            if (_visitedCharts)
                              _dashboard(data)
                            else
                              const SizedBox.shrink(),
                            if (_visitedHistory)
                              _historyContent(data)
                            else
                              const SizedBox.shrink(),
                          ],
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
            onTap: () => setState(() {
              _history = history;
              if (history) {
                _visitedHistory = true;
              } else {
                _visitedCharts = true;
              }
            }),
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

  Widget _dashboard(ChartData data) => Column(
    children: [
      if (_editingShared || _hasOverride)
        Row(
          children: [
            Expanded(
              child: Text(
                _editingShared
                    ? 'EDITING SHARED DASHBOARD'
                    : 'SESSION DASHBOARD · ${widget.practice.selectedSession.name}',
                style: const TextStyle(
                  color: CrubikColors.muted,
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            if (_editingShared)
              TextButton(
                onPressed: () => setState(() => _editingShared = false),
                child: const Text('DONE'),
              ),
          ],
        ),
      Row(
        children: [
          Expanded(
            child: OutlinedButton.icon(
              key: const Key('dashboard-period'),
              onPressed: () async {
                final next = await pickChartRange(
                  context,
                  _range,
                  allowDashboard: false,
                  data: data,
                );
                if (mounted && next != null) _save(() => _profile.range = next);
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
        ],
      ),
      const SizedBox(height: 6),
      Expanded(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final columns =
                !_profile.singleColumn && constraints.maxWidth >= 700 ? 2 : 1;
            final width = (constraints.maxWidth - (columns - 1) * 12) / columns;
            final rowCount = (_charts.length / columns).ceil();
            return ListView.builder(
              key: const PageStorageKey('charts-dashboard-scroll'),
              controller: _dashboardScroll,
              itemCount: (rowCount == 0 ? 1 : rowCount) + 1,
              itemBuilder: (context, row) {
                if (row == 0 && _charts.isEmpty) {
                  return const PracticePanel(
                    child: Padding(
                      padding: EdgeInsets.all(18),
                      child: Text(
                        'No charts yet. Use Explore to create one.',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  );
                }
                if (row < rowCount) {
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Wrap(
                      spacing: 12,
                      children: [
                        for (
                          var index = row * columns;
                          index < (row + 1) * columns && index < _charts.length;
                          index++
                        )
                          SizedBox(
                            width: width,
                            child: ChartPanel(
                              key: ObjectKey(_charts[index]),
                              chart: _charts[index],
                              data: data,
                              range: _range,
                              height: columns == 2 ? 270 : 250,
                              onChanged: () => _save(() {}),
                              onEdit: () => setState(() {
                                _editIndex = index;
                                _editor = _charts[index];
                              }),
                              onRemove: () => _confirmRemove(_charts[index]),
                              onOpenResult: _openResult,
                            ),
                          ),
                      ],
                    ),
                  );
                }
                return Padding(
                  padding: const EdgeInsets.only(top: 2, bottom: 6),
                  child: Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          key: const Key('dashboard-layout'),
                          icon: const Icon(
                            Icons.dashboard_customize_outlined,
                            size: 19,
                          ),
                          label: const Text('SETTINGS'),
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
                            _editor = ChartDefinition(
                              title: 'New chart',
                              series: [ChartSeries()],
                            );
                          }),
                        ),
                      ),
                    ],
                  ),
                );
              },
            );
          },
        ),
      ),
    ],
  );

  void _openResult(ChartResult result) => setState(() {
    _focusedResult = result;
    _history = true;
    _visitedHistory = true;
  });

  Widget _historyContent(ChartData data) {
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

  Future<void> _confirmRemove(ChartDefinition chart) async {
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
    if (remove == true && mounted) _save(() => _charts.remove(chart));
  }

  Future<void> _editLayout() async {
    await showDialog<void>(
      context: context,
      useRootNavigator: false,
      builder: (context) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: const Text('Dashboard settings'),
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
                    _editingShared || !_hasOverride
                        ? 'Editing the shared dashboard'
                        : 'Editing ${widget.practice.selectedSession.name} only',
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'The shared profile is used by every session without an override. Each override has its own period, chart order and choices.',
                    style: TextStyle(color: CrubikColors.muted, fontSize: 12),
                  ),
                  if (!_hasOverride)
                    OutlinedButton(
                      onPressed: () {
                        _save(() {
                          _preferences.customize(_session);
                          _editingShared = false;
                        });
                        update(() {});
                      },
                      child: const Text(
                        'CUSTOMIZE FOR THIS SESSION',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  if (_hasOverride && !_editingShared)
                    OutlinedButton(
                      onPressed: () {
                        Navigator.pop(context);
                        setState(() => _editingShared = true);
                      },
                      child: const Text('EDIT SHARED DASHBOARD'),
                    ),
                  if (_hasOverride && _editingShared)
                    OutlinedButton(
                      onPressed: () {
                        Navigator.pop(context);
                        setState(() => _editingShared = false);
                      },
                      child: const Text('RETURN TO SESSION DASHBOARD'),
                    ),
                  if (_hasOverride)
                    TextButton(
                      onPressed: () async {
                        if (!await _confirmSettingsReset(
                          context,
                          'Use shared dashboard?',
                          'Discard only the dashboard override for this session? Its solves and the shared dashboard remain unchanged.',
                        )) {
                          return;
                        }
                        if (mounted && context.mounted) {
                          _save(() {
                            _preferences.useShared(_session);
                            _editingShared = false;
                          });
                          update(() {});
                        }
                      },
                      child: const Text('USE SHARED DASHBOARD'),
                    ),
                  TextButton(
                    onPressed: () async {
                      if (!await _confirmSettingsReset(
                        context,
                        'Reset shared dashboard?',
                        'Restore the default charts, period, layout and quick settings. Session overrides and solve history are unchanged.',
                      )) {
                        return;
                      }
                      if (mounted && context.mounted) {
                        _save(_preferences.resetShared);
                        update(() {});
                      }
                    },
                    child: const Text('RESET SHARED TO DEFAULTS'),
                  ),
                  const Divider(),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Single column'),
                    subtitle: const Text('On wider screens'),
                    value: _profile.singleColumn,
                    onChanged: (value) {
                      _save(() => _profile.singleColumn = value);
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
                      _save(() {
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
                                    _save(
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
                                    _save(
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

  Future<bool> _confirmSettingsReset(
    BuildContext context,
    String title,
    String message,
  ) async =>
      await showDialog<bool>(
        context: context,
        useRootNavigator: false,
        builder: (context) => AlertDialog(
          title: Text(title),
          content: Text(message),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('CANCEL'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('CONFIRM'),
            ),
          ],
        ),
      ) ??
      false;
}
