// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// A robot that only its maker's cloud can control may answer a scan just like
// one this app controls. These go through the real core, because the whole
// feature is one question asked of it: which model has this number?
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/models/network_device.dart';
import 'package:liberated_bread_mobile/providers/device_spec_provider.dart';
import 'package:liberated_bread_mobile/providers/network_scan_provider.dart';
import 'package:liberated_bread_mobile/providers/roomba_provider.dart';
import 'package:liberated_bread_mobile/providers/scan_match_provider.dart';
import 'package:liberated_bread_mobile/providers/settings_store_provider.dart';
import 'package:liberated_bread_mobile/providers/spec_codec_provider.dart';
import 'package:liberated_bread_mobile/services/real_spec_codec.dart';
import 'package:liberated_bread_mobile/services/roomba_credential_store.dart';
import 'package:liberated_bread_mobile/services/settings_store.dart';

import '../fakes/in_memory_settings_store.dart';
import '../helpers/container.dart';
import '../helpers/host_rust_lib.dart';

const _blid = '3193C60472324700';

const _older = '''
device:
  name: "Older robots"
  manufacturer: "Acme"
  manufacturer_status: "active"
  protocol: "wifi"
  identification:
    mdns_service_type: "_robot._tcp.local."
  variants:
    - {model: "Seven", identification: {model_prefix: "i7"}}
    - {model: "The new ones", spec: "newer-robots"}
protocol_handler: "roomba_mqtt"
local_access: {status: native}
''';

const _newer = '''
device:
  name: "Newer robots"
  manufacturer: "Acme"
  manufacturer_status: "active"
  protocol: "wifi"
  integration: "identify_only"
  variants:
    - {model: "Four", identification: {model_prefix: "G1"}}
    - model: "Five"
      identification: {model_prefix: "N1"}
      local_access: {status: native, spec: other-protocol, summary: "Pair it."}
local_access: {status: none_known, summary: "Cloud only."}
''';

NetworkIdentity _robot({String? sku}) => NetworkIdentity.of(
  NetworkDevice(
    host: '192.168.1.50',
    name: 'Dorita',
    serviceTypes: const ['_robot._tcp.local'],
    txt: {'blid': _blid, 'sku': ?sku},
    sources: const {NetworkDiscoverySource.lanProbe},
    discoveredAt: DateTime(2026),
  ),
);

ProviderContainer _container({
  Map<String, String> packs = const {},
  SettingsStore? settings,
}) => testContainer([
  specCodecProvider.overrideWithValue(RealSpecCodec()),
  settingsStoreProvider.overrideWithValue(settings ?? InMemorySettingsStore()),
  deviceSpecsProvider.overrideWith(
    (ref) => {
      'devices/older-robots.yaml': _older,
      'devices/newer-robots.yaml': _newer,
      ...packs,
    },
  ),
]);

/// A keychain that won't open.
class _LockedSettings extends InMemorySettingsStore {
  @override
  Future<String?> read(String key) async => throw StateError('locked');
}

void main() {
  useHostRustLib();

  test('a scanned robot is listed by what its model can do', () async {
    if (skipUnlessRust()) return;
    final c = _container();
    Future<(String, bool)> row({String? sku}) async {
      final robot = _robot(sku: sku);
      final guess = await c.read(networkGuessProvider(robot).future);
      final row = Ranked(device: robot, guess: guess);
      return (guess!.label, row.isLikelySupported);
    }

    expect(await row(sku: 'i715040'), ('Older robots', true));
    expect(await row(sku: 'G185020'), ('Four', false));
    expect(await row(sku: 'N185040'), ('Five', false));
    // Nobody has said that these don't work.
    expect(await row(sku: 'Z999'), ('Older robots', true));
    expect(await row(), ('Older robots', true));
  });

  // Otherwise a robot that was set up as the app advised stays "not controlled
  // here".
  test('a robot that goes through Home Assistant is one we control', () async {
    if (skipUnlessRust()) return;
    final settings = InMemorySettingsStore();
    final robots = RoombaCredentialStore(settings);
    final c = _container(settings: settings);
    final robot = _robot(sku: 'N185040');
    Future<String> label() async {
      c.invalidate(networkGuessProvider(robot));
      return (await c.read(networkGuessProvider(robot).future))!.label;
    }

    // iRobot's account has a password for these too, and nothing takes it.
    await robots.save(
      const RoombaCredentials(
        blid: _blid,
        password: ':1:1486937829:gktkDoYpWaDxCfGh',
      ),
    );
    expect(await label(), 'Five');
    await robots.setHaEntityId(_blid, 'vacuum.rosey');
    expect(await label(), 'Older robots');
    await robots.setHaEntityId(_blid, null);
    expect(await label(), 'Five');
  });

  test('a keychain that won\'t open does not stop the scan', () async {
    if (skipUnlessRust()) return;
    final c = _container(settings: _LockedSettings());
    final robot = _robot(sku: 'N185040');
    final guess = await c.read(networkGuessProvider(robot).future);
    expect(guess!.label, 'Five');
  });

  test('only a model this app can\'t control gets a warning', () async {
    if (skipUnlessRust()) return;
    final c = _container(
      packs: {
        // A pack that learned how to tell two of them apart.
        'pack:mine/device-specs_devices_older-robots.yaml': _older
            .replaceFirst('"Seven"', '"Seven, and it broke"')
            .replaceFirst(
              '{model_prefix: "i7"}',
              '{model_prefix: "i7"}, local_access: {status: none_known}',
            ),
      },
    );
    Future<String?> warned(String? sku) async =>
        (await c.read(unreachableRoombaProvider(sku).future))?.name;

    expect(await warned('G185020'), 'Four');
    expect(await warned('N185040'), 'Five');
    expect(await warned('i715040'), 'Seven, and it broke');
    expect(await warned('Z999'), isNull);
    expect(await warned(null), isNull);
  });
}
