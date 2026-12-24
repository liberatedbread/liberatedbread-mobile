// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// A group run on Kasa devices that answer as real ones do: a module the model
// lacks is refused, and a strip switches the outlets it is named. One spec
// covers the plugs, the strips and the bulbs, so this is where a group has to
// know which of them it is talking to.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/core/group_actions.dart';
import 'package:liberated_bread_mobile/core/local_network.dart';
import 'package:liberated_bread_mobile/core/stop_signal.dart';
import 'package:liberated_bread_mobile/providers/device_group_provider.dart';
import 'package:liberated_bread_mobile/providers/device_spec_match_provider.dart';
import 'package:liberated_bread_mobile/providers/network_control_provider.dart';
import 'package:liberated_bread_mobile/providers/saved_device_provider.dart';
import 'package:liberated_bread_mobile/providers/saved_network_device_provider.dart';
import 'package:liberated_bread_mobile/providers/spec_codec_provider.dart';
import 'package:liberated_bread_mobile/services/group_runner.dart';
import 'package:liberated_bread_mobile/services/kasa_control_service.dart';
import 'package:liberated_bread_mobile/services/real_spec_codec.dart';
import 'package:liberated_bread_mobile/services/saved_network_device_store.dart';
import 'package:liberated_bread_mobile/services/spec_codec.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers/host_rust_lib.dart';

/// One Kasa device on the wire. [sysinfo] is what it says it is, and decides
/// what it will do.
class _Kasa {
  final Map<String, Object?> sysinfo;
  _Kasa(this.sysinfo);

  /// Every command but the question of what it is, in order.
  final commands = <Map<String, dynamic>>[];
  int asked = 0;
  bool pluggedIn = true;

  /// The outlets that refuse to switch, and those that never answer.
  Set<String> refusing = {};
  Set<String> silent = {};

  List<Map<String, Object?>> get outlets =>
      (sysinfo['children'] as List).cast<Map<String, Object?>>();

  Future<Uint8List> exchange(
    String host,
    int port,
    List<int> frame,
    Duration timeout,
  ) async {
    if (!pluggedIn) throw const SocketException('No route to host');
    final query =
        jsonDecode(await _codec.kasaDecodeFrame(frame: frame))
            as Map<String, dynamic>;
    if (query case {'system': {'get_sysinfo': _}}) {
      asked++;
      return _reply({
        'system': {'get_sysinfo': sysinfo},
      });
    }
    commands.add(query);
    if (query case {
      'system': {'set_relay_state': {'state': final int state}},
    } when !sysinfo.containsKey('light_state')) {
      final named = (query['context'] as Map?)?['child_ids'] as List?;
      if (named != null && named.any(silent.contains)) {
        throw TimeoutException('no answer');
      }
      if (named != null && named.any(refusing.contains)) {
        return _reply({
          'system': {
            'set_relay_state': {'err_code': -3, 'err_msg': 'invalid argument'},
          },
        });
      }
      if (sysinfo.containsKey('children')) {
        for (final outlet in outlets) {
          if (named!.contains(outlet['id'])) outlet['state'] = state;
        }
      } else {
        sysinfo['relay_state'] = state;
      }
      return _reply({
        'system': {
          'set_relay_state': {'err_code': 0},
        },
      });
    }
    if (query case {
      'smartlife.iot.smartbulb.lightingservice': {
        'transition_light_state': final Map<String, dynamic> _,
      },
    } when sysinfo.containsKey('light_state')) {
      return _reply({
        'smartlife.iot.smartbulb.lightingservice': {
          'transition_light_state': {'err_code': 0},
        },
      });
    }
    return _reply({
      query.keys.firstWhere((k) => k != 'context'): {
        'err_code': -1,
        'err_msg': 'module not support',
      },
    });
  }

  Future<Uint8List> _reply(Object body) async =>
      Uint8List.fromList(await _codec.kasaEncodeFrame(json: jsonEncode(body)));
}

final _codec = RealSpecCodec();
const _memberId = 'net:mac:50:c7:bf:00:12:34';

void main() {
  late String yaml;
  late DeviceSpecDto spec;
  var rust = false;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    rust = await initHostRustLib();
    if (!rust) return;
    yaml = File(
      'vendor/protocol-specs/device-specs/devices/tplink-kasa-smart-plug.yaml',
    ).readAsStringSync();
    spec = await _codec.loadDeviceSpec(yaml);
  });

  Future<ProviderContainer> homeWith(_Kasa device) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await SavedNetworkDeviceStore(prefs).save(
      SavedNetworkDevice(
        id: 'mac:50:c7:bf:00:12:34',
        name: 'Desk',
        lastSeen: DateTime(2026),
        host: '192.0.2.45',
        port: 9999,
        txt: const {'mac': '50:c7:bf:00:12:34'},
        category: 'switch',
        specKey: specKeyOf(spec.deviceName, spec.manufacturer),
      ),
    );
    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        specCodecProvider.overrideWithValue(_codec),
        specCatalogueProvider.overrideWith(
          (ref) async => FallbackSpecCatalogue.fromParsed(_codec, [
            (spec: spec, yaml: yaml),
          ]),
        ),
        kasaControlClientProvider.overrideWithValue(
          KasaControlClient(_codec, exchange: device.exchange),
        ),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  Future<NetworkGroupMember> memberIn(ProviderContainer container) async =>
      (await container.read(
        groupMembersProvider(const GroupMembersRequest([_memberId])).future,
      )).network.single;

  /// A run as the group's screen starts it, once told yes to what it asks.
  Future<GroupRunEvent> run(
    ProviderContainer container,
    GroupOp op, {
    double? percent,
  }) async {
    final member = await memberIn(container);
    return container
        .read(networkGroupRunnerProvider)
        .run(
          op,
          [member],
          confirmed: {if (member.toConfirm(op).isNotEmpty) member.memberId},
          brightnessPercent: percent,
          stop: StopSignal(),
        )
        .last;
  }

  _Kasa plug() => _Kasa({
    'err_code': 0,
    'model': 'HS100(US)',
    'alias': 'Heater',
    'relay_state': 1,
    'feature': 'TIM',
  });

  test('a plug is sent its own command and nobody else\'s', () async {
    if (!rust) return markTestSkipped('Rust lib not loaded');
    final device = plug();
    final event = await run(await homeWith(device), GroupOp.turnOff);

    expect(event.status, GroupDeviceStatus.ok);
    expect(event.detail, '1 command sent');
    expect(device.sysinfo['relay_state'], 0);
    expect(device.commands, hasLength(1));
  });

  test('a bulb is sent the bulb\'s', () async {
    if (!rust) return markTestSkipped('Rust lib not loaded');
    final device = _Kasa({
      'err_code': 0,
      'model': 'KL110(US)',
      'light_state': {'on_off': 0},
    });
    final event = await run(
      await homeWith(device),
      GroupOp.setBrightness,
      percent: 30,
    );

    expect(event.status, GroupDeviceStatus.ok);
    expect(device.commands.single['smartlife.iot.smartbulb.lightingservice'], {
      'transition_light_state': {
        'on_off': 1,
        'brightness': 31,
        'transition_period': 0,
      },
    });
  });

  test('a strip has every outlet switched, each by its own id', () async {
    if (!rust) return markTestSkipped('Rust lib not loaded');
    final device = _Kasa({
      'err_code': 0,
      'model': 'HS300(US)',
      'children': [
        {'id': '8006AA00', 'alias': 'Heater', 'state': 1},
        {'id': '8006AA01', 'alias': 'Lamp', 'state': 1},
      ],
    });
    final event = await run(await homeWith(device), GroupOp.turnOff);

    expect(event.status, GroupDeviceStatus.ok);
    expect([for (final o in device.outlets) o['state']], [0, 0]);
    expect(
      [for (final c in device.commands) (c['context'] as Map)['child_ids']],
      [
        ['8006AA00'],
        ['8006AA01'],
      ],
    );
  });

  // Regression: the outlets after the first to fail were left on, and nothing
  // said so.
  _Kasa strip() => _Kasa({
    'err_code': 0,
    'model': 'HS300(US)',
    'children': [
      for (var i = 0; i < 4; i++) {'id': '8006AA0$i', 'state': 1},
    ],
  });

  for (final (label, fail, why) in [
    (
      'refuses',
      (_Kasa device, String id) => device.refusing.add(id),
      const KasaRefusedException('invalid argument, error -3').message,
    ),
    (
      'never answers',
      (_Kasa device, String id) => device.silent.add(id),
      deviceUnreachableMessage,
    ),
  ]) {
    test('the rest of a strip is switched when one outlet $label', () async {
      if (!rust) return markTestSkipped('Rust lib not loaded');
      final device = strip();
      fail(device, '8006AA01');
      final event = await run(await homeWith(device), GroupOp.turnOff);

      expect([for (final o in device.outlets) o['state']], [0, 1, 0, 0]);
      expect(event.status, GroupDeviceStatus.failed);
      expect(event.detail, '1 of its 4 parts did not do this. $why');
    });
  }

  test('a strip that refuses outright only says why', () async {
    if (!rust) return markTestSkipped('Rust lib not loaded');
    final device = strip();
    device.refusing = {for (final o in device.outlets) '${o['id']}'};
    final event = await run(await homeWith(device), GroupOp.turnOff);

    expect(device.commands, hasLength(4));
    expect(event.status, GroupDeviceStatus.failed);
    expect(
      event.detail,
      const KasaRefusedException('invalid argument, error -3').message,
    );
  });

  test('brightness on a plug is skipped, and not offered again', () async {
    if (!rust) return markTestSkipped('Rust lib not loaded');
    final device = plug();
    final container = await homeWith(device);
    // Nobody has heard from it yet, so it could be any of them.
    expect((await memberIn(container)).ops, contains(GroupOp.setBrightness));

    final event = await run(container, GroupOp.setBrightness, percent: 30);
    expect(event.status, GroupDeviceStatus.skipped);
    expect(device.commands, isEmpty);

    expect(container.read(savedNetworkDevicesProvider).single.variants, [
      'Smart Plug',
    ]);
    expect((await memberIn(container)).ops, {GroupOp.turnOn, GroupOp.turnOff});
  });

  test('a bulb is asked about only until it has said it is one', () async {
    if (!rust) return markTestSkipped('Rust lib not loaded');
    for (final (device, after) in [
      (
        _Kasa({
          'err_code': 0,
          'model': 'KL110(US)',
          'light_state': {'on_off': 1},
        }),
        isEmpty,
      ),
      (plug(), ['whatever it powers']),
    ]) {
      final container = await homeWith(device);
      expect((await memberIn(container)).toConfirm(GroupOp.turnOff), [
        'whatever it powers',
      ]);
      expect(
        (await run(container, GroupOp.turnOff)).status,
        GroupDeviceStatus.ok,
      );
      expect((await memberIn(container)).toConfirm(GroupOp.turnOff), after);
      expect(
        (await run(container, GroupOp.turnOff)).status,
        GroupDeviceStatus.ok,
      );
    }
  });

  test('a plug that was a bulb last time is left alone until the user has been '
      'asked about it', () async {
    if (!rust) return markTestSkipped('Rust lib not loaded');
    final device = plug();
    final container = await homeWith(device);
    await container.read(savedNetworkDevicesProvider.notifier).recordVariants(
      'mac:50:c7:bf:00:12:34',
      ['Smart Bulb'],
    );
    expect((await memberIn(container)).toConfirm(GroupOp.turnOff), isEmpty);
    var event = await run(container, GroupOp.turnOff);
    expect(event.status, GroupDeviceStatus.skipped);
    expect(event.detail, 'Needs your OK. Open it first');
    expect(device.commands, isEmpty);
    expect(container.read(savedNetworkDevicesProvider).single.variants, [
      'Smart Plug',
    ]);

    event = await run(container, GroupOp.turnOff);
    expect(event.status, GroupDeviceStatus.ok);
    expect(event.detail, '1 command sent');
  });

  test('an unplugged one says so', () async {
    if (!rust) return markTestSkipped('Rust lib not loaded');
    final device = plug()..pluggedIn = false;
    final event = await run(await homeWith(device), GroupOp.turnOff);

    expect(event.status, GroupDeviceStatus.failed);
    expect(event.detail, deviceUnreachableMessage);
  });
}
