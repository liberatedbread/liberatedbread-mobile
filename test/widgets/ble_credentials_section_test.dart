// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/providers/ble_provider.dart';
import 'package:liberated_bread_mobile/providers/settings_store_provider.dart';
import 'package:liberated_bread_mobile/providers/spec_codec_provider.dart';
import 'package:liberated_bread_mobile/services/ble_credentials.dart';
import 'package:liberated_bread_mobile/services/device_credential_store.dart';
import 'package:liberated_bread_mobile/services/spec_codec.dart';
import 'package:liberated_bread_mobile/widgets/ble_credentials_section.dart';
import 'package:liberated_bread_mobile/widgets/typed_command_widget.dart';

import '../fakes/fake_ble_service.dart';
import '../fakes/fake_spec_codec.dart';
import '../fakes/in_memory_settings_store.dart';

const _id = 'AA:BB:CC:DD:EE:03';
const _svc = '0000fff0-0000-1000-8000-00805f9b34fb';

const _password = NetworkCredentialDto(
  name: 'unlock_password',
  description: 'Eight bytes.',
  neededBy: ['open_lock'],
  mustBeAskedFor: true,
);

const _openLock = CommandDto(
  name: 'open_lock',
  description: '',
  isFixed: false,
  isEncodable: true,
  unsupportedEncoding: null,
  advanced: false,
  parameters: [
    ParameterDto(
      name: 'stored',
      valueType: 'bytes',
      userSettable: false,
      source: 'credential:unlock_password',
    ),
  ],
);

const _charDto = CharacteristicDto(
  uuid: '0000fff1-0000-1000-8000-00805f9b34fb',
  name: 'Command',
  canRead: false,
  canWrite: true,
  canNotify: false,
  commands: [_openLock],
  formatFields: [],
);

/// Fails the test if anything reads it.
class _Untouchable extends InMemorySettingsStore {
  @override
  Future<Map<String, String>> readAll() async => fail('opened the keychain');
}

void main() {
  late InMemorySettingsStore settings;
  late FakeSpecCodec codec;
  late FakeBleService ble;

  setUp(() {
    settings = InMemorySettingsStore();
    ble = FakeBleService();
  });

  Future<void> pump(
    WidgetTester tester, {
    List<NetworkCredentialDto> declared = const [_password],
  }) async {
    codec = FakeSpecCodec(networkCredentials: declared);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          bleServiceProvider.overrideWithValue(ble),
          specCodecProvider.overrideWithValue(codec),
          settingsStoreProvider.overrideWithValue(settings),
        ],
        child: const MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: Column(
                children: [
                  BleCredentialsSection(deviceId: _id, specYaml: 'yaml'),
                  TypedCommandWidget(
                    deviceId: _id,
                    serviceUuid: _svc,
                    specChar: _charDto,
                    specYaml: 'yaml',
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<Map<String, String>> held() =>
      DeviceCredentialStore(settings).credentials(bleCredentialIdentity(_id));

  Future<void> enter(WidgetTester tester, String value) async {
    await tester.tap(find.text('Enter unlock_password'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), value);
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
  }

  Future<void> send(WidgetTester tester, {String answer = 'Open lock'}) async {
    await tester.tap(find.widgetWithText(ElevatedButton, 'Send'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text(answer),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('asks for what is missing, keeps it as hex, can forget it', (
    tester,
  ) async {
    await pump(tester);
    await enter(tester, 'not hex');
    expect(await held(), isEmpty);
    expect(find.textContaining('Could not store'), findsOneWidget);

    await enter(tester, '0x01, AA 2f');
    expect(await held(), {'unlock_password': '01 aa 2f'});
    expect(find.text('Enter unlock_password'), findsNothing);

    await tester.tap(find.text('Forget saved keys'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Forget'));
    await tester.pumpAndSettle();
    expect(await held(), isEmpty);
    expect(find.text('Enter unlock_password'), findsOneWidget);
  });

  testWidgets('a device that needs none never opens the keychain', (
    tester,
  ) async {
    settings = _Untouchable();
    await pump(tester, declared: const []);
    expect(find.byType(Card), findsOneWidget, reason: 'only the command');
    await send(tester);
    expect(codec.encodedCredentials, isNull);
    expect(codec.encodeCalls, hasLength(1));
  });

  testWidgets('a command with a stored key asks, then sends with it', (
    tester,
  ) async {
    await DeviceCredentialStore(
      settings,
    ).save(bleCredentialIdentity(_id), 'unlock_password', '01aa');
    await pump(tester);
    await send(tester, answer: 'Cancel');
    expect(codec.encodeCalls, isEmpty);
    for (var press = 0; press < 2; press++) {
      await send(tester);
    }
    expect(codec.encodeCalls, hasLength(2), reason: 'it asks every time');
    expect(codec.encodedCredentials, {
      'unlock_password': [0x01, 0xAA],
    });
  });

  testWidgets('a key never entered is named, and nothing is sent', (
    tester,
  ) async {
    await pump(tester);
    await send(tester);
    expect(codec.encodeCalls, isEmpty);
    expect(
      find.textContaining('Enter unlock password for this device'),
      findsWidgets,
    );
  });
}
