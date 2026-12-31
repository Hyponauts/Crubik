import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../application/practice_controller.dart';
import '../domain/solve_analysis.dart';
import '../domain/solve_average.dart';
import '../domain/solve_record.dart';
import 'widgets/history_position.dart';
import 'widgets/practice_formatters.dart';
import 'widgets/practice_panel.dart';
import 'widgets/session_settings.dart';
import 'widgets/solve_analysis_panel.dart';
import 'widgets/solve_evidence_icon.dart';

class AnalyzeTabs extends StatelessWidget {
  const AnalyzeTabs({
    required this.controller,
    required this.onTap,
    required this.tabs,
    super.key,
  });
  final TabController controller;
  final ValueChanged<int> onTap;
  final List<Widget> tabs;

  @override
  Widget build(BuildContext context) => TabBar(
    controller: controller,
    labelPadding: const EdgeInsets.symmetric(horizontal: 2),
    labelStyle: Theme.of(context).textTheme.titleSmall?.copyWith(fontSize: 13),
    onTap: onTap,
    tabs: tabs,
  );
}

class HistoryTabs extends StatelessWidget {
  const HistoryTabs({required this.controller, required this.onTap, super.key});
  final TabController controller;
  final ValueChanged<int> onTap;
  @override
  Widget build(BuildContext context) => AnalyzeTabs(
    key: const Key('analyze-history-tabs'),
    controller: controller,
    onTap: onTap,
    tabs: const [
      Tab(text: 'SINGLE'),
      Tab(text: 'AO5'),
      Tab(text: 'AO12'),
      Tab(text: 'AO100'),
    ],
  );
}

class SessionsView extends StatefulWidget {
  const SessionsView({
    required this.practice,
    this.mobile = false,
    this.showHeader = true,
    this.tabs,
    this.showTabs = true,
    super.key,
  });

  final PracticeController practice;
  final bool mobile;
  final bool showHeader;

  final bool showTabs;

  /// Keeps the active history window when the tabs move between layouts.
  final TabController? tabs;

  @override
  State<SessionsView> createState() => SessionsViewState();
}

class SessionsViewState extends State<SessionsView>
    with SingleTickerProviderStateMixin {
  String? _selectedSolveId;
  final Map<SolveAverageKind, String> _selectedAverageIds = {};
  SolveAverageKind? _selectedKind;
  String? _focusedSolveId;
  final GlobalKey _firstSolveKey = GlobalKey();
  final GlobalKey _focusedSolveKey = GlobalKey();
  final ScrollController _solvesScrollController = ScrollController();
  TabController? _localTabs;
  TabController get _historyTabs =>
      widget.tabs ?? (_localTabs ??= TabController(length: 4, vsync: this));

  PracticeController get practice => widget.practice;

  @override
  void initState() {
    super.initState();
    _readTab();
  }

  @override
  void didUpdateWidget(covariant SessionsView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.tabs != widget.tabs) _readTab();
  }

  void _readTab() {
    final index = _historyTabs.index;
    _selectedKind = index == 0 ? null : SolveAverageKind.values[index - 1];
  }

  void selectTab(int index) => setState(() {
    _selectedKind = index == 0 ? null : SolveAverageKind.values[index - 1];
    _selectedSolveId = null;
    _focusedSolveId = null;
  });

  @override
  void dispose() {
    _localTabs?.dispose();
    _solvesScrollController.dispose();
    for (final controller in _averageControllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  final _averageControllers = {
    for (final kind in SolveAverageKind.values) kind: ScrollController(),
  };
  final _firstAverageKeys = {
    for (final kind in SolveAverageKind.values) kind: GlobalKey(),
  };
  final _focusedAverageKeys = {
    for (final kind in SolveAverageKind.values) kind: GlobalKey(),
  };
  String? _focusedAverageId;

  void openResult(String id, {SolveAverageKind? kind}) {
    if (kind != null) {
      final index = practice
          .averagesFor(kind)
          .indexWhere((item) => item.id == id);
      if (index < 0) return;
      _historyTabs.index = kind.index + 1;
      setState(() {
        _selectedKind = kind;
        _selectedAverageIds[kind] = id;
        _focusedAverageId = id;
      });
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _focusResult(index, kind: kind),
      );
      return;
    }
    final solveId = id;
    final index = practice.solves.indexWhere((solve) => solve.id == solveId);
    if (index < 0) return;
    _historyTabs.index = 0;
    setState(() {
      _selectedKind = null;
      _selectedSolveId = solveId;
      _focusedSolveId = solveId;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _focusResult(index));
  }

  void _focusResult(
    int index, {
    SolveAverageKind? kind,
    bool canResetScroll = true,
  }) {
    if (_selectedKind != kind) return;
    final controller = kind == null
        ? _solvesScrollController
        : _averageControllers[kind]!;
    final first = kind == null ? _firstSolveKey : _firstAverageKeys[kind]!;
    final focused = kind == null
        ? _focusedSolveKey
        : _focusedAverageKeys[kind]!;
    if (!mounted || !controller.hasClients) return;
    final firstRow = first.currentContext?.findRenderObject();
    if (index > 0 && firstRow == null && canResetScroll) {
      controller.jumpTo(0);
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _focusResult(index, kind: kind, canResetScroll: false),
      );
      return;
    }
    final rowHeight = firstRow is RenderBox ? firstRow.size.height + 1 : 71.0;
    controller.jumpTo(
      (index * rowHeight).clamp(0.0, controller.position.maxScrollExtent),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = focused.currentContext;
      if (mounted && target != null) {
        Scrollable.ensureVisible(
          target,
          alignment: 0.05,
          duration: const Duration(milliseconds: 250),
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_selectedSolveId != null &&
        !practice.solves.any((solve) => solve.id == _selectedSolveId)) {
      _selectedSolveId = null;
    }
    for (final kind in SolveAverageKind.values) {
      final selectedId = _selectedAverageIds[kind];
      if (selectedId != null &&
          !practice
              .averagesFor(kind)
              .any((average) => average.id == selectedId)) {
        _selectedAverageIds.remove(kind);
      }
    }
    return SafeArea(
      child: Padding(
        padding: !widget.showHeader
            ? EdgeInsets.zero
            : widget.mobile
            ? const EdgeInsets.fromLTRB(16, 12, 16, 12)
            : const EdgeInsets.fromLTRB(20, 24, 20, 24),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 960),
            child: Column(
              children: [
                if (widget.showHeader)
                  Align(
                    alignment: Alignment.centerRight,
                    child: SizedBox(
                      height: 48,
                      child: PracticeSessionButton(
                        practice: practice,
                        compact: true,
                      ),
                    ),
                  ),
                if (widget.showHeader)
                  SizedBox(height: widget.mobile ? 10 : 16),
                if (widget.showTabs)
                  HistoryTabs(controller: _historyTabs, onTap: selectTab),
                if (widget.showTabs) const SizedBox(height: 8),
                Expanded(
                  child: IndexedStack(
                    index: _selectedKind == null ? 0 : _selectedKind!.index + 1,
                    children: [
                      _RecentSolves(
                        practice: practice,
                        scrollable: true,
                        selectedSolveId: _selectedSolveId,
                        onSelected: (id) => setState(() {
                          _selectedSolveId = id;
                          _focusedSolveId = null;
                        }),
                        scrollController: _solvesScrollController,
                        firstKey: _firstSolveKey,
                        focusSolveId: _focusedSolveId,
                        focusKey: _focusedSolveKey,
                      ),
                      for (final kind in SolveAverageKind.values)
                        _RecentAverages(
                          practice: practice,
                          kind: kind,
                          selectedAverageId: _selectedAverageIds[kind],
                          onSelected: (id) => setState(() {
                            if (id == null) {
                              _selectedAverageIds.remove(kind);
                            } else {
                              _selectedAverageIds[kind] = id;
                            }
                          }),
                          onOpenSolve: openResult,
                          controller: _averageControllers[kind]!,
                          firstKey: _firstAverageKeys[kind],
                          focusKey: _focusedAverageKeys[kind],
                          focusId: _focusedAverageId,
                        ),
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
}

class _RecentAverages extends StatelessWidget {
  const _RecentAverages({
    required this.practice,
    required this.kind,
    required this.selectedAverageId,
    required this.onSelected,
    required this.onOpenSolve,
    required this.controller,
    this.firstKey,
    this.focusKey,
    this.focusId,
  });

  final PracticeController practice;
  final SolveAverageKind kind;
  final ScrollController controller;
  final GlobalKey? firstKey;
  final GlobalKey? focusKey;
  final String? focusId;
  final String? selectedAverageId;
  final ValueChanged<String?> onSelected;
  final ValueChanged<String> onOpenSolve;

  @override
  Widget build(BuildContext context) {
    final averages = practice.averagesFor(kind);
    final positionWidth = HistoryPosition.widthFor(context, averages.length);
    return PracticePanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: double.infinity,
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                PracticeSectionLabel(kind.label),
                Text(
                  '${averages.length} TOTAL',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Expanded(
            child: averages.isEmpty
                ? Center(
                    child: Text(
                      'Complete ${kind.windowSize} solves to see the first ${kind.label}.',
                      textAlign: TextAlign.center,
                    ),
                  )
                : ListView.separated(
                    controller: controller,
                    key: Key('average-history-${kind.name}'),
                    itemCount: averages.length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (context, index) {
                      final average = averages[index];
                      final expanded = selectedAverageId == average.id;
                      return Column(
                        key: average.id == focusId
                            ? focusKey
                            : index == 0
                            ? firstKey
                            : null,
                        children: [
                          InkWell(
                            key: Key('average-row-${average.id}'),
                            onTap: () =>
                                onSelected(expanded ? null : average.id),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 4,
                                vertical: 12,
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    expanded
                                        ? Icons.keyboard_arrow_down
                                        : Icons.keyboard_arrow_right,
                                    size: 18,
                                    color: CrubikColors.muted,
                                  ),
                                  const SizedBox(width: 6),
                                  HistoryPosition(
                                    position: averages.length - index,
                                    width: positionWidth,
                                  ),
                                  HistoryPosition.dateGap,
                                  Expanded(
                                    child: Text(
                                      formatSolveDateTime(average.createdAt),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  Text(
                                    formatAverageResult(average),
                                    style: Theme.of(
                                      context,
                                    ).textTheme.titleMedium,
                                  ),
                                ],
                              ),
                            ),
                          ),
                          if (expanded)
                            SizedBox(
                              height: 360,
                              child: AverageAnalysisPanel(
                                key: Key('average-detail-${average.id}'),
                                practice: practice,
                                average: average,
                                onOpenSolve: onOpenSolve,
                              ),
                            ),
                        ],
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class _RecentSolves extends StatelessWidget {
  const _RecentSolves({
    required this.practice,
    required this.selectedSolveId,
    required this.onSelected,
    this.scrollable = false,
    this.scrollController,
    this.firstKey,
    this.focusSolveId,
    this.focusKey,
  });

  final PracticeController practice;
  final String? selectedSolveId;
  final ValueChanged<String?> onSelected;
  final bool scrollable;
  final ScrollController? scrollController;
  final GlobalKey? firstKey;
  final String? focusSolveId;
  final GlobalKey? focusKey;

  @override
  Widget build(BuildContext context) {
    final solves = practice.solves;
    final positionWidth = HistoryPosition.widthFor(context, solves.length);
    final list = solves.isEmpty
        ? const _EmptySolves()
        : ListView.separated(
            key: const Key('recent-solves-list'),
            controller: scrollController,
            padding: EdgeInsets.zero,
            itemCount: solves.length,
            separatorBuilder: (_, __) => const Divider(height: 1),
            itemBuilder: (context, index) {
              final solve = solves[index];
              final item = _SolveItem(
                practice: practice,
                position: solves.length - index,
                positionWidth: positionWidth,
                solve: solve,
                expanded: solve.id == selectedSolveId,
                onSelected: onSelected,
              );
              if (index == 0 && firstKey != null && solve.id != focusSolveId) {
                return KeyedSubtree(key: firstKey, child: item);
              }
              return solve.id == focusSolveId && focusKey != null
                  ? KeyedSubtree(key: focusKey, child: item)
                  : item;
            },
          );
    return PracticePanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: double.infinity,
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                const PracticeSectionLabel('SOLVES'),
                Text(
                  '${solves.length} TOTAL',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          if (scrollable)
            Expanded(child: list)
          else if (solves.isEmpty)
            list
          else
            for (var index = 0; index < solves.length; index++) ...[
              _SolveItem(
                practice: practice,
                position: solves.length - index,
                positionWidth: positionWidth,
                solve: solves[index],
                expanded: solves[index].id == selectedSolveId,
                onSelected: onSelected,
              ),
              if (index != solves.length - 1) const Divider(height: 1),
            ],
        ],
      ),
    );
  }
}

class _SolveItem extends StatelessWidget {
  const _SolveItem({
    required this.practice,
    required this.position,
    required this.positionWidth,
    required this.solve,
    required this.expanded,
    required this.onSelected,
  });

  final PracticeController practice;
  final int position;
  final double positionWidth;
  final SolveRecord solve;
  final bool expanded;
  final ValueChanged<String?> onSelected;

  Future<void> _deleteSolve(BuildContext context) async {
    final shouldDelete = await confirmSolveDeletion(context, solve);
    if (!context.mounted || !shouldDelete) return;
    if (expanded) onSelected(null);
    practice.deleteSolve(solve.id);
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        _SolveRow(
          position: position,
          positionWidth: positionWidth,
          solve: solve,
          analysis: practice.analysisForCached(solve.id),
          expanded: expanded,
          onTap: () => onSelected(expanded ? null : solve.id),
          onDelete: () => unawaited(_deleteSolve(context)),
        ),
        if (expanded) ...[
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.only(top: 6, bottom: 10),
            child: SizedBox(
              key: const Key('historical-solve-analysis'),
              height: 360,
              child: SolveAnalysisPanel(
                practice: practice,
                solve: solve,
                historical: true,
                embedded: true,
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _EmptySolves extends StatelessWidget {
  const _EmptySolves();

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) => Container(
        width: double.infinity,
        decoration: BoxDecoration(
          color: CrubikColors.elevated,
          borderRadius: BorderRadius.circular(12),
        ),
        child: SingleChildScrollView(
          padding: EdgeInsets.symmetric(
            vertical: constraints.maxHeight < 105 ? 8 : 26,
          ),
          child: Column(
            children: [
              const Icon(Icons.timer_outlined, size: 28),
              const SizedBox(height: 8),
              Text(
                'Your first solve starts here',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleSmall?.copyWith(
                  color: CrubikColors.text,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SolveRow extends StatelessWidget {
  const _SolveRow({
    required this.position,
    required this.positionWidth,
    required this.solve,
    required this.analysis,
    required this.expanded,
    required this.onTap,
    required this.onDelete,
  });

  final int position;
  final double positionWidth;
  final SolveRecord solve;
  final SolveAnalysis? analysis;
  final bool expanded;
  final VoidCallback onTap;
  final VoidCallback onDelete;

  static const _disclosureWidth = 22.0;
  static const _trackGap = 3.0;
  static const _deleteWidth = 44.0;

  Widget _fit(Widget child, {Alignment alignment = Alignment.centerLeft}) =>
      FittedBox(fit: BoxFit.scaleDown, alignment: alignment, child: child);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final scaler = MediaQuery.textScalerOf(context);
    final topHeight = scaler.scale(theme.labelSmall?.fontSize ?? 11) + 9;
    final bottomHeight = scaler.scale(theme.titleMedium?.fontSize ?? 16) + 8;
    final dateStyle = theme.labelSmall?.copyWith(
      color: CrubikColors.muted,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final metricLabelStyle = dateStyle?.copyWith(fontSize: 9);
    final metricValueStyle = theme.bodySmall?.copyWith(
      fontFeatures: const [FontFeature.tabularFigures()],
      fontWeight: FontWeight.w600,
    );
    final fullDate = formatSolveDateTime(solve.createdAt);

    Widget metric(String value, {required bool isLabel}) => SizedBox(
      height: isLabel ? topHeight : bottomHeight,
      child: _fit(
        Text(
          value,
          maxLines: 1,
          semanticsLabel: value == '—' ? 'Unavailable' : null,
          style: isLabel ? metricLabelStyle : metricValueStyle,
        ),
        alignment: Alignment.centerRight,
      ),
    );
    Widget evidence(Widget icon) => Padding(
      padding: const EdgeInsets.only(left: 5),
      child: Center(child: icon),
    );
    final metadata = LayoutBuilder(
      builder: (context, constraints) {
        final remaining =
            constraints.maxWidth -
            _disclosureWidth -
            HistoryPosition.dateGap.width! -
            4;
        // Keep room for the date even with four digits and large text.
        final numberWidth = (remaining - 36).clamp(0.0, positionWidth);
        final date = remaining - numberWidth < scaler.scale(100)
            ? formatSolveDateTime(solve.createdAt, includeYear: false)
            : fullDate;
        return Row(
          children: [
            SizedBox(
              width: _disclosureWidth - 4,
              child: Icon(
                expanded
                    ? Icons.keyboard_arrow_down
                    : Icons.keyboard_arrow_right,
                key: Key('solve-expand-${solve.id}'),
                size: 18,
                color: CrubikColors.muted,
              ),
            ),
            const SizedBox(width: 4),
            SizedBox(
              width: numberWidth,
              child: _fit(
                HistoryPosition(
                  key: Key('solve-position-${solve.id}'),
                  position: position,
                  width: positionWidth,
                ),
                alignment: Alignment.centerRight,
              ),
            ),
            HistoryPosition.dateGap,
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(right: 4),
                child: Tooltip(
                  message: fullDate,
                  excludeFromSemantics: true,
                  child: _fit(
                    Text(
                      date,
                      maxLines: 1,
                      semanticsLabel: fullDate,
                      style: dateStyle,
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );

    return InkWell(
      key: Key('solve-row-${solve.id}'),
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
        child: Row(
          children: [
            Expanded(
              child: Table(
                columnWidths: const {
                  0: FlexColumnWidth(),
                  1: FixedColumnWidth(32),
                  2: FixedColumnWidth(29),
                  3: FixedColumnWidth(25),
                },
                defaultVerticalAlignment: TableCellVerticalAlignment.middle,
                children: [
                  TableRow(
                    children: [
                      SizedBox(height: topHeight, child: metadata),
                      metric('TURNS', isLabel: true),
                      metric('TPS', isLabel: true),
                      evidence(
                        SolveEvidenceIcon.telemetry(
                          key: Key('single-telemetry-${solve.id}'),
                          eligible: solve.canContributeStepData(analysis),
                        ),
                      ),
                    ],
                  ),
                  const TableRow(
                    children: [
                      SizedBox(height: _trackGap),
                      SizedBox(),
                      SizedBox(),
                      SizedBox(),
                    ],
                  ),
                  TableRow(
                    children: [
                      SizedBox(
                        height: bottomHeight,
                        child: Padding(
                          padding: const EdgeInsets.only(
                            left: _disclosureWidth,
                            right: 4,
                          ),
                          child: _fit(
                            Text(
                              formatSolveResult(solve),
                              maxLines: 1,
                              style: theme.titleMedium?.copyWith(
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                      metric(
                        solve.measuredTurnCountFor(analysis)?.toString() ?? '—',
                        isLabel: false,
                      ),
                      metric(
                        solve.turnsPerSecondFor(analysis)?.toStringAsFixed(1) ??
                            '—',
                        isLabel: false,
                      ),
                      evidence(
                        SolveEvidenceIcon(
                          key: Key('single-timing-${solve.id}'),
                          icon: solve.isAverageEligible
                              ? Icons.timer_outlined
                              : Icons.timer_off_outlined,
                          label: solve.isAverageEligible
                              ? 'Eligible for averages'
                              : 'Excluded from averages',
                          highlighted: solve.isAverageEligible,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            IconButton(
              onPressed: onDelete,
              icon: const Icon(Icons.delete_outline),
              iconSize: 18,
              tooltip: 'Delete solve',
              style: IconButton.styleFrom(
                fixedSize: Size(
                  _deleteWidth,
                  topHeight + _trackGap + bottomHeight,
                ),
                minimumSize: Size.zero,
                padding: EdgeInsets.only(bottom: _trackGap + bottomHeight),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
