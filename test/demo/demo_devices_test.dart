// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// The demo's Wi-Fi devices, met as the app meets real ones: found by the scan,
// recognised by the catalogue, and spoken to by the clients and the Rust core
// that speak to the real ones. Every one of them used to end in an error.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/demo/demo.dart';
import 'package:liberated_bread_mobile/demo/demo_devices.dart';
import 'package:liberated_bread_mobile/demo/demo_network.dart';
import 'package:liberated_bread_mobile/models/network_device.dart';
import 'package:liberated_bread_mobile/providers/device_spec_provider.dart';
import 'package:liberated_bread_mobile/providers/network_control_provider.dart';
import 'package:liberated_bread_mobile/providers/network_scan_provider.dart';
import 'package:liberated_bread_mobile/providers/spec_codec_provider.dart';
import 'package:liberated_bread_mobile/services/http_control_service.dart';
import 'package:liberated_bread_mobile/services/kasa_control_service.dart';
import 'package:liberated_bread_mobile/services/mock_network_scan_service.dart';
import 'package:liberated_bread_mobile/services/network_command_sender.dart';
import 'package:liberated_bread_mobile/services/query_source_reader.dart';
import 'package:liberated_bread_mobile/services/real_spec_codec.dart';
import 'package:liberated_bread_mobile/services/spec_codec.dart';

import '../helpers/demo_mode.dart';
import '../helpers/host_rust_lib.dart';
import '../services/spec_catalogue_golden_test.dart' show bundledSpecs;

/// One device, as the app has it once its row has been opened.
class _Opened {
  final NetworkDevice device;
  final NetworkControls controls;
  final NetworkCommandSender sender;

  _Opened(this.device, this.controls, this.sender);

  /// The control that does each of [roles], and nothing but which one it is.
  NetworkEntityDto withRoles(Set<String> roles) => controls.entities.firstWhere(
    (e) => e.actions.map((a) => a.role).toSet().containsAll(roles),
  );
}

extension on NetworkEntityDto {
  NetworkActionDto action(String role) =>
      actions.firstWhere((a) => a.role == role);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final codec = RealSpecCodec();
  late bool rustReady;
  late Map<String, String> specs;
  late List<NetworkDevice> found;
  late ProviderContainer app;

  setUpAll(() async {
    rustReady = await initHostRustLib();
    specs = await bundledSpecs();
    found = await MockNetworkScanService()
        .scan(timeout: Duration.zero)
        .toList();
  });

  setUp(() {
    demoModeForThisTest();
    app = ProviderContainer(
      overrides: [
        ...startDemo(),
        specCodecProvider.overrideWithValue(codec),
        deviceSpecsProvider.overrideWith((ref) => specs),
      ],
    );
    addTearDown(app.dispose);
  });

  void testDevice(String description, Future<void> Function() body) =>
      test(description, () async {
        if (!rustReady) {
          markTestSkipped('Rust lib not loaded');
          return;
        }
        await body();
      });

  Future<NetworkControls?> controlsOf(NetworkDevice device) async {
    final guess = await app.read(
      networkGuessProvider(NetworkIdentity.of(device)).future,
    );
    expect(guess, isNotNull, reason: '${device.host} is not recognised');
    return app.read(
      networkControlsProvider(
        NetworkControlRequest(
          deviceName: guess!.deviceName,
          manufacturer: guess.manufacturer,
          ssdpTargets: device.ssdpTargets,
        ),
      ).future,
    );
  }

  Future<_Opened> open(String host) async {
    final device = found.singleWhere((d) => d.host == host);
    final controls = (await controlsOf(device))!;
    final sender = app.read(networkCommandSenderFactoryProvider)(
      device: device,
      specYaml: controls.specYaml,
      capabilities: controls.capabilities,
    );
    addTearDown(sender.close);
    return _Opened(device, controls, sender);
  }

  test('the scan finds every simulated device, and no other', () {
    expect({for (final d in found) d.host}, demoDevices().keys.toSet());
  });

  testDevice(
    'each is recognised, and one with controls is there to answer',
    () async {
      final devices = demoDevices();
      for (final device in found) {
        final controls = await controlsOf(device);
        if (controls == null) continue;
        final DemoDevice(:tcp, :udp) = devices[device.host]!;
        expect([...tcp.keys, ...udp.keys], [device.port], reason: device.host);
      }
    },
  );

  testDevice('the Wemo plug switches, and says which way it is', () async {
    final wemo = await open('192.0.2.41');
    final soap = app.read(soapControlClientProvider);
    final description = await soap.fetchDescription(
      wemo.device.host,
      wemo.device.controlPort!,
    );
    final plug = wemo.withRoles({'turn_on', 'turn_off'});

    Future<String?> state() async {
      final request = await codec.renderNetworkStateRequest(
        specYaml: wemo.controls.specYaml,
        stateCommand: plug.stateCommand,
      );
      final reply = await soap.send(
        wemo.device.host,
        wemo.device.controlPort!,
        description.controlPathFor(request)!,
        request,
      );
      return reply[plug.valueField];
    }

    Future<void> press(String role) => wemo.sender.sendAction(
      plug.action(role),
      const {},
      description: description,
    );

    expect(await state(), '0');
    // The second time, a Wemo answers "Error". It is on, and so it stays.
    for (var i = 0; i < 2; i++) {
      await press('turn_on');
      expect(await state(), '1');
    }
    await press('turn_off');
    expect(await state(), '0');
  });

  testDevice(
    'the Roku opens a channel, goes home, and refuses others',
    () async {
      final roku = await open('192.0.2.43');
      final channel = roku.withRoles({'select_option'});

      Future<String> ask(QuerySourceDto source) => roku.sender.sendHttpRequest(
        HttpRequestDto(method: source.method, path: source.path, body: ''),
      );
      Future<String?> showing() async => readCurrentValue(
        await ask(channel.stateSource!),
        channel.stateSource!,
      );
      Future<void> launch(String id) {
        final action = channel.action('select_option');
        return roku.sender.sendAction(action, {action.userParams.single: id});
      }

      final channels = readQuerySource(
        await ask(channel.optionsSource!),
        channel.optionsSource!,
      );
      expect(channels, hasLength(5));
      expect(await showing(), isNull, reason: 'the home screen has no id');

      await launch(channels[1].value!);
      expect(await showing(), channels[1].value);
      await expectLater(
        launch('999'),
        throwsA(isA<HttpControlException>()),
        reason: 'a channel this TV does not have',
      );
      expect(await showing(), channels[1].value);

      final home = roku.controls.entities.firstWhere((e) => e.name == 'Home');
      await roku.sender.sendAction(home.action('press'), const {});
      expect(await showing(), isNull);
    },
  );

  testDevice('the Kasa plug switches, and says which model it is', () async {
    final kasa = await open('192.0.2.45');
    final [probe] = kasa.controls.stateProbes;
    Future<Map<String, String>> state() async => (await kasa.sender.readState(
      probe.command,
      transport: probe.transport,
    ))!.fields;

    final before = await state();
    expect(before['alias'], kasa.device.name);
    expect(before['model'], kasa.device.txt['model']);
    expect(before['mac'], kasa.device.txt['mac']);

    // The catalogue has one spec for the family. Which of it this is, the
    // plug has said.
    final itself = await codec.networkEntitiesForStateKeys(
      specYaml: kasa.controls.specYaml,
      ssdpTargets: const [],
      stateKeys: {probe.command: before},
    );
    final [outlet] = itself.entities;
    expect(before[outlet.valueField], '0');
    await kasa.sender.sendAction(outlet.action('turn_on'), const {});
    expect((await state())[outlet.valueField], '1');
    await kasa.sender.sendAction(outlet.action('turn_off'), const {});
    expect((await state())[outlet.valueField], '0');

    // A bulb's dimmer, on a plug.
    final dimmer = kasa.withRoles({'set_brightness'}).action('set_brightness');
    await expectLater(
      kasa.sender.sendAction(dimmer, {dimmer.userParams.single: '50'}),
      throwsA(
        isA<KasaRefusedException>().having(
          (e) => '$e',
          'what the plug said',
          contains('module not support'),
        ),
      ),
    );
  });

  testDevice(
    'the LIFX strip takes its colours, all at once or by zone',
    () async {
      final lifx = await open('192.0.2.44');
      final host = lifx.device.host;
      final mac = lifx.device.advertisedMac!;
      final client = app.read(lifxControlClientProvider);

      /// What the light card does with a control.
      Future<void> send(
        String action, [
        Map<String, double> params = const {},
      ]) async {
        final sequence = client.nextSequence();
        await client.command(
          host,
          await codec.renderLifxCommand(
            action: action,
            params: params,
            targetMac: mac,
            sequence: sequence,
          ),
          sequence: sequence,
        );
      }

      Future<LifxStateDto> state() async {
        final sequence = client.nextSequence();
        final reply = await client.request(
          host,
          await codec.buildLifxStateRequest(targetMac: mac, sequence: sequence),
          sequence: sequence,
        );
        return codec.decodeLifxState(bytes: reply!);
      }

      Future<List<LifxZoneColorDto>> zones() async {
        final sequence = client.nextSequence();
        final reply = await client.request(
          host,
          await codec.buildLifxZonesRequest(
            targetMac: mac,
            start: 0,
            end: 255,
            sequence: sequence,
          ),
          sequence: sequence,
        );
        return (await codec.decodeLifxZones(bytes: reply!)).colors;
      }

      final service = await client.request(
        host,
        await codec.buildLifxDiscoveryProbe(sequence: 1),
        sequence: 1,
      );
      final heard = await codec.parseLifxStateService(bytes: service!);
      expect(heard.mac.toLowerCase(), mac.toLowerCase());
      expect(heard.port, lifx.device.port);

      expect((await state()).label, lifx.device.name);
      expect((await state()).powerOn, isTrue);
      await send('turn_off');
      expect((await state()).powerOn, isFalse);
      await send('turn_on');
      expect((await state()).powerOn, isTrue);

      final before = await zones();
      expect(before, hasLength(8));
      expect(
        before.toSet().length,
        greaterThan(1),
        reason: 'not all one colour',
      );

      const green = {
        'red': 0.0,
        'green': 255.0,
        'blue': 0.0,
        'brightness': 255.0,
      };
      bool isGreen(LifxZoneColorDto c) =>
          c.green > 250 && c.red < 5 && c.blue < 5;

      await send('set_zone_color', {'zone': 3, ...green});
      expect(
        [
          for (final (i, c) in (await zones()).indexed)
            if (isGreen(c)) i,
        ],
        [3],
      );

      await send('set_color', green);
      expect((await zones()).every(isGreen), isTrue);

      // Dimmed, it is as green as it was. Turned to white, it is as dim.
      final bright = await state();
      await send('set_brightness', {'brightness': 102});
      final dimmed = await state();
      expect(dimmed.brightness, closeTo(102, 1));
      expect((dimmed.hue, dimmed.saturation), (bright.hue, bright.saturation));
      await send('set_color_temperature', {'kelvin': 2700});
      final white = await state();
      expect((white.kelvin, white.saturation), (2700, 0));
      expect(white.brightness, dimmed.brightness);
    },
  );
}
