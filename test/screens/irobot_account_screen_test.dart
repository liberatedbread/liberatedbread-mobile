// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:liberated_bread_mobile/providers/roomba_provider.dart';
import 'package:liberated_bread_mobile/providers/settings_store_provider.dart';
import 'package:liberated_bread_mobile/screens/irobot_account_screen.dart';
import 'package:liberated_bread_mobile/services/irobot_cloud_service.dart';
import 'package:liberated_bread_mobile/services/roomba_credential_store.dart';

import '../fakes/in_memory_settings_store.dart';
import '../helpers/spec_dtos.dart';

const _robotPassword = ':1:1486937829:gktkDoYpWaDxCfGh';

Map<String, Object?> _directory() => {
  'deployments': {
    'v011': {'httpBase': 'https://unauth3.prod.iot.irobotapi.com'},
  },
  'current_deployment': 'v011',
  'gigya': {'api_key': 'REGION-API-KEY', 'datacenter_domain': 'us1.gigya.com'},
};

const _dorita = {
  '3193C60472324700': {
    'password': _robotPassword,
    'name': 'Dorita',
    'sku': 'R980020',
  },
};

const _newOne = {
  '3176D6C8B1234567': {
    'password': _robotPassword,
    'name': 'Rosey',
    'sku': 'G185020',
  },
};

MockClient _irobot({
  Map<String, Object?>? loginOverride,
  Map<String, Object?> robots = _dorita,
}) => MockClient((request) async {
  final path = request.url.path;
  if (path.endsWith('/v1/discover/endpoints')) {
    return http.Response(jsonEncode(_directory()), 200);
  }
  if (path.endsWith('/accounts.login')) {
    return http.Response(
      jsonEncode(
        loginOverride ??
            {
              'errorCode': 0,
              'UID': 'uid-123',
              'UIDSignature': 'sig-abc',
              'signatureTimestamp': 1755129600,
              'sessionInfo': {'sessionToken': 'tok'},
            },
      ),
      200,
    );
  }
  if (path.endsWith('/v2/login')) {
    return http.Response(jsonEncode({'robots': robots}), 200);
  }
  return http.Response('unexpected ${request.url}', 404);
});

void main() {
  late InMemorySettingsStore settings;

  setUp(() => settings = InMemorySettingsStore());

  tearDown(() {
    TestWidgetsFlutterBinding.instance.platformDispatcher.views.first
        .resetPhysicalSize();
  });

  Widget wrap({
    Map<String, Object?>? loginOverride,
    Map<String, Object?> robots = _dorita,
  }) => ProviderScope(
    overrides: [
      settingsStoreProvider.overrideWithValue(settings),
      iRobotCloudServiceProvider.overrideWithValue(
        IRobotCloudService(
          client: _irobot(loginOverride: loginOverride, robots: robots),
        ),
      ),
      unreachableRoombaProvider.overrideWith(
        (ref, sku) async => sku == 'G185020' ? cloudOnlyRoomba : null,
      ),
    ],
    child: const MaterialApp(home: IRobotAccountScreen()),
  );

  void tall(WidgetTester tester) {
    tester.view.physicalSize = const Size(500, 2000);
    tester.view.devicePixelRatio = 1.0;
  }

  Future<void> pumpBusy(WidgetTester tester, {int rounds = 4}) async {
    for (var i = 0; i < rounds; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
  }

  Future<void> signIn(WidgetTester tester) async {
    await tester.enterText(
      find.widgetWithText(TextField, 'iRobot account email'),
      'someone@example.com',
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'iRobot account password'),
      'hunter2',
    );
    await tester.tap(find.text('Sign in and get my robots'));
    await pumpBusy(tester);
  }

  testWidgets('shows the iRobot sign-in form', (tester) async {
    tall(tester);
    await tester.pumpWidget(wrap());
    expect(find.text('iRobot sign-in'), findsOneWidget);
    expect(
      find.widgetWithText(TextField, 'iRobot account email'),
      findsOneWidget,
    );
    expect(find.text('Sign in and get my robots'), findsOneWidget);
  });

  testWidgets('signs in, saves the robot, reveals its password', (
    tester,
  ) async {
    tall(tester);
    await tester.pumpWidget(wrap());
    await signIn(tester);

    expect(find.text('Saved 1 robot to this device'), findsOneWidget);
    expect(find.text('Dorita'), findsOneWidget);
    expect(find.text('Password'), findsOneWidget);
    expect(find.text(_robotPassword), findsOneWidget);

    final saved = await RoombaCredentialStore(
      settings,
    ).credentials('3193C60472324700');
    expect(saved, isNotNull);
    expect(saved!.password, _robotPassword);
  });

  // iRobot hands out a password for every robot, and the page said that each
  // of them opens without asking for anything.
  testWidgets('a robot its password can\'t open is marked, and the others '
      'aren\'t', (tester) async {
    tall(tester);
    await tester.pumpWidget(wrap(robots: {..._dorita, ..._newOne}));
    await signIn(tester);

    expect(find.text('Saved 2 robots to this device'), findsOneWidget);
    expect(find.textContaining('Next, scan'), findsOneWidget);
    expect(find.text(cloudOnlyTitle), findsOneWidget);
    expect(find.text(cloudOnlyRoomba.name), findsOneWidget);
  });

  testWidgets('nobody is sent to scan for robots that won\'t open', (
    tester,
  ) async {
    tall(tester);
    await tester.pumpWidget(wrap(robots: _newOne));
    await signIn(tester);

    expect(find.text('Saved 1 robot to this device'), findsOneWidget);
    expect(find.textContaining('Next, scan'), findsNothing);
    expect(find.text(cloudOnlyTitle), findsOneWidget);
  });

  testWidgets('a rejected sign-in keeps the form and saves nothing', (
    tester,
  ) async {
    tall(tester);
    await tester.pumpWidget(
      wrap(
        loginOverride: {
          'errorCode': 403042,
          'errorMessage': 'Invalid LoginID or password',
        },
      ),
    );
    await signIn(tester);

    expect(find.text('Saved 1 robot to this device'), findsNothing);
    // The form is still up for a retry.
    expect(
      find.widgetWithText(TextField, 'iRobot account email'),
      findsOneWidget,
    );
    expect(
      find.text('someone@example.com'),
      findsOneWidget,
      reason: 'what was typed is still there',
    );
    expect(settings.values.keys.where((k) => k.startsWith('roomba.')), isEmpty);
  });
}
