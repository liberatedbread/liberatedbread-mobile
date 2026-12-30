// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// The screens of the devices spoken to over an encrypted session, with the
// vendored specs read by the real codec and a fake at the socket: what is
// asked for before anything is sent, and what asks before it acts.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/models/network_device.dart';
import 'package:liberated_bread_mobile/providers/network_control_provider.dart';
import 'package:liberated_bread_mobile/providers/saved_device_provider.dart'
    show sharedPreferencesProvider;
import 'package:liberated_bread_mobile/providers/spec_codec_provider.dart';
import 'package:liberated_bread_mobile/screens/network_device_screen.dart';
import 'package:liberated_bread_mobile/screens/tradfri_gateway_screen.dart';
import 'package:liberated_bread_mobile/services/android_tv_control_service.dart';
import 'package:liberated_bread_mobile/services/device_credential_store.dart';
import 'package:liberated_bread_mobile/services/lan_session.dart';
import 'package:liberated_bread_mobile/services/tls_trust.dart';
import 'package:liberated_bread_mobile/services/tradfri_control_service.dart';
import 'package:liberated_bread_mobile/widgets/light_swatches.dart';
import 'package:liberated_bread_mobile/services/tuya_control_service.dart';
import 'package:liberated_bread_mobile/src/rust/api/lan_crypto_api.dart';
import 'package:liberated_bread_mobile/widgets/device_failure.dart';
import 'package:liberated_bread_mobile/widgets/safety_advisory_gate.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../fakes/in_memory_settings_store.dart';
import '../helpers/container.dart';
import '../helpers/host_rust_lib.dart';
import '../helpers/surface.dart';
import '../helpers/vendored_spec.dart';

final _device = NetworkDevice(
  host: '10.0.0.15',
  name: 'Thing',
  sources: const {NetworkDiscoverySource.lanProbe},
  discoveredAt: DateTime.utc(2026),
);

class _FakeSession implements LanSession {
  final Map<String, String> fields;
  final sent = <(String, Map<String, String>)>[];
  final opened = <LanSessionTarget>[];
  Object? failure;

  _FakeSession(this.fields);

  Future<LanSession> open(LanSessionTarget target) async {
    opened.add(target);
    if (failure case final e?) throw e;
    return this;
  }

  @override
  bool get isOpen => true;
  @override
  Future<Map<String, String>> state() async => fields;
  @override
  Future<void> send(String name, Map<String, String> values) async =>
      sent.add((name, values));
  @override
  Future<void> close() async {}
}

class _FakePairing implements AndroidTvPairingClient, AndroidTvPairingFlow {
  bool closed = false;

  @override
  int get port => 0;
  @override
  Future<AndroidTvPairingFlow> begin(String host) async => this;
  @override
  Future<Map<String, String>> enter(String code) async {
    if (code != 'A1B2C3') throw const LanSessionKeyException('Not the code.');
    return const {
      AndroidTvCredentials.certificate: 'cert',
      AndroidTvCredentials.privateKey: 'key',
      AndroidTvCredentials.serverKey: 'tv',
    };
  }

  @override
  Future<void> close() async => closed = true;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeGateway implements TradfriGateway {
  final sent = <(String, int, Map<String, String>)>[];
  bool refuse = false;
  final acted = <(String, Map<String, String>, bool)>[];
  int reads = 0;

  @override
  Future<void> gatewayAction(
    String host,
    Map<String, String> held, {
    required String specYaml,
    required String commandName,
    Map<String, String> values = const {},
    bool endsSession = false,
  }) async {
    acted.add((commandName, values, endsSession));
    await answering?.future;
  }

  /// Holds back every answer until it completes.
  Completer<void>? answering;

  /// By group id. Any other cannot be read.
  final scenesOf = <int, List<TradfriScene>>{};
  int? currentScene;

  @override
  Future<List<TradfriScene>> scenes(
    String host,
    Map<String, String> held,
    int groupId,
  ) async =>
      scenesOf[groupId] ?? (throw const LanSessionException('No scenes.'));

  /// Turns the first light into a colour bulb.
  bool colour = false;

  @override
  Future<Map<String, String>> enrol(String host, String code) async => {
    TradfriCredentials.identity: 'app',
    TradfriCredentials.key: 'issued',
  };

  @override
  Future<List<TradfriItemDto>> items(
    String host,
    Map<String, String> held,
  ) async {
    reads++;
    await answering?.future;
    if (refuse) throw const LanSessionKeyException('Pair again.');
    TradfriItemDto item(
      int id,
      String name,
      TradfriItemKind kind, {
      bool? isOn,
      int? brightness,
      int? mireds,
      int? percentOpen,
      bool colour = false,
    }) => TradfriItemDto(
      id: id,
      name: name,
      kind: kind,
      reachable: true,
      hasColour: colour,
      isOn: isOn,
      brightness: brightness,
      mireds: mireds,
      percentOpen: percentOpen,
      currentScene: kind == TradfriItemKind.group ? currentScene : null,
      model: '',
    );
    return [
      item(
        1,
        'Hall',
        TradfriItemKind.light,
        isOn: false,
        brightness: 9,
        colour: colour,
      ),
      item(2, 'Lamp', TradfriItemKind.light, isOn: true, mireds: 300),
      item(3, 'Plug', TradfriItemKind.outlet, isOn: false),
      item(4, 'Blind', TradfriItemKind.blind, percentOpen: 75),
      item(5, 'Lounge', TradfriItemKind.group, isOn: true, brightness: 9),
      item(6, 'Remote', TradfriItemKind.other),
      item(7, 'Attic', TradfriItemKind.group, isOn: false, brightness: 9),
    ];
  }

  @override
  Future<void> send(
    String host,
    Map<String, String> held, {
    required String specYaml,
    required String commandName,
    required int id,
    required Map<String, String> values,
  }) async => sent.add((commandName, id, values));

  @override
  Future<void> close() async {}
}

Future<void> main() async {
  final rustLoaded = await initHostRustLib();

  /// Let the codec's own threads answer, then draw.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 15)),
      );
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  /// The surface last opened, for the names the spec gives its controls.
  late NetworkControls shown;
  Finder control(String command) => find.text(
    shown.entities
        .firstWhere((e) => e.actions.any((a) => a.commandName == command))
        .name,
  );

  Future<DeviceCredentialStore> open(
    WidgetTester tester,
    String spec,
    Widget Function(NetworkControls controls) screen, {
    Map<String, String> held = const {},
    List<Override> overrides = const [],
  }) async {
    useSurface(tester, const Size(1200, 6000));
    final store = DeviceCredentialStore(InMemorySettingsStore());
    // The gas alarm's safety notice, read and accepted.
    SharedPreferences.setMockInitialValues({
      '${SafetyAdvisoryGate.prefsPrefix}${_device.credentialIdentity}': 'high',
    });
    final prefs = await SharedPreferences.getInstance();
    final container = testContainer([
      sharedPreferencesProvider.overrideWithValue(prefs),
      deviceCredentialStoreProvider.overrideWithValue(store),
      ...overrides,
    ]);
    final yaml = vendoredSpecSync(spec);
    final controls = (await tester.runAsync(() async {
      for (final MapEntry(key: name, :value) in held.entries) {
        await store.save(_device.credentialIdentity, name, value);
      }
      final codec = container.read(specCodecProvider);
      final surface = await codec.networkEntitiesForDevice(
        specYaml: yaml,
        ssdpTargets: const [],
      );
      return NetworkControls(
        specYaml: yaml,
        entities: surface.entities,
        capabilities: await codec.networkCapabilities(specYaml: yaml),
      );
    }))!;
    shown = controls;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(home: screen(controls)),
      ),
    );
    await settle(tester);
    return store;
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 11));
  }

  Widget deviceScreen(NetworkControls controls) =>
      NetworkDeviceScreen(device: _device, controls: controls);

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await settle(tester);
  }

  group('screens', () {
    testWidgets('a TV pairs by the code it shows and then takes keys', (
      tester,
    ) async {
      final tv = _FakeSession(const {'started': 'true', 'volume_level': '7'});
      final store = await open(
        tester,
        'android-tv-remote.yaml',
        deviceScreen,
        overrides: [
          lanSessionOpenersProvider.overrideWithValue({
            kAndroidTvTransport: tv.open,
          }),
          androidTvPairingClientProvider.overrideWithValue(_FakePairing()),
        ],
      );
      // Nothing is tried without a pairing, and that is no error.
      expect(tv.opened, isEmpty);
      await tap(tester, find.text('Start pairing'));
      await tester.enterText(find.byType(TextField), '000000');
      await tap(tester, find.text('Finish pairing'));
      expect(find.text('Not the code.'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'A1B2C3');
      await tap(tester, find.text('Finish pairing'));

      expect(find.text('Pair with this TV'), findsNothing);
      final held = await store.credentials(_device.credentialIdentity);
      expect(AndroidTvCredentials.paired(held), isTrue);
      expect(tv.opened.last.credentials, held);

      await tap(tester, control('press_input_hdmi1'));
      expect(tv.sent.single.$1, 'press_input_hdmi1');
      await close(tester);
    });

    testWidgets('a TV that forgot the app offers the pairing again', (
      tester,
    ) async {
      final tv = _FakeSession(const {})
        ..failure = const LanSessionKeyException('Pair again.');
      await open(
        tester,
        'android-tv-remote.yaml',
        deviceScreen,
        held: const {
          AndroidTvCredentials.certificate: 'cert',
          AndroidTvCredentials.privateKey: 'key',
          AndroidTvCredentials.serverKey: 'tv',
        },
        overrides: [
          lanSessionOpenersProvider.overrideWithValue({
            kAndroidTvTransport: tv.open,
          }),
        ],
      );
      expect(find.text('Pair again.'), findsOneWidget);
      expect(find.text('Start pairing'), findsOneWidget);
      // And does not keep knocking with a certificate that was refused.
      final tries = tv.opened.length;
      await tester.pump(const Duration(seconds: 9));
      await settle(tester);
      expect(tv.opened, hasLength(tries));
      await close(tester);
    });

    testWidgets('silencing a gas alarm asks, and Cancel sends nothing', (
      tester,
    ) async {
      final alarm = _FakeSession(const {
        'dps.2': 'alarm',
        'dps.3': '60',
        'dps.12': 'true',
      });
      await open(
        tester,
        'tuya-wifi-gas-sensor.yaml',
        deviceScreen,
        held: const {'local_key': '0123456789abcdef'},
        overrides: [
          lanSessionOpenersProvider.overrideWithValue({
            kTuyaTransport: alarm.open,
          }),
        ],
      );
      await tap(tester, control('muffle_alarm'));
      expect(find.text(tuyaWarning('muffle_alarm')!), findsOneWidget);
      await tap(tester, find.text('Cancel'));
      expect(alarm.sent, isEmpty);

      await tap(tester, control('muffle_alarm'));
      await tap(tester, find.text('Continue'));
      expect(alarm.sent.single.$1, 'muffle_alarm');

      await tap(tester, control('self_test'));
      expect(alarm.sent.last.$1, 'self_test');
      await close(tester);
    });

    testWidgets('a gas alarm without its key asks for it and stays quiet', (
      tester,
    ) async {
      final alarm = _FakeSession(const {});
      await open(
        tester,
        'tuya-wifi-gas-sensor.yaml',
        deviceScreen,
        overrides: [
          lanSessionOpenersProvider.overrideWithValue({
            kTuyaTransport: alarm.open,
          }),
        ],
      );
      expect(find.text('Enter local_key'), findsOneWidget);
      expect(alarm.opened, isEmpty);
      await close(tester);
    });

    testWidgets('a gateway pairs, lists, and sends the spec\'s commands', (
      tester,
    ) async {
      final gateway = _FakeGateway();
      final store = await open(
        tester,
        'ikea-tradfri-gateway.yaml',
        (controls) => TradfriGatewayScreen(device: _device, controls: controls),
        overrides: [
          tradfriGatewayFactoryProvider.overrideWithValue(() => gateway),
        ],
      );
      await tester.enterText(find.byType(TextField), 'AbCdEfGh01234567');
      await tap(tester, find.text('Pair'));
      final held = await store.credentials(_device.credentialIdentity);
      expect(TradfriCredentials.enrolled(held), isTrue);
      expect(held.values, isNot(contains('AbCdEfGh01234567')));

      // Only the light that has a colour temperature gets a slider for one.
      expect(find.text('Warm'), findsOneWidget);
      expect(find.text('Remote'), findsOneWidget);
      for (final (index, command, id) in const [
        (0, 'light_turn_on', 1),
        (1, 'light_turn_off', 2),
        (2, 'outlet_turn_on', 3),
        (3, 'group_turn_off', 5),
      ]) {
        await tap(tester, find.byType(Switch).at(index));
        expect(gateway.sent.last.$1, command);
        expect(gateway.sent.last.$2, id);
      }
      await close(tester);
    });

    testWidgets('a colour bulb is turned on, then painted', (tester) async {
      for (final colour in [false, true]) {
        final gateway = _FakeGateway()..colour = colour;
        await open(
          tester,
          'ikea-tradfri-gateway.yaml',
          (controls) =>
              TradfriGatewayScreen(device: _device, controls: controls),
          held: const {
            TradfriCredentials.identity: 'app',
            TradfriCredentials.key: 'issued',
          },
          overrides: [
            tradfriGatewayFactoryProvider.overrideWithValue(() => gateway),
          ],
        );
        // Only on the bulb that has one.
        expect(
          find.byType(LightSwatchGrid),
          colour ? findsOneWidget : findsNothing,
        );
        if (colour) {
          await tap(tester, find.bySemanticsLabel('Red'));
          final [on, paint] = gateway.sent;
          expect((on.$1, on.$2), ('light_turn_on', 1));
          expect((paint.$1, paint.$2), ('light_set_color_xy', 1));
          expect(int.parse(paint.$3['x']!) / 65535, closeTo(0.640, 0.001));
          expect(int.parse(paint.$3['y']!) / 65535, closeTo(0.330, 0.001));
        }
        await close(tester);
      }
    });

    testWidgets('a room\'s scenes are recalled from under it', (tester) async {
      final gateway = _FakeGateway()
        ..scenesOf[7] = const [(id: 41, name: 'Relax'), (id: 42, name: null)];
      await open(
        tester,
        'ikea-tradfri-gateway.yaml',
        (controls) => TradfriGatewayScreen(device: _device, controls: controls),
        held: const {
          TradfriCredentials.identity: 'app',
          TradfriCredentials.key: 'issued',
        },
        overrides: [
          tradfriGatewayFactoryProvider.overrideWithValue(() => gateway),
        ],
      );
      // The room before it could not say, which cost neither anything else.
      expect(find.byType(DeviceFailure), findsNothing);
      expect(find.byType(ChoiceChip), findsNWidgets(2));
      ChoiceChip relax() => tester.widget(
        find.ancestor(
          of: find.text('Relax'),
          matching: find.byType(ChoiceChip),
        ),
      );
      expect(relax().selected, isFalse);

      gateway.currentScene = 41;
      await tap(tester, find.text('Relax'));
      expect(gateway.sent.single.$1, 'group_activate_scene');
      expect(gateway.sent.single.$2, 7);
      expect(gateway.sent.single.$3, {'scene_id': '41'});
      expect(relax().selected, isTrue);
      await tap(tester, find.text('Scene 2'));
      expect(gateway.sent.last.$3, {'scene_id': '42'});
      await close(tester);
    });

    testWidgets('a gateway listens for a remote, and restarts when told to', (
      tester,
    ) async {
      final gateway = _FakeGateway();
      await open(
        tester,
        'ikea-tradfri-gateway.yaml',
        (controls) => TradfriGatewayScreen(device: _device, controls: controls),
        held: const {
          TradfriCredentials.identity: 'app',
          TradfriCredentials.key: 'issued',
        },
        overrides: [
          tradfriGatewayFactoryProvider.overrideWithValue(() => gateway),
        ],
      );
      Future<void> choose(String item, String answer) async {
        await tap(tester, find.byTooltip('Device menu'));
        await tap(tester, find.text(item));
        await tap(tester, find.text(answer));
      }

      await choose('Add a remote or sensor', 'Cancel');
      await choose('Restart the gateway', 'Cancel');
      expect(gateway.acted, isEmpty);

      await choose('Add a remote or sensor', 'Start');
      expect(gateway.acted.single.$1, 'set_commissioning_mode');
      expect(gateway.acted.single.$2, {'seconds': '60'});
      final listening = find.textContaining('Listening for a new remote');
      expect(listening, findsOneWidget);
      await tester.pump(const Duration(seconds: 61));
      await settle(tester);
      expect(listening, findsNothing);

      await choose('Restart the gateway', 'Restart');
      expect(gateway.acted.last.$1, 'reboot_gateway');
      expect(gateway.acted.last.$3, isTrue);
      final before = gateway.reads;
      for (var i = 0; i < 50; i++) {
        await tester.pump(const Duration(seconds: 1));
      }
      expect(find.textContaining('The gateway is restarting'), findsOneWidget);
      expect(gateway.reads, before, reason: 'nobody is there to ask');
      await tester.pump(const Duration(seconds: 11));
      await settle(tester);
      expect(gateway.reads, greaterThan(before));
      await close(tester);
    });

    testWidgets('a restart the gateway is slow to answer shows at once, and '
        'leaves nothing asking afterwards', (tester) async {
      final gateway = _FakeGateway();
      await open(
        tester,
        'ikea-tradfri-gateway.yaml',
        (controls) => TradfriGatewayScreen(device: _device, controls: controls),
        held: const {
          TradfriCredentials.identity: 'app',
          TradfriCredentials.key: 'issued',
        },
        overrides: [
          tradfriGatewayFactoryProvider.overrideWithValue(() => gateway),
        ],
      );
      final restarting = find.textContaining('The gateway is restarting');

      gateway.answering = Completer();
      await tap(tester, find.byTooltip('Device menu'));
      await tap(tester, find.text('Restart the gateway'));
      await tap(tester, find.text('Restart'));
      expect(restarting, findsOneWidget);
      await tap(tester, find.byTooltip('Device menu'));
      await tap(tester, find.text('Restart the gateway'));
      expect(find.text('Restart the gateway?'), findsNothing);
      await tester.tapAt(Offset.zero);
      await settle(tester);

      gateway.answering!.complete();
      await settle(tester);
      for (var i = 0; i < 55; i++) {
        await tester.pump(const Duration(seconds: 1));
      }
      // Refreshed just before the countdown reads by itself.
      gateway.answering = Completer();
      await tap(tester, find.byTooltip('Refresh'));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(seconds: 1));
      }
      expect(restarting, findsNothing);
      gateway.answering!.complete();
      await settle(tester);

      await tester.pumpWidget(const SizedBox());
      final left = gateway.reads;
      await tester.pump(const Duration(seconds: 25));
      expect(gateway.reads, left);
    });

    testWidgets('a blind asks before it moves and stops at once', (
      tester,
    ) async {
      final gateway = _FakeGateway();
      await open(
        tester,
        'ikea-tradfri-gateway.yaml',
        (controls) => TradfriGatewayScreen(device: _device, controls: controls),
        held: const {
          TradfriCredentials.identity: 'app',
          TradfriCredentials.key: 'issued',
        },
        overrides: [
          tradfriGatewayFactoryProvider.overrideWithValue(() => gateway),
        ],
      );
      await tap(tester, find.text('Stop'));
      expect(gateway.sent.single.$1, 'blind_stop');

      await tap(tester, find.widgetWithText(OutlinedButton, 'Close'));
      expect(gateway.sent, hasLength(1));
      await tap(tester, find.text('Cancel'));
      expect(gateway.sent, hasLength(1));

      final slider = find.byType(Slider).last;
      await tester.drag(find.byType(Slider).at(3), const Offset(-200, 0));
      await settle(tester);
      expect(slider, findsOneWidget);
      expect(gateway.sent, hasLength(1));
      await tap(tester, find.widgetWithText(FilledButton, 'Move'));
      expect(gateway.sent.last.$1, 'blind_set_position');
      expect(gateway.sent.last.$3.keys, ['position']);

      gateway.refuse = true;
      await tester.pump(const Duration(seconds: 10));
      await settle(tester);
      expect(find.text('Pair with this gateway'), findsOneWidget);
      await close(tester);
    });
  }, skip: rustLoaded ? null : true);
}
