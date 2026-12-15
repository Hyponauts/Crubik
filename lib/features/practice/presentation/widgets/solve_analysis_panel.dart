import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/theme/app_theme.dart';
import '../../application/practice_controller.dart';
import '../../domain/solve_analysis.dart';
import '../../domain/solve_average.dart';
import '../../domain/solve_method.dart';
import '../../domain/solve_record.dart';
import '../../domain/solve_recording.dart';
import 'history_position.dart';
import 'practice_formatters.dart';
import 'practice_panel.dart';
import 'solve_evidence_icon.dart';

const _recognitionColor = Color(0xFFC0AAEC);
const _executionColor = Color(0xFF62C7D4);
const _tpsColor = Color(0xFF79CFA8);
final _averageRecognitionColor = _averageColor(_recognitionColor);
final _averageExecutionColor = _averageColor(_executionColor);

Color _averageColor(Color color) {
  final hsv = HSVColor.fromColor(color);
  return hsv.withHue((hsv.hue + 10) % 360).withAlpha(0.5).toColor();
}

class SolveAnalysisPanel extends StatefulWidget {
  const SolveAnalysisPanel({
    required this.practice,
    required this.solve,
    this.historical = false,
    this.embedded = false,
    this.onContinue,
    super.key,
  });

  final PracticeController practice;
  final SolveRecord solve;
  final bool historical;
  final bool embedded;
  final VoidCallback? onContinue;

  @override
  State<SolveAnalysisPanel> createState() => _SolveAnalysisPanelState();
}

class _SolveAnalysisPanelState extends State<SolveAnalysisPanel>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs;
  SolveAnalysis? _analysis;
  Map<SolveStageKind, SolveStageTimingAverage> _stageAverages = const {};
  int _comparisonRequest = 0;
  int? _comparisonRevision;
  bool _loadingAnalysis = false;

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: 6, vsync: this);
    widget.practice.addListener(_historyChanged);
    _loadAnalysis();
    _loadStageAverages();
  }

  @override
  void didUpdateWidget(covariant SolveAnalysisPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    final controllerChanged = oldWidget.practice != widget.practice;
    if (controllerChanged) {
      oldWidget.practice.removeListener(_historyChanged);
      widget.practice.addListener(_historyChanged);
      _comparisonRevision = null;
    }
    if (controllerChanged || oldWidget.solve.id != widget.solve.id) {
      _analysis = null;
      _stageAverages = const {};
      _tabs.index = 0;
      _loadAnalysis();
      _loadStageAverages();
    }
    _historyChanged();
  }

  @override
  void dispose() {
    widget.practice.removeListener(_historyChanged);
    _tabs.dispose();
    super.dispose();
  }

  void _loadAnalysis() {
    final solveId = widget.solve.id;
    final practice = widget.practice;
    _analysis = practice.analysisForCached(solveId);
    _loadingAnalysis = true;
    unawaited(
      practice.analysisFor(widget.solve).then((analysis) {
        if (mounted &&
            widget.practice == practice &&
            widget.solve.id == solveId) {
          setState(() {
            _analysis = analysis;
            _loadingAnalysis = false;
          });
        }
      }),
    );
  }

  void _loadStageAverages() {
    final solveId = widget.solve.id;
    final request = ++_comparisonRequest;
    _comparisonRevision = widget.practice.historyRevision;
    unawaited(
      widget.practice
          .stageTimingAverages(
            sessionId: widget.solve.sessionId,
            method: widget.solve.method,
          )
          .then((averages) {
            if (mounted &&
                widget.solve.id == solveId &&
                request == _comparisonRequest) {
              setState(() => _stageAverages = averages);
            }
          }),
    );
  }

  void _historyChanged() {
    if (_comparisonRevision != widget.practice.historyRevision) {
      _loadStageAverages();
    }
  }

  Future<void> _deleteSolve() async {
    final shouldDelete = await confirmSolveDeletion(context, widget.solve);
    if (!mounted || !shouldDelete) return;
    widget.practice.deleteSolve(widget.solve.id);
  }

  @override
  Widget build(BuildContext context) {
    final solve = widget.solve;
    final analysis = widget.practice.analysisForCached(solve.id) ?? _analysis;
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (analysis?.isOutdated ?? false)
          Text(
            _loadingAnalysis
                ? 'OUTDATED ANALYSIS — UPDATING…'
                : 'OUTDATED ANALYSIS',
            key: const Key('outdated-analysis-warning'),
            style: Theme.of(
              context,
            ).textTheme.labelSmall?.copyWith(color: CrubikColors.primaryAccent),
          ),
        if (!widget.embedded) ...[
          _SolveSummary(
            solve: solve,
            analysis: analysis,
            historical: widget.historical,
            onDelete: () => unawaited(_deleteSolve()),
          ),
          if (solve.sessionId != widget.practice.selectedSession.id)
            Text(
              'SESSION: ${solve.sessionName}',
              key: const Key('review-saved-session'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: CrubikColors.muted),
            ),
          const SizedBox(height: 6),
          Container(height: 1, color: CrubikColors.border),
        ],
        _AnalysisTabBar(
          controller: _tabs,
          labels: const [
            'OVERVIEW',
            'STEPS',
            'SOLUTION',
            'STATS',
            'TPS',
            'INFO',
          ],
        ),
        const SizedBox(height: 4),
        Expanded(
          child: TabBarView(
            controller: _tabs,
            children: [
              _OverviewTab(
                analysis: analysis,
                stageAverages: _stageAverages,
                isDnf: solve.outcome == SolveOutcome.dnf,
              ),
              _StepsTab(solve: solve, analysis: analysis),
              if (solve.outcome == SolveOutcome.dnf ||
                  (solve.hasRecording && analysis?.isComplete == false))
                _RecordedMovesTab(
                  key: ValueKey(solve.id),
                  practice: widget.practice,
                  solve: solve,
                  analysis: analysis,
                )
              else
                _SolutionTab(analysis: analysis),
              _StatsTab(solve: solve, analysis: analysis),
              _TpsTab(analysis: analysis, stageAverages: _stageAverages),
              _InfoTab(solve: solve, analysis: analysis),
            ],
          ),
        ),
        if (widget.onContinue != null) ...[
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton(
              key: const Key('continue-after-solve'),
              onPressed: widget.onContinue,
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(0, 40),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: const Text('DISMISS'),
            ),
          ),
        ],
      ],
    );
    if (widget.embedded) {
      return KeyedSubtree(
        key: const Key('solve-analysis-panel'),
        child: content,
      );
    }
    final horizontalPadding =
        MediaQuery.sizeOf(context).width >= CrubikLayout.desktopBreakpoint
        ? 18.0
        : 12.0;
    return PracticePanel(
      key: const Key('solve-analysis-panel'),
      padding: EdgeInsets.fromLTRB(horizontalPadding, 12, horizontalPadding, 8),
      child: content,
    );
  }
}

class _AnalysisTabLabel extends StatelessWidget {
  const _AnalysisTabLabel(this.label);

  final String label;

  @override
  Widget build(BuildContext context) =>
      Tab(height: 38, child: Text(label, maxLines: 1, softWrap: false));
}

class _AnalysisTabBar extends StatelessWidget {
  const _AnalysisTabBar({required this.labels, this.controller});

  final TabController? controller;
  final List<String> labels;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.labelSmall?.copyWith(
      fontSize: 9,
      fontWeight: FontWeight.w700,
      letterSpacing: 0.4,
    );
    return SizedBox(
      height: 40,
      child: TabBar(
        controller: controller,
        dividerColor: CrubikColors.border,
        labelColor: CrubikColors.text,
        unselectedLabelColor: CrubikColors.muted,
        labelPadding: const EdgeInsets.symmetric(horizontal: 1),
        labelStyle: style,
        unselectedLabelStyle: style,
        tabs: [for (final label in labels) _AnalysisTabLabel(label)],
      ),
    );
  }
}

class AverageAnalysisPanel extends StatefulWidget {
  const AverageAnalysisPanel({
    required this.practice,
    required this.average,
    required this.onOpenSolve,
    super.key,
  });

  final PracticeController practice;
  final SolveAverageRecord average;
  final ValueChanged<String> onOpenSolve;

  @override
  State<AverageAnalysisPanel> createState() => _AverageAnalysisPanelState();
}

class _AverageAnalysisPanelState extends State<AverageAnalysisPanel> {
  late Future<SolveAverageDetails?> _details;

  @override
  void initState() {
    super.initState();
    _details = widget.practice.detailsForAverage(widget.average);
  }

  @override
  void didUpdateWidget(covariant AverageAnalysisPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Recalculating a window replaces its record even when the anchor and time stay the same.
    if (!identical(oldWidget.average, widget.average)) {
      _details = widget.practice.detailsForAverage(widget.average);
    }
  }

  @override
  Widget build(BuildContext context) => DefaultTabController(
    length: 6,
    child: Column(
      children: [
        const _AnalysisTabBar(
          labels: ['OVERVIEW', 'STEPS', 'STATS', 'TPS', 'SOLVES', 'INFO'],
        ),
        Expanded(
          child: FutureBuilder<SolveAverageDetails?>(
            future: _details,
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return const Center(child: CircularProgressIndicator());
              }
              final details = snapshot.data;
              final tabs = TabBarView(
                children: [
                  _AverageOverview(details: details),
                  _AverageSteps(details: details),
                  _AverageStats(details: details, average: widget.average),
                  _AverageTps(details: details),
                  _AverageSolves(
                    window: widget.practice.windowForAverage(widget.average),
                    sessionSolves: widget.practice.solves,
                    analysisForCached: widget.practice.analysisForCached,
                    onOpenSolve: widget.onOpenSolve,
                  ),
                  _AverageInfo(details: details, average: widget.average),
                ],
              );
              if (details == null ||
                  widget.average.status != SolveAverageStatus.dnf) {
                return tabs;
              }
              final count = details.finishedSolveCount;
              return Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Text(
                      count == 0
                          ? 'No finished solves after trimming'
                          : 'Metrics from $count finished ${count == 1 ? 'solve' : 'solves'}',
                      style: Theme.of(context).textTheme.labelSmall,
                    ),
                  ),
                  Expanded(child: tabs),
                ],
              );
            },
          ),
        ),
      ],
    ),
  );
}

class _AverageSolves extends StatelessWidget {
  const _AverageSolves({
    required this.window,
    required this.sessionSolves,
    required this.analysisForCached,
    required this.onOpenSolve,
  });

  final SolveAverageWindow? window;
  final List<SolveRecord> sessionSolves;
  final SolveAnalysis? Function(String) analysisForCached;
  final ValueChanged<String> onOpenSolve;

  @override
  Widget build(BuildContext context) {
    final window = this.window;
    if (window == null) {
      return const Center(child: Text('SOLVES UNAVAILABLE'));
    }
    final bestIds = window.excludedBest.map((solve) => solve.id).toSet();
    final worstIds = window.excludedWorst.map((solve) => solve.id).toSet();
    final anchorMethod = window.anchor.method;
    final differentMethodIds = {
      for (final solve in window.solves)
        if (!solve.method.matches(anchorMethod)) solve.id,
    };
    final scaler = MediaQuery.textScalerOf(context);
    final timeWidth = scaler.scale(56);
    final statusWidth = scaler.scale(52);
    final methodWidth = differentMethodIds.isEmpty ? 0.0 : 20.0;
    const gap = SizedBox(width: 6);
    const arrowSize = 16.0;
    final positionWidth = HistoryPosition.widthFor(
      context,
      sessionSolves.length,
    );
    return ListView.separated(
      key: const Key('average-member-solves'),
      itemCount: window.solves.length,
      separatorBuilder: (_, _) => const Divider(height: 1),
      itemBuilder: (context, index) {
        final solve = window.solves[index];
        final differentMethod = differentMethodIds.contains(solve.id);
        final isBest = bestIds.contains(solve.id);
        final isWorst = worstIds.contains(solve.id);
        final position =
            sessionSolves.length -
            sessionSolves.indexWhere((item) => item.id == solve.id);
        final status = isBest
            ? 'BEST OUT'
            : isWorst
            ? 'WORST OUT'
            : null;
        final statusColor = isBest
            ? CrubikColors.primaryAccent
            : CrubikColors.danger;
        final style = Theme.of(context).textTheme.labelSmall;
        final date = Text(
          formatSolveDateTime(solve.createdAt, includeYear: false),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: style,
        );
        final statusLabel = status == null
            ? null
            : SizedBox(
                width: statusWidth,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerRight,
                  child: Text(
                    status,
                    style: style?.copyWith(
                      color: statusColor,
                      fontSize: 9,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              );
        final leading = [
          if (methodWidth > 0)
            SizedBox(
              width: methodWidth,
              child: differentMethod
                  ? Tooltip(
                      message:
                          'Different method or step order: ${solve.method.displayName}.',
                      child: Icon(
                        Icons.alt_route_rounded,
                        key: Key('average-different-method-${solve.id}'),
                        size: 15,
                        color: CrubikColors.secondaryAccent,
                      ),
                    )
                  : null,
            ),
          HistoryPosition(position: position, width: positionWidth),
        ];
        final timing = SizedBox(
          width: timeWidth,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerRight,
            child: Text(
              formatSolveResult(solve),
              style: const TextStyle(
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ),
        );
        final telemetry = SolveEvidenceIcon.telemetry(
          key: Key('average-telemetry-${solve.id}'),
          eligible: solve.canContributeStepData(analysisForCached(solve.id)),
        );
        const arrow = Icon(Icons.arrow_forward, size: arrowSize);

        return InkWell(
          key: Key('average-member-${solve.id}'),
          onTap: () => onOpenSolve(solve.id),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 7),
            color: status == null ? null : statusColor.withValues(alpha: 0.12),
            child: LayoutBuilder(
              builder: (context, constraints) {
                // Choose the same layout for trimmed and retained rows.
                final singleLineWidth =
                    methodWidth +
                    positionWidth +
                    HistoryPosition.dateGap.width! +
                    scaler.scale(80) +
                    statusWidth +
                    timeWidth +
                    3 * gap.width! +
                    15 +
                    arrowSize;
                if (constraints.maxWidth >= singleLineWidth) {
                  return Row(
                    children: [
                      ...leading,
                      HistoryPosition.dateGap,
                      Expanded(child: date),
                      gap,
                      if (statusLabel != null) ...[statusLabel, gap],
                      telemetry,
                      timing,
                      gap,
                      arrow,
                    ],
                  );
                }

                return Column(
                  children: [
                    Row(
                      children: [
                        ...leading,
                        gap,
                        Expanded(
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              telemetry,
                              Flexible(child: timing),
                              gap,
                              arrow,
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Row(
                      children: [
                        SizedBox(width: methodWidth),
                        Expanded(child: date),
                        if (statusLabel != null) ...[gap, statusLabel],
                      ],
                    ),
                  ],
                );
              },
            ),
          ),
        );
      },
    );
  }
}

class _AverageOverview extends StatelessWidget {
  const _AverageOverview({required this.details});

  final SolveAverageDetails? details;

  @override
  Widget build(BuildContext context) {
    final stages = details?.stages ?? const <SolveAverageStage>[];
    if (stages.isEmpty) {
      return const Center(child: Text('STEP DATA UNAVAILABLE'));
    }
    final maximum = stages
        .map(
          (stage) => _stackedTimingMicroseconds(
            stage.recognitionTime,
            stage.executionTime,
          ),
        )
        .reduce(math.max);
    final axis = _ChartAxis.forMaximum(maximum / 1000000);
    return _StageColumnChart(
      axis: axis,
      suffix: 's',
      legend: const _ChartLegend(
        items: [
          (color: _recognitionColor, label: 'Recognition'),
          (color: _executionColor, label: 'Execution'),
        ],
      ),
      columns: [
        for (final stage in stages)
          _ChartStageColumn(
            shortLabel: stage.kind.shortLabel,
            tooltip:
                '${stage.kind.label}\nRecognition ${_preciseDuration(stage.recognitionTime)}\nExecution ${_preciseDuration(stage.executionTime)}\n${stage.sampleCount} solves',
            barBuilder: (height, scale) => _StackedTimingBar(
              recognitionMicroseconds:
                  stage.recognitionTime?.inMicroseconds ?? 0,
              executionMicroseconds: stage.executionTime?.inMicroseconds ?? 0,
              maximumMicroseconds: axis.maximum * 1000000,
              availableHeight: height,
              width: 18 * scale,
              recognitionColor: _recognitionColor,
              executionColor: _executionColor,
              showBorder: true,
            ),
          ),
      ],
    );
  }
}

class _AverageSteps extends StatelessWidget {
  const _AverageSteps({required this.details});

  final SolveAverageDetails? details;

  @override
  Widget build(BuildContext context) {
    final stages = details?.stages ?? const <SolveAverageStage>[];
    if (stages.isEmpty) {
      return const Center(child: Text('STEP DATA UNAVAILABLE'));
    }
    return _StageMetricsTable(
      rows: [
        for (final stage in stages)
          _StageMetricRow(
            label: stage.kind.label,
            shortLabel: stage.kind.shortLabel,
            recognition: stage.recognitionTime,
            execution: stage.executionTime,
            stepTime: stage.stepTime,
            turns: stage.turns,
            tps: stage.turnsPerSecond,
            regrips: stage.regrips,
          ),
      ],
    );
  }
}

class _AverageStats extends StatelessWidget {
  const _AverageStats({required this.details, required this.average});

  final SolveAverageDetails? details;
  final SolveAverageRecord average;

  @override
  Widget build(BuildContext context) {
    final metrics = details?.metrics;
    return _StatsGrid(
      values: [
        (
          Icons.visibility_outlined,
          'INSPECTION',
          _duration(metrics?.inspectionTime),
        ),
        (
          Icons.timer_outlined,
          'SOLVING TIME',
          switch (average.status) {
            SolveAverageStatus.completed => _duration(average.elapsed),
            SolveAverageStatus.dnf => 'DNF',
            SolveAverageStatus.unavailable => '—',
          },
        ),
        (
          Icons.psychology_outlined,
          'RECOGNITION',
          _duration(metrics?.recognitionTime),
        ),
        (
          Icons.touch_app_outlined,
          'EXECUTION',
          _duration(metrics?.executionTime),
        ),
        (Icons.sync_alt, 'TURNS', _decimal(metrics?.turns)),
        (Icons.speed, 'TPS', _decimal(metrics?.turnsPerSecond)),
        (
          Icons.fast_forward_outlined,
          'STEPS SKIPPED',
          _decimal(metrics?.skippedStages),
        ),
        (
          Icons.rotate_90_degrees_ccw_outlined,
          'REGRIPS',
          _decimal(metrics?.regrips),
        ),
      ],
    );
  }
}

class _AverageTps extends StatelessWidget {
  const _AverageTps({required this.details});

  final SolveAverageDetails? details;

  @override
  Widget build(BuildContext context) {
    final stages = details?.stages ?? const <SolveAverageStage>[];
    if (stages.isEmpty) {
      return const Center(child: Text('STEP DATA UNAVAILABLE'));
    }
    return _StageTpsChart(
      stages: [
        for (final stage in stages)
          (
            label: stage.kind.label,
            shortLabel: stage.kind.shortLabel,
            value: stage.turnsPerSecond,
            average: null,
          ),
      ],
    );
  }
}

class _AverageInfo extends StatelessWidget {
  const _AverageInfo({required this.details, required this.average});

  final SolveAverageDetails? details;
  final SolveAverageRecord average;

  String _solveCount(int count) => '$count ${count == 1 ? 'SOLVE' : 'SOLVES'}';

  @override
  Widget build(BuildContext context) => ListView(
    children: [
      _AverageInfoRow('RESULT', formatAverageResult(average)),
      _AverageInfoRow('WINDOW', '${average.kind.windowSize} SOLVES'),
      _AverageInfoRow(
        'TRIMMED',
        '${average.kind.trimCount} BEST + ${average.kind.trimCount} WORST',
      ),
      _AverageInfoRow(
        'SAME METHOD',
        details == null ? '—' : _solveCount(details!.eligibleSolveCount),
      ),
      _AverageInfoRow(
        'STEP DATA FROM',
        _solveCount(details?.telemetryContributorIds.length ?? 0),
      ),
      _AverageInfoRow('LAST SOLVE', formatSolveDateTime(average.createdAt)),
    ],
  );
}

class _AverageInfoRow extends StatelessWidget {
  const _AverageInfoRow(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) =>
      ListTile(dense: true, title: Text(label), trailing: Text(value));
}

class _SolveSummary extends StatelessWidget {
  const _SolveSummary({
    required this.solve,
    required this.analysis,
    required this.historical,
    required this.onDelete,
  });

  final SolveRecord solve;
  final SolveAnalysis? analysis;
  final bool historical;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final title = switch (solve.outcome) {
      SolveOutcome.completed => 'Solve complete',
      SolveOutcome.unknown => 'Attempt interrupted',
      _ => 'Attempt ended',
    };
    return Semantics(
      liveRegion: !historical,
      label: historical
          ? 'Solve from ${formatSolveDateTime(solve.createdAt)}'
          : '$title. Result: ${formatSolveResult(solve)}. '
                '${solve.measuredTurnCountFor(analysis)?.toString() ?? 'Unavailable'} turns. TPS ${solve.turnsPerSecondFor(analysis)?.toStringAsFixed(1) ?? 'unavailable'}.',
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  height: 18,
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        historical
                            ? formatSolveDateTime(solve.createdAt).toUpperCase()
                            : title.toUpperCase(),
                        maxLines: 1,
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: CrubikColors.primaryAccent,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 1.35,
                        ),
                      ),
                    ),
                  ),
                ),
                SizedBox(
                  height: 44,
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        formatSolveResult(solve),
                        key: const Key('finish-time'),
                        style: Theme.of(context).textTheme.headlineMedium
                            ?.copyWith(
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                              fontSize: 34,
                            ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          _SummaryMetric(
            icon: Icons.speed,
            label: 'TPS',
            value: solve.turnsPerSecondFor(analysis)?.toStringAsFixed(1) ?? '—',
            valueKey: const Key('finish-tps'),
          ),
          const SizedBox(width: 8),
          _SummaryMetric(
            icon: Icons.sync_alt,
            label: 'TURNS',
            value: solve.measuredTurnCountFor(analysis)?.toString() ?? '—',
            valueKey: const Key('finish-moves'),
          ),
          const SizedBox(width: 4),
          IconButton(
            key: const Key('delete-solve-button'),
            onPressed: onDelete,
            icon: const Icon(Icons.delete_outline, size: 20),
            tooltip: 'Delete solve',
          ),
        ],
      ),
    );
  }
}

class _SummaryMetric extends StatelessWidget {
  const _SummaryMetric({
    required this.icon,
    required this.label,
    required this.value,
    required this.valueKey,
  });

  final IconData icon;
  final String label;
  final String value;
  final Key valueKey;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 48,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          SizedBox(
            height: 18,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 11, color: CrubikColors.muted),
                  const SizedBox(width: 3),
                  Text(
                    label,
                    maxLines: 1,
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: CrubikColors.muted,
                      fontSize: 10,
                    ),
                  ),
                ],
              ),
            ),
          ),
          SizedBox(
            height: 44,
            child: Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  value,
                  key: valueKey,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

Future<bool> confirmSolveDeletion(
  BuildContext context,
  SolveRecord solve,
) async {
  final confirmed = await showDialog<bool>(
    context: context,
    useRootNavigator: false,
    builder: (context) => AlertDialog(
      title: const Text('Delete solve?'),
      content: Text(
        'Delete the attempt from ${formatSolveDateTime(solve.createdAt)} (${formatSolveResult(solve)})? This cannot be undone.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('CANCEL'),
        ),
        FilledButton(
          key: const Key('confirm-delete-solve'),
          onPressed: () => Navigator.pop(context, true),
          child: const Text('DELETE'),
        ),
      ],
    ),
  );
  return confirmed ?? false;
}

class _OverviewTab extends StatelessWidget {
  const _OverviewTab({
    required this.analysis,
    required this.stageAverages,
    required this.isDnf,
  });

  final SolveAnalysis? analysis;
  final Map<SolveStageKind, SolveStageTimingAverage> stageAverages;
  final bool isDnf;

  @override
  Widget build(BuildContext context) {
    final stages = _completedSteps(analysis);
    if (stages.isEmpty) {
      if (isDnf) {
        return const Center(child: Text('DNF · No completed steps recorded'));
      }
      return _AnalysisUnavailable(analysis: analysis);
    }
    final maximumMicroseconds = stages
        .map(
          (stage) => [
            _stackedTimingMicroseconds(
              stage.recognitionTime,
              stage.executionTime,
            ),
            _stackedTimingMicroseconds(
              stageAverages[stage.kind]?.recognitionTime,
              stageAverages[stage.kind]?.executionTime,
            ),
          ].reduce((current, value) => value > current ? value : current),
        )
        .fold<int>(1, (current, value) => value > current ? value : current);
    final axis = _ChartAxis.forMaximum(
      maximumMicroseconds / Duration.microsecondsPerSecond,
    );
    final chart = _StageColumnChart(
      axis: axis,
      axisKey: const Key('overview-axis'),
      suffix: 's',
      legend: _ChartLegend(
        items: [
          (color: _recognitionColor, label: 'Recognition'),
          (color: _executionColor, label: 'Execution'),
          (color: _averageRecognitionColor, label: 'Recognition Ao100'),
          (color: _averageExecutionColor, label: 'Execution Ao100'),
        ],
      ),
      columns: [
        for (final stage in stages)
          _StageBar(
            stage: stage,
            average: stageAverages[stage.kind],
            maximumMicroseconds: axis.maximum * Duration.microsecondsPerSecond,
          ),
      ],
    );
    if (!isDnf && analysis?.isComplete == true) return chart;
    return Column(
      children: [
        Text(
          isDnf ? 'DNF · Partial breakdown' : 'Partial breakdown · See Info',
          style: Theme.of(context).textTheme.labelSmall,
        ),
        Expanded(child: chart),
      ],
    );
  }
}

List<SolveStageAnalysis> _completedSteps(SolveAnalysis? analysis) =>
    analysis?.stages.where((step) => !step.interrupted).toList() ?? const [];

int _stackedTimingMicroseconds(Duration? recognition, Duration? execution) =>
    (recognition?.inMicroseconds ?? 0) + (execution?.inMicroseconds ?? 0);

class _ChartLegend extends StatelessWidget {
  const _ChartLegend({required this.items});

  final List<({Color color, String label})> items;

  @override
  Widget build(BuildContext context) => Wrap(
    alignment: WrapAlignment.end,
    spacing: 10,
    runSpacing: 3,
    children: [
      for (final item in items)
        _LegendItem(color: item.color, label: item.label),
    ],
  );
}

class _LegendItem extends StatelessWidget {
  const _LegendItem({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 7,
        height: 7,
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      ),
      const SizedBox(width: 3),
      Text(
        label,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
          color: CrubikColors.muted,
          fontSize: 8,
          fontWeight: FontWeight.w700,
        ),
      ),
    ],
  );
}

final class _ChartAxis {
  const _ChartAxis({required this.maximum, required this.step});

  factory _ChartAxis.forMaximum(double value) {
    final desiredStep = math.max(1.0, value / 6);
    var magnitude = 1;
    while (desiredStep > magnitude * 10) {
      magnitude *= 10;
    }
    final step = [1, 2, 5, 10]
        .map((factor) => factor * magnitude)
        .firstWhere((candidate) => candidate >= desiredStep);
    return _ChartAxis(
      maximum: step * math.max(3, (value / step).ceil()),
      step: step,
    );
  }

  final int maximum;
  final int step;

  int get tickCount => maximum ~/ step;
}

class _ChartScale extends StatelessWidget {
  const _ChartScale({
    required this.axis,
    required this.suffix,
    required this.bottomPadding,
    super.key,
  });

  final _ChartAxis axis;
  final String suffix;
  final double bottomPadding;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.labelSmall?.copyWith(
      color: CrubikColors.muted,
      fontSize: 9,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return SizedBox(
      width: 30,
      child: Padding(
        padding: EdgeInsets.only(bottom: bottomPadding),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            for (var value = axis.maximum; value >= 0; value -= axis.step)
              Text('$value$suffix', style: style),
          ],
        ),
      ),
    );
  }
}

class _ChartGridPainter extends CustomPainter {
  const _ChartGridPainter({
    required this.tickCount,
    required this.bottomPadding,
  });

  final int tickCount;
  final double bottomPadding;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = CrubikColors.border
      ..strokeWidth = 1;
    final chartHeight = size.height - bottomPadding;
    for (var tick = 0; tick <= tickCount; tick++) {
      final y = chartHeight * tick / tickCount;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
    }
  }

  @override
  bool shouldRepaint(covariant _ChartGridPainter oldDelegate) =>
      oldDelegate.tickCount != tickCount ||
      oldDelegate.bottomPadding != bottomPadding;
}

class _StageColumnChart extends StatelessWidget {
  const _StageColumnChart({
    required this.axis,
    required this.suffix,
    required this.legend,
    required this.columns,
    this.axisKey,
  });

  final _ChartAxis axis;
  final String suffix;
  final Widget legend;
  final List<Widget> columns;
  final Key? axisKey;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final textScale = MediaQuery.textScalerOf(context).scale(9) / 9;
      // Reserve space for the legend and tick labels before drawing the plot.
      // Short viewports already have an expanded-chart dialog.
      if (constraints.maxHeight >= 144 * textScale) return _plot(context);
      return Semantics(
        button: true,
        label: 'Expand chart',
        child: InkWell(
          key: const Key('expand-compact-chart'),
          onTap: () => showDialog<void>(
            context: context,
            useRootNavigator: false,
            builder: (context) => Dialog(
              insetPadding: const EdgeInsets.all(16),
              child: SizedBox(
                width: 720,
                height: math.min(500, MediaQuery.sizeOf(context).height - 32),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    children: [
                      Align(
                        alignment: Alignment.centerRight,
                        child: IconButton(
                          tooltip: 'Close chart',
                          icon: const Icon(Icons.close),
                          onPressed: () => Navigator.pop(context),
                          visualDensity: VisualDensity.compact,
                        ),
                      ),
                      Expanded(child: _plot(context)),
                    ],
                  ),
                ),
              ),
            ),
          ),
          child: const Center(
            child: Text('EXPAND CHART', style: TextStyle(fontSize: 9)),
          ),
        ),
      );
    },
  );

  Widget _plot(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(2, 6, 2, 2),
    child: Column(
      children: [
        Align(alignment: Alignment.centerRight, child: legend),
        const SizedBox(height: 6),
        Expanded(
          child: Row(
            children: [
              _ChartScale(
                key: axisKey,
                axis: axis,
                suffix: suffix,
                bottomPadding: 20,
              ),
              const SizedBox(width: 5),
              Expanded(
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: CustomPaint(
                        painter: _ChartGridPainter(
                          tickCount: axis.tickCount,
                          bottomPadding: 20,
                        ),
                      ),
                    ),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final column in columns) Expanded(child: column),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class _ChartStageColumn extends StatelessWidget {
  const _ChartStageColumn({
    required this.shortLabel,
    required this.tooltip,
    required this.barBuilder,
    this.tooltipKey,
    this.barWidth = 18,
  });

  final String shortLabel;
  final String tooltip;
  final Widget Function(double availableHeight, double widthScale) barBuilder;
  final double barWidth;
  final Key? tooltipKey;

  @override
  Widget build(BuildContext context) => Tooltip(
    key: tooltipKey,
    message: tooltip,
    triggerMode: TooltipTriggerMode.tap,
    showDuration: const Duration(seconds: 4),
    child: Semantics(
      button: true,
      label: tooltip.replaceAll('\n', '. '),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2),
        child: Column(
          children: [
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) => Align(
                  alignment: Alignment.bottomCenter,
                  child: barBuilder(
                    constraints.maxHeight,
                    (constraints.maxWidth / barWidth).clamp(0.0, 1.0),
                  ),
                ),
              ),
            ),
            SizedBox(
              height: 20,
              child: Padding(
                padding: const EdgeInsets.only(top: 5),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    shortLabel,
                    maxLines: 1,
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: CrubikColors.muted,
                      fontSize: 9,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _StageBar extends StatelessWidget {
  const _StageBar({
    required this.stage,
    required this.average,
    required this.maximumMicroseconds,
  });

  final SolveStageAnalysis stage;
  final SolveStageTimingAverage? average;
  final int maximumMicroseconds;

  @override
  Widget build(BuildContext context) {
    final recognition = stage.recognitionTime?.inMicroseconds ?? 0;
    final execution = stage.executionTime?.inMicroseconds ?? 0;
    final average = this.average;
    final averageRecognition = average?.recognitionTime?.inMicroseconds ?? 0;
    final averageExecution = average?.executionTime?.inMicroseconds ?? 0;
    final tooltip =
        '${stage.kind.label}\n'
        'Step ${_preciseDuration(stage.stepTime)}\n'
        'Recognition ${_preciseDuration(stage.recognitionTime)}\n'
        'Execution ${_preciseDuration(stage.executionTime)}'
        '${average == null ? '' : '\nRecognition Ao100 ${_preciseDuration(average.recognitionTime)}\nExecution Ao100 ${_preciseDuration(average.executionTime)}\n${average.sampleCount} ${average.sampleCount == 1 ? 'solve' : 'solves'}'}';
    return _ChartStageColumn(
      tooltipKey: Key('stage-bar-${stage.kind.serializedValue}'),
      shortLabel: stage.kind.shortLabel,
      tooltip: tooltip,
      barWidth: average == null ? 18 : 24,
      barBuilder: (height, scale) => Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          _StackedTimingBar(
            key: Key('stage-current-${stage.kind.serializedValue}'),
            recognitionMicroseconds: recognition,
            executionMicroseconds: execution,
            maximumMicroseconds: maximumMicroseconds,
            availableHeight: height,
            width: 18 * scale,
            recognitionColor: _recognitionColor,
            executionColor: _executionColor,
            showBorder: true,
          ),
          if (average != null)
            _StackedTimingBar(
              key: Key('stage-average-${stage.kind.serializedValue}'),
              recognitionMicroseconds: averageRecognition,
              executionMicroseconds: averageExecution,
              maximumMicroseconds: maximumMicroseconds,
              availableHeight: height,
              width: 6 * scale,
              recognitionColor: _averageRecognitionColor,
              executionColor: _averageExecutionColor,
              showBorder: false,
            ),
        ],
      ),
    );
  }
}

class _StackedTimingBar extends StatelessWidget {
  const _StackedTimingBar({
    required this.recognitionMicroseconds,
    required this.executionMicroseconds,
    required this.maximumMicroseconds,
    required this.availableHeight,
    required this.width,
    required this.recognitionColor,
    required this.executionColor,
    required this.showBorder,
    super.key,
  });

  final int recognitionMicroseconds;
  final int executionMicroseconds;
  final int maximumMicroseconds;
  final double availableHeight;
  final double width;
  final Color recognitionColor;
  final Color executionColor;
  final bool showBorder;

  @override
  Widget build(BuildContext context) {
    final total = recognitionMicroseconds + executionMicroseconds;
    final minimumHeight = math.min(2.0, availableHeight);
    final height = total == 0
        ? minimumHeight
        : (availableHeight * total / maximumMicroseconds).clamp(
            minimumHeight,
            availableHeight,
          );
    return Container(
      width: width,
      height: height,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(showBorder ? 4 : 2),
        ),
        border: showBorder ? Border.all(color: CrubikColors.border) : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (executionMicroseconds > 0)
            Expanded(
              flex: executionMicroseconds,
              child: ColoredBox(
                key: const Key('execution-segment'),
                color: executionColor,
              ),
            ),
          if (recognitionMicroseconds > 0)
            Expanded(
              flex: recognitionMicroseconds,
              child: ColoredBox(
                key: const Key('recognition-segment'),
                color: recognitionColor,
              ),
            ),
        ],
      ),
    );
  }
}

class _StepsTab extends StatelessWidget {
  const _StepsTab({required this.solve, required this.analysis});

  final SolveRecord solve;
  final SolveAnalysis? analysis;

  @override
  Widget build(BuildContext context) {
    final stages = analysis?.stages ?? const <SolveStageAnalysis>[];
    final isDnf = solve.outcome == SolveOutcome.dnf;
    if (!isDnf && stages.isEmpty) {
      return _AnalysisUnavailable(analysis: analysis);
    }
    return _StageMetricsTable(
      includeTotal: true,
      rows: [
        for (final stage in stages) _StageMetricRow.fromSolve(stage),
        if (isDnf || analysis?.isComplete == false)
          for (final kind in solve.method.stages.skip(stages.length))
            _StageMetricRow.notReached(kind),
      ],
    );
  }
}

class _StageMetricRow {
  const _StageMetricRow({
    required this.label,
    required this.shortLabel,
    required this.recognition,
    required this.execution,
    required this.stepTime,
    required this.turns,
    required this.tps,
    required this.regrips,
    this.totalTime,
    this.skipped = false,
    this.interrupted = false,
    this.isAverage = true,
  });

  factory _StageMetricRow.fromSolve(SolveStageAnalysis stage) =>
      _StageMetricRow(
        label: stage.kind.label,
        shortLabel: stage.kind.shortLabel,
        recognition: stage.recognitionTime,
        execution: stage.executionTime,
        stepTime: stage.stepTime,
        totalTime: stage.totalTime,
        turns: stage.moves.length.toDouble(),
        tps: stage.turnsPerSecond,
        regrips: stage.regripCount?.toDouble(),
        skipped: stage.skipped,
        interrupted: stage.interrupted,
        isAverage: false,
      );

  factory _StageMetricRow.notReached(SolveStageKind kind) => _StageMetricRow(
    label: kind.label,
    shortLabel: kind.shortLabel,
    recognition: null,
    execution: null,
    stepTime: null,
    turns: null,
    tps: null,
    regrips: null,
  );

  final String label;
  final String shortLabel;
  final Duration? recognition;
  final Duration? execution;
  final Duration? stepTime;
  final Duration? totalTime;
  final double? turns;
  final double? tps;
  final double? regrips;
  final bool skipped;
  final bool interrupted;
  final bool isAverage;
}

class _StageMetricsTable extends StatelessWidget {
  const _StageMetricsTable({required this.rows, this.includeTotal = false});

  final List<_StageMetricRow> rows;
  final bool includeTotal;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final wide = constraints.maxWidth >= 620;
      final headerStyle = Theme.of(context).textTheme.labelSmall?.copyWith(
        color: CrubikColors.muted,
        fontSize: wide ? 10 : 8,
        fontWeight: FontWeight.w700,
      );
      final valueStyle = Theme.of(context).textTheme.bodySmall?.copyWith(
        fontSize: wide ? 12 : 11,
        fontFeatures: const [FontFeature.tabularFigures()],
      );
      final dnfStyle = valueStyle?.copyWith(color: CrubikColors.danger);
      final headings = [
        'STEP',
        'RECOG',
        'EXEC',
        'TIME',
        if (includeTotal) 'TOTAL',
        'TURNS',
        'TPS',
        'REGRIP',
      ];
      return ListView(
        padding: const EdgeInsets.symmetric(vertical: 4),
        children: [
          Table(
            key: const Key('compact-steps-table'),
            columnWidths: {
              0: FlexColumnWidth(wide ? 2.4 : 1.4),
              for (var index = 1; index < headings.length; index++)
                index: FlexColumnWidth(index >= headings.length - 3 ? 0.8 : 1),
            },
            defaultVerticalAlignment: TableCellVerticalAlignment.middle,
            border: const TableBorder(
              horizontalInside: BorderSide(color: CrubikColors.border),
              bottom: BorderSide(color: CrubikColors.border),
            ),
            children: [
              TableRow(
                decoration: const BoxDecoration(color: CrubikColors.elevated),
                children: [
                  for (final heading in headings)
                    _StepCell(heading, style: headerStyle),
                ],
              ),
              for (final row in rows)
                TableRow(
                  children: [
                    _StepCell(
                      wide ? row.label.toUpperCase() : row.shortLabel,
                      style: valueStyle?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    _StepCell(
                      row.skipped ? '—' : _shortDuration(row.recognition),
                      style: valueStyle,
                    ),
                    _StepCell(
                      row.skipped ? '—' : _shortDuration(row.execution),
                      style: valueStyle,
                    ),
                    _StepCell(
                      row.interrupted
                          ? 'DNF'
                          : _shortDuration(row.skipped ? null : row.stepTime),
                      style: row.interrupted ? dnfStyle : valueStyle,
                    ),
                    if (includeTotal)
                      _StepCell(
                        row.interrupted
                            ? 'DNF'
                            : _shortDuration(
                                row.skipped ? null : row.totalTime,
                              ),
                        style: row.interrupted ? dnfStyle : valueStyle,
                      ),
                    _StepCell(
                      row.skipped
                          ? '—'
                          : row.turns?.toStringAsFixed(row.isAverage ? 1 : 0) ??
                                '—',
                      style: valueStyle,
                    ),
                    _StepCell(
                      row.skipped ? '—' : _decimal(row.tps),
                      style: valueStyle,
                    ),
                    _StepCell(
                      row.skipped
                          ? '—'
                          : row.regrips?.toStringAsFixed(
                                  row.isAverage ? 1 : 0,
                                ) ??
                                '—',
                      style: valueStyle,
                    ),
                  ],
                ),
            ],
          ),
        ],
      );
    },
  );
}

class _StepCell extends StatelessWidget {
  const _StepCell(this.value, {required this.style});

  final String value;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 7),
    child: FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: Text(value, maxLines: 1, style: style),
    ),
  );
}

class _SolutionTab extends StatelessWidget {
  const _SolutionTab({required this.analysis});

  final SolveAnalysis? analysis;

  @override
  Widget build(BuildContext context) {
    final analysis = this.analysis;
    if (analysis == null || analysis.stages.isEmpty) {
      return _AnalysisUnavailable(analysis: analysis);
    }
    return ListView.separated(
      padding: const EdgeInsets.symmetric(vertical: 4),
      itemCount: analysis.stages.length,
      separatorBuilder: (_, _) => const Divider(height: 1),
      itemBuilder: (context, index) {
        final stage = analysis.stages[index];
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 7),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 88,
                child: Text(
                  stage.kind.shortLabel,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: CrubikColors.muted,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Expanded(
                child: Text(
                  stage.skipped
                      ? 'SKIPPED'
                      : stage.moves.map((move) => move.notation).join(' '),
                  style: const TextStyle(
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _RecordedMovesTab extends StatefulWidget {
  const _RecordedMovesTab({
    required this.practice,
    required this.solve,
    required this.analysis,
    super.key,
  });

  final PracticeController practice;
  final SolveRecord solve;
  final SolveAnalysis? analysis;

  @override
  State<_RecordedMovesTab> createState() => _RecordedMovesTabState();
}

class _RecordedMovesTabState extends State<_RecordedMovesTab> {
  late final _recording = widget.practice.recordingFor(widget.solve);

  Widget _fallback(String message) {
    final analysis = widget.analysis;
    if (analysis != null &&
        analysis.stages.any((stage) => stage.moves.isNotEmpty)) {
      return _SolutionTab(analysis: analysis);
    }
    return Center(child: Text(message));
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.solve.hasRecording) {
      return _fallback('No moves recorded');
    }
    return FutureBuilder<SolveRecording?>(
      future: _recording,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        final recording = snapshot.data;
        if (recording == null || recording.moves.isEmpty) {
          return _fallback('Recorded moves unavailable');
        }
        return ListView(
          padding: const EdgeInsets.symmetric(vertical: 8),
          children: [
            Text(
              'RECORDED MOVES',
              style: Theme.of(context).textTheme.labelSmall,
            ),
            const SizedBox(height: 4),
            Text(recording.moves.map((event) => event.move.notation).join(' ')),
            if (recording.events.whereType<RecordedDataGap>().any(
              (gap) => gap.reason.interruptsMoveSequence,
            )) ...[
              const SizedBox(height: 8),
              const Text('Some moves were not recorded.'),
            ],
          ],
        );
      },
    );
  }
}

class _StatsTab extends StatelessWidget {
  const _StatsTab({required this.solve, required this.analysis});

  final SolveRecord solve;
  final SolveAnalysis? analysis;

  @override
  Widget build(BuildContext context) {
    final completeAnalysis = analysis?.isComplete == true ? analysis : null;
    final values = [
      (
        Icons.visibility_outlined,
        'INSPECTION',
        _duration(solve.inspectionElapsed),
      ),
      (
        Icons.timer_outlined,
        'SOLVING TIME',
        switch (solve.outcome) {
          SolveOutcome.completed when solve.isTimingReliable =>
            '${formatPracticeDuration(solve.elapsed)}S',
          _ => formatSolveResult(solve),
        },
      ),
      (
        Icons.psychology_outlined,
        'RECOGNITION',
        _duration(completeAnalysis?.totalRecognitionTime),
      ),
      (
        Icons.touch_app_outlined,
        'EXECUTION',
        _duration(completeAnalysis?.totalExecutionTime),
      ),
      (
        Icons.sync_alt,
        'TURNS',
        solve.measuredTurnCountFor(analysis)?.toString() ?? '—',
      ),
      (Icons.speed, 'TPS', _decimal(solve.turnsPerSecondFor(analysis))),
      (
        Icons.fast_forward_outlined,
        'STEPS SKIPPED',
        completeAnalysis?.skippedStageCount.toString() ?? '—',
      ),
      (Icons.rotate_90_degrees_ccw_outlined, 'REGRIPS', _regrips(analysis)),
    ];
    return _StatsGrid(values: values);
  }
}

class _StatsGrid extends StatelessWidget {
  const _StatsGrid({required this.values});

  final List<(IconData, String, String)> values;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final tileHeight = math.max(
        (constraints.maxWidth - 8) / 2 / 2.8,
        MediaQuery.textScalerOf(context).scale(56),
      );
      return GridView.builder(
        padding: const EdgeInsets.symmetric(vertical: 6),
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 2,
          mainAxisExtent: tileHeight,
          crossAxisSpacing: 8,
          mainAxisSpacing: 8,
        ),
        itemCount: values.length,
        itemBuilder: (context, index) {
          final value = values[index];
          return Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            decoration: BoxDecoration(
              color: CrubikColors.elevated,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: CrubikColors.border),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    value.$3,
                    semanticsLabel: value.$3 == '—' ? 'Unavailable' : null,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                const SizedBox(height: 2),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(value.$1, size: 12, color: CrubikColors.muted),
                    const SizedBox(width: 4),
                    Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          value.$2,
                          style: Theme.of(context).textTheme.labelSmall
                              ?.copyWith(
                                color: CrubikColors.muted,
                                fontSize: 9,
                              ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          );
        },
      );
    },
  );
}

class _TpsTab extends StatelessWidget {
  const _TpsTab({required this.analysis, required this.stageAverages});

  final SolveAnalysis? analysis;
  final Map<SolveStageKind, SolveStageTimingAverage> stageAverages;

  @override
  Widget build(BuildContext context) {
    final stages = _completedSteps(analysis);
    if (stages.isEmpty) {
      return _AnalysisUnavailable(analysis: analysis);
    }
    return _StageTpsChart(
      stages: [
        for (final stage in stages)
          (
            label: stage.kind.label,
            shortLabel: stage.kind.shortLabel,
            value: stage.turnsPerSecond,
            average: stageAverages[stage.kind]?.turnsPerSecond,
          ),
      ],
      showAverage: true,
    );
  }
}

class _StageTpsChart extends StatelessWidget {
  const _StageTpsChart({required this.stages, this.showAverage = false});

  final List<
    ({String label, String shortLabel, double? value, double? average})
  >
  stages;
  final bool showAverage;

  @override
  Widget build(BuildContext context) {
    final maximum = stages.fold<double>(1, (current, stage) {
      return math.max(current, math.max(stage.value ?? 0, stage.average ?? 0));
    });
    final axis = _ChartAxis.forMaximum(maximum);
    final averageColor = _averageColor(_tpsColor);
    return _StageColumnChart(
      axis: axis,
      axisKey: const Key('tps-axis'),
      suffix: '',
      legend: _ChartLegend(
        items: [
          (color: _tpsColor, label: 'TPS'),
          if (showAverage) (color: averageColor, label: 'TPS Ao100'),
        ],
      ),
      columns: [
        for (final stage in stages)
          _ChartStageColumn(
            tooltipKey: Key('tps-bar-${stage.shortLabel}'),
            shortLabel: stage.shortLabel,
            tooltip:
                '${stage.label}\nTPS ${_decimal(stage.value)}'
                '${stage.average == null ? '' : '\nTPS Ao100 ${_decimal(stage.average)}'}',
            barWidth: stage.average == null ? 18 : 24,
            barBuilder: (height, scale) => Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                _TpsBar(
                  key: Key('tps-current-${stage.shortLabel}'),
                  value: stage.value ?? 0,
                  maximum: axis.maximum,
                  availableHeight: height,
                  width: 18 * scale,
                  color: _tpsColor,
                  showBorder: true,
                ),
                if (stage.average != null)
                  _TpsBar(
                    key: Key('tps-average-${stage.shortLabel}'),
                    value: stage.average!,
                    maximum: axis.maximum,
                    availableHeight: height,
                    width: 6 * scale,
                    color: averageColor,
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

class _TpsBar extends StatelessWidget {
  const _TpsBar({
    required this.value,
    required this.maximum,
    required this.availableHeight,
    required this.width,
    required this.color,
    this.showBorder = false,
    super.key,
  });

  final double value;
  final int maximum;
  final double availableHeight;
  final double width;
  final Color color;
  final bool showBorder;

  @override
  Widget build(BuildContext context) => Container(
    width: width,
    height: availableHeight * (value / maximum).clamp(0.0, 1.0),
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(showBorder ? 4 : 2),
      ),
      border: showBorder ? Border.all(color: CrubikColors.border) : null,
    ),
  );
}

class _InfoTab extends StatelessWidget {
  const _InfoTab({required this.solve, required this.analysis});

  final SolveRecord solve;
  final SolveAnalysis? analysis;

  @override
  Widget build(BuildContext context) {
    final session = _InfoValue(label: 'SESSION', value: solve.sessionName);
    final method = _InfoValue(label: 'METHOD', value: solve.method.displayName);
    final input = _InfoValue(
      label: 'INPUT',
      value: solve.inputSource.displayLabel,
    );
    final cube = _InfoValue(
      label: 'CUBE',
      value: _protocolName(analysis?.protocolFamily),
    );
    final recordedAt = _InfoValue(
      label: solve.outcome == SolveOutcome.completed ? 'SOLVED' : 'RECORDED',
      value: formatSolveDateTime(solve.createdAt),
    );
    final issues = [
      if (!solve.isAverageEligible && solve.timingIssues.isEmpty)
        solve.outcome == SolveOutcome.unknown
            ? 'Finish could not be confirmed.'
            : 'Timing could not be verified.',
      for (final issue in solve.timingIssues)
        switch (issue) {
          SolveTimingIssue.startNotObserved => 'Start was not observed.',
          SolveTimingIssue.finishNotObserved =>
            'Exact finish time was not observed.',
          SolveTimingIssue.recoveryTimedOut =>
            'Telemetry recovery timed out; finish not confirmed.',
          SolveTimingIssue.finishBeforeStart =>
            'The finish timestamp was earlier than the start.',
          SolveTimingIssue.cubeConnectionLost =>
            'The attempt ended after losing the cube connection.',
          SolveTimingIssue.cubeReconnectTimedOut =>
            'The cube did not reconnect within two minutes.',
          SolveTimingIssue.cubeStateChangedWhileDisconnected =>
            'The cube returned in a different state. The attempt could not continue.',
        },
      for (final issue
          in analysis?.recordingIssues ?? const <RecordingGapReason>{})
        if (issue != RecordingGapReason.recoveryTimeout ||
            !solve.timingIssues.contains(SolveTimingIssue.recoveryTimedOut))
          _recordingIssueText(issue),
      if (analysis case final available?
          when !available.isComplete &&
              available.recordingIssues.isEmpty &&
              !solve.outcome.isFailure)
        if (available.failureReason case final reason?) reason,
    ];
    final scrambleLabel = Text(
      'SCRAMBLE',
      style: Theme.of(context).textTheme.labelSmall?.copyWith(
        color: CrubikColors.muted,
        fontSize: 9,
        fontWeight: FontWeight.w700,
      ),
    );
    final copyButton = IconButton(
      key: const Key('copy-completed-scramble'),
      visualDensity: VisualDensity.compact,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints.tightFor(width: 28, height: 28),
      onPressed: () async {
        await Clipboard.setData(ClipboardData(text: solve.scramble));
        if (!context.mounted) return;
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Scramble copied')));
      },
      icon: const Icon(Icons.copy, size: 14),
      tooltip: 'Copy scramble',
    );
    final scrambleText = Text(
      solve.scramble,
      key: const Key('completed-scramble'),
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
        color: CrubikColors.text,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final compact =
            constraints.maxHeight < 300 && constraints.maxWidth >= 420;
        return SingleChildScrollView(
          key: const Key('solve-info-scroll'),
          child: Padding(
            padding: EdgeInsets.symmetric(vertical: compact ? 2 : 7),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ...compact
                    ? [
                        Row(
                          children: [
                            for (final field in [
                              session,
                              method,
                              input,
                              cube,
                            ]) ...[
                              Expanded(child: field),
                              if (field != cube) const SizedBox(width: 8),
                            ],
                          ],
                        ),
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            Expanded(child: recordedAt),
                            scrambleLabel,
                            const SizedBox(width: 4),
                            copyButton,
                          ],
                        ),
                        const SizedBox(height: 3),
                        scrambleText,
                      ]
                    : [
                        Row(
                          children: [
                            Expanded(child: session),
                            const SizedBox(width: 14),
                            Expanded(child: method),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(child: input),
                            const SizedBox(width: 14),
                            Expanded(child: cube),
                          ],
                        ),
                        const SizedBox(height: 10),
                        recordedAt,
                        const SizedBox(height: 10),
                        const Divider(height: 1),
                        const SizedBox(height: 7),
                        Row(
                          children: [scrambleLabel, const Spacer(), copyButton],
                        ),
                        scrambleText,
                      ],
                if (issues.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  _InfoValue(
                    label: 'ISSUES',
                    value: issues.join('\n'),
                    multiline: true,
                  ),
                ],
                if (solve.outcome == SolveOutcome.dnf) ...[
                  const SizedBox(height: 8),
                  const _InfoValue(
                    label: 'AVERAGES',
                    value:
                        'Counts as DNF in Ao windows. Not used in step averages.',
                    multiline: true,
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

class _InfoValue extends StatelessWidget {
  const _InfoValue({
    required this.label,
    required this.value,
    this.multiline = false,
  });

  final String label;
  final String value;
  final bool multiline;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        label,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
          color: CrubikColors.muted,
          fontSize: 9,
          fontWeight: FontWeight.w700,
        ),
      ),
      const SizedBox(height: 1),
      Text(
        multiline ? value : value.toUpperCase(),
        maxLines: multiline ? null : 1,
        overflow: multiline ? null : TextOverflow.ellipsis,
        style: Theme.of(context).textTheme.bodySmall,
      ),
    ],
  );
}

class _AnalysisUnavailable extends StatelessWidget {
  const _AnalysisUnavailable({required this.analysis});

  final SolveAnalysis? analysis;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Text(
        analysis?.recordingIssues.isNotEmpty == true
            ? 'Step breakdown unavailable. See Info → Issues.'
            : analysis?.failureReason ??
                  'Detailed analysis requires a complete smart-cube recording.',
        textAlign: TextAlign.center,
        style: Theme.of(context).textTheme.bodySmall,
      ),
    ),
  );
}

String _recordingIssueText(RecordingGapReason reason) => switch (reason) {
  RecordingGapReason.cubeClockDiscontinuity =>
    'The cube clock reset or jumped. The interval across the reset is unavailable; recorded moves can still identify steps.',
  RecordingGapReason.missedMoves =>
    'Some moves were not recorded. Only steps confirmed before the gap can be shown.',
  RecordingGapReason.recoveryTimeout =>
    'Telemetry recovery timed out. Moves after the gap could not be verified.',
  RecordingGapReason.malformedPacket =>
    'A cube message could not be read. Moves after that point could not be verified.',
  RecordingGapReason.connectionDiscontinuity =>
    'The cube disconnected. Moves after the disconnect could not be verified.',
  RecordingGapReason.stateTransition =>
    'The cube reported a state that the recorded moves could not explain.',
};

String _duration(Duration? value) {
  if (value == null) return '—';
  return '${(value.inMicroseconds / 1000000).toStringAsFixed(2)}S';
}

String _shortDuration(Duration? value) {
  if (value == null) return '—';
  return (value.inMicroseconds / Duration.microsecondsPerSecond)
      .toStringAsFixed(2);
}

String _preciseDuration(Duration? value) {
  if (value == null) return '—';
  return '${(value.inMicroseconds / Duration.microsecondsPerSecond).toStringAsFixed(3)}s';
}

String _decimal(double? value) => value?.toStringAsFixed(1) ?? '—';

String _regrips(SolveAnalysis? analysis) {
  if (analysis == null || !analysis.isComplete || analysis.stages.isEmpty) {
    return '—';
  }
  final values = analysis.stages.map((stage) => stage.regripCount);
  if (values.any((value) => value == null)) return '—';
  return values.fold<int>(0, (sum, value) => sum + value!).toString();
}

String _protocolName(String? value) => switch (value) {
  'gan' => 'GAN',
  'moyu_ai_2023' => 'MoYu AI 2023',
  'moyu32' => 'MoYu 32',
  'moyu_mhc' => 'MoYu MHC',
  'unknown' || null => 'Not recorded',
  final String value => value.replaceAll('_', ' '),
};
