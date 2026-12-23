// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// The services on the internet, which demo mode has none of. Each has its own
// words for a server it cannot reach, and most of those blame the user's
// connection. In demo mode there is nothing wrong with it.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/core/error_text.dart';
import 'package:liberated_bread_mobile/core/geo.dart';
import 'package:liberated_bread_mobile/demo/demo.dart';
import 'package:liberated_bread_mobile/demo/demo_network.dart';
import 'package:liberated_bread_mobile/models/radio_profile.dart';
import 'package:liberated_bread_mobile/providers/ha_provider.dart';
import 'package:liberated_bread_mobile/providers/radio_source_settings_provider.dart';
import 'package:liberated_bread_mobile/providers/radio_suggestion_provider.dart';
import 'package:liberated_bread_mobile/providers/spec_pack_provider.dart';
import 'package:liberated_bread_mobile/services/casambi_cloud_service.dart';
import 'package:liberated_bread_mobile/services/channel_suggestion_service.dart';
import 'package:liberated_bread_mobile/services/eufy_cloud_service.dart';
import 'package:liberated_bread_mobile/services/irobot_cloud_service.dart';
import 'package:liberated_bread_mobile/src/rust/api/eufy_api.dart';

import '../helpers/demo_mode.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late ProviderContainer app;

  setUp(() {
    demoModeForThisTest();
    app = ProviderContainer(overrides: startDemo());
    addTearDown(app.dispose);
  });

  final services = <String, Future<Object?> Function()>{
    'Home Assistant': () => app
        .read(haApiClientProvider)
        .registerDevice(
          baseUrl: 'http://homeassistant.local:8123',
          token: 'token',
          deviceInfo: const {},
        ),
    'a RepeaterBook token': () =>
        app.read(repeaterBookClientProvider).verifyToken('token'),
    'a spec pack': () => app
        .read(specPackServiceProvider)
        .install('https://packs.example.com/pack.json'),
    'an iRobot account': () => IRobotCloudService().fetchCredentials(
      email: 'someone@example.com',
      password: 'password',
    ),
    'an eufyMake account': () => EufyCloudService(
      seal: (_) async => const EufySealedPassword(
        sealedBase64: 'c2VhbGVk',
        clientPublicKeyHex: '04',
      ),
    ).fetchAccount(email: 'someone@example.com', password: 'password'),
    'a Casambi network': () => CasambiCloudService().fetchNetwork(
      networkId: '0123456789ab',
      password: 'password',
    ),
  };
  for (final MapEntry(key: name, value: ask) in services.entries) {
    test('$name says that it is not available', () async {
      Object? error;
      try {
        await ask();
      } catch (e) {
        error = e;
      }
      expect(error, isNotNull, reason: 'it was asked, and it answered');
      expect(
        friendlyErrorText(
          error!,
          context: 'test',
          fallback: 'Check your Wi-Fi.',
        ),
        notInDemoMode,
      );
    });
  }

  test(
    'a repeater directory says so, and costs the search nothing else',
    () async {
      final result = await app
          .read(channelSuggestionServiceProvider)
          .suggest(
            const SuggestionRequest(
              where: GeoPoint(41.7658, -72.6734),
              radiusKm: 40,
              profile: uv5rProfile,
              enabledSourceIds: {'mygmrs'},
            ),
          );
      expect(
        [for (final failure in result.sourceFailures) failure.message],
        [notInDemoMode],
      );
      expect(result.presets, isNotEmpty);
    },
  );
}
