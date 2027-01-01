// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// What a connected device's characteristics say about which type it is.
//
// This suite matches every fixture against the whole vendored catalogue, so its
// running time grows with the catalogue. Give it a generous ceiling rather than
// the 30-second default, which the catalogue had nearly reached.
@Timeout(Duration(minutes: 2))
library;

import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/models/ble_discovered_service.dart';
import 'package:liberated_bread_mobile/providers/device_spec_match_provider.dart';
import 'package:liberated_bread_mobile/providers/saved_device_provider.dart';
import 'package:liberated_bread_mobile/providers/spec_codec_provider.dart';
import 'package:liberated_bread_mobile/services/spec_codec.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers/catalogue_units.dart';
import '../helpers/container.dart';
import '../helpers/host_rust_lib.dart';

GattCharacteristicDto _declares(String service, String uuid, String can) =>
    GattCharacteristicDto(
      serviceUuid: service,
      uuid: uuid,
      canRead: can.contains('r'),
      canWrite: can.contains('w'),
      canNotify: can.contains('n'),
    );

FoundCharacteristic _found(String service, String uuid, String can) => (
  service: service,
  uuid: uuid,
  read: can.contains('r'),
  write: can.contains('w'),
  notify: can.contains('n'),
);

SpecMatch _match(
  int index,
  List<GattCharacteristicDto> characteristics, {
  bool named = false,
  List<String> matched = const ['ff00'],
}) => SpecMatch(
  entry: CatalogueSpec(
    index: index,
    key: '$index',
    yaml: '',
    protocolHandler: null,
    gattServiceUuids: {for (final c in characteristics) c.serviceUuid}.toList(),
    gattCharacteristics: characteristics,
    identity: SpecIdentityDto(
      deviceName: 'Type $index',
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
  ),
  matchedByNamePrefix: named,
  confidence: matched.isEmpty ? MatchConfidence.likely : MatchConfidence.strong,
  matchedServiceUuids: matched,
);

/// The best of [matches] for a device with [found], in a catalogue that has the
/// types in [unmatched] too.
List<int> _best(
  List<SpecMatch> matches,
  List<FoundCharacteristic> found, {
  List<SpecMatch> unmatched = const [],
}) {
  final ranked = rankConnectedMatches(
    matches,
    discoveredUuids: {for (final c in found) c.service}.toList(),
    characteristics: found,
    catalogue: [
      for (final m in [...matches, ...unmatched]) m.entry,
    ],
  );
  return [for (final m in ranked.best) m.entry.index];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('a service many types share', () {
    // ff01 to ff06, as a thermometer has it.
    final thermometer = _match(0, [
      for (var i = 1; i <= 6; i++) _declares('ff00', 'ff0$i', 'rwn'),
    ]);
    final pillBox = _match(1, const [], named: true, matched: const []);

    test('is no match when it holds none of what the spec declares', () {
      expect(_best([thermometer], [_found('ff00', 'ff11', 'w')]), isEmpty);
    });

    test('nor when what it holds cannot do what the spec says', () {
      final listens = _match(0, [_declares('ff00', 'ff01', 'n')]);
      expect(_best([listens], [_found('ff00', 'ff01', 'w')]), isEmpty);
      expect(_best([listens], [_found('ff00', 'ff01', 'rn')]), [0]);
    });

    test('loses to the name when it holds only some of it', () {
      final found = [_found('ff00', 'ff01', 'n'), _found('ff00', 'ff02', 'w')];
      expect(_best([thermometer, pillBox], found), [1]);
      // With nothing better to go on, it is still offered.
      expect(_best([thermometer], found), [0]);
    });

    test('goes to the only type that accounts for all of it', () {
      final whole = _match(2, [
        _declares('ff00', 'ff01', 'n'),
        _declares('ff00', 'ff0a', 'w'),
      ]);
      final found = [_found('ff00', 'ff01', 'n'), _found('ff00', 'ff0a', 'w')];
      expect(_best([thermometer, whole], found), [2]);
      // Unless one known only by a name not heard yet has the same table.
      final scale = _match(3, whole.entry.gattCharacteristics);
      expect(
        _best([thermometer, whole], found, unmatched: [scale]),
        unorderedEquals([0, 2]),
      );
    });

    test('is asked about when the whole one accounts for less', () {
      // Five of six is likelier to be that type on older firmware than a type
      // that asks for one characteristic and nothing else.
      final slight = _match(2, [_declares('ff00', 'ff01', 'n')]);
      final found = [
        for (var i = 1; i <= 5; i++) _found('ff00', 'ff0$i', 'rwn'),
      ];
      expect(_best([thermometer, slight], found), unorderedEquals([0, 2]));
    });

    test('is asked about when two types fit in full', () {
      final one = _match(2, [_declares('ff00', 'ff01', 'n')]);
      final two = _match(3, [
        _declares('ff00', 'ff01', 'n'),
        _declares('ff00', 'ff02', 'w'),
      ]);
      final found = [_found('ff00', 'ff01', 'n'), _found('ff00', 'ff02', 'w')];
      expect(_best([one, two], found), unorderedEquals([2, 3]));
    });

    test('is asked about when the one left leaves much unaccounted for', () {
      // An InMotion wheel with no name, and a light that wants one of its
      // characteristics.
      final light = _match(2, [_declares('ff00', 'ff01', 'n')]);
      final scale = _match(3, [_declares('ff00', 'ff99', 'n')]);
      final found = [_found('ff00', 'ff01', 'n'), _found('ff00', 'ff07', 'w')];
      expect(_best([light, scale], found), unorderedEquals([2, 3]));
      expect(_best([light, scale], found.sublist(0, 1)), [2]);
    });

    test('says nothing when discovery found no characteristics', () {
      expect(withCharacteristicEvidence([thermometer], const []), [
        thermometer,
      ]);
    });
  });

  // Every type in the catalogue, as a unit that has exactly what its spec
  // says. Asked twice: by its services, as before, and by what is in them.
  for (final named in [true, false]) {
    test('no type is lost by its characteristics, and fewer are asked about, '
        '${named ? 'its name heard' : 'its name not heard'}', () async {
      if (!await initHostRustLib()) {
        markTestSkipped('Rust lib not loaded');
        return;
      }
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final c = testContainer([
        sharedPreferencesProvider.overrideWithValue(prefs),
      ]);
      final catalogue = await c.read(specCatalogueProvider.future);

      Future<List<String>> offered(
        CatalogueSpec spec,
        List<BleDiscoveredService> table,
      ) async {
        final request = SpecMatchRequest.forServices(
          deviceId: 'unit-${spec.index}',
          deviceName: named ? nameOfUnit(spec.identity) : '',
          services: table,
        );
        final provider = matchedDeviceSpecProvider(request);
        final held = c.listen(provider, (_, _) {});
        final outcome = await c.read(provider.future);
        held.close();
        return [
          if (outcome.chosen case final chosen?) specKeyFor(chosen.spec),
          for (final other in outcome.candidates) specKeyFor(other.spec),
        ];
      }

      var tried = 0, askedBefore = 0, askedNow = 0, right = 0, wasRight = 0;
      final lost = <String>[], misled = <String>[];
      for (final spec in catalogue.specs) {
        if (spec.gattCharacteristics.isEmpty) continue;
        if (named && nameOfUnit(spec.identity).isEmpty) continue;
        tried++;
        final own = specKeyOf(spec.deviceName, spec.manufacturer);
        final table = gattTableOf(spec);
        final before = await offered(
          spec,
          gattTableOf(spec, characteristics: false),
        );
        final now = await offered(spec, table);
        // A unit that holds nothing but standard services, and is not heard to
        // say who it is, could be anyone's. It is shown by the standard,
        // whatever products are specified the same.
        if (!named && now.isEmpty) {
          final standard = await c.read(
            standardServicesProvider(
              standardServicesKey(table.map((s) => s.uuid)),
            ).future,
          );
          if (isStandardDevice(foundCharacteristicsOf(table), standard)) {
            continue;
          }
        }
        // Its own firmware: one with more in a service than the spec knows of,
        // one with less.
        final more = await offered(spec, [
          for (final s in table)
            BleDiscoveredService(
              uuid: s.uuid,
              characteristics: [
                ...s.characteristics,
                if (s.characteristics.isNotEmpty)
                  const BleDiscoveredCharacteristic(
                    uuid: '7a0b',
                    canRead: true,
                    canWrite: false,
                    canNotify: false,
                  ),
              ],
            ),
        ]);
        final less = await offered(spec, [
          for (final s in table)
            BleDiscoveredService(
              uuid: s.uuid,
              characteristics: s.characteristics.length < 2
                  ? s.characteristics
                  : s.characteristics.sublist(1),
            ),
        ]);
        for (final (what, answer) in [
          ('as declared', now),
          ('with more', more),
          ('with less', less),
        ]) {
          if (before.contains(own) && !answer.contains(own)) {
            lost.add('$own $what -> $answer');
          }
          // Asked before, and now opened as something it is not.
          if (before.length > 1 && answer.length == 1 && answer.single != own) {
            misled.add('$own $what -> $answer');
          }
        }
        if (before.length > 1) askedBefore++;
        if (now.length > 1) askedNow++;
        if (before.length == 1 && before.single == own) wasRight++;
        if (now.length == 1 && now.single == own) right++;
      }
      expect(tried, greaterThan(50));
      expect(lost, isEmpty);
      expect(misled, isEmpty);
      expect(askedNow, lessThanOrEqualTo(askedBefore));
      expect(right, greaterThanOrEqualTo(wasRight));
    });
  }
}
