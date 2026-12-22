// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/services/uv/uv_art_engine.dart';
import 'package:liberated_bread_mobile/services/uv/uv_layout.dart';
import 'package:liberated_bread_mobile/services/uv/uv_previews.dart';

import '../../fakes/fake_uv_art_engine.dart';
import '../../helpers/uv_fixtures.dart';

void main() {
  // For the engine that turns pixels into an image.
  TestWidgetsFlutterBinding.ensureInitialized();

  late UvLayoutModel layout;
  late UvPreviews previews;
  late FakeUvArt art;

  setUp(() {
    layout = UvLayoutModel(testUvProfile);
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
    // Nor does sizing it while it is flat: it only stretches.
    layout.resize(id, acrossMm: 20);
    await pumpEventQueue();
    expect(art.asked, hasLength(1));

    raise(2);
    await settled(() => previews[id]!.reliefMl > 0);
    expect(art.asked, hasLength(2));
    previews.view = UvView.height;
    await settled(() => art.asked.length == 3);
    expect(art.asked.last.view, UvView.height);
    expect(art.asked.last.fullScaleMm, 2);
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
    bool failed() => previews[id]!.image == null;
    art.failure = StateError('no');
    raise(1);
    await settled(() => failed());
    await pumpEventQueue();
    expect(art.asked, hasLength(2));

    art.failure = null;
    raise(2);
    await settled(() => !failed());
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
}
