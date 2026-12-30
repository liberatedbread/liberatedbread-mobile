// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/providers/device_spec_provider.dart';
import 'package:liberated_bread_mobile/providers/spec_pack_provider.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('loads bundled example-bulb.yaml', () async {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    final specs = await container.read(deviceSpecsProvider.future);
    expect(
      specs,
      contains('vendor/protocol-specs/device-specs/examples/example-bulb.yaml'),
    );
    expect(
      specs['vendor/protocol-specs/device-specs/examples/example-bulb.yaml'],
      isNotEmpty,
    );
  });

  test(
    'loads a spec that the committed index.json omits, via the temp index',
    () async {
      // The IPP printer spec was added after the branch's index.json was last
      // rebuilt, so a build that read index.json alone never loaded it (its
      // pictogram silently missing). The gitignored index-temp.json, rebuilt from
      // the vendored specs by the run/vendor scripts, restores it.
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final specs = await container.read(deviceSpecsProvider.future);
      expect(
        specs,
        contains(
          'vendor/protocol-specs/device-specs/devices/ipp-network-printer.yaml',
        ),
        reason: 'the temp index must surface specs absent from index.json',
      );
    },
  );

  testWidgets('the catalogue never probes an absent asset, even when the load '
      'outlives the test body', (tester) async {
    // Regression. `rootBundle.loadString` on an absent asset raises through
    // FlutterError, and flutter_test fails the CURRENT test on any such error
    // that surfaces after its body completed — EVEN WHEN application code
    // caught it. index-temp.json is gitignored and therefore absent in any
    // checkout that has not run the vendor scripts, so probing for it by
    // loading was a race: green on a machine where the load resolved in-body,
    // red on CI where it resolved late. It took out two whole-app tests in
    // app_real_ble_path_test.dart that have nothing to do with asset loading.
    //
    // The read is deliberately NOT awaited: leaving the catalogue load in
    // flight as this body returns is precisely the shape that failed, and
    // awaiting it would test nothing.
    final container = ProviderContainer();
    addTearDown(container.dispose);
    unawaited(container.read(deviceSpecsProvider.future));
    await tester.pump();
  });

  test('merges bundled specs with cached remote packs', () async {
    final container = ProviderContainer(
      overrides: [
        cachedSpecPacksProvider.overrideWith(
          (ref) async => {'pack:Acme/bulb.yaml': 'device_name: Remote Bulb'},
        ),
      ],
    );
    addTearDown(container.dispose);

    final specs = await container.read(deviceSpecsProvider.future);
    // Bundled asset is still present as a fallback...
    expect(
      specs,
      contains('vendor/protocol-specs/device-specs/examples/example-bulb.yaml'),
    );
    // ...alongside the namespaced remote spec.
    expect(specs['pack:Acme/bulb.yaml'], 'device_name: Remote Bulb');
  });

  test('bundled and remote key spaces cannot collide', () async {
    // The bundled keys moved from `assets/device_specs/...` to
    // `vendor/protocol-specs/...` when the app stopped copying the subtree.
    // Remote packs merge into the SAME map via addAll, so if the two namespaces
    // ever overlapped a pack could silently shadow a bundled spec, or be
    // shadowed by one. Neither is visible at runtime -- you would just get the
    // wrong YAML for a device -- so pin the invariant rather than trusting the
    // prefixes to stay different by luck.
    final container = ProviderContainer(
      overrides: [
        cachedSpecPacksProvider.overrideWith(
          (ref) async => {'pack:Acme/bulb.yaml': 'device_name: Remote Bulb'},
        ),
      ],
    );
    addTearDown(container.dispose);

    final specs = await container.read(deviceSpecsProvider.future);
    final bundled = specs.keys.where((k) => !k.startsWith('pack:')).toList();
    final remote = specs.keys.where((k) => k.startsWith('pack:')).toList();

    expect(bundled, isNotEmpty);
    expect(remote, ['pack:Acme/bulb.yaml']);
    for (final key in bundled) {
      expect(
        key,
        startsWith('$specsRoot/'),
        reason: 'every bundled spec must be keyed by its subtree asset path',
      );
    }
  });

  test('a remote pack is not dropped by the bundled loader', () async {
    // The bundled half swallows its own per-file errors. Make sure that
    // swallowing cannot take the remote half with it: even when NO bundled spec
    // resolves, an installed pack must still reach the catalogue.
    final container = ProviderContainer(
      overrides: [
        cachedSpecPacksProvider.overrideWith(
          (ref) async => {
            'pack:Acme/one.yaml': 'device_name: One',
            'pack:Acme/two.yaml': 'device_name: Two',
          },
        ),
      ],
    );
    addTearDown(container.dispose);

    final specs = await container.read(deviceSpecsProvider.future);
    expect(specs['pack:Acme/one.yaml'], 'device_name: One');
    expect(specs['pack:Acme/two.yaml'], 'device_name: Two');
  });

  group('a pack carrying the bundled specs verbatim', () {
    test('withoutBundledDuplicates drops only the bundled copy of an '
        'identical spec', () {
      final merged = withoutBundledDuplicates(
        bundled: {'vendor/a.yaml': 'A', 'vendor/b.yaml': 'B'},
        packs: {'pack:p/a.yaml': 'A', 'pack:p/b.yaml': 'B changed'},
      );
      // A loads once, as the pack's copy (which would have won anyway). B's
      // copies differ: a deliberate override, so both load as before.
      expect(merged, {
        'vendor/b.yaml': 'B',
        'pack:p/a.yaml': 'A',
        'pack:p/b.yaml': 'B changed',
      });
    });

    test('installing the default pack does not double the catalogue', () async {
      // Regression: the default pack IS the upstream catalogue the app
      // bundles, and installing it took the loaded specs from 369 to 737 --
      // every device twice, the startup parse ~3x slower, and a name
      // collision logged for every device.
      final bundledOnly = ProviderContainer();
      addTearDown(bundledOnly.dispose);
      final bundled = await bundledOnly.read(bundledDeviceSpecsProvider.future);
      expect(bundled.length, greaterThan(100));

      // The pack: every bundled spec under a pack key, plus one changed copy
      // and one device the bundle does not have.
      final firstKey = bundled.keys.first;
      final pack = {
        for (final MapEntry(:key, :value) in bundled.entries)
          'pack:default/${key.replaceAll('/', '_')}': value,
        'pack:default/changed.yaml': '${bundled[firstKey]}\n# fixed upstream\n',
        'pack:default/new-device.yaml': 'device_name: Brand New',
      };
      final container = ProviderContainer(
        overrides: [cachedSpecPacksProvider.overrideWith((ref) async => pack)],
      );
      addTearDown(container.dispose);

      final specs = await container.read(deviceSpecsProvider.future);
      // Every bundled spec once (as the pack's copy), plus the changed copy
      // and the new device: NOT 2 x bundled + 2.
      expect(specs, hasLength(bundled.length + 2));
      expect(specs.keys.where((k) => !k.startsWith('pack:')), isEmpty);
    });
  });

  test('bundled specs survive when remote packs fail to load', () async {
    final container = ProviderContainer(
      overrides: [
        // Simulate the cached-pack provider itself yielding nothing (its own
        // errors are swallowed to {} in production).
        cachedSpecPacksProvider.overrideWith((ref) async => const {}),
      ],
    );
    addTearDown(container.dispose);

    final specs = await container.read(deviceSpecsProvider.future);
    expect(
      specs,
      contains('vendor/protocol-specs/device-specs/examples/example-bulb.yaml'),
    );
  });
}
