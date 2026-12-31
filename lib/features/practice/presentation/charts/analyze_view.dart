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
import '../widgets/session_settings.dart';
import 'package:flutter/material.dart';

import 'chart_editor.dart';
import 'chart_widgets.dart';

// Owned by the practice page so switching destinations keeps unsaved work.
class ChartDrafts {
  final _bySession =
      <String, (ChartDefinition?, ChartDefinition, ChartFilterDraft)>{};
}

class AnalyzeView extends StatefulWidget {
  const AnalyzeView({
    required this.practice,
    required this.mobile,
    required this.settings,
    this.startsInHistory = false,
    this.now = DateTime.now,
    this.initialChart,
    this.drafts,
    super.key,
  });

  final PracticeController practice;
  final bool mobile;
  final DashboardSettings settings;
  final bool startsInHistory;
  final DateTime Function() now;
  final ChartDefinition? initialChart;
  final ChartDrafts? drafts;

  @override
  State<AnalyzeView> createState() => _AnalyzeViewState();
}

class _AnalyzeViewState extends State<AnalyzeView>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  Timer? _midnight;
  DateTime get _localNow => widget.now().toLocal();

  late final _sections = TabController(
    length: 2,
    vsync: this,
    initialIndex: widget.startsInHistory ? 1 : 0,
  );
  late final _historyTabs = TabController(length: 4, vsync: this);
  late Future<void> _settingsLoad = widget.settings.load();
  DashboardPreferences get _preferences => widget.settings.preferences;
  final _dashboardScroll = ScrollController();
  ChartData? _data;
  String? _dataSession;
  int? _dataRevision;
  int? _analysisRevision;
  SolveMethodConfig? _dataMethod;
  ChartDefinition? _editor;

  ChartDefinition? _pendingDraft;
  var _filterDraft = ChartFilterDraft();
  late final _drafts = (widget.drafts ?? ChartDrafts())._bySession;
  ChartDefinition? _original;
  GlobalKey<SessionsViewState> _sessions = GlobalKey();
  bool get _history => _sections.index == 1;
  late bool _visitedCharts = !_history;
  late bool _visitedHistory = _history;
  String get _session => widget.practice.selectedSession.id;
  DashboardProfile get _profile => _preferences.profile(_session);
  bool get _hasOverride => _preferences.overrides.containsKey(_session);
  List<ChartDefinition> get _charts => _profile.charts;
  ChartRange get _range => _profile.range;

  void _save(VoidCallback change) {
    if (!widget.settings.isLoaded) return;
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
    WidgetsBinding.instance.addObserver(this);
    _scheduleMidnight();
  }

  void _scheduleMidnight() {
    _midnight?.cancel();
    final now = _localNow;
    final tomorrow = DateTime(now.year, now.month, now.day + 1);
    _midnight = Timer(tomorrow.difference(now), _refreshCalendar);
  }

  void _refreshCalendar() {
    _scheduleMidnight();
    if (!DateUtils.isSameDay(_data?.referenceDate, _localNow)) {
      setState(() {});
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refreshCalendar();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _midnight?.cancel();
    _stashEditor();
    _data?.dispose();
    _dashboardScroll.dispose();
    _sections.dispose();
    _historyTabs.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.settings.isLoaded) {
      return FutureBuilder<void>(
        future: _settingsLoad,
        builder: (context, snapshot) =>
            widget.settings.isLoaded || snapshot.hasError
            ? _buildAnalyze()
            : const Center(child: CircularProgressIndicator()),
      );
    }
    return _buildAnalyze();
  }

  void _stashEditor() {
    final session = _dataSession;
    if (session != null && _editor != null && _pendingDraft != null) {
      _drafts[session] = (_original, _pendingDraft ?? _editor!, _filterDraft);
    }
  }

  Widget _buildAnalyze() {
    final method = widget.practice.selectedSession.method;
    final now = _localNow;
    if (_dataSession != _session ||
        _dataRevision != widget.practice.historyRevision ||
        _analysisRevision != widget.practice.analysisRevision ||
        !DateUtils.isSameDay(_data?.referenceDate, now) ||
        _dataMethod?.matches(method) != true) {
      if (_dataSession != _session) {
        _historyTabs.index = 0;
        _sessions = GlobalKey();
        _stashEditor();
        final resume = _drafts.remove(_session);
        if (_dataSession != null || resume != null) {
          _original = resume?.$1;
          _pendingDraft = resume?.$2;
          _editor = resume?.$2;
          _filterDraft = resume?.$3 ?? ChartFilterDraft();
        }
      }
      if (_dataSession != _session) _data?.dispose();
      _data = ChartData.refresh(
        widget.practice,
        previous: _dataSession == _session ? _data : null,
        now: now,
      );
      _dataSession = _session;
      _dataRevision = widget.practice.historyRevision;
      _analysisRevision = widget.practice.analysisRevision;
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
                    original: _original,
                    initial: _editor!,
                    filterDraft: _filterDraft,
                    onDraftChanged: (draft) => _pendingDraft = draft,
                    data: data,
                    range: _range,
                    editing: _original != null,
                    onCancel: () => setState(() {
                      _pendingDraft = null;
                      _filterDraft = ChartFilterDraft();
                      _editor = null;
                    }),
                    onSave: (chart) async {
                      final session = _session;
                      final initial = _editor;
                      final original = _original;
                      if (original != null && !_charts.contains(original)) {
                        final saveCopy = await showDialog<bool>(
                          context: context,
                          builder: (context) => AlertDialog(
                            title: const Text('Chart changed or removed'),
                            content: const Text(
                              'The original chart is no longer on this dashboard. Save your edits as a new chart?',
                            ),
                            actions: [
                              TextButton(
                                onPressed: () => Navigator.pop(context, false),
                                child: const Text('KEEP EDITING'),
                              ),
                              FilledButton(
                                onPressed: () => Navigator.pop(context, true),
                                child: const Text('SAVE AS NEW'),
                              ),
                            ],
                          ),
                        );
                        if (!mounted ||
                            saveCopy != true ||
                            session != _session ||
                            initial != _editor) {
                          return;
                        }
                      }
                      _save(() {
                        final index = original == null
                            ? -1
                            : _charts.indexOf(original);
                        if (index < 0) {
                          _charts.insert(0, chart);
                          WidgetsBinding.instance.addPostFrameCallback((_) {
                            if (mounted && _dashboardScroll.hasClients) {
                              _dashboardScroll.jumpTo(0);
                            }
                          });
                        } else {
                          _charts[index] = chart;
                        }
                        _pendingDraft = null;
                        _filterDraft = ChartFilterDraft();
                        _editor = null;
                      });
                    },
                  )
                : Column(
                    children: [
                      ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 40),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            Expanded(
                              child: SizedBox(
                                height: _inlinePeriod ? 48 : 40,
                                child: _navigation(),
                              ),
                            ),
                            if (_inlinePeriod &&
                                (_history || widget.settings.isLoaded)) ...[
                              const SizedBox(width: 12),
                              SizedBox(
                                width: 280,
                                height: 48,
                                child: _history
                                    ? HistoryTabs(
                                        controller: _historyTabs,
                                        onTap: (index) => _sessions.currentState
                                            ?.selectTab(index),
                                      )
                                    : _periodButton(data),
                              ),
                            ],
                            if (!widget.mobile) ...[
                              const SizedBox(width: 12),
                              PracticeSessionButton(
                                practice: widget.practice,
                                compact: true,
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(height: 4),
                      Expanded(
                        child: IndexedStack(
                          index: _history ? 1 : 0,
                          children: [
                            if (_visitedCharts && !widget.settings.isLoaded)
                              Center(
                                child: SingleChildScrollView(
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const Text(
                                        "Could not load dashboard settings.",
                                        textAlign: TextAlign.center,
                                      ),
                                      TextButton.icon(
                                        icon: const Icon(Icons.refresh),
                                        label: const Text("Retry"),
                                        onPressed: () {
                                          final next = widget.settings.load();
                                          setState(() {
                                            _settingsLoad = next;
                                          });
                                        },
                                      ),
                                    ],
                                  ),
                                ),
                              )
                            else if (_visitedCharts)
                              _dashboard(data)
                            else
                              const SizedBox.shrink(),
                            if (_visitedHistory)
                              SessionsView(
                                key: _sessions,
                                practice: widget.practice,
                                mobile: widget.mobile,
                                showHeader: false,
                                tabs: _historyTabs,
                                showTabs: !_inlinePeriod,
                              )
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

  Widget _navigation() => AnalyzeTabs(
    controller: _sections,
    onTap: (index) => setState(() {
      if (index == 1) {
        _visitedHistory = true;
      } else {
        _visitedCharts = true;
      }
    }),
    tabs: [
      for (final (label, icon) in [
        ('CHARTS', Icons.bar_chart_rounded),
        ('HISTORY', Icons.history),
      ])
        Tab(
          key: Key('charts-section-$label'),
          height: 36,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 17),
                const SizedBox(width: 6),
                Text(label),
              ],
            ),
          ),
        ),
    ],
  );

  bool get _inlinePeriod =>
      MediaQuery.sizeOf(context).width >= 660 &&
      MediaQuery.textScalerOf(context).scale(1) <= 1.3;
  Widget _periodButton(ChartData data) => OutlinedButton.icon(
    key: const Key('dashboard-period'),
    onPressed: () async {
      final next = await pickChartRange(
        context,
        _range,
        allowDashboard: false,
        data: data,
      );
      if (mounted && next != null && identical(data, _data)) {
        _save(() => _profile.range = next);
      }
    },
    icon: const Icon(Icons.date_range_outlined, size: 18),
    label: Row(
      children: [
        Expanded(
          child: Text(
            _range.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.left,
          ),
        ),
        const Icon(Icons.expand_more, size: 18),
      ],
    ),
  );
  Widget _dashboard(ChartData data) => Column(
    children: [
      if (!_inlinePeriod) _periodButton(data),
      if (!_inlinePeriod) const SizedBox(height: 4),
      Expanded(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final columns =
                !_profile.singleColumn && constraints.maxWidth >= 700 ? 2 : 1;
            final width = (constraints.maxWidth - (columns - 1) * 12) / columns;
            final rowCount = (_charts.length / columns).ceil();
            // Reserve room for the title, a legend row, the caption and card insets.
            final plotHeight = columns == 2
                ? 270.0
                : (constraints.maxHeight / 2 - 110).clamp(174.0, 250.0);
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
                        'No charts yet. Use Add chart to create one.',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  );
                }
                if (row < rowCount) {
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: IntrinsicHeight(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (
                            var index = row * columns;
                            index < (row + 1) * columns &&
                                index < _charts.length;
                            index++
                          ) ...[
                            if (index > row * columns)
                              const SizedBox(width: 12),
                            SizedBox(
                              width: width,
                              child: ChartPanel(
                                key: ObjectKey(_charts[index]),
                                chart: _charts[index],
                                data: data,
                                range: _range,
                                height: plotHeight,
                                alignPlot: true,
                                onChanged: () => _save(() {}),
                                onEdit: () => setState(() {
                                  _original = _editor = _charts[index];
                                }),
                                onRemove: () => _confirmRemove(_charts[index]),
                                onOpenResult: _openResult,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  );
                }
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      _hasOverride
                          ? 'SESSION DASHBOARD · ${widget.practice.selectedSession.name}'
                          : 'PROFILE DASHBOARD',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: CrubikColors.muted,
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.only(top: 2, bottom: 6),
                      child: LayoutBuilder(
                        builder: (context, limits) {
                          final stack =
                              limits.maxWidth < 328 ||
                              limits.maxWidth <
                                  MediaQuery.textScalerOf(context).scale(260);
                          return Flex(
                            direction: stack ? Axis.vertical : Axis.horizontal,
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: stack
                                ? CrossAxisAlignment.stretch
                                : CrossAxisAlignment.center,
                            children: [
                              Flexible(
                                flex: stack ? 0 : 1,
                                fit: FlexFit.tight,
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
                              SizedBox(
                                width: stack ? 0 : 8,
                                height: stack ? 8 : 0,
                              ),
                              Flexible(
                                flex: stack ? 0 : 1,
                                fit: FlexFit.tight,
                                child: FilledButton.icon(
                                  key: const Key('dashboard-explore'),
                                  icon: const Icon(
                                    Icons.add_chart_rounded,
                                    size: 19,
                                  ),
                                  label: const Text('ADD CHART'),
                                  onPressed: () => setState(() {
                                    _original = null;
                                    _editor = ChartDefinition(
                                      title: 'New chart',
                                      series: [ChartSeries()],
                                    );
                                  }),
                                ),
                              ),
                            ],
                          );
                        },
                      ),
                    ),
                  ],
                );
              },
            );
          },
        ),
      ),
    ],
  );

  void _openResult(ChartResult result) {
    final sessions = _sessions;
    setState(() {
      _sections.animateTo(1);
      _visitedHistory = true;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _history) {
        sessions.currentState?.openResult(
          result.average?.id ?? result.anchor.id,
          kind: result.average?.kind,
        );
      }
    });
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

  Future<void> _resetDashboard(
    BuildContext context,
    StateSetter update,
    String title,
    String message,
    ValueChanged<String> reset,
  ) async {
    final session = _session;
    if (!await _confirmSettingsReset(context, title, message)) return;
    if (!mounted || !context.mounted || session != _session) return;
    _save(() => reset(session));
    update(() {});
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
                    !_hasOverride
                        ? 'Editing the profile dashboard'
                        : 'Editing ${widget.practice.selectedSession.name} only',
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'The profile dashboard is used by every session without an override. Each override has its own period, chart order and choices.',
                    style: TextStyle(color: CrubikColors.muted, fontSize: 12),
                  ),
                  const SizedBox(height: 16),
                  if (!_hasOverride)
                    OutlinedButton(
                      onPressed: () {
                        _save(() => _preferences.customize(_session));
                        update(() {});
                      },
                      child: const Text(
                        'CUSTOMIZE FOR THIS SESSION',
                        textAlign: TextAlign.center,
                      ),
                    )
                  else ...[
                    OutlinedButton(
                      onPressed: () => _resetDashboard(
                        context,
                        update,
                        'Remove session dashboard?',
                        'This session will follow the profile dashboard, including future changes. Solve history is not affected.',
                        _preferences.useShared,
                      ),
                      child: const Text(
                        'REMOVE SESSION DASHBOARD',
                        textAlign: TextAlign.center,
                      ),
                    ),
                    const SizedBox(height: 10),
                    OutlinedButton(
                      onPressed: _preferences.differsFromShared(_session)
                          ? () => _resetDashboard(
                              context,
                              update,
                              'Reset to profile dashboard?',
                              'Copy the current profile dashboard into this session. Future changes to the profile dashboard will not affect this session.',
                              _preferences.resetToShared,
                            )
                          : null,
                      child: const Text(
                        'RESET TO PROFILE DASHBOARD',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ],
                  const SizedBox(height: 10),
                  OutlinedButton(
                    onPressed: _preferences.differsFromDefaults(_session)
                        ? () => _resetDashboard(
                            context,
                            update,
                            'Reset to defaults?',
                            _hasOverride
                                ? 'Restore the default charts, layout and period for this session only. The session dashboard stays independent.'
                                : 'Restore the default charts, layout and period for every session using the profile dashboard. Custom session dashboards are unchanged.',
                            _preferences.resetToDefaults,
                          )
                        : null,
                    child: const Text(
                      'RESET TO DEFAULTS',
                      textAlign: TextAlign.center,
                    ),
                  ),
                  const Divider(height: 28),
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
                    itemBuilder: (_, index) {
                      final narrow =
                          MediaQuery.sizeOf(context).width < 370 ||
                          MediaQuery.textScalerOf(context).scale(1) > 1.2;
                      final arrows = Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (final direction in [-1, 1])
                            IconButton(
                              tooltip: direction < 0 ? 'Move up' : 'Move down',
                              icon: Icon(
                                direction < 0
                                    ? Icons.keyboard_arrow_up
                                    : Icons.keyboard_arrow_down,
                              ),
                              onPressed:
                                  index + direction < 0 ||
                                      index + direction >= _charts.length
                                  ? null
                                  : () {
                                      _save(
                                        () => _charts.insert(
                                          index + direction,
                                          _charts.removeAt(index),
                                        ),
                                      );
                                      update(() {});
                                    },
                            ),
                        ],
                      );
                      return ListTile(
                        key: ObjectKey(_charts[index]),
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text(_charts[index].title, softWrap: true),
                        leading: ReorderableDragStartListener(
                          index: index,
                          child: const Icon(Icons.drag_handle),
                        ),
                        trailing: narrow ? null : arrows,
                        subtitle: narrow ? arrows : null,
                      );
                    },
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
