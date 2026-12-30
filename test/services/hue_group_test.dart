// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// A Hue bridge in a group, from the saved record to what the bridge is sent.
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/core/group_actions.dart';
import 'package:liberated_bread_mobile/core/stop_signal.dart';
import 'package:liberated_bread_mobile/providers/device_group_provider.dart';
import 'package:liberated_bread_mobile/providers/device_spec_match_provider.dart';
import 'package:liberated_bread_mobile/providers/hub_control_provider.dart';
import 'package:liberated_bread_mobile/providers/saved_device_provider.dart';
import 'package:liberated_bread_mobile/providers/spec_codec_provider.dart';
import 'package:liberated_bread_mobile/services/group_runner.dart';
import 'package:liberated_bread_mobile/services/hub_credential_store.dart';
import 'package:liberated_bread_mobile/services/hub_http_client.dart';
import 'package:liberated_bread_mobile/services/real_spec_codec.dart';
import 'package:liberated_bread_mobile/services/saved_network_device_store.dart';
import 'package:liberated_bread_mobile/services/spec_codec.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../fakes/in_memory_settings_store.dart';
import '../helpers/container.dart';
import '../helpers/host_rust_lib.dart';
import '../helpers/vendored_spec.dart';

const _bridgeId = '001788FFFEAABBCC';

class _Bridge extends HubHttpClient {
  final requests = <HttpRequestDto>[];
  _Bridge(HubCredentialStore store) : super(credentials: store);

  List<HttpRequestDto> get writes => [
    for (final request in requests)
      if (request.method != 'GET') request,
  ];

  @override
  Future<HubConfigProbe> fetchConfig(
    String host, {
    String? expectedBridgeId,
  }) async => const HubConfigProbe(body: '{"bridgeid":"$_bridgeId"}');

  @override
  Future<String> send(
    String host,
    String bridgeId,
    HttpRequestDto request,
  ) async {
    requests.add(request);
    return '{"1":{"name":"Counter","state":{"on":true,"bri":254}},'
        '"4":{"name":"Hall","state":{"on":false,"bri":77}}}';
  }
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await initHostRustLib();
  });

  test('every light behind a paired bridge takes part', () async {
    if (skipUnlessRust()) return;
    final codec = RealSpecCodec();
    final yaml = vendoredSpecSync('hue-bridge.yaml');
    final spec = await codec.loadDeviceSpec(yaml);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await SavedNetworkDeviceStore(prefs).save(
      SavedNetworkDevice(
        id: 'hub',
        name: 'Bridge',
        lastSeen: DateTime(2026),
        host: '192.0.2.9',
        txt: {'bridgeid': _bridgeId.toLowerCase()},
        category: 'hub',
        specKey: specKeyOf(spec.deviceName, spec.manufacturer),
      ),
    );
    final store = HubCredentialStore(InMemorySettingsStore());
    final bridge = _Bridge(store);
    final container = testContainer([
      sharedPreferencesProvider.overrideWithValue(prefs),
      specCodecProvider.overrideWithValue(codec),
      specCatalogueProvider.overrideWith(
        (ref) async =>
            FallbackSpecCatalogue.fromParsed(codec, [(spec: spec, yaml: yaml)]),
      ),
      hubCredentialStoreProvider.overrideWithValue(store),
      hubHttpClientProvider.overrideWithValue(bridge),
    ]);
    final members = groupMembersProvider(
      const GroupMembersRequest(['net:hub']),
    );
    final listening = container.listen(members, (_, _) {});
    addTearDown(listening.close);
    Future<NetworkGroupMember> member() async =>
        (await container.read(members.future)).network.single;

    expect((await member()).ops, isEmpty);
    expect((await member()).hubBlocked, 'Pair this bridge first');

    await store.saveCredentials(
      _bridgeId,
      const HubCredentials(username: 'app-key'),
    );
    container.invalidate(hubCredentialsProvider(_bridgeId));
    final paired = await member();
    expect(paired.hubBlocked, isNull);

    for (final op in [GroupOp.turnOff, GroupOp.setBrightness]) {
      expect(paired.ops, contains(op));
      bridge.requests.clear();
      final event = await container
          .read(networkGroupRunnerProvider)
          .run(op, [paired], brightnessPercent: 40, stop: StopSignal())
          .last;
      expect(event.status, GroupDeviceStatus.ok, reason: event.detail);
      expect(bridge.writes, isNotEmpty);
      for (final light in ['1', '4']) {
        expect(
          bridge.writes.where((w) => w.path.contains('/lights/$light/')),
          hasLength(1),
          reason: '$op once for each light',
        );
      }
      expect(
        bridge.requests.map((r) => r.path),
        everyElement(contains('app-key')),
      );
    }
  });
}
