// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// adoptableDevicesProvider and nearbySetupNetworkProvider, against the real
// vendored catalogue through the real Rust FFI. The claims are the ones a spec
// refresh could quietly break: the catalogue still yields exactly the two
// families the app can drive (Wemo over SOAP, LIFX over UDP), and an SSID in
// the air is matched to the right one.

import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/core/log.dart';
import 'package:liberated_bread_mobile/providers/adopt_provider.dart';
import 'package:liberated_bread_mobile/providers/device_spec_match_provider.dart';
import 'package:liberated_bread_mobile/providers/spec_codec_provider.dart';
import 'package:liberated_bread_mobile/services/adopt_service.dart';
import 'package:liberated_bread_mobile/services/real_spec_codec.dart';
import 'package:liberated_bread_mobile/services/spec_codec.dart';
import 'package:liberated_bread_mobile/services/wifi_network_scanner.dart';

import '../helpers/host_rust_lib.dart';

/// A scanner that reports a fixed set of SSIDs, standing in for the OS, and
/// counts how often it was asked.
class _FakeScanner extends WifiNetworkScanner {
  final List<String> ssids;
  int polls = 0;
  _FakeScanner(this.ssids) : super(isSupported: true);
  @override
  Future<List<String>> visibleSsids() async {
    polls++;
    return ssids;
  }
}

CatalogueSpec _entry(int index, String key, String name) => CatalogueSpec(
  index: index,
  key: key,
  yaml: 'device_name: $name',
  identity: SpecIdentityDto(
    deviceName: name,
    manufacturer: 'Acme',
    localNamePrefixes: const [],
    localNames: const [],
    serviceUuids: const [],
    companyIds: Uint16List(0),
    macPrefixes: const [],
    mdnsServiceTypes: const [],
    ssdpSearchTargets: const [],
    lanProtocols: const [],
    nameMatchers: const [],
    txtMatchGroups: const [],
    platformFallbackTypes: const [],
  ),
  protocolHandler: null,
  gattServiceUuids: const [],
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('specsByDeviceName', () {
    late List<LogRecord> records;
    setUp(() {
      resetAdoptCollisionLog();
      records = Log.captureRecords();
      addTearDown(Log.reset);
    });

    List<LogRecord> spec(LogLevel level) => [
      for (final r in records)
        if (r.category == 'spec' && r.level == level) r,
    ];

    test('a pack overriding the bundle is one quiet summary, logged once', () {
      // Regression: installing the default pack logged one warning per
      // device (368 of them) every time the adopt screen opened.
      final parsed = [
        for (var i = 0; i < 40; i++) _entry(i, 'vendor/d$i.yaml', 'Device $i'),
        for (var i = 0; i < 40; i++)
          _entry(40 + i, 'pack:default/d$i.yaml', 'Device $i'),
      ];
      final byName = specsByDeviceName(parsed);
      specsByDeviceName(parsed);

      // The pack's copy wins.
      expect(byName['Device 3']!.key, 'pack:default/d3.yaml');
      expect(spec(LogLevel.warning), isEmpty);
      expect(spec(LogLevel.debug), hasLength(1));
      expect(spec(LogLevel.debug).single.message, contains('40 installed'));
      expect(spec(LogLevel.debug).single.message, contains('35 more'));
    });

    test('unrelated specs sharing a name are still a warning', () {
      specsByDeviceName([
        _entry(0, 'vendor/a.yaml', 'Hub'),
        _entry(1, 'vendor/b.yaml', 'Hub'),
      ]);
      expect(spec(LogLevel.warning), hasLength(1));
      expect(spec(LogLevel.warning).single.message, contains('Hub'));
    });
  });

  late final bool rustReady;
  late final List<({DeviceSpecDto spec, String yaml})> parsed;

  setUpAll(() async {
    rustReady = await initHostRustLib();
    if (!rustReady) return;
    final codec = RealSpecCodec();
    parsed = [
      for (final file in const ['wemo-devices.yaml', 'lifx-z.yaml'])
        (
          yaml: await rootBundle.loadString(
            'vendor/protocol-specs/device-specs/devices/$file',
          ),
          spec: await codec.loadDeviceSpec(
            await rootBundle.loadString(
              'vendor/protocol-specs/device-specs/devices/$file',
            ),
          ),
        ),
    ];
  });

  ProviderContainer containerWith(WifiNetworkScanner scanner) {
    final container = ProviderContainer(
      overrides: [
        specCodecProvider.overrideWithValue(RealSpecCodec()),
        specCatalogueProvider.overrideWith(
          (ref) async => FallbackSpecCatalogue.fromParsed(
            ref.watch(specCodecProvider),
            parsed,
          ),
        ),
        wifiNetworkScannerProvider.overrideWithValue(scanner),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  test('the catalogue yields exactly the two adoptable families', () async {
    if (!rustReady) {
      markTestSkipped('Rust lib not loaded');
      return;
    }
    final container = containerWith(_FakeScanner(const []));
    final devices = await container.read(adoptableDevicesProvider.future);

    final byFamily = {for (final d in devices) d.family: d};
    expect(byFamily.keys, containsAll([AdoptFamily.wemo, AdoptFamily.lifx]));

    final wemo = byFamily[AdoptFamily.wemo]!;
    expect(wemo.profile.ssidPrefix, 'Wemo.');
    expect(wemo.profile.methodType, 'softap_soap');
    expect(wemo.specYaml, contains('Belkin'));

    final lifx = byFamily[AdoptFamily.lifx]!;
    expect(lifx.profile.ssidPrefix, 'LIFX');
    expect(lifx.profile.methodType, 'softap_udp');
  });

  /// `softap_udp` is a transport, not a protocol. Every one of these specs
  /// declares it, and each speaks datagrams of its own: mapping the method
  /// type alone offered them all "Set up Wi-Fi" and then sent LIFX
  /// access-point packets at an Aqara hub.
  test('a softap_udp spec that is not LIFX is not adoptable', () async {
    if (!rustReady) {
      markTestSkipped('Rust lib not loaded');
      return;
    }
    final codec = RealSpecCodec();
    final others = <({DeviceSpecDto spec, String yaml})>[];
    for (final file in const [
      'aqara-hub.yaml',
      'rabbit-air-purifier.yaml',
      'sengled-wifi-bulb.yaml',
      'led-shop-sp108e.yaml',
      'led-space.yaml',
    ]) {
      final yaml = await rootBundle.loadString(
        'vendor/protocol-specs/device-specs/devices/$file',
      );
      expect(yaml, contains('softap_udp'), reason: '$file is the fixture');
      others.add((yaml: yaml, spec: await codec.loadDeviceSpec(yaml)));
    }
    final container = ProviderContainer(
      overrides: [
        specCodecProvider.overrideWithValue(codec),
        specCatalogueProvider.overrideWith(
          (ref) async => FallbackSpecCatalogue.fromParsed(
            ref.watch(specCodecProvider),
            [...parsed, ...others],
          ),
        ),
        wifiNetworkScannerProvider.overrideWithValue(_FakeScanner(const [])),
      ],
    );
    addTearDown(container.dispose);

    final devices = await container.read(adoptableDevicesProvider.future);
    expect(
      [for (final d in devices) d.family],
      unorderedEquals([AdoptFamily.wemo, AdoptFamily.lifx]),
      reason: 'only Wemo and LIFX have a conversation the app can drive',
    );
    expect([
      for (final d in devices) d.profile.ssidPrefix,
    ], unorderedEquals(['Wemo.', 'LIFX']));
  });

  test('the method type alone never selects the LIFX conversation', () {
    expect(
      AdoptFamily.fromMethodType('softap_udp', protocolHandler: null),
      isNull,
    );
    expect(
      AdoptFamily.fromMethodType(
        'softap_udp',
        protocolHandler: 'rabbit_air_lan',
      ),
      isNull,
    );
    expect(
      AdoptFamily.fromMethodType(
        'softap_udp',
        protocolHandler: AdoptFamily.lifxProtocolHandler,
      ),
      AdoptFamily.lifx,
    );
    expect(
      AdoptFamily.fromMethodType('softap_soap', protocolHandler: null),
      AdoptFamily.wemo,
    );
  });

  /// The join's shadowing rule is insertion order, the same rule
  /// [specEntriesByKey] encodes for key lookups: remote pack specs load
  /// after bundled ones, so a pack carrying a corrected copy of a bundled
  /// device WINS the name join. A first-wins reading here silently handed
  /// adopt the stale bundled spec instead of the copy the user installed.
  test(
    'a later duplicate (an installed pack) overrides the bundled copy',
    () async {
      if (!rustReady) {
        markTestSkipped('Rust lib not loaded');
        return;
      }
      final wemo = parsed.first;
      // The pack copy differs in a field the PROFILE carries, not just in its
      // YAML text — otherwise the test cannot tell which copy produced the
      // card's profile, which is exactly the split-brain it exists to catch:
      // profiles generated from every parsed copy, deduped first-wins (the
      // bundled one), then paired with the winning copy's YAML.
      final packCopy = (
        yaml: wemo.yaml.replaceAll(
          'ssid_prefix: "Wemo."',
          'ssid_prefix: "WemoPack."',
        ),
        spec: wemo.spec,
      );
      final container = ProviderContainer(
        overrides: [
          specCodecProvider.overrideWithValue(RealSpecCodec()),
          specCatalogueProvider.overrideWith(
            (ref) async => FallbackSpecCatalogue.fromParsed(
              ref.watch(specCodecProvider),
              [...parsed, packCopy],
            ),
          ),
          wifiNetworkScannerProvider.overrideWithValue(_FakeScanner(const [])),
        ],
      );
      addTearDown(container.dispose);

      final devices = await container.read(adoptableDevicesProvider.future);
      final adopted = devices.firstWhere((d) => d.family == AdoptFamily.wemo);
      expect(
        adopted.specYaml,
        contains('WemoPack.'),
        reason: 'the later (pack) copy must win the name join',
      );
      // …and the profile beside it comes from that same copy.
      expect(
        adopted.profile.ssidPrefix,
        'WemoPack.',
        reason: 'a card must not wear the bundled profile over pack YAML',
      );
      expect(
        devices.where((d) => d.family == AdoptFamily.wemo),
        hasLength(1),
        reason: 'the shadowed copy must not also produce a card',
      );
    },
  );

  test('a visible Wemo setup SSID is matched to the Wemo family', () async {
    if (!rustReady) {
      markTestSkipped('Rust lib not loaded');
      return;
    }
    final container = containerWith(
      _FakeScanner(const ['SomeCafeWiFi', 'Wemo.Mini.4A2']),
    );
    final nearby = await container.read(nearbySetupNetworkProvider.future);
    expect(nearby, isNotNull);
    expect(nearby!.family, AdoptFamily.wemo);
  });

  test('a visible LIFX setup SSID is matched to the LIFX family', () async {
    if (!rustReady) {
      markTestSkipped('Rust lib not loaded');
      return;
    }
    final container = containerWith(_FakeScanner(const ['LIFX Z 04A3C1']));
    final nearby = await container.read(nearbySetupNetworkProvider.future);
    expect(nearby, isNotNull);
    expect(nearby!.family, AdoptFamily.lifx);
  });

  test('nothing matching yields no hint', () async {
    if (!rustReady) {
      markTestSkipped('Rust lib not loaded');
      return;
    }
    final container = containerWith(
      _FakeScanner(const ['HomeNetwork', 'Starbucks', 'MyPhone']),
    );
    final nearby = await container.read(nearbySetupNetworkProvider.future);
    expect(nearby, isNull);
  });

  test('disposing the provider stops the Wi-Fi polling', () async {
    if (!rustReady) {
      markTestSkipped('Rust lib not loaded');
      return;
    }
    // The hint used to be an async* loop over Stream.periodic, which only
    // observes cancellation at a yield — and it yielded only when the match
    // CHANGED. With no setup network in sight (the common case) it never
    // did, so a disposed provider kept polling the Wi-Fi scan channel every
    // five seconds for the life of the process, once more per screen visit.
    final scanner = _FakeScanner(const ['HomeNetwork']);
    final container = ProviderContainer(
      overrides: [
        specCodecProvider.overrideWithValue(RealSpecCodec()),
        specCatalogueProvider.overrideWith(
          (ref) async => FallbackSpecCatalogue.fromParsed(
            ref.watch(specCodecProvider),
            parsed,
          ),
        ),
        wifiNetworkScannerProvider.overrideWithValue(scanner),
        nearbySetupPollIntervalProvider.overrideWithValue(
          const Duration(milliseconds: 40),
        ),
      ],
    );
    addTearDown(container.dispose);

    final sub = container.listen(nearbySetupNetworkProvider, (_, _) {});
    await container.read(nearbySetupNetworkProvider.future);
    await Future<void>.delayed(const Duration(milliseconds: 250));
    expect(scanner.polls, greaterThan(2), reason: 'it polls while listened');

    sub.close();
    // autoDispose tears the provider down once the last listener is gone.
    await Future<void>.delayed(const Duration(milliseconds: 100));
    final after = scanner.polls;
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(
      scanner.polls,
      after,
      reason: 'a disposed provider must not keep polling the OS',
    );
  });

  test('a platform that cannot enumerate Wi-Fi never hints', () async {
    if (!rustReady) {
      markTestSkipped('Rust lib not loaded');
      return;
    }
    // isSupported false — the iOS/desktop reality. The hint is null without
    // ever polling, so the icon simply never animates there.
    final container = containerWith(WifiNetworkScanner(isSupported: false));
    final nearby = await container.read(nearbySetupNetworkProvider.future);
    expect(nearby, isNull);
  });
}
