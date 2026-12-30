// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// Exercises the real flutter_rust_bridge path through [RealSpecCodec] against
// the bundled example spec. Requires the host-target Rust library (cargo build
// + LD_LIBRARY_PATH, same as CI); the group is skipped if it isn't loaded.
import 'dart:async';
import 'dart:convert' show base64, jsonEncode, utf8;
import 'dart:typed_data' show Uint16List;

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/core/constants.dart';
import 'package:liberated_bread_mobile/services/json_fields.dart';
import 'package:liberated_bread_mobile/services/real_spec_codec.dart';
import 'package:liberated_bread_mobile/services/spec_codec.dart';
import 'package:liberated_bread_mobile/services/ws_control_service.dart';

import '../fakes/scripted_ws_socket.dart';

import '../helpers/host_rust_lib.dart';

const _cmdChar = '0000fff1-0000-1000-8000-00805f9b34fb';
const _statusChar = '0000fff2-0000-1000-8000-00805f9b34fb';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final codec = RealSpecCodec();
  late final String yaml;

  setUpAll(() async {
    await initHostRustLib();
    yaml = await rootBundle.loadString(
      'vendor/protocol-specs/device-specs/examples/example-bulb.yaml',
    );
  });

  test('the real Samsung surface fills its connect path end to end', () async {
    if (skipUnlessRust()) return;
    // The whole point of this test is the REAL spec: its path spells
    // {client_name} and {token} while credential_name says samsung_token,
    // and only the vendored bytes can prove the fill rule covers that.
    final samsungYaml = await rootBundle.loadString(
      'vendor/protocol-specs/device-specs/devices/samsung-tizen-tv.yaml',
    );
    final surface = await codec.websocketSurface(samsungYaml);
    expect(surface, isNotNull, reason: 'samsung declares a websocket surface');

    final tv = ScriptedWsSocket();
    final urls = <String>[];
    final session = WsSession(
      codec: codec,
      specYaml: samsungYaml,
      host: '10.0.0.9',
      surface: surface!,
      connect: (url, headers) async {
        urls.add(url);
        scheduleMicrotask(
          () => tv.send(
            jsonEncode({
              'event': 'ms.channel.connect',
              'data': {'token': 'issued-by-tv'},
            }),
          ),
        );
        return tv;
      },
    );
    addTearDown(session.dispose);
    await session.open();

    final url = urls.single;
    // Nothing brace-shaped survives to the wire.
    expect(url, isNot(contains('{')));
    expect(url, isNot(contains('}')));
    // The client name rides as standard base64 of the UTF-8 display name —
    // the encoding the spec's own protocol_details records — and the empty
    // token pair is dropped on a first pairing rather than sent as `token=`.
    expect(
      url,
      contains('name=${base64.encode(utf8.encode(AppConstants.appName))}'),
    );
    expect(url, isNot(contains('token')));
    expect(session.credential, 'issued-by-tv');
  });

  test('loadDeviceSpec parses the bundled bulb spec', () async {
    if (skipUnlessRust()) return;
    final spec = await codec.loadDeviceSpec(yaml);
    expect(spec.deviceName, 'Example Smart Bulb');
    expect(spec.localNamePrefixes, const ['ACME_']);

    final control = spec.services.firstWhere(
      (s) => s.name == 'Control Service',
    );
    final command = control.characteristics.first;
    // Exact list, in order: the spec's declaration order has to survive the
    // YAML parse and the FFI round-trip, because it is the order the device
    // screen renders the controls in.
    expect(command.commands.map((c) => c.name).toList(), <String>[
      'power_on',
      'power_off',
      'set_brightness',
      'set_color',
    ]);
    expect(
      command.commands
          .firstWhere((c) => c.name == 'set_color')
          .parameters
          .map((p) => p.name)
          .toList(),
      <String>['red', 'green', 'blue'],
    );
    expect(
      command.commands.firstWhere((c) => c.name == 'power_on').isFixed,
      isTrue,
    );
    final setBrightness = command.commands.firstWhere(
      (c) => c.name == 'set_brightness',
    );
    expect(setBrightness.isFixed, isFalse);
    expect(setBrightness.parameters.single.name, 'brightness');
  });

  test('encodeCommand produces the spec-defined bytes', () async {
    if (skipUnlessRust()) return;
    final powerOn = await codec.encodeCommand(
      specYaml: yaml,
      charUuid: _cmdChar,
      commandName: 'power_on',
      params: const {},
    );
    expect(powerOn, [1, 1]);

    final setBrightness = await codec.encodeCommand(
      specYaml: yaml,
      charUuid: _cmdChar,
      commandName: 'set_brightness',
      params: const {'brightness': 50.0},
    );
    expect(setBrightness, [2, 50]);
  });

  test('decodeValue names the status fields', () async {
    if (skipUnlessRust()) return;
    final decoded = await codec.decodeValue(
      specYaml: yaml,
      charUuid: _statusChar,
      bytes: const [1, 80, 255, 180, 50],
    );
    // Ordered, not just present: decoded fields come back in the spec's
    // `format` order, which is what the UI lists them in.
    expect(decoded.map((d) => d.name).toList(), <String>[
      'power_state',
      'brightness',
      'red',
      'green',
      'blue',
    ]);
    final byName = {for (final d in decoded) d.name: d};
    expect(byName['brightness']!.uintValue, 80);
  });

  test('matchDeviceToSpec matches by name prefix', () async {
    if (skipUnlessRust()) return;
    final spec = await codec.loadDeviceSpec(yaml);
    final matches = await codec.matchDeviceToSpec(
      specs: [spec],
      deviceName: 'ACME_Living_Room',
      advertisedServiceUuids: const [],
    );
    expect(matches, isNotEmpty);
    expect(matches.first.matchedByNamePrefix, isTrue);
  });

  // ── the pass-throughs that nothing was calling ────────────────────────────
  //
  // Four of RealSpecCodec's methods had never been executed — 8 of its 19 lines
  // — because every widget test drives FakeSpecCodec instead, and the widgets
  // are where these are called from. Each is "a thin pass-through to the
  // generated FFI function", which is exactly the kind of code that looks too
  // boring to test and then transposes two arguments: `width`/`height` and
  // `frameIndex`/`maxPayloadPerWrite` are adjacent ints, and a swap compiles.
  //
  // These deliberately do NOT re-test the Rust behaviour — rust/tests and the
  // crate's own unit tests own that, and cargo llvm-cov now measures it. What
  // they pin is that the Dart side names its arguments correctly on the way in
  // and hands back what came out.

  test('matchNetworkDevice reaches the network matcher', () async {
    if (skipUnlessRust()) return;
    // Built by hand rather than read from a spec: the point is the argument
    // wiring, and an identity written here says exactly which field is
    // expected to do the matching.
    final identity = SpecIdentityDto(
      nameMatchers: const [],
      platformFallbackTypes: const [],
      txtMatchGroups: const [],
      deviceName: 'Philips Hue Bridge',
      manufacturer: 'Signify',
      localNamePrefixes: const [],
      localNames: const [],
      serviceUuids: const [],
      companyIds: Uint16List(0),
      macPrefixes: const [],
      mdnsServiceTypes: const ['_hue._tcp.local.'],
      ssdpSearchTargets: const [],
      lanProtocols: const [],
      defaultPort: 80,
    );
    const device = NetworkDeviceDto(
      txt: {},
      name: 'Philips Hue',
      hostname: 'Philips-hue.local',
      serviceTypes: ['_hue._tcp.local'],
      ssdpTargets: [],
      answeredLanProtocols: [],
      port: 443,
    );

    final matches = await codec.matchNetworkDevice(
      identities: [identity],
      device: device,
    );

    expect(
      matches,
      isNotEmpty,
      reason: 'the advertised mDNS service type is the identity it matches',
    );
    expect(
      matches.first.specIndex,
      0,
      reason: 'the index has to point back into the list that was passed in',
    );
    expect(matches.first.deviceName, 'Philips Hue Bridge');
  });

  test('identifyStandardProfiles names a well-known service', () async {
    if (skipUnlessRust()) return;
    final profiles = await codec.identifyStandardProfiles(const [
      '0000180f-0000-1000-8000-00805f9b34fb',
    ]);

    expect(profiles, hasLength(1));
    expect(profiles.single.uuid, '0000180f-0000-1000-8000-00805f9b34fb');
    expect(profiles.single.name, contains('Battery'));
  });

  test('a Kasa bulb reads on and brightness by role, held or not', () async {
    if (skipUnlessRust()) return;
    // A light declares roles, not a `value`, so readNetworkEntity is null
    // for it and the role read is the light card's only live state. Asked
    // by YAML first, then through the held parse the poll uses.
    final kasa = await rootBundle.loadString(
      'vendor/protocol-specs/device-specs/devices/tplink-kasa-smart-plug.yaml',
    );
    const returned = {
      'light_state.on_off': '1',
      'light_state.brightness': '60',
    };
    final fresh = RealSpecCodec();
    expect(
      await fresh.readNetworkEntity(
        specYaml: kasa,
        entityName: 'Bulb',
        returned: returned,
      ),
      isNull,
    );
    for (final held in [false, true]) {
      if (held) await fresh.prepareSpec(kasa);
      final roles = {
        for (final r in await fresh.readNetworkEntityRoles(
          specYaml: kasa,
          entityName: 'Bulb',
          returned: returned,
        ))
          r.role: r.reading,
      };
      expect(roles['is_on']?.isOn, isTrue, reason: 'held: $held');
      expect(roles['brightness']?.number, 60, reason: 'held: $held');
    }
  });

  test('a ratgdo door reads its state and position by role', () async {
    if (skipUnlessRust()) return;
    // The cover maps `state`, `position` and `current_operation`, and no
    // `value`: the role read is the cover card's only live state. The reply
    // is the spec's own GET /cover/Door example as jsonStateFields
    // flattens it.
    final ratgdo = await rootBundle.loadString(
      'vendor/protocol-specs/device-specs/devices/ratgdo.yaml',
    );
    final returned = jsonStateFields(
      '{"id":"cover/Door","state":"OPEN","current_operation":"IDLE",'
      '"position":0.25}',
    );
    final codec = RealSpecCodec();
    expect(
      await codec.readNetworkEntity(
        specYaml: ratgdo,
        entityName: 'Garage Door',
        returned: returned,
      ),
      isNull,
    );
    final roles = {
      for (final r in await codec.readNetworkEntityRoles(
        specYaml: ratgdo,
        entityName: 'Garage Door',
        returned: returned,
      ))
        r.role: r.reading,
    };
    expect(roles['state']?.raw, 'OPEN');
    // ESPHome's 0..1 fraction, the scale set_cover_position's bounds use.
    expect(roles['position']?.number, 0.25);
    expect(roles['current_operation']?.raw, 'IDLE');
  });

  test('a Denon receiver reads its power switch by role', () async {
    if (skipUnlessRust()) return;
    // `is_on: Power.value` with `on_value: "ON"`, and no `value`: the role
    // read is the switch card's only live state. The status document as
    // xmlStateFields flattens it.
    final denon = await rootBundle.loadString(
      'vendor/protocol-specs/device-specs/devices/denon-avr-s720w.yaml',
    );
    final codec = RealSpecCodec();
    for (final (power, on) in [('ON', true), ('STANDBY', false)]) {
      final returned = xmlStateFields(
        '<item><Power><value>$power</value></Power>'
        '<MasterVolume><value>-40.0</value></MasterVolume></item>',
      );
      expect(
        await codec.readNetworkEntity(
          specYaml: denon,
          entityName: 'Power',
          returned: returned,
        ),
        isNull,
        reason: power,
      );
      final roles = await codec.readNetworkEntityRoles(
        specYaml: denon,
        entityName: 'Power',
        returned: returned,
      );
      expect(
        roles.singleWhere((r) => r.role == 'is_on').reading.isOn,
        on,
        reason: power,
      );
    }
  });

  test('encodeEntityValue sends the value to the entity that owns it', () async {
    if (skipUnlessRust()) return;
    // Two direct-write setpoints whose raw byte IS the percentage, so a
    // mis-passed argument shows up as a wrong number rather than as a
    // plausible-looking blob. Written here, not vendored: whether a real spec
    // binds its heat level this way is the catalogue's to change.
    const channels = '''
device:
  name: Two Channel Heater
  manufacturer: Test
  manufacturer_status: active
  protocol: ble
services:
  - uuid: "0000aa00-0000-1000-8000-00805f9b34fb"
    name: Heat
    characteristics:
      - uuid: "0000aa01-0000-1000-8000-00805f9b34fb"
        name: Heat 1
        properties: [read, write]
        format:
          - {offset: 0, length: 1, name: heat_1, type: uint8, min: 0, max: 100, unit: "%"}
      - uuid: "0000aa02-0000-1000-8000-00805f9b34fb"
        name: Heat 2
        properties: [read, write]
        format:
          - {offset: 0, length: 1, name: heat_2, type: uint8, min: 0, max: 100, unit: "%"}
entities:
  - platform: number
    name: Heat Level 1
    unit: "%"
    min: 0
    max: 100
    step: 1
    command_characteristic: "0000aa01-0000-1000-8000-00805f9b34fb"
  - platform: number
    name: Heat Level 2
    unit: "%"
    min: 0
    max: 100
    step: 1
    command_characteristic: "0000aa02-0000-1000-8000-00805f9b34fb"
''';

    final write = await codec.encodeEntityValue(
      specYaml: channels,
      entityName: 'Heat Level 1',
      value: 60,
    );
    expect(write.bytes, orderedEquals(<int>[60]));

    // Channel 2 is a different characteristic, and sending channel 2's value to
    // channel 1 is the failure a swapped entity name would produce.
    final other = await codec.encodeEntityValue(
      specYaml: channels,
      entityName: 'Heat Level 2',
      value: 60,
    );
    expect(other.characteristicUuid, isNot(write.characteristicUuid));
  });

  test(
    'encodeImageFrame keeps width, height and the frame index apart',
    () async {
      if (skipUnlessRust()) return;
      final display = await rootBundle.loadString(
        'vendor/protocol-specs/device-specs/devices/smartdawn-smart-lights.yaml',
      );

      // Each of the four numeric arguments is checked by something it alone can
      // move. They are adjacent ints in the signature, and a transposition
      // compiles.
      //
      // A solid 40x34 canvas encodes as ONE TUTU chunk, so frame 0 is exactly
      // three logical packets: ui_end_sync + doodle_start (the session open)
      // and the pixel chunk. The frame index must come back advanced by all
      // three — advancing by one would make the next frame's serials collide
      // with this frame's and corrupt fragment reassembly on the device.
      final first = await codec.encodeImageFrame(
        specYaml: display,
        width: 40,
        height: 34,
        rgb: List<int>.filled(40 * 34 * 3, 0xAB),
        frameIndex: 0,
        maxPayloadPerWrite: 509,
      );

      expect(first.nextFrameIndex, 3, reason: 'frameIndex reached the encoder');
      expect(first.writes, hasLength(3));
      expect(first.serviceUuid, isNotEmpty);
      expect(
        first.writes.every((w) => w.bytes.length <= 509),
        isTrue,
        reason: 'no BLE write may exceed maxPayloadPerWrite',
      );

      // A later frame skips the session open, streams on the OTHER (bulk)
      // characteristic, and derives its fragment serial from frameIndex —
      // which is how that argument proves it arrived.
      final later = await codec.encodeImageFrame(
        specYaml: display,
        width: 40,
        height: 34,
        rgb: List<int>.filled(40 * 34 * 3, 0xAB),
        frameIndex: first.nextFrameIndex,
        maxPayloadPerWrite: 509,
      );
      expect(later.writes, hasLength(1));
      expect(later.writes.single.bytes[0], first.nextFrameIndex);
      expect(later.nextFrameIndex, first.nextFrameIndex + 1);
      expect(
        later.writes.single.characteristicUuid,
        isNot(first.writes.first.characteristicUuid),
        reason: 'pixels go to the bulk channel, not the command channel',
      );

      // maxPayloadPerWrite is enforced, not advisory: at the 20-byte BLE floor
      // this canvas's single chunk cannot fit one write, and the device does
      // not reassemble split chunks, so the encoder must refuse.
      await expectLater(
        codec.encodeImageFrame(
          specYaml: display,
          width: 40,
          height: 34,
          rgb: List<int>.filled(40 * 34 * 3, 0xAB),
          frameIndex: 5,
          maxPayloadPerWrite: 20,
        ),
        throwsA(anything),
      );

      // And width/height: the encoder rejects a pixel buffer that is not
      // width x height x 3, so a swapped or dropped dimension cannot pass
      // unnoticed.
      await expectLater(
        codec.encodeImageFrame(
          specYaml: display,
          width: 40,
          height: 34,
          rgb: List<int>.filled(40 * 33 * 3, 0xAB),
          frameIndex: 0,
          maxPayloadPerWrite: 20,
        ),
        throwsA(anything),
      );
    },
  );

  test('what was chosen for a picture reaches the encoder', () async {
    if (skipUnlessRust()) return;
    final badge = await rootBundle.loadString(
      'vendor/protocol-specs/device-specs/devices/'
      'bluetooth-led-name-badge.yaml',
    );
    final spec = await codec.loadDeviceSpec(badge);
    final options = spec.imageUpload!.uploadOptions;
    expect(options, isNotEmpty);
    Future<List<int>> encode(Map<String, int> chosen) async {
      final plan = await codec.encodeImageFrame(
        specYaml: badge,
        width: 16,
        height: 11,
        rgb: List<int>.filled(16 * 11 * 3, 0xFF),
        frameIndex: 0,
        maxPayloadPerWrite: 509,
        options: chosen,
      );
      return [for (final write in plan.writes) ...write.bytes];
    }

    final plain = await encode(const {});
    expect(
      await encode({for (final o in options) o.name: o.defaultValue}),
      plain,
    );
    for (final option in options) {
      final other = option.allowed.firstWhere((v) => v != option.defaultValue);
      expect(await encode({option.name: other}), isNot(plain));
    }
  });
}
