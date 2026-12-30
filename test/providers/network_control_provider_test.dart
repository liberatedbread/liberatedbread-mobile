// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// networkControlsProvider: matched spec → declared controls, or null. Null is
// the load-bearing answer — it is what keeps a hub or a printer on the plain
// details sheet instead of a control screen with nothing on it.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/providers/device_spec_match_provider.dart';
import 'package:liberated_bread_mobile/providers/network_control_provider.dart';
import 'package:liberated_bread_mobile/providers/spec_codec_provider.dart';
import 'package:liberated_bread_mobile/services/spec_codec.dart';

import '../fakes/fake_spec_codec.dart';
import '../helpers/container.dart';
import '../helpers/spec_dtos.dart';

DeviceSpecDto _spec(
  String name,
  String manufacturer, {
  String? protocolHandler,
}) => testDeviceSpec(
  protocolHandler: protocolHandler,
  deviceName: name,
  manufacturer: manufacturer,
  manufacturerStatus: 'shutdown',
  protocol: 'wifi',
  ssdpSearchTargets: const ['urn:Belkin:service:basicevent:1'],
  defaultPort: null,
);

const _plugEntity = NetworkEntityDto(
  isInstanced: false,
  name: 'Plug',
  platform: 'switch',
  stateCommand: 'GetBinaryState',
  options: [],
  actions: [],
);

ProviderContainer _container(
  FakeSpecCodec codec, {
  required List<({DeviceSpecDto spec, String yaml})> parsed,
}) {
  return testContainer([
    specCodecProvider.overrideWithValue(codec),
    specCatalogueProvider.overrideWith(
      (ref) async => FallbackSpecCatalogue.fromParsed(
        ref.watch(specCodecProvider),
        parsed,
      ),
    ),
  ]);
}

const _request = NetworkControlRequest(
  deviceName: 'Belkin Wemo Smart Devices',
  manufacturer: 'Belkin',
  ssdpTargets: ['urn:Belkin:device:crockpot:1'],
);

/// A Kasa power strip's outlet: an instanced child, but reached directly over
/// `tcp-json` with no pairing step.
const _kasaAction = NetworkActionDto(
  role: 'turn_on',
  commandName: 'turn_on',
  transport: 'tcp-json',
  userParams: [],
  readBack: [],
  credentials: [],
  instanceParams: [],
);

/// A hub child: instanced, and reached by a command that fills a parameter
/// from a stored pairing credential — the thing HubDeviceScreen consumes, and
/// what makes a device a hub rather than a direct-drive strip.
const _hubAction = NetworkActionDto(
  role: 'turn_on',
  commandName: 'turn_on',
  transport: 'http',
  userParams: [],
  readBack: [],
  credentials: [NetworkSourceParamDto(param: 'username', name: 'username')],
  instanceParams: [],
);

NetworkEntityDto _instanced(List<NetworkActionDto> actions) => NetworkEntityDto(
  isInstanced: true,
  name: 'Child',
  platform: 'switch',
  stateCommand: 'get',
  options: const [],
  actions: actions,
);

void main() {
  test('resolves the matched spec and its declared controls', () async {
    late List<String> asked;
    final codec = FakeSpecCodec(
      networkEntities: (targets) {
        asked = targets;
        return const [_plugEntity];
      },
    );
    final container = _container(
      codec,
      parsed: [
        (spec: _spec('Belkin Wemo Smart Devices', 'Belkin'), yaml: 'wemo-yaml'),
        (spec: _spec('Hue Bridge', 'Signify'), yaml: 'hue-yaml'),
      ],
    );

    final controls = await container.read(
      networkControlsProvider(_request).future,
    );

    expect(controls, isNotNull);
    expect(controls!.specYaml, 'wemo-yaml');
    expect(controls.entities.single.name, 'Plug');
    // The device's own SSDP answers reach the codec — they are what narrow a
    // family spec to the model actually found.
    expect(asked, ['urn:Belkin:device:crockpot:1']);
  });

  // Before the fix the provider took the FIRST catalogue entry with this
  // name+manufacturer, which is the bundled copy: a pack's corrected YAML
  // (loaded after it) never reached the Wi-Fi controls or group sends.
  test("an installed pack's copy of a bundled spec wins", () async {
    final codec = FakeSpecCodec(networkEntities: (_) => const [_plugEntity]);
    final container = testContainer([
      specCodecProvider.overrideWithValue(codec),
      specCatalogueProvider.overrideWith(
        (ref) async => FallbackSpecCatalogue.fromParsed(
          ref.watch(specCodecProvider),
          [
            (
              spec: _spec('Belkin Wemo Smart Devices', 'Belkin'),
              yaml: 'bundled-yaml',
            ),
            (
              spec: _spec('Belkin Wemo Smart Devices', 'Belkin'),
              yaml: 'pack-yaml',
            ),
          ],
          keys: const ['vendor/wemo.yaml', 'pack:Fixes/wemo.yaml'],
        ),
      ),
    ]);

    final controls = await container.read(
      networkControlsProvider(_request).future,
    );
    expect(controls?.specYaml, 'pack-yaml');
  });

  test('the Rabbit Air spec lookup lets a pack copy win too', () {
    DeviceSpecDto rabbit() => testDeviceSpec(
      deviceName: 'MinusA2',
      manufacturer: 'Rabbit Air',
      manufacturerStatus: 'active',
      protocol: 'wifi',
      defaultPort: null,
      protocolHandler: 'rabbit_air_lan',
    );
    final catalogue = FallbackSpecCatalogue.fromParsed(FakeSpecCodec(), [
      (spec: rabbit(), yaml: 'bundled-yaml'),
      (spec: _spec('Hue Bridge', 'Signify'), yaml: 'hue-yaml'),
      (spec: rabbit(), yaml: 'pack-yaml'),
    ]);
    expect(rabbitAirSpecOf(catalogue.specs)?.yaml, 'pack-yaml');
  });

  group('raster label printers', () {
    RasterPrintDto printer(String? transport) => RasterPrintDto(
      handler: 'brother_ql_raster',
      transport: transport,
      encodable: transport != null,
      dpi: 300,
      dpiAssumed: false,
      headDots: 1296,
      printableDots: 1252,
      maxLengthDots: 35434,
      media: const [],
      variants: const [],
      hardwareTested: true,
    );

    Future<NetworkControls?> resolve(FakeSpecCodec codec) {
      final container = _container(
        codec,
        parsed: [(spec: _spec('Brother QL', 'Brother'), yaml: 'brother-yaml')],
      );
      return container.read(
        networkControlsProvider(
          const NetworkControlRequest(
            deviceName: 'Brother QL',
            manufacturer: 'Brother',
            ssdpTargets: [],
          ),
        ).future,
      );
    }

    test('a raw-stream printer is admitted with no entities', () async {
      final controls = await resolve(
        FakeSpecCodec(
          networkEntities: (_) => const [],
          rasterPrintResult: printer('raw_stream'),
        ),
      );
      expect(controls, isNotNull);
      expect(controls!.rasterPrintHandler, 'brother_ql_raster');
    });

    test('a printer this build cannot encode stays on the sheet', () async {
      final controls = await resolve(
        FakeSpecCodec(
          networkEntities: (_) => const [],
          rasterPrintResult: printer(null),
        ),
      );
      expect(controls, isNull);
    });

    test('a device with commands but no entities is admitted', () async {
      final controls = await resolve(
        FakeSpecCodec(
          networkEntities: (_) => const [],
          networkExtraActions: const [
            NetworkActionDto(
              role: 'pause',
              commandName: 'pause',
              transport: 'http',
              userParams: [],
              readBack: [],
              credentials: [],
              instanceParams: [],
            ),
          ],
        ),
      );
      expect(controls?.extraActions.single.role, 'pause');
    });

    test('a hub with only lights to be added is admitted', () async {
      const off = NetworkActionDto(
        role: 'turn_off',
        commandName: 'light_off',
        transport: 'http',
        userParams: [],
        readBack: [],
        credentials: [],
        instanceParams: [],
      );
      final controls = await resolve(
        FakeSpecCodec(networkEntities: (_) => const [])
          ..addressedLightActions = const [off],
      );
      expect(controls?.addressedLightActions, [off]);
    });

    test('an IPP printer is admitted for its status screen', () async {
      final controls = await resolve(
        FakeSpecCodec(networkEntities: (_) => const [], ippStatus: true),
      );
      expect(controls, isNotNull);
      expect(controls!.ippStatus, isTrue);
      expect(controls.rasterPrintHandler, isNull);
    });

    test('a BLE write-plan printer is not a network control', () async {
      final controls = await resolve(
        FakeSpecCodec(
          networkEntities: (_) => const [],
          rasterPrintResult: printer('ble_write_plan'),
        ),
      );
      expect(controls, isNull);
    });
  });

  group('the read-only Modbus handler', () {
    const request = NetworkControlRequest(
      deviceName: 'Inverter',
      manufacturer: 'SolarEdge',
      ssdpTargets: [],
    );

    test('routes to its status screen, even with no entities', () async {
      final container = _container(
        FakeSpecCodec(networkEntities: (_) => const []),
        parsed: [
          (
            spec: _spec(
              'Inverter',
              'SolarEdge',
              protocolHandler: sunSpecHandler,
            ),
            yaml: 'solaredge',
          ),
        ],
      );
      final controls = await container.read(
        networkControlsProvider(request).future,
      );
      expect(controls, isNotNull);
      expect(controls!.sunSpecStatus, isTrue);
    });

    test('admits a BiSecur gateway, whose spec binds no entities', () async {
      final container = _container(
        FakeSpecCodec(networkEntities: (_) => const []),
        parsed: [
          (
            spec: _spec(
              'Inverter',
              'SolarEdge',
              protocolHandler: biSecurHandler,
            ),
            yaml: 'bisecur',
          ),
        ],
      );
      final controls = await container.read(
        networkControlsProvider(request).future,
      );
      expect(controls!.biSecurStatus, isTrue);
      expect(controls.sunSpecStatus, isFalse);
    });

    test('admits an AirPort base station to its read-only screen', () async {
      final container = _container(
        FakeSpecCodec(networkEntities: (_) => const []),
        parsed: [
          (
            spec: _spec('Inverter', 'SolarEdge', protocolHandler: acpHandler),
            yaml: 'acp',
          ),
        ],
      );
      final controls = await container.read(
        networkControlsProvider(request).future,
      );
      expect(controls!.acpStatus, isTrue);
      expect(controls.biSecurStatus, isFalse);
    });

    test('admits a JuiceBox to its listen-only screen', () async {
      final container = _container(
        FakeSpecCodec(networkEntities: (_) => const []),
        parsed: [
          (
            spec: _spec(
              'Inverter',
              'SolarEdge',
              protocolHandler: juiceNetHandler,
            ),
            yaml: 'juicenet',
          ),
        ],
      );
      final controls = await container.read(
        networkControlsProvider(request).future,
      );
      expect(controls!.juiceNetStatus, isTrue);
      expect(controls.acpStatus, isFalse);
    });

    test('admits an HT-W01 camera to its settings screen', () async {
      final container = _container(
        FakeSpecCodec(networkEntities: (_) => const []),
        parsed: [
          (
            spec: _spec('Inverter', 'SolarEdge', protocolHandler: htW01Handler),
            yaml: 'ht_w01',
          ),
        ],
      );
      final controls = await container.read(
        networkControlsProvider(request).future,
      );
      expect(controls!.htW01Settings, isTrue);
      expect(controls.juiceNetStatus, isFalse);
    });

    test('is not claimed by a spec under another handler', () async {
      final container = _container(
        FakeSpecCodec(networkEntities: (_) => const [_plugEntity]),
        parsed: [
          (
            spec: _spec('Inverter', 'SolarEdge', protocolHandler: 'other'),
            yaml: 'other',
          ),
        ],
      );
      final controls = await container.read(
        networkControlsProvider(request).future,
      );
      expect(controls!.sunSpecStatus, isFalse);
    });
  });

  test('a spec declaring no network entities resolves to null', () async {
    final codec = FakeSpecCodec(networkEntities: (_) => const []);
    final container = _container(
      codec,
      parsed: [(spec: _spec('Hue Bridge', 'Signify'), yaml: 'hue-yaml')],
    );

    final controls = await container.read(
      networkControlsProvider(
        const NetworkControlRequest(
          deviceName: 'Hue Bridge',
          manufacturer: 'Signify',
          ssdpTargets: [],
        ),
      ).future,
    );

    expect(controls, isNull);
  });

  test(
    'an unmatched device resolves to null without asking the codec',
    () async {
      var askedCodec = false;
      final codec = FakeSpecCodec(
        networkEntities: (_) {
          askedCodec = true;
          return const [_plugEntity];
        },
      );
      final container = _container(
        codec,
        parsed: [(spec: _spec('Hue Bridge', 'Signify'), yaml: 'hue-yaml')],
      );

      final controls = await container.read(
        networkControlsProvider(_request).future,
      );

      expect(controls, isNull);
      expect(askedCodec, isFalse);
    },
  );

  test('a codec failure degrades to null, never an error', () async {
    // The provider is watched from inside the scan list; a throw here would
    // break the tile that asked, for a device that only needed the sheet.
    final codec = FakeSpecCodec(
      networkEntities: (_) => throw StateError('native codec unavailable'),
    );
    final container = _container(
      codec,
      parsed: [
        (spec: _spec('Belkin Wemo Smart Devices', 'Belkin'), yaml: 'wemo-yaml'),
      ],
    );

    final controls = await container.read(
      networkControlsProvider(_request).future,
    );
    expect(controls, isNull);
  });

  test('requests are value-equal so the family caches per device', () {
    const a = NetworkControlRequest(
      deviceName: 'X',
      manufacturer: 'Y',
      ssdpTargets: ['t'],
    );
    const b = NetworkControlRequest(
      deviceName: 'X',
      manufacturer: 'Y',
      ssdpTargets: ['t'],
    );
    expect(a, b);
    expect(a.hashCode, b.hashCode);
    expect(
      a,
      isNot(
        const NetworkControlRequest(
          deviceName: 'X',
          manufacturer: 'Y',
          ssdpTargets: ['other'],
        ),
      ),
    );
  });

  group('NetworkControls.isHub', () {
    // Regression: a merge once dropped the pairing half of this test, which
    // routed Kasa power strips to the Hue pairing screen and made the
    // per-outlet switches unreachable. Instanced children are necessary but
    // not sufficient — a hub is the subset that must be paired with.
    test(
      'a Kasa power strip is NOT a hub, though its outlets are instanced',
      () {
        final controls = NetworkControls(
          specYaml: 'spec',
          entities: [
            _instanced(const [_kasaAction]),
          ],
        );
        expect(controls.isHub, isFalse);
      },
    );

    test('an instanced child reached with a credential IS a hub', () {
      final controls = NetworkControls(
        specYaml: 'spec',
        entities: [
          _instanced(const [_hubAction]),
        ],
      );
      expect(controls.isHub, isTrue);
    });

    // Regression: the previous form asked `!actions.any(tcp-json)`, which is
    // vacuously true for an entity with no actions at all — so a per-outlet
    // energy reading on a Kasa strip would have routed the whole strip to the
    // pairing screen. A pure reading needs no pairing.
    test('an instanced child with no actions is not a hub', () {
      final controls = NetworkControls(
        specYaml: 'spec',
        entities: [_instanced(const [])],
      );
      expect(controls.isHub, isFalse);
    });

    test('a device with no instanced entities is never a hub', () {
      const controls = NetworkControls(
        specYaml: 'spec',
        entities: [_plugEntity],
      );
      expect(controls.isHub, isFalse);
    });
  });
}
