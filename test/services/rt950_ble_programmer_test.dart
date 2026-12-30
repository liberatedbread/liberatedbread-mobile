// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0

import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/models/ble_discovered_service.dart';
import 'package:liberated_bread_mobile/models/radio_channel.dart';
import 'package:liberated_bread_mobile/models/radio_profile.dart';
import 'package:liberated_bread_mobile/models/radio_target.dart';
import 'package:liberated_bread_mobile/services/baofeng_ble_programmer.dart';
import 'package:liberated_bread_mobile/services/radio_codec.dart';
import 'package:liberated_bread_mobile/services/radio_programmer.dart';
import 'package:liberated_bread_mobile/services/real_ble_service.dart';
import 'package:liberated_bread_mobile/src/rust/api/radio_api.dart' as rust;

import '../fakes/emulated_ble.dart';
import '../fakes/emulated_radio.dart';
import '../helpers/host_rust_lib.dart';

const _deviceId = 'AA:BB:CC:DD:EE:95';
const _fast = BleTiming(
  step: Duration(milliseconds: 300),
  settle: Duration.zero,
);

void main() {
  late EmulatedBleAdapter ble;
  late RealBleService service;
  late BaofengBleProgrammer programmer;
  late bool rustReady;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    ble = EmulatedBleAdapter.install();
    rustReady = await initHostRustLib();
  });

  setUp(() async {
    await ble.reset();
    service = RealBleService();
    programmer = BaofengBleProgrammer(service, timing: _fast);
  });

  Future<EmulatedRadio> radio({
    String modelId = 'rt-950-pro',
    String? dataCharacteristicUuid,
  }) async {
    final emulated = await EmulatedRadio.create(
      id: _deviceId,
      modelId: modelId,
      dataCharacteristicUuid: dataCharacteristicUuid,
    );
    ble.add(emulated.peripheral);
    return emulated;
  }

  Future<RadioCodeplug> read(RadioProfile profile) =>
      programmer.readWhole(deviceId: _deviceId, profile: profile);

  test('the catalogue offers the Pro over the radio handoff', () {
    expect(programmer.supports(rt950ProProfile), isTrue);
    expect(rt950ProProfile.programmingTransport, RadioTransport.ble);
    expect(programmer.supports(uv5rProfile), isFalse);
  });

  test('the Pro identifies without reading a block and disconnects', () async {
    if (!rustReady) return markTestSkipped('host Rust library unavailable');
    final emulated = await radio();

    final identity = await programmer.identify(
      deviceId: _deviceId,
      profile: rt950ProProfile,
    );

    expect(identity.reported, 'RT-950');
    expect(emulated.commands, hasLength(5));
    expect(String.fromCharCodes(emulated.commands[0]), 'PROGRAMBT9000U');
    expect(emulated.commands[1], [0x46]);
    expect(emulated.commands[2], [0x4D]);
    expect(emulated.commands[3], hasLength(25));
    expect(emulated.commands[4], [0x45]);
    expect(emulated.commands.any((c) => c.isNotEmpty && c[0] == 0x52), isFalse);
    expect(emulated.peripheral.isConnected, isFalse);
  });

  test('a plain RT-950 is refused before a memory read', () async {
    if (!rustReady) return markTestSkipped('host Rust library unavailable');
    final emulated = await radio()
      ..corruptHandshakeAt = 1;

    await expectLater(
      programmer.identify(deviceId: _deviceId, profile: rt950ProProfile),
      throwsA(isA<RadioProtocolException>()),
    );
    expect(emulated.commands.any((c) => c.isNotEmpty && c[0] == 0x52), isFalse);
  });

  test('an unexpected Pro fingerprint stops before a memory read', () async {
    if (!rustReady) return markTestSkipped('host Rust library unavailable');
    final emulated = await radio()
      ..corruptHandshakeAt = 0;

    await expectLater(
      programmer.identify(deviceId: _deviceId, profile: rt950ProProfile),
      throwsA(isA<RadioProtocolException>()),
    );
    expect(emulated.commands.any((c) => c.isNotEmpty && c[0] == 0x52), isFalse);
    expect(emulated.peripheral.isConnected, isFalse);
  });

  test(
    'the Pro reads every mapped block, including APRS, in 0x80 chunks',
    () async {
      if (!rustReady) return markTestSkipped('host Rust library unavailable');
      final emulated = await radio()
        ..notificationChunk = 7;

      final image = await read(rt950ProProfile);

      expect(image.length, 0x8A80);
      expect(image.image, emulated.image);
      final reads = emulated.commands
          .where((c) => c.isNotEmpty && (c[0] == 0x52 || c[0] == 0x54))
          .toList();
      expect(reads, isNotEmpty);
      for (final command in reads) {
        expect(command[3], 0x80);
      }
      expect(reads.any((c) => c[0] == 0x54 && c[1] == 0 && c[2] == 0), isTrue);
      expect(emulated.peripheral.isConnected, isFalse);
    },
  );

  for (final (label, uuid) in [
    ('preferred FF32', radtelPreferredDataCharacteristic),
    ('alternate FFE2', radtelAlternateDataCharacteristic),
  ]) {
    test('the $label data channel completes a session', () async {
      if (!rustReady) return markTestSkipped('host Rust library unavailable');
      final emulated = await radio(dataCharacteristicUuid: uuid);

      final identity = await programmer.identify(
        deviceId: _deviceId,
        profile: rt950ProProfile,
      );

      expect(identity.reported, 'RT-950');
      expect(emulated.dataCharacteristicUuid, uuid);
      expect(emulated.peripheral.isConnected, isFalse);
    });
  }

  test('channel selection prefers FF32, then FFE1, then FFE2', () {
    BleDiscoveredService services(List<String> uuids) => BleDiscoveredService(
      uuid: baofengUartService,
      characteristics: [
        for (final uuid in uuids)
          BleDiscoveredCharacteristic(
            uuid: uuid,
            canRead: false,
            canWrite: false,
            canWriteWithoutResponse: true,
            canNotify: true,
          ),
      ],
    );
    expect(
      selectRadioDataCharacteristic([
        services([
          radtelAlternateDataCharacteristic,
          baofengUartCharacteristic,
          radtelPreferredDataCharacteristic,
        ]),
      ], rt950ProProfile),
      radtelPreferredDataCharacteristic,
    );
    expect(
      selectRadioDataCharacteristic([
        services([
          radtelAlternateDataCharacteristic,
          baofengUartCharacteristic,
        ]),
      ], rt950ProProfile),
      baofengUartCharacteristic,
    );
    expect(
      selectRadioDataCharacteristic([
        services([radtelAlternateDataCharacteristic]),
      ], rt950ProProfile),
      radtelAlternateDataCharacteristic,
    );
    expect(
      () => selectRadioDataCharacteristic([services([])], rt950ProProfile),
      throwsA(isA<RadioProtocolException>()),
    );
  });

  test(
    'a channel write preserves settings and excludes reserved ranges',
    () async {
      if (!rustReady) return markTestSkipped('host Rust library unavailable');
      final emulated = await radio();
      final backup = await read(rt950ProProfile);

      await programmer
          .writeChannels(
            deviceId: _deviceId,
            profile: rt950ProProfile,
            base: backup,
            channels: const [
              RadioChannel(
                name: 'W1AW',
                rxFreqHz: 146940000,
                txFreqHz: 146340000,
                txTone: ToneSetting.ctcss(1000),
              ),
            ],
          )
          .drain<void>();

      final modified = Uint8List.fromList(backup.image)
        ..setRange(0, 32, await emulated.plaintextWrittenAt(0, 32));
      final channels = await rust.radioDecodeChannels(
        image: modified,
        modelId: 'rt-950-pro',
      );
      final channel = channels.singleWhere(
        (c) => c.slot == 1 && c.name == 'W1AW',
      );
      expect(channel.rxFreqHz, 146940000);
      expect(channel.txTone.ctcssTenthHz, 1000);
      expect(modified.sublist(32), backup.image.sublist(32));
      // The APRS block is as read: a channel write leaves it out.
      expect(
        emulated.commands.any((c) => c.isNotEmpty && c[0] == 0x58),
        isFalse,
      );
      expect(
        emulated.written.keys.where(
          (addr) =>
              (addr >= 0x7800 && addr < 0x8000) ||
              (addr >= 0x9080 && addr < 0x9100) ||
              (addr >= 0xE000 && addr != 0xFFFF),
        ),
        isEmpty,
      );
      expect(emulated.malformedWrites, isEmpty);
      expect(emulated.peripheral.isConnected, isFalse);
    },
  );

  test('restore puts back the complete backup', () async {
    const profile = rt950ProProfile;
    if (!rustReady) return markTestSkipped('host Rust library unavailable');
    final emulated = await radio(modelId: profile.id);
    final backup = await read(profile);

    await programmer
        .restoreCodeplug(
          deviceId: _deviceId,
          profile: profile,
          codeplug: backup,
        )
        .drain<void>();

    // Each address against where the READ took it from: the write plan's own
    // offsets would agree with themselves even if they were wrong.
    final readFrom = {
      for (final block in await rust.radioReadPlan(modelId: profile.id))
        block.addr: block.imageOffset,
    };
    final written = await rust.radioWritePlan(modelId: profile.id);
    expect(written, isNotEmpty);
    for (final block in written) {
      final from = readFrom[block.addr]!;
      expect(
        await emulated.plaintextWrittenAt(block.addr, block.len),
        backup.image.sublist(from, from + block.len),
        reason: '0x${block.addr.toRadixString(16)}',
      );
    }
    expect(emulated.malformedWrites, isEmpty);
    expect(emulated.peripheral.isConnected, isFalse);
  });

  test('a restore waits 0.6 s after the APRS block, as CHIRP does', () async {
    // It waited the 50 ms of every other settings block.
    if (!rustReady) return markTestSkipped('host Rust library unavailable');
    final emulated = await radio();
    final backup = await read(rt950ProProfile);
    final before = emulated.commands.length;

    await programmer
        .restoreCodeplug(
          deviceId: _deviceId,
          profile: rt950ProProfile,
          codeplug: backup,
        )
        .drain<void>();

    final aprs = emulated.commands.indexWhere(
      (c) => c.isNotEmpty && c[0] == 0x58,
      before,
    );
    expect(aprs, greaterThan(before), reason: 'a restore writes APRS');
    expect(aprs + 1, lessThan(emulated.commands.length));
    final gap = emulated.commandTimes[aprs + 1].difference(
      emulated.commandTimes[aprs],
    );
    expect(gap, greaterThanOrEqualTo(rt950AprsSettle));
  });

  test('a write sends the APRS block when it differs from the base', () async {
    if (!rustReady) return markTestSkipped('host Rust library unavailable');
    final emulated = await radio();
    final backup = await read(rt950ProProfile);
    final aprs = (await rust.radioWritePlan(
      modelId: rt950ProProfile.id,
    )).singleWhere((b) => b.addr == rt950AprsAddr);
    programmer = BaofengBleProgrammer(
      service,
      timing: _fast,
      encoder: _AprsEditingEncoder(aprs.imageOffset),
    );

    await programmer
        .writeChannels(
          deviceId: _deviceId,
          profile: rt950ProProfile,
          base: backup,
          channels: const [
            RadioChannel(name: 'X', rxFreqHz: 146520000, txFreqHz: 146520000),
          ],
        )
        .drain<void>();

    expect(emulated.commands.any((c) => c.isNotEmpty && c[0] == 0x58), isTrue);
  });
}

/// An encoder that also changes the APRS block, which the real one never
/// does.
class _AprsEditingEncoder extends CodeplugEncoder {
  final int offset;
  const _AprsEditingEncoder(this.offset);

  @override
  Future<Uint8List> encode(
    RadioCodeplug base,
    RadioProfile profile,
    List<RadioChannel> channels,
  ) async {
    final image = await super.encode(base, profile, channels);
    return image..[offset] ^= 0x01;
  }
}
