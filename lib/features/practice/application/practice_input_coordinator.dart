import 'dart:async';

import '../../cube/application/cube_connection_controller.dart';
import '../../cube/domain/smart_cube_device.dart';
import '../../cube/domain/smart_cube_event.dart';
import 'practice_controller.dart';

/// Coordinates the selected practice input with the physical BLE session.
///
/// Demo selection belongs here rather than in [CubeConnectionController],
/// which is intentionally limited to discovery and physical cube sessions.
final class PracticeInputCoordinator {
  static const _reconnectRetryInterval = Duration(seconds: 3);

  PracticeInputCoordinator({
    required PracticeController practiceController,
    required CubeConnectionController connectionController,
  }) : _practice = practiceController,
       _connection = connectionController {
    _connection.addListener(_handleConnectionChange);
    _practice.addListener(_handlePracticeChange);
    _cubeEventSubscription = _connection.events.listen(_handleCubeEvent);
    _handleConnectionChange();
    if (_connection.latestStateEvent case final state?
        when _connection.isConnected) {
      _applyCubeEvent(state);
    }
  }

  final PracticeController _practice;
  final CubeConnectionController _connection;
  late final StreamSubscription<SmartCubeEvent> _cubeEventSubscription;
  SmartCubeStateEvent? _lastAppliedStateEvent;
  ConnectedCube? _handledCubeLoss;
  ConnectedCube? _recoveringCube;
  Timer? _reconnectRetry;
  bool _isStartingReconnect = false;
  int _manualConnectionRequests = 0;
  bool _disposed = false;

  Future<void> useDemoCube() async {
    // Stopping a reconnect scan can leave the link already disconnected, so
    // explicitly save the interrupted attempt before changing input modes.
    if (_practice.isRecoveringCube) _practice.endCubeRecovery();
    await _connection.stopScan();
    if (_connection.status != CubeConnectionStatus.disconnected ||
        _connection.connectedCube != null) {
      await _connection.disconnect();
    }
    _practice.activateDemoInput();
  }

  void exitDemo() => _practice.clearDemoInput();

  Future<void> stopDiscovery() {
    _cancelReconnectRetry();
    return _connection.stopScan();
  }

  Future<void> resetCubeStateToSolved() =>
      _practice.resetCubeState(_connection.resetCubeStateToSolved);

  Future<void> connect(CubeDeviceCandidate device) async {
    final previousCubeId = _connection.connectedCube?.id;
    if (previousCubeId != null &&
        previousCubeId != device.id &&
        _practice.attemptInProgress) {
      _practice.markSmartCubeDisconnected(allowRecovery: false);
    }
    if (_practice.inputMode == PracticeInputMode.demo) {
      _practice.clearDemoInput();
    }
    _manualConnectionRequests++;
    try {
      await _connection.connect(device);
    } finally {
      _manualConnectionRequests--;
    }
  }

  void _handleConnectionChange() {
    if (_disposed) return;
    switch (_connection.status) {
      case CubeConnectionStatus.connected:
        final connectedCube = _connection.connectedCube;
        final replacedCube =
            _recoveringCube != null && connectedCube?.id != _recoveringCube!.id;
        if (replacedCube) {
          _practice.endCubeRecovery();
        }
        _practice.activateSmartCubeInput(
          protocolFamily: connectedCube?.protocolFamily,
          capabilities: connectedCube?.capabilities,
        );
        if (_connection.latestStateEvent case final state? when replacedCube) {
          _applyCubeEvent(state);
        }
      case CubeConnectionStatus.disconnected || CubeConnectionStatus.error:
        _lastAppliedStateEvent = null;
        if (!_practice.smartCubeWorkflowActive) return;
        final lostCube = _connection.unexpectedlyDisconnectedCube;
        if (lostCube != null && !identical(lostCube, _handledCubeLoss)) {
          _handledCubeLoss = lostCube;
          if (_recoveringCube != null) return;
          _practice.markSmartCubeDisconnected(
            allowRecovery: _connection.supportsAutomaticReconnect,
          );
          if (_practice.isRecoveringCube) _startCubeRecovery(lostCube);
        } else if (!_practice.isRecoveringCube || lostCube == null) {
          _practice.markSmartCubeDisconnected(allowRecovery: false);
        }
      case CubeConnectionStatus.scanning || CubeConnectionStatus.connecting:
      // These are transitional states, not a lost physical link.
    }
  }

  void _startCubeRecovery(ConnectedCube cube) {
    _recoveringCube = cube;
    _reconnectRetry?.cancel();
    _reconnectRetry = Timer.periodic(
      _reconnectRetryInterval,
      (_) => unawaited(_retryCubeConnection(cube)),
    );
    unawaited(_retryCubeConnection(cube));
  }

  Future<void> _retryCubeConnection(ConnectedCube cube) async {
    bool stillNeeded() =>
        !_disposed &&
        _manualConnectionRequests == 0 &&
        _reconnectRetry != null &&
        identical(_recoveringCube, cube) &&
        _practice.isRecoveringCube;

    if (!stillNeeded() || _isStartingReconnect) return;
    _isStartingReconnect = true;
    try {
      await _connection.reconnectLostCube(cube, stillNeeded: stillNeeded);
    } finally {
      _isStartingReconnect = false;
    }
  }

  void _handlePracticeChange() {
    if (_recoveringCube != null && !_practice.isRecoveringCube) {
      _stopCubeRecovery();
    }
  }

  void _stopCubeRecovery() {
    _cancelReconnectRetry();
    _recoveringCube = null;
    // A handshake already in flight can finish for the next attempt.
    // It may not reopen the interrupted attempt.
    unawaited(_connection.stopAutomaticReconnect());
  }

  void _cancelReconnectRetry() {
    _reconnectRetry?.cancel();
    _reconnectRetry = null;
  }

  void _handleCubeEvent(SmartCubeEvent event) {
    if (_disposed) return;
    if (_connection.status != CubeConnectionStatus.connecting &&
        _connection.status != CubeConnectionStatus.connected) {
      return;
    }
    if (_recoveringCube case final recovering?) {
      final deviceId =
          _connection.connectedCube?.id ?? _connection.connectingDeviceId;
      if (deviceId != recovering.id) return;
    }
    // Initial state can be replayed while the BLE controller is still
    // completing its subscriptions. Select the physical workflow first so
    // the event and its lifecycle transition are applied in one place.
    _practice.activateSmartCubeInput();
    _applyCubeEvent(event);
  }

  void _applyCubeEvent(SmartCubeEvent event) {
    switch (event) {
      case SmartCubeMoveEvent() ||
          SmartCubeOrientationEvent() ||
          SmartCubeCapabilitiesEvent() ||
          SmartCubeDataGapEvent():
        _practice.handleSmartCubeEvent(event);
      case final SmartCubeStateEvent stateEvent:
        if (identical(stateEvent, _lastAppliedStateEvent)) return;
        _lastAppliedStateEvent = stateEvent;
        _practice.handleSmartCubeEvent(stateEvent);
    }
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _connection.removeListener(_handleConnectionChange);
    _practice.removeListener(_handlePracticeChange);
    if (_recoveringCube != null) _stopCubeRecovery();
    unawaited(_cubeEventSubscription.cancel());
  }
}
