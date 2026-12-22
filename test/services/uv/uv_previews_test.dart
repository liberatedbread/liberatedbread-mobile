// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/models/uv_printer.dart';
import 'package:liberated_bread_mobile/services/uv/uv_art_engine.dart';
import 'package:liberated_bread_mobile/services/uv/uv_layout.dart';
import 'package:liberated_bread_mobile/services/uv/uv_previews.dart';

import '../../fakes/fake_uv_art_engine.dart';

void main() {
  // For the engine that turns pixels into an image.
  TestWidgetsFlutterBinding.ensureInitialized();

  late UvLayoutModel layout;
  late UvPreviews previews;
  late FakeUvArt art;

  setUp(() {
    layout = UvLayoutModel(builtInUvPrinters.first);
    previews = UvPreviews(layout);
    art = FakeUvArt();
    layout.add(art, name: 'a', pixelWidth: 600, pixelHeight: 300);
  });

  Future<void> settled([bool Function()? until]) async {
    final id = layout.items.first.id;
    final done = until ?? () => previews[id] != null;
    for (var i = 0; i < 200 && !done(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    expect(done(), isTrue);
  }

  void raise(double mm) => layout.setRelief(
    layout.items.first.id,
    layout.items.first.relief.copyWith(
      source: UvReliefSource.raised,
      heightMm: mm,
    ),
  );

  test('dragging draws nothing; what changes the look does', () async {
    await settled();
    expect(art.asked, hasLength(1));
    final id = layout.items.first.id;
    layout.moveBy(id, 5, 5);
    await pumpEventQueue();
    expect(art.asked, hasLength(1));

    raise(2);
    await settled(() => previews[id]!.reliefMl > 0);
    expect(art.asked, hasLength(2));
    expect(art.asked.last.fullScaleMm, 2);
    previews.view = UvView.height;
    await settled(() => art.asked.length == 3);
    expect(art.asked.last.view, UvView.height);
  });

  test('a slider moved while one is being drawn is drawn once, last', () async {
    await settled();
    final gate = art.gate = Completer<void>();
    raise(1);
    await pumpEventQueue();
    for (var mm = 1.1; mm < 3; mm += 0.1) {
      raise(mm);
    }
    raise(3);
    await pumpEventQueue();
    expect(art.asked, hasLength(2));
    art.gate = null;
    gate.complete();
    await settled(() => art.asked.length > 2);
    await pumpEventQueue();
    expect(art.asked, hasLength(3));
    expect(art.asked.last.relief.heightMm, 3);
  });

  test('one that cannot be drawn is not tried forever', () async {
    await settled();
    final id = layout.items.first.id;
    art.failure = StateError('no');
    raise(1);
    await settled(() => previews.failed(id));
    await pumpEventQueue();
    expect(art.asked, hasLength(2));

    art.failure = null;
    raise(2);
    await settled(() => !previews.failed(id));
  });

  test('one removed while being drawn is forgotten', () async {
    await settled();
    final id = layout.items.first.id;
    final gate = art.gate = Completer<void>();
    raise(1);
    await pumpEventQueue();
    layout.remove(id);
    expect(previews[id], isNull);
    gate.complete();
    await pumpEventQueue();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(previews[id], isNull);
  });

  test('colour under a transparent pixel does not glow through', () {
    expect(
      premultiplied(
        Uint8List.fromList([255, 100, 0, 0, 255, 100, 0, 128, 9, 8, 7, 255]),
      ),
      [0, 0, 0, 0, 128, 50, 0, 128, 9, 8, 7, 255],
    );
  });
}
