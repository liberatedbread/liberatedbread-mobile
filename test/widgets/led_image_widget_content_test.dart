// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// Making something to show: text, pictures, drawing tools, live faces, and
// leaving an animation on the device.
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/providers/ble_provider.dart';
import 'package:liberated_bread_mobile/providers/saved_device_provider.dart'
    show sharedPreferencesProvider;
import 'package:liberated_bread_mobile/providers/spec_codec_provider.dart';
import 'package:liberated_bread_mobile/services/print/photo_source.dart';
import 'package:liberated_bread_mobile/services/spec_codec.dart';
import 'package:liberated_bread_mobile/widgets/led_content_dialogs.dart';
import 'package:liberated_bread_mobile/widgets/led_image_widget.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../fakes/fake_ble_service.dart';
import '../fakes/fake_spec_codec.dart';

/// A two-frame GIF, 1x1: red, then green.
final _gif = base64Decode(
  'R0lGODlhAQABAIEAAP8AAAAAAAAAAAAAACH/C05FVFNDQVBFMi4wAwEAAAAh+QQACgAAACwAAAAA'
  'AQABAAAIBAABBAQAIfkEAR4AAQAsAAAAAAEAAQCBAP8AAAAAAAAAAAAACAQAAQQEADs=',
);

class _FakePhotos implements PhotoSource {
  _FakePhotos(this.bytes);

  final Uint8List? bytes;
  double? askedSide = -1;

  @override
  bool get canUseCamera => false;

  @override
  Future<Uint8List?> pick({
    required bool camera,
    double? maxSide = 2400,
  }) async {
    askedSide = maxSide;
    return bytes;
  }

  @override
  Future<Uint8List?> pickFile() async => bytes;
}

ImageUploadDto _panel({bool animation = true, bool keeps = false}) =>
    ImageUploadDto(
      handler: 'some_panel',
      encodable: true,
      format: 'rgb888',
      maxWidth: 8,
      maxHeight: 8,
      resolutionDeviceReported: false,
      animation: animation,
      animatedUpload: keeps,
    );

final _plan = ImageWritePlanDto(
  serviceUuid: 'svc',
  writes: [
    ImageWriteDto(characteristicUuid: 'chr', bytes: Uint8List.fromList([1, 2])),
  ],
  nextFrameIndex: 1,
  replyWaits: const [],
);

void main() {
  late FakeSpecCodec codec;
  late FakeBleService ble;
  late _FakePhotos photos;

  setUp(() {
    codec = FakeSpecCodec(imagePlan: _plan);
    ble = FakeBleService();
    photos = _FakePhotos(_gif);
  });

  Future<void> pump(WidgetTester tester, ImageUploadDto spec) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          bleServiceProvider.overrideWithValue(ble),
          specCodecProvider.overrideWithValue(codec),
          photoSourceProvider.overrideWithValue(photos),
          sharedPreferencesProvider.overrideWithValue(prefs),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: SizedBox(
                width: 320,
                child: LedImageWidget(
                  deviceId: 'AA:BB',
                  imageUpload: spec,
                  specYaml: 'yaml',
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  /// Let the engine draw, which fake time does not: up to [pictures] of them,
  /// or until [done] is there.
  Future<void> draw(
    WidgetTester tester, {
    int pictures = 5,
    Finder? done,
  }) async {
    for (var i = 0; i < pictures * 2; i++) {
      if (done != null && done.evaluate().isNotEmpty) return;
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
  }

  Future<List<int>> sent(WidgetTester tester) async {
    await tap(tester, find.text('Send to device'));
    return codec.encodeImageCalls.last.rgb;
  }

  Future<void> paint(WidgetTester tester, int x, int y) async {
    final grid = find.byKey(const Key('led-image-grid'));
    await tester.ensureVisible(grid);
    final cell = tester.getSize(grid).width / 8;
    await tester.tapAt(
      tester.getTopLeft(grid) + Offset((x + 0.5) * cell, (y + 0.5) * cell),
    );
    await tester.pump();
  }

  testWidgets('a GIF becomes frames, whole and at full size', (tester) async {
    await pump(tester, _panel());
    await tap(tester, find.byKey(const Key('led-add-picture')));
    await tap(tester, find.byKey(const ValueKey('led-picture-gallery')));
    await draw(tester);
    expect(find.text('Frame 1 of 2'), findsOneWidget);
    expect(
      photos.askedSide,
      isNull,
      reason: 'resizing a GIF in the picker keeps only its first frame',
    );
  });

  testWidgets('a panel for stills takes the first frame and says so', (
    tester,
  ) async {
    await pump(tester, _panel(animation: false));
    await tap(tester, find.byKey(const Key('led-add-picture')));
    await tap(tester, find.byKey(const ValueKey('led-picture-file')));
    await draw(tester);
    expect(find.textContaining('only the first frame'), findsOneWidget);
    expect((await sent(tester)).sublist(0, 3), [255, 0, 0]);
  });

  testWidgets('a file that is not a picture changes nothing', (tester) async {
    photos = _FakePhotos(Uint8List.fromList([1, 2, 3, 4]));
    await pump(tester, _panel());
    await tap(tester, find.byKey(const Key('led-add-picture')));
    await tap(tester, find.byKey(const ValueKey('led-picture-file')));
    await draw(tester);
    expect(find.textContaining('could not be read'), findsOneWidget);
    expect(await sent(tester), everyElement(0));
  });

  testWidgets('text scrolls where there are frames to scroll in', (
    tester,
  ) async {
    await pump(tester, _panel());
    await tap(tester, find.byKey(const Key('led-add-text')));
    await tester.enterText(find.byKey(const Key('led-text-field')), 'Hi');
    await tester.pump();
    await tester.tap(find.text('Add'));
    await tester.pump();
    final frames = find.textContaining('Frame 1 of ');
    await draw(tester, pictures: 100, done: frames);
    expect(frames, findsOneWidget);
  });

  testWidgets('undo and redo step through what was drawn', (tester) async {
    await pump(tester, _panel(animation: false));
    await paint(tester, 0, 0);
    await paint(tester, 1, 0);
    await tap(tester, find.byTooltip('Undo'));
    var rgb = await sent(tester);
    expect(rgb.sublist(0, 3), isNot([0, 0, 0]));
    expect(rgb.sublist(3, 6), [0, 0, 0]);
    await tap(tester, find.byTooltip('Redo'));
    rgb = await sent(tester);
    expect(rgb.sublist(3, 6), isNot([0, 0, 0]));
    await tap(tester, find.byTooltip('Undo'));
    await tap(tester, find.byTooltip('Undo'));
    expect(await sent(tester), everyElement(0));
  });

  testWidgets('fill colours the whole empty canvas in one step', (
    tester,
  ) async {
    await pump(tester, _panel(animation: false));
    await tap(tester, find.byTooltip('Fill an area'));
    await paint(tester, 4, 4);
    final rgb = await sent(tester);
    expect({for (var i = 0; i < rgb.length; i += 3) rgb[i]}, hasLength(1));
    expect(rgb.first, isNot(0));
    await tap(tester, find.byTooltip('Undo'));
    expect(await sent(tester), everyElement(0));
  });

  testWidgets('an animation can be left on a device that holds one', (
    tester,
  ) async {
    await pump(tester, _panel(keeps: true));
    expect(find.byKey(const Key('led-upload-animation')), findsNothing);
    await tap(tester, find.text('Animation'));
    await tap(tester, find.byTooltip('Add frame'));
    await tap(tester, find.byKey(const Key('led-upload-animation')));
    expect(codec.animationFrames, hasLength(2));
    expect(ble.writes.single.value, [1, 2]);
    expect(find.textContaining('without this phone'), findsOneWidget);
  });

  testWidgets('a device that does not hold animations is not asked to', (
    tester,
  ) async {
    await pump(tester, _panel());
    await tap(tester, find.text('Animation'));
    expect(find.byKey(const Key('led-upload-animation')), findsNothing);
  });

  testWidgets('the scoreboard sends once per change', (tester) async {
    await pump(tester, _panel(animation: false));
    await tap(tester, find.byKey(const Key('led-live-face')));
    await tester.tap(find.text('Scoreboard'));
    await tester.pump(const Duration(milliseconds: 400));
    await draw(tester);
    expect(codec.encodeImageCalls, hasLength(1));
    await tester.pump(const Duration(seconds: 2));
    await draw(tester);
    expect(codec.encodeImageCalls, hasLength(1));
    final add = find.byTooltip('Add one to the left score');
    await tester.ensureVisible(add);
    await tester.tap(add);
    await tester.pump(const Duration(milliseconds: 300));
    await draw(tester);
    expect(codec.encodeImageCalls, hasLength(2));
    final stop = find.text('Stop');
    await tester.ensureVisible(stop);
    await tester.tap(stop);
    await tester.pump(const Duration(seconds: 2));
    expect(codec.encodeImageCalls, hasLength(2));
  });

  group('live faces', () {
    final start = DateTime(2026, 1, 1, 13, 5);
    LiveFace face(LiveFaceKind kind, {bool fine = true}) => LiveFace(
      kind,
      start: start,
      length: const Duration(minutes: 1),
      fine: fine,
    );
    String at(LiveFace f, int seconds, {bool use24Hour = true}) =>
        f.text(start.add(Duration(seconds: seconds)), use24Hour: use24Hour);

    test('the clock follows the phone', () {
      expect(at(face(LiveFaceKind.clock), 0), '13:05');
      expect(at(face(LiveFaceKind.clock), 0, use24Hour: false), '1:05');
    });

    test('a countdown ends at nothing and stays there', () {
      expect(at(face(LiveFaceKind.timer), 0), '1:00');
      expect(at(face(LiveFaceKind.timer), 59), '0:01');
      expect(at(face(LiveFaceKind.timer), 90), '0:00');
    });

    test('a panel that remembers pictures is sent fewer', () {
      final timer = face(LiveFaceKind.timer, fine: false);
      final shown = {for (var s = 0; s <= 60; s++) at(timer, s)};
      expect(shown, containsAll(['1:00', '0:20', '0:10', '0:09', '0:00']));
      expect(shown, hasLength(16));
      expect(at(face(LiveFaceKind.stopwatch, fine: false), 19), '0:10');
    });
  });

  group('a badge', () {
    UploadOptionDto option(
      String name,
      String label,
      List<String> labels, {
      int value = 0,
      List<int> wide = const [],
    }) => UploadOptionDto(
      name: name,
      label: label,
      allowed: Int32List.fromList([for (var i = 0; i < labels.length; i++) i]),
      labels: labels,
      defaultValue: value,
      wide: Int32List.fromList(wide),
    );

    ImageUploadDto badge({int maxBitmapBytes = 8128}) => ImageUploadDto(
      handler: 'some_badge',
      encodable: true,
      format: '1bit-bitmap',
      maxHeight: 16,
      resolutionDeviceReported: false,
      animation: false,
      animatedUpload: false,
      maxBitmapBytes: maxBitmapBytes,
      uploadOptions: [
        option(
          'mode',
          'Movement',
          ['scroll left', 'still'],
          value: 1,
          wide: [0],
        ),
        option('speed', 'Speed', ['1', '2', '3']),
        option('flash', 'Blink', ['off', 'on']),
      ],
    );

    Future<void> choose(WidgetTester tester, String label, String value) async {
      final menu = find.ancestor(
        of: find.text(label),
        matching: find.byType(DropdownMenu<double>),
      );
      await tap(tester, menu.first);
      await tester.tap(find.text(value).last);
      await tester.pumpAndSettle();
    }

    Future<void> write(WidgetTester tester, String text) async {
      await tap(tester, find.byKey(const Key('led-add-text')));
      // One colour of LED has no colours to choose.
      expect(find.text('Letters'), findsNothing);
      await tester.enterText(find.byKey(const Key('led-text-field')), text);
      await tester.pump();
      await tester.tap(find.text('Add'));
      await tester.pump();
      await draw(tester);
      await tester.pump(const Duration(seconds: 1));
    }

    testWidgets('is sent what was chosen, and nothing by default', (
      tester,
    ) async {
      await pump(tester, badge());
      await sent(tester);
      expect(codec.encodeImageOptions, isEmpty);
      await choose(tester, 'Movement', 'Scroll left');
      await choose(tester, 'Speed', '3');
      await tap(tester, find.text('Blink'));
      await sent(tester);
      expect(codec.encodeImageOptions, {'mode': 0, 'speed': 2, 'flash': 1});
    });

    testWidgets('scrolls a message whole, and holds one still to fit', (
      tester,
    ) async {
      await pump(tester, badge());
      await write(tester, 'Hello everyone');
      await sent(tester);
      final canvas = codec.encodeImageCalls.last.width;

      await choose(tester, 'Movement', 'Scroll left');
      final rgb = await sent(tester);
      final call = codec.encodeImageCalls.last;
      expect(call.width, greaterThan(canvas * 2));
      expect(call.width % 8, 0);
      expect(rgb, hasLength(call.width * call.height * 3));
      expect(rgb, contains(255));

      // A slip undone leaves the message whole, and so does the redo of it.
      await paint(tester, 0, 0);
      await tap(tester, find.byTooltip('Undo'));
      expect(await sent(tester), rgb);
      await tap(tester, find.byTooltip('Undo'));
      await tap(tester, find.byTooltip('Redo'));
      expect(await sent(tester), rgb);

      // What is drawn next is what goes.
      await tap(tester, find.byTooltip('Change the whole picture'));
      await tester.tap(find.text('Clear'));
      await tester.pumpAndSettle();
      await sent(tester);
      expect(codec.encodeImageCalls.last.width, canvas);
    });

    testWidgets('says when a message is too long to scroll', (tester) async {
      await pump(tester, badge(maxBitmapBytes: 64));
      await write(tester, 'Hello everyone');
      expect(find.textContaining('too long to scroll'), findsOneWidget);
      // Let it go: it lies over the Send button.
      await tester.pump(const Duration(seconds: 10));
      await tester.pumpAndSettle();
      await choose(tester, 'Movement', 'Scroll left');
      await sent(tester);
      expect(codec.encodeImageCalls.last.width, lessThanOrEqualTo(32));
    });

    testWidgets('can be told how many rows it has', (tester) async {
      await pump(tester, badge());
      await tester.enterText(
        find.widgetWithText(TextField, 'Height (1-16)'),
        '11',
      );
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      await sent(tester);
      expect(codec.encodeImageCalls.last.height, 11);
    });
  });
}
