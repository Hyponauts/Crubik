import 'dart:async';
import 'dart:math' as math;

import 'package:crubik/core/time/monotonic_clock.dart';
import 'package:crubik/features/cube/application/cube_connection_gateway.dart';
import 'package:crubik/features/cube/domain/cube_connection_diagnostics.dart';
import 'package:crubik/features/cube/domain/cube_model.dart';
import 'package:crubik/features/cube/domain/smart_cube_device.dart';
import 'package:crubik/features/cube/domain/smart_cube_event.dart';
import 'package:crubik/features/practice/domain/solve_analysis.dart';
import 'package:crubik/features/practice/domain/solve_method.dart';
import 'package:crubik/features/practice/domain/practice_session.dart';
import 'package:crubik/features/practice/domain/solve_record.dart';

final previewScrambles = [
  CubeScramble.parse("F2 U R2 B2 U B2 U' B2 R2 B' R' B2 D' B2 U2 F2 D B' R'"),
  CubeScramble.parse("F2 L2 D' U' B2 R2 D F2 L2 D R B U2 R F' D' U B2 L R' F"),
];

// This short scramble and the replay below reach the same facelets. The replay
// is a CFOP reconstruction, not the inverse of the displayed scramble.
final finishPreviewScramble = CubeScramble.parse(
  "D2 R2 F2 U F2 U R2 U' B2 U2 F U F R F U R' D2 L2 U",
);

void replayPreviewFinish(PreviewClock clock, PreviewCubeSession cube) {
  const initialPose = CubeOrientation(x: 0, y: 0, z: 0, w: 1);
  const rotatedPose = CubeOrientation(x: 0, y: 0.707107, z: 0, w: 0.707107);
  cube.orient(initialPose);

  const steps = [
    (0, 480, false, "B L' B2 U2 F2 B'"), // Cross
    (920, 330, true, "F' U F B U' B' U2 R U R'"), // F2L 1
    (1380, 335, false, "U L' U' L U' L' U L U' F U' F'"), // F2L 2
    (430, 290, true, "U' R' U R"), // F2L 3
    (1120, 360, false, "L U L' U2 L U' L' U L U L'"), // F2L 4
    (1300, 265, false, "U L U2 L' U' L U' L'"), // OLL
    (1890, 255, true, "U R U R' U' R' F R2 U' R' U' R U R' F'"), // PLL
  ];
  var pose = initialPose;
  for (final (recognitionMs, turnMs, regrip, algorithm) in steps) {
    if (regrip) {
      pose = pose == initialPose ? rotatedPose : initialPose;
      for (var sample = 0; sample < 3; sample++) {
        clock.advance(const Duration(milliseconds: 40));
        cube.orient(pose);
      }
    }
    clock.advance(Duration(milliseconds: recognitionMs - (regrip ? 120 : 0)));
    for (final (index, move) in CubeScramble.parse(algorithm).moves.indexed) {
      if (index > 0) {
        final variationMs = (index % 5 - 2) * 24;
        clock.advance(Duration(milliseconds: turnMs + variationMs));
      }
      cube.turn(move);
    }
  }
}

Future<void> seedPreviewHistory(
  MemorySolveHistoryRepository repository, {
  bool charts = false,
  bool noTelemetry = false,
}) async {
  final count = charts ? 240 : 110;
  final today = DateTime.now();
  final lastDay = DateTime(today.year, today.month, today.day - 1, 17);
  int offset(int index) => index ~/ 5 * 2 + index ~/ 24;
  final firstDay = lastDay.subtract(Duration(days: offset(count)));
  for (var ordinal = 1; ordinal <= count + (charts ? 48 : 0); ordinal++) {
    final training = ordinal > count;
    final index = training ? ordinal - count : ordinal;
    final method = SolveMethodConfig.preset(
      training || index % 8 == 0
          ? SolveMethodPreset.fourLookCfop
          : SolveMethodPreset.cfop,
    );
    final stages = <SolveStageAnalysis>[];
    var total = Duration.zero;
    for (final (position, kind) in method.stages.indexed) {
      final skipped =
          charts && position == method.stages.length - 1 && index % 17 == 0;
      final scale = charts
          ? 1.20 + (count - index) / count * .48 + math.sin(index * 2.37) * .19
          : 1.0;
      final recognition = skipped || position == 0
          ? Duration.zero
          : Duration(
              milliseconds: ((300 + (index + 3 * position) % 9 * 155) * scale)
                  .round(),
            );
      final execution = skipped
          ? Duration.zero
          : Duration(
              milliseconds:
                  ((2100 + (index + position) % 6 * 390) * scale).round() +
                  (charts &&
                          position == method.stages.length - 1 &&
                          index % 67 == 0
                      ? 26000
                      : 0),
            );
      final moves = previewScrambles[index % 2].moves;
      total += recognition + execution;
      stages.add(
        SolveStageAnalysis(
          kind: kind,
          recognitionTime: recognition,
          executionTime: execution,
          totalTime: total,
          moves: skipped
              ? []
              : moves.skip(position).take(7 + (index + position) % 7).toList(),
          regripCount: skipped
              ? 0
              : index % 10 == 0
              ? null
              : (index + position) % 3,
          skipped: skipped,
        ),
      );
    }
    final unavailable = charts ? index % 53 == 0 : index == 109;
    final dnf = charts ? index % 47 == 0 : index == 110;
    final hasAnalysis = !noTelemetry && index % 9 != 0 && !unavailable && !dnf;
    final solve = SolveRecord(
      id: training ? 'preview-training-$index' : 'preview-$index',
      sessionId: training
          ? 'preview-training'
          : PracticeSession.defaultSession().id,
      sessionName: training
          ? 'Training'
          : PracticeSession.defaultSession().name,
      scramble: previewScrambles[index % 2].toString(),
      elapsed: total,
      moveCount: stages.fold(0, (sum, step) => sum + step.moves.length),
      isMoveCountReliable: !noTelemetry,
      createdAt: charts
          ? firstDay.add(
              Duration(days: offset(index), minutes: (index % 5) * 7),
            )
          : DateTime.utc(2026, 12, 4, 18, index * 3),
      inputSource: SolveInputSource.smartCube,
      inspectionElapsed: const Duration(seconds: 8),
      startTrigger: SolveStartTrigger.firstMove,
      method: method,
      outcome: unavailable
          ? SolveOutcome.unknown
          : dnf
          ? SolveOutcome.dnf
          : SolveOutcome.completed,
      timingIssues: {if (unavailable) SolveTimingIssue.cubeConnectionLost},
    );
    await repository.add(solve);
    if (!hasAnalysis) continue;
    await repository.saveAnalysis(
      solve.id,
      SolveAnalysis(
        analyzerVersion: currentSolveAnalyzerVersion,
        method: method,
        protocolFamily: 'gan',
        createdAt: solve.createdAt,
        isComplete: true,
        stages: stages,
      ),
    );
  }
}

final class PreviewClock implements MonotonicClock {
  PreviewClock({bool live = true}) {
    if (live) resume();
  }

  final _stopwatch = Stopwatch();
  Duration _offset = Duration.zero;

  @override
  Duration get now => _stopwatch.elapsed + _offset;

  void advance(Duration duration) => _offset += duration;

  void resume() => _stopwatch.start();
}

final class PreviewCubeGateway implements CubeConnectionGateway {
  PreviewCubeGateway(this._clock);

  static const candidate = CubeDeviceCandidate(
    id: 'widgetbook-cube',
    name: 'GAN preview cube',
    vendor: CubeVendor.gan,
    protocolFamily: CubeProtocolFamily.gan,
    supportStatus: CubeSupportStatus.supported,
    adapterId: 'widgetbook',
  );

  final MonotonicClock _clock;
  final _scan = StreamController<CubeDeviceCandidate>.broadcast();
  PreviewCubeSession? session;

  @override
  Stream<CubeDeviceCandidate> get scanResults => _scan.stream;

  @override
  List<String> get supportedProtocolDisplayNames => ['GAN', 'MoYu'];

  @override
  Future<bool> isBluetoothAvailable() async => true;

  @override
  Future<bool> hasPermissions() async => true;

  @override
  Future<void> requestPermissions() async {}

  @override
  Future<void> startScan() async {
    if (!_scan.isClosed) _scan.add(candidate);
  }

  @override
  Future<void> stopScan() async {}

  @override
  Future<SmartCubeSession> connect(
    CubeDeviceCandidate device, {
    CubeDiagnosticSink? onDiagnostic,
  }) async => session = PreviewCubeSession(_clock);

  @override
  Future<void> close() => _scan.close();
}

final class PreviewCubeSession
    implements SmartCubeSession, ResettableSmartCubeSession {
  PreviewCubeSession(this._clock);

  final MonotonicClock _clock;
  final _events = StreamController<SmartCubeEvent>.broadcast(sync: true);
  CubeState _state = CubeState.solved();
  int _serial = 0;

  @override
  CubeCapabilities get capabilities => const CubeCapabilities(
    initialState: true,
    battery: true,
    gyroscope: true,
  );

  @override
  Stream<SmartCubeEvent> get events => _events.stream;

  @override
  Stream<int> get batteryLevels => Stream.value(84);

  @override
  Stream<bool> get connectionStates => const Stream.empty();

  void reportState(CubeState state) {
    _state = state;
    _events.add(
      SmartCubeStateEvent(
        state: state.copy(),
        serial: _serial,
        receivedAt: DateTime.now(),
        hostTimestamp: _clock.now,
      ),
    );
  }

  void turn(CubeMove move) {
    _state.apply(move);
    _events.add(
      SmartCubeMoveEvent(
        move: move,
        serial: ++_serial,
        receivedAt: DateTime.now(),
        hostTimestamp: _clock.now,
      ),
    );
  }

  void orient(CubeOrientation orientation) {
    _events.add(
      SmartCubeOrientationEvent(
        orientation: orientation,
        receivedAt: DateTime.now(),
        hostTimestamp: _clock.now,
      ),
    );
  }

  @override
  Future<void> start() => requestState();

  @override
  Future<void> requestState() async => reportState(_state);

  @override
  Future<void> resetStateToSolved() async => reportState(CubeState.solved());

  @override
  Future<void> close() => _events.close();
}
