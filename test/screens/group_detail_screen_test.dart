// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:liberated_bread_mobile/core/group_actions.dart';
import 'package:liberated_bread_mobile/core/pride_flags.dart' show Rgb;
import 'package:liberated_bread_mobile/providers/device_group_provider.dart';
import 'package:liberated_bread_mobile/services/group_runner.dart';
import 'package:liberated_bread_mobile/core/stop_signal.dart';
import 'package:liberated_bread_mobile/core/device_category.dart';
import 'package:liberated_bread_mobile/models/ble_discovered_service.dart';
import 'package:liberated_bread_mobile/providers/ble_provider.dart';
import 'package:liberated_bread_mobile/providers/device_spec_match_provider.dart';
import 'package:liberated_bread_mobile/providers/network_control_provider.dart';
import 'package:liberated_bread_mobile/providers/saved_device_provider.dart';
import 'package:liberated_bread_mobile/providers/scan_match_provider.dart';
import 'package:liberated_bread_mobile/providers/spec_codec_provider.dart';
import 'package:liberated_bread_mobile/screens/group_detail_screen.dart';
import 'package:liberated_bread_mobile/services/http_control_service.dart';
import 'package:liberated_bread_mobile/services/spec_codec.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../fakes/fake_ble_service.dart';
import '../fakes/fake_spec_codec.dart';
import '../helpers/spec_dtos.dart';

const _svc = '0000fff0-0000-1000-8000-00805f9b34fb';
const _chr = '0000fff1-0000-1000-8000-00805f9b34fb';

final _bulbSpec = _bleSpec('Example Smart Bulb', kind: 'light');

/// Something of this [kind], light or switch, that only goes on and off.
DeviceSpecDto _bleSpec(String name, {required String kind}) => testDeviceSpec(
  deviceName: name,
  manufacturer: 'Acme Corp',
  manufacturerStatus: 'abandoned',
  category: kind,
  serviceUuids: const [_svc],
  entities: [
    EntityDto(
      options: const [],
      name: name,
      platform: kind,
      canNotify: false,
      hasFormat: false,
      onWhenNonzero: false,
      actions: const [
        EntityActionDto(
          fixedParams: {},
          role: 'turn_on',
          serviceUuid: _svc,
          characteristicUuid: _chr,
          commandName: 'power_on',
          userParams: [],
        ),
        EntityActionDto(
          fixedParams: {},
          role: 'turn_off',
          serviceUuid: _svc,
          characteristicUuid: _chr,
          commandName: 'power_off',
          userParams: [],
        ),
      ],
      variants: const [],
    ),
  ],
);

DeviceSpecDto _wifiSpec(String name, {required String category}) =>
    testDeviceSpec(
      deviceName: name,
      manufacturer: 'Acme Corp',
      manufacturerStatus: 'active',
      protocol: 'wifi',
      category: category,
    );

late SharedPreferences _prefs;

/// FilledButton.tonalIcon builds a private FilledButton subclass, so match
/// by predicate rather than exact runtimeType.
FilledButton _buttonWith(WidgetTester tester, String label) =>
    tester.widget<FilledButton>(
      find.ancestor(
        of: find.textContaining(label),
        matching: find.byWidgetPredicate((w) => w is FilledButton),
      ),
    );

Map<String, Object> _twoBulbs() => {
  'saved_devices_v1': jsonEncode([
    for (final (id, name) in [
      ('AA:BB:CC:DD:EE:01', 'ACME_Living_Room'),
      ('AA:BB:CC:DD:EE:02', 'ACME_Bedroom'),
    ])
      {
        'id': id,
        'name': name,
        'lastSeen': '2026-08-11T10:00:00.000',
        'category': 'light',
        'specKey': 'Example Smart Bulb|Acme Corp',
      },
  ]),
};

/// A runner whose every run is a stream ERROR — the bug path the screen's
/// stream accounting must survive (per-device failures are events, not
/// errors, so only a runner defect produces this).
class _ErroringRunner extends GroupRunner {
  int runs = 0;
  _ErroringRunner({required super.ble, required super.codec});

  @override
  Stream<GroupRunEvent> run(
    GroupOp op,
    List<GroupMember> members, {
    Set<String> confirmed = const {},
    double? brightnessPercent,
    Rgb? color,
    int firstPosition = 0,
    required StopSignal stop,
  }) {
    runs++;
    return Stream<GroupRunEvent>.error(StateError('runner bug'));
  }
}

Widget _wrap(
  FakeBleService ble,
  FakeSpecCodec codec, {
  ScanGuess? guess,
  DeviceSpecDto? spec,
  List<Override> overrides = const [],
}) => ProviderScope(
  overrides: [
    ...overrides,
    sharedPreferencesProvider.overrideWithValue(_prefs),
    bleServiceProvider.overrideWithValue(ble),
    specCodecProvider.overrideWithValue(codec),
    scanGuessProvider.overrideWith((ref, identity) async => guess),
    specCatalogueProvider.overrideWith(
      (ref) async => FallbackSpecCatalogue.fromParsed(
        ref.watch(specCodecProvider),
        [(spec: spec ?? _bulbSpec, yaml: 'bulb-yaml')],
      ),
    ),
  ],
  child: const MaterialApp(
    home: GroupDetailScreen(category: DeviceCategory.light),
  ),
);

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues(_twoBulbs());
    _prefs = await SharedPreferences.getInstance();
  });

  FakeBleService writableBle() => FakeBleService(
    servicesToReturn: const [
      BleDiscoveredService(
        uuid: _svc,
        characteristics: [
          BleDiscoveredCharacteristic(
            uuid: _chr,
            canRead: false,
            canWrite: true,
            canNotify: false,
          ),
        ],
      ),
    ],
  );

  testWidgets('shows members with their supported operations', (tester) async {
    await tester.pumpWidget(_wrap(writableBle(), FakeSpecCodec()));
    await tester.pumpAndSettle();

    expect(find.text('Lights'), findsOneWidget);
    expect(find.text('ACME_Living_Room'), findsOneWidget);
    expect(find.text('ACME_Bedroom'), findsOneWidget);
    // Pre-run rows say what each member's spec resolves.
    expect(find.text('Turn all on · Turn all off'), findsNWidgets(2));
  });

  testWidgets('brightness is disabled when no member resolves it, '
      'battery is always offered', (tester) async {
    await tester.pumpWidget(_wrap(writableBle(), FakeSpecCodec()));
    await tester.pumpAndSettle();

    expect(_buttonWith(tester, 'Set brightness').onPressed, isNull);
    expect(_buttonWith(tester, 'Set colour').onPressed, isNull);
    expect(find.text('Set brightness · 0 of 2'), findsOneWidget);
    expect(_buttonWith(tester, 'Read batteries').onPressed, isNotNull);
  });

  testWidgets('commands stay enabled while a member may match on connect', (
    tester,
  ) async {
    // One member with no stored spec at all: its row promises a match on
    // connect, so the verbs must stay tappable — the runner reports the
    // honest per-device skip if the match never comes.
    SharedPreferences.setMockInitialValues({
      'saved_devices_v1': jsonEncode([
        {
          'id': 'AA:BB:CC:DD:EE:03',
          'name': 'Unmatched',
          'lastSeen': '2026-08-11T10:00:00.000',
          'category': 'light',
        },
      ]),
    });
    _prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(_wrap(writableBle(), FakeSpecCodec()));
    await tester.pumpAndSettle();

    expect(find.text('Kind unknown — will match on connect'), findsOneWidget);
    expect(_buttonWith(tester, 'Turn all on').onPressed, isNotNull);
    expect(_buttonWith(tester, 'Set brightness').onPressed, isNotNull);
    expect(find.text('Set brightness · 0 of 1'), findsOneWidget);
  });

  testWidgets('resolving guesses read as waiting, not as forgotten members', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'saved_devices_v1': jsonEncode([
        {
          'id': 'AA:BB:CC:DD:EE:04',
          'name': 'Mystery',
          'lastSeen': '2026-08-11T10:00:00.000',
        },
      ]),
    });
    _prefs = await SharedPreferences.getInstance();
    final never = Completer<ScanGuess?>();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(_prefs),
          bleServiceProvider.overrideWithValue(writableBle()),
          specCodecProvider.overrideWithValue(FakeSpecCodec()),
          scanGuessProvider.overrideWith((ref, identity) => never.future),
          specCatalogueProvider.overrideWith(
            (ref) async => FallbackSpecCatalogue.fromParsed(
              ref.watch(specCodecProvider),
              const [],
            ),
          ),
        ],
        child: const MaterialApp(
          home: GroupDetailScreen(category: DeviceCategory.light),
        ),
      ),
    );
    // pump, not pumpAndSettle: the spinner animates for as long as the guess
    // pass is in flight, which here is forever.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.textContaining('may have been forgotten'), findsNothing);
  });

  testWidgets('a failed guess pass gets an error and a retry, not a spinner', (
    tester,
  ) async {
    // autoGroupsProvider is not autoDispose: once it settles in error,
    // nothing re-runs it short of an explicit refresh — so a settled error
    // must render as an error with a retry, never as an eternal spinner or
    // a false claim about forgotten members.
    SharedPreferences.setMockInitialValues({
      'saved_devices_v1': jsonEncode([
        {
          'id': 'AA:BB:CC:DD:EE:04',
          'name': 'Mystery',
          'lastSeen': '2026-08-11T10:00:00.000',
        },
      ]),
    });
    _prefs = await SharedPreferences.getInstance();
    var failGuesses = true;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(_prefs),
          bleServiceProvider.overrideWithValue(writableBle()),
          specCodecProvider.overrideWithValue(FakeSpecCodec()),
          scanGuessProvider.overrideWith((ref, identity) async {
            if (failGuesses) throw Exception('catalogue unavailable');
            return null;
          }),
          specCatalogueProvider.overrideWith(
            (ref) async => FallbackSpecCatalogue.fromParsed(
              ref.watch(specCodecProvider),
              const [],
            ),
          ),
        ],
        child: const MaterialApp(
          home: GroupDetailScreen(category: DeviceCategory.light),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.textContaining('may have been forgotten'), findsNothing);
    expect(find.text('Try again'), findsOneWidget);

    failGuesses = false;
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();

    // The retry re-ran the pass; with no guess, the bucket is just empty.
    expect(find.text('Try again'), findsNothing);
    expect(find.textContaining('may have been forgotten'), findsOneWidget);
  });

  testWidgets('turn all off runs the group and reports per-device outcomes', (
    tester,
  ) async {
    final ble = writableBle();
    final codec = FakeSpecCodec(encoded: Uint8List.fromList(const [9, 9]));
    await tester.pumpWidget(_wrap(ble, codec));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Turn all off'));
    await tester.pumpAndSettle();

    // Both bulbs got the encoded command, one connection at a time.
    expect(ble.events, [
      'connect:AA:BB:CC:DD:EE:01',
      'disconnect:AA:BB:CC:DD:EE:01',
      'connect:AA:BB:CC:DD:EE:02',
      'disconnect:AA:BB:CC:DD:EE:02',
    ]);
    expect(ble.writes, hasLength(2));
    expect(ble.writes.first.value, const [9, 9]);
    expect(codec.encodeCalls.first.commandName, 'power_off');
    expect(find.text('1 command sent'), findsNWidgets(2));
  });

  // Nobody was asked about it, so it had better be what its name says.
  for (final (kind, row, writes) in [
    ('light', '1 command sent', 1),
    ('switch', 'Skipped — Needs your OK. Open it first', 0),
  ]) {
    testWidgets('among the lights by its name alone, a $kind is '
        '${writes == 0 ? 'left alone' : 'switched'}', (tester) async {
      SharedPreferences.setMockInitialValues({
        'saved_devices_v1': jsonEncode([
          {
            'id': 'AA:BB:CC:DD:EE:05',
            'name': 'ACME_Hall',
            'lastSeen': '2026-08-11T10:00:00.000',
          },
        ]),
      });
      _prefs = await SharedPreferences.getInstance();
      final ble = writableBle();
      final codec = FakeSpecCodec();
      await tester.pumpWidget(
        _wrap(
          ble,
          codec,
          guess: const ScanGuess(
            deviceName: 'Example Smart Bulb',
            manufacturer: 'Acme Corp',
            confidence: MatchConfidence.likely,
            otherMatches: 0,
            manufacturerAgreed: true,
            category: DeviceCategory.light,
          ),
          overrides: [
            groupRunnerProvider.overrideWithValue(
              GroupRunner(
                ble: ble,
                codec: codec,
                resolveSpec: (member, services) async =>
                    (spec: _bleSpec('Hall', kind: kind), yaml: 'hall-yaml'),
              ),
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.textContaining('Turn all on'));
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text(row), findsOneWidget);
      expect(ble.writes, hasLength(writes));
    });
  }

  testWidgets('a colour is picked once and sent to every light', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final spec = testDeviceSpec(
      deviceName: 'Example Smart Bulb',
      manufacturer: 'Acme Corp',
      manufacturerStatus: 'abandoned',
      category: 'light',
      serviceUuids: const [_svc],
      entities: const [
        EntityDto(
          options: [],
          name: 'Bulb',
          platform: 'light',
          canNotify: false,
          hasFormat: false,
          onWhenNonzero: false,
          actions: [
            EntityActionDto(
              fixedParams: {},
              role: 'set_color',
              serviceUuid: _svc,
              characteristicUuid: _chr,
              commandName: 'set_rgb',
              userParams: ['red', 'green', 'blue'],
            ),
          ],
          variants: [],
        ),
      ],
    );
    final codec = FakeSpecCodec(spec: spec);
    await tester.pumpWidget(_wrap(writableBle(), codec, spec: spec));
    await tester.pumpAndSettle();

    Future<void> openColours() async {
      final button = find.ancestor(
        of: find.text('Set colour'),
        matching: find.byWidgetPredicate((w) => w is FilledButton),
      );
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pumpAndSettle();
    }

    await openColours();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(codec.encodeCalls, isEmpty);

    await openColours();
    await tester.tap(find.bySemanticsLabel('Red'));
    await tester.pumpAndSettle();
    expect(codec.encodeCalls, hasLength(2));
    for (final call in codec.encodeCalls) {
      expect(call.params, {'red': 255, 'green': 0, 'blue': 0});
    }
  });

  testWidgets('a stream error releases the buttons for the next run', (
    tester,
  ) async {
    // An error is followed by done on the same stream; decrementing the
    // live-stream count on both drove it negative and latched the screen
    // in "running" forever — one runner bug, no way to try again.
    final ble = writableBle();
    final codec = FakeSpecCodec();
    final runner = _ErroringRunner(ble: ble, codec: codec);
    await tester.pumpWidget(
      _wrap(
        ble,
        codec,
        overrides: [groupRunnerProvider.overrideWithValue(runner)],
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Turn all off'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Turn all off'));
    await tester.pumpAndSettle();

    // The second tap started a second run: the buttons came back.
    expect(runner.runs, 2);
  });

  testWidgets('a device the run cannot reach reads as failed, not silent', (
    tester,
  ) async {
    final ble = writableBle()..connectError = Exception('nope');
    await tester.pumpWidget(_wrap(ble, FakeSpecCodec()));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Turn all off'));
    await tester.pumpAndSettle();

    expect(find.text('Could not reach this device.'), findsNWidgets(2));
    expect(find.byIcon(Icons.error_outline), findsNWidgets(2));
  });

  testWidgets(
    'a mixed group runs both transports: BLE writes and a network send '
    'from one tap',
    (tester) async {
      // One saved bulb (BLE) and one saved Wi-Fi light in the same category
      // bucket — the arbitrary-grouping case, on the automatic group.
      SharedPreferences.setMockInitialValues({
        ..._twoBulbs(),
        'saved_network_devices_v1': jsonEncode([
          {
            'id': 'hn:strip.local',
            'name': 'Wifi Strip',
            'lastSeen': '2026-08-11T10:00:00.000',
            'host': '192.0.2.9',
            'ssdpPort': 8060,
            'category': 'light',
            'specKey': 'Wifi Strip|Acme Corp',
          },
        ]),
      });
      _prefs = await SharedPreferences.getInstance();

      final wifiSpec = _wifiSpec('Wifi Strip', category: 'light');
      const wifiPower = NetworkEntityDto(
        name: 'Power',
        platform: 'light',
        stateCommand: '',
        transport: 'http',
        isInstanced: false,
        options: [],
        actions: [
          NetworkActionDto(
            role: 'turn_off',
            commandName: 'strip_off',
            transport: 'http',
            userParams: [],
            readBack: [],
            credentials: [],
            instanceParams: [],
          ),
        ],
      );

      final received = <Uri>[];
      final ble = writableBle();
      final codec = FakeSpecCodec(
        spec: _bulbSpec,
        networkEntities: (targets) => const [wifiPower],
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(_prefs),
            bleServiceProvider.overrideWithValue(ble),
            specCodecProvider.overrideWithValue(codec),
            scanGuessProvider.overrideWith((ref, identity) async => null),
            specCatalogueProvider.overrideWith(
              (ref) async => FallbackSpecCatalogue.fromParsed(
                ref.watch(specCodecProvider),
                [
                  (spec: _bulbSpec, yaml: 'bulb-yaml'),
                  (spec: wifiSpec, yaml: 'wifi-yaml'),
                ],
              ),
            ),
            httpControlClientProvider.overrideWithValue(
              HttpControlClient(
                httpClient: MockClient((request) async {
                  received.add(request.url);
                  return http.Response('', 200);
                }),
              ),
            ),
          ],
          child: const MaterialApp(
            home: GroupDetailScreen(category: DeviceCategory.light),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Both transports' members render in the one group.
      expect(find.text('ACME_Living_Room'), findsOneWidget);
      expect(find.text('Wifi Strip'), findsOneWidget);

      // The strip's pre-run summary also reads "Turn all off", so target the
      // button explicitly.
      await tester.tap(
        find.ancestor(
          of: find.text('Turn all off'),
          matching: find.byWidgetPredicate((w) => w is FilledButton),
        ),
      );
      await tester.pumpAndSettle();

      // The bulbs got their GATT writes, the strip its HTTP POST — one tap.
      expect(ble.writes, hasLength(2));
      expect(received.single.path, '/fake/strip_off');
      expect(find.text('1 command sent'), findsNWidgets(3));
    },
  );

  group('a group with more in it than lights', () {
    NetworkActionDto action(String role) => NetworkActionDto(
      role: role,
      commandName: 'plug_$role',
      transport: 'http',
      userParams: const [],
      readBack: const [],
      credentials: const [],
      instanceParams: const [],
    );

    /// Opens "Evening": the two bulbs, a smart plug, and a Bluetooth device
    /// saved without a name before anything knew it was a fan. [sent] hears
    /// what the plug is told.
    Future<FakeBleService> openEvening(
      WidgetTester tester,
      List<String> sent,
    ) async {
      SharedPreferences.setMockInitialValues({
        'saved_devices_v1': jsonEncode([
          ...jsonDecode(_twoBulbs()['saved_devices_v1']! as String) as List,
          {
            'id': 'AA:BB:CC:DD:EE:03',
            'name': '',
            'lastSeen': '2026-08-11T10:00:00.000',
          },
        ]),
        'saved_network_devices_v1': jsonEncode([
          {
            'id': 'hn:plug.local',
            'name': 'Desk strip',
            'lastSeen': '2026-08-11T10:00:00.000',
            'host': '192.0.2.9',
            'ssdpPort': 80,
            'category': 'switch',
            'specKey': 'Wifi Plug|Acme Corp',
          },
        ]),
        'device_groups_v1': jsonEncode([
          {
            'id': 'evening',
            'name': 'Evening',
            'deviceIds': [
              'AA:BB:CC:DD:EE:01',
              'AA:BB:CC:DD:EE:02',
              'AA:BB:CC:DD:EE:03',
              'net:hn:plug.local',
            ],
          },
        ]),
      });
      _prefs = await SharedPreferences.getInstance();
      final ble = writableBle();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(_prefs),
            bleServiceProvider.overrideWithValue(ble),
            specCodecProvider.overrideWithValue(
              FakeSpecCodec(
                spec: _bulbSpec,
                networkEntities: (targets) => [
                  NetworkEntityDto(
                    name: 'Outlet',
                    platform: 'switch',
                    deviceClass: 'outlet',
                    stateCommand: '',
                    transport: 'http',
                    isInstanced: false,
                    options: const [],
                    actions: [action('turn_on'), action('turn_off')],
                  ),
                ],
              ),
            ),
            specCatalogueProvider.overrideWith(
              (ref) async => FallbackSpecCatalogue.fromParsed(
                ref.watch(specCodecProvider),
                [
                  (spec: _bulbSpec, yaml: 'bulb-yaml'),
                  (
                    spec: _wifiSpec('Wifi Plug', category: 'switch'),
                    yaml: 'plug-yaml',
                  ),
                ],
              ),
            ),
            groupRunnerProvider.overrideWith(
              (ref) => GroupRunner(
                ble: ble,
                codec: ref.watch(specCodecProvider),
                resolveSpec: (member, services) async =>
                    (spec: _bleSpec('Fan', kind: 'switch'), yaml: 'fan-yaml'),
              ),
            ),
            httpControlClientProvider.overrideWithValue(
              HttpControlClient(
                httpClient: MockClient((request) async {
                  sent.add(request.url.path);
                  return http.Response('', 200);
                }),
              ),
            ),
          ],
          child: const MaterialApp(home: GroupDetailScreen(groupId: 'evening')),
        ),
      );
      await tester.pumpAndSettle();
      return ble;
    }

    Future<void> press(WidgetTester tester, String label) async {
      await tester.tap(
        find.ancestor(
          of: find.textContaining(label),
          matching: find.byWidgetPredicate((w) => w is FilledButton),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> answer(WidgetTester tester, String label) async {
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text(label),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('is asked about first, and a no switches nothing', (
      tester,
    ) async {
      final sent = <String>[];
      final ble = await openEvening(tester, sent);

      await press(tester, 'Turn all off');

      expect(find.text('Turn all off?'), findsOneWidget);
      // By name, and not the bulbs, which are what the button is for.
      expect(
        find.text(
          'Make sure none of these has to stay on:\n\n'
          '• Unknown device: not identified yet\n'
          '• Desk strip: whatever it powers',
        ),
        findsOneWidget,
      );

      await answer(tester, 'Cancel');
      expect(ble.events, isEmpty);
      expect(sent, isEmpty);
      expect(
        _buttonWith(tester, 'Turn all off').onPressed,
        isNotNull,
        reason: 'a no is not a run',
      );
    });

    testWidgets('is switched, lights and all, on a yes', (tester) async {
      final sent = <String>[];
      final ble = await openEvening(tester, sent);

      await press(tester, 'Turn all on');
      expect(
        find.textContaining('safe to switch on with nobody beside it'),
        findsOneWidget,
      );
      await answer(tester, 'Turn all on');

      expect(ble.writes, hasLength(3), reason: 'both bulbs and the fan');
      expect(sent, ['/fake/plug_turn_on']);
    });

    testWidgets('is read without a question', (tester) async {
      final ble = await openEvening(tester, []);
      await press(tester, 'Read batteries');
      expect(find.byType(AlertDialog), findsNothing);
      expect(ble.events, isNotEmpty);
    });
  });
}
