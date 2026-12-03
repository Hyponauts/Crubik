import 'package:crubik/core/time/monotonic_clock.dart';
import 'dart:async';
import 'dart:typed_data';

import 'package:crubik/features/cube/application/cube_connection_controller.dart';
import 'package:crubik/features/cube/application/cube_connection_gateway.dart';
import 'package:crubik/features/cube/data/adapters/cube_adapter_registry.dart';
import 'package:crubik/features/cube/data/adapters/gan/gan_cube_adapter.dart';
import 'package:crubik/features/cube/data/ble/ble_central.dart';
import 'package:crubik/features/cube/data/ble_cube_connection_gateway.dart';
import 'package:crubik/features/cube/data/gan_cube_protocol.dart';
import 'package:crubik/features/cube/domain/smart_cube_device.dart';
import 'package:crubik/features/cube/domain/smart_cube_event.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('does not send a queued reset after the GAN session closes', () async {
    final cipher = GanCubeCipher(macSalt: cubeMacSalt(_macAddress));
    final facelets = Uint8List(20);
    _setBits(facelets, 0, 4, 0x04);
    _setBits(facelets, 4, 8, 10);
    _setSolvedCubies(facelets, 12, 33, 47, 91);
    final central = _FakeBleCentral(
      services: const [ganGen2Service],
      responsePacket: cipher.encrypt(facelets),
    );
    addTearDown(central.close);
    final session = await const GanCubeAdapter().connect(
      central,
      _supportedGanCandidate(),
      monotonicClock: StopwatchMonotonicClock(),
    );
    addTearDown(session.close);
    await session.start();

    final writeStarted = Completer<void>();
    final writeGate = Completer<void>();
    central.onWrite = () async {
      if (!writeStarted.isCompleted) writeStarted.complete();
      await writeGate.future;
    };
    final inFlight = session.requestState();
    await writeStarted.future;
    final reset = (session as ResettableSmartCubeSession).resetStateToSolved();
    final failed = expectLater(reset, throwsA(isA<CubeConnectionFailure>()));
    await session.close();
    writeGate.complete();
    await inFlight;
    await failed;

    expect(central.writes, hasLength(3));
  });

  for (final failWrites in [false, true]) {
    test(
      'timeout sends recovery commands through the shared error path (failure $failWrites)',
      () async {
        _ManualTimer? recoveryTimer;
        await runZoned(
          () async {
            final cipher = GanCubeCipher(macSalt: cubeMacSalt(_macAddress));
            final state = Uint8List(20)
              ..[0] = 0xed
              ..[1] = 1
              ..[2] = 20;
            _setSolvedCubies(state, 32, 53, 69, 113);
            final central = _FakeBleCentral(
              services: const [ganGen4Service],
              responsePacket: cipher.encrypt(state),
            );
            final session = await const GanCubeAdapter().connect(
              central,
              _supportedGanCandidate(),
              monotonicClock: StopwatchMonotonicClock(),
            );
            final errors = <Object>[];
            final subscription = session.events.listen(
              (_) {},
              onError: (Object error) => errors.add(error),
            );
            await session.start();
            state[2] = 22;
            central._values.add(cipher.encrypt(state));
            await pumpEventQueue();
            final live = Uint8List(20)
              ..[0] = 1
              ..[1] = 8
              ..[6] = 24
              ..[8] = 1;
            central._values.add(cipher.encrypt(live));
            await pumpEventQueue();
            final before = central.writes.length;
            if (failWrites) {
              central.onWrite = () async {
                throw StateError('write failed');
              };
            }
            expect(recoveryTimer, isNotNull);
            recoveryTimer!.fire();
            await pumpEventQueue();
            final commands = central.writes
                .skip(before)
                .map(cipher.decrypt)
                .toList();
            expect(commands.length, greaterThanOrEqualTo(2));
            expect(
              commands,
              contains(
                orderedEquals(
                  createGanPacketDecoder(
                    GanProtocolGeneration.gen4,
                  ).requestFaceletsCommand,
                ),
              ),
            );
            expect(errors.isNotEmpty, failWrites);
            await subscription.cancel();
            await session.close();
            await central.close();
            expect(recoveryTimer?.isActive, isFalse);
          },
          zoneSpecification: ZoneSpecification(
            createTimer: (self, parent, zone, duration, callback) {
              if (duration != const Duration(minutes: 2)) {
                return parent.createTimer(zone, duration, callback);
              }
              return recoveryTimer = _ManualTimer(
                () => zone.runGuarded(callback),
              );
            },
          ),
        );
      },
    );
  }

  test(
    'reset ignores pre-write solved reports and waits for a fresh solved reply',
    () async {
      final cipher = GanCubeCipher(macSalt: cubeMacSalt(_macAddress));
      final solved = Uint8List(20);
      _setBits(solved, 0, 4, 0x04);
      _setBits(solved, 4, 8, 10);
      _setSolvedCubies(solved, 12, 33, 47, 91);
      final central = _FakeBleCentral(
        services: const [ganGen2Service],
        responsePacket: cipher.encrypt(solved),
      );
      final session = await const GanCubeAdapter().connect(
        central,
        _supportedGanCandidate(),
        monotonicClock: StopwatchMonotonicClock(),
      );
      await session.start();
      final writeGate = Completer<void>();
      final unsolved = Uint8List.fromList(solved);
      _setBits(unsolved, 4, 8, 0);
      _setBits(unsolved, 12, 3, 1);
      _setBits(unsolved, 15, 3, 0);
      _setBits(unsolved, 47, 4, 1);
      _setBits(unsolved, 51, 4, 0);
      central.onWrite = () async {
        if (central.writes.length == 3) await writeGate.future;
        if (central.writes.length == 4) {
          central._values.add(cipher.encrypt(unsolved));
        }
      };
      var completed = false;
      final reset = (session as ResettableSmartCubeSession)
          .resetStateToSolved()
          .then((_) => completed = true);
      await pumpEventQueue();
      central._values.add(cipher.encrypt(solved));
      await pumpEventQueue();
      expect(completed, isFalse);
      writeGate.complete();
      await pumpEventQueue();
      expect(completed, isFalse);
      _setBits(solved, 4, 8, 0);
      central._values.add(cipher.encrypt(solved));
      await reset;
      expect(completed, isTrue);
      await session.close();
      await central.close();
    },
  );
  test('GAN adapter publishes initial state after listeners attach', () async {
    final cipher = GanCubeCipher(macSalt: cubeMacSalt(_macAddress));
    final facelets = Uint8List(20);
    _setBits(facelets, 0, 4, 0x04);
    _setBits(facelets, 4, 8, 10);
    _setSolvedCubies(facelets, 12, 33, 47, 91);
    final central = _FakeBleCentral(
      services: const [ganGen2Service],
      responsePacket: cipher.encrypt(facelets),
    );

    final session = await const GanCubeAdapter().connect(
      central,
      _supportedGanCandidate(),
      monotonicClock: StopwatchMonotonicClock(),
    );
    final eventFuture = session.events.first;
    await session.start();
    final event = await eventFuture;

    expect((event as SmartCubeStateEvent).state.isSolved, isTrue);
    expect(session.capabilities.initialState, isTrue);
    expect(session.capabilities.moveHistory, isTrue);
    expect(central.subscribed, isTrue);
    expect(central.writes, hasLength(2));

    await session.close();
    expect(central.unsubscribed, isTrue);
    expect(central.disconnected, isTrue);
    await central.close();
  });

  test(
    'GAN adapter sends hardware reset then requests fresh facelets',
    () async {
      final cipher = GanCubeCipher(macSalt: cubeMacSalt(_macAddress));
      final facelets = Uint8List(20);
      _setBits(facelets, 0, 4, 0x04);
      _setBits(facelets, 4, 8, 10);
      _setSolvedCubies(facelets, 12, 33, 47, 91);
      final central = _FakeBleCentral(
        services: const [ganGen2Service],
        responsePacket: cipher.encrypt(facelets),
      );
      final session = await const GanCubeAdapter().connect(
        central,
        _supportedGanCandidate(),
        monotonicClock: StopwatchMonotonicClock(),
      );
      await session.start();

      expect(session, isA<ResettableSmartCubeSession>());
      central.onWrite = () async {
        if (central.writes.length == 4) {
          central._values.add(cipher.encrypt(facelets));
        }
      };
      await (session as ResettableSmartCubeSession).resetStateToSolved();

      final decoder = createGanPacketDecoder(GanProtocolGeneration.gen2);
      expect(central.writes, hasLength(4));
      expect(cipher.decrypt(central.writes[2]), decoder.resetToSolvedCommand);
      expect(cipher.decrypt(central.writes[3]), decoder.requestFaceletsCommand);

      await session.close();
      await central.close();
    },
  );

  test(
    'GAN12 ui Maglev uses advertised hardware MAC instead of platform id',
    () async {
      const hardwareMac = '11:22:33:44:55:66';
      final adapter = const GanCubeAdapter();
      final advertisement = BleAdvertisement(
        deviceId: 'AA:BB:CC:DD:EE:FF',
        name: 'GAN12uiM_CBOF',
        rawName: null,
        rssi: -40,
        services: const [ganGen4Service],
        manufacturerData: [
          BleManufacturerData(
            companyId: 0x1201,
            payload: Uint8List.fromList([
              0,
              0,
              0,
              0x66,
              0x55,
              0x44,
              0x33,
              0x22,
              0x11,
            ]),
          ),
        ],
      );
      final match = adapter.match(advertisement)!;
      final cipher = GanCubeCipher(macSalt: cubeMacSalt(hardwareMac));
      final facelets = Uint8List(20)
        ..[0] = 0xed
        ..[1] = 0x01
        ..[2] = 20;
      _setSolvedCubies(facelets, 32, 53, 69, 113);
      final central = _FakeBleCentral(
        services: const [ganGen4Service],
        responsePacket: cipher.encrypt(facelets),
      );
      final candidate = CubeDeviceCandidate(
        id: advertisement.deviceId,
        name: advertisement.displayName,
        vendor: match.vendor,
        protocolFamily: match.protocolFamily,
        supportStatus: match.supportStatus,
        adapterId: match.adapterId,
        protocolIdentity: match.protocolIdentity,
      );

      final session = await adapter.connect(
        central,
        candidate,
        monotonicClock: StopwatchMonotonicClock(),
      );
      final stateFuture = session.events
          .where((event) => event is SmartCubeStateEvent)
          .cast<SmartCubeStateEvent>()
          .first;
      await session.start();
      final state = await stateFuture;

      expect(match.protocolIdentity?.value, hardwareMac);
      expect(
        match.protocolIdentity?.source,
        CubeProtocolIdentitySource.manufacturerData,
      );
      expect(state.state.isSolved, isTrue);
      expect(central.writes, hasLength(2));

      await session.close();
      await central.close();
    },
  );

  test('GAN adapter times out and cleans up without initial state', () async {
    final central = _FakeBleCentral(services: const [ganGen4Service]);
    final diagnostics = <String>[];

    final session =
        await const GanCubeAdapter(
          initialStateTimeout: Duration(milliseconds: 10),
        ).connect(
          central,
          _supportedGanCandidate(),
          onDiagnostic: (stage, detail) =>
              diagnostics.add(detail == null ? stage : '$stage $detail'),
          monotonicClock: StopwatchMonotonicClock(),
        );

    await expectLater(
      session.start(),
      throwsA(
        isA<CubeConnectionFailure>().having(
          (error) => error.code,
          'code',
          CubeConnectionFailureCode.handshakeFailed,
        ),
      ),
    );

    expect(
      diagnostics,
      contains(
        'handshake.timed_out notifications=0 recognized=0 rejected=0 '
        'states=0',
      ),
    );
    await session.close();
    expect(central.unsubscribed, isTrue);
    expect(central.disconnected, isTrue);
    await central.close();
  });

  test('GAN session startup is idempotent', () async {
    final cipher = GanCubeCipher(macSalt: cubeMacSalt(_macAddress));
    final facelets = Uint8List(20);
    _setBits(facelets, 0, 4, 0x04);
    _setSolvedCubies(facelets, 12, 33, 47, 91);
    final central = _FakeBleCentral(
      services: const [ganGen2Service],
      responsePacket: cipher.encrypt(facelets),
    );
    final session = await const GanCubeAdapter().connect(
      central,
      _supportedGanCandidate(),
      monotonicClock: StopwatchMonotonicClock(),
    );
    final stateFuture = session.events.first;

    await Future.wait([session.start(), session.start()]);

    expect(await stateFuture, isA<SmartCubeStateEvent>());
    expect(central.writes, hasLength(2));
    await session.close();
    await central.close();
  });

  test(
    'GAN session forwards link loss, transport errors, and closes once',
    () async {
      final central = _FakeBleCentral(services: const [ganGen2Service]);
      final session = await const GanCubeAdapter().connect(
        central,
        _supportedGanCandidate(),
        monotonicClock: StopwatchMonotonicClock(),
      );
      final linkLoss = session.connectionStates.first;

      central.setConnected(false);
      expect(await linkLoss, isFalse);

      final startup = session.start();
      await Future<void>.delayed(Duration.zero);
      central.addTransportError(StateError('transport failed'));

      await expectLater(startup, throwsA(isA<StateError>()));
      await session.close();
      await session.close();

      expect(central.unsubscribeCount, 1);
      expect(central.disconnectCount, 1);
      await central.close();
    },
  );

  test(
    'controller receives state and immediate move through the full stack',
    () async {
      const hardwareMac = '11:22:33:44:55:66';
      final cipher = GanCubeCipher(macSalt: cubeMacSalt(hardwareMac));
      final statePacket = Uint8List(20)
        ..[0] = 0xed
        ..[1] = 0x01
        ..[2] = 20;
      _setSolvedCubies(statePacket, 32, 53, 69, 113);
      final movePacket = Uint8List(20)
        ..[0] = 0x01
        ..[1] = 0x08
        ..[2] = 0xd0
        ..[3] = 0x07
        ..[6] = 21
        ..[8] = 0x44;
      final central = _FakeBleCentral(
        services: const [ganGen4Service],
        responsePackets: [
          cipher.encrypt(statePacket),
          cipher.encrypt(movePacket),
        ],
      );
      final registry = CubeAdapterRegistry(const [GanCubeAdapter()]);
      final advertisement = BleAdvertisement(
        deviceId: 'platform-id-not-used-for-encryption',
        name: 'GAN12uiM_CBOF',
        rawName: null,
        rssi: -40,
        services: const [ganGen4Service],
        manufacturerData: [
          BleManufacturerData(
            companyId: 0x1201,
            payload: Uint8List.fromList([
              0,
              0,
              0,
              0x66,
              0x55,
              0x44,
              0x33,
              0x22,
              0x11,
            ]),
          ),
        ],
      );
      final gateway = BleCubeConnectionGateway(
        central: central,
        registry: registry,
      );
      final controller = CubeConnectionController(gateway: gateway);
      final received = <SmartCubeEvent>[];
      final subscription = controller.events.listen(received.add);

      await controller.connect(registry.identify(advertisement));
      await Future<void>.delayed(Duration.zero);

      expect(controller.status, CubeConnectionStatus.connected);
      expect(received, hasLength(2));
      expect(received[0], isA<SmartCubeStateEvent>());
      expect((received[1] as SmartCubeMoveEvent).move.notation, "B'");
      expect(central.writes, hasLength(2));

      await subscription.cancel();
      await controller.close();
      controller.dispose();
    },
  );

  test(
    'wrong protocol identity produces redacted handshake evidence',
    () async {
      const wrongIdentity = 'AA:BB:CC:DD:EE:FF';
      final wrongCipher = GanCubeCipher(macSalt: cubeMacSalt(wrongIdentity));
      final facelets = Uint8List(20)
        ..[0] = 0xed
        ..[1] = 0x01
        ..[2] = 20;
      _setSolvedCubies(facelets, 32, 53, 69, 113);
      final central = _FakeBleCentral(
        services: const [ganGen4Service],
        responsePacket: wrongCipher.encrypt(facelets),
      );
      final diagnostics = <String>[];
      final session =
          await const GanCubeAdapter(
            initialStateTimeout: Duration(milliseconds: 10),
          ).connect(
            central,
            _supportedGanCandidate(),
            onDiagnostic: (stage, detail) =>
                diagnostics.add(detail == null ? stage : '$stage $detail'),
            monotonicClock: StopwatchMonotonicClock(),
          );

      await expectLater(
        session.start(),
        throwsA(
          isA<CubeConnectionFailure>().having(
            (error) => error.code,
            'code',
            CubeConnectionFailureCode.handshakeFailed,
          ),
        ),
      );

      final report = diagnostics.join('\n');
      expect(report, contains('notifications=1 recognized=0'));
      expect(report, contains('states=0'));
      expect(report, isNot(contains(_macAddress)));
      expect(report, isNot(contains(wrongIdentity)));
      await session.close();
      await central.close();
    },
  );

  test('GAN adapter disconnects when no supported service is found', () async {
    final central = _FakeBleCentral(services: const ['unsupported']);

    await expectLater(
      const GanCubeAdapter().connect(
        central,
        _supportedGanCandidate(),
        monotonicClock: StopwatchMonotonicClock(),
      ),
      throwsA(isA<Exception>()),
    );

    expect(central.connected, isTrue);
    expect(central.disconnected, isTrue);
    await central.close();
  });
}

const _macAddress = '11:22:33:44:55:66';

CubeDeviceCandidate _supportedGanCandidate() => const CubeDeviceCandidate(
  id: _macAddress,
  name: 'GAN12ui',
  vendor: CubeVendor.gan,
  protocolFamily: CubeProtocolFamily.gan,
  supportStatus: CubeSupportStatus.supported,
  adapterId: GanCubeAdapter.adapterId,
  protocolIdentity: CubeProtocolIdentity(
    value: _macAddress,
    source: CubeProtocolIdentitySource.platformDeviceId,
  ),
);

final class _FakeBleCentral implements BleCentral {
  _FakeBleCentral({
    required this.services,
    this.responsePacket,
    this.responsePackets = const [],
  });

  final List<String> services;
  final Uint8List? responsePacket;
  final List<Uint8List> responsePackets;
  final _advertisements = StreamController<BleAdvertisement>.broadcast();
  final _values = StreamController<Uint8List>.broadcast();
  final _connectionStates = StreamController<bool>.broadcast();
  final List<Uint8List> writes = [];
  bool connected = false;
  bool disconnected = false;
  bool subscribed = false;
  bool unsubscribed = false;
  int disconnectCount = 0;
  int unsubscribeCount = 0;
  bool _didRespond = false;
  Future<void> Function()? onWrite;

  @override
  Stream<BleAdvertisement> get advertisements => _advertisements.stream;

  @override
  Future<bool> isBluetoothAvailable() async => true;

  @override
  Future<bool> hasPermissions() async => true;

  @override
  Future<void> requestPermissions() async {}

  @override
  Future<void> startScan() async {}

  @override
  Future<void> stopScan() async {}

  @override
  Future<void> connect(String deviceId) async {
    connected = true;
  }

  @override
  Future<void> disconnect(String deviceId) async {
    disconnected = true;
    disconnectCount++;
  }

  @override
  Stream<bool> connectionState(String deviceId) => _connectionStates.stream;

  @override
  Future<List<String>> discoverServiceUuids(String deviceId) async => services;

  @override
  Stream<Uint8List> characteristicValues(
    String deviceId,
    String characteristic,
  ) => _values.stream;

  @override
  Future<void> subscribe(
    String deviceId,
    String service,
    String characteristic,
  ) async {
    subscribed = true;
  }

  @override
  Future<void> unsubscribe(
    String deviceId,
    String service,
    String characteristic,
  ) async {
    unsubscribed = true;
    unsubscribeCount++;
  }

  void setConnected(bool connected) => _connectionStates.add(connected);

  void addTransportError(Object error) =>
      _values.addError(error, StackTrace.empty);

  @override
  Future<void> write(
    String deviceId,
    String service,
    String characteristic,
    Uint8List value,
  ) async {
    writes.add(Uint8List.fromList(value));
    await onWrite?.call();
    if (_didRespond) return;
    _didRespond = true;
    final response = responsePacket;
    if (response != null) _values.add(response);
    for (final packet in responsePackets) {
      _values.add(packet);
    }
  }

  @override
  Future<void> close() async {
    await _advertisements.close();
    await _values.close();
    await _connectionStates.close();
  }
}

final class _ManualTimer implements Timer {
  _ManualTimer(this._callback);

  final void Function() _callback;
  @override
  bool isActive = true;
  @override
  int tick = 0;

  void fire() {
    if (!isActive) return;
    isActive = false;
    tick++;
    _callback();
  }

  @override
  void cancel() => isActive = false;
}

void _setSolvedCubies(
  Uint8List target,
  int cornerPermutationStart,
  int cornerOrientationStart,
  int edgePermutationStart,
  int edgeOrientationStart,
) {
  for (var index = 0; index < 7; index++) {
    _setBits(target, cornerPermutationStart + index * 3, 3, index);
    _setBits(target, cornerOrientationStart + index * 2, 2, 0);
  }
  for (var index = 0; index < 11; index++) {
    _setBits(target, edgePermutationStart + index * 4, 4, index);
    _setBits(target, edgeOrientationStart + index, 1, 0);
  }
}

void _setBits(Uint8List target, int startBit, int bitLength, int value) {
  for (var index = 0; index < bitLength; index++) {
    final absoluteBit = startBit + index;
    final valueBit = (value >> (bitLength - 1 - index)) & 1;
    final mask = 1 << (7 - absoluteBit % 8);
    final byteIndex = absoluteBit ~/ 8;
    target[byteIndex] = valueBit == 1
        ? target[byteIndex] | mask
        : target[byteIndex] & ~mask;
  }
}
