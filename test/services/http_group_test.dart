// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// A group run on a light whose model takes three questions to know, each its
// own request to a small web server that will not always answer them all.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:liberated_bread_mobile/core/group_actions.dart';
import 'package:liberated_bread_mobile/core/local_network.dart';
import 'package:liberated_bread_mobile/core/stop_signal.dart';
import 'package:liberated_bread_mobile/providers/device_group_provider.dart';
import 'package:liberated_bread_mobile/providers/device_spec_match_provider.dart';
import 'package:liberated_bread_mobile/providers/network_control_provider.dart';
import 'package:liberated_bread_mobile/providers/saved_device_provider.dart';
import 'package:liberated_bread_mobile/providers/spec_codec_provider.dart';
import 'package:liberated_bread_mobile/services/group_runner.dart';
import 'package:liberated_bread_mobile/services/http_control_service.dart';
import 'package:liberated_bread_mobile/services/real_spec_codec.dart';
import 'package:liberated_bread_mobile/services/saved_network_device_store.dart';
import 'package:liberated_bread_mobile/services/spec_codec.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../fakes/wrapped_socket_failure.dart';
import '../helpers/host_rust_lib.dart';

const _settings = '/elgato/lights/settings';
const _accessory = '/elgato/accessory-info';
const _battery = '/elgato/battery-info';

final _hungUp = WrappedSocketFailure(
  const SocketException(
    'reset',
    osError: OSError('Connection reset by peer', 104),
  ),
);
final _nobodyThere = WrappedSocketFailure(
  const SocketException('failed', osError: OSError('No route to host', 113)),
);

/// A Key Light, failing on the paths it is told to.
class _KeyLight {
  final Map<String, Object> fails;
  _KeyLight(this.fails);

  final asked = <String>[];
  final told = <Object?>[];

  Future<http.Response> answer(http.Request request) async {
    final path = request.url.path;
    if (request.method == 'PUT') {
      told.add(jsonDecode(request.body));
      return http.Response(request.body, 200);
    }
    asked.add(path);
    if (fails[path] case final failure?) throw failure;
    return switch (path) {
      _settings => http.Response(
        '{"powerOnBehavior":1,"powerOnBrightness":20,"powerOnTemperature":213}',
        200,
      ),
      _accessory => http.Response(
        '{"productName":"Elgato Key Light","hardwareBoardType":53}',
        200,
      ),
      // A light with no battery has no such page.
      _ => http.Response('', 404),
    };
  }
}

final _codec = RealSpecCodec();

void main() {
  late String yaml;
  late DeviceSpecDto spec;
  var rust = false;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    rust = await initHostRustLib();
    if (!rust) return;
    yaml = File(
      'vendor/protocol-specs/device-specs/devices/elgato-key-light.yaml',
    ).readAsStringSync();
    spec = await _codec.loadDeviceSpec(yaml);
  });

  Future<GroupRunEvent> turnOff(_KeyLight light) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await SavedNetworkDeviceStore(prefs).save(
      SavedNetworkDevice(
        id: 'light',
        name: 'Desk',
        lastSeen: DateTime(2026),
        host: '192.0.2.46',
        port: 9123,
        category: 'light',
        specKey: specKeyOf(spec.deviceName, spec.manufacturer),
      ),
    );
    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        specCodecProvider.overrideWithValue(_codec),
        specCatalogueProvider.overrideWith(
          (ref) async => FallbackSpecCatalogue.fromParsed(_codec, [
            (spec: spec, yaml: yaml),
          ]),
        ),
        httpControlClientProvider.overrideWithValue(
          HttpControlClient(httpClient: MockClient(light.answer)),
        ),
      ],
    );
    addTearDown(container.dispose);
    final members = await container.read(
      groupMembersProvider(const GroupMembersRequest(['net:light'])).future,
    );
    return container
        .read(networkGroupRunnerProvider)
        .run(GroupOp.turnOff, members.network, stop: StopSignal())
        .last;
  }

  test('is asked all three, and switched', () async {
    if (!rust) return markTestSkipped('Rust lib not loaded');
    final light = _KeyLight(const {});
    final event = await turnOff(light);

    expect(light.asked, unorderedEquals([_settings, _accessory, _battery]));
    expect(event.status, GroupDeviceStatus.ok);
    expect(light.told, hasLength(1));
  });

  // Regression: one question it did not answer, and the light was left on.
  for (final (label, failure) in [
    ('hung up on', _hungUp),
    ('left waiting', const ControlTimeoutException()),
  ]) {
    test('is switched though one question is $label', () async {
      if (!rust) return markTestSkipped('Rust lib not loaded');
      for (final path in [_accessory, _battery]) {
        final light = _KeyLight({path: failure});
        final event = await turnOff(light);

        expect(event.status, GroupDeviceStatus.ok, reason: path);
        expect(light.told, hasLength(1), reason: path);
      }
    });
  }

  test('is not asked again when there is nobody there', () async {
    if (!rust) return markTestSkipped('Rust lib not loaded');
    final light = _KeyLight({
      for (final path in [_settings, _accessory, _battery]) path: _nobodyThere,
    });
    final event = await turnOff(light);

    expect(event.status, GroupDeviceStatus.failed);
    expect(event.detail, deviceUnreachableMessage);
    expect(light.asked, hasLength(1));
    expect(light.told, isEmpty);
  });
}
