// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// The Wi-Fi setup guide: which devices it lists, which facts it will put
// beside a route, and — over the vendored catalogue — what every spec that
// declares a guided Wi-Fi setup route actually gets.

import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/providers/device_spec_provider.dart';
import 'package:liberated_bread_mobile/providers/spec_codec_provider.dart';
import 'package:liberated_bread_mobile/providers/wifi_setup_guide_provider.dart';
import 'package:liberated_bread_mobile/services/real_spec_codec.dart';
import 'package:liberated_bread_mobile/services/spec_codec.dart';

import '../helpers/host_rust_lib.dart';
import '../services/spec_catalogue_golden_test.dart' show bundledSpecs;

SoftApProfileDto _profile({
  String type = 'softap_http',
  String prefix = 'WLED-AP',
  String? gateway = '4.3.2.1',
  List<int> ports = const [80],
  bool? open = false,
  String? passphrase,
  String? encryption,
}) => SoftApProfileDto(
  specName: 'Thing',
  methodType: type,
  ssidPrefix: prefix,
  ssidExamples: const [],
  openNetwork: open,
  gatewayIp: gateway,
  ports: Uint16List.fromList(ports),
  passphraseSource: passphrase,
  credentialEncryption: encryption,
);

WifiSetupRoute _route(String type, {SoftApProfileDto? profile}) =>
    WifiSetupRoute(methodType: type, profile: profile);

SetupMethodDto _method(
  String type, {
  String? name,
  List<String> steps = const [],
  List<SetupStageDto> stages = const [],
}) => SetupMethodDto(
  methodType: type,
  name: name,
  steps: [for (final s in steps) SetupStepDto(action: s, actor: 'user')],
  stages: stages,
  troubleshooting: const [],
);

SetupStageDto _stage(String type, List<String> steps) => SetupStageDto(
  methodType: type,
  steps: [for (final s in steps) SetupStepDto(action: s, actor: 'user')],
  troubleshooting: const [],
);

void main() {
  group('the setup page button', () {
    test('a web port on a literal address gets one', () {
      expect(
        _route('softap_http', profile: _profile()).setupPage,
        Uri.parse('http://4.3.2.1/'),
      );
      expect(
        _route('softap_http', profile: _profile(ports: const [])).setupPage,
        Uri.parse('http://4.3.2.1/'),
        reason: 'no port stated: a setup page is on 80',
      );
      expect(
        _route('softap_http', profile: _profile(ports: const [443])).setupPage,
        Uri.parse('https://4.3.2.1/'),
      );
    });

    test('a conversation that is not a web page gets none', () {
      // TP-Link files its own cipher on TCP 9999 under softap_http.
      expect(
        _route('softap_http', profile: _profile(ports: const [9999])).setupPage,
        isNull,
      );
      // Aqara's HTTPS endpoint on 4567 has no page behind it.
      expect(
        _route('softap_http', profile: _profile(ports: const [4567])).setupPage,
        isNull,
      );
      // An enciphered hand-over is the maker app's API, not a form.
      expect(
        _route(
          'softap_http',
          profile: _profile(encryption: 'AES/CTR/NoPadding'),
        ).setupPage,
        isNull,
      );
      // The same address under another mechanism is not a page either.
      expect(
        _route('softap_udp', profile: _profile(type: 'softap_udp')).setupPage,
        isNull,
      );
    });

    test('an address that is prose, a name or missing gets none', () {
      for (final gateway in [
        '192.168.5.1 (default; unverified)',
        'devices.dyson.net',
        '',
        null,
        'fe80::1',
      ]) {
        expect(
          _route('softap_http', profile: _profile(gateway: gateway)).setupPage,
          isNull,
          reason: '$gateway',
        );
      }
      expect(_route('softap_http').setupPage, isNull, reason: 'no profile');
    });
  });

  test('unencrypted is something the spec says, never an inference', () {
    expect(
      _route(
        'softap_http',
        profile: _profile(encryption: ' None '),
      ).handoverIsUnencrypted,
      isTrue,
    );
    for (final stated in ['AES/CTR/NoPadding', 'TLS with a pinned CA', null]) {
      expect(
        _route(
          'softap_http',
          profile: _profile(encryption: stated),
        ).handoverIsUnencrypted,
        isFalse,
        reason: '$stated',
      );
    }
    expect(_route('smartconfig').handoverIsUnencrypted, isFalse);
  });

  group('guidedRoutesOf', () {
    test('keeps guided Wi-Fi routes and drops the rest, in order', () {
      final routes = guidedRoutesOf(
        SetupInstructionsDto(
          methods: [
            _method('ble_provisioning', steps: ['Over Bluetooth']),
            _method('softap_http', name: 'Captive portal', steps: ['Join']),
            _method('softap_soap', steps: ['The app drives this one']),
            _method('wps', steps: ['Press the button']),
            _method('cloud_account', steps: ['Sign in']),
            _method('smartconfig', steps: ['Use the app']),
          ],
        ),
      );
      expect(routes.map((r) => r.methodType), [
        'softap_http',
        'wps',
        'smartconfig',
      ]);
      expect(routes.first.name, 'Captive portal');
    });

    test('a named phase told twice in different words is still one', () {
      SetupStageDto onto(List<String> steps) => SetupStageDto(
        name: 'Charger onto Wi-Fi',
        methodType: 'softap_http',
        steps: [for (final s in steps) SetupStepDto(action: s, actor: 'user')],
        troubleshooting: const [],
      );
      final routes = guidedRoutesOf(
        SetupInstructionsDto(
          methods: [
            _method(
              'none',
              stages: [
                onto(['Power-cycle', 'Join', 'Open']),
              ],
            ),
            _method(
              'none',
              stages: [
                onto(['Power-cycle, join and open']),
              ],
            ),
          ],
        ),
      );
      expect(routes, hasLength(1));
      expect(routes.single.steps, hasLength(3), reason: 'the full telling');
    });

    test('a Wi-Fi stage of a staged route is a route; repeats collapse', () {
      // The JuiceBox shape: three routes, each opening with the same stage.
      final onto = _stage('softap_http', [
        'Join JuiceBox-###',
        'Open the page',
      ]);
      final routes = guidedRoutesOf(
        SetupInstructionsDto(
          methods: [
            _method(
              'none',
              name: 'DNS route',
              stages: [
                onto,
                _stage('wired', ['Point DNS at the Mac']),
              ],
            ),
            _method('none', name: 'Router route', stages: [onto]),
            _method('none', name: 'Third', stages: [onto]),
          ],
        ),
      );
      expect(routes, hasLength(1));
      expect(routes.single.methodType, 'softap_http');
      expect(routes.single.steps.map((s) => s.action), [
        'Join JuiceBox-###',
        'Open the page',
      ]);
    });
  });

  group('profilesForRoutes', () {
    test('one distinct network of a mechanism serves every such route', () {
      final network = _profile(passphrase: 'GoElectric');
      final joined = profilesForRoutes(
        [_route('softap_http'), _route('softap_http'), _route('wps')],
        // The same network, declared on each of three stages.
        [network, _profile(passphrase: 'GoElectric'), network],
      );
      expect(joined[0].profile?.passphraseSource, 'GoElectric');
      expect(joined[1].profile?.passphraseSource, 'GoElectric');
      expect(joined[2].profile, isNull, reason: 'WPS has no setup network');
    });

    test('as many networks as routes pair off in order', () {
      final joined = profilesForRoutes(
        [_route('softap_http'), _route('softap_http')],
        [
          _profile(prefix: 'Rachio', gateway: null),
          _profile(prefix: 'Rachio', gateway: '192.168.10.1'),
        ],
      );
      expect(joined[0].profile?.gatewayIp, isNull);
      expect(joined[1].profile?.gatewayIp, '192.168.10.1');
    });

    test('a count that cannot be paired leaves the facts off', () {
      final joined = profilesForRoutes(
        [_route('softap_http'), _route('softap_http'), _route('softap_http')],
        [_profile(prefix: 'A'), _profile(prefix: 'B')],
      );
      expect(joined.map((r) => r.profile), [null, null, null]);
    });

    test('a profile of another mechanism is never borrowed', () {
      final joined = profilesForRoutes(
        [_route('softap_http')],
        [_profile(type: 'softap_udp')],
      );
      expect(joined.single.profile, isNull);
    });
  });

  group('over the vendored catalogue', () {
    TestWidgetsFlutterBinding.ensureInitialized();

    late Map<String, WifiSetupGuideEntry> guide;
    var loaded = false;

    setUpAll(() async {
      if (!await initHostRustLib()) return;
      final specs = await bundledSpecs();
      final c = ProviderContainer(
        overrides: [
          specCodecProvider.overrideWithValue(RealSpecCodec()),
          deviceSpecsProvider.overrideWith((ref) => specs),
        ],
      );
      addTearDown(c.dispose);
      guide = {
        for (final e in await c.read(wifiSetupGuideProvider.future))
          e.deviceName: e,
      };
      loaded = true;
    });

    /// The first route of [type] for the device whose name contains [name].
    WifiSetupRoute route(String name, String type) {
      final entry = guide.entries.firstWhere(
        (e) => e.key.toLowerCase().contains(name.toLowerCase()),
        orElse: () => fail('no guide entry matching "$name": ${guide.keys}'),
      );
      return entry.value.routes.firstWhere(
        (r) => r.methodType == type,
        orElse: () => fail(
          '${entry.key} has no $type route: '
          '${entry.value.routes.map((r) => r.methodType)}',
        ),
      );
    }

    test('every guided mechanism the catalogue uses is in the guide', () {
      if (!loaded) {
        markTestSkipped('Rust lib not loaded');
        return;
      }
      final byType = <String, int>{};
      for (final entry in guide.values) {
        for (final type in {for (final r in entry.routes) r.methodType}) {
          byType[type] = (byType[type] ?? 0) + 1;
        }
      }
      // Floors, not exact counts: a new spec upstream must not fail this.
      expect(byType['softap_http'], greaterThanOrEqualTo(17));
      expect(byType['smartconfig'], greaterThanOrEqualTo(2));
      expect(byType['softap_mqtt'], greaterThanOrEqualTo(1));
      expect(byType['wps'], greaterThanOrEqualTo(1));
    });

    test('the families the app adopts itself are not in the guide', () {
      if (!loaded) {
        markTestSkipped('Rust lib not loaded');
        return;
      }
      for (final entry in guide.values) {
        expect(
          entry.routes.map((r) => r.methodType),
          isNot(contains('softap_soap')),
          reason: entry.deviceName,
        );
      }
      expect(
        guide.keys.where((n) => n.toLowerCase().contains('lifx')),
        isEmpty,
        reason: 'LIFX is adopted in the app, one section up',
      );
    });

    test('WLED: network, published passphrase, page, and the warning', () {
      if (!loaded) {
        markTestSkipped('Rust lib not loaded');
        return;
      }
      final wled = route('wled', 'softap_http');
      expect(wled.profile?.ssidPrefix, 'WLED-AP');
      expect(wled.profile?.passphraseSource, contains('wled1234'));
      expect(wled.setupPage, Uri.parse('http://4.3.2.1/'));
      expect(wled.handoverIsUnencrypted, isTrue);
      expect(wled.steps, isNotEmpty);
    });

    test('JuiceBox: one route out of three stages, with its passphrase', () {
      if (!loaded) {
        markTestSkipped('Rust lib not loaded');
        return;
      }
      final entry = guide.entries
          .firstWhere((e) => e.key.toLowerCase().contains('juicebox'))
          .value;
      final http = entry.routes.where((r) => r.methodType == 'softap_http');
      expect(http, hasLength(1));
      expect(http.single.profile?.passphraseSource, contains('GoElectric'));
      expect(http.single.setupPage, Uri.parse('http://10.10.10.1/'));
    });

    test('a non-web softap_http conversation gets no page button', () {
      if (!loaded) {
        markTestSkipped('Rust lib not loaded');
        return;
      }
      // TCP 9999, TP-Link's own cipher.
      final kasa = route('kasa', 'softap_http');
      expect(kasa.profile?.ssidPrefix, startsWith('TP-LINK'));
      expect(kasa.setupPage, isNull);
      // A gateway written as prose.
      expect(route('aqara', 'softap_http').setupPage, isNull);
      // Neither Rachio generation serves a page: one is pinned TLS to a
      // name, the other a Curve25519 session.
      final rachio = guide.entries
          .firstWhere((e) => e.key.toLowerCase().contains('rachio'))
          .value;
      expect(rachio.routes.map((r) => r.setupPage), everyElement(isNull));
    });

    test('no guided route claims an unencrypted hand-over the spec does '
        'not state', () {
      if (!loaded) {
        markTestSkipped('Rust lib not loaded');
        return;
      }
      final claimed = [
        for (final entry in guide.values)
          for (final r in entry.routes)
            if (r.handoverIsUnencrypted) entry.deviceName,
      ];
      expect(claimed, isNotEmpty);
      for (final name in claimed) {
        final entry = guide[name]!;
        expect(
          entry.profiles.any(
            (p) => p.credentialEncryption?.trim().toLowerCase() == 'none',
          ),
          isTrue,
          reason: name,
        );
      }
    });

    test('a route with no setup network has steps to follow instead', () {
      if (!loaded) {
        markTestSkipped('Rust lib not loaded');
        return;
      }
      for (final entry in guide.values) {
        for (final r in entry.routes) {
          if (r.profile != null) continue;
          expect(
            r.steps.isNotEmpty || (r.description ?? '').trim().isNotEmpty,
            isTrue,
            reason:
                '${entry.deviceName} ${r.methodType} would be an empty card',
          );
        }
      }
    });
  });
}
