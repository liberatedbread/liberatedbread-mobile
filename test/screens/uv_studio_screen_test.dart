// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// The UV print studio: import, lay out, raise, and print or save.
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/models/uv_printer.dart';
import 'package:liberated_bread_mobile/providers/file_share_provider.dart';
import 'package:liberated_bread_mobile/providers/spec_pack_provider.dart';
import 'package:liberated_bread_mobile/providers/uv_printer_provider.dart';
import 'package:liberated_bread_mobile/screens/uv_printer_screen.dart';
import 'package:liberated_bread_mobile/screens/uv_studio_screen.dart';
import 'package:liberated_bread_mobile/services/plan_export_service.dart'
    show ExportedFile;
import 'package:liberated_bread_mobile/services/print/os_print_service.dart';
import 'package:liberated_bread_mobile/services/print/photo_source.dart';
import 'package:liberated_bread_mobile/services/share_in_service.dart';
import 'package:liberated_bread_mobile/services/uv/simulated_uv_printer.dart';
import 'package:liberated_bread_mobile/services/uv/uv_art_engine.dart';
import 'package:liberated_bread_mobile/services/uv/uv_export_service.dart';
import 'package:liberated_bread_mobile/services/uv/uv_printer_controller.dart';

import '../fakes/fake_os_print_service.dart';
import '../fakes/fake_uv_art_engine.dart';
import '../fakes/in_memory_settings_store.dart';

class _Photos implements PhotoSource {
  Uint8List? photo;
  double? askedSide;
  _Photos(this.photo);

  @override
  bool get canUseCamera => false;

  @override
  Future<Uint8List?> pick({
    required bool camera,
    double maxSide = PhotoSource.labelPhotoSide,
  }) async {
    askedSide = maxSide;
    return photo;
  }

  @override
  Future<Uint8List?> pickFile() async => photo;
}

/// Records jobs instead of writing them.
class _Exports extends UvExportService {
  final List<UvPrintJob> saved = [];
  _Exports()
    : super(dirResolver: () async => Directory.systemTemp, temporary: false);

  @override
  Future<List<ExportedFile>> save(UvPrintJob job) async {
    saved.add(job);
    return [
      ExportedFile(file: File('/out/${job.name}.png'), displayName: job.name),
    ];
  }
}

/// 600 x 300, so 50.8 x 25.4 mm as imported.
Future<Uint8List> _png() async {
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder).drawRect(
    const Rect.fromLTWH(0, 0, 600, 300),
    Paint()..color = const Color(0xFF3366CC),
  );
  final image = await recorder.endRecording().toImage(600, 300);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return data!.buffer.asUint8List();
}

class _Rig {
  final WidgetTester tester;
  final engine = FakeUvArtEngine();
  final exports = _Exports();
  final store = InMemorySettingsStore();
  final List<List<ExportedFile>> shared = [];
  late final _Photos photos;

  _Rig(this.tester);

  Future<void> pump({
    List<UvPrinterController> printers = const [],
    SharedFile? file,
    bool shares = false,
  }) async {
    photos = _Photos(await tester.runAsync(_png));
    tester.view.physicalSize = const Size(600, 2600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          uvArtEngineProvider.overrideWithValue(engine),
          uvPrintersProvider.overrideWithValue(printers),
          uvExportServiceProvider.overrideWithValue(exports),
          photoSourceProvider.overrideWithValue(photos),
          osPrintServiceProvider.overrideWithValue(FakeOsPrintService()),
          prefsSettingsStoreProvider.overrideWith((ref) async => store),
          hasShareSheetProvider.overrideWithValue(shares),
          filesShareProvider.overrideWithValue(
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
    expect(find.text('Relief'), findsNothing);
    expect(find.textContaining('330 × 420 mm'), findsOneWidget);
    expect(find.textContaining('cannot drive this printer'), findsOneWidget);
    expect(find.byTooltip('Printer controls'), findsNothing);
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
    expect(rig.typed('From left'), '63.4');
    expect(find.textContaining('off the bed'), findsNothing);
  });

  testWidgets('a typed size that makes no sense changes nothing', (
    tester,
  ) async {
    final rig = _Rig(tester);
    await rig.pump();
    await rig.addArtwork();
    await rig.type('Width', 'wide');
    expect(find.text('At least 1'), findsOneWidget);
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
    expect(height.max, 5);
    height.onChanged!(5);
    await rig.settle();
    expect(rig.engine.arts.single.asked.last.relief.heightMm, 5);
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
    expect(rig.engine.arts.single.heightMaps, hasLength(1));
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

  testWidgets('a photo is asked for at more than a label needs', (
    tester,
  ) async {
    final rig = _Rig(tester);
    await rig.pump();
    await tester.tap(find.text('Add artwork'));
    await rig.settle();
    await tester.tap(find.text('Choose a photo'));
    await rig.settle();
    expect(rig.photos.askedSide, greaterThan(PhotoSource.labelPhotoSide));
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
    expect(rig.exports.saved.single.dpi, 720);
    expect(rig.engine.exports.map((e) => e.raster), [
      UvRaster.colour,
      UvRaster.height,
    ]);
    expect(find.textContaining('Saved /out/'), findsOneWidget);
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
    expect(rig.shared, hasLength(1));
    expect(find.textContaining('/out/'), findsNothing);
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

  testWidgets('a printer the app can drive prints, once agreed to', (
    tester,
  ) async {
    final printer = SimulatedUvPrinter.compact();
    addTearDown(printer.dispose);
    final rig = _Rig(tester);
    await rig.pump(printers: [printer]);
    await rig.addArtwork();
    await tester.tap(find.text('Print on Demo compact printer'));
    await rig.settle();
    expect(find.textContaining('It starts at once'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await rig.settle();
    expect(printer.jobs, isEmpty);

    await tester.tap(find.text('Print on Demo compact printer'));
    await rig.settle();
    await tester.tap(find.widgetWithText(FilledButton, 'Print'));
    await rig.settle();
    expect(printer.jobs.single.widthMm, closeTo(50.8, 0.01));
    expect(find.byType(UvPrinterScreen), findsOneWidget);

    // Back in the studio, the same printer is busy and says so.
    await tester.pageBack();
    await rig.settle();
    expect(find.text('The printer is busy.'), findsOneWidget);
    expect(rig.enabled('Print on Demo compact printer'), isFalse);
    await tester.pump(const Duration(minutes: 1));
    await tester.pump();
    expect(rig.enabled('Print on Demo compact printer'), isTrue);
  });

  testWidgets('leaving while a print is being made does not print it', (
    tester,
  ) async {
    final printer = SimulatedUvPrinter.compact();
    addTearDown(printer.dispose);
    final rig = _Rig(tester);
    await rig.pump(printers: [printer]);
    await rig.addArtwork();
    final gate = rig.engine.gate = Completer<void>();
    await tester.tap(find.text('Print on Demo compact printer'));
    await rig.settle();
    await tester.tap(find.widgetWithText(FilledButton, 'Print'));
    await rig.settle();
    expect(find.text('Getting the print ready…'), findsOneWidget);

    await tester.pageBack();
    await rig.settle();
    await tester.tap(find.text('Leave'));
    await rig.settle();
    gate.complete();
    await rig.settle();
    expect(find.byType(UvStudioScreen), findsNothing);
    expect(printer.jobs, isEmpty);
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
    expect(rig.engine.arts.single.disposed, isTrue);
    // Nothing left to lose, so nothing to ask.
    await tester.pageBack();
    await rig.settle();
    expect(find.byType(UvStudioScreen), findsNothing);
  });

  testWidgets('a printer the app does not know can be described', (
    tester,
  ) async {
    final rig = _Rig(tester);
    await rig.pump();
    await rig.addArtwork();
    await tester.tap(find.text('Raised'));
    await rig.settle();
    await tester.tap(find.byType(DropdownButton<String>));
    await rig.settle();
    await tester.tap(find.text('Other UV printer').last);
    await rig.settle();
    await rig.type('Bed width', '9999');
    expect(find.text('10 to 1500'), findsOneWidget);
    await rig.type('Bed width', '610');
    await rig.type('Tallest relief', '0.5');
    expect(find.textContaining('Relief lowered to 0.5 mm'), findsOneWidget);
    await tester.tap(find.byTooltip('Fill the bed'));
    await rig.settle();
    expect(rig.typed('Height'), '200');

    expect(
      rig.store.values[UvPrinterChoiceNotifier.key],
      allOf(contains('"other"'), contains('610')),
    );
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
