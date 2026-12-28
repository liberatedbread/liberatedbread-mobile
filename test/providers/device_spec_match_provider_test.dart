// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/core/log.dart';
import 'package:liberated_bread_mobile/providers/device_spec_match_provider.dart';
import 'package:liberated_bread_mobile/providers/device_spec_provider.dart';
import 'package:liberated_bread_mobile/providers/saved_device_provider.dart';
import 'package:liberated_bread_mobile/providers/spec_codec_provider.dart';
import 'package:liberated_bread_mobile/providers/spec_pack_provider.dart';
import 'package:liberated_bread_mobile/services/real_spec_codec.dart';
import 'package:liberated_bread_mobile/services/spec_codec.dart';
import 'package:liberated_bread_mobile/services/spec_pack_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../fakes/fake_spec_codec.dart';
import '../helpers/host_rust_lib.dart';

const _svcUuid = '0000fff0-0000-1000-8000-00805f9b34fb';
const _charUuid = '0000fff1-0000-1000-8000-00805f9b34fb';

/// Shared empty company-ID list. Uint16List has no const form, so each spec
/// DTO would otherwise allocate its own.
final _noCompanyIds = Uint16List(0);

// `final`, not `const`: DeviceSpecDto.companyIds is a Uint16List, and a typed
// list cannot be a constant. Same reason for every other spec DTO below.
final _spec = DeviceSpecDto(
  nameMatchers: const [],
  platformFallbackTypes: const [],
  txtMatchGroups: const [],
  hiddenEntityNames: const [],
  deviceName: 'Bulb',
  manufacturer: 'Acme',
  manufacturerStatus: 'abandoned',
  protocol: 'ble',
  localNamePrefixes: const ['ACME_'],
  localNames: const [],
  serviceUuids: const [_svcUuid],
  companyIds: _noCompanyIds,
  macPrefixes: const [],
  mdnsServiceTypes: const [],
  ssdpSearchTargets: const [],
  lanProtocols: const [],
  defaultPort: null,
  entities: const <EntityDto>[],
  services: const [
    ServiceDto(
      uuid: _svcUuid,
      name: 'Control Service',
      characteristics: [
        CharacteristicDto(
          uuid: _charUuid,
          name: 'Command',
          canRead: false,
          canWrite: true,
          canNotify: false,
          commands: [],
          formatFields: [],
        ),
      ],
    ),
  ],
);

Future<ProviderContainer> _container(
  FakeSpecCodec codec,
  Map<String, String> specs, {
  Map<String, String> initialPrefs = const {},
}) async {
  SharedPreferences.setMockInitialValues(initialPrefs);
  final prefs = await SharedPreferences.getInstance();
  final c = ProviderContainer(
    overrides: [
      sharedPreferencesProvider.overrideWithValue(prefs),
      specCodecProvider.overrideWithValue(codec),
      deviceSpecsProvider.overrideWith((ref) => specs),
    ],
  );
  addTearDown(c.dispose);
  return c;
}

/// The catalogue entry a parsed spec would become, so the ranking tests can
/// state their fixtures as specs (which is how they read) while the functions
/// under test take what matching now returns: an entry plus the axes that
/// hit.
CatalogueSpec _entry(DeviceSpecDto spec, {int index = 0}) => CatalogueSpec(
  index: index,
  key: '${spec.deviceName}|${spec.manufacturer}',
  yaml: '${spec.deviceName}-yaml',
  identity: specIdentityOf(spec),
  protocolHandler: spec.protocolHandler,
  gattServiceUuids: [for (final s in spec.services) s.uuid],
);

SpecMatch _match(
  DeviceSpecDto spec, {
  bool byNamePrefix = false,
  List<String> serviceUuids = const [],
  MatchConfidence confidence = MatchConfidence.likely,
  ServiceDataEvidence serviceData = ServiceDataEvidence.none,
  int index = 0,
}) => SpecMatch(
  entry: _entry(spec, index: index),
  matchedByNamePrefix: byNamePrefix,
  confidence: confidence,
  matchedServiceUuids: serviceUuids,
  serviceDataEvidence: serviceData,
);

SpecMatchRequest _req({
  String deviceId = 'AA:BB',
  String deviceName = 'ACME_X',
  List<String> serviceUuids = const [_svcUuid],
}) => SpecMatchRequest(
  deviceId: deviceId,
  deviceName: deviceName,
  serviceUuids: serviceUuids,
);

void main() {
  // The readers used to split by hand and demand exactly two parts, so a
  // manufacturer containing '|' was saved fine and then resolved no
  // controls on every read.
  test('parseSpecKey inverts specKeyOf, even with a | in the manufacturer', () {
    final plain = parseSpecKey(specKeyOf('Bulb', 'Acme'));
    expect(plain?.deviceName, 'Bulb');
    expect(plain?.manufacturer, 'Acme');
    final barred = parseSpecKey(specKeyOf('Bulb', 'Acme | Co'));
    expect(barred?.deviceName, 'Bulb');
    expect(barred?.manufacturer, 'Acme | Co');
    expect(parseSpecKey(null), isNull);
    expect(parseSpecKey('no-separator'), isNull);
  });

  group('rank + evidence policy (pure)', () {
    final nameOnly = _match(_spec, byNamePrefix: true);
    final uuidOnly = _match(
      _spec,
      serviceUuids: const [_svcUuid],
      confidence: MatchConfidence.strong,
    );
    final corroborated = _match(
      _spec,
      byNamePrefix: true,
      serviceUuids: const [_svcUuid],
      confidence: MatchConfidence.strong,
    );

    test('a name the owner can change is not held against the device', () {
      SpecMatch named({required bool advisory}) => SpecMatch(
        entry: CatalogueSpec(
          index: 0,
          key: 'Cooker|Acme',
          yaml: '',
          protocolHandler: null,
          gattServiceUuids: const [
            '0000fff1-1111-1000-8000-00805f9b34fb',
            '0000fff2-1111-1000-8000-00805f9b34fb',
          ],
          identity: SpecIdentityDto(
            deviceName: 'Cooker',
            manufacturer: 'Acme',
            localNamePrefixes: const ['Cooker'],
            localNameAdvisory: advisory,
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
        ),
        matchedByNamePrefix: false,
        confidence: MatchConfidence.strong,
        matchedServiceUuids: const [],
      );
      int fingerprint(SpecMatch m) => gattFingerprintOf(
        m,
        discoveredUuids: m.entry.gattServiceUuids,
        deviceName: 'Kitchen',
      );
      expect(fingerprint(named(advisory: false)), 0);
      expect(fingerprint(named(advisory: true)), 2);
    });

    test('service data settles a tie, and only a tie', () {
      SpecMatch by(ServiceDataEvidence evidence, int index) => _match(
        _spec,
        serviceUuids: const [_svcUuid],
        confidence: MatchConfidence.strong,
        serviceData: evidence,
        index: index,
      );
      final strict = by(ServiceDataEvidence.strict, 2);
      final ranked = rankSpecMatches(
        [
          by(ServiceDataEvidence.none, 0),
          by(ServiceDataEvidence.loose, 1),
          strict,
        ],
        discoveredUuids: const [_svcUuid],
      );
      expect([for (final m in ranked) m.entry.index], [2, 1, 0]);
      expect(topTiedSpecMatches(ranked), [strict]);

      final named = rankSpecMatches(
        [strict, corroborated],
        discoveredUuids: const [_svcUuid],
      );
      expect(named.first, corroborated);
    });

    test('evidence tiers order corroborated > uuidOnly > nameOnly', () {
      expect(matchEvidenceOf(corroborated), MatchEvidence.corroborated);
      expect(matchEvidenceOf(uuidOnly), MatchEvidence.uuidOnly);
      expect(matchEvidenceOf(nameOnly), MatchEvidence.nameOnly);

      final ranked = rankSpecMatches([
        nameOnly,
        uuidOnly,
        corroborated,
      ], discoveredUuids: const []);
      expect(ranked, [corroborated, uuidOnly, nameOnly]);
    });

    test('a name-only match is dropped when the device carries none of the '
        'spec\'s GATT services (the short-prefix collision case)', () {
      // A device named e.g. "DNS-Widget" trips a two-letter prefix like "DN"
      // but demonstrably lacks the spec's GATT service: not a match. _spec's
      // services block declares _svcUuid, absent from what was discovered.
      const discovered = ['0000aaaa-0000-1000-8000-00805f9b34fb'];
      expect(
        isContradictedNameOnlyMatch(nameOnly, discoveredUuids: discovered),
        isTrue,
      );
      expect(rankSpecMatches([nameOnly], discoveredUuids: discovered), isEmpty);
    });

    test('a name-only match survives when the spec\'s GATT services ARE on '
        'the device (advertisement-only identification UUIDs)', () {
      // The Govee/Mi-Flora shape: identification.service_uuids carries an
      // advertisement service-data UUID that never appears in a GATT table,
      // so the UUID axis can't corroborate — but the spec's real GATT
      // services are present on the device. That is support, not
      // contradiction; the regression this pins is those devices silently
      // degrading to the raw browser.
      final advOnly = DeviceSpecDto(
        nameMatchers: const [],
        platformFallbackTypes: const [],
        txtMatchGroups: const [],
        hiddenEntityNames: const [],
        deviceName: 'Thermo',
        manufacturer: 'Govee-ish',
        manufacturerStatus: 'active',
        protocol: 'ble',
        companyIds: _noCompanyIds,
        macPrefixes: [],
        mdnsServiceTypes: const [],
        ssdpSearchTargets: [],
        lanProtocols: const [],
        defaultPort: null,
        localNamePrefixes: ['GVH'],
        localNames: const [],
        // Advertisement service-data UUID, never a GATT service.
        serviceUuids: ['00008888-0000-1000-8000-00805f9b34fb'],
        entities: <EntityDto>[],
        services: [
          const ServiceDto(
            uuid: _svcUuid,
            name: 'Real GATT',
            characteristics: [],
          ),
        ],
      );
      // The adv UUID matched nothing discovered, so the name is the only axis.
      final match = _match(advOnly, byNamePrefix: true);
      expect(
        isContradictedNameOnlyMatch(match, discoveredUuids: const [_svcUuid]),
        isFalse,
      );
      expect(rankSpecMatches([match], discoveredUuids: const [_svcUuid]), [
        match,
      ]);
    });

    test('a name-only match survives when the spec declares no services', () {
      final nameIsOnlyAxis = DeviceSpecDto(
        nameMatchers: const [],
        platformFallbackTypes: const [],
        txtMatchGroups: const [],
        hiddenEntityNames: const [],
        deviceName: 'NameOnly',
        manufacturer: 'X',
        manufacturerStatus: 'abandoned',
        protocol: 'ble',
        companyIds: _noCompanyIds,
        macPrefixes: [],
        mdnsServiceTypes: const [],
        ssdpSearchTargets: [],
        lanProtocols: const [],
        defaultPort: null,
        localNamePrefixes: ['NAMEONLY_'],
        localNames: const [],
        serviceUuids: [],
        entities: <EntityDto>[],
        services: [],
      );
      final match = _match(nameIsOnlyAxis, byNamePrefix: true);
      expect(
        isContradictedNameOnlyMatch(match, discoveredUuids: const ['1234']),
        isFalse,
      );
      expect(rankSpecMatches([match], discoveredUuids: const ['1234']), [
        match,
      ]);
    });

    test('a name-only match survives when nothing was discovered', () {
      // No discovered services = no evidence against the name.
      expect(
        isContradictedNameOnlyMatch(nameOnly, discoveredUuids: const []),
        isFalse,
      );
    });

    test('topTiedSpecMatches returns the leading equal-rank run', () {
      final ranked = rankSpecMatches(
        [corroborated, uuidOnly, corroborated],
        discoveredUuids: const [_svcUuid],
      );
      expect(topTiedSpecMatches(ranked), hasLength(2));
      expect(topTiedSpecMatches(const []), isEmpty);
    });
  });

  test('returns the best match with its source yaml', () async {
    final codec = FakeSpecCodec(
      spec: _spec,
      matches: [
        MatchResult(
          spec: _spec,
          matchedByNamePrefix: true,
          matchedServiceUuids: const [_svcUuid],
          confidence: MatchConfidence.strong,
        ),
      ],
    );
    final c = await _container(codec, const {'bulb.yaml': 'dummy-yaml'});

    final r = await c.read(matchedDeviceSpecProvider(_req()).future);

    expect(r.source, SpecChoiceSource.auto);
    expect(r.chosen, isNotNull);
    expect(r.chosen!.spec.deviceName, 'Bulb');
    expect(r.chosen!.yaml, 'dummy-yaml');
  });

  test('an installed pack copy shadows the bundled spec it corrects', () async {
    // Both copies share an identity, so both match; the pack's loads after
    // the bundled one and must be the copy the screen drives with. Before
    // matching returned indices this was an explicit `lastWhere` over the
    // parsed catalogue, and it is still the rule — just expressed as the
    // last entry under the identity key.
    final codec = FakeSpecCodec(
      spec: _spec,
      specByYaml: {'bundled-yaml': _spec, 'pack-yaml': _spec},
      matches: [
        MatchResult(
          spec: _spec,
          matchedByNamePrefix: true,
          matchedServiceUuids: const [_svcUuid],
          confidence: MatchConfidence.strong,
        ),
      ],
    );
    final c = await _container(codec, const {
      'bulb.yaml': 'bundled-yaml',
      'pack:corrections/bulb.yaml': 'pack-yaml',
    });

    final r = await c.read(matchedDeviceSpecProvider(_req()).future);

    expect(r.chosen, isNotNull);
    expect(r.chosen!.yaml, 'pack-yaml');
  });

  test(
    'corroborated (name + uuid) beats uuid-only with more matched uuids',
    () async {
      final other = DeviceSpecDto(
        nameMatchers: const [],
        platformFallbackTypes: const [],
        txtMatchGroups: const [],
        hiddenEntityNames: const [],
        deviceName: 'Other',
        manufacturer: 'X',
        manufacturerStatus: 'abandoned',
        protocol: 'ble',
        localNamePrefixes: const [],
        localNames: const [],
        serviceUuids: const [_svcUuid],
        companyIds: _noCompanyIds,
        macPrefixes: const [],
        mdnsServiceTypes: const [],
        ssdpSearchTargets: const [],
        lanProtocols: const [],
        defaultPort: null,
        entities: const <EntityDto>[],
        services: const [],
      );
      final codec = FakeSpecCodec(
        spec: _spec,
        matches: [
          MatchResult(
            spec: other,
            matchedByNamePrefix: false,
            matchedServiceUuids: const [_svcUuid, _charUuid],
            confidence: MatchConfidence.strong,
          ),
          MatchResult(
            spec: _spec,
            matchedByNamePrefix: true,
            matchedServiceUuids: const [_svcUuid],
            confidence: MatchConfidence.strong,
          ),
        ],
      );
      final c = await _container(codec, const {'bulb.yaml': 'dummy-yaml'});

      final r = await c.read(matchedDeviceSpecProvider(_req()).future);

      expect(r.chosen!.spec.deviceName, 'Bulb');
    },
  );

  test('uuid evidence beats a bare name-prefix match', () async {
    // The regression this pins: a device whose GATT matched spec A must not
    // be claimed by spec B on the strength of a short name prefix alone.
    final byUuid = DeviceSpecDto(
      nameMatchers: const [],
      platformFallbackTypes: const [],
      txtMatchGroups: const [],
      hiddenEntityNames: const [],
      deviceName: 'RightOne',
      manufacturer: 'X',
      manufacturerStatus: 'active',
      protocol: 'ble',
      localNamePrefixes: [],
      localNames: const [],
      companyIds: _noCompanyIds,
      macPrefixes: [],
      mdnsServiceTypes: const [],
      ssdpSearchTargets: [],
      lanProtocols: const [],
      defaultPort: null,
      serviceUuids: [_svcUuid],
      entities: <EntityDto>[],
      services: [],
    );
    // Declares no UUIDs, so its name match is not contradicted — it still
    // must rank below hard GATT evidence.
    final byName = DeviceSpecDto(
      nameMatchers: const [],
      platformFallbackTypes: const [],
      txtMatchGroups: const [],
      hiddenEntityNames: const [],
      deviceName: 'NameGrabber',
      manufacturer: 'Y',
      manufacturerStatus: 'active',
      protocol: 'ble',
      companyIds: _noCompanyIds,
      macPrefixes: [],
      mdnsServiceTypes: const [],
      ssdpSearchTargets: [],
      lanProtocols: const [],
      defaultPort: null,
      localNamePrefixes: ['AC'],
      localNames: const [],
      serviceUuids: [],
      entities: <EntityDto>[],
      services: [],
    );
    final codec = FakeSpecCodec(
      specByYaml: {'yaml-right': byUuid, 'yaml-name': byName},
      matches: [
        MatchResult(
          spec: byName,
          matchedByNamePrefix: true,
          matchedServiceUuids: [],
          confidence: MatchConfidence.likely,
        ),
        MatchResult(
          spec: byUuid,
          matchedByNamePrefix: false,
          matchedServiceUuids: [_svcUuid],
          confidence: MatchConfidence.strong,
        ),
      ],
    );
    final c = await _container(codec, const {
      'right': 'yaml-right',
      'name': 'yaml-name',
    });

    final r = await c.read(matchedDeviceSpecProvider(_req()).future);

    expect(r.chosen!.spec.deviceName, 'RightOne');
    expect(r.chosen!.yaml, 'yaml-right');
  });

  test('a name-prefix collision alone yields no match when the device lacks '
      'the spec\'s services', () async {
    final codec = FakeSpecCodec(
      spec: _spec,
      matches: [
        MatchResult(
          spec: _spec, // declares _svcUuid
          matchedByNamePrefix: true,
          matchedServiceUuids: [], // ...but the device doesn't carry it
          confidence: MatchConfidence.likely,
        ),
      ],
    );
    final c = await _container(codec, const {'bulb.yaml': 'dummy-yaml'});

    final r = await c.read(
      matchedDeviceSpecProvider(
        _req(deviceName: 'ACME_lookalike', serviceUuids: const ['1234']),
      ).future,
    );

    expect(r.source, SpecChoiceSource.none);
    expect(r.chosen, isNull);
  });

  test('two specs tying on evidence ask the user instead of guessing', () async {
    final brandA = DeviceSpecDto(
      nameMatchers: const [],
      platformFallbackTypes: const [],
      txtMatchGroups: const [],
      hiddenEntityNames: const [],
      deviceName: 'Brand A Lights',
      manufacturer: 'A',
      manufacturerStatus: 'active',
      protocol: 'ble',
      localNamePrefixes: [],
      localNames: const [],
      companyIds: _noCompanyIds,
      macPrefixes: [],
      mdnsServiceTypes: const [],
      ssdpSearchTargets: [],
      lanProtocols: const [],
      defaultPort: null,
      serviceUuids: [_svcUuid],
      entities: <EntityDto>[],
      services: [],
    );
    final brandB = DeviceSpecDto(
      nameMatchers: const [],
      platformFallbackTypes: const [],
      txtMatchGroups: const [],
      hiddenEntityNames: const [],
      deviceName: 'Brand B Lights',
      manufacturer: 'B',
      manufacturerStatus: 'active',
      protocol: 'ble',
      localNamePrefixes: [],
      localNames: const [],
      companyIds: _noCompanyIds,
      macPrefixes: [],
      mdnsServiceTypes: const [],
      ssdpSearchTargets: [],
      lanProtocols: const [],
      defaultPort: null,
      serviceUuids: [_svcUuid],
      entities: <EntityDto>[],
      services: [],
    );
    final codec = FakeSpecCodec(
      specByYaml: {'yaml-a': brandA, 'yaml-b': brandB},
      matches: [
        MatchResult(
          spec: brandA,
          matchedByNamePrefix: false,
          matchedServiceUuids: [_svcUuid],
          confidence: MatchConfidence.strong,
        ),
        MatchResult(
          spec: brandB,
          matchedByNamePrefix: false,
          matchedServiceUuids: [_svcUuid],
          confidence: MatchConfidence.strong,
        ),
      ],
    );
    final c = await _container(codec, const {'a': 'yaml-a', 'b': 'yaml-b'});

    final r = await c.read(
      matchedDeviceSpecProvider(_req(deviceName: 'Mystery')).future,
    );

    expect(r.source, SpecChoiceSource.prompt);
    expect(r.needsChoice, isTrue);
    expect(r.chosen, isNull);
    expect(r.candidates.map((m) => m.spec.deviceName), [
      'Brand A Lights',
      'Brand B Lights',
    ]);
    // Each candidate carries its own yaml so choosing one can encode commands.
    expect(r.candidates.map((m) => m.yaml), ['yaml-a', 'yaml-b']);
  });

  test('a saved user choice resolves a tie and is marked as such', () async {
    final brandA = DeviceSpecDto(
      nameMatchers: const [],
      platformFallbackTypes: const [],
      txtMatchGroups: const [],
      hiddenEntityNames: const [],
      deviceName: 'Brand A Lights',
      manufacturer: 'A',
      manufacturerStatus: 'active',
      protocol: 'ble',
      localNamePrefixes: [],
      localNames: const [],
      companyIds: _noCompanyIds,
      macPrefixes: [],
      mdnsServiceTypes: const [],
      ssdpSearchTargets: [],
      lanProtocols: const [],
      defaultPort: null,
      serviceUuids: [_svcUuid],
      entities: <EntityDto>[],
      services: [],
    );
    final brandB = DeviceSpecDto(
      nameMatchers: const [],
      platformFallbackTypes: const [],
      txtMatchGroups: const [],
      hiddenEntityNames: const [],
      deviceName: 'Brand B Lights',
      manufacturer: 'B',
      manufacturerStatus: 'active',
      protocol: 'ble',
      localNamePrefixes: [],
      localNames: const [],
      companyIds: _noCompanyIds,
      macPrefixes: [],
      mdnsServiceTypes: const [],
      ssdpSearchTargets: [],
      lanProtocols: const [],
      defaultPort: null,
      serviceUuids: [_svcUuid],
      entities: <EntityDto>[],
      services: [],
    );
    final codec = FakeSpecCodec(
      specByYaml: {'yaml-a': brandA, 'yaml-b': brandB},
      matches: [
        MatchResult(
          spec: brandA,
          matchedByNamePrefix: false,
          matchedServiceUuids: [_svcUuid],
          confidence: MatchConfidence.strong,
        ),
        MatchResult(
          spec: brandB,
          matchedByNamePrefix: false,
          matchedServiceUuids: [_svcUuid],
          confidence: MatchConfidence.strong,
        ),
      ],
    );
    final c = await _container(
      codec,
      const {'a': 'yaml-a', 'b': 'yaml-b'},
      initialPrefs: {
        'spec_choices_v1': jsonEncode({'AA:BB': specKeyFor(brandB)}),
      },
    );

    final r = await c.read(
      matchedDeviceSpecProvider(_req(deviceName: 'Mystery')).future,
    );

    expect(r.source, SpecChoiceSource.saved);
    expect(r.confirmed, isTrue);
    expect(r.chosen!.spec.deviceName, 'Brand B Lights');
    expect(r.chosen!.yaml, 'yaml-b');
  });

  test('a saved choice stands when nothing else points to it', () async {
    // The only way to have controls for a device that says nothing about
    // itself, or that another type claims. It used to be dropped in silence.
    final other = DeviceSpecDto(
      nameMatchers: const [],
      platformFallbackTypes: const [],
      txtMatchGroups: const [],
      hiddenEntityNames: const [],
      deviceName: 'Kettle',
      manufacturer: 'Acme',
      manufacturerStatus: 'active',
      protocol: 'ble',
      localNamePrefixes: const [],
      localNames: const [],
      companyIds: _noCompanyIds,
      macPrefixes: const [],
      mdnsServiceTypes: const [],
      ssdpSearchTargets: const [],
      lanProtocols: const [],
      defaultPort: null,
      serviceUuids: const [],
      entities: const [],
      services: const [],
    );
    for (final matches in [
      const <MatchResult>[],
      [
        MatchResult(
          spec: _spec,
          matchedByNamePrefix: true,
          matchedServiceUuids: const [_svcUuid],
          confidence: MatchConfidence.strong,
        ),
      ],
    ]) {
      final c = await _container(
        FakeSpecCodec(
          specByYaml: {'bulb': _spec, 'kettle': other},
          matches: matches,
        ),
        const {'bulb.yaml': 'bulb', 'kettle.yaml': 'kettle'},
        initialPrefs: {
          'spec_choices_v1': jsonEncode({'AA:BB': specKeyFor(other)}),
        },
      );
      final r = await c.read(matchedDeviceSpecProvider(_req()).future);
      expect(r.source, SpecChoiceSource.saved);
      expect(r.chosen!.spec.deviceName, 'Kettle');
      expect(r.confirmed, isFalse, reason: 'the screen says so');
    }
  });

  test('a stale saved choice is ignored and ranking proceeds', () async {
    final codec = FakeSpecCodec(
      spec: _spec,
      matches: [
        MatchResult(
          spec: _spec,
          matchedByNamePrefix: true,
          matchedServiceUuids: [_svcUuid],
          confidence: MatchConfidence.strong,
        ),
      ],
    );
    final c = await _container(
      codec,
      const {'bulb.yaml': 'dummy-yaml'},
      initialPrefs: {
        'spec_choices_v1': jsonEncode({'AA:BB': 'Gone Spec|Nobody'}),
      },
    );

    final r = await c.read(matchedDeviceSpecProvider(_req()).future);

    expect(r.source, SpecChoiceSource.auto);
    expect(r.chosen!.spec.deviceName, 'Bulb');
  });

  test('none when nothing matches', () async {
    final codec = FakeSpecCodec(spec: _spec, matches: []);
    final c = await _container(codec, const {'bulb.yaml': 'dummy'});

    final r = await c.read(
      matchedDeviceSpecProvider(
        _req(deviceName: 'Nope', serviceUuids: const ['1234']),
      ).future,
    );

    expect(r.source, SpecChoiceSource.none);
    expect(r.chosen, isNull);
  });

  test('none when the codec is unavailable (native absent)', () async {
    final codec = FakeSpecCodec(loadError: StateError('no native lib'));
    final c = await _container(codec, const {'bulb.yaml': 'dummy'});

    final r = await c.read(matchedDeviceSpecProvider(_req()).future);

    expect(r.source, SpecChoiceSource.none);
    expect(r.chosen, isNull);
  });

  test('an uninitialised bridge is reported once, not once per spec', () async {
    // With the native library down every parse fails identically. 204
    // identical warnings drowned the one line that mattered, and any
    // genuinely malformed spec with it.
    final records = Log.captureRecords();
    addTearDown(Log.reset);
    final codec = FakeSpecCodec(
      loadError: StateError(
        'flutter_rust_bridge has not been initialized. Did you call '
        'RustLib.init()?',
      ),
    );
    final c = await _container(codec, const {
      'a.yaml': 'a',
      'b.yaml': 'b',
      'c.yaml': 'c',
    });

    final catalogue = await c.read(specCatalogueProvider.future);

    expect(catalogue.specs, isEmpty);
    final bridgeLines = records
        .where((r) => r.message.contains('native codec unavailable'))
        .toList();
    expect(bridgeLines, hasLength(1));
    expect(bridgeLines.single.message, contains('3 spec(s) skipped'));
    expect(
      records.where((r) => r.message.startsWith('failed to parse spec')),
      isEmpty,
      reason: 'the per-spec warning is for real parse failures',
    );
  });

  test('a real parse failure is still reported per spec', () async {
    final records = Log.captureRecords();
    addTearDown(Log.reset);
    final codec = FakeSpecCodec(loadError: const FormatException('bad yaml'));
    final c = await _container(codec, const {'a.yaml': 'a', 'b.yaml': 'b'});

    await c.read(specCatalogueProvider.future);

    expect(
      records.where((r) => r.message.startsWith('failed to parse spec')),
      hasLength(2),
    );
  });

  test(
    'associates the winning spec with its own yaml, not parsed.first',
    () async {
      const svcA = '0000aaa0-0000-1000-8000-00805f9b34fb';
      const svcB = '0000bbb0-0000-1000-8000-00805f9b34fb';
      final specA = DeviceSpecDto(
        nameMatchers: const [],
        platformFallbackTypes: const [],
        txtMatchGroups: const [],
        hiddenEntityNames: const [],
        deviceName: 'Alpha',
        manufacturer: 'A',
        manufacturerStatus: 'abandoned',
        protocol: 'ble',
        localNamePrefixes: const ['ALPHA_'],
        localNames: const [],
        serviceUuids: const [svcA],
        companyIds: _noCompanyIds,
        macPrefixes: const [],
        mdnsServiceTypes: const [],
        ssdpSearchTargets: const [],
        lanProtocols: const [],
        defaultPort: null,
        entities: const <EntityDto>[],
        services: const [],
      );
      final specB = DeviceSpecDto(
        nameMatchers: const [],
        platformFallbackTypes: const [],
        txtMatchGroups: const [],
        hiddenEntityNames: const [],
        deviceName: 'Beta',
        manufacturer: 'B',
        manufacturerStatus: 'abandoned',
        protocol: 'ble',
        localNamePrefixes: const ['BETA_'],
        localNames: const [],
        serviceUuids: const [svcB],
        companyIds: _noCompanyIds,
        macPrefixes: const [],
        mdnsServiceTypes: const [],
        ssdpSearchTargets: const [],
        lanProtocols: const [],
        defaultPort: null,
        entities: const <EntityDto>[],
        services: const [],
      );
      // A separate, non-const instance with the same content as specB, simulating
      // the FFI round-trip. The generated `DeviceSpecDto ==` compares lists by
      // reference, so this does NOT `==` specB (what the old lookup relied on);
      // the runtime List.of keeps it a distinct instance.
      final specBRoundTrip = DeviceSpecDto(
        nameMatchers: const [],
        platformFallbackTypes: const [],
        txtMatchGroups: const [],
        hiddenEntityNames: const [],
        deviceName: 'Beta',
        manufacturer: 'B',
        manufacturerStatus: 'abandoned',
        protocol: 'ble',
        localNamePrefixes: const ['BETA_'],
        localNames: const [],
        serviceUuids: List<String>.of(const [svcB]),
        companyIds: Uint16List(0),
        macPrefixes: const [],
        mdnsServiceTypes: const [],
        ssdpSearchTargets: const [],
        lanProtocols: const [],
        defaultPort: null,
        entities: const <EntityDto>[],
        services: const [],
      );

      final codec = FakeSpecCodec(
        specByYaml: {'yaml-a': specA, 'yaml-b': specB},
        matches: [
          MatchResult(
            spec: specBRoundTrip,
            matchedByNamePrefix: true,
            matchedServiceUuids: const [svcB],
            confidence: MatchConfidence.strong,
          ),
        ],
      );
      final c = await _container(codec, const {'a': 'yaml-a', 'b': 'yaml-b'});

      final r = await c.read(
        matchedDeviceSpecProvider(
          _req(deviceName: 'BETA_1', serviceUuids: const [svcB]),
        ).future,
      );

      expect(r.chosen!.spec.deviceName, 'Beta');
      expect(r.chosen!.yaml, 'yaml-b');
    },
  );

  test('a device nobody is watching does not keep its match (R-070)', () async {
    // The family key is (device id, name, discovered uuid set), so without
    // autoDispose every device ever connected in a run kept its match — and
    // its resolved spec, which now holds a Rust-side parse — for the life of
    // the process.
    final codec = FakeSpecCodec(
      spec: _spec,
      matches: [
        MatchResult(
          spec: _spec,
          matchedByNamePrefix: true,
          matchedServiceUuids: const [_svcUuid],
          confidence: MatchConfidence.strong,
        ),
      ],
    );
    final c = await _container(codec, const {'bulb.yaml': 'dummy-yaml'});

    final sub = c.listen(matchedDeviceSpecProvider(_req()), (_, _) {});
    await c.read(matchedDeviceSpecProvider(_req()).future);
    expect(
      c.exists(matchedDeviceSpecProvider(_req())),
      isTrue,
      reason: 'held while something is watching it',
    );

    sub.close();
    await Future<void>.delayed(Duration.zero);

    expect(
      c.exists(matchedDeviceSpecProvider(_req())),
      isFalse,
      reason: 'the last listener going away releases the match',
    );
  });

  test('the catalogue load says how long it took (R-081)', () async {
    // The load the handle redesign was about: it used to block the calling
    // isolate for most of a second, so "how long on THIS device" is a
    // question a diagnostics capture should be able to answer rather than
    // only a benchmark on a desk. Timed through the shared helper, which
    // until now had no caller at all.
    final records = Log.captureRecords();
    Log.minLevel = LogLevel.debug;
    addTearDown(Log.reset);

    final codec = FakeSpecCodec(spec: _spec);
    final c = await _container(codec, const {'bulb.yaml': 'dummy-yaml'});
    await c.read(specCatalogueProvider.future);

    expect(
      records.map((r) => r.message),
      contains(allOf(contains('loading 1 spec(s)'), contains('took'))),
    );
  });

  group('builtInSpecsShadowedByPack', () {
    SpecIdentityDto identity(String name, String mfr) => SpecIdentityDto(
      deviceName: name,
      manufacturer: mfr,
      category: _spec.category,
      pictogram: _spec.pictogram,
      adminUrl: _spec.adminUrl,
      integration: _spec.integration,
      securityAdvisory: _spec.securityAdvisory,
      bluezRawAtt: _spec.bluezRawAtt,
      localNamePrefixes: _spec.localNamePrefixes,
      localNames: _spec.localNames,
      serviceUuids: _spec.serviceUuids,
      companyIds: _spec.companyIds,
      manufacturerDataPrefixes: _spec.manufacturerDataPrefixes,
      macPrefixes: _spec.macPrefixes,
      mdnsServiceTypes: _spec.mdnsServiceTypes,
      ssdpSearchTargets: _spec.ssdpSearchTargets,
      lanProtocols: _spec.lanProtocols,
      defaultPort: _spec.defaultPort,
      nameMatchers: _spec.nameMatchers,
      txtMatchGroups: _spec.txtMatchGroups,
      platformFallbackTypes: _spec.platformFallbackTypes,
    );
    CatalogueSpec entry(
      int index,
      String key,
      String name,
      String mfr, {
      String? yaml,
    }) => CatalogueSpec(
      index: index,
      key: key,
      yaml: yaml ?? key,
      identity: identity(name, mfr),
      protocolHandler: null,
      gattServiceUuids: const [],
    );

    // The pack-wins shadowing used to be invisible: the install screen said
    // only "Installed X (N specs)" while a built-in definition, TLS policy
    // included, had been replaced.
    test('names only the built-ins this pack replaces', () {
      final specs = [
        entry(0, 'vendor/a/roomba.yaml', 'Roomba', 'iRobot'),
        entry(1, 'vendor/a/envoy.yaml', 'Envoy', 'Enphase'),
        entry(
          2,
          SpecPackService.specKey('Fixes', 'roomba.yaml'),
          'Roomba',
          'iRobot',
        ),
        entry(
          3,
          SpecPackService.specKey('Fixes', 'new.yaml'),
          'Brand New',
          'Acme',
        ),
        entry(
          4,
          SpecPackService.specKey('Other', 'envoy.yaml'),
          'Envoy',
          'Enphase',
        ),
        entry(
          5,
          SpecPackService.specKey('Fixes Two', 'envoy.yaml'),
          'Envoy',
          'Enphase',
        ),
      ];
      expect(builtInSpecsShadowedByPack(specs, 'Fixes'), ['Roomba (iRobot)']);
      expect(builtInSpecsShadowedByPack(specs, 'Other'), ['Envoy (Enphase)']);
      expect(builtInSpecsShadowedByPack(specs, 'Missing'), isEmpty);
    });

    // Prefixing the maker unconditionally read "Airthings ASA Airthings Wave
    // Family" and "Belkin Belkin Wemo Smart Devices".
    test('a device name that already leads with the maker is not repeated', () {
      final specs = [
        entry(
          0,
          'vendor/a/wave.yaml',
          'Airthings Wave Family',
          'Airthings ASA',
        ),
        entry(1, 'vendor/a/wemo.yaml', 'Belkin Wemo Smart Devices', 'Belkin'),
        entry(2, 'vendor/a/bare.yaml', 'Bare Thing', ''),
        entry(
          3,
          SpecPackService.specKey('P', 'wave.yaml'),
          'Airthings Wave Family',
          'Airthings ASA',
        ),
        entry(
          4,
          SpecPackService.specKey('P', 'wemo.yaml'),
          'Belkin Wemo Smart Devices',
          'Belkin',
        ),
        entry(5, SpecPackService.specKey('P', 'bare.yaml'), 'Bare Thing', ''),
      ];
      expect(builtInSpecsShadowedByPack(specs, 'P'), [
        'Airthings Wave Family',
        'Bare Thing',
        'Belkin Wemo Smart Devices',
      ]);
      // Case-insensitive, and a maker merely containing the brand elsewhere
      // in the device name still gets named.
      expect(
        shadowedSpecLabel('IKEA of Sweden', 'Ikea Tradfri'),
        'Ikea Tradfri',
      );
      expect(
        shadowedSpecLabel('Acme', 'Rocket by Acme'),
        'Rocket by Acme (Acme)',
      );
    });

    // `'pack:$packName/'` was the test, and pack "a/b"'s keys start with
    // pack "a"'s prefix: installing "a" was reported as replacing a built-in
    // that only "a/b" carries.
    test('a pack is not credited with a copy another pack carries', () {
      final specs = [
        entry(0, 'vendor/a/x.yaml', 'X', 'Acme'),
        entry(1, SpecPackService.specKey('a/b', 'c.yaml'), 'X', 'Acme'),
        entry(2, SpecPackService.specKey('a', 'b/other.yaml'), 'Y', 'Acme'),
      ];
      expect(builtInSpecsShadowedByPack(specs, 'a'), isEmpty);
      expect(builtInSpecsShadowedByPack(specs, 'a/b'), ['X (Acme)']);
    });

    test('a pack spec shadowing another pack is not a built-in', () {
      final specs = [
        entry(0, SpecPackService.specKey('A', 'x.yaml'), 'X', 'Acme'),
        entry(1, SpecPackService.specKey('B', 'x.yaml'), 'X', 'Acme'),
      ];
      expect(builtInSpecsShadowedByPack(specs, 'B'), isEmpty);
    });

    // D5: a bundled spec a pack carries byte for byte is loaded once, as
    // the pack's copy, so it is not among the surviving non-pack entries.
    // Built-ins read off those alone lost it from the report.
    test('a verbatim pack copy of a built-in is reported', () {
      final specs = [
        entry(
          0,
          SpecPackService.specKey('A', 'x.yaml'),
          'X',
          'Acme',
          yaml: 'bundled X',
        ),
      ];
      expect(builtInSpecsShadowedByPack(specs, 'A'), isEmpty);
      expect(
        builtInSpecsShadowedByPack(specs, 'A', bundledYamls: {'bundled X'}),
        ['X (Acme)'],
      );
    });

    test('a changed copy after a verbatim one is reported too', () {
      // Pack A is the bundle's copy of X, then pack B overrides X. Both
      // replace the built-in. Before, B's real override vanished from the
      // report because the only entry naming X's identity was A's.
      final specs = [
        entry(
          0,
          SpecPackService.specKey('A', 'x.yaml'),
          'X',
          'Acme',
          yaml: 'bundled X',
        ),
        entry(
          1,
          SpecPackService.specKey('B', 'x.yaml'),
          'X',
          'Acme',
          yaml: 'changed X',
        ),
      ];
      const bundled = {'bundled X'};
      expect(builtInSpecsShadowedByPack(specs, 'A', bundledYamls: bundled), [
        'X (Acme)',
      ]);
      expect(builtInSpecsShadowedByPack(specs, 'B', bundledYamls: bundled), [
        'X (Acme)',
      ]);
    });
  });

  group('packShadowedBuiltInsProvider on the production codec', () {
    late final bool rustReady;
    setUpAll(() async => rustReady = await initHostRustLib());

    String spec(String name, {String category = 'light'}) =>
        '''
device:
  name: "$name"
  manufacturer: "Acme"
  manufacturer_status: "active"
  protocol: "ble"
  category: "$category"
  identification:
    local_name_prefix: "ACME_"
services:
  - uuid: "0000fff0-0000-1000-8000-00805f9b34fb"
    name: "Control"
    characteristics:
      - uuid: "0000fff1-0000-1000-8000-00805f9b34fb"
        name: "Command"
        properties: ["write"]
''';

    Future<List<String>> shadowedBy(
      String pack,
      Map<String, String> packs,
    ) async {
      final c = ProviderContainer(
        overrides: [
          specCodecProvider.overrideWithValue(RealSpecCodec()),
          bundledDeviceSpecsProvider.overrideWith(
            (ref) => {'vendor/x.yaml': spec('Widget')},
          ),
          cachedSpecPacksProvider.overrideWith((ref) => packs),
        ],
      );
      addTearDown(c.dispose);
      return c.read(packShadowedBuiltInsProvider(pack).future);
    }

    test('a verbatim pack copy is reported, and loaded once', () async {
      if (!rustReady) {
        markTestSkipped('Rust lib not loaded');
        return;
      }
      final packs = {SpecPackService.specKey('A', 'x.yaml'): spec('Widget')};
      expect(await shadowedBy('A', packs), ['Widget (Acme)']);
    });

    test('pack A verbatim then pack B changed: both are reported', () async {
      if (!rustReady) {
        markTestSkipped('Rust lib not loaded');
        return;
      }
      final packs = {
        SpecPackService.specKey('A', 'x.yaml'): spec('Widget'),
        SpecPackService.specKey('B', 'x.yaml'): spec(
          'Widget',
          category: 'sensor',
        ),
      };
      expect(await shadowedBy('A', packs), ['Widget (Acme)']);
      expect(await shadowedBy('B', packs), ['Widget (Acme)']);
    });
  });
}
