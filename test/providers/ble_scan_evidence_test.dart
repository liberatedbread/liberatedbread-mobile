// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// The device screen held against the scan list, over the real catalogue.
//
// The list knows a device by everything it advertises. A connection shows only
// its GATT table, and matching used to go by that and the name alone: 31 kinds
// of device the list named correctly opened on an empty screen when their name
// had not been heard yet, and an attic fan opened as a grow light. So: what the
// list names, the screen opens.
//
// And the other way round, that what was heard never does harm. Which services
// a unit advertises is often not on record, and dozens of types are built on
// the same few serial modules.
//
// Needs the host-target Rust library; skipped without it.
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/models/ble_advertisement.dart';
import 'package:liberated_bread_mobile/models/iot_device.dart';
import 'package:liberated_bread_mobile/providers/ble_advertisement_provider.dart';
import 'package:liberated_bread_mobile/providers/device_spec_match_provider.dart';
import 'package:liberated_bread_mobile/providers/saved_device_provider.dart';
import 'package:liberated_bread_mobile/providers/scan_match_provider.dart';
import 'package:liberated_bread_mobile/services/spec_codec.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers/catalogue_units.dart';
import '../helpers/host_rust_lib.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late final bool rustReady;
  setUpAll(() async => rustReady = await initHostRustLib());

  Future<ProviderContainer> container() async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final c = ProviderContainer(
      overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
    );
    addTearDown(c.dispose);
    await c.read(specIdentitiesProvider.future);
    return c;
  }

  /// Hold an autoDispose entry just long enough to have its answer.
  Future<T> ask<T>(
    ProviderContainer c,
    AutoDisposeFutureProvider<T> provider,
  ) async {
    final held = c.listen(provider, (_, _) {});
    try {
      return await c.read(provider.future);
    } finally {
      held.close();
    }
  }

  /// What [unit] is taken for once it has connected and shows [spec]'s
  /// services: the type it opens as, or each the user is asked to choose from.
  Future<List<String>> offeredFor(
    ProviderContainer c,
    IoTDevice unit,
    CatalogueSpec spec,
  ) async {
    // Or the same device is answered from the last time it was asked about,
    // whatever has been heard since.
    c.invalidate(matchedDeviceSpecProvider);
    final outcome = await ask(
      c,
      matchedDeviceSpecProvider(
        SpecMatchRequest.forServices(
          deviceId: unit.id,
          deviceName: unit.displayName,
          services: gattTableOf(spec),
        ),
      ),
    );
    return [
      if (outcome.chosen case final chosen?) specKeyFor(chosen.spec),
      for (final candidate in outcome.candidates) specKeyFor(candidate.spec),
    ];
  }

  /// Every spec the scan list names a unit of, with that unit, and what the
  /// device screen makes of it once [remember] has been told of the sighting.
  Future<void> expectListAndScreenAgree({
    required bool named,
    required Future<void> Function(ProviderContainer c, IoTDevice unit)
    remember,
  }) async {
    final c = await container();
    final catalogue = await c.read(specCatalogueProvider.future);
    final identityOf = c.read(scanIdentityOfProvider);
    var listed = 0;
    final asked = <String>[];
    final lost = <String>[];
    for (final spec in catalogue.specs) {
      if (spec.gattServiceUuids.isEmpty) continue;
      final unit = unitOf(spec, named: named);
      if (named && unit.name.isEmpty) continue;
      final own = specKeyOf(spec.deviceName, spec.manufacturer);
      final guess = await ask(c, scanGuessProvider(identityOf(unit)));
      if (guess == null ||
          !guess.namesAProduct ||
          specKeyOf(guess.deviceName, guess.manufacturer) != own) {
        continue;
      }
      listed++;
      await remember(c, unit);
      final offered = await offeredFor(c, unit, spec);
      if (!offered.contains(own)) {
        lost.add('$own -> $offered');
      } else if (offered.length > 1) {
        asked.add(own);
      }
    }
    expect(listed, greaterThan(50), reason: 'the sweep found little to try');
    expect(lost, isEmpty);
    // The list goes by one service, where several types turn out to have it.
    expect(asked.length, lessThan(listed / 10), reason: '$asked');
  }

  Future<void> noteSighting(ProviderContainer c, IoTDevice unit) async => c
      .read(bleAdvertisementsProvider)
      .note(unit.id, BleAdvertisement.of(unit));

  for (final named in [true, false]) {
    test('a device the scan list names opens as that device, '
        '${named ? 'its name heard' : 'its name not heard'}', () async {
      if (!rustReady) {
        markTestSkipped('Rust lib not loaded');
        return;
      }
      await expectListAndScreenAgree(named: named, remember: noteSighting);
    });
  }

  for (final named in [true, false]) {
    // Regression: a battery monitor known by its name was asked about with
    // six other types to choose from, or a scale opened as a motorcycle light,
    // because those say they advertise the service it was advertising.
    test('a device is taken for no less by advertising a service of its own, '
        '${named ? 'its name heard' : 'its name not heard'}', () async {
      if (!rustReady) {
        markTestSkipped('Rust lib not loaded');
        return;
      }
      final c = await container();
      final catalogue = await c.read(specCatalogueProvider.future);
      var tried = 0;
      final worse = <String>[];
      for (final spec in catalogue.specs) {
        if (spec.gattServiceUuids.isEmpty) continue;
        final whole = unitOf(spec, named: named);
        if (named && whole.name.isEmpty) continue;
        IoTDevice advertising(List<String> services) => IoTDevice(
          id: whole.id,
          name: whole.name,
          rssi: whole.rssi,
          isConnectable: true,
          discoveredAt: whole.discoveredAt,
          serviceUuids: services,
        );
        final own = specKeyOf(spec.deviceName, spec.manufacturer);
        final silent = await offeredFor(c, advertising(const []), spec);
        if (!silent.contains(own)) continue;
        final telling = tellingServicesOf(spec).toList();
        for (final services in [
          for (final each in telling) [each],
          if (telling.length > 1) telling,
        ]) {
          tried++;
          final unit = advertising(services);
          await noteSighting(c, unit);
          final offered = await offeredFor(c, unit, spec);
          c.invalidate(bleAdvertisementsProvider);
          if (!offered.contains(own) || offered.length > silent.length) {
            worse.add('$own advertising $services -> $offered');
          }
        }
      }
      expect(tried, greaterThan(50), reason: 'the sweep found little to try');
      expect(worse, isEmpty);
    });
  }

  test('and opens as it again from Saved, by what its record kept', () async {
    if (!rustReady) {
      markTestSkipped('Rust lib not loaded');
      return;
    }
    await expectListAndScreenAgree(
      named: false,
      remember: (c, unit) async {
        final notifier = c.read(savedDevicesProvider.notifier);
        await notifier.touch(
          id: unit.id,
          name: unit.displayName,
          seenAt: DateTime(2026),
          advertised: BleAdvertisement.of(unit),
        );
      },
    );
  });

  group('withScanEvidence', () {
    CatalogueSpec spec(
      int index,
      String name, {
      List<String> services = const [],
      List<String> namePrefixes = const [],
    }) => CatalogueSpec(
      index: index,
      key: name,
      yaml: '$name-yaml',
      protocolHandler: null,
      gattServiceUuids: services,
      identity: SpecIdentityDto(
        deviceName: name,
        manufacturer: 'Acme',
        localNamePrefixes: namePrefixes,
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
    );

    ScanMatch claim(
      CatalogueSpec entry, {
      MatchConfidence confidence = MatchConfidence.likely,
      bool byName = false,
      List<String> byServices = const [],
      List<int> byCompanies = const [],
      List<ManufacturerPrefixDto> byPayloads = const [],
      MacPrefixDto? byAddress,
    }) => ScanMatch(
      specIndex: entry.index,
      deviceName: entry.deviceName,
      manufacturer: entry.manufacturer,
      confidence: confidence,
      matchedByNamePrefix: byName,
      matchedServiceUuids: byServices,
      matchedCompanyIds: Uint16List.fromList(byCompanies),
      matchedManufacturerPrefixes: byPayloads,
      matchedMacPrefix: byAddress,
      matchedServiceTypes: const [],
    );

    List<String> top(
      List<SpecMatch> matches, {
      required List<ScanMatch> heard,
      required List<CatalogueSpec> specs,
      required List<String> table,
      String name = '',
    }) {
      final ranked = rankSpecMatches(
        withScanEvidence(
          matches,
          heard: heard,
          specs: specs,
          discoveredUuids: table,
        ),
        discoveredUuids: table,
        deviceName: name,
      );
      return [
        for (final m in topTiedSpecMatches(
          ranked,
          discoveredUuids: table,
          deviceName: name,
        ))
          m.entry.deviceName,
      ];
    }

    test('beats a lone service some other product shares', () {
      // An attic fan: its payload says so, and all its table shows is 00ff,
      // which a grow light uses too.
      final fan = spec(0, 'Fan', services: const ['00ff']);
      final light = spec(1, 'Light', services: const ['00ff']);
      final byService = SpecMatch(
        entry: light,
        matchedByNamePrefix: false,
        confidence: MatchConfidence.strong,
        matchedServiceUuids: const ['ff'],
      );
      expect(
        top(
          [byService],
          heard: [claim(fan, confidence: MatchConfidence.strong)],
          specs: [fan, light],
          table: const ['1800', '00ff'],
        ),
        ['Fan'],
      );
    });

    group('by services the table shows as well', () {
      final monitor = spec(
        0,
        'Monitor',
        services: const ['ffe0'],
        namePrefixes: const ['ANT-'],
      );
      final light = spec(
        1,
        'Light',
        services: const ['ffe0'],
        namePrefixes: const ['LED-'],
      );
      // The light's spec says it advertises ffe0. The monitor's does not say.
      final byTable = SpecMatch(
        entry: light,
        matchedByNamePrefix: false,
        confidence: MatchConfidence.strong,
        matchedServiceUuids: const ['ffe0'],
      );
      final byName = SpecMatch(
        entry: monitor,
        matchedByNamePrefix: true,
        confidence: MatchConfidence.likely,
        matchedServiceUuids: const [],
      );

      test('says nothing more, and leaves it to the name', () {
        expect(
          top(
            [byTable, byName],
            heard: [
              claim(
                light,
                confidence: MatchConfidence.strong,
                byServices: const ['0000FFE0-0000-1000-8000-00805F9B34FB'],
              ),
              claim(monitor, byName: true),
            ],
            specs: [monitor, light],
            table: const ['ffe0'],
            name: 'ANT-1234',
          ),
          ['Monitor'],
        );
      });

      test('nor does an address block a whole chip maker shares', () {
        expect(
          top(
            [byTable, byName],
            heard: [
              claim(
                light,
                confidence: MatchConfidence.strong,
                byServices: const ['ffe0'],
                byAddress: const MacPrefixDto(
                  prefix: 'A4:C1:38',
                  confidence: MacPrefixConfidence.low,
                ),
              ),
            ],
            specs: [monitor, light],
            table: const ['ffe0'],
            name: 'ANT-1234',
          ),
          ['Monitor'],
        );
      });

      test('but one with anything else to go by counts', () {
        final fan = spec(2, 'Fan', services: const ['ffe0']);
        for (final (label, heard) in [
          (
            'a payload',
            claim(
              fan,
              confidence: MatchConfidence.strong,
              byServices: const ['ffe0'],
              byPayloads: [
                ManufacturerPrefixDto(
                  companyId: 961,
                  prefix: Uint8List.fromList(const [1]),
                ),
              ],
            ),
          ),
          (
            'a maker',
            claim(
              fan,
              confidence: MatchConfidence.strong,
              byServices: const ['ffe0'],
              byCompanies: const [961],
            ),
          ),
          (
            'an address of its own',
            claim(
              fan,
              confidence: MatchConfidence.strong,
              byServices: const ['ffe0'],
              byAddress: const MacPrefixDto(
                prefix: 'A4:C1:38',
                confidence: MacPrefixConfidence.high,
              ),
            ),
          ),
          (
            'a service no connection shows',
            claim(
              fan,
              confidence: MatchConfidence.strong,
              byServices: const ['ffe0', 'fe95'],
            ),
          ),
        ]) {
          expect(
            top(
              [byTable],
              heard: [heard],
              specs: [monitor, light, fan],
              table: const ['ffe0'],
            ),
            ['Fan'],
            reason: label,
          );
        }
      });
    });

    test('gives way to the name, where the table bears that out', () {
      final monitor = spec(
        0,
        'Monitor',
        services: const ['ffe0'],
        namePrefixes: const ['ANT-'],
      );
      final light = spec(1, 'Light', services: const ['ffe0']);
      List<String> named(List<String> table) => top(
        const [],
        heard: [
          claim(
            light,
            confidence: MatchConfidence.strong,
            byCompanies: const [961],
            byServices: const ['fe95'],
          ),
          claim(monitor, byName: true),
        ],
        specs: [monitor, light],
        table: table,
        name: 'ANT-1234',
      );
      expect(named(const ['ffe0']), ['Monitor']);
      // With nothing to check a name by, two things agreeing are worth more
      // than a few letters that did.
      expect(named(const []), ['Light']);
    });

    test('gives way to it among equals when there is no table to ask', () {
      final watch = spec(0, 'Watch', services: const ['fee0']);
      final band = spec(1, 'Band', services: const ['fee0']);
      expect(
        top(
          const [],
          heard: [
            claim(
              watch,
              confidence: MatchConfidence.strong,
              byCompanies: const [0x0157],
            ),
            claim(band, confidence: MatchConfidence.strong, byName: true),
          ],
          specs: [watch, band],
          table: const [],
          name: 'Mi Band 7',
        ),
        ['Band'],
      );
    });

    test('is dropped when the table has none of its services', () {
      final lock = spec(0, 'Lock', services: const ['ff00', '180a']);
      expect(
        top(
          const [],
          heard: [claim(lock)],
          specs: [lock],
          table: const ['1800', '180a', '1234'],
        ),
        isEmpty,
        reason: 'Device Information agrees with any claim at all',
      );
    });

    test('leaves out what the list itself will not name', () {
      final maybe = spec(0, 'Maybe', services: const ['ff00']);
      expect(
        top(
          const [],
          heard: [claim(maybe, confidence: MatchConfidence.possible)],
          specs: [maybe],
          table: const ['ff00'],
        ),
        isEmpty,
      );
    });

    test('takes only the strongest claims', () {
      final sure = spec(0, 'Sure', services: const ['ff00']);
      final weak = spec(1, 'Weak', services: const ['ff00', 'ff01']);
      expect(
        top(
          const [],
          heard: [
            claim(sure, confidence: MatchConfidence.strong),
            claim(weak),
          ],
          specs: [sure, weak],
          table: const ['ff00', 'ff01'],
        ),
        ['Sure'],
        reason: 'the list said Sure, however many services Weak has here',
      );
    });

    test('a name that fits one settles a service they all share', () {
      final named = spec(
        0,
        'Named',
        services: const ['ffe0'],
        namePrefixes: const ['TV-'],
      );
      final other = spec(1, 'Other', services: const ['ffe0']);
      expect(
        top(
          [
            for (final (entry, byName) in [(named, true), (other, false)])
              SpecMatch(
                entry: entry,
                matchedByNamePrefix: byName,
                confidence: MatchConfidence.strong,
                matchedServiceUuids: const ['ffe0'],
              ),
          ],
          heard: [
            claim(other, confidence: MatchConfidence.strong),
            claim(named, confidence: MatchConfidence.strong, byName: true),
          ],
          specs: [named, other],
          table: const ['ffe0'],
          name: 'TV-1234',
        ),
        ['Named'],
      );
    });

    test(
      'a whole table of another spec still outweighs one shared service',
      () {
        final tracker = spec(
          0,
          'Tracker',
          services: const ['1802', '1803', 'ffe0'],
        );
        final strip = spec(1, 'Strip', services: const ['ffe0']);
        expect(
          top(
            [
              SpecMatch(
                entry: tracker,
                matchedByNamePrefix: false,
                confidence: MatchConfidence.possible,
                matchedServiceUuids: const [],
              ),
            ],
            heard: [claim(strip)],
            specs: [tracker, strip],
            table: const ['1802', '1803', 'ffe0'],
          ),
          ['Tracker'],
        );
      },
    );
  });
}
