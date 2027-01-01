// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// Sheets, dialogs and cards on the smallest phone at twice the text size: an
// overflow there cuts off what the user needs to read or press.
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/providers/ble_provider.dart';
import 'package:liberated_bread_mobile/providers/spec_codec_provider.dart';
import 'package:liberated_bread_mobile/services/spec_codec.dart';
import 'package:liberated_bread_mobile/widgets/device_credentials_card.dart';
import 'package:liberated_bread_mobile/widgets/entity_cards/ble_entity_action_card.dart';
import 'package:liberated_bread_mobile/widgets/print/add_system_printer_sheet.dart';
import 'package:liberated_bread_mobile/widgets/setpoint_control_card.dart';
import 'package:liberated_bread_mobile/widgets/unclaimed_actions.dart';

import '../fakes/fake_ble_service.dart';
import '../fakes/fake_spec_codec.dart';
import '../helpers/surface.dart';

EntityActionDto _action(String role, {List<String> params = const []}) =>
    EntityActionDto(
      role: role,
      serviceUuid: 's',
      characteristicUuid: 'c',
      commandName: role,
      userParams: params,
      fixedParams: const {},
    );

EntityDto _entity(String platform, List<EntityActionDto> actions) => EntityDto(
  options: const [],
  name: 'Bedroom blind',
  platform: platform,
  canNotify: false,
  hasFormat: false,
  onWhenNonzero: false,
  actions: actions,
  variants: const [],
);

Future<BuildContext> _pump(WidgetTester tester, Widget child) async {
  useSurface(tester, const Size(320, 568));
  tester.platformDispatcher.textScaleFactorTestValue = 2;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        bleServiceProvider.overrideWithValue(FakeBleService()),
        specCodecProvider.overrideWithValue(FakeSpecCodec()),
      ],
      child: MaterialApp(
        home: Scaffold(body: SingleChildScrollView(child: child)),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return tester.element(find.byType(SingleChildScrollView).first);
}

void main() {
  testWidgets('the system printer sheet', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    final context = await _pump(tester, const SizedBox());
    unawaited(
      showAddSystemPrinterSheet(
        context,
        printerName: 'Office printer',
        host: '192.168.1.20',
      ),
    );
    await tester.pumpAndSettle();
    debugDefaultTargetPlatformOverride = null;
    expect(tester.takeException(), isNull);
  });

  testWidgets('the credential dialog, with the keyboard up', (tester) async {
    final context = await _pump(tester, const SizedBox());
    tester.view.viewInsets = const FakeViewPadding(bottom: 250);
    addTearDown(tester.view.resetViewInsets);
    unawaited(
      promptForCredential(
        context,
        credential: NetworkCredentialDto(
          name: 'wifi_password',
          description: 'The password on the sticker under the device. ' * 4,
          neededBy: const [],
          mustBeAskedFor: true,
        ),
        onSave: (_) async {},
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('a cover\'s three buttons', (tester) async {
    await _pump(
      tester,
      BleEntityActionCard(
        deviceId: 'd',
        stateServiceUuid: null,
        specYaml: 'y',
        entity: _entity('cover', [
          _action('open_cover'),
          _action('close_cover'),
          _action('stop_cover'),
        ]),
      ),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('a setpoint with no range', (tester) async {
    await _pump(
      tester,
      SetpointControlCard(
        deviceId: 'd',
        stateServiceUuid: null,
        specYaml: 'y',
        entity: _entity('number', [
          _action('set_value', params: const ['v']),
        ]),
      ),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('a valued action', (tester) async {
    await _pump(
      tester,
      UnclaimedActions(
        actions: const [
          UnclaimedAction(
            role: 'set_color_temperature',
            takesValue: true,
            min: 0,
            max: 100,
          ),
        ],
        claimed: const {},
        onSend: (_) async {},
        onSendValue: (_, _) async => true,
      ),
    );
    expect(tester.takeException(), isNull);
  });
}
