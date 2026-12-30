// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// Where a tap on a eufyMake printer the scan found goes: to the printer when
// its keys are here, and to the sign-in when they are not.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/models/network_device.dart';
import 'package:liberated_bread_mobile/providers/eufy_provider.dart';
import 'package:liberated_bread_mobile/providers/settings_store_provider.dart';
import 'package:liberated_bread_mobile/providers/spec_pack_provider.dart';
import 'package:liberated_bread_mobile/screens/eufy_account_screen.dart';
import 'package:liberated_bread_mobile/screens/eufy_printer_launcher.dart';
import 'package:liberated_bread_mobile/screens/uv_printer_screen.dart';
import 'package:liberated_bread_mobile/services/eufy_cloud_service.dart';
import 'package:liberated_bread_mobile/services/eufy_credential_store.dart';
import 'package:liberated_bread_mobile/services/uv/e1_printer.dart';

import '../fakes/in_memory_settings_store.dart';

const _did = 'USPRAKM-012345-ABCDE';

NetworkDevice _found([String did = _did]) => NetworkDevice(
  host: '192.168.1.40',
  name: did,
  txt: {'p2p_did': did},
  sources: const {NetworkDiscoverySource.lanProbe},
  discoveredAt: DateTime(2026),
);

EufyAccount _account(List<EufyDevice> devices) => EufyAccount(
  userId: 'user-1',
  email: 'someone@example.com',
  broker: 'broker.example',
  devices: devices,
);

const _e1 = EufyDevice(
  stationSn: 'ST-001',
  secretKey: '00',
  name: 'Garage E1',
  model: 'V8260',
  p2pDid: _did,
);

const _m5 = EufyDevice(
  stationSn: 'ST-002',
  secretKey: '00',
  name: 'Shed M5',
  model: 'V8111',
  p2pDid: 'USPRAKM-999999-ZZZZZ',
);

void main() {
  group('eufyDeviceFor', () {
    test('is the printer of the account with that id', () {
      expect(eufyDeviceFor(_account([_m5, _e1]), _did), same(_e1));
    });

    test('is nothing without a sign-in, or for a stranger\'s printer', () {
      expect(eufyDeviceFor(null, _did), isNull);
      expect(eufyDeviceFor(_account([_m5]), _did), isNull);
    });

    test('is the one printer the cloud sent no id for', () {
      const unnamed = EufyDevice(stationSn: 'ST-003', secretKey: '00');
      expect(eufyDeviceFor(_account([_m5, unnamed]), _did), same(unnamed));
      // Two of them: no telling which.
      const other = EufyDevice(stationSn: 'ST-004', secretKey: '00');
      expect(eufyDeviceFor(_account([unnamed, other]), _did), isNull);
    });
  });

  test('only a reply with a P2P id is a eufyMake printer', () {
    expect(eufyP2pDidOf(_found()), _did);
    expect(
      eufyP2pDidOf(
        NetworkDevice(
          host: '192.168.1.2',
          name: 'Hue',
          sources: const {NetworkDiscoverySource.lanProbe},
          discoveredAt: DateTime(2026),
        ),
      ),
      isNull,
    );
  });

  group('a tap on a found printer', () {
    late InMemorySettingsStore settings;
    late E1Printer printer;

    setUp(() {
      settings = InMemorySettingsStore();
      printer = E1Printer(
        id: _e1.stationSn,
        name: 'Garage E1',
        connect: (_) async => throw Exception('not in this test'),
        isNearby: () async => false,
      );
    });

    Future<void> tap(WidgetTester tester, {NetworkDevice? device}) async {
      tester.view.physicalSize = const Size(500, 2600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            settingsStoreProvider.overrideWithValue(settings),
            prefsSettingsStoreProvider.overrideWith(
              (ref) async => InMemorySettingsStore(),
            ),
            e1PrintersProvider.overrideWith((ref) {
              final account = ref.watch(
                eufyAccountProvider.select((a) => a.valueOrNull),
              );
              return [
                if (account?.devices.any((d) => d.stationSn == printer.id) ??
                    false)
                  printer,
              ];
            }),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: Consumer(
                builder: (context, ref, _) => TextButton(
                  onPressed: () => openEufyPrinter(
                    context: context,
                    ref: ref,
                    device: device ?? _found(),
                  ),
                  child: const Text('Found printer'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Found printer'));
      await tester.pumpAndSettle();
    }

    /// Take the screens down, and the printer's timers with them.
    Future<void> close(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox());
      unawaited(printer.dispose());
      await tester.pump(const Duration(minutes: 2));
    }

    testWidgets('goes to the sign-in when none is stored', (tester) async {
      await tap(tester);
      expect(find.byType(EufyAccountScreen), findsOneWidget);
      expect(find.byType(UvPrinterScreen), findsNothing);

      // Backing out says nothing and opens nothing.
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byType(UvPrinterScreen), findsNothing);
      expect(find.byType(SnackBar), findsNothing);
      await close(tester);
    });

    testWidgets('goes on to the printer once signed in', (tester) async {
      await tap(tester);
      expect(find.byType(EufyAccountScreen), findsOneWidget);

      // What the sign-in screen does when it works.
      await EufyCredentialStore(settings).save(_account([_e1]));
      ProviderScope.containerOf(
        tester.element(find.byType(EufyAccountScreen)),
      ).invalidate(eufyAccountProvider);
      await tester.pageBack();
      await tester.pumpAndSettle();

      expect(find.byType(UvPrinterScreen), findsOneWidget);
      expect(find.text('Garage E1'), findsWidgets);
      await close(tester);
    });

    testWidgets('goes straight to the printer of a stored sign-in', (
      tester,
    ) async {
      await EufyCredentialStore(settings).save(_account([_e1]));
      await tap(tester);
      expect(find.byType(EufyAccountScreen), findsNothing);
      expect(find.byType(UvPrinterScreen), findsOneWidget);
      await close(tester);
    });

    testWidgets('says so when the account has it and it is no E1', (
      tester,
    ) async {
      await EufyCredentialStore(settings).save(_account([_m5]));
      await tap(tester, device: _found(_m5.p2pDid!));
      expect(find.byType(UvPrinterScreen), findsNothing);
      expect(find.textContaining('plastic'), findsOneWidget);
      await close(tester);
    });

    testWidgets('asks for the right account when this one lacks it', (
      tester,
    ) async {
      await EufyCredentialStore(settings).save(_account([_m5]));
      await tap(tester);
      expect(find.byType(EufyAccountScreen), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.textContaining('has no printer with the id'), findsOneWidget);
      await close(tester);
    });
  });
}
