// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/models/network_device.dart';
import 'package:liberated_bread_mobile/providers/device_spec_provider.dart';
import 'package:liberated_bread_mobile/providers/network_scan_provider.dart';
import 'package:liberated_bread_mobile/providers/scan_match_provider.dart';
import 'package:liberated_bread_mobile/providers/spec_codec_provider.dart';
import 'package:liberated_bread_mobile/services/spec_codec.dart';

import '../fakes/fake_spec_codec.dart';

final _spec = DeviceSpecDto(
  nameMatchers: const [],
  platformFallbackTypes: const [],
  txtMatchGroups: const [],
  hiddenEntityNames: const [],
  deviceName: 'Hue Bridge',
  manufacturer: 'Signify',
  manufacturerStatus: 'active',
  protocol: 'wifi',
  localNamePrefixes: const [],
  localNames: const [],
  serviceUuids: const [],
  companyIds: Uint16List(0),
  macPrefixes: const [],
  mdnsServiceTypes: const ['_hue._tcp.local.'],
  ssdpSearchTargets: const ['urn:schemas-upnp-org:device:Basic:1'],
  lanProtocols: const [],
  defaultPort: 80,
  entities: const <EntityDto>[],
  services: const [],
);

ScanMatch _match(MatchConfidence confidence) => ScanMatch(
  specIndex: 0,
  deviceName: 'Hue Bridge',
  manufacturer: 'Signify',
  confidence: confidence,
  matchedByNamePrefix: false,
  matchedServiceUuids: const [],
  matchedCompanyIds: Uint16List(0),
  matchedMacPrefix: null,
  matchedServiceTypes: const ['_hue._tcp.local.'],
);

NetworkDevice _device({
  String host = '192.168.1.40',
  String name = '',
  String? hostname,
  int? port,
  List<String> serviceTypes = const [],
  List<String> ssdpTargets = const [],
}) => NetworkDevice(
  host: host,
  name: name,
  hostname: hostname,
  port: port,
  serviceTypes: serviceTypes,
  ssdpTargets: ssdpTargets,
  sources: const {NetworkDiscoverySource.mdns},
  discoveredAt: DateTime(2026),
);

ProviderContainer _container(FakeSpecCodec codec) {
  final c = ProviderContainer(
    overrides: [
      specCodecProvider.overrideWithValue(codec),
      deviceSpecsProvider.overrideWith((ref) => {'hue.yaml': 'dummy-yaml'}),
    ],
  );
  addTearDown(c.dispose);
  return c;
}

void main() {
  group('specIdentitiesProvider carries the network fields', () {
    test('mdns, ssdp and port reach the matcher', () async {
      final c = _container(FakeSpecCodec(spec: _spec));
      final identities = await c.read(specIdentitiesProvider.future);
      expect(identities.single.mdnsServiceTypes, const ['_hue._tcp.local.']);
      expect(identities.single.ssdpSearchTargets, const [
        'urn:schemas-upnp-org:device:Basic:1',
      ]);
      expect(identities.single.defaultPort, 80);
    });
  });

  group('networkGuessProvider', () {
    test(
      'a pack copy speaks for the row though only the bundled matched',
      () async {
        // Both entries are "Hue Bridge|Signify"; the pack's loads second and
        // must win, but the matcher's tie-break returned only the bundled one.
        // Without the identities the guess could not re-point at the pack copy
        // (fails on the old code: specIndex stayed 0).
        final codec = FakeSpecCodec(
          spec: _spec,
          networkMatches: (_) => [_match(MatchConfidence.strong)],
        );
        final c = ProviderContainer(
          overrides: [
            specCodecProvider.overrideWithValue(codec),
            deviceSpecsProvider.overrideWith(
              (ref) => {
                'hue.yaml': 'dummy-yaml',
                'pack:p/hue.yaml': 'pack-yaml',
              },
            ),
          ],
        );
        addTearDown(c.dispose);

        final guess = await c.read(
          networkGuessProvider(
            NetworkIdentity.of(
              _device(serviceTypes: const ['_hue._tcp.local']),
            ),
          ).future,
        );

        expect(guess!.specIndex, 1);
        expect(guess.namesAProduct, isTrue);
      },
    );

    test('reports the best match', () async {
      final codec = FakeSpecCodec(
        spec: _spec,
        networkMatches: (_) => [_match(MatchConfidence.strong)],
      );
      final c = _container(codec);

      final guess = await c.read(
        networkGuessProvider(
          NetworkIdentity.of(_device(serviceTypes: const ['_hue._tcp.local'])),
        ).future,
      );

      expect(guess!.label, 'Hue Bridge');
    });

    test('passes the observed advertisement through', () async {
      final codec = FakeSpecCodec(spec: _spec, networkMatches: (_) => []);
      final c = _container(codec);

      await c.read(
        networkGuessProvider(
          NetworkIdentity.of(
            _device(
              name: 'Philips Hue',
              hostname: 'Philips-hue.local',
              port: 443,
              serviceTypes: const ['_hue._tcp.local'],
              ssdpTargets: const ['urn:x:1'],
            ),
          ),
        ).future,
      );

      final asked = codec.networkMatchCalls.single;
      expect(asked.name, 'Philips Hue');
      expect(asked.hostname, 'Philips-hue.local');
      expect(asked.port, 443);
      expect(asked.serviceTypes, const ['_hue._tcp.local']);
      expect(asked.ssdpTargets, const ['urn:x:1']);
    });

    test('a re-announcement of the same records is a cache hit', () async {
      // mDNS devices re-announce constantly; matching each one would be waste.
      final codec = FakeSpecCodec(
        spec: _spec,
        networkMatches: (_) => [_match(MatchConfidence.strong)],
      );
      final c = _container(codec);

      final identity = NetworkIdentity.of(
        _device(serviceTypes: List.of(const ['_hue._tcp.local'])),
      );
      final again = NetworkIdentity.of(
        _device(serviceTypes: List.of(const ['_hue._tcp.local'])),
      );

      await c.read(networkGuessProvider(identity).future);
      await c.read(networkGuessProvider(again).future);

      expect(codec.networkMatchCalls, hasLength(1));
    });

    test('null when nothing matched or the codec is unavailable', () async {
      final none = _container(
        FakeSpecCodec(spec: _spec, networkMatches: (_) => []),
      );
      expect(
        await none.read(
          networkGuessProvider(NetworkIdentity.of(_device())).future,
        ),
        isNull,
      );

      final broken = _container(FakeSpecCodec(loadError: StateError('no lib')));
      expect(
        await broken.read(
          networkGuessProvider(NetworkIdentity.of(_device())).future,
        ),
        isNull,
      );
    });
  });

  group('rankNetworkDevices', () {
    ScanGuess g(MatchConfidence confidence) => ScanGuess(
      deviceName: 'Hue Bridge',
      manufacturer: 'Signify',
      confidence: confidence,
      otherMatches: 0,
      manufacturerAgreed: true,
    );

    test('recognised devices come first', () {
      final unknown = _device(host: '192.168.1.99', name: 'aaa-printer');
      final known = _device(host: '192.168.1.40', name: 'zzz-hue');

      final ranked = rankNetworkDevices([
        unknown,
        known,
      ], (d) => d.host == '192.168.1.40' ? g(MatchConfidence.strong) : null);

      expect(ranked.likelySupported.map((r) => r.device.host), [
        '192.168.1.40',
      ]);
      expect(ranked.other.map((r) => r.device.host), ['192.168.1.99']);
    });

    test('a port-only match stays out of the promoted section', () {
      // Port 80 is evidence of nothing at all.
      final ranked = rankNetworkDevices([
        _device(),
      ], (_) => g(MatchConfidence.possible));
      expect(ranked.likelySupported, isEmpty);
      expect(ranked.other, hasLength(1));
    });

    test('ties break on name, not discovery order', () {
      // mDNS and SSDP answer at wildly different speeds; rows must not shuffle
      // under a finger as a scan progresses.
      final b = _device(host: '192.168.1.2', name: 'Bravo');
      final a = _device(host: '192.168.1.1', name: 'alpha');

      final ranked = rankNetworkDevices([
        b,
        a,
      ], (_) => g(MatchConfidence.strong));

      expect(ranked.likelySupported.map((r) => r.device.name), [
        'alpha',
        'Bravo',
      ]);
    });

    test('devices whose match has not resolved yet still list', () {
      final ranked = rankNetworkDevices([_device()], (_) => null);
      expect(ranked.other, hasLength(1));
      expect(ranked.other.single.guess, isNull);
    });

    test('a recognised device it cannot drive gets its own group', () {
      // An office printer is recognised (identify_only), a label printer is
      // driven, and an anonymous host is neither: three different answers to
      // "can this app print to it?", so three groups rather than two.
      ScanGuess guess({required bool identifyOnly, MatchConfidence? c}) =>
          ScanGuess(
            deviceName: identifyOnly ? 'Network Printer' : 'Label Printer',
            manufacturer: 'Various',
            confidence: c ?? MatchConfidence.likely,
            otherMatches: 0,
            manufacturerAgreed: true,
            isIdentifyOnly: identifyOnly,
          );
      final office = _device(host: '192.168.1.10', name: 'office');
      final label = _device(host: '192.168.1.11', name: 'label');
      final anon = _device(host: '192.168.1.12', name: 'anon');
      final hinted = _device(host: '192.168.1.13', name: 'hinted');

      final ranked = rankNetworkDevices([office, label, anon, hinted], (d) {
        return switch (d.name) {
          'office' => guess(identifyOnly: true),
          'label' => guess(identifyOnly: false),
          // A shared-OUI hint at an identify-only spec is not recognition.
          'hinted' => guess(identifyOnly: true, c: MatchConfidence.possible),
          _ => null,
        };
      });

      expect(ranked.likelySupported.map((r) => r.device.name), ['label']);
      expect(ranked.recognized.map((r) => r.device.name), ['office']);
      expect(ranked.other.map((r) => r.device.name), ['hinted', 'anon']);
    });
  });

  group('a Matter type alone does not name a host that names itself', () {
    ScanMatch matched(
      List<String> types, {
      String name = 'Matter Device',
      bool byName = false,
    }) => ScanMatch(
      specIndex: 0,
      deviceName: name,
      manufacturer: 'Various',
      confidence: MatchConfidence.strong,
      matchedByNamePrefix: byName,
      matchedServiceUuids: const [],
      matchedCompanyIds: Uint16List(0),
      matchedMacPrefix: null,
      matchedServiceTypes: types,
    );
    final matter = matched(const ['_matter._tcp.local.']);

    test('a speaker that is also a Matter controller is not "Matter"', () {
      expect(
        withoutEcosystemOnlyMatches(
          [matter],
          const ['_spotify-connect._tcp.local.', '_matter._tcp.local.'],
        ),
        isEmpty,
      );
    });

    test('a host that is only a Matter node is still one', () {
      for (final advertised in [
        const ['_matter._tcp.local.'],
        const ['_matterc._udp.local.', '_device-info._tcp.local.'],
        const ['_matter._tcp', '_http._tcp'],
      ]) {
        expect(withoutEcosystemOnlyMatches([matter], advertised), [
          matter,
        ], reason: '$advertised');
      }
    });

    test('HomeKit beside Matter names nothing of its own', () {
      // A combined advertisement: `_hap._tcp` + `_matter._tcp` and nothing
      // else. HomeKit is an ecosystem type like Matter's, so the generic
      // Matter match is the only identification there is and must survive.
      for (final advertised in [
        const ['_hap._tcp.local.', '_matter._tcp.local.'],
        const ['_matter._tcp', '_hap._tcp', '_device-info._tcp'],
      ]) {
        expect(withoutEcosystemOnlyMatches([matter], advertised), [
          matter,
        ], reason: '$advertised');
      }
    });

    test('a match on anything else keeps it', () {
      final hub = matched(const [
        '_smartthings._tcp.local.',
        '_matter._tcp.local.',
      ], name: 'SmartThings Hub');
      final named = matched(const ['_matter._tcp'], byName: true);
      expect(
        withoutEcosystemOnlyMatches(
          [hub, named, matter],
          const ['_smartthings._tcp.local.', '_matter._tcp.local.'],
        ),
        [hub, named],
      );
    });

    test('end to end, through the guess', () async {
      final codec = FakeSpecCodec(spec: _spec, networkMatches: (_) => [matter]);
      final c = _container(codec);
      final speaker = _device(
        name: 'SpotifyConnect',
        serviceTypes: const [
          '_spotify-connect._tcp.local.',
          '_matter._tcp.local.',
        ],
      );
      expect(
        await c.read(networkGuessProvider(NetworkIdentity.of(speaker)).future),
        isNull,
      );
    });
  });

  test('a Home Assistant server is recognised, not "Other devices"', () {
    final ha = _device(
      name: 'Home',
      serviceTypes: const ['_home-assistant._tcp.local.'],
    );
    final ranked = rankNetworkDevices([ha, _device(host: '10.0.0.9')], (_) {
      return null;
    });
    expect(ranked.recognized.map((r) => r.device), [ha]);
    expect(ranked.other, hasLength(1));
  });
}
