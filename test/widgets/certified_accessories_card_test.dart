// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/models/iot_device.dart';
import 'package:liberated_bread_mobile/providers/classic_printer_provider.dart';
import 'package:liberated_bread_mobile/services/classic_spp_service.dart';
import 'package:liberated_bread_mobile/services/external_accessory_spp_service.dart';
import 'package:liberated_bread_mobile/widgets/certified_accessories_card.dart';

const _channel = MethodChannel(ExternalAccessoryLink.channelName);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  var connected = <Map<String, Object?>>[];
  Object? pickerError;
  var pickerShown = 0;

  setUp(() {
    connected = [];
    pickerError = null;
    pickerShown = 0;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, (call) async {
          switch (call.method) {
            case 'accessories':
              return connected;
            case 'showPicker':
              pickerShown++;
              if (pickerError != null) throw pickerError!;
              connected = [
                {
                  'id': 3,
                  'name': 'PT-P710BT1234',
                  'manufacturer': 'Brother',
                  'serial': 'SN1',
                  'protocols': [brotherAccessoryProtocol],
                },
              ];
          }
          return null;
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, null);
  });

  Widget wrap(ClassicSppService service, void Function(IoTDevice) onOpen) =>
      ProviderScope(
        overrides: [classicSppServiceProvider.overrideWithValue(service)],
        child: MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: CertifiedAccessoriesCard(onOpen: onOpen),
            ),
          ),
        ),
      );

  testWidgets('connecting a printer through the system sheet lists it, and '
      'tapping it opens it under its accessory id', (tester) async {
    IoTDevice? opened;
    await tester.pumpWidget(
      wrap(ExternalAccessorySppService(), (d) => opened = d),
    );
    await tester.pumpAndSettle();
    expect(find.text('Connect a label printer'), findsOneWidget);

    await tester.tap(find.text('Connect a label printer'));
    await tester.pumpAndSettle();
    expect(pickerShown, 1);
    expect(find.text('PT-P710BT1234'), findsOneWidget);
    expect(find.text('Connect another printer'), findsOneWidget);

    await tester.tap(find.text('PT-P710BT1234'));
    expect(opened?.id, 'ea:SN1');
    expect(opened?.name, 'PT-P710BT1234');
  });

  testWidgets('a sheet that finds nothing says so', (tester) async {
    pickerError = PlatformException(code: 'picker_not_found');
    await tester.pumpWidget(wrap(ExternalAccessorySppService(), (_) {}));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Connect a label printer'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('No certified Bluetooth printer was found nearby'),
      findsOneWidget,
    );
  });

  testWidgets('renders nothing where Classic is not ExternalAccessory', (
    tester,
  ) async {
    const service = ClassicSppService.unavailable('no');
    expect(CertifiedAccessoriesCard.shownFor(service), isFalse);
    await tester.pumpWidget(wrap(service, (_) {}));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('certified-accessories')), findsNothing);
    expect(find.byType(Card), findsNothing);
  });

  testWidgets('an iPhone whose build declares no accessory protocol is told '
      'so, and is offered no sheet that could never find the printer', (
    tester,
  ) async {
    // What ClassicSppService.system returns on iOS while Info.plist has no
    // UISupportedExternalAccessoryProtocols (no Brother PPID yet).
    final service = ClassicSppService.ios(declared: false);
    expect(CertifiedAccessoriesCard.shownFor(service), isTrue);
    await tester.pumpWidget(wrap(service, (_) {}));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('certified-accessories-not-offered')),
      findsOneWidget,
    );
    expect(find.text('Bluetooth label printers'), findsOneWidget);
    expect(find.textContaining(brotherClassicNotOnIos), findsOneWidget);
    expect(find.byType(OutlinedButton), findsNothing);
    expect(find.text('Connect a label printer'), findsNothing);
    expect(pickerShown, 0);
  });

  testWidgets('with the protocol declared the card is the way in again', (
    tester,
  ) async {
    final service = ClassicSppService.ios(declared: true);
    expect(CertifiedAccessoriesCard.shownFor(service), isTrue);
    await tester.pumpWidget(wrap(service, (_) {}));
    await tester.pumpAndSettle();
    expect(find.text('Connect a label printer'), findsOneWidget);
  });
}
