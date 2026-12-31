import 'dart:async';

import 'package:crubik/core/theme/app_theme.dart';
import 'package:crubik/features/cube/application/cube_connection_controller.dart';
import 'package:crubik/features/cube/domain/cube_model.dart';
import 'package:crubik/features/practice/application/charts/chart_config.dart';
import 'package:crubik/features/practice/application/charts/dashboard_settings.dart';
import 'package:crubik/features/practice/application/practice_controller.dart';
import 'package:crubik/features/practice/application/practice_input_coordinator.dart';
import 'package:crubik/features/practice/domain/solve_record.dart';
import 'package:crubik/features/practice/presentation/charts/analyze_view.dart';
import 'package:crubik/features/practice/presentation/practice_page.dart';
import 'package:crubik/features/practice/presentation/widgets/practice_connection.dart';
import 'package:crubik/features/practice/presentation/widgets/session_settings.dart';
import 'package:flutter/material.dart';

import 'preview_data.dart';
import 'charts/charts_preview.dart';

enum PreviewScenario {
  input,
  demo,
  scramble,
  wrongTurn,
  unsolved,
  inspection,
  solving,
  finish,
  history,
  emptyHistory,
  discovery,
  connected,
  sessions,
}

class CrubikPreview extends StatefulWidget {
  const CrubikPreview({required this.scenario, this.chartsStory, super.key});

  final PreviewScenario scenario;
  final ChartsStory? chartsStory;

  @override
  State<CrubikPreview> createState() => _CrubikPreviewState();
}

class _CrubikPreviewState extends State<CrubikPreview> {
  final _repository = MemorySolveHistoryRepository();
  late final PreviewClock _clock;
  late final PreviewCubeGateway _gateway;
  late final PracticeController _practice;
  late final CubeConnectionController _connection;
  late final PracticeInputCoordinator _input;
  late final Future<void> _ready;
  final _chartDrafts = ChartDrafts();
  late final _dashboardSettings = DashboardSettings(
    switch (widget.chartsStory) {
      final story? => WidgetbookDashboardStore(story),
      null => null,
    },
  );
  late final _initialChart = switch (widget.chartsStory) {
    ChartsStory.explore => trendChart(ChartMetric.time),
    ChartsStory.filtered => comparisonChart(),
    ChartsStory.buckets => defaultCharts()[1],
    _ => null,
  };
  bool _openedDialog = false;

  @override
  void initState() {
    super.initState();
    final isFinish = widget.scenario == PreviewScenario.finish;
    _clock = PreviewClock(live: false);
    _gateway = PreviewCubeGateway(_clock);
    _connection = CubeConnectionController(gateway: _gateway);
    final scrambles = isFinish
        ? [finishPreviewScramble, ...previewScrambles]
        : previewScrambles;
    var next = 0;
    _practice = PracticeController(
      nextScramble: () => scrambles[next++ % scrambles.length],
      repository: _repository,
      monotonicClock: _clock,
      preInspectionDelay: switch (widget.scenario) {
        PreviewScenario.inspection ||
        PreviewScenario.solving ||
        PreviewScenario.finish => Duration.zero,
        _ => PracticeController.defaultPreInspectionDelay,
      },
    );
    _input = PracticeInputCoordinator(
      practiceController: _practice,
      connectionController: _connection,
    );
    _ready = _prepareScenario();
  }

  Future<void> _prepareScenario() async {
    if (widget.scenario != PreviewScenario.emptyHistory &&
        widget.chartsStory != ChartsStory.empty) {
      await seedPreviewHistory(
        _repository,
        charts: widget.chartsStory != null,
        noTelemetry: widget.chartsStory == ChartsStory.noTelemetry,
      );
    }
    if (!mounted) return;
    await _practice.initialize();
    if (!mounted) return;
    if (widget.chartsStory != null) {
      await Future.wait(
        _practice.allSolves
            .where((solve) => solve.hasUsableStepAnalysis)
            .map(_practice.analysisFor),
      );
      if (!mounted) return;
    }

    switch (widget.scenario) {
      case PreviewScenario.input:
      case PreviewScenario.history:
      case PreviewScenario.emptyHistory:
        break;
      case PreviewScenario.demo:
      case PreviewScenario.sessions:
        _practice.activateDemoInput();
      case PreviewScenario.discovery:
        await _connection.startScan();
      case PreviewScenario.scramble:
      case PreviewScenario.wrongTurn:
      case PreviewScenario.unsolved:
      case PreviewScenario.inspection:
      case PreviewScenario.solving:
      case PreviewScenario.finish:
      case PreviewScenario.connected:
        await _input.connect(PreviewCubeGateway.candidate);
        if (mounted) await _prepareSmartCube(_gateway.session!);
    }
    if (mounted) _clock.resume();
  }

  Future<void> _prepareSmartCube(PreviewCubeSession cube) async {
    final scramble = _practice.scramble;
    switch (widget.scenario) {
      case PreviewScenario.unsolved:
        cube.reportState(CubeState.solved()..apply(CubeMove.parse('D')));
      case PreviewScenario.scramble:
      case PreviewScenario.wrongTurn:
        for (final move in scramble.moves.take(7)) {
          cube.turn(move);
        }
        if (widget.scenario == PreviewScenario.wrongTurn) {
          cube.turn(CubeMove.parse('F'));
        }
      case PreviewScenario.finish:
      case PreviewScenario.inspection:
      case PreviewScenario.solving:
        for (final move in scramble.moves) {
          cube.turn(move);
        }
        // Let the connection deliver the final scramble turn before advancing
        // the clock; it starts the real inspection phase.
        await Future<void>.delayed(Duration.zero);
        if (!mounted) return;
        if (widget.scenario == PreviewScenario.finish) {
          _clock.advance(const Duration(milliseconds: 4630));
          replayPreviewFinish(_clock, cube);
        } else {
          _clock.advance(const Duration(seconds: 4));
          if (widget.scenario == PreviewScenario.inspection) return;
          for (final move in scramble.inverse.moves.take(4)) {
            _clock.advance(const Duration(milliseconds: 1350));
            cube.turn(move);
          }
        }
        await Future<void>.delayed(Duration.zero);
      default:
        break;
    }
  }

  void _openScenarioDialog(BuildContext context) {
    if (_openedDialog) return;
    final scenario = widget.scenario;
    if (scenario != PreviewScenario.sessions &&
        scenario != PreviewScenario.discovery &&
        scenario != PreviewScenario.connected) {
      return;
    }
    _openedDialog = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !context.mounted) return;
      if (scenario == PreviewScenario.sessions) {
        unawaited(showPracticeSessionDialog(context, practice: _practice));
      } else {
        unawaited(
          showPracticeConnectionDialog(
            context,
            practice: _practice,
            connection: _connection,
            onUseDemoCube: _input.useDemoCube,
            onExitDemo: _input.exitDemo,
            onConnect: _input.connect,
            onStopDiscovery: _input.stopDiscovery,
            onResetCubeState: _input.resetCubeStateToSolved,
          ),
        );
      }
    });
  }

  @override
  void dispose() {
    _input.dispose();
    _connection.dispose();
    _practice.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: CrubikTheme.dark.copyWith(platform: Theme.of(context).platform),
    home: FutureBuilder<void>(
      future: _ready,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Scaffold(body: Center(child: Text('${snapshot.error}')));
        }
        if (snapshot.connectionState != ConnectionState.done) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }
        _openScenarioDialog(context);
        return PracticePage(
          practiceController: _practice,
          inputCoordinator: _input,
          connectionController: _connection,
          analyzeBuilder: (mobile) => AnalyzeView(
            practice: _practice,
            mobile: mobile,
            settings: _dashboardSettings,
            drafts: _chartDrafts,
            startsInHistory:
                widget.chartsStory == null ||
                widget.chartsStory == ChartsStory.history,
            initialChart: _initialChart,
          ),
          initialDestination: switch (widget.scenario) {
            PreviewScenario.history ||
            PreviewScenario.emptyHistory => PracticeDestination.analyze,
            _ => PracticeDestination.practice,
          },
        );
      },
    ),
  );
}
