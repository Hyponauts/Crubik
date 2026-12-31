import 'dart:typed_data';

import '../domain/cube_model.dart';
import '../domain/smart_cube_device.dart';
import '../domain/smart_cube_event.dart';
import 'cube_packet_cipher.dart';
import 'packet_bit_view.dart';

export 'cube_packet_cipher.dart' show cubeMacSalt, normalizeCubeMac;

// Protocol constants and packet layouts are adapted from the MIT-licensed
// gan-web-bluetooth project by Andy Fedotov. See THIRD_PARTY_NOTICES.md.
const ganGen2Service = '6e400001-b5a3-f393-e0a9-e50e24dc4179';
const ganGen2CommandCharacteristic = '28be4a4a-cd67-11e9-a32f-2a2ae2dbcce4';
const ganGen2StateCharacteristic = '28be4cb6-cd67-11e9-a32f-2a2ae2dbcce4';

const ganGen3Service = '8653000a-43e6-47b7-9cb0-5fc21d4ae340';
const ganGen3CommandCharacteristic = '8653000c-43e6-47b7-9cb0-5fc21d4ae340';
const ganGen3StateCharacteristic = '8653000b-43e6-47b7-9cb0-5fc21d4ae340';

const ganGen4Service = '00000010-0000-fff7-fff6-fff5fff4fff0';
const ganGen4CommandCharacteristic = '0000fff5-0000-1000-8000-00805f9b34fb';
const ganGen4StateCharacteristic = '0000fff6-0000-1000-8000-00805f9b34fb';

enum GanProtocolGeneration { gen2, gen3, gen4 }

final class GanProtocolDefinition {
  const GanProtocolDefinition({
    required this.generation,
    required this.service,
    required this.commandCharacteristic,
    required this.stateCharacteristic,
  });

  final GanProtocolGeneration generation;
  final String service;
  final String commandCharacteristic;
  final String stateCharacteristic;
}

const _protocolDefinitions = [
  GanProtocolDefinition(
    generation: GanProtocolGeneration.gen2,
    service: ganGen2Service,
    commandCharacteristic: ganGen2CommandCharacteristic,
    stateCharacteristic: ganGen2StateCharacteristic,
  ),
  GanProtocolDefinition(
    generation: GanProtocolGeneration.gen3,
    service: ganGen3Service,
    commandCharacteristic: ganGen3CommandCharacteristic,
    stateCharacteristic: ganGen3StateCharacteristic,
  ),
  GanProtocolDefinition(
    generation: GanProtocolGeneration.gen4,
    service: ganGen4Service,
    commandCharacteristic: ganGen4CommandCharacteristic,
    stateCharacteristic: ganGen4StateCharacteristic,
  ),
];

GanProtocolDefinition? ganProtocolForServices(Iterable<String> services) {
  final normalized = services.map((service) => service.toLowerCase()).toSet();
  for (final definition in _protocolDefinitions) {
    if (normalized.contains(definition.service)) return definition;
  }
  return null;
}

enum GanPacketKind { state, move, moveHistory, orientation, hardware, ignored }

final class GanDecodedPacket {
  const GanDecodedPacket({
    required this.kind,
    this.events = const [],
    this.commands = const [],
  });

  final GanPacketKind kind;
  final List<SmartCubeEvent> events;
  final List<Uint8List> commands;

  Iterable<SmartCubeMoveEvent> get moves => events.whereType();

  Iterable<SmartCubeStateEvent> get states => events.whereType();
}

abstract interface class GanPacketDecoder {
  Uint8List get requestFaceletsCommand;

  Uint8List get requestHardwareCommand;

  Uint8List get resetToSolvedCommand;

  void resetTracking();

  GanDecodedPacket decode(
    Uint8List packet,
    DateTime receivedAt, {
    required Duration hostTimestamp,
  });
}

GanPacketDecoder createGanPacketDecoder(GanProtocolGeneration generation) {
  return switch (generation) {
    GanProtocolGeneration.gen2 => GanGen2PacketDecoder(),
    GanProtocolGeneration.gen3 => GanModernPacketDecoder.gen3(),
    GanProtocolGeneration.gen4 => GanModernPacketDecoder.gen4(),
  };
}

enum GanEncryptionKey { gan, moyuAi2023 }

final class GanCubeCipher {
  GanCubeCipher({
    required List<int> macSalt,
    GanEncryptionKey encryptionKey = GanEncryptionKey.gan,
  }) {
    final material = switch (encryptionKey) {
      GanEncryptionKey.gan => _ganKeyMaterial,
      GanEncryptionKey.moyuAi2023 => _moyuAiKeyMaterial,
    };
    _cipher = MacSaltedAesCubeCipher(
      key: material.key,
      iv: material.iv,
      macSalt: macSalt,
    );
  }

  late final MacSaltedAesCubeCipher _cipher;

  Uint8List encrypt(Uint8List data) => _cipher.encrypt(data);

  Uint8List decrypt(Uint8List data) => _cipher.decrypt(data);
}

const _ganKeyMaterial = (
  key: <int>[
    0x01,
    0x02,
    0x42,
    0x28,
    0x31,
    0x91,
    0x16,
    0x07,
    0x20,
    0x05,
    0x18,
    0x54,
    0x42,
    0x11,
    0x12,
    0x53,
  ],
  iv: <int>[
    0x11,
    0x03,
    0x32,
    0x28,
    0x21,
    0x01,
    0x76,
    0x27,
    0x20,
    0x95,
    0x78,
    0x14,
    0x32,
    0x12,
    0x02,
    0x43,
  ],
);

const _moyuAiKeyMaterial = (
  key: <int>[
    0x05,
    0x12,
    0x02,
    0x45,
    0x02,
    0x01,
    0x29,
    0x56,
    0x12,
    0x78,
    0x12,
    0x76,
    0x81,
    0x01,
    0x08,
    0x03,
  ],
  iv: <int>[
    0x01,
    0x44,
    0x28,
    0x06,
    0x86,
    0x21,
    0x22,
    0x28,
    0x51,
    0x05,
    0x08,
    0x31,
    0x82,
    0x02,
    0x21,
    0x06,
  ],
);

final class GanProtocolMessageView {
  GanProtocolMessageView(Uint8List message)
    : _bits = PacketBitView(message, protocolName: 'GAN');

  final PacketBitView _bits;

  int getBitWord(int startBit, int bitLength, {bool littleEndian = false}) =>
      _bits.read(startBit, bitLength, littleEndian: littleEndian);
}

final class GanGen2PacketDecoder implements GanPacketDecoder {
  int _lastSerial = -1;
  int _cubeTimestampMs = 0;
  CubeMove? _lastTimedMove;

  @override
  Uint8List get requestFaceletsCommand => Uint8List(20)..[0] = 0x04;

  @override
  Uint8List get requestHardwareCommand => Uint8List(20)..[0] = 0x05;

  @override
  Uint8List get resetToSolvedCommand => Uint8List.fromList([
    0x0a,
    0x05,
    0x39,
    0x77,
    0,
    0,
    0x01,
    0x23,
    0x45,
    0x67,
    0x89,
    0xab,
    0,
    0,
    0,
    0,
    0,
    0,
    0,
    0,
  ]);

  @override
  void resetTracking() {
    _lastSerial = -1;
    _cubeTimestampMs = 0;
    _lastTimedMove = null;
  }

  @override
  GanDecodedPacket decode(
    Uint8List packet,
    DateTime receivedAt, {
    required Duration hostTimestamp,
  }) {
    final message = GanProtocolMessageView(packet);
    final eventType = message.getBitWord(0, 4);
    if (eventType == 0x01) {
      return GanDecodedPacket(
        kind: GanPacketKind.orientation,
        events: [
          _decodeGanOrientation(
            message,
            receivedAt: receivedAt,
            hostTimestamp: hostTimestamp,
            quaternionStart: 4,
            velocityStart: 68,
          ),
        ],
      );
    }
    if (eventType == 0x04) {
      _lastTimedMove = null;
      _lastSerial = message.getBitWord(4, 8);
      return GanDecodedPacket(
        kind: GanPacketKind.state,
        events: [
          _decodeCubeState(
            message,
            serial: _lastSerial,
            receivedAt: receivedAt,
            hostTimestamp: hostTimestamp,
            cornerPermutationStart: 12,
            cornerOrientationStart: 33,
            edgePermutationStart: 47,
            edgeOrientationStart: 91,
          ),
        ],
      );
    }
    if (eventType == 0x05) {
      final gyroscopeSupported = message.getBitWord(104, 1) == 1;
      return GanDecodedPacket(
        kind: GanPacketKind.hardware,
        events: [
          SmartCubeCapabilitiesEvent(
            capabilities: CubeCapabilities(
              initialState: true,
              moveHistory: true,
              cubeTimestamps: true,
              gyroscope: gyroscopeSupported,
            ),
            receivedAt: receivedAt,
            hostTimestamp: hostTimestamp,
          ),
        ],
      );
    }
    if (eventType != 0x02 || _lastSerial == -1) {
      return GanDecodedPacket(
        kind: eventType == 0x02 ? GanPacketKind.move : GanPacketKind.ignored,
      );
    }

    final serial = message.getBitWord(4, 8);
    final rawDifference = (serial - _lastSerial) & 0xff;
    final difference = rawDifference.clamp(0, 7);
    _lastSerial = serial;
    if (difference == 0) {
      return const GanDecodedPacket(kind: GanPacketKind.move);
    }

    final events = <SmartCubeEvent>[];
    if (rawDifference > 7) {
      _lastTimedMove = null;
      _cubeTimestampMs = 0;
      events.add(
        SmartCubeDataGapEvent(
          reason: SmartCubeDataGapReason.missedMoves,
          receivedAt: receivedAt,
          hostTimestamp: hostTimestamp,
          missingMoveCount: rawDifference - 7,
        ),
      );
    }
    for (var index = difference - 1; index >= 0; index--) {
      final face = message.getBitWord(12 + 5 * index, 4);
      final direction = message.getBitWord(16 + 5 * index, 1);
      final elapsed = message.getBitWord(47 + 16 * index, 16);
      final move = face < _faceNames.length ? _moveFor(face, direction) : null;
      final previous = _lastTimedMove;
      // Opposite layers can turn on the same tick. Gen2 reports a delta,
      // not an absolute clock, so keep both turns at the previous timestamp.
      final areOppositeFaces =
          previous != null &&
          move != null &&
          previous.face != move.face &&
          previous.axis == move.axis;
      Duration? cubeTimestamp;
      if (elapsed == 0 && !areOppositeFaces) {
        _cubeTimestampMs = 0;
        events.add(
          SmartCubeDataGapEvent(
            reason: SmartCubeDataGapReason.cubeClockDiscontinuity,
            receivedAt: receivedAt,
            hostTimestamp: hostTimestamp,
          ),
        );
      } else {
        _cubeTimestampMs += elapsed;
        cubeTimestamp = Duration(milliseconds: _cubeTimestampMs);
      }
      _lastTimedMove = cubeTimestamp == null ? null : move;
      if (move == null) {
        events.add(
          SmartCubeDataGapEvent(
            reason: SmartCubeDataGapReason.malformedPacket,
            receivedAt: receivedAt,
            hostTimestamp: hostTimestamp,
            missingMoveCount: 1,
          ),
        );
        continue;
      }
      events.add(
        SmartCubeMoveEvent(
          move: move,
          serial: (serial - index) & 0xff,
          receivedAt: receivedAt,
          hostTimestamp: hostTimestamp,
          cubeTimestamp: cubeTimestamp,
          recovered: index != 0,
        ),
      );
    }
    return GanDecodedPacket(kind: GanPacketKind.move, events: events);
  }
}

final class GanModernPacketDecoder implements GanPacketDecoder {
  GanModernPacketDecoder.gen3() : _layout = _ganGen3Layout;

  GanModernPacketDecoder.gen4() : _layout = _ganGen4Layout;

  final _GanModernPacketLayout _layout;
  int _serial = -1;
  int _lastSerial = -1;
  final List<SmartCubeMoveEvent> _moveBuffer = [];
  SmartCubeStateEvent? _pendingState;
  int _recoveryStalls = 0;

  bool get hasPendingRecovery =>
      _pendingState != null || _moveBuffer.isNotEmpty;

  GanDecodedPacket expirePendingRecovery(
    DateTime receivedAt,
    Duration hostTimestamp,
  ) {
    final pending = _pendingState;
    if (pending == null) {
      return GanDecodedPacket(
        kind: GanPacketKind.state,
        events: [
          if (_moveBuffer.isNotEmpty)
            SmartCubeDataGapEvent(
              reason: SmartCubeDataGapReason.recoveryTimeout,
              receivedAt: receivedAt,
              hostTimestamp: hostTimestamp,
            ),
        ],
        commands: [if (_moveBuffer.isNotEmpty) requestFaceletsCommand],
      );
    }
    return _acceptFallbackState(
      pending,
      kind: GanPacketKind.state,
      reason: SmartCubeDataGapReason.recoveryTimeout,
      receivedAt: receivedAt,
      hostTimestamp: hostTimestamp,
    );
  }

  @override
  Uint8List get resetToSolvedCommand => Uint8List(
    _layout.commandLength,
  )..setRange(0, _layout.resetCommandPrefix.length, _layout.resetCommandPrefix);

  @override
  void resetTracking() {
    _serial = -1;
    _lastSerial = -1;
    _moveBuffer.clear();
    _pendingState = null;
    _recoveryStalls = 0;
  }

  @override
  Uint8List get requestFaceletsCommand {
    return Uint8List(_layout.commandLength)..setRange(
      0,
      _layout.faceletsCommandPrefix.length,
      _layout.faceletsCommandPrefix,
    );
  }

  @override
  Uint8List get requestHardwareCommand {
    final command = Uint8List(_layout.commandLength);
    command.setRange(
      0,
      _layout.hardwareCommandPrefix.length,
      _layout.hardwareCommandPrefix,
    );
    return command;
  }

  @override
  GanDecodedPacket decode(
    Uint8List packet,
    DateTime receivedAt, {
    required Duration hostTimestamp,
  }) {
    final message = GanProtocolMessageView(packet);
    final eventType = message.getBitWord(_layout.eventTypeStart, 8);
    final dataLength = message.getBitWord(_layout.dataLengthStart, 8);
    final header = _layout.header;
    if (header != null && message.getBitWord(0, 8) != header) {
      return const GanDecodedPacket(kind: GanPacketKind.ignored);
    }

    if (eventType == 0x01) {
      return _decodeMove(message, receivedAt, hostTimestamp);
    }
    if (eventType == _layout.moveHistoryEvent) {
      return _decodeMoveHistory(message, dataLength, receivedAt, hostTimestamp);
    }
    if (eventType == _layout.faceletsEvent) {
      return _decodeFacelets(message, receivedAt, hostTimestamp);
    }
    if (_layout.gyroscopeEvent == eventType) {
      return GanDecodedPacket(
        kind: GanPacketKind.orientation,
        events: [
          _decodeGanOrientation(
            message,
            receivedAt: receivedAt,
            hostTimestamp: hostTimestamp,
            quaternionStart: 16,
            velocityStart: 80,
          ),
        ],
      );
    }
    if (eventType == _layout.hardwareEvent) {
      final gyroscopeSupported =
          _layout.gyroscopeEvent != null &&
          _decodeHardwareName(message, dataLength) == 'GAN12uiM';
      return GanDecodedPacket(
        kind: GanPacketKind.hardware,
        events: [
          SmartCubeCapabilitiesEvent(
            capabilities: CubeCapabilities(
              initialState: true,
              moveHistory: true,
              cubeTimestamps: true,
              gyroscope: gyroscopeSupported,
            ),
            receivedAt: receivedAt,
            hostTimestamp: hostTimestamp,
          ),
        ],
      );
    }
    return const GanDecodedPacket(kind: GanPacketKind.ignored);
  }

  GanDecodedPacket _decodeMove(
    GanProtocolMessageView message,
    DateTime receivedAt,
    Duration hostTimestamp,
  ) {
    if (_lastSerial == -1) {
      return const GanDecodedPacket(kind: GanPacketKind.move);
    }
    final base = _layout.dataStart;
    final cubeTimestamp = message.getBitWord(base, 32, littleEndian: true);
    final serial = message.getBitWord(base + 32, 16, littleEndian: true);
    final distance = (serial - _lastSerial) & 0xffff;
    if (distance == 0 || distance > 0x7fff) {
      return const GanDecodedPacket(kind: GanPacketKind.ignored);
    }
    _serial = serial;
    final direction = message.getBitWord(base + 48, 2);
    final faceCode = message.getBitWord(base + 50, 6);
    final face = const [2, 32, 8, 1, 16, 4].indexOf(faceCode);
    if (face < 0 || direction > 1) {
      return const GanDecodedPacket(kind: GanPacketKind.move);
    }

    _moveBuffer.add(
      SmartCubeMoveEvent(
        move: _moveFor(face, direction),
        serial: serial,
        receivedAt: receivedAt,
        hostTimestamp: hostTimestamp,
        cubeTimestamp: Duration(milliseconds: cubeTimestamp),
      ),
    );
    return _evictMoveBuffer(kind: GanPacketKind.move, requestMissing: true);
  }

  GanDecodedPacket _decodeMoveHistory(
    GanProtocolMessageView message,
    int dataLength,
    DateTime receivedAt,
    Duration hostTimestamp,
  ) {
    final base = _layout.dataStart;
    final startSerial = message.getBitWord(base, 8);
    final count = (dataLength - 1) * 2;
    for (var index = 0; index < count; index++) {
      final faceCode = message.getBitWord(base + 8 + 4 * index, 3);
      final face = const [1, 5, 3, 0, 4, 2].indexOf(faceCode);
      final direction = message.getBitWord(base + 11 + 4 * index, 1);
      if (face < 0) continue;
      _injectRecoveredMove(
        SmartCubeMoveEvent(
          move: _moveFor(face, direction),
          serial: (startSerial - index) & 0xff,
          receivedAt: receivedAt,
          hostTimestamp: hostTimestamp,
          recovered: true,
        ),
      );
    }
    final decoded = _evictMoveBuffer(
      kind: GanPacketKind.moveHistory,
      requestMissing: true,
    );
    final pending = _pendingState;
    if (pending == null) {
      return decoded;
    }
    if (decoded.moves.isNotEmpty) _recoveryStalls = 0;
    if (decoded.moves.isEmpty) _recoveryStalls++;
    if (_recoveryStalls < 2) {
      final head = _moveBuffer.firstOrNull;
      final startSerial = head?.serial ?? ((pending.serial + 1) & 0xffff);
      final count = head == null
          ? ((pending.serial - _lastSerial) & 0xffff) + 1
          : (head.serial - _lastSerial) & 0xffff;
      return GanDecodedPacket(
        kind: GanPacketKind.moveHistory,
        events: decoded.events,
        commands: [
          ...decoded.commands,
          if (count <= 255)
            _requestMoveHistory(startSerial, count)
          else
            requestFaceletsCommand,
        ],
      );
    }
    // Two history replies without progress leave no reliable move sequence.
    return _acceptFallbackState(
      pending,
      kind: GanPacketKind.moveHistory,
      reason: SmartCubeDataGapReason.missedMoves,
      receivedAt: receivedAt,
      hostTimestamp: hostTimestamp,
      precedingEvents: decoded.events,
      commands: decoded.commands,
    );
  }

  GanDecodedPacket _acceptFallbackState(
    SmartCubeStateEvent state, {
    required GanPacketKind kind,
    required SmartCubeDataGapReason reason,
    required DateTime receivedAt,
    required Duration hostTimestamp,
    List<SmartCubeEvent> precedingEvents = const [],
    List<Uint8List> commands = const [],
  }) {
    // The snapshot covers only its own serial, not newer buffered turns.
    final coveredDistance = (state.serial - _lastSerial) & 0xffff;
    _moveBuffer.removeWhere(
      (move) => ((move.serial - _lastSerial) & 0xffff) <= coveredDistance,
    );
    _pendingState = null;
    _recoveryStalls = 0;
    _lastSerial = state.serial;
    final suffix = _evictMoveBuffer(kind: kind, requestMissing: true);
    return GanDecodedPacket(
      kind: kind,
      events: [
        ...precedingEvents,
        SmartCubeDataGapEvent(
          reason: reason,
          receivedAt: receivedAt,
          hostTimestamp: hostTimestamp,
        ),
        state,
        ...suffix.events,
      ],
      commands: [
        ...commands,
        ...suffix.commands,
        if (_moveBuffer.isNotEmpty) requestFaceletsCommand,
      ],
    );
  }

  GanDecodedPacket _decodeFacelets(
    GanProtocolMessageView message,
    DateTime receivedAt,
    Duration hostTimestamp,
  ) {
    final serial = message.getBitWord(
      _layout.dataStart,
      16,
      littleEndian: true,
    );
    final difference = (serial - _lastSerial) & 0xffff;
    final pending = _pendingState;
    if (_lastSerial != -1 &&
        (difference > 0x7fff ||
            (pending != null &&
                difference < ((pending.serial - _lastSerial) & 0xffff)))) {
      return const GanDecodedPacket(kind: GanPacketKind.ignored);
    }

    final state = _decodeCubeState(
      message,
      serial: serial,
      receivedAt: receivedAt,
      hostTimestamp: hostTimestamp,
      cornerPermutationStart: _layout.cornerPermutationStart,
      cornerOrientationStart: _layout.cornerOrientationStart,
      edgePermutationStart: _layout.edgePermutationStart,
      edgeOrientationStart: _layout.edgeOrientationStart,
    );
    _serial = serial;
    if (_lastSerial == -1) {
      _lastSerial = serial;
      return GanDecodedPacket(kind: GanPacketKind.state, events: [state]);
    }
    if (difference >= 255) {
      return _acceptFallbackState(
        state,
        kind: GanPacketKind.state,
        reason: SmartCubeDataGapReason.missedMoves,
        receivedAt: receivedAt,
        hostTimestamp: hostTimestamp,
      );
    }
    if (difference > 0) {
      if (_pendingState?.serial != state.serial) _recoveryStalls = 0;
      _pendingState = state;
      final bufferHead = _moveBuffer.firstOrNull;
      final startSerial = bufferHead?.serial ?? ((serial + 1) & 0xffff);
      return GanDecodedPacket(
        kind: GanPacketKind.state,
        commands: [_requestMoveHistory(startSerial, difference + 1)],
      );
    }
    if (_moveBuffer.isNotEmpty) {
      if (_pendingState?.serial != state.serial) _recoveryStalls = 0;
      _pendingState = state;
      final head = _moveBuffer.first;
      return GanDecodedPacket(
        kind: GanPacketKind.state,
        commands: [
          if (((head.serial - _lastSerial) & 0xffff) <= 255)
            _requestMoveHistory(
              head.serial,
              (head.serial - _lastSerial) & 0xffff,
            )
          else
            requestFaceletsCommand,
        ],
      );
    }
    return GanDecodedPacket(kind: GanPacketKind.state, events: [state]);
  }

  String _decodeHardwareName(GanProtocolMessageView message, int dataLength) {
    if (_layout.header != null || dataLength <= 1) return '';
    final name = StringBuffer();
    for (var index = 0; index < dataLength - 1; index++) {
      name.writeCharCode(
        message.getBitWord(_layout.dataStart + 8 + index * 8, 8),
      );
    }
    return name.toString();
  }

  GanDecodedPacket _evictMoveBuffer({
    required GanPacketKind kind,
    required bool requestMissing,
  }) {
    final events = <SmartCubeEvent>[];
    final commands = <Uint8List>[];
    void appendReachedState() {
      final pending = _pendingState;
      if (pending != null && pending.serial == _lastSerial) {
        _pendingState = null;
        _recoveryStalls = 0;
        events.add(pending);
      }
    }

    appendReachedState();
    while (_moveBuffer.isNotEmpty) {
      final head = _moveBuffer.first;
      final difference = _lastSerial == -1
          ? 1
          : (head.serial - _lastSerial) & 0xffff;
      if (difference == 0 || difference > 0x7fff) {
        _moveBuffer.removeAt(0);
        continue;
      }
      if (difference > 1) {
        if (requestMissing) {
          commands.add(
            difference <= 255
                ? _requestMoveHistory(head.serial, difference)
                : requestFaceletsCommand,
          );
        }
        break;
      }
      events.add(_moveBuffer.removeAt(0));
      _lastSerial = head.serial;
      appendReachedState();
    }
    return GanDecodedPacket(kind: kind, events: events, commands: commands);
  }

  void _injectRecoveredMove(SmartCubeMoveEvent move) {
    // History carries only the low byte. Resolve it against the nearest
    // outstanding live serial, never across an ambiguous full 8-bit cycle.
    final end =
        _moveBuffer.firstOrNull?.serial ?? _pendingState?.serial ?? _serial;
    if (((end - _lastSerial) & 0xffff) > 255) return;
    final serial = (end - ((end - move.serial) & 0xff)) & 0xffff;
    final recovered = SmartCubeMoveEvent(
      move: move.move,
      serial: serial,
      receivedAt: move.receivedAt,
      hostTimestamp: move.hostTimestamp,
      cubeTimestamp: move.cubeTimestamp,
      recovered: move.recovered,
    );
    if (_moveBuffer.isNotEmpty) {
      final head = _moveBuffer.first;
      if (_moveBuffer.any((buffered) => buffered.serial == serial)) return;
      if (!_isSerialInRange(_lastSerial, head.serial, serial)) return;
      if (serial == ((head.serial - 1) & 0xffff)) {
        _moveBuffer.insert(0, recovered);
      }
      return;
    }
    if (_isSerialInRange(_lastSerial, end, serial, closedEnd: true)) {
      _moveBuffer.insert(0, recovered);
    }
  }

  bool _isSerialInRange(
    int start,
    int end,
    int serial, {
    bool closedStart = false,
    bool closedEnd = false,
  }) {
    return ((end - start) & 0xffff) >= ((serial - start) & 0xffff) &&
        (closedStart || ((start - serial) & 0xffff) > 0) &&
        (closedEnd || ((end - serial) & 0xffff) > 0);
  }

  Uint8List _requestMoveHistory(int serial, int count) {
    var alignedSerial = serial & 0xff;
    var alignedCount = count;
    if (alignedSerial.isEven) alignedSerial = (alignedSerial - 1) & 0xff;
    if (alignedCount.isOdd) alignedCount++;
    alignedCount = alignedCount.clamp(
      0,
      alignedSerial == 255 ? 254 : alignedSerial + 1,
    );
    final command = Uint8List(_layout.commandLength);
    command.setRange(0, 6, [
      ..._layout.moveHistoryCommandPrefix,
      alignedSerial,
      0,
      alignedCount,
      0,
    ]);
    return command;
  }
}

final class _GanModernPacketLayout {
  const _GanModernPacketLayout({
    required this.commandLength,
    required this.faceletsCommandPrefix,
    required this.hardwareCommandPrefix,
    required this.moveHistoryCommandPrefix,
    required this.resetCommandPrefix,
    required this.eventTypeStart,
    required this.dataLengthStart,
    required this.dataStart,
    required this.moveHistoryEvent,
    required this.faceletsEvent,
    required this.hardwareEvent,
    required this.cornerPermutationStart,
    required this.cornerOrientationStart,
    required this.edgePermutationStart,
    required this.edgeOrientationStart,
    this.header,
    this.gyroscopeEvent,
  });

  final int commandLength;
  final List<int> faceletsCommandPrefix;
  final List<int> hardwareCommandPrefix;
  final List<int> moveHistoryCommandPrefix;
  final List<int> resetCommandPrefix;
  final int eventTypeStart;
  final int dataLengthStart;
  final int dataStart;
  final int moveHistoryEvent;
  final int faceletsEvent;
  final int hardwareEvent;
  final int? gyroscopeEvent;
  final int cornerPermutationStart;
  final int cornerOrientationStart;
  final int edgePermutationStart;
  final int edgeOrientationStart;
  final int? header;
}

const _ganGen3Layout = _GanModernPacketLayout(
  commandLength: 16,
  faceletsCommandPrefix: [0x68, 0x01],
  hardwareCommandPrefix: [0x68, 0x04],
  moveHistoryCommandPrefix: [0x68, 0x03],
  resetCommandPrefix: [
    0x68,
    0x05,
    0x05,
    0x39,
    0x77,
    0,
    0,
    0x01,
    0x23,
    0x45,
    0x67,
    0x89,
    0xab,
    0,
    0,
    0,
  ],
  eventTypeStart: 8,
  dataLengthStart: 16,
  dataStart: 24,
  moveHistoryEvent: 0x06,
  faceletsEvent: 0x02,
  hardwareEvent: 0x07,
  cornerPermutationStart: 40,
  cornerOrientationStart: 61,
  edgePermutationStart: 77,
  edgeOrientationStart: 121,
  header: 0x55,
);

const _ganGen4Layout = _GanModernPacketLayout(
  commandLength: 20,
  faceletsCommandPrefix: [0xdd, 0x04, 0x00, 0xed, 0, 0],
  hardwareCommandPrefix: [0xdf, 0x03, 0, 0, 0],
  moveHistoryCommandPrefix: [0xd1, 0x04],
  resetCommandPrefix: [
    0xd2,
    0x0d,
    0x05,
    0x39,
    0x77,
    0,
    0,
    0x01,
    0x23,
    0x45,
    0x67,
    0x89,
    0xab,
    0,
    0,
    0,
  ],
  eventTypeStart: 0,
  dataLengthStart: 8,
  dataStart: 16,
  moveHistoryEvent: 0xd1,
  faceletsEvent: 0xed,
  hardwareEvent: 0xfc,
  gyroscopeEvent: 0xec,
  cornerPermutationStart: 32,
  cornerOrientationStart: 53,
  edgePermutationStart: 69,
  edgeOrientationStart: 113,
);

const _faceNames = 'URFDLB';

CubeMove _moveFor(int face, int direction) {
  return CubeMove.parse('${_faceNames[face]}${direction == 1 ? "'" : ''}');
}

SmartCubeStateEvent _decodeCubeState(
  GanProtocolMessageView message, {
  required int serial,
  required DateTime receivedAt,
  required Duration hostTimestamp,
  required int cornerPermutationStart,
  required int cornerOrientationStart,
  required int edgePermutationStart,
  required int edgeOrientationStart,
}) {
  final cornerPermutation = <int>[];
  final cornerOrientation = <int>[];
  final edgePermutation = <int>[];
  final edgeOrientation = <int>[];
  for (var index = 0; index < 7; index++) {
    cornerPermutation.add(
      message.getBitWord(cornerPermutationStart + index * 3, 3),
    );
    cornerOrientation.add(
      message.getBitWord(cornerOrientationStart + index * 2, 2),
    );
  }
  cornerPermutation.add(28 - cornerPermutation.fold(0, (a, b) => a + b));
  cornerOrientation.add(
    (3 - (cornerOrientation.fold(0, (a, b) => a + b) % 3)) % 3,
  );
  for (var index = 0; index < 11; index++) {
    edgePermutation.add(
      message.getBitWord(edgePermutationStart + index * 4, 4),
    );
    edgeOrientation.add(message.getBitWord(edgeOrientationStart + index, 1));
  }
  edgePermutation.add(66 - edgePermutation.fold(0, (a, b) => a + b));
  edgeOrientation.add((2 - (edgeOrientation.fold(0, (a, b) => a + b) % 2)) % 2);
  return SmartCubeStateEvent(
    state: CubeState.fromCubieCoordinates(
      cornerPermutation: cornerPermutation,
      cornerOrientations: cornerOrientation,
      edgePermutation: edgePermutation,
      edgeOrientations: edgeOrientation,
    ),
    serial: serial,
    receivedAt: receivedAt,
    hostTimestamp: hostTimestamp,
  );
}

SmartCubeOrientationEvent _decodeGanOrientation(
  GanProtocolMessageView message, {
  required DateTime receivedAt,
  required Duration hostTimestamp,
  required int quaternionStart,
  required int velocityStart,
}) {
  final rawW = message.getBitWord(quaternionStart, 16);
  final rawX = message.getBitWord(quaternionStart + 16, 16);
  final rawY = message.getBitWord(quaternionStart + 32, 16);
  final rawZ = message.getBitWord(quaternionStart + 48, 16);
  final rawVelocityX = message.getBitWord(velocityStart, 4);
  final rawVelocityY = message.getBitWord(velocityStart + 4, 4);
  final rawVelocityZ = message.getBitWord(velocityStart + 8, 4);
  return SmartCubeOrientationEvent(
    orientation: CubeOrientation(
      x: _decodeSignedMagnitude(rawX, 15),
      y: _decodeSignedMagnitude(rawY, 15),
      z: _decodeSignedMagnitude(rawZ, 15),
      w: _decodeSignedMagnitude(rawW, 15),
    ),
    angularVelocity: CubeAngularVelocity(
      x: _decodeSignedInteger(rawVelocityX, 3),
      y: _decodeSignedInteger(rawVelocityY, 3),
      z: _decodeSignedInteger(rawVelocityZ, 3),
      unit: 'gan_odr_step',
    ),
    receivedAt: receivedAt,
    hostTimestamp: hostTimestamp,
  );
}

double _decodeSignedMagnitude(int value, int magnitudeBits) {
  final sign = (value >> magnitudeBits) == 0 ? 1 : -1;
  final magnitudeMask = (1 << magnitudeBits) - 1;
  return sign * (value & magnitudeMask) / magnitudeMask;
}

double _decodeSignedInteger(int value, int magnitudeBits) {
  final sign = (value >> magnitudeBits) == 0 ? 1 : -1;
  final magnitudeMask = (1 << magnitudeBits) - 1;
  return (sign * (value & magnitudeMask)).toDouble();
}
