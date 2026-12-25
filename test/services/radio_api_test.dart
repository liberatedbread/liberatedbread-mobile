// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// The radio protocol across the FFI boundary.
//
// The codec's own properties are proved in Rust, where they belong. What this
// suite is for is the boundary itself: that the generated bindings carry the
// same bytes back that went in, and that Dart sees the same model table Rust
// has -- which is the thing that goes wrong silently after a codegen run.
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/models/radio_profile.dart';
import 'package:liberated_bread_mobile/services/radio_programmer.dart';
import 'package:liberated_bread_mobile/src/rust/api/radio_api.dart';

import '../helpers/host_rust_lib.dart';
import '../helpers/uv5r_image.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late final bool rustReady;

  setUpAll(() async {
    rustReady = await initHostRustLib();
  });

  ToneDto noTone() => const ToneDto(
    mode: 'none',
    ctcssTenthHz: 0,
    dcsCode: 0,
    dcsInverted: false,
  );

  RadioChannelDto channel(String name) => RadioChannelDto(
    slot: 1,
    name: name,
    rxFreqHz: 146940000,
    txFreqHz: 146340000,
    rxOnly: false,
    txTone: const ToneDto(
      mode: 'ctcss',
      ctcssTenthHz: 1000,
      dcsCode: 0,
      dcsInverted: false,
    ),
    rxTone: noTone(),
    narrow: false,
    power: 'high',
    skip: false,
  );

  test('every Rust model has a Dart profile, and they agree', () async {
    if (!rustReady) return markTestSkipped('host Rust library unavailable');

    // Two tables describing one radio is exactly the arrangement that drifts.
    // A capacity that disagrees would cap a plan short or overrun the
    // codeplug, and neither shows up until a write. Both families are in
    // the one table.
    final models = await radioModels();
    expect([
      for (final m in models) m.id,
    ], containsAll(['uv-5r-mini', 'uv5r', 'uv-82hp']));
    expect(models.firstWhere((m) => m.id == 'uv-5r-mini').imageLen, 0x8240);
    // CHIRP's UV-32 has the UV-17Pro's 1000 slots; it carried the Mini's 999
    // on both sides, so the agreement check below could not see it.
    expect(models.firstWhere((m) => m.id == 'uv-32').channelCount, 1000);
    for (final model in models) {
      final profile = radioProfileById(model.id);
      expect(profile, isNotNull, reason: 'no Dart profile for ${model.id}');
      expect(profile!.channelCapacity, model.channelCount, reason: model.id);
      expect(profile.nameLength, model.nameLen, reason: model.id);
      // The editor offers the profile's levels; the codec writes a level
      // the model lacks as low. Disagreeing, a Medium picked in the editor
      // would quietly go out Low, or a real Medium would not be offered.
      expect(
        {for (final level in profile.powerLevels) level.wireName},
        model.powerLevels.toSet(),
        reason: model.id,
      );
    }
  });

  test('a UV-82HP is told from a UV-5R by its firmware string', () async {
    if (!rustReady) return markTestSkipped('host Rust library unavailable');
    // Both answer the UV-82's ident; CHIRP's basetype match on the firmware
    // is what names the HP. Fails without the check.
    await uv5RCheckFirmware(modelId: 'uv-82hp', firmware: 'N82-3');
    await uv5RCheckFirmware(modelId: 'uv5r', firmware: 'N82-2');
    await expectLater(
      uv5RCheckFirmware(modelId: 'uv5r', firmware: 'N823'),
      throwsA(anything),
    );
    await expectLater(
      uv5RCheckFirmware(modelId: 'uv-82hp', firmware: 'BFB297'),
      throwsA(anything),
    );
    expect(await uv5RIdentMagics(modelId: 'uv-82hp'), [
      (await uv5RIdentMagics(modelId: 'uv5r'))[2],
    ]);
  });

  test('the read plan covers the whole image exactly once', () async {
    if (!rustReady) return markTestSkipped('host Rust library unavailable');

    final plan = await radioReadPlan(modelId: 'uv-5r-mini');
    expect(plan, isNotEmpty);

    var total = 0;
    for (final block in plan) {
      expect(
        block.imageOffset,
        total,
        reason: 'blocks must tile the image with no gap or overlap',
      );
      total += block.len;
    }
    expect(total, 0x8240);
  });

  // A copy with its settings erased is refused, and RadioCodeplug knows
  // where those start. The codec is what decides it.
  test('settings start where RadioCodeplug looks for them', () async {
    if (!rustReady) return markTestSkipped('host Rust library unavailable');
    var checked = 0;
    for (final profile in radioProfiles.where((p) => p.isProgrammable)) {
      final plan = profile.programmingFamily == ProgrammingFamily.serialUv5r
          ? await uv5RReadPlan(dropsByte: false)
          : await radioReadPlan(modelId: profile.id);
      final length = plan.last.imageOffset + plan.last.len;
      // The channels are one stretch of the radio's memory, from its start.
      var settings = 0;
      if (profile.programmingFamily == ProgrammingFamily.serialUv5r) {
        for (var i = 1; settings == 0; i++) {
          if (plan[i].addr != plan[i - 1].addr + plan[i - 1].len) {
            settings = plan[i].imageOffset;
          }
        }
      } else if (profile.programmingFamily == ProgrammingFamily.bleRt950) {
        settings = 0x8000;
      } else {
        settings = RadioCodeplug.settingsStart;
      }
      bool hasNoSettings({required int but}) => RadioCodeplug(
        modelId: profile.id,
        image: Uint8List(length)
          ..fillRange(0, length, 0xFF)
          ..[but] = 0x01,
        readAt: DateTime.utc(2026, 9),
      ).hasNoSettings;
      final boundary =
          '${profile.id}: $settings / ${RadioCodeplug.settingsStartFor(profile.id)}';
      expect(hasNoSettings(but: settings - 1), isTrue, reason: boundary);
      expect(hasNoSettings(but: settings), isFalse, reason: boundary);
      expect(hasNoSettings(but: length - 1), isFalse, reason: profile.id);
      checked++;
    }
    expect(checked, greaterThanOrEqualTo(7));
  });

  test('the Bluetooth write plan takes bigger blocks than a read', () async {
    if (!rustReady) return markTestSkipped('host Rust library unavailable');

    final read = await radioReadPlan(modelId: 'uv-5r-mini');
    final write = await radioWritePlan(modelId: 'uv-5r-mini');

    expect(write.first.len, 0x80);
    expect(write.length, lessThan(read.length));
    // Both still describe the same image.
    expect(
      write.fold<int>(0, (sum, b) => sum + b.len),
      read.fold<int>(0, (sum, b) => sum + b.len),
    );
  });

  test('a UV-32 has no Bluetooth write plan until a capture', () async {
    if (!rustReady) return markTestSkipped('host Rust library unavailable');
    // It was sent the Minis' padded 0x80 frames, writing 0xFF over memory
    // past each region (0xA2C0-0xA2FF, 0xD040-0xD07F) that nobody reads or
    // backs up. Refused before anything is sent; reads still work.
    await expectLater(
      radioWritePlan(modelId: 'uv-32'),
      throwsA(predicate((e) => '$e'.contains('Nothing was written'))),
    );
    expect(await radioReadPlan(modelId: 'uv-32'), isNotEmpty);
  });

  test('an unknown model is an error, not an empty plan', () async {
    if (!rustReady) return markTestSkipped('host Rust library unavailable');
    expect(() => radioReadPlan(modelId: 'nokia-3310'), throwsA(anything));
  });

  test('a read reply round-trips through the parser', () async {
    if (!rustReady) return markTestSkipped('host Rust library unavailable');

    // Build a reply the way a radio would: the echoed header, then the
    // payload with the substitution applied. There is no encode entry point,
    // so the substitution is exercised by writing a block and reading the
    // scrambled bytes back out of the frame.
    final payload = List<int>.generate(0x40, (i) => (i * 7 + 3) & 0xFF);
    final writeFrame = await radioWriteCommand(addr: 0x1234, data: payload);
    // The Bluetooth write frame is padded to 0x80; the block is its first
    // 0x40 bytes.
    final scrambled = writeFrame.sublist(4, 4 + 0x40);

    final reply = <int>[0x52, 0x12, 0x34, 0x40, ...scrambled];
    final parsed = await radioParseReadReply(
      reply: reply,
      addr: 0x1234,
      len: 0x40,
    );
    expect(parsed, payload);
  });

  test('a Bluetooth write frame is always 0x80, padded with 0xFF', () async {
    if (!rustReady) return markTestSkipped('host Rust library unavailable');

    // The Mini's regions end in 0x40-byte blocks, and a write frame saying
    // 0x40 is never acked over the radio's Bluetooth (CHIRP issue 12251).
    final frame = await radioWriteCommand(
      addr: 0x9000,
      data: List<int>.filled(0x40, 0x11),
    );
    expect(frame.sublist(0, 4), [0x57, 0x90, 0x00, 0x80]);
    expect(frame, hasLength(0x84));
    expect(frame.sublist(0x44), everyElement(0xFF));
    expect(
      () => radioWriteCommand(addr: 0, data: List<int>.filled(0x81, 0)),
      throwsA(anything),
    );
  });

  test('a reply for the wrong address is refused', () async {
    if (!rustReady) return markTestSkipped('host Rust library unavailable');

    final reply = <int>[0x52, 0x12, 0x34, 0x40, ...List.filled(0x40, 0)];
    expect(
      () => radioParseReadReply(reply: reply, addr: 0x9000, len: 0x40),
      throwsA(anything),
    );
  });

  test('the expected reply length includes the header', () async {
    if (!rustReady) return markTestSkipped('host Rust library unavailable');
    expect(await radioReadReplyLen(len: 0x40), 0x44);
  });

  test('acks are recognised', () async {
    if (!rustReady) return markTestSkipped('host Rust library unavailable');
    expect(await radioIsAck(reply: [0x06]), isTrue);
    expect(await radioIsAck(reply: [0x15]), isFalse);
    expect(await radioIsAck(reply: []), isFalse);
  });

  test(
    'the handshake is three steps with the model\'s reply lengths',
    () async {
      if (!rustReady) return markTestSkipped('host Rust library unavailable');

      // CHIRP: M answers 15 bytes on the UV17Pro branch and 7 on the
      // UV17ProGPS branch the UV-32 inherits. One table for all of them left
      // a UV-32 waiting out the step timeout for bytes that never came.
      for (final (id, mLen) in [
        ('uv-5r-mini', 15),
        ('uv-5g-mini', 15),
        ('uv-17r-plus', 15),
        ('uv-32', 7),
      ]) {
        final steps = await radioHandshakeSteps(modelId: id);
        expect(steps, hasLength(3), reason: id);
        expect(steps[0].expectedReplyLen, 16, reason: id);
        expect(steps[1].expectedReplyLen, mLen, reason: id);
        expect(steps[2].expectedReplyLen, 1, reason: id);
        expect(steps[2].request.length, 25, reason: id);
      }
      expect(
        () => radioHandshakeSteps(modelId: 'nokia-3310'),
        throwsA(anything),
      );
    },
  );

  test('the UV-5G Mini tries the v0.05 magic before the v0.01 one', () async {
    if (!rustReady) return markTestSkipped('host Rust library unavailable');
    final magics = await radioIdentMagics(modelId: 'uv-5g-mini');
    expect(
      [for (final m in magics) String.fromCharCodes(m)],
      ['PROGRAMGMRS5RMIU', 'PROGRAMCOLORPROU'],
    );
  });

  test(
    'an image of the wrong size is caught before it is written back',
    () async {
      if (!rustReady) return markTestSkipped('host Rust library unavailable');

      expect(
        await radioImageIsComplete(imageLen: 0x8240, modelId: 'uv-5r-mini'),
        isTrue,
      );
      // A read cut short must never be written back: the radio would be left
      // holding half a codeplug.
      expect(
        await radioImageIsComplete(imageLen: 0x1000, modelId: 'uv-5r-mini'),
        isFalse,
      );
    },
  );

  test('a short image is refused rather than read past', () async {
    if (!rustReady) return markTestSkipped('host Rust library unavailable');
    expect(
      () => radioDecodeChannels(image: [1, 2, 3], modelId: 'uv-5r-mini'),
      throwsA(anything),
    );
  });

  group('the UV-5R family', () {
    test('a write sends only the blocks that changed', () async {
      if (!rustReady) return markTestSkipped('host Rust library unavailable');
      final base = await blankUv5rImage();
      final updated = await uv5REncodeChannels(
        image: base,
        channels: [channel('W1AW')],
        modelId: 'uv5r',
      );
      final blocks = await uv5RChangedBlocks(
        base: base,
        updated: updated,
        modelId: 'uv5r',
      );
      expect([for (final b in blocks) b.addr], [0x0000, 0x1000]);
    });

    test('band limits cross with their layout', () async {
      if (!rustReady) return markTestSkipped('host Rust library unavailable');
      final applied = await uv5RApplyBandLimits(
        image: await blankUv5rImage(firmware: 'BFB290'),
        limits: const BandLimitsDto(
          vhf: BandLimitDto(txEnabled: true, lowerMhz: 136, upperMhz: 174),
          uhf: BandLimitDto(txEnabled: false, lowerMhz: 400, upperMhz: 520),
          layout: '',
        ),
        modelId: 'uv5r',
      );
      final limits = await uv5RReadBandLimits(image: applied, modelId: 'uv5r');
      expect(limits.layout, 'old');
      expect(limits.vhf.lowerMhz, 136);
      expect(limits.uhf.txEnabled, isFalse);
    });

    test('limits are carried from one image to another', () async {
      if (!rustReady) return markTestSkipped('host Rust library unavailable');
      Future<Uint8List> holding(int upperMhz) async => uv5RApplyBandLimits(
        image: await blankUv5rImage(),
        limits: BandLimitsDto(
          vhf: BandLimitDto(txEnabled: true, lowerMhz: 136, upperMhz: upperMhz),
          uhf: const BandLimitDto(
            txEnabled: true,
            lowerMhz: 400,
            upperMhz: 520,
          ),
          layout: '',
        ),
        modelId: 'uv5r',
      );
      final from = await holding(199);
      expect(
        await uv5RCopyBandLimits(
          image: await holding(174),
          from: from,
          modelId: 'uv5r',
        ),
        from,
      );
      await expectLater(
        uv5RCopyBandLimits(
          image: await blankUv5rImage(firmware: 'BFB290'),
          from: from,
          modelId: 'uv5r',
        ),
        throwsA(anything),
      );
    });

    test('a radio this family does not cover is refused', () async {
      if (!rustReady) return markTestSkipped('host Rust library unavailable');
      await expectLater(uv5RIdentMagics(modelId: 'uv-5g'), throwsA(anything));
    });
  });
}
