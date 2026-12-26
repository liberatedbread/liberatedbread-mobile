// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:liberated_bread_mobile/providers/casambi_provider.dart';
import 'package:liberated_bread_mobile/providers/settings_store_provider.dart';
import 'package:liberated_bread_mobile/services/casambi_cloud_service.dart';
import 'package:liberated_bread_mobile/services/casambi_network_store.dart';
import 'package:liberated_bread_mobile/widgets/casambi_network_panel.dart';

import '../fakes/in_memory_settings_store.dart';

const _light = '01:02:03:04:05:06';
const _uuid = '0a1b2c3d4e5f';

void main() {
  late InMemorySettingsStore settings;
  late ProviderContainer container;
  var status = 200;

  Future<void> show(WidgetTester tester) async {
    container = ProviderContainer(
      overrides: [
        settingsStoreProvider.overrideWithValue(settings),
        casambiCloudServiceProvider.overrideWith(
          (ref) => CasambiCloudService(
            client: MockClient(
              (request) async => http.Response(
                jsonEncode({
                  'id': 'n',
                  'session': 's',
                  'network': {
                    'name': 'Office',
                    'visitorKey': 'a' * 32,
                    'units': [
                      {'deviceID': 5, 'name': 'Desk'},
                    ],
                  },
                }),
                request.method == 'POST' ? status : 200,
              ),
            ),
          ),
        ),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: CasambiNetworkPanel(
                deviceId: _light,
                manufacturerData: const {
                  963: [1],
                },
                advertisedNetwork: (_, _) => _uuid,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  setUp(() {
    settings = InMemorySettingsStore();
    status = 200;
  });

  testWidgets('signing in ends at the choice of what to control', (
    tester,
  ) async {
    await show(tester);
    // The advertisement filled the network in.
    expect(find.text(_uuid), findsOneWidget);

    status = 401;
    await tester.enterText(
      find.widgetWithText(TextField, 'Network password'),
      'hunter2',
    );
    await tester.tap(find.text('Get the key'));
    await tester.pumpAndSettle();
    expect(find.textContaining('did not accept that password'), findsOneWidget);
    expect(settings.values, isEmpty);

    status = 200;
    await tester.tap(find.text('Get the key'));
    await tester.pumpAndSettle();
    expect(find.text('Office'), findsOneWidget);
    expect(settings.values.values.single, isNot(contains('hunter2')));

    await tester.tap(find.text('All lights'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Desk').last);
    await tester.pumpAndSettle();
    expect(
      container.read(casambiTargetProvider(_light)),
      const CasambiTarget(CasambiTargetKind.unit, 5, ''),
    );

    await tester.tap(find.text('Forget this network'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(settings.values, isNotEmpty);
    await tester.tap(find.text('Forget this network'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Forget'));
    await tester.pumpAndSettle();
    expect(settings.values, isEmpty);
    expect(find.text('Get the key'), findsOneWidget);
    expect(
      container.read(casambiTargetProvider(_light)),
      CasambiTarget.network,
    );
  });

  testWidgets('forgetting a network forgets it for every light seen', (
    tester,
  ) async {
    const other = '0A:0B:0C:0D:0E:0F';
    await CasambiNetworkStore(settings).save(
      CasambiNetwork(
        id: _uuid,
        key: 'c' * 32,
        name: 'Hall',
      ).withMember(_light).withMember(other),
    );
    await show(tester);
    // As opening the other light's screen does.
    expect(
      (await container.read(casambiNetworkProvider(other).future))?.name,
      'Hall',
    );

    await tester.tap(find.text('Forget this network'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Forget'));
    await tester.pumpAndSettle();
    expect(await container.read(casambiNetworkProvider(other).future), isNull);
  });

  testWidgets('a key can be typed, and has to look like one', (tester) async {
    await show(tester);
    await tester.tap(find.text('I already have the key'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Key'), 'short');
    await tester.ensureVisible(find.text('Save the key'));
    await tester.tap(find.text('Save the key'));
    await tester.pumpAndSettle();
    expect(find.textContaining('A key is 32'), findsOneWidget);

    await tester.enterText(find.widgetWithText(TextField, 'Key'), 'b' * 32);
    await tester.enterText(find.widgetWithText(TextField, 'Key number'), '7');
    await tester.ensureVisible(find.text('Save the key'));
    await tester.tap(find.text('Save the key'));
    await tester.pumpAndSettle();
    expect(find.textContaining('every light in the network'), findsOneWidget);
    final saved = await CasambiNetworkStore(settings).networkOf(_light);
    expect((saved?.id, saved?.key, saved?.keyId), (_uuid, 'b' * 32, 7));
  });

  testWidgets('a light of a network already signed in to just joins it', (
    tester,
  ) async {
    await CasambiNetworkStore(
      settings,
    ).save(CasambiNetwork(id: _uuid, key: 'c' * 32, name: 'Hall'));
    await show(tester);
    expect(find.text('Hall'), findsOneWidget);
    expect(find.text('Get the key'), findsNothing);
  });
}
