// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/models/ble_discovered_service.dart';
import 'package:liberated_bread_mobile/providers/ble_provider.dart';
import 'package:liberated_bread_mobile/providers/spec_codec_provider.dart';
import 'package:liberated_bread_mobile/services/ble_service.dart';
import 'package:liberated_bread_mobile/services/spec_codec.dart';
import 'package:liberated_bread_mobile/widgets/decoded_value_widget.dart';
import 'package:liberated_bread_mobile/widgets/raw_characteristic_widget.dart';

import '../fakes/fake_ble_service.dart';
import '../fakes/fake_spec_codec.dart';

Widget _wrap(Widget child, FakeBleService fake) => ProviderScope(
  overrides: [bleServiceProvider.overrideWithValue(fake)],
  child: MaterialApp(
    home: Scaffold(body: ListView(children: [child])),
  ),
);

/// Tap send, and answer the first-write confirmation when it comes up.
Future<void> _tapSend(WidgetTester tester) async {
  await tester.tap(find.byIcon(Icons.send));
  await tester.pumpAndSettle();
  final confirm = find.widgetWithText(FilledButton, 'Write');
  if (confirm.evaluate().isNotEmpty) await tester.tap(confirm);
}

const _charUuid = '00002a19-0000-1000-8000-00805f9b34fb';
const _serviceUuid = '0000180f-0000-1000-8000-00805f9b34fb';

void main() {
  testWidgets('readable characteristic shows hex value after read', (
    tester,
  ) async {
    final fake = FakeBleService(
      readValues: {
        _charUuid: const [0x55, 0xaa],
      },
    );
    await tester.pumpWidget(
      _wrap(
        const RawCharacteristicWidget(
          deviceId: '01',
          serviceUuid: _serviceUuid,
          characteristic: BleDiscoveredCharacteristic(
            uuid: _charUuid,
            canRead: true,
            canWrite: false,
            canNotify: false,
          ),
        ),
        fake,
      ),
    );

    await tester.pumpAndSettle();
    expect(find.text('55 aa'), findsOneWidget);
  });

  testWidgets('Ember DSK is read only after an explicit request', (
    tester,
  ) async {
    const dskUuid = 'fc54000e-236c-4c94-8fa9-944a3e5353fa';
    final fake = FakeBleService(
      readValues: const {
        dskUuid: [1, 2, 3],
      },
    );
    await tester.pumpWidget(
      _wrap(
        const RawCharacteristicWidget(
          deviceId: '01',
          serviceUuid: 'fc543622-236c-4c94-8fa9-944a3e5353fa',
          characteristic: BleDiscoveredCharacteristic(
            uuid: dskUuid,
            canRead: true,
            canWrite: false,
            canNotify: false,
          ),
        ),
        fake,
      ),
    );
    await tester.pumpAndSettle();

    expect(fake.reads, isEmpty);
    expect(find.text('(no value)'), findsOneWidget);

    await tester.tap(find.byTooltip('Read this characteristic again'));
    await tester.pumpAndSettle();

    expect(fake.reads.map((read) => read.charUuid), [dskUuid]);
    expect(find.text('01 02 03'), findsOneWidget);
  });

  testWidgets('read error is surfaced in the subtitle', (tester) async {
    final fake = FakeBleService(readError: StateError('denied'));
    await tester.pumpWidget(
      _wrap(
        const RawCharacteristicWidget(
          deviceId: '01',
          serviceUuid: _serviceUuid,
          characteristic: BleDiscoveredCharacteristic(
            uuid: _charUuid,
            canRead: true,
            canWrite: false,
            canNotify: false,
          ),
        ),
        fake,
      ),
    );

    await tester.pumpAndSettle();
    expect(
      find.textContaining('Could not read this characteristic'),
      findsOneWidget,
    );
    expect(find.textContaining('Bad state'), findsNothing);
  });

  testWidgets('writable characteristic writes parsed hex bytes', (
    tester,
  ) async {
    final fake = FakeBleService();
    await tester.pumpWidget(
      _wrap(
        const RawCharacteristicWidget(
          deviceId: '01',
          serviceUuid: _serviceUuid,
          characteristic: BleDiscoveredCharacteristic(
            uuid: _charUuid,
            canRead: false,
            canWrite: true,
            canWriteWithoutResponse: true,
            canNotify: false,
          ),
        ),
        fake,
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), '01 aa ff');
    await _tapSend(tester);
    await tester.pumpAndSettle();

    expect(fake.writes.length, 1);
    expect(fake.writes.single.value, const [0x01, 0xaa, 0xff]);
    expect(find.textContaining('Wrote 01 aa ff'), findsOneWidget);
  });

  testWidgets('a raw write re-reads the same service\'s decoded reading', (
    tester,
  ) async {
    // The write-only hex row sits under a DecodedValueWidget of the same
    // service, and it wrote straight to the BLE service — skipping the
    // service-write bump every spec card makes — so the reading above it
    // stayed on its first read after the bytes changed it. Fails on the old
    // row: the status characteristic is read once, not twice.
    const statusUuid = '0000fff2-0000-1000-8000-00805f9b34fb';
    const writeUuid = '0000fff3-0000-1000-8000-00805f9b34fb';
    final fake = FakeBleService(
      readValues: const {
        statusUuid: [1, 80],
      },
    );
    final codec = FakeSpecCodec(
      decoded: const [
        DecodedValueDto(
          name: 'power_state',
          valueType: 'bool',
          display: 'on',
          boolValue: true,
        ),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          bleServiceProvider.overrideWithValue(fake),
          specCodecProvider.overrideWithValue(codec),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: ListView(
              children: const [
                DecodedValueWidget(
                  deviceId: '01',
                  serviceUuid: _serviceUuid,
                  specYaml: 'y',
                  specChar: CharacteristicDto(
                    uuid: statusUuid,
                    name: 'Status',
                    canRead: true,
                    canWrite: false,
                    canNotify: false,
                    commands: [],
                    formatFields: [
                      FormatFieldDto(
                        name: 'power_state',
                        fieldType: 'bool',
                        offset: 0,
                        length: 1,
                      ),
                    ],
                  ),
                  canRead: true,
                  canNotify: false,
                ),
                RawCharacteristicWidget(
                  deviceId: '01',
                  serviceUuid: _serviceUuid,
                  writeOnly: true,
                  characteristic: BleDiscoveredCharacteristic(
                    uuid: writeUuid,
                    canRead: false,
                    canWrite: true,
                    canNotify: false,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    int statusReads() =>
        fake.reads.where((r) => r.charUuid == statusUuid).length;
    expect(statusReads(), 1);

    await tester.enterText(find.byType(TextField), '01 00');
    await _tapSend(tester);
    await tester.pumpAndSettle();

    expect(fake.writes.single.value, const [0x01, 0x00]);
    expect(statusReads(), 2, reason: 'the raw write must re-read the status');
  });

  testWidgets('invalid hex is rejected without a write', (tester) async {
    final fake = FakeBleService();
    await tester.pumpWidget(
      _wrap(
        const RawCharacteristicWidget(
          deviceId: '01',
          serviceUuid: _serviceUuid,
          characteristic: BleDiscoveredCharacteristic(
            uuid: _charUuid,
            canRead: false,
            canWrite: true,
            canNotify: false,
          ),
        ),
        fake,
      ),
    );
    await tester.pumpAndSettle();

    // `zz` no longer reaches the parser (the field filters it out); an odd
    // digit count is what the parser still has to reject.
    await tester.enterText(find.byType(TextField), 'abc');
    await _tapSend(tester);
    await tester.pumpAndSettle();

    expect(fake.writes, isEmpty);
    expect(find.textContaining('Invalid hex'), findsOneWidget);
  });

  testWidgets('read-only characteristic offers no write field', (tester) async {
    await tester.pumpWidget(
      _wrap(
        const RawCharacteristicWidget(
          deviceId: '01',
          serviceUuid: _serviceUuid,
          characteristic: BleDiscoveredCharacteristic(
            uuid: _charUuid,
            canRead: true,
            canWrite: false,
            canNotify: false,
          ),
        ),
        FakeBleService(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(TextField), findsNothing);
  });

  testWidgets('non-readable characteristic renders no-value placeholder', (
    tester,
  ) async {
    await tester.pumpWidget(
      _wrap(
        const RawCharacteristicWidget(
          deviceId: '01',
          serviceUuid: _serviceUuid,
          characteristic: BleDiscoveredCharacteristic(
            uuid: _charUuid,
            canRead: false,
            canWrite: true,
            canNotify: false,
          ),
        ),
        FakeBleService(),
      ),
    );

    await tester.pumpAndSettle();
    expect(find.text('(no value)'), findsOneWidget);
  });

  testWidgets('printable values also render as ASCII', (tester) async {
    // The capability the deleted CharacteristicScreen had and the live browser
    // did not: seeing "OK" next to "4f 4b" while reverse-engineering.
    final fake = FakeBleService(
      readValues: {
        _charUuid: const [0x4f, 0x4b],
      },
    );
    await tester.pumpWidget(
      _wrap(
        const RawCharacteristicWidget(
          deviceId: '01',
          serviceUuid: _serviceUuid,
          characteristic: BleDiscoveredCharacteristic(
            uuid: _charUuid,
            canRead: true,
            canWrite: false,
            canNotify: false,
          ),
        ),
        fake,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('4f 4b'), findsOneWidget);
    expect(find.text('"OK"'), findsOneWidget);
  });

  testWidgets('binary values show hex only', (tester) async {
    final fake = FakeBleService(
      readValues: {
        _charUuid: const [0x01, 0x80, 0xff],
      },
    );
    await tester.pumpWidget(
      _wrap(
        const RawCharacteristicWidget(
          deviceId: '01',
          serviceUuid: _serviceUuid,
          characteristic: BleDiscoveredCharacteristic(
            uuid: _charUuid,
            canRead: true,
            canWrite: false,
            canNotify: false,
          ),
        ),
        fake,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('01 80 ff'), findsOneWidget);
    expect(find.textContaining('"'), findsNothing);
  });

  // F-055: the error, write-status and placeholder lines used
  // Colors.red/green/grey literals, which fail contrast on the light surface
  // and ignore dark mode.
  testWidgets('status lines use theme roles, not literals', (tester) async {
    await tester.pumpWidget(
      _wrap(
        const RawCharacteristicWidget(
          deviceId: '01',
          serviceUuid: _serviceUuid,
          characteristic: BleDiscoveredCharacteristic(
            uuid: _charUuid,
            canRead: true,
            canWrite: false,
            canNotify: false,
          ),
        ),
        FakeBleService(readError: StateError('denied')),
      ),
    );
    await tester.pumpAndSettle();
    final scheme = Theme.of(tester.element(find.byType(Scaffold))).colorScheme;
    expect(
      tester
          .widget<Text>(
            find.textContaining('Could not read this characteristic'),
          )
          .style
          ?.color,
      scheme.error,
    );

    // A fresh tree, not a rebuild: pumping the same widget shape reuses its
    // State and the first read (the error) would stay on screen.
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(
      _wrap(
        const RawCharacteristicWidget(
          deviceId: '01',
          serviceUuid: _serviceUuid,
          characteristic: BleDiscoveredCharacteristic(
            uuid: _charUuid,
            canRead: false,
            canWrite: true,
            canWriteWithoutResponse: true,
            canNotify: false,
          ),
        ),
        FakeBleService(),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      tester.widget<Text>(find.text('(no value)')).style?.color,
      scheme.onSurfaceVariant,
    );

    await tester.enterText(find.byType(TextField), '01 aa ff');
    await _tapSend(tester);
    await tester.pumpAndSettle();
    expect(
      tester.widget<Text>(find.textContaining('Wrote 01 aa ff')).style?.color,
      scheme.tertiary,
    );
  });

  testWidgets('a notification after a failed read shows the value, not the '
      'read error', (tester) async {
    // Old code: `_error` was cleared only by a read and checked before the
    // value, so 'Error: Could not read...' stayed up while notifications
    // kept arriving underneath it.
    final notify = StreamController<List<int>>();
    addTearDown(notify.close);
    final fake = FakeBleService(
      readError: StateError('denied'),
      notifyStream: notify.stream,
    );
    await tester.pumpWidget(
      _wrap(
        const RawCharacteristicWidget(
          deviceId: '01',
          serviceUuid: _serviceUuid,
          characteristic: BleDiscoveredCharacteristic(
            uuid: _charUuid,
            canRead: true,
            canWrite: false,
            canNotify: true,
          ),
        ),
        fake,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Could not read'), findsOneWidget);

    notify.add(const [0x12, 0x34]);
    await tester.pumpAndSettle();
    expect(find.text('12 34'), findsOneWidget);
    expect(find.textContaining('Could not read'), findsNothing);
  });

  testWidgets('a notify error keeps the last value on screen', (tester) async {
    final notify = StreamController<List<int>>();
    addTearDown(notify.close);
    final fake = FakeBleService(notifyStream: notify.stream);
    await tester.pumpWidget(
      _wrap(
        const RawCharacteristicWidget(
          deviceId: '01',
          serviceUuid: _serviceUuid,
          characteristic: BleDiscoveredCharacteristic(
            uuid: _charUuid,
            canRead: false,
            canWrite: false,
            canNotify: true,
          ),
        ),
        fake,
      ),
    );
    notify.add(const [0xab]);
    await tester.pumpAndSettle();
    notify.addError(StateError('link lost'));
    await tester.pumpAndSettle();
    expect(find.text('ab'), findsOneWidget);
    expect(find.textContaining('Live updates stopped'), findsOneWidget);
  });

  const writable = BleDiscoveredCharacteristic(
    uuid: _charUuid,
    canRead: false,
    canWrite: true,
    canWriteWithoutResponse: true,
    canNotify: false,
  );

  // Screenshot 24/25: the result was a separate Text under the field, so
  // with the keyboard up the field scrolled into view and the result line
  // was cut in half at the keyboard edge. In the decoration, it scrolls with
  // the field.
  testWidgets('write results render in the field decoration', (tester) async {
    await tester.pumpWidget(
      _wrap(
        const RawCharacteristicWidget(
          deviceId: '01',
          serviceUuid: _serviceUuid,
          characteristic: writable,
        ),
        FakeBleService(),
      ),
    );
    await tester.pumpAndSettle();
    InputDecoration decoration() =>
        tester.widget<TextField>(find.byType(TextField)).decoration!;

    await tester.enterText(find.byType(TextField), 'abc');
    await _tapSend(tester);
    await tester.pumpAndSettle();
    expect(decoration().errorText, contains('Invalid hex'));
    expect(decoration().helperText, isNull);
    // The result is the field's own: no 'Error: ' prefix used nowhere else.
    expect(find.textContaining('Error:'), findsNothing);

    await tester.enterText(find.byType(TextField), '01 ff 42');
    await _tapSend(tester);
    await tester.pumpAndSettle();
    expect(decoration().errorText, isNull);
    expect(decoration().helperText, 'Wrote 01 ff 42');
  });

  // Screenshots 24/25 (round 3): the "Value" caption pushed the field to
  // the keyboard's edge and the result line was cut in half. A widget test
  // has no keyboard inset, so it re-parks the field on the viewport's
  // bottom edge after typing (undoing the keystroke's own scroll-padding
  // scroll); only _revealResult can then bring the error into view, and
  // the walkthrough's shots are the check against the real keyboard.
  testWidgets('a write result is scrolled fully into view', (tester) async {
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [bleServiceProvider.overrideWithValue(_RejectingBle())],
        child: MaterialApp(
          home: Scaffold(
            body: ListView(
              controller: scroll,
              children: [
                // Filler so the field sits right at the viewport's bottom
                // edge, as it does above an open keyboard.
                SizedBox(
                  height:
                      tester.view.physicalSize.height /
                      tester.view.devicePixelRatio,
                ),
                const RawCharacteristicWidget(
                  deviceId: '01',
                  serviceUuid: _serviceUuid,
                  characteristic: writable,
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    // Scroll so the field's bottom edge is exactly the viewport's, where
    // the keyboard leaves it (ensureVisible would park it at the top).
    final field = find.byType(TextField, skipOffstage: false);
    final viewport = tester.getRect(find.byType(ListView));
    scroll.jumpTo(
      scroll.offset + tester.getRect(field).bottom - viewport.bottom,
    );
    await tester.pumpAndSettle();

    // A valid payload the device rejects: its error arrives after the
    // write, with no keystroke to scroll it into view, and runs to lines
    // the default scroll padding does not cover.
    await tester.enterText(find.byType(TextField), '01');
    await tester.pumpAndSettle();
    // Typing scrolled the caret clear with the field's scrollPadding, which
    // already made room for the error line and hid a missing reveal. Park
    // the field back on the bottom edge, where it rests on a keyboard.
    scroll.jumpTo(
      scroll.offset + tester.getRect(field).bottom - viewport.bottom,
    );
    await tester.pumpAndSettle();
    final before = scroll.offset;
    await _tapSend(tester);
    await tester.pumpAndSettle();

    final error = find.textContaining('rejected');
    expect(error, findsOneWidget);
    expect(tester.getRect(error).bottom, lessThanOrEqualTo(viewport.bottom));
    expect(scroll.offset, greaterThan(before));
  });

  testWidgets('the hex field is not a prose field', (tester) async {
    await tester.pumpWidget(
      _wrap(
        const RawCharacteristicWidget(
          deviceId: '01',
          serviceUuid: _serviceUuid,
          characteristic: writable,
        ),
        FakeBleService(),
      ),
    );
    await tester.pumpAndSettle();
    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.autocorrect, isFalse);
    expect(field.enableSuggestions, isFalse);
    expect(field.smartDashesType, SmartDashesType.disabled);
    expect(field.smartQuotesType, SmartQuotesType.disabled);
    expect(field.keyboardType, TextInputType.visiblePassword);

    // Everything the parser accepts survives the filter...
    const accepted = '0x01,0XAA 01:aa-ff\t0b';
    await tester.enterText(find.byType(TextField), accepted);
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      accepted,
    );
    // ...and an edit holding anything it could only reject is refused
    // whole. Regression: stripping characters turned a pasted
    // '01 02 // comment' into '01 02 ce', valid bytes nobody typed.
    await tester.enterText(find.byType(TextField), '01 02 // comment');
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      accepted,
    );
  });

  testWidgets('a failed read shows no "Error: " prefix', (tester) async {
    await tester.pumpWidget(
      _wrap(
        const RawCharacteristicWidget(
          deviceId: '01',
          serviceUuid: _serviceUuid,
          characteristic: BleDiscoveredCharacteristic(
            uuid: _charUuid,
            canRead: true,
            canWrite: false,
            canNotify: false,
          ),
        ),
        FakeBleService(readError: StateError('denied')),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Could not read this characteristic.'), findsOneWidget);
    expect(find.textContaining('Error:'), findsNothing);
  });

  // Screenshot 23: the properties shared the UUID's row, which wrapped the
  // 128-bit UUID mid-string on a phone.
  testWidgets('the UUID has its own line above the properties', (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      _wrap(
        const RawCharacteristicWidget(
          deviceId: '01',
          serviceUuid: _serviceUuid,
          characteristic: BleDiscoveredCharacteristic(
            uuid: _charUuid,
            canRead: true,
            canWrite: true,
            canNotify: true,
          ),
        ),
        FakeBleService(),
      ),
    );
    await tester.pumpAndSettle();
    final uuid = tester.getRect(find.text(_charUuid));
    final properties = find.byKey(const ValueKey('characteristic-properties'));
    expect(tester.getRect(properties).top, greaterThanOrEqualTo(uuid.bottom));
    // Read / Write / Notify are facts about the characteristic, not three
    // more buttons beside the refresh button: plain text, nothing tappable.
    expect(tester.widget<Text>(properties).data, 'Read · Write · Notify');
    expect(find.byType(Chip), findsNothing);
  });

  // Screenshots 23-25: the trailing refresh button narrowed the title, and
  // the UUID still wrapped one character onto a second line.
  testWidgets('the UUID stays on one line beside no trailing button', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      _wrap(
        const RawCharacteristicWidget(
          deviceId: '01',
          serviceUuid: _serviceUuid,
          characteristic: BleDiscoveredCharacteristic(
            uuid: _charUuid,
            canRead: true,
            canWrite: false,
            canNotify: true,
          ),
        ),
        FakeBleService(
          readValues: {
            _charUuid: const [0x0a],
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    final uuid = find.text(_charUuid);
    final lines = tester
        .renderObject<RenderParagraph>(uuid)
        .getBoxesForSelection(
          const TextSelection(baseOffset: 0, extentOffset: _charUuid.length),
        )
        .map((b) => b.top)
        .toSet();
    expect(lines, hasLength(1));
    // Nothing shares the UUID's row: the refresh button sits with the chips.
    final refresh = find.byTooltip('Read this characteristic again');
    expect(refresh, findsOneWidget);
    expect(
      tester.getRect(refresh).top,
      greaterThanOrEqualTo(tester.getRect(uuid).bottom),
    );
  });

  // Screenshot 23: bare bytes under the chips read as another property.
  testWidgets('the read value is captioned', (tester) async {
    await tester.pumpWidget(
      _wrap(
        const RawCharacteristicWidget(
          deviceId: '01',
          serviceUuid: _serviceUuid,
          characteristic: BleDiscoveredCharacteristic(
            uuid: _charUuid,
            canRead: true,
            canWrite: false,
            canNotify: false,
          ),
        ),
        FakeBleService(
          readValues: {
            _charUuid: const [0x0a, 0x1b, 0x2c],
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    final caption = tester.getRect(find.text('Value'));
    final value = tester.getRect(find.text('0a 1b 2c'));
    expect(value.top, greaterThanOrEqualTo(caption.bottom));
  });
  group('raw write confirmation', () {
    const writableChar = BleDiscoveredCharacteristic(
      uuid: _charUuid,
      canRead: false,
      canWrite: true,
      canNotify: false,
    );
    const widget = RawCharacteristicWidget(
      deviceId: '01',
      serviceUuid: _serviceUuid,
      characteristic: writableChar,
    );

    testWidgets('the first write asks, and Cancel sends nothing', (
      tester,
    ) async {
      final fake = FakeBleService();
      await tester.pumpWidget(_wrap(widget, fake));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), '01 aa');
      await tester.tap(find.byIcon(Icons.send));
      await tester.pumpAndSettle();

      // The bytes are named in the question, so what is being agreed to is
      // on screen.
      expect(find.text('Send raw bytes?'), findsOneWidget);
      expect(find.textContaining('01 aa'), findsWidgets);
      expect(fake.writes, isEmpty);

      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(fake.writes, isEmpty);
      expect(find.textContaining('Wrote'), findsNothing);

      // Declining is not remembered as consent: the next send asks again.
      await tester.tap(find.byIcon(Icons.send));
      await tester.pumpAndSettle();
      expect(find.text('Send raw bytes?'), findsOneWidget);
    });

    testWidgets('it asks once per characteristic, and a remount does not '
        'ask again', (tester) async {
      final fake = FakeBleService();
      await tester.pumpWidget(_wrap(widget, fake));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), '01');
      await tester.tap(find.byIcon(Icons.send));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Write'));
      await tester.pumpAndSettle();
      expect(fake.writes, hasLength(1));

      await tester.enterText(find.byType(TextField), '02');
      await tester.tap(find.byIcon(Icons.send));
      await tester.pumpAndSettle();
      expect(find.text('Send raw bytes?'), findsNothing);
      expect(fake.writes, hasLength(2));

      // The tile is one item of a lazy list: scrolled away and back it is a
      // new State, and must not ask about a decision made seconds ago. Same
      // ProviderScope, new widget identity.
      await tester.pumpWidget(
        _wrap(
          const RawCharacteristicWidget(
            key: ValueKey('remounted'),
            deviceId: '01',
            serviceUuid: _serviceUuid,
            characteristic: writableChar,
          ),
          fake,
        ),
      );
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '03');
      await tester.tap(find.byIcon(Icons.send));
      await tester.pumpAndSettle();
      expect(find.text('Send raw bytes?'), findsNothing);
      expect(fake.writes, hasLength(3));
    });

    testWidgets('another characteristic asks for itself', (tester) async {
      const otherUuid = '00002a1a-0000-1000-8000-00805f9b34fb';
      final fake = FakeBleService();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [bleServiceProvider.overrideWithValue(fake)],
          child: MaterialApp(
            home: Scaffold(
              body: ListView(
                children: const [
                  widget,
                  RawCharacteristicWidget(
                    deviceId: '01',
                    serviceUuid: _serviceUuid,
                    characteristic: BleDiscoveredCharacteristic(
                      uuid: otherUuid,
                      canRead: false,
                      canWrite: true,
                      canNotify: false,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField).first, '01');
      await tester.tap(find.byIcon(Icons.send).first);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Write'));
      await tester.pumpAndSettle();
      expect(fake.writes, hasLength(1));

      await tester.enterText(find.byType(TextField).last, '02');
      await tester.tap(find.byIcon(Icons.send).last);
      await tester.pumpAndSettle();
      expect(find.text('Send raw bytes?'), findsOneWidget);
      expect(fake.writes, hasLength(1));
    });

    testWidgets('invalid hex is refused before any question is asked', (
      tester,
    ) async {
      await tester.pumpWidget(_wrap(widget, FakeBleService()));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'abc');
      await tester.tap(find.byIcon(Icons.send));
      await tester.pumpAndSettle();
      expect(find.text('Send raw bytes?'), findsNothing);
      expect(find.textContaining('Invalid hex'), findsOneWidget);
    });
  });

  group('firmware-update services', () {
    test('every known firmware-update service is recognised, in either '
        'spelling', () {
      for (final uuid in const [
        // Nordic Secure DFU as flutter_blue_plus reports it, short and long.
        'fe59',
        'FE59',
        '0000fe59-0000-1000-8000-00805f9b34fb',
        '00001530-1212-EFDE-1523-785FEABCD123',
        '00010203-0405-0607-0809-0a0b0c0d1912',
        'F000FFC0-0451-4000-B000-000000000000',
        '8D53DC1D-1DB7-4CD3-868B-8A527460AA84',
        '1D14D6EE-FD63-4FA1-BFA4-8F47B42119F0',
      ]) {
        expect(isFirmwareUpdateService(uuid), isTrue, reason: uuid);
        expect(
          isFirmwareUpdateService(uuid.toLowerCase()),
          isTrue,
          reason: uuid,
        );
      }
      // Ordinary services are not swept up with them.
      expect(isFirmwareUpdateService(_serviceUuid), isFalse);
      expect(
        isFirmwareUpdateService('0000fff0-0000-1000-8000-00805f9b34fb'),
        isFalse,
      );
    });

    // The WalkingPad's Telink OTA service, found on a real device
    // (2026-11-30) with a plain "Write hex" field under it.
    const telinkService = '00010203-0405-0607-0809-0a0b0c0d1912';
    const telinkChar = '00010203-0405-0607-0809-0a0b0c0d2b12';
    const ota = RawCharacteristicWidget(
      deviceId: '01',
      serviceUuid: telinkService,
      characteristic: BleDiscoveredCharacteristic(
        uuid: telinkChar,
        canRead: false,
        canWrite: true,
        canWriteWithoutResponse: true,
        canNotify: false,
      ),
    );

    testWidgets('the hex field is locked, with the reason', (tester) async {
      final fake = FakeBleService();
      await tester.pumpWidget(_wrap(ota, fake));
      await tester.pumpAndSettle();

      expect(find.byType(TextField), findsNothing);
      expect(find.byIcon(Icons.send), findsNothing);
      expect(find.textContaining('Telink firmware update'), findsOneWidget);
      expect(find.textContaining('permanently break'), findsOneWidget);

      // Declining the unlock leaves it locked.
      await tester.tap(find.text('Unlock writes'));
      await tester.pumpAndSettle();
      expect(find.text('Unlock firmware writes?'), findsOneWidget);
      expect(find.textContaining('bricked'), findsOneWidget);
      await tester.tap(find.text('Keep locked'));
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsNothing);
      expect(fake.writes, isEmpty);
    });

    testWidgets('unlocked, every write still asks first', (tester) async {
      final fake = FakeBleService();
      await tester.pumpWidget(_wrap(ota, fake));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Unlock writes'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Unlock'));
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsOneWidget);

      for (final (i, payload) in const ['01', '02'].indexed) {
        await tester.enterText(find.byType(TextField), payload);
        await tester.tap(find.byIcon(Icons.send));
        await tester.pumpAndSettle();
        // Not remembered, unlike an ordinary characteristic's first write.
        expect(find.text('Write to firmware update?'), findsOneWidget);
        expect(fake.writes, hasLength(i));
        await tester.tap(find.widgetWithText(FilledButton, 'Write anyway'));
        await tester.pumpAndSettle();
        expect(fake.writes, hasLength(i + 1));
      }

      // Cancel sends nothing.
      await tester.enterText(find.byType(TextField), '03');
      await tester.tap(find.byIcon(Icons.send));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(fake.writes, hasLength(2));
    });

    testWidgets('the write-only row under a typed reading is locked too', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrap(
          const RawCharacteristicWidget(
            deviceId: '01',
            serviceUuid: telinkService,
            writeOnly: true,
            characteristic: BleDiscoveredCharacteristic(
              uuid: telinkChar,
              canRead: false,
              canWrite: true,
              canNotify: false,
            ),
          ),
          FakeBleService(),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsNothing);
      expect(find.text('Unlock writes'), findsOneWidget);
    });
  });

  // A WalkingPad's 0xFE01 advertises read and never answers one. The tile
  // must say so in the service's own words and ask exactly once: a retry
  // loop would hold the spinner for the read's whole timeout every time.
  testWidgets('a read the device never answers shows why, and is not '
      'retried', (tester) async {
    final fake = FakeBleService(
      readError: const BleCharacteristicSilentException.notifies(),
    );
    await tester.pumpWidget(
      _wrap(
        const RawCharacteristicWidget(
          deviceId: '01',
          serviceUuid: _serviceUuid,
          characteristic: BleDiscoveredCharacteristic(
            uuid: _charUuid,
            canRead: true,
            canWrite: false,
            canNotify: true,
          ),
        ),
        fake,
      ),
    );
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 30));

    expect(find.textContaining('updates by notification'), findsOneWidget);
    expect(find.text('Reading...'), findsNothing);
    expect(fake.reads, hasLength(1));
  });
}

/// Rejects every write, for the error path that has no keystroke behind it.
class _RejectingBle extends FakeBleService {
  @override
  Future<void> writeCharacteristic(
    String deviceId,
    String serviceUuid,
    String charUuid,
    List<int> value,
  ) async {
    throw Exception(
      'GATT write rejected: the device refused the value it '
      'was sent (status 0x03, write not permitted)',
    );
  }
}
