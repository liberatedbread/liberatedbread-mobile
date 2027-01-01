// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';
import 'dart:typed_data';

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/providers/ble_provider.dart';
import 'package:liberated_bread_mobile/providers/saved_device_provider.dart'
    show sharedPreferencesProvider;
import 'package:liberated_bread_mobile/providers/spec_codec_provider.dart';
import 'package:liberated_bread_mobile/services/saved_designs_store.dart';
import 'package:liberated_bread_mobile/services/spec_codec.dart';
import 'package:liberated_bread_mobile/widgets/led_image_widget.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../fakes/fake_ble_service.dart';
import '../fakes/fake_spec_codec.dart';

const _encodableSpec = ImageUploadDto(
  handler: 'daniao_ddp',
  encodable: true,
  format: 'rgb888',
  maxWidth: 4,
  maxHeight: 4,
  resolutionDeviceReported: false,
  animation: true,
  animatedUpload: false,
);

/// Fresh mocked prefs per test (see the setUp in main), so the saved-designs
/// replay list starts empty and store writes stay test-local.
late SharedPreferences _prefs;

Widget _wrap(
  Widget child, {
  required FakeBleService ble,
  required FakeSpecCodec codec,
}) => ProviderScope(
  overrides: [
    bleServiceProvider.overrideWithValue(ble),
    specCodecProvider.overrideWithValue(codec),
    sharedPreferencesProvider.overrideWithValue(_prefs),
  ],
  child: MaterialApp(
    home: Scaffold(
      // Narrow column: the grid is width-square, so an unconstrained
      // 800px test surface would push every control below the fold.
      body: SingleChildScrollView(child: SizedBox(width: 300, child: child)),
    ),
  ),
);

/// The canvas Width/Height field showing [value].
///
/// The fields carry no keys — each owns its own text so it can snap back from
/// unparseable input — so anchor on the label the field is labelled with and
/// assert on the text inside that one field. Anchoring matters: with a square
/// canvas both fields show the same number, and a bare text match cannot tell
/// which dimension actually took the size.
Finder _canvasSizeShowing(String label, int value, {int max = 255}) =>
    find.descendant(
      of: find.ancestor(
        of: find.text('$label (1-$max)'),
        matching: find.byType(TextFormField),
      ),
      matching: find.text('$value'),
    );

/// Scroll [finder] into view, then tap it — the editor column is taller than
/// the test viewport.
Future<void> _scrollAndTap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pump();
  await tester.tap(finder);
}

/// Answer the "this clears the other saved designs" question an animation
/// asks before it is played or pinned.
Future<void> _confirmWipe(WidgetTester tester, String action) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
  expect(
    find.textContaining('clears the device\'s other saved designs'),
    findsOneWidget,
  );
  await tester.tap(find.widgetWithText(FilledButton, action));
  await tester.pump();
}

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    _prefs = await SharedPreferences.getInstance();
  });

  group('writePayloadForMtu', () {
    test('sizes a genuinely tiny link to the 20-byte BLE floor', () {
      // A reported 23 is trusted: on Android it means requestMtu(512) was
      // refused, so writes must be sized for the real link and the image
      // encoder gets to reject with its actionable MTU message. The one
      // platform whose report lies (flutter_blue_plus_linux) is corrected in
      // RealBleService.mtu(), not here.
      expect(writePayloadForMtu(23), 20);
      expect(writePayloadForMtu(0), 20);
    });

    test('uses a real negotiated MTU minus the 3-byte ATT header', () {
      expect(writePayloadForMtu(512), 509);
      expect(writePayloadForMtu(247), 244);
    });

    test('caps at the 512-byte attribute maximum', () {
      expect(writePayloadForMtu(9999), 512);
    });
  });

  group('freshStoredCid', () {
    SavedDesign design(int cid, {List<int> frameCids = const []}) =>
        SavedDesign(
          name: 'd$cid',
          cid: cid,
          kind: frameCids.isEmpty ? 'picture' : 'animation',
          contentHash: 'h$cid',
          savedAt: DateTime.utc(2026),
          frameCids: frameCids,
        );

    test('with nothing saved, the clock places the id in the high band', () {
      expect(freshStoredCid(5, const []), 900006);
      expect(freshStoredCid(90000 * 7 + 5, const []), 900006);
    });

    test('skips every frame of an animation, not only its base', () {
      final loop = design(900004, frameCids: [900004, 900005, 900006, 900007]);
      expect(freshStoredCid(5, [loop]), 900008);
    });

    test('a multi-cid range must be clear end to end', () {
      final dot = design(900007);
      expect(freshStoredCid(5, [dot]), 900006, reason: 'one id fits');
      expect(
        freshStoredCid(5, [dot], count: 2),
        900008,
        reason: '900006..900007 would overlap the picture',
      );
    });

    test('wraps within the band instead of leaving it', () {
      expect(freshStoredCid(89999, [design(990000)]), 900001);
    });
  });

  group('quantizeFrame', () {
    Uint8List frameOf(List<int> packed) {
      final out = Uint8List(packed.length * 3);
      for (var i = 0; i < packed.length; i++) {
        out[i * 3] = (packed[i] >> 16) & 0xFF;
        out[i * 3 + 1] = (packed[i] >> 8) & 0xFF;
        out[i * 3 + 2] = packed[i] & 0xFF;
      }
      return out;
    }

    Set<int> distinct(Uint8List rgb) => {
      for (var i = 0; i < rgb.length; i += 3)
        (rgb[i] << 16) | (rgb[i + 1] << 8) | rgb[i + 2],
    };

    // 16 grays, 0x000000 through 0xFFFFFF in 0x111111 steps.
    final grays = [for (var i = 0; i < 16; i++) i * 0x111111];

    test('a frame already within the palette keeps its identity', () {
      final frame = frameOf(grays);
      expect(
        identical(quantizeFrame(frame), frame),
        isTrue,
        reason: 'no copy, no remap — the common case costs one count pass',
      );
    });

    test('a 17th colour merges into its nearest kept neighbour', () {
      // Every gray appears twice; the near-black 0x101010 once, so it is the
      // colour dropped — and 0x111111 is its nearest survivor.
      final frame = frameOf([...grays, ...grays, 0x101010]);
      final out = quantizeFrame(frame);
      final colors = distinct(out);
      expect(colors.length, lessThanOrEqualTo(maxFrameColors));
      expect(colors, isNot(contains(0x101010)));
      final last = out.sublist(out.length - 3);
      expect(last, [
        0x11,
        0x11,
        0x11,
      ], reason: 'the dropped pixel takes its nearest kept colour');
    });

    test('the protected colour survives even as the least used', () {
      // One freshly painted red pixel on a full 16-gray canvas: red is the
      // rarest colour, but it is the stroke the user just made, so it must
      // win and a gray must merge instead.
      final frame = frameOf([...grays, ...grays, 0xFF0000]);
      final out = quantizeFrame(frame, protect: 0xFF0000);
      final colors = distinct(out);
      expect(colors.length, lessThanOrEqualTo(maxFrameColors));
      expect(colors, contains(0xFF0000));
      expect(out.sublist(out.length - 3), [0xFF, 0x00, 0x00]);
    });
  });

  group('resizeFrame', () {
    test('growing pads with black and keeps the drawing top-left', () {
      final src = Uint8List.fromList([1, 2, 3, 4, 5, 6]); // 2x1
      final out = resizeFrame(src, 2, 1, 3, 2);
      expect(out.length, 3 * 2 * 3);
      expect(out.sublist(0, 6), [1, 2, 3, 4, 5, 6]);
      expect(out.sublist(6), everyElement(0));
    });

    test('shrinking crops without touching surviving pixels', () {
      // 2x2 with distinct per-pixel values.
      final src = Uint8List.fromList([
        1, 1, 1, 2, 2, 2, //
        3, 3, 3, 4, 4, 4,
      ]);
      final out = resizeFrame(src, 2, 2, 1, 1);
      expect(out, [1, 1, 1]);
    });
  });

  group('initialCanvasSize', () {
    test('defaults to 16 within the platform bound', () {
      expect(initialCanvasSize(255), 16);
      expect(initialCanvasSize(null), 16);
    });

    test('a tiny bound clamps the default', () {
      expect(initialCanvasSize(5), 5);
    });
  });

  group('a fixed resolution that is not a display (R-124)', () {
    // A roll printer states its maximum as the paper it could get through:
    // 384x65535 for one in the catalogue. Taken as a canvas that is a 75 MB
    // RGB buffer allocated the moment the editor mounts.
    test('a plausible display size is used as declared', () {
      expect(maxInitialFixedCanvas, greaterThanOrEqualTo(96));
      for (final size in [4, 16, 64, 96, maxInitialFixedCanvas]) {
        expect(
          plausibleCanvasSizeForTest(size),
          size,
          reason: 'every display in the catalogue fits well inside this',
        );
      }
    });

    test('a roll length opens small instead', () {
      expect(plausibleCanvasSizeForTest(65535), 16);
      expect(plausibleCanvasSizeForTest(35434), 16);
      // The canvas a 384x65535 printer would have allocated, against what it
      // allocates now.
      expect(
        384 * plausibleCanvasSizeForTest(65535) * 3,
        lessThan(384 * 65535 * 3 ~/ 1000),
      );
    });
  });

  group('parseCanvasSize', () {
    test('accepts any in-range size, not just presets', () {
      // Real panels report sizes like 25x50; forcing a preset would shear
      // every transmitted row.
      expect(parseCanvasSize('25', max: 255), 25);
      expect(parseCanvasSize(' 50 ', max: 255), 50);
    });

    test('clamps to 1..max', () {
      expect(parseCanvasSize('0', max: 255), 1);
      expect(parseCanvasSize('999', max: 255), 255);
      expect(parseCanvasSize('999', max: null), 255);
    });

    test('non-numeric input returns null (keep the previous size)', () {
      expect(parseCanvasSize('abc', max: 255), isNull);
      expect(parseCanvasSize('', max: 255), isNull);
    });
  });

  // iOS test pass, 2026-11-30.
  group('the drawing grid', () {
    Future<void> pumpEditor(WidgetTester tester) => tester.pumpWidget(
      _wrap(
        const LedImageWidget(
          deviceId: 'AA:BB',
          imageUpload: _encodableSpec,
          specYaml: 'yaml',
        ),
        ble: FakeBleService(),
        codec: FakeSpecCodec(),
      ),
    );

    testWidgets('says what it is and how full it is to a screen reader', (
      tester,
    ) async {
      // A canvas of gesture callbacks was no node at all: the editor read as
      // buttons around a hole.
      final handle = tester.ensureSemantics();
      await pumpEditor(tester);
      expect(
        find.bySemanticsLabel('Drawing grid, 4 by 4 pixels, empty'),
        findsOneWidget,
      );

      final grid = find.byKey(const Key('led-image-grid'));
      await tester.tapAt(tester.getTopLeft(grid) + const Offset(4, 4));
      await tester.pump();
      expect(
        find.bySemanticsLabel('Drawing grid, 4 by 4 pixels, 1 lit'),
        findsOneWidget,
      );
      handle.dispose();
    });

    testWidgets('in Draw mode a vertical stroke paints, not scrolls', (
      tester,
    ) async {
      // Fails on the single pan recogniser: it claims a touch at twice the
      // distance the list's drag does, so the list took every vertical
      // stroke and a column could only be drawn a tap at a time.
      final handle = tester.ensureSemantics();
      await pumpEditor(tester);
      final grid = find.byKey(const Key('led-image-grid'));
      final cell = tester.getSize(grid).width / 4;

      final gesture = await tester.startGesture(
        tester.getTopLeft(grid) + Offset(cell / 2, cell / 2),
      );
      await gesture.moveBy(Offset(0, cell));
      await gesture.moveBy(Offset(0, cell));
      await gesture.up();
      await tester.pumpAndSettle();

      expect(
        find.bySemanticsLabel(RegExp(r'Drawing grid, 4 by 4 pixels, \d lit')),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel('Drawing grid, 4 by 4 pixels, 1 lit'),
        findsNothing,
        reason: 'a stroke down two cells lights more than the one it ended on',
      );
      handle.dispose();
    });

    testWidgets('in Scroll mode a touch that turns into a scroll paints '
        'nothing', (tester) async {
      // The grid sits inside the device screen's scrolling list. Painting on
      // the touch going DOWN lit the pixel a scroll happened to start on.
      final handle = tester.ensureSemantics();
      await pumpEditor(tester);
      await tester.ensureVisible(find.text('Scroll'));
      await tester.tap(find.text('Scroll'));
      await tester.pump();
      final grid = find.byKey(const Key('led-image-grid'));
      await tester.ensureVisible(grid);
      await tester.pump();

      final gesture = await tester.startGesture(
        tester.getTopLeft(grid) + const Offset(4, 4),
      );
      // Held long enough for a tap-down to have been reported, then moved
      // vertically: the scroll view takes the gesture.
      await tester.pump(const Duration(milliseconds: 200));
      await gesture.moveBy(const Offset(0, -40));
      await gesture.moveBy(const Offset(0, -40));
      await gesture.up();
      await tester.pumpAndSettle();

      expect(
        find.bySemanticsLabel('Drawing grid, 4 by 4 pixels, empty'),
        findsOneWidget,
      );
      handle.dispose();
    });

    testWidgets('the frame-interval slider reads as a time, not a percentage', (
      tester,
    ) async {
      await pumpEditor(tester);
      await _scrollAndTap(tester, find.text('Animation'));
      await tester.pump();
      final slider = tester.widget<Slider>(find.byType(Slider));
      expect(
        slider.semanticFormatterCallback!(120),
        'Frame every 120 milliseconds',
      );
    });
  });

  group('frameIntervalBoundsMs', () {
    test('defaults when the spec is silent', () {
      const spec = ImageUploadDto(
        encodable: true,
        resolutionDeviceReported: false,
        animation: true,
        animatedUpload: false,
      );
      final bounds = frameIntervalBoundsMs(spec);
      expect(bounds.min, 50);
      expect(bounds.max, 2000);
      expect(bounds.initial, 200);
    });

    test('spec-declared limits win and the initial clamps into range', () {
      const spec = ImageUploadDto(
        encodable: true,
        resolutionDeviceReported: false,
        animation: true,
        animatedUpload: false,
        minFrameIntervalMs: 100,
        defaultFrameIntervalMs: 40,
      );
      final bounds = frameIntervalBoundsMs(spec);
      expect(bounds.min, 100);
      expect(bounds.initial, 100);
    });
  });

  testWidgets('palette swatches are named, selectable buttons with a 48 dp '
      'target', (tester) async {
    // Old code: bare 28 px GestureDetectors with no label or selected state,
    // so a screen reader could not find the eraser or tell what was picked.
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      _wrap(
        const LedImageWidget(
          deviceId: 'AA:BB',
          imageUpload: _encodableSpec,
          specYaml: 'yaml',
        ),
        ble: FakeBleService(),
        codec: FakeSpecCodec(),
      ),
    );
    await tester.pumpAndSettle();

    final eraser = find.byKey(const Key('led-palette-9'));
    expect(tester.getSize(eraser), const Size(48, 48));
    expect(
      tester.getSemantics(eraser),
      isSemantics(label: 'Black (eraser)', isButton: true, isSelected: false),
    );
    expect(
      tester.getSemantics(find.byKey(const Key('led-palette-1'))),
      isSemantics(label: 'Red', isButton: true, isSelected: true),
    );

    await tester.ensureVisible(eraser);
    await tester.tap(eraser);
    await tester.pump();
    expect(
      tester.getSemantics(eraser),
      isSemantics(label: 'Black (eraser)', isSelected: true),
    );
    handle.dispose();
  });

  testWidgets('painting a pixel and sending encodes + writes the plan', (
    tester,
  ) async {
    final codec = FakeSpecCodec(
      imagePlan: ImageWritePlanDto(
        serviceUuid: 'svc-uuid',
        writes: [
          ImageWriteDto(
            characteristicUuid: 'chr-uuid',
            bytes: Uint8List.fromList([1, 2]),
          ),
          ImageWriteDto(
            characteristicUuid: 'chr-uuid',
            bytes: Uint8List.fromList([3, 4]),
          ),
        ],
        nextFrameIndex: 2,
        replyWaits: const [],
      ),
    );
    final ble = FakeBleService();
    await tester.pumpWidget(
      _wrap(
        const LedImageWidget(
          deviceId: 'AA:BB',
          imageUpload: _encodableSpec,
          specYaml: 'yaml',
        ),
        ble: ble,
        codec: codec,
      ),
    );

    // Paint the top-left cell: tap inside the first grid cell.
    final grid = find.byKey(const Key('led-image-grid'));
    expect(grid, findsOneWidget);
    await tester.tapAt(tester.getTopLeft(grid) + const Offset(4, 4));
    await tester.pump();

    await _scrollAndTap(tester, find.text('Send to device'));
    await tester.pumpAndSettle();

    // The codec saw a 4x4 RGB frame with the default red in pixel (0,0)...
    expect(codec.encodeImageCalls, hasLength(1));
    final call = codec.encodeImageCalls.single;
    expect(call.width, 4);
    expect(call.height, 4);
    expect(call.rgb.length, 4 * 4 * 3);
    expect(
      call.rgb.sublist(0, 3),
      isNot([0, 0, 0]),
      reason: 'painted pixel must not stay black',
    );
    expect(
      call.rgb.sublist(3),
      everyElement(0),
      reason: 'unpainted pixels stay black',
    );
    // ...sized for the 20-byte floor because the fake reports MTU 23 and the
    // widget trusts the service's answer (the Linux mtuNow quirk is corrected
    // inside RealBleService.mtu(), not here)...
    expect(call.maxPayloadPerWrite, 20);
    // ...and both plan writes went to the plan's service/characteristic.
    expect(ble.writes, hasLength(2));
    expect(ble.writes[0].charUuid, 'chr-uuid');
    expect(ble.writes[0].value, [1, 2]);
    expect(ble.writes[1].value, [3, 4]);
  });

  group('save to device (stored microapp)', () {
    const encodableStored = StoredUploadDto(
      containerFormat: 'daniao_amx',
      encodable: true,
    );

    testWidgets('no Save button when the device declares no storage', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrap(
          const LedImageWidget(
            deviceId: 'AA:BB',
            imageUpload: _encodableSpec,
            specYaml: 'yaml',
          ),
          ble: FakeBleService(),
          codec: FakeSpecCodec(),
        ),
      );
      expect(find.text('Save to device'), findsNothing);
    });

    testWidgets('no Save button when the container format is not encodable', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrap(
          const LedImageWidget(
            deviceId: 'AA:BB',
            imageUpload: _encodableSpec,
            storedUpload: StoredUploadDto(
              containerFormat: 'daniao_amx',
              encodable: false,
            ),
            specYaml: 'yaml',
          ),
          ble: FakeBleService(),
          codec: FakeSpecCodec(),
        ),
      );
      expect(find.text('Save to device'), findsNothing);
    });

    testWidgets('saving encodes the current frame and writes upload + play', (
      tester,
    ) async {
      final codec = FakeSpecCodec(
        storedPlan: StoredUploadPlanDto(
          serviceUuid: 'svc',
          uploadWrites: [
            ImageWriteDto(
              characteristicUuid: 'uploader',
              bytes: Uint8List.fromList([10, 11]),
            ),
            ImageWriteDto(
              characteristicUuid: 'uploader',
              bytes: Uint8List.fromList([12, 13]),
            ),
          ],
          playWrite: ImageWriteDto(
            characteristicUuid: 'ddp',
            bytes: Uint8List.fromList([9]),
          ),
          cid: 900123,
        ),
      );
      final ble = FakeBleService();
      await tester.pumpWidget(
        _wrap(
          const LedImageWidget(
            deviceId: 'AA:BB',
            imageUpload: _encodableSpec,
            storedUpload: encodableStored,
            specYaml: 'yaml',
          ),
          ble: ble,
          codec: codec,
        ),
      );

      // Paint a pixel so the stored frame is not all-black.
      final grid = find.byKey(const Key('led-image-grid'));
      await tester.tapAt(tester.getTopLeft(grid) + const Offset(4, 4));
      await tester.pump();

      await _scrollAndTap(tester, find.text('Save to device'));
      await tester.pumpAndSettle();

      // The dialog opens; pick a scroll direction and confirm.
      expect(find.text('Save to device'), findsWidgets); // title + button
      await tester.tap(find.byKey(const Key('stored-scroll-dropdown')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Scroll left').last);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();

      // The codec was asked to encode the 4x4 painted frame, with the chosen
      // scroll and a novel high-band cid.
      expect(codec.encodeStoredCalls, hasLength(1));
      final call = codec.encodeStoredCalls.single;
      expect(call.width, 4);
      expect(call.height, 4);
      expect(call.rgb.length, 4 * 4 * 3);
      expect(call.rgb.sublist(0, 3), isNot([0, 0, 0]));
      expect(call.scroll, 'left');
      expect(call.cid, greaterThanOrEqualTo(900001));

      // Both uploader writes, then effect-list refresh, then the play write,
      // then the autorun-fixed pin — the vendor's store → refresh → show, plus
      // pinning the device to this design across disconnect.
      expect(ble.writes.map((w) => w.charUuid).toList(), [
        'uploader',
        'uploader',
        'ddp',
        'ddp',
        'ddp',
      ]);
      expect(ble.writes[3].value, [
        9,
      ], reason: 'the play write follows the list');
      expect(codec.encodeCalls.map((c) => c.commandName), ['effect_list']);
      expect(
        codec.encodeAutorunModeCalls,
        [0],
        reason: 'fixed mode pins the device to this design after play',
      );
    });

    testWidgets('the Text kind reveals a text field and blocks an empty save', (
      tester,
    ) async {
      // The full text flow rasterises via the engine (Picture.toImage), which
      // does not run headless; the encode itself is covered by the Rust
      // byte-match tests. Here we assert the dialog wiring.
      await tester.pumpWidget(
        _wrap(
          const LedImageWidget(
            deviceId: 'AA:BB',
            imageUpload: _encodableSpec,
            storedUpload: encodableStored,
            specYaml: 'yaml',
          ),
          ble: FakeBleService(),
          codec: FakeSpecCodec(),
        ),
      );

      await _scrollAndTap(tester, find.text('Save to device'));
      await tester.pumpAndSettle();
      // Picture is the default kind — no text field yet.
      expect(find.byKey(const Key('stored-text-field')), findsNothing);

      await tester.tap(find.text('Text'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('stored-text-field')), findsOneWidget);

      // Empty text keeps the dialog open (nothing to store).
      await tester.enterText(find.byKey(const Key('stored-text-field')), '');
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('stored-text-field')),
        findsOneWidget,
        reason: 'dialog stays open on empty text',
      );
    });

    testWidgets('saving an animation stores each frame as a still and loops them', (
      tester,
    ) async {
      // This curtain has no .eff renderer, so a multi-frame animation is stored
      // as a CYCLE of type-3 stills: one upload per frame, then a bookmark set,
      // then play_next to start looping. No single .eff, and no autorun-fixed
      // (that would freeze the loop on one frame).
      final codec = FakeSpecCodec();
      final ble = FakeBleService();
      await tester.pumpWidget(
        _wrap(
          const LedImageWidget(
            deviceId: 'AA:BB',
            imageUpload: _encodableSpec,
            storedUpload: encodableStored,
            specYaml: 'yaml',
          ),
          ble: ble,
          codec: codec,
        ),
      );

      // Enter animation mode and add a frame so there are two.
      await _scrollAndTap(tester, find.text('Animation'));
      await tester.pump();
      await _scrollAndTap(tester, find.byTooltip('Add frame'));
      await tester.pump();

      await _scrollAndTap(tester, find.text('Save to device'));
      await tester.pumpAndSettle();
      // A multi-frame canvas defaults the dialog to Animation.
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();

      // One still upload per frame (not a single .eff).
      expect(
        codec.encodeStoredCalls,
        hasLength(2),
        reason: 'each frame is stored as its own still',
      );
      expect(
        codec.encodeStoredCalls.every((c) => c.scroll == 'none'),
        isTrue,
        reason: 'a frame is a plain still, not a scroll',
      );
      expect(
        codec.encodeAnimationCalls,
        isEmpty,
        reason: 'no single-.eff upload on this curtain',
      );
      // The loop is set up the vendor's actual on-wire way: set_playlist(save)
      // → play_next. There is NO bookmark_clear/bookmark_enable in any capture,
      // so the app must not send them.
      expect(
        codec.encodeBookmarkClearCalls,
        isEmpty,
        reason: 'bookmark_clear is not in any capture — do not send it',
      );
      expect(
        codec.encodeBookmarkEnableCalls,
        isEmpty,
        reason: 'bookmark_enable is not in any capture — do not send it',
      );
      expect(codec.encodeSetPlaylistCalls, hasLength(1));
      expect(
        codec.encodeSetPlaylistCalls.single,
        hasLength(2),
        reason: 'both frame cids are in the loop',
      );
      expect(
        codec.encodeCalls.map((c) => c.commandName),
        contains('play_next'),
      );
      // A loop must NOT be pinned to one frame with fixed autorun.
      expect(codec.encodeAutorunModeCalls, isEmpty);
      expect(ble.writes, isNotEmpty);
    });

    testWidgets('an animation cycles in-app with play_effect while connected', (
      tester,
    ) async {
      // The curtain holds one frame while connected, so the app steps the loop
      // itself with play_effect — no disconnect needed to see it animate.
      final codec = FakeSpecCodec();
      final ble = FakeBleService();
      await tester.pumpWidget(
        _wrap(
          const LedImageWidget(
            deviceId: 'AA:BB',
            imageUpload: _encodableSpec,
            storedUpload: encodableStored,
            specYaml: 'yaml',
          ),
          ble: ble,
          codec: codec,
        ),
      );

      await _scrollAndTap(tester, find.text('Animation'));
      await tester.pump();
      await _scrollAndTap(tester, find.byTooltip('Add frame'));
      await tester.pump();
      await _scrollAndTap(tester, find.text('Save to device'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 3)); // drain save + let it tick
      expect(
        codec.encodeCalls.map((c) => c.commandName),
        contains('play_effect'),
        reason: 'the in-app cycle steps frames with play_effect',
      );
      // Dispose the widget so the periodic timer is cancelled before teardown.
      await tester.pumpWidget(const SizedBox.shrink());
    });

    test('diyEffectCidsToClear keeps only diy==1 cids (scopes the loop)', () {
      // The device autoruns EVERY stored diy effect, so a scoped loop needs the
      // others removed first (hardware-verified 2026-08-12: clear diy → store →
      // the panel cycles ONLY the new frames). Built-in / non-diy effects
      // (diy==0) are left alone.
      final cids = diyEffectCidsToClear(const [
        EffectEntryDto(cid: 111, slot: 1, type: 1, diy: 1),
        EffectEntryDto(cid: 222, slot: 2, type: 1, diy: 1),
        EffectEntryDto(cid: 333, slot: 3, type: 3, diy: 0),
      ]);
      expect(cids, [111, 222]);
      expect(
        cids,
        isNot(contains(333)),
        reason: 'non-diy (built-in) effects are left alone',
      );
    });

    testWidgets('a failed save surfaces an error and re-enables the button', (
      tester,
    ) async {
      final codec = FakeSpecCodec(encodeStoredError: StateError('boom'));
      await tester.pumpWidget(
        _wrap(
          const LedImageWidget(
            deviceId: 'AA:BB',
            imageUpload: _encodableSpec,
            storedUpload: encodableStored,
            specYaml: 'yaml',
          ),
          ble: FakeBleService(),
          codec: codec,
        ),
      );

      await _scrollAndTap(tester, find.text('Save to device'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();

      expect(find.textContaining('Could not save'), findsOneWidget);
      // The button is back to its idle label, not stuck on "Saving…".
      expect(find.text('Save to device'), findsOneWidget);
    });

    testWidgets(
      'saving mid-stream stops the stream, so the played design is not '
      'repainted over',
      (tester) async {
        final codec = FakeSpecCodec();
        final ble = FakeBleService();
        await tester.pumpWidget(
          _wrap(
            const LedImageWidget(
              deviceId: 'AA:BB',
              imageUpload: _encodableSpec,
              storedUpload: encodableStored,
              specYaml: 'yaml',
            ),
            ble: ble,
            codec: codec,
          ),
        );

        // Preview the way a user would: animation mode, streaming live.
        await _scrollAndTap(tester, find.text('Animation'));
        await tester.pump();
        await _scrollAndTap(tester, find.text('Stream to device'));
        await tester.pump(const Duration(milliseconds: 450));
        expect(codec.encodeImageCalls, isNotEmpty);

        // Save while the stream is running — the button must be live. Bounded
        // pumps, not pumpAndSettle: the stream's interval timer is still armed
        // until the save stops it.
        await _scrollAndTap(tester, find.text('Save to device'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        await tester.tap(find.widgetWithText(FilledButton, 'Save'));
        await tester.pump();
        // Drain the in-flight frame, the upload writes and the play write.
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pumpAndSettle();

        // The stream was stopped by the save, not left racing the playback.
        expect(find.text('Stream to device'), findsOneWidget);
        expect(find.text('Stop streaming'), findsNothing);

        // Give a stray loop two more intervals to betray itself: nothing may
        // follow the play write, or the stored design would be repainted over
        // the moment the device starts playing it.
        final writesAfterSave = ble.writes.length;
        final framesAfterSave = codec.encodeImageCalls.length;
        await tester.pump(const Duration(milliseconds: 500));
        expect(ble.writes.length, writesAfterSave);
        expect(codec.encodeImageCalls.length, framesAfterSave);
        expect(
          ble.writes.last.charUuid,
          'ddp',
          reason: 'the play-by-cid write must be the last thing on the wire',
        );
      },
    );

    testWidgets(
      'the play write waits for the device to confirm the upload committed',
      (tester) async {
        final notify = StreamController<List<int>>.broadcast();
        addTearDown(notify.close);
        final ble = FakeBleService(notifyStream: notify.stream);
        final codec = FakeSpecCodec(
          storedPlan: StoredUploadPlanDto(
            serviceUuid: 'svc',
            uploadWrites: [
              ImageWriteDto(
                characteristicUuid: 'uploader',
                bytes: Uint8List.fromList([10]),
              ),
            ],
            playWrite: ImageWriteDto(
              characteristicUuid: 'ddp',
              bytes: Uint8List.fromList([9]),
            ),
            responseCharacteristicUuid: 'notify',
            cid: 900123,
          ),
        );
        await tester.pumpWidget(
          _wrap(
            const LedImageWidget(
              deviceId: 'AA:BB',
              imageUpload: _encodableSpec,
              storedUpload: encodableStored,
              specYaml: 'yaml',
            ),
            ble: ble,
            codec: codec,
          ),
        );

        await _scrollAndTap(tester, find.text('Save to device'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(FilledButton, 'Save'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        // Uploads are out; the play write is HELD — the device has not
        // confirmed the commit, and playing an uncommitted cid does nothing.
        expect(ble.writes.map((w) => w.charUuid), ['uploader']);

        // The device answers on the response characteristic (the fake codec
        // decodes any notification as the completion).
        notify.add(const [1]);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        expect(
          ble.writes.map((w) => w.charUuid),
          ['uploader', 'ddp', 'ddp', 'ddp'],
          reason: 'confirmation releases effect-list, play, then autorun-fixed',
        );
        expect(ble.writes[2].value, [
          9,
        ], reason: 'the play write follows the list');
        expect(find.textContaining('now playing'), findsOneWidget);

        // Drain the background effect-list diagnostic timer so it does not leak
        // past the test (it logs what the device reported holding, off the play
        // path).
        await tester.pump(const Duration(seconds: 3));
      },
    );

    testWidgets('a device-side refusal fails the save and never plays', (
      tester,
    ) async {
      final notify = StreamController<List<int>>.broadcast();
      addTearDown(notify.close);
      final ble = FakeBleService(notifyStream: notify.stream);
      final codec = FakeSpecCodec(
        storedPlan: StoredUploadPlanDto(
          serviceUuid: 'svc',
          uploadWrites: [
            ImageWriteDto(
              characteristicUuid: 'uploader',
              bytes: Uint8List.fromList([10]),
            ),
          ],
          playWrite: ImageWriteDto(
            characteristicUuid: 'ddp',
            bytes: Uint8List.fromList([9]),
          ),
          responseCharacteristicUuid: 'notify',
          cid: 900124,
        ),
      );
      codec.storedUploadEvents = (_) => StoredUploadEventDto(
        kind: StoredUploadEventKind.failed,
        code: BigInt.from(3),
        resumeOffset: BigInt.zero,
        progress: BigInt.zero,
      );
      await tester.pumpWidget(
        _wrap(
          const LedImageWidget(
            deviceId: 'AA:BB',
            imageUpload: _encodableSpec,
            storedUpload: encodableStored,
            specYaml: 'yaml',
          ),
          ble: ble,
          codec: codec,
        ),
      );

      await _scrollAndTap(tester, find.text('Save to device'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      notify.add(const [1]);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pumpAndSettle();

      expect(
        ble.writes.map((w) => w.charUuid),
        ['uploader'],
        reason: 'a refused upload must not be played',
      );
      expect(find.textContaining('Could not save'), findsOneWidget);
      // A refused save records nothing to replay.
      expect(find.byType(ActionChip), findsNothing);
    });

    testWidgets('a silent device gets the play write after the bounded wait', (
      tester,
    ) async {
      // Old firmware may never answer; that must degrade to the old
      // fire-and-hope behaviour, not hold the save forever.
      final ble = FakeBleService(); // default notify stream: closes, silent
      final codec = FakeSpecCodec(
        storedPlan: StoredUploadPlanDto(
          serviceUuid: 'svc',
          uploadWrites: [
            ImageWriteDto(
              characteristicUuid: 'uploader',
              bytes: Uint8List.fromList([10]),
            ),
          ],
          playWrite: ImageWriteDto(
            characteristicUuid: 'ddp',
            bytes: Uint8List.fromList([9]),
          ),
          responseCharacteristicUuid: 'notify',
          cid: 900125,
        ),
      );
      await tester.pumpWidget(
        _wrap(
          const LedImageWidget(
            deviceId: 'AA:BB',
            imageUpload: _encodableSpec,
            storedUpload: encodableStored,
            specYaml: 'yaml',
          ),
          ble: ble,
          codec: codec,
        ),
      );

      await _scrollAndTap(tester, find.text('Save to device'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(ble.writes.map((w) => w.charUuid), ['uploader']);

      await tester.pump(const Duration(seconds: 10)); // the verdict timeout
      await tester.pump();
      expect(
        ble.writes.map((w) => w.charUuid),
        ['uploader', 'ddp', 'ddp', 'ddp'],
        reason: 'effect-list, play, then autorun-fixed still go out',
      );
      expect(ble.writes[2].value, [9]);

      // Drain the background effect-list diagnostic timer (off the play path).
      await tester.pump(const Duration(seconds: 3));
    });

    testWidgets('a silent device is reported as unconfirmed, not "now playing"', (
      tester,
    ) async {
      // The play write still goes out (best-effort), but the UI must not claim
      // the design is playing when the device never confirmed the commit.
      final ble = FakeBleService();
      final codec = FakeSpecCodec(
        storedPlan: StoredUploadPlanDto(
          serviceUuid: 'svc',
          uploadWrites: [
            ImageWriteDto(
              characteristicUuid: 'uploader',
              bytes: Uint8List.fromList([10]),
            ),
          ],
          playWrite: ImageWriteDto(
            characteristicUuid: 'ddp',
            bytes: Uint8List.fromList([9]),
          ),
          responseCharacteristicUuid: 'notify',
          cid: 900126,
        ),
      );
      await tester.pumpWidget(
        _wrap(
          const LedImageWidget(
            deviceId: 'AA:BB',
            imageUpload: _encodableSpec,
            storedUpload: encodableStored,
            specYaml: 'yaml',
          ),
          ble: ble,
          codec: codec,
        ),
      );

      await _scrollAndTap(tester, find.text('Save to device'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('stored-name-field')),
        'Quiet',
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 10)); // verdict timeout
      await tester.pumpAndSettle();

      expect(
        find.textContaining('now playing'),
        findsNothing,
        reason: 'an unconfirmed save must not claim playback',
      );
      expect(find.textContaining('did not confirm'), findsOneWidget);

      // Drain the background effect-list diagnostic timer (off the play path).
      await tester.pump(const Duration(seconds: 3));
    });

    testWidgets(
      'an upload slower than the commit wait still waits for the commit',
      (tester) async {
        // A 255x255 picture is ~260 writes at iOS's MTU; that takes longer
        // than the bounded commit wait. The wait is for the DEVICE to commit,
        // so its clock must start once the last packet is out — started at
        // the first packet, it expired mid-upload, the play went out before
        // the device had committed (a silent no-op), and the confirmation
        // that then arrived was never read.
        final notify = StreamController<List<int>>.broadcast();
        addTearDown(notify.close);
        final uploadGate = Completer<void>();
        final ble = FakeBleService(
          notifyStream: notify.stream,
          writeGate: uploadGate.future,
        );
        final codec = FakeSpecCodec(
          storedPlan: StoredUploadPlanDto(
            serviceUuid: 'svc',
            uploadWrites: [
              ImageWriteDto(
                characteristicUuid: 'uploader',
                bytes: Uint8List.fromList([10]),
              ),
            ],
            playWrite: ImageWriteDto(
              characteristicUuid: 'ddp',
              bytes: Uint8List.fromList([9]),
            ),
            responseCharacteristicUuid: 'notify',
            cid: 900127,
          ),
        );
        await tester.pumpWidget(
          _wrap(
            const LedImageWidget(
              deviceId: 'AA:BB',
              imageUpload: _encodableSpec,
              storedUpload: encodableStored,
              specYaml: 'yaml',
            ),
            ble: ble,
            codec: codec,
          ),
        );

        await _scrollAndTap(tester, find.text('Save to device'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(FilledButton, 'Save'));
        await tester.pump();

        // The upload is still on the wire past the 10 s commit wait.
        await tester.pump(const Duration(seconds: 11));
        expect(ble.writes, isEmpty, reason: 'the upload is still in flight');

        uploadGate.complete();
        await tester.pump();
        expect(
          ble.writes.map((w) => w.charUuid),
          ['uploader'],
          reason:
              'the device has not committed yet, so effect-list and play '
              'must still be held',
        );

        // The device commits 50 ms after the last packet.
        await tester.pump(const Duration(milliseconds: 50));
        notify.add(const [1]);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        expect(
          ble.writes.map((w) => w.charUuid),
          ['uploader', 'ddp', 'ddp', 'ddp'],
          reason: 'the confirmation releases effect-list, play, autorun-fixed',
        );
        expect(find.textContaining('now playing'), findsOneWidget);
        expect(find.textContaining('did not confirm'), findsNothing);

        // Drain the background effect-list diagnostic timer.
        await tester.pump(const Duration(seconds: 3));
      },
    );

    testWidgets('a failed effect-list request releases its notify listener', (
      tester,
    ) async {
      // The effect-list diagnostic subscribes for the reply BEFORE sending
      // the request; a send that throws arms no timer to cancel it, so the
      // notify interest stayed held until the editor was disposed.
      final notify = StreamController<List<int>>.broadcast();
      addTearDown(notify.close);
      final ble = FakeBleService(notifyStream: notify.stream);
      final codec = FakeSpecCodec(
        encodeError: StateError('link dropped'),
        storedPlan: StoredUploadPlanDto(
          serviceUuid: 'svc',
          uploadWrites: [
            ImageWriteDto(
              characteristicUuid: 'uploader',
              bytes: Uint8List.fromList([10]),
            ),
          ],
          playWrite: ImageWriteDto(
            characteristicUuid: 'ddp',
            bytes: Uint8List.fromList([9]),
          ),
          responseCharacteristicUuid: 'notify',
          cid: 900128,
        ),
      );
      await tester.pumpWidget(
        _wrap(
          const LedImageWidget(
            deviceId: 'AA:BB',
            imageUpload: _encodableSpec,
            storedUpload: encodableStored,
            specYaml: 'yaml',
          ),
          ble: ble,
          codec: codec,
        ),
      );

      await _scrollAndTap(tester, find.text('Save to device'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      notify.add(const [1]); // the device commits
      await tester.pump();
      await tester.pumpAndSettle();

      expect(
        codec.encodeCalls.map((c) => c.commandName),
        ['effect_list'],
        reason: 'the request that failed',
      );
      expect(ble.subscriptions, [
        'notify',
        'notify',
      ], reason: 'the commit wait, then the effect-list reply');
      expect(find.textContaining('Could not save'), findsOneWidget);
      expect(
        ble.liveSubscriberCount['notify'],
        0,
        reason: 'nothing may stay subscribed after the save has failed',
      );
    });

    testWidgets('two replays of the same design use distinct sequences', (
      tester,
    ) async {
      final codec = FakeSpecCodec();
      final ble = FakeBleService();
      await tester.pumpWidget(
        _wrap(
          const LedImageWidget(
            deviceId: 'AA:BB',
            imageUpload: _encodableSpec,
            storedUpload: encodableStored,
            specYaml: 'yaml',
          ),
          ble: ble,
          codec: codec,
        ),
      );

      await _scrollAndTap(tester, find.text('Save to device'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('stored-name-field')),
        'Loop',
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();

      await _scrollAndTap(tester, find.widgetWithText(ActionChip, 'Loop'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      await _scrollAndTap(tester, find.widgetWithText(ActionChip, 'Loop'));
      await tester.pumpAndSettle();

      // Both presses addressed the same cid but with different rolling
      // sequences, so the two play writes are distinct on the wire.
      expect(codec.encodeStoredPlayCalls, hasLength(2));
      expect(
        codec.encodeStoredPlayCalls[0].cid,
        codec.encodeStoredPlayCalls[1].cid,
        reason: 'same design',
      );
      expect(
        codec.encodeStoredPlayCalls[0].sequence,
        isNot(codec.encodeStoredPlayCalls[1].sequence),
        reason: 'a firmware that de-dupes by serial must see two packets',
      );
    });

    testWidgets(
      'a saved design appears below with its name and replays by its cid',
      (tester) async {
        final codec = FakeSpecCodec();
        final ble = FakeBleService();
        await tester.pumpWidget(
          _wrap(
            const LedImageWidget(
              deviceId: 'AA:BB',
              imageUpload: _encodableSpec,
              storedUpload: encodableStored,
              specYaml: 'yaml',
            ),
            ble: ble,
            codec: codec,
          ),
        );

        expect(
          find.text('Saved designs'),
          findsNothing,
          reason: 'no header before anything is saved',
        );

        await _scrollAndTap(tester, find.text('Save to device'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('stored-name-field')),
          'Sunrise',
        );
        await tester.tap(find.widgetWithText(FilledButton, 'Save'));
        await tester.pumpAndSettle();

        expect(find.text('Saved designs'), findsOneWidget);
        expect(find.widgetWithText(ActionChip, 'Sunrise'), findsOneWidget);

        // Let the save's own snackbar expire first — snackbars queue, and the
        // replay's confirmation would otherwise sit invisible behind it.
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();

        final cid = codec.encodeStoredCalls.single.cid;
        final writesBefore = ble.writes.length;
        await _scrollAndTap(tester, find.widgetWithText(ActionChip, 'Sunrise'));
        await tester.pumpAndSettle();

        expect(
          codec.encodeStoredPlayCalls.map((c) => c.cid),
          [cid],
          reason: 'replay addresses the stored item by its cid',
        );
        // The play write, then the autorun-fixed pin.
        expect(ble.writes.length, writesBefore + 2);
        expect(ble.writes.map((w) => w.charUuid).skip(writesBefore), [
          'ddp',
          'ddp',
        ]);
        expect(
          codec.encodeAutorunModeCalls,
          contains(0),
          reason: 'replay also pins the device to the design',
        );
        expect(find.text('Playing "Sunrise".'), findsOneWidget);
      },
    );

    testWidgets('pinning a single design as default holds it (fixed autorun)', (
      tester,
    ) async {
      final codec = FakeSpecCodec();
      final ble = FakeBleService();
      await tester.pumpWidget(
        _wrap(
          const LedImageWidget(
            deviceId: 'AA:BB',
            imageUpload: _encodableSpec,
            storedUpload: encodableStored,
            specYaml: 'yaml',
          ),
          ble: ble,
          codec: codec,
        ),
      );

      await _scrollAndTap(tester, find.text('Save to device'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('stored-name-field')),
        'Sunrise',
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();

      final cid = codec.encodeStoredCalls.single.cid;
      // Ignore the save's own fixed-pin; assert on the button's effect.
      codec.encodeAutorunModeCalls.clear();
      await _scrollAndTap(tester, find.byKey(Key('saved-default-$cid')));
      await tester.pumpAndSettle();
      // A single picture touches nothing else on the device, so it is
      // not asked about.
      expect(find.byType(AlertDialog), findsNothing);

      // A single design is held on disconnect: replay it, then FIXED autorun.
      expect(codec.encodeStoredPlayCalls.map((c) => c.cid), contains(cid));
      expect(
        codec.encodeAutorunModeCalls,
        contains(0),
        reason: 'fixed = hold this one design after disconnect',
      );
      expect(find.textContaining('as the device default'), findsOneWidget);
    });

    testWidgets(
      'pinning an animation default re-sets the loop and repeats it',
      (tester) async {
        final codec = FakeSpecCodec();
        final ble = FakeBleService();
        await tester.pumpWidget(
          _wrap(
            const LedImageWidget(
              deviceId: 'AA:BB',
              imageUpload: _encodableSpec,
              storedUpload: encodableStored,
              specYaml: 'yaml',
            ),
            ble: ble,
            codec: codec,
          ),
        );

        await _scrollAndTap(tester, find.text('Animation'));
        await tester.pump();
        await _scrollAndTap(tester, find.byTooltip('Add frame'));
        await tester.pump();
        await _scrollAndTap(tester, find.text('Save to device'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(FilledButton, 'Save'));
        await tester.pumpAndSettle();
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();

        // The design's cid is frame 0's cid (the base id).
        final baseCid = codec.encodeStoredCalls.first.cid;
        codec.encodeSetPlaylistCalls.clear();
        codec.encodeAutorunModeCalls.clear();
        await _scrollAndTap(tester, find.byKey(Key('saved-default-$baseCid')));
        await _confirmWipe(tester, 'Keep showing');
        await tester.pumpAndSettle();

        // A loop keeps cycling on disconnect: re-set the bookmark, then REPEAT.
        expect(
          codec.encodeSetPlaylistCalls,
          hasLength(1),
          reason: 'the loop is re-established',
        );
        expect(
          codec.encodeAutorunModeCalls,
          contains(1),
          reason: 'repeat = keep cycling after disconnect',
        );
        expect(find.textContaining('as the device default'), findsOneWidget);
      },
    );

    testWidgets('clearing device designs removes them and empties the list', (
      tester,
    ) async {
      final codec = FakeSpecCodec();
      final ble = FakeBleService();
      await tester.pumpWidget(
        _wrap(
          const LedImageWidget(
            deviceId: 'AA:BB',
            imageUpload: _encodableSpec,
            storedUpload: encodableStored,
            specYaml: 'yaml',
          ),
          ble: ble,
          codec: codec,
        ),
      );

      // Save one design so the "Saved designs" strip (with the clear button)
      // appears.
      await _scrollAndTap(tester, find.text('Save to device'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('stored-name-field')),
        'Gone',
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();
      final cid = codec.encodeStoredCalls.single.cid;
      expect(find.byType(ActionChip), findsOneWidget);

      await _scrollAndTap(
        tester,
        find.byKey(const Key('clear-device-designs')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Clear'));
      await tester.pumpAndSettle();

      // Bulk clear, then a per-cid remove of the one design we stored.
      expect(codec.encodeRemoveAllAppsCalls, 1);
      expect(codec.encodeRemoveAppCalls, [cid]);
      // The local list is emptied — the strip disappears.
      expect(find.byType(ActionChip), findsNothing);
      expect(find.text('Saved designs'), findsNothing);
    });

    testWidgets('re-saving identical content re-uses the same device slot', (
      tester,
    ) async {
      final codec = FakeSpecCodec();
      final ble = FakeBleService();
      await tester.pumpWidget(
        _wrap(
          const LedImageWidget(
            deviceId: 'AA:BB',
            imageUpload: _encodableSpec,
            storedUpload: encodableStored,
            specYaml: 'yaml',
          ),
          ble: ble,
          codec: codec,
        ),
      );

      Future<void> save(String name) async {
        await _scrollAndTap(tester, find.text('Save to device'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('stored-name-field')),
          name,
        );
        await tester.tap(find.widgetWithText(FilledButton, 'Save'));
        await tester.pumpAndSettle();
      }

      await save('First');
      await save('Second'); // canvas untouched: byte-identical content

      final cids = [for (final c in codec.encodeStoredCalls) c.cid];
      expect(
        cids[1],
        cids[0],
        reason:
            'identical content must overwrite the same stored id, '
            'not fill the device with copies',
      );
      // One entry, wearing the newest name.
      expect(find.byType(ActionChip), findsOneWidget);
      expect(find.widgetWithText(ActionChip, 'Second'), findsOneWidget);

      // Different content gets its own slot.
      final grid = find.byKey(const Key('led-image-grid'));
      await tester.ensureVisible(grid);
      await tester.pumpAndSettle();
      await tester.tapAt(tester.getTopLeft(grid) + const Offset(4, 4));
      await tester.pump();
      await save('Third');
      final thirdCid = codec.encodeStoredCalls.last.cid;
      expect(thirdCid, isNot(cids[0]));
      expect(find.byType(ActionChip), findsNWidgets(2));
    });

    // An animation is stored as one still per frame, at baseCid..baseCid+N-1,
    // but its entry's `cid` is only the base. A fresh id was the clock modulo
    // the band and checked against nothing, so it could land inside a loop's
    // range: the new design overwrote that frame on the device, and the
    // replay list held two entries addressing one slot.
    const loopFrameCids = [900004, 900005, 900006, 900007];
    // The instant whose clock-derived id is 900006 — the loop's third frame.
    final collidingInstant = Clock.fixed(
      DateTime.fromMillisecondsSinceEpoch(5),
    );

    testWidgets('a new picture never takes a cid an animation frame holds', (
      tester,
    ) async {
      final store = SavedDesignsStore(_prefs);
      await store.save(
        'AA:BB',
        SavedDesign(
          name: 'Loop',
          cid: loopFrameCids.first,
          kind: 'animation',
          contentHash: 'loop',
          savedAt: DateTime.utc(2026),
          frameCids: loopFrameCids,
          frameSlots: const [1, 2, 3, 4],
        ),
      );
      final codec = FakeSpecCodec();
      await withClock(collidingInstant, () async {
        await tester.pumpWidget(
          _wrap(
            const LedImageWidget(
              deviceId: 'AA:BB',
              imageUpload: _encodableSpec,
              storedUpload: encodableStored,
              specYaml: 'yaml',
            ),
            ble: FakeBleService(),
            codec: codec,
          ),
        );
        await _scrollAndTap(tester, find.text('Save to device'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('stored-name-field')),
          'Still',
        );
        await tester.tap(find.widgetWithText(FilledButton, 'Save'));
        await tester.pumpAndSettle();
      });

      final cid = codec.encodeStoredCalls.single.cid;
      expect(loopFrameCids, isNot(contains(cid)));
      expect(cid, 900008, reason: 'the next id clear of the loop');
      expect(
        store.load('AA:BB').map((d) => d.name),
        unorderedEquals(['Still', 'Loop']),
        reason: 'both designs keep their own slots',
      );
    });

    testWidgets('a new animation keeps its whole frame range clear', (
      tester,
    ) async {
      // A picture at 900007: a two-frame loop based at 900006 would store its
      // second frame over it.
      final store = SavedDesignsStore(_prefs);
      await store.save(
        'AA:BB',
        SavedDesign(
          name: 'Dot',
          cid: 900007,
          kind: 'picture',
          contentHash: 'dot',
          savedAt: DateTime.utc(2026),
        ),
      );
      final codec = FakeSpecCodec();
      await withClock(collidingInstant, () async {
        await tester.pumpWidget(
          _wrap(
            const LedImageWidget(
              deviceId: 'AA:BB',
              imageUpload: _encodableSpec,
              storedUpload: encodableStored,
              specYaml: 'yaml',
            ),
            ble: FakeBleService(),
            codec: codec,
          ),
        );
        await _scrollAndTap(tester, find.text('Animation'));
        await tester.pump();
        await _scrollAndTap(tester, find.byTooltip('Add frame'));
        await tester.pump();
        await _scrollAndTap(tester, find.text('Save to device'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(FilledButton, 'Save'));
        await tester.pumpAndSettle();
      });

      expect(
        codec.encodeStoredCalls.map((c) => c.cid),
        [900008, 900009],
        reason: 'the first base whose whole range is free',
      );
      // Dispose so the in-app loop cycle's timer is cancelled before teardown.
      await tester.pumpWidget(const SizedBox.shrink());
    });
  });

  testWidgets('animation mode adds frames and streams until stopped', (
    tester,
  ) async {
    final codec = FakeSpecCodec();
    final ble = FakeBleService();
    await tester.pumpWidget(
      _wrap(
        const LedImageWidget(
          deviceId: 'AA:BB',
          imageUpload: _encodableSpec,
          specYaml: 'yaml',
        ),
        ble: ble,
        codec: codec,
      ),
    );

    await _scrollAndTap(tester, find.text('Animation'));
    await tester.pump();
    expect(find.text('Frame every 200ms'), findsOneWidget);

    await _scrollAndTap(tester, find.byTooltip('Add frame'));
    await tester.pump();
    expect(find.widgetWithText(ChoiceChip, '2'), findsOneWidget);

    await _scrollAndTap(tester, find.text('Stream to device'));
    // Let the stream loop push a few frames (200ms interval).
    await tester.pump(const Duration(milliseconds: 450));
    await _scrollAndTap(tester, find.text('Stop streaming'));
    // Drain the in-flight iteration and its interval wait.
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();

    expect(
      codec.encodeImageCalls.length,
      greaterThanOrEqualTo(2),
      reason: 'streaming must send successive frames',
    );
    // Frame indexes increase monotonically — the wire serials depend on it.
    final indexes = [for (final c in codec.encodeImageCalls) c.frameIndex];
    expect(indexes, List.generate(indexes.length, (i) => i));
  });

  testWidgets(
    'a stream stopped mid-frame and restarted cannot interleave writes '
    'with the in-flight frame',
    (tester) async {
      // Stopping a stream only stops the loop — the frame being written keeps
      // going. This pins the send queue: a restart's first frame must not even
      // ENCODE until the old frame's writes finish, and the recorded write
      // order must stay whole-frame sequences, never spliced fragments.
      final gate = Completer<void>();
      final ble = FakeBleService(writeGate: gate.future);
      final codec = FakeSpecCodec(
        imagePlan: ImageWritePlanDto(
          serviceUuid: 's',
          writes: [
            ImageWriteDto(
              characteristicUuid: 'c',
              bytes: Uint8List.fromList([1]),
            ),
            ImageWriteDto(
              characteristicUuid: 'c',
              bytes: Uint8List.fromList([2]),
            ),
          ],
          nextFrameIndex: 1,
          replyWaits: const [],
        ),
      );
      await tester.pumpWidget(
        _wrap(
          const LedImageWidget(
            deviceId: 'AA:BB',
            imageUpload: _encodableSpec,
            specYaml: 'yaml',
          ),
          ble: ble,
          codec: codec,
        ),
      );

      await _scrollAndTap(tester, find.text('Animation'));
      await tester.pump();
      await _scrollAndTap(tester, find.text('Stream to device'));
      await tester.pump();
      await tester.pump(); // flush microtasks: encode #1 runs, write #1 parks
      expect(codec.encodeImageCalls, hasLength(1));

      await _scrollAndTap(tester, find.text('Stop streaming'));
      await tester.pump();
      await _scrollAndTap(tester, find.text('Stream to device'));
      await tester.pump();
      await tester.pump();
      // The restarted stream's first send is queued behind the in-flight
      // frame — no second encode while the gate holds the old writes.
      expect(
        codec.encodeImageCalls,
        hasLength(1),
        reason: 'queued send must wait for the in-flight frame',
      );

      gate.complete();
      await tester.pump(const Duration(milliseconds: 250));
      await _scrollAndTap(tester, find.text('Stop streaming'));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();

      expect(codec.encodeImageCalls.length, greaterThanOrEqualTo(2));
      expect(ble.writes.length, greaterThanOrEqualTo(4));
      for (var i = 0; i < ble.writes.length; i++) {
        expect(
          ble.writes[i].value,
          [i.isEven ? 1 : 2],
          reason: 'write $i out of frame order — fragments interleaved',
        );
      }
    },
  );

  testWidgets('spec without animation renders no mode toggle', (tester) async {
    const staticOnly = ImageUploadDto(
      encodable: true,
      resolutionDeviceReported: false,
      animation: false,
      animatedUpload: false,
      maxWidth: 4,
      maxHeight: 4,
    );
    await tester.pumpWidget(
      _wrap(
        const LedImageWidget(
          deviceId: 'AA:BB',
          imageUpload: staticOnly,
          specYaml: 'yaml',
        ),
        ble: FakeBleService(),
        codec: FakeSpecCodec(),
      ),
    );

    expect(find.text('Static'), findsNothing);
    expect(find.text('Animation'), findsNothing);
    expect(find.text('Send to device'), findsOneWidget);
  });

  testWidgets('a printer\'s editor says print, not LED', (tester) async {
    // A cat printer or a Fichero label printer draws on the same editor as
    // an LED panel, but its card read "LED image" and "Send to device".
    const paper = ImageUploadDto(
      encodable: true,
      resolutionDeviceReported: false,
      animation: false,
      animatedUpload: false,
      maxWidth: 8,
      maxHeight: 8,
    );
    await tester.pumpWidget(
      _wrap(
        const LedImageWidget(
          deviceId: 'AA:BB',
          imageUpload: paper,
          specYaml: 'yaml',
          isPrinter: true,
        ),
        ble: FakeBleService(),
        codec: FakeSpecCodec(),
      ),
    );

    expect(find.text('Print an image'), findsOneWidget);
    expect(find.text('LED image'), findsNothing);
    expect(find.text('Print'), findsOneWidget);
    expect(find.text('Send to device'), findsNothing);
  });

  testWidgets('a printer the app cannot drive yet says it cannot print', (
    tester,
  ) async {
    const unsupported = ImageUploadDto(
      encodable: false,
      resolutionDeviceReported: false,
      animation: false,
      animatedUpload: false,
      handler: 'niimbot',
      maxWidth: 8,
      maxHeight: 8,
    );
    await tester.pumpWidget(
      _wrap(
        const LedImageWidget(
          deviceId: 'AA:BB',
          imageUpload: unsupported,
          specYaml: 'yaml',
          isPrinter: true,
        ),
        ble: FakeBleService(),
        codec: FakeSpecCodec(),
      ),
    );

    expect(find.textContaining('cannot print from here'), findsOneWidget);
    expect(find.textContaining('(niimbot)'), findsOneWidget);
  });

  testWidgets('device-reported resolution offers canvas size pickers', (
    tester,
  ) async {
    const deviceReported = ImageUploadDto(
      encodable: true,
      resolutionDeviceReported: true,
      animation: true,
      animatedUpload: false,
      maxWidth: 255,
      maxHeight: 255,
    );
    await tester.pumpWidget(
      _wrap(
        const LedImageWidget(
          deviceId: 'AA:BB',
          imageUpload: deviceReported,
          specYaml: 'yaml',
        ),
        ble: FakeBleService(),
        codec: FakeSpecCodec(),
      ),
    );

    expect(find.textContaining('Width'), findsOneWidget);
    expect(find.textContaining('Height'), findsOneWidget);

    final widthField = find.ancestor(
      of: find.text('Width (1-255)'),
      matching: find.byType(TextFormField),
    );

    // Free-form entry: a non-preset size like a real 25-wide panel works.
    await tester.enterText(widthField, '25');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(find.widgetWithText(TextFormField, '25'), findsOneWidget);

    // Unparseable input snaps the field back to the committed size instead
    // of leaving "abc" on screen over a canvas that kept its old dimensions.
    await tester.enterText(widthField, 'abc');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(find.widgetWithText(TextFormField, 'abc'), findsNothing);
    expect(find.widgetWithText(TextFormField, '25'), findsOneWidget);

    // A clamp settles the text to what was actually committed too — even
    // when it lands on the current size and no resize happens at all.
    await tester.enterText(widthField, '999');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(find.widgetWithText(TextFormField, '255'), findsOneWidget);
    await tester.enterText(widthField, '999');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(find.widgetWithText(TextFormField, '999'), findsNothing);
    expect(find.widgetWithText(TextFormField, '255'), findsOneWidget);
  });

  testWidgets(
    'a device-reported panel snaps the canvas to its advertised resolution',
    (tester) async {
      // The panel advertises 20×20; the canvas must default to that (not the
      // 16×16 guess), or a drawing leaves the outer strands unwritten.
      const deviceReported = ImageUploadDto(
        encodable: true,
        resolutionDeviceReported: true,
        animation: true,
        animatedUpload: false,
        maxWidth: 255,
        maxHeight: 255,
      );
      final codec = FakeSpecCodec()
        ..advertisedResolutionResult = const PanelResolutionDto(
          width: 20,
          height: 20,
        );
      await tester.pumpWidget(
        _wrap(
          const LedImageWidget(
            deviceId: 'AA:BB',
            imageUpload: deviceReported,
            specYaml: 'yaml',
            manufacturerData: {
              0x61EA: [3, 232, 0, 100, 20, 20],
            },
          ),
          ble: FakeBleService(),
          codec: codec,
        ),
      );

      // Starts at the 16×16 guess, then snaps to the advertised 20×20 once the
      // async lookup returns.
      expect(_canvasSizeShowing('Width', 16), findsOneWidget);
      await tester.pumpAndSettle();
      expect(_canvasSizeShowing('Width', 20), findsOneWidget);
      expect(_canvasSizeShowing('Height', 20), findsOneWidget);
      // The advertised payload reached the codec.
      expect(codec.advertisedResolutionArg, {
        0x61EA: [3, 232, 0, 100, 20, 20],
      });
    },
  );

  group('a reported resolution outside the spec bounds is refused', () {
    // A garbled advertisement (a truncated field reads 0) or one past the
    // spec's maximum resized the canvas to it, and — being a live answer —
    // was cached, so every reconnect restored it. Each case fails on the old
    // widget: the canvas takes the bad size and the cache keeps it.
    const deviceReported = ImageUploadDto(
      encodable: true,
      resolutionDeviceReported: true,
      animation: true,
      animatedUpload: false,
      maxWidth: 32,
      maxHeight: 32,
    );

    for (final (label, width, height) in [
      ('a zero width', 0, 20),
      ('a height past the maximum', 20, 64),
    ]) {
      testWidgets('$label leaves the default and is not cached', (
        tester,
      ) async {
        final codec = FakeSpecCodec()
          ..advertisedResolutionResult = PanelResolutionDto(
            width: width,
            height: height,
          );
        await tester.pumpWidget(
          _wrap(
            const LedImageWidget(
              deviceId: 'AA:BB',
              imageUpload: deviceReported,
              specYaml: 'yaml',
              manufacturerData: {
                0x61EA: [3, 232, 0, 100, 20, 20],
              },
            ),
            ble: FakeBleService(),
            codec: codec,
          ),
        );
        await tester.pumpAndSettle();
        expect(codec.advertisedResolutionArg, isNotNull);
        expect(_canvasSizeShowing('Width', 16, max: 32), findsOneWidget);
        expect(_canvasSizeShowing('Height', 16, max: 32), findsOneWidget);
        expect(_prefs.getString('panel_res_AA:BB'), isNull);
      });
    }

    testWidgets('a size no panel has is refused where the spec has no limit', (
      tester,
    ) async {
      final codec = FakeSpecCodec()
        ..advertisedResolutionResult = const PanelResolutionDto(
          width: 65535,
          height: 65535,
        );
      await tester.pumpWidget(
        _wrap(
          const LedImageWidget(
            deviceId: 'AA:BB',
            imageUpload: ImageUploadDto(
              encodable: true,
              resolutionDeviceReported: true,
              animation: true,
              animatedUpload: false,
            ),
            specYaml: 'yaml',
            manufacturerData: {
              0x5401: [1],
            },
          ),
          ble: FakeBleService(),
          codec: codec,
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(codec.advertisedResolutionArg, isNotNull);
      expect(_prefs.getString('panel_res_AA:BB'), isNull);
    });

    testWidgets('an out-of-bounds cached size is not restored', (tester) async {
      await _prefs.setString('panel_res_AA:BB', '64x64');
      await tester.pumpWidget(
        _wrap(
          const LedImageWidget(
            deviceId: 'AA:BB',
            imageUpload: deviceReported,
            specYaml: 'yaml',
          ),
          ble: FakeBleService(),
          codec: FakeSpecCodec(),
        ),
      );
      await tester.pumpAndSettle();
      expect(_canvasSizeShowing('Width', 16, max: 32), findsOneWidget);
    });
  });

  testWidgets('a reconnect with no advertisement uses the cached resolution', (
    tester,
  ) async {
    // Second source: nothing advertised, but a prior session cached the size.
    await _prefs.setString('panel_res_AA:BB', '20x20');
    const deviceReported = ImageUploadDto(
      encodable: true,
      resolutionDeviceReported: true,
      animation: true,
      animatedUpload: false,
      maxWidth: 255,
      maxHeight: 255,
    );
    final codec = FakeSpecCodec();
    await tester.pumpWidget(
      _wrap(
        const LedImageWidget(
          deviceId: 'AA:BB',
          imageUpload: deviceReported,
          specYaml: 'yaml',
        ),
        ble: FakeBleService(),
        codec: codec,
      ),
    );
    await tester.pumpAndSettle();
    expect(_canvasSizeShowing('Width', 20), findsOneWidget);
    // The cache answered, so no BLE DeviceInfo query was needed.
    expect(codec.deviceInfoResolutionCalls, 0);
  });

  testWidgets('with no advertisement or cache, DeviceInfo sizes the canvas', (
    tester,
  ) async {
    // Third source: query the device (mt=2103) and cache the answer.
    const deviceReported = ImageUploadDto(
      encodable: true,
      resolutionDeviceReported: true,
      animation: true,
      animatedUpload: false,
      maxWidth: 255,
      maxHeight: 255,
    );
    final codec = FakeSpecCodec()
      ..storedResponseChar = 'notify'
      ..deviceInfoResolutionResult = const PanelResolutionDto(
        width: 20,
        height: 20,
      );
    // The connect-time push the BLE layer buffered before the editor mounted.
    final ble = FakeBleService()
      ..recentNotificationsToReturn = [
        const [0xf1, 0x01, 0x00, 0x01],
      ];
    // The query waits a real ~2.5s to collect the device's push, so drive it
    // under runAsync (real timers) rather than the fake test clock.
    await tester.runAsync(() async {
      await tester.pumpWidget(
        _wrap(
          const LedImageWidget(
            deviceId: 'AA:BB',
            imageUpload: deviceReported,
            storedUpload: StoredUploadDto(
              containerFormat: 'daniao_amx',
              encodable: true,
            ),
            specYaml: 'yaml',
          ),
          ble: ble,
          codec: codec,
        ),
      );
      // Let the post-frame lookup fire and its collection window elapse.
      await Future<void>.delayed(const Duration(seconds: 3));
    });
    await tester.pump(); // rebuild after the resize

    expect(codec.deviceInfoResolutionCalls, 1);
    // The buffered connect-time push was folded into the decode.
    expect(
      codec.deviceInfoResolutionArg,
      contains(const [0xf1, 0x01, 0x00, 0x01]),
    );
    expect(_canvasSizeShowing('Width', 20), findsOneWidget);
    // And it was cached for next time.
    expect(_prefs.getString('panel_res_AA:BB'), '20x20');
  });

  testWidgets('closing the editor cancels the DeviceInfo probe subscription', (
    tester,
  ) async {
    const deviceReported = ImageUploadDto(
      encodable: true,
      resolutionDeviceReported: true,
      animation: true,
      animatedUpload: false,
      maxWidth: 255,
      maxHeight: 255,
    );
    final codec = FakeSpecCodec()
      ..storedResponseChar = 'notify'
      ..deviceInfoResolutionResult = const PanelResolutionDto(
        width: 20,
        height: 20,
      );
    final controller = StreamController<List<int>>();
    addTearDown(controller.close);
    final ble = FakeBleService(notifyStream: controller.stream);
    await tester.runAsync(() async {
      await tester.pumpWidget(
        _wrap(
          const LedImageWidget(
            deviceId: 'AA:BB',
            imageUpload: deviceReported,
            storedUpload: StoredUploadDto(
              containerFormat: 'daniao_amx',
              encodable: true,
            ),
            specYaml: 'yaml',
          ),
          ble: ble,
          codec: codec,
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(ble.liveSubscriberCount['notify'], 1);

      await tester.pumpWidget(const SizedBox());
      await tester.pump();
      expect(ble.liveSubscriberCount['notify'], 0);
      // Let the probe's collection window end inside the real-timer zone.
      await Future<void>.delayed(const Duration(seconds: 3));
    });
  });

  testWidgets('an empty advertisement with no storage leaves the default', (
    tester,
  ) async {
    const deviceReported = ImageUploadDto(
      encodable: true,
      resolutionDeviceReported: true,
      animation: true,
      animatedUpload: false,
      maxWidth: 255,
      maxHeight: 255,
    );
    final codec = FakeSpecCodec();
    await tester.pumpWidget(
      _wrap(
        const LedImageWidget(
          deviceId: 'AA:BB',
          imageUpload: deviceReported,
          specYaml: 'yaml',
          // No advertisement, no storedUpload -> no source; stays at the default.
        ),
        ble: FakeBleService(),
        codec: codec,
      ),
    );
    await tester.pumpAndSettle();
    expect(_canvasSizeShowing('Width', 16), findsOneWidget);
    expect(codec.advertisedResolutionArg, isNull);
    expect(codec.deviceInfoResolutionCalls, 0);
  });

  testWidgets('switching to Static stops a running preview', (tester) async {
    await tester.pumpWidget(
      _wrap(
        const LedImageWidget(
          deviceId: 'AA:BB',
          imageUpload: _encodableSpec,
          specYaml: 'yaml',
        ),
        ble: FakeBleService(),
        codec: FakeSpecCodec(),
      ),
    );

    await _scrollAndTap(tester, find.text('Animation'));
    await tester.pump();
    await _scrollAndTap(tester, find.byTooltip('Add frame'));
    await tester.pump();
    await _scrollAndTap(tester, find.byTooltip('Preview'));
    await tester.pump();

    // Leaving animation mode must cancel the timer: its stop control
    // unmounts, and a hidden timer would keep cycling the canvas (and
    // change which frame Send uploads). If the timer survived, the pending
    // periodic callbacks would fail the test as un-drained timers.
    await _scrollAndTap(tester, find.text('Static'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 700));

    // Back in animation mode the selection is still frame 2 (where the user
    // left it), not somewhere a runaway timer advanced to.
    await _scrollAndTap(tester, find.text('Animation'));
    await tester.pump();
    final chip2 = tester.widget<ChoiceChip>(
      find.widgetWithText(ChoiceChip, '2'),
    );
    expect(chip2.selected, isTrue);
  });

  testWidgets('unimplemented handler states it plainly, offers no send', (
    tester,
  ) async {
    const notYet = ImageUploadDto(
      handler: 'popled_json',
      encodable: false,
      resolutionDeviceReported: false,
      animation: true,
      animatedUpload: false,
      maxWidth: 32,
      maxHeight: 16,
    );
    await tester.pumpWidget(
      _wrap(
        const LedImageWidget(
          deviceId: 'AA:BB',
          imageUpload: notYet,
          specYaml: 'yaml',
        ),
        ble: FakeBleService(),
        codec: FakeSpecCodec(),
      ),
    );

    expect(find.textContaining('popled_json'), findsOneWidget);
    expect(find.text('Send to device'), findsNothing);
  });

  testWidgets('a spec swapped underneath resizes the canvas with it', (
    tester,
  ) async {
    // The panel mounts this under a constant key, so a remote spec-pack
    // refresh that promotes a different candidate updates the widget in place
    // and this State survives. Without didUpdateWidget the editor kept the old
    // geometry and encoded it against the new spec's YAML.
    const wider = ImageUploadDto(
      handler: 'daniao_ddp',
      encodable: true,
      format: 'rgb888',
      maxWidth: 8,
      maxHeight: 2,
      resolutionDeviceReported: false,
      animation: true,
      animatedUpload: false,
    );
    final codec = FakeSpecCodec();
    final ble = FakeBleService();

    Widget build(ImageUploadDto spec, String yaml) => _wrap(
      LedImageWidget(
        key: const ValueKey('led-image-editor'),
        deviceId: 'AA:BB',
        imageUpload: spec,
        specYaml: yaml,
      ),
      ble: ble,
      codec: codec,
    );

    await tester.pumpWidget(build(_encodableSpec, 'yaml-a'));
    await _scrollAndTap(tester, find.text('Send to device'));
    await tester.pumpAndSettle();
    expect(codec.encodeImageCalls.single.width, 4);
    expect(codec.encodeImageCalls.single.height, 4);

    await tester.pumpWidget(build(wider, 'yaml-b'));
    await tester.pumpAndSettle();
    await _scrollAndTap(tester, find.text('Send to device'));
    await tester.pumpAndSettle();

    final latest = codec.encodeImageCalls.last;
    expect(latest.width, 8);
    expect(latest.height, 2);
    expect(
      latest.rgb.length,
      8 * 2 * 3,
      reason: 'the buffer must match the dimensions it is sent with',
    );
    expect(
      latest.specYaml,
      'yaml-b',
      reason: 'geometry and spec must come from the same snapshot',
    );
    // And the first send is still whole: old spec with old dimensions.
    final first = codec.encodeImageCalls.first;
    expect(first.specYaml, 'yaml-a');
    expect(first.width, 4);
  });

  testWidgets('a send queued before a spec swap keeps its own spec', (
    tester,
  ) async {
    // The other direction of the same snapshot. The geometry was captured at
    // enqueue but the YAML was read later, so a send parked behind an
    // in-flight one encoded the PRE-swap dimensions against the POST-swap
    // spec once didUpdateWidget reset the canvas — the sheared image the
    // snapshot exists to prevent, arrived at backwards.
    const wider = ImageUploadDto(
      handler: 'daniao_ddp',
      encodable: true,
      format: 'rgb888',
      maxWidth: 8,
      maxHeight: 2,
      resolutionDeviceReported: false,
      animation: true,
      animatedUpload: false,
    );
    final gate = Completer<void>();
    final ble = FakeBleService(writeGate: gate.future);
    final codec = FakeSpecCodec();

    Widget build(ImageUploadDto spec, String yaml) => _wrap(
      LedImageWidget(
        key: const ValueKey('led-image-editor'),
        deviceId: 'AA:BB',
        imageUpload: spec,
        specYaml: yaml,
      ),
      ble: ble,
      codec: codec,
    );

    await tester.pumpWidget(build(_encodableSpec, 'yaml-a'));
    await _scrollAndTap(tester, find.text('Animation'));
    await tester.pump();
    await _scrollAndTap(tester, find.text('Stream to device'));
    await tester.pump();
    await tester.pump(); // frame 1 encodes, its write parks on the gate
    expect(codec.encodeImageCalls, hasLength(1));
    expect(codec.encodeImageCalls.single.specYaml, 'yaml-a');

    // Queue a SECOND send behind the parked one. This is the window: it has
    // been enqueued (so its geometry is captured) but not yet encoded, so a
    // late read of widget.specYaml would pick up the swap below.
    await _scrollAndTap(tester, find.text('Stop streaming'));
    await tester.pump();
    await _scrollAndTap(tester, find.text('Stream to device'));
    await tester.pump();
    await tester.pump();
    expect(
      codec.encodeImageCalls,
      hasLength(1),
      reason: 'the second send must still be queued',
    );

    // Swap the spec under the widget while that send is still queued.
    await tester.pumpWidget(build(wider, 'yaml-b'));
    await tester.pump();

    gate.complete();
    await tester.pumpAndSettle();
    expect(codec.encodeImageCalls.length, greaterThanOrEqualTo(2));

    for (final call in codec.encodeImageCalls) {
      expect(
        call.rgb.length,
        call.width * call.height * 3,
        reason: 'every send must carry a buffer matching its dimensions',
      );
      final expected = call.specYaml == 'yaml-a' ? 4 : 8;
      expect(
        call.width,
        expected,
        reason: 'dimensions must match the spec they were encoded against',
      );
    }
  });

  testWidgets('deleting a frame under an in-flight send does not derail it', (
    tester,
  ) async {
    // Stopping a stream re-enables the frame controls while the frame being
    // written is still going — the window this reaches through. The queued
    // send used to index the live list on the far side of its awaits, so
    // deleting the last frame under it threw a RangeError out of the write
    // loop; deleting an earlier one silently sent a different image.
    final gate = Completer<void>();
    final ble = FakeBleService(writeGate: gate.future);
    final codec = FakeSpecCodec();
    await tester.pumpWidget(
      _wrap(
        const LedImageWidget(
          deviceId: 'AA:BB',
          imageUpload: _encodableSpec,
          specYaml: 'yaml',
        ),
        ble: ble,
        codec: codec,
      ),
    );

    await _scrollAndTap(tester, find.text('Animation'));
    await tester.pump();
    await _scrollAndTap(tester, find.byTooltip('Add frame'));
    await tester.pump();
    // _current is now the second (last) frame — the one whose index goes out
    // of range the moment it is removed.
    expect(find.widgetWithText(ChoiceChip, '2'), findsOneWidget);

    await _scrollAndTap(tester, find.text('Stream to device'));
    await tester.pump();
    await tester.pump(); // encode runs, the first write parks on the gate
    expect(codec.encodeImageCalls, hasLength(1));

    // Stop and restart: the restart's frame is queued *behind* the parked one,
    // so it does not read the frame list until the gate opens. That is the
    // window — an enqueued send whose turn has not come yet.
    await _scrollAndTap(tester, find.text('Stop streaming'));
    await tester.pump();
    await _scrollAndTap(tester, find.text('Stream to device'));
    await tester.pump();
    await tester.pump();
    expect(
      codec.encodeImageCalls,
      hasLength(1),
      reason: 'the second send must still be queued',
    );

    await _scrollAndTap(tester, find.text('Stop streaming'));
    await tester.pump();
    await _scrollAndTap(tester, find.byTooltip('Delete frame'));
    await tester.pump();
    expect(find.widgetWithText(ChoiceChip, '2'), findsNothing);

    gate.complete();
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(
      ble.writes,
      isNotEmpty,
      reason: 'the in-flight frame must still finish its writes',
    );
    expect(
      codec.encodeImageCalls,
      hasLength(2),
      reason: 'the queued send must run, not throw on a stale index',
    );
    for (final call in codec.encodeImageCalls) {
      expect(call.rgb.length, call.width * call.height * 3);
    }
  });
}
