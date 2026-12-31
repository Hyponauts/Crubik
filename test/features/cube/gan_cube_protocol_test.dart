import 'dart:typed_data';

import 'package:crubik/features/cube/data/gan_cube_protocol.dart';
import 'package:crubik/features/cube/domain/smart_cube_event.dart';
import 'package:crubik/features/practice/application/solve_recording_builder.dart';
import 'package:crubik/features/practice/domain/solve_recording.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final snapshotSerial in [20, 21]) {
    test('Gen4 ignores snapshot $snapshotSerial while recovering to 22', () {
      final decoder = GanModernPacketDecoder.gen4();
      final now = DateTime.utc(2026);
      GanDecodedPacket decode(Uint8List packet) =>
          decoder.decode(packet, now, hostTimestamp: Duration.zero);
      Uint8List history(int serial) => Uint8List(20)
        ..[0] = 0xd1
        ..[1] = 2
        ..[2] = serial
        ..[3] = 0xaf; // One valid turn followed by an invalid face.

      decode(_gen4State(20));
      decode(_gen4State(22));
      expect(decode(history(21)).moves.map((move) => move.serial), [21]);
      expect(decode(_gen4State(snapshotSerial)).kind, GanPacketKind.ignored);

      final recovered = decode(history(22));
      expect(recovered.moves.map((move) => move.serial), [22]);
      expect(
        recovered.events.whereType<SmartCubeStateEvent>().single.serial,
        22,
      );
      expect(recovered.events.whereType<SmartCubeDataGapEvent>(), isEmpty);
      expect(decoder.hasPendingRecovery, isFalse);
    });
  }

  test('Gen4 keeps requesting a gap beyond the accepted pending state', () {
    final decoder = GanModernPacketDecoder.gen4();
    final now = DateTime.utc(2026);
    decoder.decode(_gen4State(10), now, hostTimestamp: Duration.zero);
    decoder.decode(
      _gen4Move(13),
      now,
      hostTimestamp: const Duration(seconds: 1),
    );
    decoder.decode(
      _gen4Move(15),
      now,
      hostTimestamp: const Duration(seconds: 2),
    );
    decoder.decode(
      _gen4State(13),
      now,
      hostTimestamp: const Duration(seconds: 3),
    );
    final history = Uint8List(20)
      ..[0] = 0xd1
      ..[1] = 2
      ..[2] = 12
      ..[3] = 0xa0;
    final partial = decoder.decode(
      history,
      now,
      hostTimestamp: const Duration(seconds: 4),
    );
    expect(partial.moves.map((move) => move.serial), [11, 12, 13]);
    expect(partial.commands.any((command) => command[2] == 15), isTrue);
    expect(decoder.hasPendingRecovery, isTrue);
    history[2] = 14;
    final remaining = decoder.decode(
      history,
      now,
      hostTimestamp: const Duration(seconds: 5),
    );
    expect(remaining.moves.map((move) => move.serial), [14, 15]);
    expect(decoder.hasPendingRecovery, isFalse);
  });

  test('Gen4 retains full serial identity across an eight-bit alias', () {
    final decoder = GanModernPacketDecoder.gen4();
    final now = DateTime.utc(2026);
    decoder.decode(_gen4State(100), now, hostTimestamp: Duration.zero);
    decoder.decode(
      _gen4State(101),
      now,
      hostTimestamp: const Duration(seconds: 1),
    );
    for (final serial in [104, 356, 357]) {
      decoder.decode(
        _gen4Move(serial),
        now,
        hostTimestamp: const Duration(seconds: 2),
      );
    }
    decoder.expirePendingRecovery(now, const Duration(minutes: 2));
    decoder.decode(
      _gen4State(355),
      now,
      hostTimestamp: const Duration(minutes: 3),
    );
    final fallback = decoder.expirePendingRecovery(
      now,
      const Duration(minutes: 4),
    );
    expect(fallback.moves.map((move) => move.serial), [356, 357]);
  });

  for (final start in [254, 65534]) {
    test('Gen4 resolves eight-bit history after serial $start', () {
      final decoder = GanModernPacketDecoder.gen4();
      final now = DateTime.utc(2026);
      decoder.decode(_gen4State(start), now, hostTimestamp: Duration.zero);
      decoder.decode(
        _gen4Move((start + 2) & 0xffff),
        now,
        hostTimestamp: const Duration(seconds: 1),
      );
      final history = Uint8List(20)
        ..[0] = 0xd1
        ..[1] = 2
        ..[2] = (start + 1) & 0xff
        ..[3] = 0xa0;
      final recovered = decoder.decode(
        history,
        now,
        hostTimestamp: const Duration(seconds: 2),
      );
      expect(recovered.moves.map((move) => move.serial), [
        (start + 1) & 0xffff,
        (start + 2) & 0xffff,
      ]);
      expect(recovered.commands, isEmpty);
    });
  }
  for (final start in [20, 254, 65534]) {
    for (final expires in [true, false]) {
      test(
        'Gen4 preserves live suffix after fallback (start $start, expiry $expires)',
        () {
          final decoder = GanModernPacketDecoder.gen4();
          final receivedAt = DateTime.utc(2026);
          var state = _gen4State(start);
          decoder.decode(state, receivedAt, hostTimestamp: Duration.zero);
          state = _gen4State((start + 2) & 0xffff);
          decoder.decode(
            state,
            receivedAt,
            hostTimestamp: const Duration(seconds: 1),
          );
          final live = _gen4Move((start + 3) & 0xffff);
          decoder.decode(
            live,
            receivedAt,
            hostTimestamp: const Duration(seconds: 2),
          );
          final GanDecodedPacket fallback;
          if (expires) {
            fallback = decoder.expirePendingRecovery(
              receivedAt,
              const Duration(minutes: 2),
            );
          } else {
            final unrelated = Uint8List(20)
              ..[0] = 0xd1
              ..[1] = 2
              ..[2] = (start + 10) & 0xff
              ..[3] = 0xa0;
            decoder.decode(
              unrelated,
              receivedAt,
              hostTimestamp: const Duration(seconds: 3),
            );
            fallback = decoder.decode(
              unrelated,
              receivedAt,
              hostTimestamp: const Duration(seconds: 4),
            );
          }
          expect(fallback.events.first, isA<SmartCubeDataGapEvent>());
          expect(fallback.events[1], isA<SmartCubeStateEvent>());
          expect(fallback.moves.single.serial, (start + 3) & 0xffff);
          expect(
            fallback.moves.single.hostTimestamp,
            const Duration(seconds: 2),
          );
          live[6] = (start + 4) & 0xff;
          live[7] = ((start + 4) & 0xffff) >> 8;
          final next = decoder.decode(
            live,
            receivedAt,
            hostTimestamp: const Duration(seconds: 5),
          );
          expect(next.moves.single.serial, (start + 4) & 0xffff);
          expect(next.commands, isEmpty);
        },
      );
    }
  }
  test('Gen4 requests fresh state for a noncontiguous fallback suffix', () {
    final decoder = GanModernPacketDecoder.gen4();
    final receivedAt = DateTime.utc(2026);
    final state = Uint8List(20)
      ..[0] = 0xed
      ..[1] = 1
      ..[2] = 20;
    _setSolvedCubies(state, 32, 53, 69, 113);
    decoder.decode(state, receivedAt, hostTimestamp: Duration.zero);
    state[2] = 22;
    decoder.decode(
      state,
      receivedAt,
      hostTimestamp: const Duration(seconds: 1),
    );
    final live = Uint8List(20)
      ..[0] = 1
      ..[1] = 8
      ..[6] = 24
      ..[8] = 1;
    decoder.decode(live, receivedAt, hostTimestamp: const Duration(seconds: 2));
    final fallback = decoder.expirePendingRecovery(
      receivedAt,
      const Duration(minutes: 2),
    );
    expect(fallback.moves, isEmpty);
    expect(
      fallback.commands,
      contains(orderedEquals(decoder.requestFaceletsCommand)),
    );
    state[2] = 23;
    decoder.decode(
      state,
      receivedAt,
      hostTimestamp: const Duration(seconds: 3),
    );
    final secondFallback = decoder.expirePendingRecovery(
      receivedAt,
      const Duration(minutes: 4),
    );
    expect(secondFallback.moves.single.serial, 24);
  });
  test(
    'selects GAN Gen2, Gen3, and Gen4 definitions by discovered service',
    () {
      expect(
        ganProtocolForServices([ganGen2Service])?.generation,
        GanProtocolGeneration.gen2,
      );
      expect(
        ganProtocolForServices([ganGen3Service])?.generation,
        GanProtocolGeneration.gen3,
      );
      expect(
        ganProtocolForServices([ganGen4Service])?.generation,
        GanProtocolGeneration.gen4,
      );
      expect(ganProtocolForServices(['unsupported']), isNull);
    },
  );

  test('GAN cipher round-trips 16 and 20 byte packets', () {
    final ganCipher = GanCubeCipher(macSalt: [6, 5, 4, 3, 2, 1]);
    final moyuCipher = GanCubeCipher(
      macSalt: [6, 5, 4, 3, 2, 1],
      encryptionKey: GanEncryptionKey.moyuAi2023,
    );

    for (final length in [16, 20]) {
      final plain = Uint8List.fromList(
        List<int>.generate(length, (index) => index),
      );
      final encrypted = ganCipher.encrypt(plain);

      expect(encrypted, isNot(plain));
      expect(ganCipher.decrypt(encrypted), plain);
      expect(moyuCipher.encrypt(plain), isNot(encrypted));
    }
  });

  test('reset commands match each GAN generation and clear move tracking', () {
    final gen2 = GanGen2PacketDecoder();
    final gen3 = GanModernPacketDecoder.gen3();
    final gen4 = GanModernPacketDecoder.gen4();
    expect(gen2.resetToSolvedCommand, hasLength(20));
    expect(gen2.resetToSolvedCommand.take(4), [0x0a, 0x05, 0x39, 0x77]);
    expect(gen3.resetToSolvedCommand, hasLength(16));
    expect(gen3.resetToSolvedCommand.take(5), [0x68, 0x05, 0x05, 0x39, 0x77]);
    expect(gen4.resetToSolvedCommand, hasLength(20));
    expect(gen4.resetToSolvedCommand.take(5), [0xd2, 0x0d, 0x05, 0x39, 0x77]);

    final receivedAt = DateTime.utc(2026);
    final state = Uint8List(20)
      ..[0] = 0xed
      ..[1] = 1
      ..[2] = 20;
    _setSolvedCubies(state, 32, 53, 69, 113);
    gen4.decode(state, receivedAt, hostTimestamp: Duration.zero);
    gen4.resetTracking();
    state[2] = 0;
    final afterReset = gen4.decode(
      state,
      receivedAt,
      hostTimestamp: Duration.zero,
    );
    expect(afterReset.states.single.state.isSolved, isTrue);
    expect(afterReset.commands, isEmpty);
  });

  test('Gen2 decoder initializes from facelets and decodes live moves', () {
    final decoder = GanGen2PacketDecoder();
    final receivedAt = DateTime.utc(2026);
    final facelets = Uint8List(20);
    _setBits(facelets, 0, 4, 0x04);
    _setBits(facelets, 4, 8, 10);
    _setSolvedCubies(facelets, 12, 33, 47, 91);

    final initial = decoder.decode(
      facelets,
      receivedAt,
      hostTimestamp: Duration.zero,
    );
    expect(initial.states.single.state.isSolved, isTrue);

    final move = Uint8List(20);
    _setBits(move, 0, 4, 0x02);
    _setBits(move, 4, 8, 11);
    _setBits(move, 12, 4, 1);
    _setBits(move, 16, 1, 0);
    _setBits(move, 47, 16, 123);
    final decoded = decoder.decode(
      move,
      receivedAt,
      hostTimestamp: Duration.zero,
    );

    expect(decoded.moves.single.move.notation, 'R');
    expect(decoded.moves.single.serial, 11);
    expect(
      decoded.moves.single.cubeTimestamp,
      const Duration(milliseconds: 123),
    );
    expect(decoded.moves.single.recovered, isFalse);
  });

  test('Gen2 decoder recovers recent moves embedded in the next packet', () {
    final decoder = GanGen2PacketDecoder();
    final receivedAt = DateTime.utc(2026);
    final facelets = Uint8List(20);
    _setBits(facelets, 0, 4, 0x04);
    _setBits(facelets, 4, 8, 11);
    _setSolvedCubies(facelets, 12, 33, 47, 91);
    decoder.decode(facelets, receivedAt, hostTimestamp: Duration.zero);

    final packet = Uint8List(20);
    _setBits(packet, 0, 4, 0x02);
    _setBits(packet, 4, 8, 13);
    _setBits(packet, 12, 4, 2);
    _setBits(packet, 16, 1, 0);
    _setBits(packet, 17, 4, 0);
    _setBits(packet, 21, 1, 1);
    _setBits(packet, 47, 16, 50);
    _setBits(packet, 63, 16, 40);

    final decoded = decoder.decode(
      packet,
      receivedAt,
      hostTimestamp: const Duration(milliseconds: 42),
    );

    expect(decoded.moves.map((event) => event.move.notation), ["U'", 'F']);
    expect(decoded.moves.map((event) => event.recovered), [isTrue, isFalse]);
    expect(decoded.moves.map((event) => event.hostTimestamp), const [
      Duration(milliseconds: 42),
      Duration(milliseconds: 42),
    ]);
  });

  group('Gen2 zero intervals', () {
    final receivedAt = DateTime.utc(2026);
    late GanGen2PacketDecoder decoder;

    void state(int serial) {
      final facelets = Uint8List(20);
      _setBits(facelets, 0, 4, 0x04);
      _setBits(facelets, 4, 8, serial);
      _setSolvedCubies(facelets, 12, 33, 47, 91);
      decoder.decode(facelets, receivedAt, hostTimestamp: Duration.zero);
    }

    GanDecodedPacket moves(int serial, List<(int, int)> turns) {
      final packet = Uint8List(20);
      _setBits(packet, 0, 4, 0x02);
      _setBits(packet, 4, 8, serial);
      for (final (index, (code, delta)) in turns.reversed.indexed) {
        _setBits(packet, 12 + index * 5, 5, code);
        _setBits(packet, 47 + index * 16, 16, delta);
      }
      return decoder.decode(
        packet,
        receivedAt,
        hostTimestamp: const Duration(milliseconds: 100),
      );
    }

    setUp(() {
      decoder = GanGen2PacketDecoder();
      state(8);
    });

    test('GAN12 PLL keeps the timeline across live L prime and R', () {
      final first = moves(9, [(9, 664)]);
      final second = moves(10, [(2, 0)]);
      final third = moves(11, [(9, 258)]);

      expect(second.events.single, isA<SmartCubeMoveEvent>());
      final sequence = [...first.moves, ...second.moves, ...third.moves];
      expect(sequence.map((e) => e.move.notation), ["L'", "R", "L'"]);
      expect(sequence.map((e) => e.cubeTimestamp?.inMilliseconds), [
        664,
        664,
        922,
      ]);
    });

    test(
      'every opposite pair shares a tick in recovered history across wrap',
      () {
        for (var code = 0; code < 12; code++) {
          for (final direction in [0, 1]) {
            decoder.resetTracking();
            state(254);
            final opposite = ((code ~/ 2 + 3) % 6) * 2 + direction;
            final result = moves(1, [(code, 100), (opposite, 0), (code, 20)]);
            expect(result.events, hasLength(3));
            expect(result.moves.map((e) => e.serial), [255, 0, 1]);
            expect(result.moves.map((e) => e.cubeTimestamp?.inMilliseconds), [
              100,
              100,
              120,
            ]);
          }
        }
      },
    );

    test('same and adjacent faces still flag an unknown interval', () {
      for (final code in [0, 1, 2, 4, 8, 10]) {
        state(8);
        final result = moves(10, [(0, 100), (code, 0)]);
        expect(
          result.events.whereType<SmartCubeDataGapEvent>().single.reason,
          SmartCubeDataGapReason.cubeClockDiscontinuity,
        );
        expect(result.moves.last.cubeTimestamp, isNull);
      }
    });

    test('no pairing across a snapshot, invalid turn, or missing history', () {
      moves(9, [(9, 100)]);
      state(9);
      expect(moves(10, [(2, 0)]).moves.single.cubeTimestamp, isNull);
      final invalid = moves(13, [(9, 100), (15, 10), (2, 0)]);
      expect(invalid.moves.last.cubeTimestamp, isNull);
      moves(14, [(9, 100)]);
      final overflow = moves(22, [(2, 0), ...List.filled(6, (0, 10))]);
      expect(overflow.moves.first.cubeTimestamp, isNull);
    });
  });

  test('Gen2 reports history overflow and does not invent overflow timing', () {
    final decoder = GanGen2PacketDecoder();
    final receivedAt = DateTime.utc(2026);
    final facelets = Uint8List(20);
    _setBits(facelets, 0, 4, 0x04);
    _setBits(facelets, 4, 8, 1);
    _setSolvedCubies(facelets, 12, 33, 47, 91);
    decoder.decode(facelets, receivedAt, hostTimestamp: Duration.zero);

    final packet = Uint8List(20);
    _setBits(packet, 0, 4, 0x02);
    _setBits(packet, 4, 8, 10);
    for (var index = 0; index < 7; index++) {
      _setBits(packet, 12 + 5 * index, 4, index % 6);
      _setBits(packet, 47 + 16 * index, 16, index == 0 ? 0 : 10);
    }

    final decoded = decoder.decode(
      packet,
      receivedAt,
      hostTimestamp: const Duration(milliseconds: 50),
    );
    final gaps = decoded.events.whereType<SmartCubeDataGapEvent>().toList();

    expect(gaps.first.reason, SmartCubeDataGapReason.missedMoves);
    expect(gaps.first.missingMoveCount, 2);
    expect(gaps.last.reason, SmartCubeDataGapReason.cubeClockDiscontinuity);
    expect(decoded.moves.last.cubeTimestamp, isNull);
    expect(decoded.events.map((event) => event.hostTimestamp).toSet(), {
      const Duration(milliseconds: 50),
    });
  });

  test('Gen2 marks invalid moves without losing their clock delta', () {
    final decoder = GanGen2PacketDecoder();
    final receivedAt = DateTime.utc(2026);
    final facelets = Uint8List(20);
    _setBits(facelets, 0, 4, 0x04);
    _setBits(facelets, 4, 8, 10);
    _setSolvedCubies(facelets, 12, 33, 47, 91);
    decoder.decode(facelets, receivedAt, hostTimestamp: Duration.zero);
    final packet = Uint8List(20);
    _setBits(packet, 0, 4, 0x02);
    _setBits(packet, 4, 8, 13);
    for (final (index, face, elapsed) in [
      (2, 1, 50),
      (1, 15, 100),
      (0, 2, 150),
    ]) {
      _setBits(packet, 12 + 5 * index, 4, face);
      _setBits(packet, 47 + 16 * index, 16, elapsed);
    }

    final decoded = decoder.decode(
      packet,
      receivedAt,
      hostTimestamp: const Duration(milliseconds: 300),
    );
    final nextPacket = Uint8List(20);
    _setBits(nextPacket, 0, 4, 0x02);
    _setBits(nextPacket, 4, 8, 14);
    _setBits(nextPacket, 12, 4, 0);
    _setBits(nextPacket, 47, 16, 200);
    final next = decoder.decode(
      nextPacket,
      receivedAt,
      hostTimestamp: const Duration(milliseconds: 500),
    );
    final builder = SolveRecordingBuilder()..start(Duration.zero);
    for (final event in [...decoded.events, ...next.events]) {
      switch (event) {
        case SmartCubeMoveEvent():
          builder.recordMove(event);
        case SmartCubeDataGapEvent():
          builder.recordSmartCubeGap(event);
        case _:
          fail('Unexpected Gen2 event: ${event.runtimeType}');
      }
    }
    final recording = builder.finish()!;

    expect(decoded.events, [
      isA<SmartCubeMoveEvent>(),
      isA<SmartCubeDataGapEvent>(),
      isA<SmartCubeMoveEvent>(),
    ]);
    final gap = decoded.events.whereType<SmartCubeDataGapEvent>().single;
    expect(gap.reason, SmartCubeDataGapReason.malformedPacket);
    expect(gap.missingMoveCount, 1);
    expect(decoded.moves.map((move) => move.serial), [11, 13]);
    expect(decoded.moves.map((move) => move.cubeTimestamp), const [
      Duration(milliseconds: 50),
      Duration(milliseconds: 300),
    ]);
    expect(recording.intervalForMove(1).duration, isNull);
    expect(
      recording.intervalForMove(1).source,
      RecordingTimingSource.unavailable,
    );
    expect(
      recording.intervalForMove(2).duration,
      const Duration(milliseconds: 200),
    );
    expect(
      recording.intervalForMove(2).source,
      RecordingTimingSource.cubeClock,
    );
  });

  test('Gen2 decodes quaternion, sign, velocity, and host receipt time', () {
    final packet = Uint8List(20);
    _setBits(packet, 0, 4, 0x01);
    _setBits(packet, 4, 16, 0x7fff);
    _setBits(packet, 20, 16, 0xbfff);
    _setBits(packet, 36, 16, 0x1fff);
    _setBits(packet, 52, 16, 0);
    _setBits(packet, 68, 4, 0x5);
    _setBits(packet, 72, 4, 0xb);
    _setBits(packet, 76, 4, 0);

    final decoded = GanGen2PacketDecoder().decode(
      packet,
      DateTime.utc(2026),
      hostTimestamp: const Duration(milliseconds: 17),
    );
    final orientation = decoded.events.single as SmartCubeOrientationEvent;

    expect(decoded.kind, GanPacketKind.orientation);
    expect(orientation.orientation.w, 1);
    expect(orientation.orientation.x, closeTo(-0.5, 0.0001));
    expect(orientation.orientation.y, closeTo(0.25, 0.0001));
    expect(orientation.angularVelocity?.x, 5);
    expect(orientation.angularVelocity?.y, -3);
    expect(orientation.angularVelocity?.unit, 'gan_odr_step');
    expect(orientation.hostTimestamp, const Duration(milliseconds: 17));
  });

  test('Gen2 hardware packet reports gyroscope support', () {
    final packet = Uint8List(20);
    _setBits(packet, 0, 4, 0x05);
    _setBits(packet, 104, 1, 1);

    final decoded = GanGen2PacketDecoder().decode(
      packet,
      DateTime.utc(2026),
      hostTimestamp: Duration.zero,
    );
    final capabilities = decoded.events.single as SmartCubeCapabilitiesEvent;

    expect(decoded.kind, GanPacketKind.hardware);
    expect(capabilities.capabilities.gyroscope, isTrue);
  });

  test('Gen3 decoder translates a packet into a standard cube move', () {
    final decoder = GanModernPacketDecoder.gen3();
    expect(decoder.requestFaceletsCommand, hasLength(16));
    expect(decoder.requestFaceletsCommand.take(2), [0x68, 0x01]);
    final receivedAt = DateTime.utc(2026);
    final facelets = Uint8List(20)
      ..[0] = 0x55
      ..[1] = 0x02
      ..[2] = 0x01
      ..[3] = 10;
    _setSolvedCubies(facelets, 40, 61, 77, 121);
    expect(
      decoder
          .decode(facelets, receivedAt, hostTimestamp: Duration.zero)
          .states
          .single
          .state
          .isSolved,
      isTrue,
    );

    final packet = Uint8List(16)
      ..[0] = 0x55
      ..[1] = 0x01
      ..[2] = 0x08
      ..[3] = 0xe8
      ..[4] = 0x03
      ..[7] = 11
      ..[9] = 32;
    final decoded = decoder.decode(
      packet,
      receivedAt,
      hostTimestamp: Duration.zero,
    );

    expect(decoded.moves.single.move.notation, 'R');
    expect(decoded.moves.single.serial, 11);
    expect(decoded.moves.single.cubeTimestamp, const Duration(seconds: 1));
  });

  test('Gen4 decoder translates a packet into a standard cube move', () {
    final decoder = GanModernPacketDecoder.gen4();
    expect(decoder.requestFaceletsCommand, hasLength(20));
    expect(decoder.requestFaceletsCommand.take(6), [
      0xdd,
      0x04,
      0x00,
      0xed,
      0,
      0,
    ]);
    final receivedAt = DateTime.utc(2026);
    final facelets = Uint8List(20)
      ..[0] = 0xed
      ..[1] = 0x01
      ..[2] = 20;
    _setSolvedCubies(facelets, 32, 53, 69, 113);
    expect(
      decoder
          .decode(facelets, receivedAt, hostTimestamp: Duration.zero)
          .states
          .single
          .state
          .isSolved,
      isTrue,
    );

    final packet = Uint8List(20)
      ..[0] = 0x01
      ..[1] = 0x08
      ..[2] = 0xd0
      ..[3] = 0x07
      ..[6] = 21
      ..[8] = 0x44;
    final decoded = decoder.decode(
      packet,
      receivedAt,
      hostTimestamp: Duration.zero,
    );

    expect(decoded.moves.single.move.notation, "B'");
    expect(decoded.moves.single.serial, 21);
    expect(decoded.moves.single.cubeTimestamp, const Duration(seconds: 2));
  });

  test(
    'Gen4 recovery preserves receipts when moves are emitted out of receipt order',
    () {
      final decoder = GanModernPacketDecoder.gen4();
      final receivedAt = DateTime.utc(2026);
      final state = Uint8List(20)
        ..[0] = 0xed
        ..[1] = 1
        ..[2] = 20;
      _setSolvedCubies(state, 32, 53, 69, 113);
      decoder.decode(state, receivedAt, hostTimestamp: Duration.zero);
      final live = Uint8List(20)
        ..[0] = 1
        ..[1] = 8
        ..[6] = 22
        ..[8] = 1;
      final buffered = decoder.decode(
        live,
        receivedAt,
        hostTimestamp: const Duration(seconds: 1),
      );
      expect(buffered.events, isEmpty);
      expect(buffered.commands, isNotEmpty);

      final history = Uint8List(20)
        ..[0] = 0xd1
        ..[1] = 2
        ..[2] = 21
        ..[3] = 0xa0;
      final recovered = decoder.decode(
        history,
        receivedAt,
        hostTimestamp: const Duration(seconds: 2),
      );

      expect(recovered.moves.map((event) => event.serial), [21, 22]);
      expect(recovered.moves.map((event) => event.recovered), [true, false]);
      expect(recovered.moves.map((event) => event.hostTimestamp), const [
        Duration(seconds: 2),
        Duration(seconds: 1),
      ]);
    },
  );

  test(
    'Gen4 applies a state after its recovered moves, without a false gap',
    () {
      final decoder = GanModernPacketDecoder.gen4();
      final receivedAt = DateTime.utc(2026);
      final state = Uint8List(20)
        ..[0] = 0xed
        ..[1] = 1
        ..[2] = 20;
      _setSolvedCubies(state, 32, 53, 69, 113);
      decoder.decode(state, receivedAt, hostTimestamp: Duration.zero);

      final live = Uint8List(20)
        ..[0] = 1
        ..[1] = 8
        ..[6] = 22
        ..[8] = 1;
      expect(
        decoder
            .decode(live, receivedAt, hostTimestamp: const Duration(seconds: 1))
            .events,
        isEmpty,
      );
      state[2] = 22;
      final pending = decoder.decode(
        state,
        receivedAt,
        hostTimestamp: const Duration(milliseconds: 1500),
      );
      expect(pending.events, isEmpty);
      expect(pending.commands, isNotEmpty);

      final history = Uint8List(20)
        ..[0] = 0xd1
        ..[1] = 2
        ..[2] = 21
        ..[3] = 0xa0;
      final recovered = decoder.decode(
        history,
        receivedAt,
        hostTimestamp: const Duration(seconds: 2),
      );
      expect(
        recovered.events.whereType<SmartCubeMoveEvent>().map(
          (move) => move.serial,
        ),
        [21, 22],
      );
      expect(recovered.events.last, isA<SmartCubeStateEvent>());
      expect(recovered.events.whereType<SmartCubeDataGapEvent>(), isEmpty);
    },
  );

  test('Gen4 keeps a pending state across partial history replies', () {
    final decoder = GanModernPacketDecoder.gen4();
    final receivedAt = DateTime.utc(2026);
    final state = Uint8List(20)
      ..[0] = 0xed
      ..[1] = 1
      ..[2] = 20;
    _setSolvedCubies(state, 32, 53, 69, 113);
    decoder.decode(state, receivedAt, hostTimestamp: Duration.zero);

    final live = Uint8List(20)
      ..[0] = 1
      ..[1] = 8
      ..[6] = 24
      ..[8] = 1;
    decoder.decode(live, receivedAt, hostTimestamp: const Duration(seconds: 1));
    state[2] = 22;
    decoder.decode(
      state,
      receivedAt,
      hostTimestamp: const Duration(seconds: 2),
    );

    final newestHistory = Uint8List(20)
      ..[0] = 0xd1
      ..[1] = 2
      ..[2] = 24
      ..[3] = 0xa0;
    final partial = decoder.decode(
      newestHistory,
      receivedAt,
      hostTimestamp: const Duration(seconds: 3),
    );
    expect(partial.events, isEmpty);
    expect(partial.commands, isNotEmpty);

    final olderHistory = Uint8List.fromList(newestHistory)..[2] = 22;
    final recovered = decoder.decode(
      olderHistory,
      receivedAt,
      hostTimestamp: const Duration(seconds: 4),
    );
    expect(recovered.moves.map((move) => move.serial), [21, 22, 23, 24]);
    expect(recovered.events[2], isA<SmartCubeStateEvent>());
    expect(recovered.events.whereType<SmartCubeDataGapEvent>(), isEmpty);
  });

  test('Gen4 reports a genuine gap when history cannot recover moves', () {
    final decoder = GanModernPacketDecoder.gen4();
    final receivedAt = DateTime.utc(2026);
    final state = Uint8List(20)
      ..[0] = 0xed
      ..[1] = 1
      ..[2] = 20;
    _setSolvedCubies(state, 32, 53, 69, 113);
    decoder.decode(state, receivedAt, hostTimestamp: Duration.zero);
    state[2] = 22;
    decoder.decode(
      state,
      receivedAt,
      hostTimestamp: const Duration(seconds: 1),
    );

    final unrelatedHistory = Uint8List(20)
      ..[0] = 0xd1
      ..[1] = 2
      ..[2] = 30
      ..[3] = 0xa0;
    final first = decoder.decode(
      unrelatedHistory,
      receivedAt,
      hostTimestamp: const Duration(seconds: 2),
    );
    expect(first.events, isEmpty);
    expect(first.commands, isNotEmpty);

    final second = decoder.decode(
      unrelatedHistory,
      receivedAt,
      hostTimestamp: const Duration(seconds: 3),
    );
    expect(second.events.first, isA<SmartCubeDataGapEvent>());
    expect(second.events.last, isA<SmartCubeStateEvent>());
  });

  test('Gen4 expires unresolved recovery without inventing missing moves', () {
    final decoder = GanModernPacketDecoder.gen4();
    final receivedAt = DateTime.utc(2026);
    final state = Uint8List(20)
      ..[0] = 0xed
      ..[1] = 1
      ..[2] = 20;
    _setSolvedCubies(state, 32, 53, 69, 113);
    decoder.decode(state, receivedAt, hostTimestamp: Duration.zero);

    state[2] = 22;
    final pending = decoder.decode(
      state,
      receivedAt,
      hostTimestamp: const Duration(seconds: 1),
    );
    expect(pending.events, isEmpty);
    expect(decoder.hasPendingRecovery, isTrue);

    final expired = decoder.expirePendingRecovery(
      receivedAt.add(const Duration(minutes: 2)),
      const Duration(minutes: 2, seconds: 1),
    );
    expect(expired.events, hasLength(2));
    expect(
      (expired.events.first as SmartCubeDataGapEvent).reason,
      SmartCubeDataGapReason.recoveryTimeout,
    );
    expect(expired.events.last, isA<SmartCubeStateEvent>());
    expect(decoder.hasPendingRecovery, isFalse);
    expect(
      decoder.expirePendingRecovery(receivedAt, Duration.zero).events,
      isEmpty,
    );
  });

  test('Gen4 decodes gyro packets and hardware capability', () {
    final decoder = GanModernPacketDecoder.gen4();
    final gyro = Uint8List(20)..[0] = 0xec;
    _setBits(gyro, 16, 16, 0x7fff);
    _setBits(gyro, 32, 16, 0x3fff);
    _setBits(gyro, 48, 16, 0);
    _setBits(gyro, 64, 16, 0);
    _setBits(gyro, 80, 4, 0x2);
    _setBits(gyro, 84, 4, 0x9);
    final orientation =
        decoder
                .decode(
                  gyro,
                  DateTime.utc(2026),
                  hostTimestamp: const Duration(milliseconds: 25),
                )
                .events
                .single
            as SmartCubeOrientationEvent;

    final hardware = Uint8List(20)
      ..[0] = 0xfc
      ..[1] = 9
      ..setRange(3, 11, 'GAN12uiM'.codeUnits);
    final capabilities =
        decoder
                .decode(
                  hardware,
                  DateTime.utc(2026),
                  hostTimestamp: Duration.zero,
                )
                .events
                .single
            as SmartCubeCapabilitiesEvent;

    expect(orientation.orientation.w, 1);
    expect(orientation.orientation.x, closeTo(0.5, 0.0001));
    expect(orientation.angularVelocity?.x, 2);
    expect(orientation.angularVelocity?.y, -1);
    expect(orientation.hostTimestamp, const Duration(milliseconds: 25));
    expect(capabilities.capabilities.gyroscope, isTrue);
  });

  test('Gen3 does not invent orientation or gyro capability', () {
    final decoder = GanModernPacketDecoder.gen3();
    final gyroLikePacket = Uint8List(16)
      ..[0] = 0x55
      ..[1] = 0xec;
    final hardware = Uint8List(16)
      ..[0] = 0x55
      ..[1] = 0x07
      ..[2] = 1;

    expect(
      decoder
          .decode(
            gyroLikePacket,
            DateTime.utc(2026),
            hostTimestamp: Duration.zero,
          )
          .events,
      isEmpty,
    );
    final capabilities =
        decoder
                .decode(
                  hardware,
                  DateTime.utc(2026),
                  hostTimestamp: Duration.zero,
                )
                .events
                .single
            as SmartCubeCapabilitiesEvent;
    expect(capabilities.capabilities.gyroscope, isFalse);
  });
}

Uint8List _gen4Move(int serial) => Uint8List(20)
  ..[0] = 1
  ..[1] = 8
  ..[6] = serial & 0xff
  ..[7] = serial >> 8
  ..[8] = 1;

Uint8List _gen4State(int serial) {
  final state = Uint8List(20)
    ..[0] = 0xed
    ..[1] = 1
    ..[2] = serial & 0xff
    ..[3] = serial >> 8;
  _setSolvedCubies(state, 32, 53, 69, 113);
  return state;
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
