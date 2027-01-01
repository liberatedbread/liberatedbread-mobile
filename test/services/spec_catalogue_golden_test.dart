// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// The catalogue moved into Rust, and two paths now answer the same questions:
// the handle path ([RustSpecCatalogue], which keeps the parse on the far side
// and returns indices) and the by-value path ([FallbackSpecCatalogue], which
// parses each spec into a DTO and matches over those). The second is what the
// app did before, and what every codec without native handles — the fakes the
// widget suite runs on — still does.
//
// So they must agree, over the real catalogue rather than a fixture: this is
// where a field dropped from the identity projection, or an axis that drifted
// between `match_device_to_spec` and `CatalogueHandle::match_device`, is
// caught. Requires the host-target Rust library; skipped without it.
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/core/hex.dart';
import 'package:liberated_bread_mobile/services/real_spec_codec.dart';
import 'package:liberated_bread_mobile/services/spec_codec.dart';
import 'package:liberated_bread_mobile/src/rust/api/device_api.dart' as rust;
import 'package:liberated_bread_mobile/src/rust/api/spec_handle.dart'
    as handles;

import '../helpers/catalogue_units.dart';
import '../helpers/host_rust_lib.dart';
import '../helpers/vendored_spec.dart';

/// One identity as a comparable string.
///
/// Field by field rather than `==`: the generated `SpecIdentityDto ==`
/// compares its List fields by reference, which no FFI round trip preserves,
/// so it would report every identity unequal.
String identityDigest(SpecIdentityDto i) => [
  i.deviceName,
  i.manufacturer,
  i.category,
  i.pictogram,
  i.adminUrl,
  i.integration,
  i.securityAdvisory?.severity,
  i.securityAdvisory?.summary,
  i.bluezRawAtt,
  i.localNamePrefixes.join(','),
  i.localNames.join(','),
  i.serviceUuids.join(','),
  i.companyIds.join(','),
  [
    for (final p in i.manufacturerDataPrefixes)
      '${p.companyId}:${p.prefix.join('.')}',
  ].join(','),
  [
    for (final m in i.manufacturerDataMasks)
      '${m.companyId}:${m.pattern.join('.')}/${m.mask.join('.')}',
  ].join(','),
  [for (final m in i.macPrefixes) '${m.prefix}:${m.confidence}'].join(','),
  i.mdnsServiceTypes.join(','),
  i.ssdpSearchTargets.join(','),
  i.lanProtocols.join(','),
  i.defaultPort,
  [for (final m in i.nameMatchers) '${m.kind}:${m.value}'].join(','),
  [
    for (final g in i.txtMatchGroups)
      '${g.serviceTypes.join('/')}:'
          '${g.conditions.map((c) => '${c.key}=${c.value}').join('&')}',
  ].join(','),
  i.platformFallbackTypes.join(','),
].join('');

String entryDigest(CatalogueSpec e) => [
  e.key,
  e.protocolHandler,
  e.gattServiceUuids.join(','),
  [
    for (final c in e.gattCharacteristics)
      '${c.serviceUuid}/${c.uuid}/${c.canRead}/${c.canWrite}/${c.canNotify}',
  ].join(','),
  identityDigest(e.identity),
].join('');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late final Map<String, String> specs;
  late final RealSpecCodec codec;

  setUpAll(() async {
    await initHostRustLib();
    specs = await bundledSpecs();
    codec = RealSpecCodec();
  });

  test('the bundle carries a catalogue worth comparing', () async {
    // Guards the rest of this file: every comparison below is vacuous if the
    // build bundled nothing, and a silently empty catalogue is exactly the
    // failure these tests exist to notice.
    expect(specs.length, greaterThan(50));
  });

  test(
    'the handle catalogue and the by-value catalogue see the same specs',
    () async {
      if (skipUnlessRust()) return;
      final handled = await codec.loadCatalogue(specs);
      final byValue = await FallbackSpecCatalogue.load(codec, specs);

      expect(
        handled.specs.length,
        byValue.specs.length,
        reason: 'the two loaders kept a different number of specs',
      );
      expect(
        handled.failures.map((f) => f.key).toList(),
        byValue.failures.map((f) => f.key).toList(),
        reason: 'the two loaders rejected different specs',
      );
      for (var i = 0; i < handled.specs.length; i++) {
        expect(
          entryDigest(handled.specs[i]),
          entryDigest(byValue.specs[i]),
          reason:
              'entry $i (${handled.specs[i].key}) differs between the '
              'handle catalogue and the by-value catalogue',
        );
        expect(handled.specs[i].index, i);
        expect(handled.specs[i].yaml, byValue.specs[i].yaml);
      }
    },
  );

  test('a raw-ATT host claim reaches the identity by either door', () async {
    // Only one vendored spec (the jlx laser meter) declares
    // `host_compatibility`, so the catalogue comparison above hangs its
    // `bluezRawAtt` coverage on that spec staying put — and the Linux router
    // reads it off this identity before connecting. One synthetic spec that
    // declares it, loaded both ways, keeps the check independent of the
    // catalogue.
    if (skipUnlessRust()) return;
    const yaml = '''
device:
  name: "Raw ATT Meter"
  manufacturer: "Test"
  manufacturer_status: "active"
  protocol: "ble"
  identification:
    local_name_prefix: "RAWATT_"
  host_compatibility:
    - stack: bluez
      status: incompatible
      workaround: raw_att
      verification: confirmed
services: []
''';
    final one = {'test/raw-att-meter.yaml': yaml};
    final handled = await codec.loadCatalogue(one);
    final byValue = await FallbackSpecCatalogue.load(codec, one);
    expect(handled.specs.single.identity.bluezRawAtt, isTrue);
    expect(
      entryDigest(byValue.specs.single),
      entryDigest(handled.specs.single),
    );
  });

  test(
    'both catalogues match every spec\'s own device the same way',
    () async {
      if (skipUnlessRust()) return;
      final handled = await codec.loadCatalogue(specs);
      final byValue = await FallbackSpecCatalogue.load(codec, specs);

      // Every spec that declares a name prefix or a service UUID becomes a
      // device that should match it — which is far more matching than any
      // hand-written fixture, and includes the cross-spec collisions (shared
      // platform services, two-letter prefixes) the ranking rules exist for.
      // Every spec is matched through the handle catalogue, which is the one
      // the app uses. The by-value catalogue marshals every DTO across FFI on
      // each call, so it is compared on a spread across the catalogue instead
      // of all of it: that is O(n^2) and was already minutes at 1,070 specs.
      final candidates = [
        for (final entry in handled.specs)
          if (entry.identity.localNamePrefixes.isNotEmpty ||
              entry.identity.serviceUuids.isNotEmpty)
            entry,
      ];
      final stride = max(1, candidates.length ~/ 60);
      final byValueSample = {
        for (var i = 0; i < candidates.length; i += stride) candidates[i].index,
      };
      var devicesTried = 0;
      var byValueTried = 0;
      var dialectsTried = 0;
      for (final entry in candidates) {
        final prefix = entry.identity.localNamePrefixes.firstOrNull;
        final uuids = entry.identity.serviceUuids;
        // A name known only as a pattern cannot be made up here, and without it
        // these are not to match.
        final wantsUnknownName =
            entry.identity.requireNameAndService &&
            nameOfUnit(entry.identity).isEmpty;
        devicesTried++;
        // By its exact name where that is all the spec gives: some need the name
        // and the service both, and an exact name is not one with a serial.
        // A spec named only by a `contains`/`exact` name matcher (Amazon Halo:
        // service fe03 shared across Alexa accessories, plus a contains "Halo"
        // matcher and require_name_and_service) has no prefix and no
        // local_names, so the old fallback fed it "unit-1" — a name its matcher
        // rejects — and the spec failed to match itself, though `nameOfUnit`
        // (and so `wantsUnknownName`) said its name WAS synthesizable. Fall back
        // to that same matcher value so the two agree; only a name known purely
        // as a pattern (regex, which nameOfUnit also skips) stays unsynthesizable
        // and keeps the bare "unit-1".
        final exact = entry.identity.localNames.firstOrNull;
        final matched = entry.identity.nameMatchers
            .where((m) => m.kind != 'regex')
            .map((m) => m.value)
            .firstOrNull;
        final name = prefix != null
            ? '${prefix}unit-1'
            : exact ?? matched ?? 'unit-1';
        final a = await handled.matchDevice(
          deviceName: name,
          serviceUuids: uuids,
        );
        String digest(List<SpecMatch> matches) => [
          for (final m in matches)
            '${m.entry.index}/${m.matchedByNamePrefix}/${m.confidence}/'
                '${m.matchedServiceUuids.join(',')}',
        ].join(' ');
        expect(
          a.any((m) => m.entry.index == entry.index),
          !wantsUnknownName,
          reason: '${entry.key} and its own device',
        );
        if (byValueSample.contains(entry.index)) {
          byValueTried++;
          final b = await byValue.matchDevice(
            deviceName: name,
            serviceUuids: uuids,
          );
          expect(
            digest(a),
            digest(b),
            reason:
                'matching "$name" against ${entry.key} differs between the '
                'handle catalogue and the by-value catalogue',
          );
        }

        // R-073: and in the dialect the APP actually speaks. Specs write the
        // full 128-bit form; flutter_blue_plus reports the shortest one, so a
        // real peripheral exposing a standard service arrives here as "180f"
        // where its spec says "0000180f-0000-1000-8000-00805f9b34fb". Every
        // test before this one fed matching the spec's own spelling back to
        // it, which is the one input that cannot catch a folding bug — and
        // folding on only one side is exactly the defect R-066 was.
        if (uuids.isEmpty) continue;
        final asRadioReportsThem = [for (final u in uuids) normalizeUuid(u)];
        // Nothing to prove when the spec already writes them the short way.
        if (asRadioReportsThem.join('|') == uuids.join('|')) continue;
        dialectsTried++;
        final inRadioDialect = await handled.matchDevice(
          deviceName: name,
          serviceUuids: asRadioReportsThem,
        );
        expect(
          digest(inRadioDialect),
          digest(a),
          reason:
              '${entry.key} matches its own UUIDs but not the shortened form '
              'the radio reports them in',
        );
        if (byValueSample.contains(entry.index)) {
          final byValueDialect = await byValue.matchDevice(
            deviceName: name,
            serviceUuids: asRadioReportsThem,
          );
          expect(
            digest(byValueDialect),
            digest(inRadioDialect),
            reason:
                'the by-value catalogue disagrees with the handle catalogue '
                'on ${entry.key} in the radio dialect',
          );
        }
      }
      expect(devicesTried, greaterThan(50));
      expect(byValueTried, greaterThan(20));
      expect(
        dialectsTried,
        greaterThan(20),
        reason:
            'the radio-dialect check has to actually run on a good share of the '
            'catalogue, or it pins nothing',
      );
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );

  test(
    'specAt returns what loadDeviceSpec returns, and holds the parse',
    () async {
      if (skipUnlessRust()) return;
      final catalogue = await codec.loadCatalogue(specs);
      // A spread across the catalogue rather than all of it: building 200 full
      // DTOs is the cost this whole change exists to avoid paying, and the
      // conversion is the same code for every spec. A fixed number of samples
      // keeps this bounded as the catalogue grows, instead of a fixed stride
      // that runs longer on every refresh.
      final step = max(1, catalogue.specs.length ~/ 24);
      var compared = 0;
      for (var i = 0; i < catalogue.specs.length; i += step) {
        compared++;
        final entry = catalogue.specs[i];
        final viaIndex = await catalogue.specAt(i);
        final viaYaml = await codec.loadDeviceSpec(entry.yaml);
        expect(viaIndex.deviceName, viaYaml.deviceName, reason: entry.key);
        expect(viaIndex.manufacturer, viaYaml.manufacturer, reason: entry.key);
        expect(
          viaIndex.entities.map((e) => e.name).toList(),
          viaYaml.entities.map((e) => e.name).toList(),
          reason: entry.key,
        );
        expect(
          viaIndex.services.map((s) => s.uuid).toList(),
          viaYaml.services.map((s) => s.uuid).toList(),
          reason: entry.key,
        );
      }
      expect(compared, greaterThan(10));
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );

  group('one spec, two doors', () {
    const bulb =
        'vendor/protocol-specs/device-specs/examples/'
        'example-bulb.yaml';
    const service = '0000fff0-0000-1000-8000-00805f9b34fb';
    const statusChar = '0000fff2-0000-1000-8000-00805f9b34fb';

    test(
      'a decode through a handle matches a decode through the YAML',
      () async {
        if (skipUnlessRust()) return;
        final yaml = specs[bulb]!;
        final handle = await handles.loadSpec(yaml: yaml);
        for (final bytes in const [
          [1, 80, 255, 180, 50],
          [0, 0, 0, 0, 0],
          [1, 100, 12, 34, 56],
        ]) {
          final throughHandle = await handle.decodeValue(
            serviceUuid: service,
            charUuid: statusChar,
            bytes: bytes,
          );
          final throughYaml = await rust.decodeValue(
            specYaml: yaml,
            serviceUuid: service,
            charUuid: statusChar,
            // A distinct list instance, so nothing can be served from the
            // codec's per-packet memo.
            bytes: List<int>.of(bytes),
          );
          expect(throughHandle.length, throughYaml.length, reason: '$bytes');
          for (var i = 0; i < throughHandle.length; i++) {
            expect(throughHandle[i].name, throughYaml[i].name);
            expect(throughHandle[i].uintValue, throughYaml[i].uintValue);
            expect(throughHandle[i].intValue, throughYaml[i].intValue);
            expect(throughHandle[i].decodedText, throughYaml[i].decodedText);
            expect(
              throughHandle[i].decodedNumber,
              throughYaml[i].decodedNumber,
            );
          }
        }
      },
    );

    test('the codec decodes the same values once it holds the parse', () async {
      if (skipUnlessRust()) return;
      final yaml = specs[bulb]!;
      // Cold: nothing held, so this one goes by value.
      final cold = await codec.decodeValue(
        specYaml: yaml,
        serviceUuid: service,
        charUuid: statusChar,
        bytes: [1, 80, 255, 180, 50],
      );
      await codec.prepareSpec(yaml);
      final warm = await codec.decodeValue(
        specYaml: yaml,
        serviceUuid: service,
        charUuid: statusChar,
        bytes: [1, 80, 255, 180, 50],
      );
      expect(warm.map((v) => '${v.name}=${v.decodedText}').toList(), [
        for (final v in cold) '${v.name}=${v.decodedText}',
      ]);
      expect(warm, isNotEmpty);
    });

    test('one packet is decoded once however many widgets ask', () async {
      if (skipUnlessRust()) return;
      final yaml = specs[bulb]!;
      // Its own codec, so the memo's bookkeeping is this test's alone.
      final owned = RealSpecCodec();
      await owned.prepareSpec(yaml);
      // The one list instance the BLE layer fans out to every subscriber.
      final packet = [1, 80, 255, 180, 50];
      final readings = await Future.wait([
        for (var i = 0; i < 7; i++)
          owned.decodeValue(
            specYaml: yaml,
            serviceUuid: service,
            charUuid: statusChar,
            bytes: packet,
          ),
      ]);
      expect(
        owned.memoisedPacketCount,
        1,
        reason: 'seven subscribers, one packet, one decode',
      );
      for (var i = 0; i < readings.length; i++) {
        expect(
          readings[i].map((v) => '${v.name}=${v.decodedText}').toList(),
          readings.first.map((v) => '${v.name}=${v.decodedText}').toList(),
        );
        // Each subscriber owns its list: one widget sorting or trimming what
        // it was handed must not reach into another's reading.
        if (i > 0) expect(identical(readings[i], readings.first), isFalse);
      }

      // A different packet is a different decode — the memo remembers, it
      // does not answer for bytes it has not seen.
      await owned.decodeValue(
        specYaml: yaml,
        serviceUuid: service,
        charUuid: statusChar,
        bytes: [0, 0, 0, 0, 0],
      );
      expect(owned.memoisedPacketCount, 2);
    });

    test('a disposed handle refuses to be used again', () async {
      if (skipUnlessRust()) return;
      final handle = await handles.loadSpec(yaml: specs[bulb]!);
      expect(handle.isDisposed, isFalse);
      expect((await handle.dto()).deviceName, isNotEmpty);
      handle.dispose();
      expect(handle.isDisposed, isTrue);
      // Thrown where the pointer is read, so it is a synchronous refusal,
      // not a rejected future — which matters: a caller that never awaits
      // still cannot use a released Arc.
      expect(handle.dto, throwsA(isA<Object>()));
      // Idempotent: a second dispose must not double-release the Arc.
      handle.dispose();
      expect(handle.isDisposed, isTrue);
    });

    test('the codec stops serving a handle its owner disposed', () async {
      if (skipUnlessRust()) return;
      final yaml = specs[bulb]!;
      final owned = RealSpecCodec();
      final handle = await handles.loadSpec(yaml: yaml);
      owned.hold(yaml, handle);
      expect(owned.heldParseCount, 1);
      handle.dispose();
      // The held parse is gone, so this must fall back to the by-value call
      // rather than throwing a use-after-dispose into a sensor tile.
      final decoded = await owned.decodeValue(
        specYaml: yaml,
        serviceUuid: service,
        charUuid: statusChar,
        bytes: [1, 80, 255, 180, 50],
      );
      expect(decoded, isNotEmpty);
      // The disposed parse was dropped rather than served again. This used to
      // assert the held count was zero afterwards, which is a statement about
      // an internal cache and not about the property under test: a miss goes
      // by value and warms a NEW parse for next time, so the count is 0 or 1
      // depending on whether that warm succeeded — and the test only passed
      // at all because of what the tests before it in this file had left
      // behind. Run alone it failed. What matters is that nothing serves a
      // disposed handle, so decode again and require the same answer.
      expect(
        await owned.decodeValue(
          specYaml: yaml,
          serviceUuid: service,
          charUuid: statusChar,
          bytes: [1, 80, 255, 180, 50],
        ),
        decoded,
        reason: 'the replacement parse answers like the one that was disposed',
      );
    });
  });
}
