// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// The label composer: type, preview, print — and the job that reaches the
// target is exactly the previewed raster at the head's width.
import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/core/stop_signal.dart';
import 'package:liberated_bread_mobile/services/saved_device_store.dart';
import 'package:liberated_bread_mobile/providers/ble_provider.dart';
import 'package:liberated_bread_mobile/providers/printer_provider.dart';
import 'package:liberated_bread_mobile/providers/saved_device_provider.dart';
import 'package:liberated_bread_mobile/providers/spec_codec_provider.dart';
import 'package:liberated_bread_mobile/screens/print_label_screen.dart';
import 'package:liberated_bread_mobile/services/print/os_print_service.dart';
import 'package:liberated_bread_mobile/services/print/photo_source.dart';
import 'package:liberated_bread_mobile/services/print/print_target.dart';
import 'package:liberated_bread_mobile/services/spec_codec.dart';
import 'package:liberated_bread_mobile/widgets/print/printer_picker_sheet.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../fakes/fake_ble_service.dart';
import '../fakes/fake_os_print_service.dart';
import '../fakes/fake_photo_source.dart';
import '../fakes/fake_spec_codec.dart';
import '../helpers/surface.dart';
import '../helpers/test_png.dart';

class _RecordingTarget extends LabelPrintTarget {
  final PrintOutcome outcome;

  @override
  final PrintChoiceDto? densityChoice;

  @override
  final PrintChoiceDto? paperTypeChoice;

  _RecordingTarget([
    this.outcome = const PrintOk(),
    this.densityChoice,
    this.paperTypeChoice,
  ]);

  final prints = <({int width, int height, int copies, Uint8List rgb})>[];
  final options = <PrintJobOptions>[];

  @override
  String? lengthLabel;

  @override
  bool canChooseCut = false;

  @override
  String get id => 'AA:BB';

  @override
  String get name => 'Test printer';

  @override
  LabelGeometry get geometry =>
      const LabelGeometry(widthDots: 200, dpi: 203, mediaName: '25mm roll');

  @override
  Future<PrintOutcome> printMono(
    Uint8List rgb,
    int width,
    int height, {
    int copies = 1,
    PrintJobOptions options = const PrintJobOptions(),
    StopSignal? cancel,
  }) async {
    prints.add((width: width, height: height, copies: copies, rgb: rgb));
    this.options.add(options);
    return outcome;
  }
}

/// Prints until it is cancelled, one copy down.
class _SlowTarget extends _RecordingTarget {
  @override
  final bool stopsMidCopy;
  _SlowTarget({required this.stopsMidCopy});

  final finish = Completer<PrintOutcome>();

  @override
  bool get stopsBetweenCopies => true;

  StopSignal? cancel;

  @override
  Future<PrintOutcome> printMono(
    Uint8List rgb,
    int width,
    int height, {
    int copies = 1,
    PrintJobOptions options = const PrintJobOptions(),
    StopSignal? cancel,
  }) {
    this.cancel = cancel;
    return finish.future;
  }
}

/// The cover is opened after the first job.
class _FailsAfterFirst extends _RecordingTarget {
  @override
  PrintOutcome get outcome => this.prints.length > 1
      ? const PrintFailed('The cover is open.')
      : const PrintOk();
}

/// Records like [_RecordingTarget], but each job lasts until [finish].
class _HeldTarget extends _RecordingTarget {
  final finish = Completer<PrintOutcome>();

  @override
  Future<PrintOutcome> printMono(
    Uint8List rgb,
    int width,
    int height, {
    int copies = 1,
    PrintJobOptions options = const PrintJobOptions(),
    StopSignal? cancel,
  }) async {
    await super.printMono(rgb, width, height, copies: copies, options: options);
    return finish.future;
  }
}

class _NarrowTarget extends _RecordingTarget {
  @override
  LabelGeometry get geometry =>
      const LabelGeometry(widthDots: 96, dpi: 203, lengthDots: 240);
}

Future<void> _pump(
  WidgetTester tester,
  LabelPrintTarget target, {
  PhotoSource? photos,
  OsPrintService? osPrint,
}) async {
  // Tall enough that the whole composer, Print button included, is built.
  useSurface(tester, const Size(800, 2400));
  final prefs = await SharedPreferences.getInstance();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        specCodecProvider.overrideWithValue(FakeSpecCodec()),
        sharedPreferencesProvider.overrideWithValue(prefs),
        if (photos != null) photoSourceProvider.overrideWithValue(photos),
        if (osPrint != null) osPrintServiceProvider.overrideWithValue(osPrint),
      ],
      child: MaterialApp(home: PrintLabelScreen(target: target)),
    ),
  );
}

/// Let the debounced render (a timer, then real async image work — a photo
/// decode takes a few round trips) finish.
Future<void> _settleRender(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 200));
  for (var i = 0; i < 8; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pump();
  }
}

/// Tap Print and let the job come back.
Future<void> _tapPrint(WidgetTester tester, [String label = 'Print']) async {
  await tester.ensureVisible(find.text(label));
  await tester.tap(find.text(label));
  await tester.pump();
  await tester.runAsync(() => Future<void>.delayed(Duration.zero));
  await tester.pump();
}

/// Pick [item] from the dropdown labelled [field].
Future<void> _pick(WidgetTester tester, String field, String item) async {
  final dropdown = find.ancestor(
    of: find.text(field),
    matching: find.byWidgetPredicate((w) => w is DropdownButtonFormField),
  );
  await tester.ensureVisible(dropdown);
  await tester.tap(dropdown);
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
  await tester.tap(find.text(item).last);
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('printing sends the previewed raster at the head width', (
    tester,
  ) async {
    final target = _RecordingTarget();
    await _pump(tester, target);
    expect(find.text('Test printer · 25mm roll'), findsOneWidget);

    await tester.enterText(find.byKey(const ValueKey('label-line-0')), 'Oats');
    await _settleRender(tester);
    await tester.tap(find.byIcon(Icons.add).last); // two copies
    await tester.pump();

    await tester.ensureVisible(find.text('Print'));
    await tester.tap(find.text('Print'));
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump();

    expect(target.prints, hasLength(1));
    final job = target.prints.single;
    expect(job.width, 200);
    expect(job.copies, 2);
    expect(job.rgb.length, job.width * job.height * 3);
    expect(job.rgb.any((b) => b == 0), isTrue, reason: 'the text is black');
    expect(find.text('2 labels sent.'), findsOneWidget);
  });

  // Before the fix Print stayed enabled for the 150 ms between an edit and
  // its render, and printed the label from before the edit.
  testWidgets('an edit not yet rendered cannot be printed', (tester) async {
    final target = _RecordingTarget();
    await _pump(tester, target);
    await tester.enterText(find.byKey(const ValueKey('label-line-0')), 'Oats');
    await _settleRender(tester);

    await tester.enterText(find.byKey(const ValueKey('label-line-0')), 'Rye');
    await tester.pump();
    FilledButton print() => tester.widget<FilledButton>(
      find.ancestor(
        of: find.text('Print'),
        matching: find.byType(FilledButton),
      ),
    );
    expect(print().onPressed, isNull, reason: 'the preview still says Oats');

    await _settleRender(tester);
    expect(print().onPressed, isNotNull);
  });

  testWidgets('an empty label cannot be printed', (tester) async {
    final target = _RecordingTarget();
    await _pump(tester, target);
    await _settleRender(tester);
    final button = tester.widget<FilledButton>(
      find.ancestor(
        of: find.text('Print'),
        matching: find.byType(FilledButton),
      ),
    );
    expect(button.onPressed, isNull);
  });

  testWidgets('a failed print says why and keeps the label', (tester) async {
    final target = _RecordingTarget(
      const PrintFailed('Printer is out of labels.'),
    );
    await _pump(tester, target);
    await tester.enterText(find.byKey(const ValueKey('label-line-0')), 'Rye');
    await _settleRender(tester);
    await tester.ensureVisible(find.text('Print'));
    await tester.tap(find.text('Print'));
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump();
    expect(find.text('Printer is out of labels.'), findsOneWidget);
    expect(find.text('Rye'), findsOneWidget);
  });

  testWidgets('a chosen photo prints at the head width', (tester) async {
    final png = (await tester.runAsync(() => testPng(40, 20)))!;
    final photos = FakePhotoSource(png);
    final target = _RecordingTarget();
    await _pump(tester, target, photos: photos);

    await tester.tap(find.text('Photo'));
    await tester.pump();
    // No camera on this fake platform.
    expect(find.text('Take a photo'), findsNothing);
    await tester.tap(find.text('Choose a photo'));
    await tester.pump();
    await _settleRender(tester);

    await tester.ensureVisible(find.text('Print'));
    await tester.tap(find.text('Print'));
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump();

    expect(photos.picks, hasLength(1));
    final job = target.prints.single;
    expect(job.width, 200);
    // 40x20 scaled to 200 across keeps its 2:1 aspect.
    expect(job.height, 100);
    expect(job.rgb.any((b) => b == 0), isTrue);
  });

  testWidgets('the photo brightness slider names itself to a screen reader', (
    tester,
  ) async {
    // The default read the thumb as a bare percentage of the track.
    await _pump(tester, _RecordingTarget(), photos: FakePhotoSource(null));
    await tester.tap(find.text('Photo'));
    await tester.pump();
    final slider = tester.widget<Slider>(find.byType(Slider));
    expect(
      slider.semanticFormatterCallback!(slider.min),
      'Photo brightness, 0 percent',
    );
    expect(
      slider.semanticFormatterCallback!(128),
      'Photo brightness, 50 percent',
    );
    expect(
      slider.semanticFormatterCallback!(slider.max),
      'Photo brightness, 100 percent',
    );
    await _settleRender(tester);
  });

  testWidgets('photo mode cannot print until a photo is chosen', (
    tester,
  ) async {
    await _pump(tester, _RecordingTarget(), photos: FakePhotoSource(null));
    await tester.tap(find.text('Photo'));
    await tester.pump();
    await tester.tap(find.text('Choose a photo'));
    await _settleRender(tester);
    final button = tester.widget<FilledButton>(
      find.ancestor(
        of: find.text('Print'),
        matching: find.byType(FilledButton),
      ),
    );
    expect(button.onPressed, isNull);
  });

  testWidgets('a label can go to a regular printer at its true size', (
    tester,
  ) async {
    final osPrint = FakeOsPrintService();
    final target = _RecordingTarget();
    await _pump(tester, target, osPrint: osPrint);
    await tester.enterText(find.byKey(const ValueKey('label-line-0')), 'Jar');
    await _settleRender(tester);

    await tester.tap(find.byTooltip('Print on a regular printer'));
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump();

    expect(osPrint.jobs.single.name, 'Label');
    expect(target.prints, isEmpty, reason: 'not sent to the label printer');
  });

  testWidgets('paper printing waits for the current label render', (
    tester,
  ) async {
    final osPrint = FakeOsPrintService();
    final target = _RecordingTarget();
    await _pump(tester, target, osPrint: osPrint);
    await tester.enterText(find.byKey(const ValueKey('label-line-0')), 'Oats');
    await _settleRender(tester);
    await tester.tap(find.byTooltip('Print on a regular printer'));
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump();
    expect(osPrint.jobs, hasLength(1));

    await tester.enterText(find.byKey(const ValueKey('label-line-0')), 'Rye');
    await tester.pump();
    final button = tester.widget<IconButton>(
      find.ancestor(
        of: find.byTooltip('Print on a regular printer'),
        matching: find.byType(IconButton),
      ),
    );
    expect(button.onPressed, isNull);
    await tester.tap(find.byTooltip('Print on a regular printer'));
    await tester.pump();
    expect(osPrint.jobs, hasLength(1));

    await _settleRender(tester);
    await tester.tap(find.byTooltip('Print on a regular printer'));
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump();
    expect(osPrint.jobs, hasLength(2));
    expect(osPrint.jobs[1].pdf, isNot(equals(osPrint.jobs[0].pdf)));
  });

  testWidgets('a PDF becomes its first page, at the printer resolution', (
    tester,
  ) async {
    final png = (await tester.runAsync(() => testPng(40, 20)))!;
    final photos = FakePhotoSource(null)
      ..file = Uint8List.fromList('%PDF-1.7 fake'.codeUnits);
    final osPrint = FakeOsPrintService(pages: [png]);
    final target = _RecordingTarget();
    await _pump(tester, target, photos: photos, osPrint: osPrint);

    await tester.tap(find.text('Photo'));
    await tester.pump();
    await tester.tap(find.text('Open a file'));
    await tester.pump();
    await _settleRender(tester);

    expect(osPrint.rasterized.single.dpi, 203);
    await tester.ensureVisible(find.text('Print'));
    await tester.tap(find.text('Print'));
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump();
    expect(target.prints.single.width, 200);
  });

  testWidgets('a photo that fails to render cannot print the old label', (
    tester,
  ) async {
    final photos = FakePhotoSource(Uint8List.fromList([1, 2, 3]));
    final target = _RecordingTarget();
    await _pump(tester, target, photos: photos);
    await tester.enterText(find.byKey(const ValueKey('label-line-0')), 'Old');
    await _settleRender(tester);

    await tester.tap(find.text('Photo'));
    await tester.pump();
    await tester.tap(find.text('Choose a photo'));
    await _settleRender(tester);

    expect(find.text('Could not read that photo.'), findsOneWidget);
    final button = tester.widget<FilledButton>(
      find.ancestor(
        of: find.text('Print'),
        matching: find.byType(FilledButton),
      ),
    );
    expect(button.onPressed, isNull);
  });

  testWidgets('a QR code too detailed for the label cannot be printed', (
    tester,
  ) async {
    final target = _NarrowTarget();
    await _pump(tester, target);
    await tester.enterText(find.byKey(const ValueKey('label-qr')), 'x' * 1000);
    await _settleRender(tester);

    expect(find.textContaining('too detailed for this label'), findsOneWidget);
    final button = tester.widget<FilledButton>(
      find.ancestor(
        of: find.text('Print'),
        matching: find.byType(FilledButton),
      ),
    );
    expect(button.onPressed, isNull);
    expect(target.prints, isEmpty);
  });

  testWidgets('darkness and stock are asked for, sent and remembered', (
    tester,
  ) async {
    _RecordingTarget printer() => _RecordingTarget(
      const PrintOk(),
      PrintChoiceDto(
        allowed: Int64List.fromList([1, 2, 3]),
        labels: const ['light', 'medium', 'dark'],
        defaultValue: 2,
      ),
      PrintChoiceDto(
        allowed: Int64List.fromList([1, 5]),
        labels: const ['gap label', 'transparent'],
        defaultValue: 1,
      ),
    );
    final target = printer();
    await _pump(tester, target);
    await tester.enterText(find.byKey(const ValueKey('label-line-0')), 'Oats');
    await _settleRender(tester);
    expect(find.text('Medium'), findsNWidgets(2), reason: 'size and darkness');
    await _tapPrint(tester);
    expect(target.options.single.density, isNull, reason: 'nothing picked');

    await _pick(tester, 'Darkness', 'Dark');
    await _pick(tester, 'Label stock', 'Transparent');
    await _tapPrint(tester);
    expect(target.options.last.density, 3);
    expect(target.options.last.paperType, 5);

    // The next time this printer is opened.
    await tester.pumpWidget(const SizedBox());
    final again = printer();
    await _pump(tester, again);
    await tester.enterText(find.byKey(const ValueKey('label-line-0')), 'Oats');
    await _settleRender(tester);
    await _tapPrint(tester);
    expect(again.options.single.density, 3);
    expect(again.options.single.paperType, 5);
  });

  testWidgets('a printer that takes neither is not asked', (tester) async {
    await _pump(tester, _RecordingTarget());
    await _settleRender(tester);
    expect(find.text('Darkness'), findsNothing);
    expect(find.text('Label stock'), findsNothing);
  });

  testWidgets('a label is as long as it is said to be, next time too', (
    tester,
  ) async {
    Future<_RecordingTarget> open() async {
      await tester.pumpWidget(const SizedBox());
      final target = _RecordingTarget()..lengthLabel = 'Label length';
      await _pump(tester, target);
      await tester.enterText(
        find.byKey(const ValueKey('label-line-0')),
        'Oats',
      );
      await _settleRender(tester);
      return target;
    }

    final target = await open();
    await _tapPrint(tester);
    final automatic = target.prints.single.height;
    expect(automatic, lessThan(200), reason: 'one line of text');

    await _pick(tester, 'Label length', '30 mm');
    await _settleRender(tester);
    await _tapPrint(tester);
    expect(target.prints.last.height, 240);

    await _pick(tester, 'Label length', 'Another length');
    final field = find.byKey(const ValueKey('label-length'));
    await tester.enterText(field, '22.5');
    await _settleRender(tester);
    await _tapPrint(tester);
    expect(target.prints.last.height, 180);

    // Too long for it: said so, and not printed at the length before.
    await tester.enterText(field, '99999');
    await _settleRender(tester);
    expect(find.textContaining('5 to '), findsOneWidget);
    await _tapPrint(tester);
    expect(target.prints, hasLength(3));

    final again = await open();
    await _tapPrint(tester);
    expect(again.prints.single.height, 180);
  });

  testWidgets('a printer that sizes its own labels is not asked how long', (
    tester,
  ) async {
    await _pump(tester, _NarrowTarget());
    await _settleRender(tester);
    expect(find.text('Automatic, to fit what is on it'), findsNothing);
  });

  for (final (midCopy, stopping) in [
    (true, 'Stopping…'),
    (false, 'Stops after this copy'),
  ]) {
    testWidgets('a run of labels can be cancelled ($stopping)', (tester) async {
      final target = _SlowTarget(stopsMidCopy: midCopy);
      await _pump(tester, target);
      await tester.enterText(
        find.byKey(const ValueKey('label-line-0')),
        'Oats',
      );
      await _settleRender(tester);
      await tester.tap(find.byTooltip('More copies'));
      await tester.tap(find.byTooltip('More copies'));
      await tester.pump();
      expect(find.text('Cancel'), findsNothing);
      await _tapPrint(tester);

      await tester.tap(find.text('Cancel'));
      await tester.pump();
      expect(target.cancel!.stopped, isTrue);
      expect(find.text(stopping), findsOneWidget);

      target.finish.complete(const PrintCancelled(1));
      await tester.pump();
      await tester.pump();
      expect(find.text('Stopped after 1 of 3.'), findsOneWidget);
      expect(find.text(stopping), findsNothing);
      expect(find.text('Print'), findsOneWidget);
    });
  }

  testWidgets('one copy that cannot be stopped has no Cancel', (tester) async {
    final target = _SlowTarget(stopsMidCopy: false);
    await _pump(tester, target);
    await tester.enterText(find.byKey(const ValueKey('label-line-0')), 'Oats');
    await _settleRender(tester);
    await _tapPrint(tester);
    expect(find.text('Sending…'), findsOneWidget);
    expect(find.text('Cancel'), findsNothing);
    target.finish.complete(const PrintOk());
    await tester.pump();
  });

  testWidgets('a run of copies can be left uncut, where the printer can', (
    tester,
  ) async {
    final target = _RecordingTarget()..canChooseCut = true;
    await _pump(tester, target);
    await tester.enterText(find.byKey(const ValueKey('label-line-0')), 'Oats');
    await _settleRender(tester);
    expect(find.text('Cut between labels'), findsNothing, reason: 'one copy');

    await tester.tap(find.byTooltip('More copies'));
    await tester.pump();
    await _tapPrint(tester);
    expect(target.options.last.cutEach, isTrue);
    await tester.tap(find.text('Cut between labels'));
    await _tapPrint(tester);
    expect(target.options.last.cutEach, isFalse);
  });

  testWidgets('a printer that always cuts is not asked', (tester) async {
    await _pump(tester, _RecordingTarget());
    await _settleRender(tester);
    await tester.tap(find.byTooltip('More copies'));
    await tester.pump();
    expect(find.text('Cut between labels'), findsNothing);
  });

  testWidgets('a saved label is printed again another day', (tester) async {
    Future<void> openSaved() async {
      await tester.tap(find.byTooltip('Saved labels'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
    }

    final line = find.byKey(const ValueKey('label-line-0'));
    await _pump(tester, _RecordingTarget());
    await openSaved();
    expect(
      tester
          .widget<ListTile>(find.widgetWithText(ListTile, 'Save this label'))
          .enabled,
      isFalse,
      reason: 'nothing on it',
    );
    await tester.tapAt(const Offset(10, 10));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    await tester.enterText(line, 'Chilli');
    await tester.tap(find.text("Add today's date"));
    await tester.pump();
    await openSaved();
    await tester.tap(find.text('Save this label'));
    await tester.pump();
    expect(find.text('This label is saved'), findsOneWidget);
    await _settleRender(tester);

    // The next time, with something else begun.
    await tester.pumpWidget(const SizedBox());
    final target = _RecordingTarget();
    await _pump(tester, target);
    await tester.enterText(line, 'Rye');
    await tester.pump();
    await openSaved();
    await tester.tap(find.widgetWithText(ListTile, 'Chilli'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Replace this label?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    // Asked too when the text is behind a photo.
    await tester.tap(find.text('Photo'));
    await tester.pump();
    await openSaved();
    await tester.tap(find.widgetWithText(ListTile, 'Chilli'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Replace this label?'), findsOneWidget);
    await tester.tap(find.text('Replace'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Rye'), findsNothing);
    expect(tester.widget<TextField>(line).controller!.text, 'Chilli');
    expect(
      tester
          .widget<SwitchListTile>(
            find.widgetWithText(SwitchListTile, "Add today's date"),
          )
          .value,
      isTrue,
    );
    await _settleRender(tester);
    await _tapPrint(tester);
    expect(target.prints, hasLength(1));

    await openSaved();
    await tester.tap(find.byTooltip('Delete Chilli'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('Delete'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('No saved labels yet.'), findsOneWidget);
  });

  group('a PDF of three pages', () {
    /// Pages told apart by how tall they print.
    Future<FakeOsPrintService> threePages(WidgetTester tester) async =>
        (await tester.runAsync(
          () async => FakeOsPrintService(
            pages: [
              await testPng(40, 20),
              await testPng(40, 40),
              await testPng(40, 60),
            ],
          ),
        ))!;

    Future<void> open(WidgetTester tester, _RecordingTarget target) async {
      await _pump(
        tester,
        target,
        photos: FakePhotoSource(null)
          ..file = Uint8List.fromList('%PDF-1.7 fake'.codeUnits),
        osPrint: await threePages(tester),
      );
      await tester.tap(find.text('Photo'));
      await tester.pump();
      await tester.tap(find.text('Open a file'));
      await tester.pump();
      await _settleRender(tester);
    }

    /// Tap Print all and let every page be drawn and sent.
    Future<void> printAll(WidgetTester tester) async {
      await tester.tap(find.text('Print all 3 pages'));
      await tester.pump();
      await _settleRender(tester);
      await _settleRender(tester);
    }

    testWidgets('is turned through, and prints the page shown', (tester) async {
      final target = _RecordingTarget();
      await open(tester, target);
      expect(find.text('Page 1 of 3'), findsOneWidget);
      await _tapPrint(tester);

      await tester.tap(find.byTooltip('Next page'));
      await tester.pump();
      await _settleRender(tester);
      expect(find.text('Page 2 of 3'), findsOneWidget);
      await _tapPrint(tester);
      expect(
        target.prints.last.height,
        greaterThan(target.prints.first.height),
      );
    });

    testWidgets('prints together', (tester) async {
      final target = _RecordingTarget();
      await open(tester, target);
      await tester.tap(find.byTooltip('More copies'));
      await tester.pump();
      await printAll(tester);
      expect(target.prints, hasLength(3));
      expect(target.prints.map((p) => p.height).toSet(), hasLength(3));
      expect(target.prints.map((p) => p.copies), [2, 2, 2]);
      expect(find.text('3 pages sent.'), findsOneWidget);
    });

    testWidgets('stops at a page that fails, and says how far it got', (
      tester,
    ) async {
      final target = _FailsAfterFirst();
      await open(tester, target);
      await printAll(tester);
      expect(target.prints, hasLength(2));
      expect(
        find.text('Printed 1 of 3 pages: The cover is open.'),
        findsOneWidget,
      );
      expect(find.text('Print'), findsOneWidget);
    });

    testWidgets('can be stopped between two pages', (tester) async {
      final target = _HeldTarget();
      await open(tester, target);
      await printAll(tester);
      expect(find.text('Sending page 1 of 3…'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pump();
      expect(find.text('Stops after this page'), findsOneWidget);
      target.finish.complete(const PrintOk());
      await _settleRender(tester);
      expect(target.prints, hasLength(1));
      expect(find.text('Stopped after 1 of 3 pages.'), findsOneWidget);
    });

    testWidgets('stops when the user leaves', (tester) async {
      final target = _HeldTarget();
      await open(tester, target);
      await printAll(tester);
      await tester.pumpWidget(const SizedBox());
      target.finish.complete(const PrintOk());
      await _settleRender(tester);
      expect(target.prints, hasLength(1));
    });

    testWidgets('has its pages when shared to a saved printer', (tester) async {
      useSurface(tester, const Size(800, 2400));
      final prefs = await SharedPreferences.getInstance();
      final osPrint = await threePages(tester);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            specCodecProvider.overrideWithValue(FakeSpecCodec()),
            sharedPreferencesProvider.overrideWithValue(prefs),
            osPrintServiceProvider.overrideWithValue(osPrint),
            bleServiceProvider.overrideWithValue(FakeBleService()),
            savedPrintersProvider.overrideWith(
              (ref) async => [
                SavedPrinter(
                  name: 'Cat printer',
                  specYaml: 'yaml',
                  raster: const RasterPrintDto(
                    transport: 'ble_write_plan',
                    encodable: true,
                    dpi: 203,
                    dpiAssumed: false,
                    headDots: 384,
                    media: [],
                    variants: [],
                    hardwareTested: true,
                  ),
                  ble: SavedDevice(
                    id: 'AA:BB',
                    name: 'Cat printer',
                    category: 'printer',
                    lastSeen: DateTime(2026),
                  ),
                ),
              ],
            ),
          ],
          child: MaterialApp(
            home: Consumer(
              builder: (context, ref, _) => TextButton(
                onPressed: () => printFileOnSavedPrinter(
                  context,
                  ref,
                  Uint8List.fromList('%PDF-1.7 fake'.codeUnits),
                ),
                child: const Text('Go'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Go'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await _settleRender(tester);
      expect(find.text('Page 1 of 3'), findsOneWidget);
      expect(find.text('Print all 3 pages'), findsOneWidget);
    });
  });

  testWidgets('a PDF of one page has nothing to turn', (tester) async {
    final png = (await tester.runAsync(() => testPng(40, 20)))!;
    await _pump(
      tester,
      _RecordingTarget(),
      photos: FakePhotoSource(null)
        ..file = Uint8List.fromList('%PDF-1.7 fake'.codeUnits),
      osPrint: FakeOsPrintService(pages: [png]),
    );
    await tester.tap(find.text('Photo'));
    await tester.pump();
    await tester.tap(find.text('Open a file'));
    await tester.pump();
    await _settleRender(tester);
    expect(find.byTooltip('Next page'), findsNothing);
    expect(find.textContaining('Print all'), findsNothing);
  });
}
