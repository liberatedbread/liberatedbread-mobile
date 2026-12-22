// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// The UV print studio: import, lay out, raise, and print or save.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/models/uv_printer.dart';
import 'package:liberated_bread_mobile/providers/file_share_provider.dart';
import 'package:liberated_bread_mobile/providers/spec_pack_provider.dart';
import 'package:liberated_bread_mobile/providers/uv_printer_provider.dart';
import 'package:liberated_bread_mobile/screens/uv_pattern_screen.dart';
import 'package:liberated_bread_mobile/screens/uv_printer_screen.dart';
import 'package:liberated_bread_mobile/screens/uv_studio_screen.dart';
import 'package:liberated_bread_mobile/services/plan_export_service.dart'
    show ExportedFile;
import 'package:liberated_bread_mobile/services/print/os_print_service.dart';
import 'package:liberated_bread_mobile/services/print/photo_source.dart';
import 'package:liberated_bread_mobile/services/share_in_service.dart';
import 'package:liberated_bread_mobile/services/uv/simulated_uv_printer.dart';
import 'package:liberated_bread_mobile/services/uv/uv_art_engine.dart';
import 'package:liberated_bread_mobile/services/uv/uv_layout.dart';
import 'package:liberated_bread_mobile/services/uv/uv_printer_controller.dart';
import 'package:liberated_bread_mobile/widgets/uv/uv_item_controls.dart';

import '../fakes/fake_os_print_service.dart';
import '../fakes/fake_photo_source.dart';
import '../fakes/fake_uv_art_engine.dart';
import '../fakes/in_memory_settings_store.dart';
import '../helpers/test_png.dart';
import '../helpers/uv_fixtures.dart';

/// 600 x 300, so 50.8 x 25.4 mm as imported.
Future<Uint8List> _png() => testPng(600, 300);

/// One the app cannot send a job to.
class _FilesOnly extends SimulatedUvPrinter {
  _FilesOnly() : super(id: 'files', name: 'Files', profile: testUvProfile);

  @override
  bool get canPrint => false;
}

/// A printer that takes jobs and has nothing to say about itself.
SimulatedUvPrinter _plain() =>
    SimulatedUvPrinter(id: 'plain', name: 'Plain', profile: testUvProfile);

class _Rig {
  final WidgetTester tester;
  final engine = FakeUvArtEngine();
  final store = InMemorySettingsStore();
  final List<List<ExportedFile>> shared = [];
  late final FakePhotoSource photos;

  _Rig(this.tester);

  /// Open the studio with [printers], a plain one unless given.
  Future<void> pump({
    List<UvPrinterController>? printers,
    SharedFile? file,
    bool shares = false,
    bool camera = false,
  }) async {
    photos = FakePhotoSource(await tester.runAsync(_png), canUseCamera: camera);
    printers ??= [_plain()];
    for (final printer in printers) {
      addTearDown(printer.dispose);
    }
    tester.view.physicalSize = const Size(600, 2600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          uvArtEngineProvider.overrideWithValue(engine),
          uvPrintersProvider.overrideWithValue(printers),
          uvFolderProvider.overrideWithValue(
            (name, {required keep}) async =>
                Directory(keep ? '/kept/$name' : '/passing'),
          ),
          photoSourceProvider.overrideWithValue(photos),
          osPrintServiceProvider.overrideWithValue(FakeOsPrintService()),
          prefsSettingsStoreProvider.overrideWith((ref) async => store),
          hasShareSheetProvider.overrideWithValue(shares),
          fileShareProvider.overrideWithValue(
            (files, {origin}) async => shared.add(files),
          ),
        ],
        child: MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute<void>(
                  builder: (_) => UvStudioScreen(file: file),
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await settle();
  }

  /// Let the image decoder, which is outside the fake clock, catch up.
  Future<void> settle() async {
    for (var i = 0; i < 8; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> tap(Finder what) async {
    await tester.tap(what);
    await settle();
  }

  /// Print on [printer] and stop it again, for the job it was sent.
  Future<UvPrintJob> printOn(SimulatedUvPrinter printer) async {
    await tap(find.text('Print on ${printer.name}'));
    await tap(find.widgetWithText(FilledButton, 'Print'));
    await printer.run(const UvStop());
    return printer.taken.whereType<UvPrint>().single.job;
  }

  Future<void> addArtwork() async {
    await tester.tap(find.text('Add artwork'));
    await settle();
    await tester.tap(find.text('Open a file'));
    await settle();
  }

  Future<void> type(String label, String value) async {
    await tester.enterText(find.widgetWithText(TextField, label), value);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await settle();
  }

  String typed(String label) => tester
      .widget<TextField>(find.widgetWithText(TextField, label))
      .controller!
      .text;

  bool enabled(String label) =>
      tester
          .widget<ButtonStyleButton>(
            find.ancestor(
              of: find.text(label),
              matching: find.bySubtype<ButtonStyleButton>(),
            ),
          )
          .onPressed !=
      null;
}

void main() {
  testWidgets('with nothing on the bed there is nothing to print', (
    tester,
  ) async {
    final rig = _Rig(tester);
    await rig.pump();
    expect(rig.enabled('Save print files'), isFalse);
    expect(rig.enabled('Print on Plain'), isFalse);
    expect(find.text('Relief'), findsNothing);
    expect(find.textContaining('300 × 200 mm'), findsOneWidget);
  });

  testWidgets('an imported image is laid out, sized and moved', (tester) async {
    final rig = _Rig(tester);
    await rig.pump();
    await rig.addArtwork();
    expect(find.text('Artwork 1'), findsOneWidget);
    expect(rig.typed('Width'), '50.8');
    expect(find.textContaining('300 dots per inch'), findsOneWidget);

    await rig.type('Width', '203,2');
    expect(rig.typed('Height'), '101.6');
    expect(find.textContaining('only 75 dots per inch'), findsOneWidget);

    await rig.type('From left', '-20');
    expect(find.textContaining('off the bed'), findsOneWidget);
    await tester.tap(find.byTooltip('Centre'));
    await rig.settle();
    expect(rig.typed('From left'), '48.4');
    expect(find.textContaining('off the bed'), findsNothing);
  });

  testWidgets('it can be sized by its height and put by its top', (
    tester,
  ) async {
    final rig = _Rig(tester);
    await rig.pump();
    await rig.addArtwork();
    await rig.type('Height', '50');
    expect(rig.typed('Width'), '100');
    await rig.type('From top', '12');
    expect(rig.typed('From top'), '12');
    expect(rig.engine.arts.single.asked.last.placement.widthMm, 50.8);
    await rig.tap(find.text('Save print files'));
    expect(find.textContaining('100 × 50 mm'), findsOneWidget);
    expect(find.textContaining('12 mm from the top'), findsOneWidget);
  });

  testWidgets('a typed size that makes no sense changes nothing', (
    tester,
  ) async {
    final rig = _Rig(tester);
    await rig.pump();
    await rig.addArtwork();
    await rig.type('Width', 'wide');
    expect(find.text('1 to 3000'), findsOneWidget);
    expect(rig.typed('Height'), '25.4');
  });

  testWidgets('dragging moves it and its corner sizes it', (tester) async {
    final rig = _Rig(tester);
    await rig.pump();
    await rig.addArtwork();
    final left = double.parse(rig.typed('From left'));
    final item = find.byKey(const ValueKey('uv-item-1'));
    // From the middle of its left half: the corner's target is bigger than
    // it looks.
    await tester.dragFrom(
      tester.getRect(item).centerLeft + const Offset(10, 0),
      const Offset(60, 0),
    );
    await rig.settle();
    expect(double.parse(rig.typed('From left')), greaterThan(left + 10));

    await tester.drag(
      find.byKey(const ValueKey('uv-resize')),
      const Offset(80, 40),
    );
    await rig.settle();
    final width = double.parse(rig.typed('Width'));
    expect(width, greaterThan(70));
    expect(double.parse(rig.typed('Height')), closeTo(width / 2, 0.02));
  });

  testWidgets('relief is offered up to what the printer builds', (
    tester,
  ) async {
    final rig = _Rig(tester);
    await rig.pump();
    await rig.addArtwork();
    expect(find.text('Smoothing'), findsNothing);
    await tester.tap(find.text('Raised'));
    await rig.settle();
    expect(find.text('Smoothing'), findsOneWidget);
    // One height for all of it, so no tones to choose between.
    expect(find.text('Tones used'), findsNothing);
    expect(find.textContaining('4.2 ml'), findsOneWidget);

    await tester.tap(find.text('From brightness'));
    await rig.settle();
    expect(find.text('Tones used'), findsOneWidget);
    final height = tester.widget<Slider>(find.byType(Slider).first);
    expect(height.max, 4);
    height.onChanged!(4);
    await rig.settle();
    expect(rig.engine.arts.single.asked.last.relief.heightMm, 4);
  });

  testWidgets('each control shapes its own part of the relief', (tester) async {
    final rig = _Rig(tester);
    await rig.pump();
    await rig.addArtwork();
    await rig.tap(find.text('From brightness'));
    UvRelief relief() => rig.engine.arts.single.asked.last.relief;
    Future<void> dial(String label, double to) async {
      final dial = find.widgetWithText(UvDial, label);
      tester
          .widget<Slider>(
            find.descendant(of: dial, matching: find.byType(Slider)),
          )
          .onChanged!(to);
      await rig.settle();
    }

    final before = relief();
    await rig.tap(find.text('Dark parts tall'));
    expect(relief(), before.copyWith(invert: true));

    // One doubling up, and one down.
    await dial('Midtones', 1);
    expect(relief(), before.copyWith(invert: true, gamma: 2));
    expect(find.text('Taller'), findsOneWidget);
    await dial('Midtones', -1);
    expect(relief().gamma, 0.5);
    expect(find.text('Lower'), findsOneWidget);
    await dial('Midtones', 0);
    expect(find.text('As they are'), findsOneWidget);

    await dial('Smoothing', 1.5);
    await dial('Edge slope', 4);
    tester.widget<RangeSlider>(find.byType(RangeSlider)).onChanged!(
      const RangeValues(0.2, 0.9),
    );
    await rig.settle();
    expect(find.text('20% to 90%'), findsOneWidget);
    expect(
      relief(),
      before.copyWith(
        invert: true,
        smoothMm: 1.5,
        taperMm: 4,
        floor: 0.2,
        ceiling: 0.9,
      ),
    );
  });

  testWidgets('choosing a height map asks for one, and backing out is fine', (
    tester,
  ) async {
    final rig = _Rig(tester);
    await rig.pump();
    await rig.addArtwork();
    final photo = rig.photos.photo;

    bool chosen(String label) => tester
        .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, label))
        .selected;

    rig.photos.photo = null;
    await tester.tap(find.text('Height map'));
    await rig.settle();
    expect(find.textContaining('white is tallest'), findsOneWidget);
    await tester.tap(find.text('Open a file'));
    await rig.settle();
    expect(chosen('Flat'), isTrue);

    rig.photos.photo = photo;
    await tester.tap(find.text('Height map'));
    await rig.settle();
    await tester.tap(find.text('Open a file'));
    await rig.settle();
    expect(chosen('Height map'), isTrue);
    expect(rig.engine.arts.single.heightMap, isNotNull);
    expect(find.text('Use another height map'), findsOneWidget);
  });

  testWidgets('a file that is not an image is explained', (tester) async {
    final rig = _Rig(tester);
    await rig.pump();
    rig.photos.photo = Uint8List.fromList('hello'.codeUnits);
    await rig.addArtwork();
    expect(
      find.textContaining('could not be read as an image'),
      findsOneWidget,
    );
    expect(find.text('Relief'), findsNothing);
    expect(rig.enabled('Add artwork'), isTrue);
  });

  testWidgets('a photo is asked for with every pixel it has', (tester) async {
    final rig = _Rig(tester);
    await rig.pump();
    await tester.tap(find.text('Add artwork'));
    await rig.settle();
    await tester.tap(find.text('Choose a photo'));
    await rig.settle();
    expect(rig.photos.picks, [null]);
    expect(find.text('Artwork 1'), findsOneWidget);
  });

  testWidgets('the camera is offered where there is one', (tester) async {
    final rig = _Rig(tester);
    await rig.pump(camera: true);
    await rig.tap(find.text('Add artwork'));
    await rig.tap(find.text('Take a photo'));
    expect(rig.photos.taken, 1);
    expect(rig.photos.picks, [null]);
    expect(find.text('Artwork 1'), findsOneWidget);
  });

  testWidgets('a shared file is there on arrival, under its own name', (
    tester,
  ) async {
    final rig = _Rig(tester);
    final png = await tester.runAsync(_png);
    await rig.pump(
      file: SharedFile(bytes: png!, name: 'cat.png'),
    );
    expect(find.text('cat.png'), findsOneWidget);
  });

  testWidgets('saving says where the files are and the height to set', (
    tester,
  ) async {
    final rig = _Rig(tester);
    await rig.pump();
    await rig.addArtwork();
    await tester.tap(find.text('Raised'));
    await tester.tap(find.text('720 dpi'));
    await rig.settle();
    await tester.tap(find.text('Save print files'));
    await rig.settle();
    expect(rig.engine.exports.single, (
      colour: '/kept/Artwork-1/Artwork-1-colour.png',
      height: '/kept/Artwork-1/Artwork-1-height-1mm.png',
    ));
    expect(find.textContaining('Saved /kept/Artwork-1/'), findsOneWidget);
    expect(find.textContaining('full height of 1 mm'), findsOneWidget);
    expect(rig.shared, isEmpty);
  });

  testWidgets('where there is a share sheet the files go to it', (
    tester,
  ) async {
    final rig = _Rig(tester);
    await rig.pump(shares: true);
    await rig.addArtwork();
    await tester.tap(find.text('Save print files'));
    await rig.settle();
    final file = rig.shared.single.single;
    expect(file.displayName, 'Artwork-1-colour.png');
    expect(file.file.path, startsWith('/passing/'));
    expect(find.textContaining('Saved'), findsNothing);
  });

  testWidgets('files that cannot be made say what might help', (tester) async {
    final rig = _Rig(tester);
    await rig.pump();
    await rig.addArtwork();
    rig.engine.failure = StateError('too many pixels');
    await tester.tap(find.text('Save print files'));
    await rig.settle();
    expect(find.textContaining('lower resolution'), findsOneWidget);
    expect(find.textContaining('too many pixels'), findsNothing);
    expect(rig.enabled('Save print files'), isTrue);
  });

  testWidgets('it prints once agreed to, and shows how it goes', (
    tester,
  ) async {
    final printer = _plain();
    final rig = _Rig(tester);
    await rig.pump(printers: [printer]);
    await rig.addArtwork();
    await rig.tap(find.text('Print on Plain'));
    expect(find.textContaining('It starts at once'), findsOneWidget);
    await rig.tap(find.text('Cancel'));
    expect(printer.taken, isEmpty);

    await rig.tap(find.text('Print on Plain'));
    await rig.tap(find.widgetWithText(FilledButton, 'Print'));
    final job = (printer.taken.single as UvPrint).job;
    expect(job.widthMm, closeTo(50.8, 0.01));
    expect(job.colours.path, startsWith('/passing/'));
    // It was not offered a choice of these, so none was made.
    expect(job.layers, isNull);
    expect(job.options, isEmpty);
    expect(find.byType(UvPrinterScreen), findsOneWidget);

    // Back in the studio, the same printer is busy and says so.
    await tester.pageBack();
    await rig.settle();
    expect(find.text('The printer is busy.'), findsOneWidget);
    expect(rig.enabled('Print on Plain'), isFalse);
    await tester.pump(const Duration(minutes: 1));
    await tester.pump();
    expect(rig.enabled('Print on Plain'), isTrue);
  });

  testWidgets('what could spoil a print is said before it starts', (
    tester,
  ) async {
    final rig = _Rig(tester);
    await rig.pump(printers: [SimulatedUvPrinter.workshop()]);
    await rig.addArtwork();
    await rig.type('Width', '203.2');
    await rig.type('From left', '-20');
    await rig.tap(find.text('Print on Demo workshop printer'));
    for (final doubt in [
      '• Artwork 1 hangs off the bed',
      '• Artwork 1 has too few pixels',
      '• The air filter is worn.',
      '• White is low.',
      '• Gloss is past its date.',
      '• Waste tank is nearly full.',
    ]) {
      expect(find.textContaining(doubt), findsOneWidget, reason: doubt);
    }
    // Due, but only for an option that is not on.
    expect(find.textContaining('• Due'), findsNothing);
  });

  testWidgets('care that is overdue is mentioned before a print', (
    tester,
  ) async {
    final printer = SimulatedUvPrinter.workshop();
    final rig = _Rig(tester);
    final longAgo = DateTime.now().subtract(const Duration(days: 8));
    rig.store.values[UvCareLogNotifier.key] = jsonEncode({
      '${printer.id}/wipe-lamp': longAgo.toIso8601String(),
    });
    await rig.pump(printers: [printer]);
    await rig.addArtwork();
    await rig.tap(find.text('Print on Demo workshop printer'));
    expect(find.textContaining('• Due: Wipe the UV lamp.'), findsOneWidget);
  });

  testWidgets('one that takes no jobs still has files and controls', (
    tester,
  ) async {
    final rig = _Rig(tester);
    await rig.pump(printers: [_FilesOnly()]);
    await rig.addArtwork();
    expect(find.text('Print on Files'), findsNothing);
    expect(find.textContaining("the printer's own software"), findsOneWidget);
    expect(rig.enabled('Save print files'), isTrue);
    await rig.tap(find.textContaining('Controls and care.'));
    expect(find.byType(UvPrinterScreen), findsOneWidget);
  });

  testWidgets('layers and options go with the job', (tester) async {
    final printer = SimulatedUvPrinter.workshop();
    final rig = _Rig(tester);
    await rig.pump(printers: [printer]);
    await rig.addArtwork();
    await rig.tap(find.text('White over'));
    expect(find.textContaining('Mirror the artwork'), findsOneWidget);
    await rig.tap(find.byTooltip('Mirror'));
    await rig.tap(find.text('Gloss on top'));
    final job = await rig.printOn(printer);
    expect(job.layers, UvLayers.whiteOver);
    expect(job.options, {UvOption.gloss});
    expect(rig.engine.arts.single.asked.last.placement.mirrored, isTrue);
  });

  testWidgets('bidirectional printing waits until it is calibrated', (
    tester,
  ) async {
    final printer = SimulatedUvPrinter.workshop();
    final rig = _Rig(tester);
    await rig.pump(printers: [printer]);
    await rig.addArtwork();
    final bidirectional = find.widgetWithText(
      SwitchListTile,
      'Bidirectional printing',
    );
    expect(bidirectional, findsNothing);
    await rig.tap(find.text('Bidirectional printing'));
    expect(find.byType(UvPatternScreen), findsOneWidget);
    await rig.tap(find.text('Save'));
    await tester.pageBack();
    await rig.settle();

    await rig.tap(bidirectional);
    expect((await rig.printOn(printer)).options, {UvOption.bidirectional});
  });

  testWidgets('a printer that cannot measure is told the height', (
    tester,
  ) async {
    final printer = SimulatedUvPrinter.compact();
    final rig = _Rig(tester);
    await rig.pump(printers: [printer]);
    await rig.addArtwork();
    const print = 'Print on Demo compact printer';
    const height = 'Height of what you print on';
    expect(rig.enabled(print), isFalse);
    expect(find.textContaining('Say how tall'), findsOneWidget);
    await rig.type(height, '61');
    expect(find.text('0 to 60'), findsOneWidget);
    expect(rig.enabled(print), isFalse);
    await rig.type(height, '12.5');
    expect((await rig.printOn(printer)).surfaceMm, 12.5);
  });

  testWidgets('leaving while a print is being made does not print it', (
    tester,
  ) async {
    final printer = _plain();
    final rig = _Rig(tester);
    await rig.pump(printers: [printer]);
    await rig.addArtwork();
    final gate = rig.engine.gate = Completer<void>();
    await rig.tap(find.text('Print on Plain'));
    await rig.tap(find.widgetWithText(FilledButton, 'Print'));
    expect(find.text('Getting the print ready…'), findsOneWidget);

    await tester.pageBack();
    await rig.settle();
    await rig.tap(find.text('Leave'));
    gate.complete();
    await rig.settle();
    expect(find.byType(UvStudioScreen), findsNothing);
    expect(printer.taken, isEmpty);
  });

  testWidgets('a layout is not thrown away without asking', (tester) async {
    final rig = _Rig(tester);
    await rig.pump();
    await rig.addArtwork();
    await tester.pageBack();
    await rig.settle();
    expect(find.text('Leave this layout?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await rig.settle();
    expect(find.byType(UvStudioScreen), findsOneWidget);

    await tester.tap(find.byTooltip('Remove'));
    await rig.settle();
    expect(rig.engine.arts.single.isDisposed, isTrue);
    // Nothing left to lose, so nothing to ask.
    await tester.pageBack();
    await rig.settle();
    expect(find.byType(UvStudioScreen), findsNothing);
  });

  testWidgets('another printer brings its own bed and limits', (tester) async {
    final rig = _Rig(tester);
    await rig.pump(printers: [_plain(), SimulatedUvPrinter.compact()]);
    await rig.addArtwork();
    await rig.tap(find.text('Raised'));
    tester.widget<Slider>(find.byType(Slider).first).onChanged!(3);
    await rig.settle();
    await rig.tap(find.text('Small'));
    expect(find.textContaining('100 × 50 mm'), findsOneWidget);

    await rig.tap(find.byType(DropdownButton<UvPrinterController>));
    await rig.tap(find.text('Demo compact printer').last);
    expect(find.textContaining('120 × 170 mm'), findsOneWidget);
    expect(find.textContaining('Relief lowered to 1 mm'), findsOneWidget);
    // It has one resolution, so there is none to choose.
    expect(find.text('300 dpi'), findsNothing);
    expect(find.text('Print on Demo compact printer'), findsOneWidget);
  });

  testWidgets('the view switch shows heights against one scale', (
    tester,
  ) async {
    final rig = _Rig(tester);
    await rig.pump();
    await rig.addArtwork();
    await tester.tap(find.text('Raised'));
    await rig.settle();
    await tester.tap(
      find.descendant(
        of: find.byType(SegmentedButton<UvView>),
        matching: find.text('Height'),
      ),
    );
    await rig.settle();
    final asked = rig.engine.arts.single.asked.last;
    expect(asked.view, UvView.height);
    expect(asked.fullScaleMm, 1);
  });

  testWidgets('a wide window puts the bed beside the controls', (tester) async {
    final rig = _Rig(tester);
    await rig.pump();
    await rig.addArtwork();
    tester.view.physicalSize = const Size(900, 420);
    await rig.settle();
    final item = tester.getRect(find.byKey(const ValueKey('uv-item-1')));
    expect(item.right, lessThan(450));
    expect(tester.getTopLeft(find.text('Add artwork')).dx, greaterThan(450));
  });
}
