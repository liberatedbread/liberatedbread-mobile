// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/models/uv_printer.dart';
import 'package:liberated_bread_mobile/services/uv/uv_art_engine.dart';
import 'package:liberated_bread_mobile/services/uv/uv_job.dart';
import 'package:liberated_bread_mobile/services/uv/uv_layout.dart';

import '../../fakes/fake_uv_art_engine.dart';
import '../../helpers/uv_fixtures.dart';

void main() {
  late Directory dir;
  late UvLayoutModel layout;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('uv_job');
    layout = UvLayoutModel(testUvProfile);
  });
  tearDown(() {
    layout.dispose();
    dir.deleteSync(recursive: true);
  });

  void add(String name) =>
      layout.add(FakeUvArt(), name: name, pixelWidth: 100, pixelHeight: 100);

  test('a job is the files, where they go and how to print them', () async {
    final engine = FakeUvArtEngine();
    add('A cat.jpg');
    final item = layout.selected!;
    final flat = await renderUvJob(engine, layout, dpi: 300, folder: dir);
    expect(flat.name, 'A-cat');
    expect(flat.bed, layout.bed);
    expect(flat.xMm, item.xMm);
    expect(flat.colours.path, '${dir.path}/A-cat-colour.png');
    expect(flat.heights, isNull);
    expect(flat.reliefMm, 0);
    expect(engine.exports.single.height, isNull);

    layout.setRelief(
      item.id,
      item.relief.copyWith(source: UvReliefSource.raised, heightMm: 2.5),
    );
    final tall = await renderUvJob(
      engine,
      layout,
      dpi: 720,
      folder: dir,
      layers: UvLayers.whiteUnder,
      options: {UvOption.gloss},
      surfaceMm: 12,
    );
    // The scale is in the name: nothing in the file can say it.
    expect(tall.heights!.path, '${dir.path}/A-cat-height-2.5mm.png');
    expect(tall.reliefMm, 2.5);
    expect(
      (tall.dpi, tall.layers, tall.options.single, tall.surfaceMm),
      (720, UvLayers.whiteUnder, UvOption.gloss, 12.0),
    );
  });

  test('a print that cannot be made leaves no folder behind', () async {
    add('cat');
    final folder = keptUvFolder(dir, 'cat');
    await expectLater(
      renderUvJob(
        FakeUvArtEngine()..failure = StateError('no'),
        layout,
        dpi: 300,
        folder: folder,
      ),
      throwsStateError,
    );
    expect(dir.listSync(), isEmpty);
  });

  test('files that stay are never replaced', () {
    final first = keptUvFolder(dir, 'cat');
    final second = keptUvFolder(dir, 'cat');
    expect(first.path, '${dir.path}/cat');
    expect(second.path, '${dir.path}/cat-2');
    expect(first.existsSync() && second.existsSync(), isTrue);
  });

  test('files on their way elsewhere do not pile up', () {
    final other = File('${dir.path}/not-ours.txt')..createSync();
    File('${passingUvFolder(dir).path}/cat.png').createSync();
    expect(passingUvFolder(dir).listSync(), isEmpty);
    expect(other.existsSync(), isTrue);
  });

  test('a passing folder is private to this user', () {
    final folder = passingUvFolder(dir);
    if (!Platform.isWindows) {
      expect(folder.statSync().mode & 0x1FF, 0x1C0, reason: 'mode 0700');
    }
  });

  test('any name an image has makes a file name', () {
    expect(uvJobName(layout), 'uv-print');
    String named(String name) {
      if (layout.selected case final item?) layout.remove(item.id);
      add(name);
      return uvJobName(layout);
    }

    expect(named('../../etc/passwd'), 'etc-passwd');
    expect(named('猫.png'), 'uv-print');
    expect(named('x' * 200), hasLength(40));
  });
}
