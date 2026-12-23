// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/services/codeplug_backup_store.dart';
import 'package:liberated_bread_mobile/services/radio_programmer.dart';

RadioCodeplug _codeplug({
  String modelId = 'uv-5r-mini',
  int fill = 0x42,
  Uint8List? image,
  DateTime? readAt,
}) => RadioCodeplug(
  modelId: modelId,
  image: image ?? Uint8List.fromList(List<int>.filled(0x100, fill)),
  readAt: readAt ?? DateTime.utc(2026, 8, 28, 12),
);

void main() {
  late Directory temp;
  late CodeplugBackupStore store;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('codeplug_backup_test');
    store = CodeplugBackupStore(dirResolver: () async => temp);
  });

  tearDown(() async {
    if (await temp.exists()) await temp.delete(recursive: true);
  });

  test('nothing backed up yet is an empty list, not an error', () async {
    expect(await store.list(), isEmpty);
  });

  test('saves an image and reads it back byte for byte', () async {
    final original = _codeplug();
    final backup = await store.save(original);

    expect(await backup.file.exists(), isTrue);

    final loaded = await store.load(backup);
    expect(loaded.image, original.image);
    expect(loaded.modelId, 'uv-5r-mini');
  });

  test('names the file after the radio and when it was read', () async {
    final backup = await store.save(_codeplug());
    expect(backup.displayName, startsWith('uv-5r-mini_'));
    expect(backup.displayName, endsWith('.bin'));
    // A colon in a filename is fine on one platform and not on another.
    expect(backup.displayName, isNot(contains(':')));
  });

  test('the read time comes from the name, not the file\'s mtime', () async {
    // A copy, a restore from a phone backup or a sync all rewrite an mtime.
    // A backup list ordered by mtime would then be ordered by nothing.
    final backup = await store.save(
      _codeplug(readAt: DateTime.utc(2020, 5, 6)),
    );
    expect(backup.takenAt.toUtc(), DateTime.utc(2020, 5, 6));
    expect(
      (await store.list()).single.takenAt.toUtc(),
      DateTime.utc(2020, 5, 6),
    );
  });

  test('the read time comes from the name, not the file\'s mtime', () async {
    // A copy, a restore from a phone backup or a sync all rewrite an mtime.
    // A backup list ordered by mtime would then be ordered by nothing.
    final backup = await store.save(
      _codeplug(readAt: DateTime.utc(2020, 5, 6)),
    );
    expect(backup.takenAt.toUtc(), DateTime.utc(2020, 5, 6));
    expect(
      (await store.list()).single.takenAt.toUtc(),
      DateTime.utc(2020, 5, 6),
    );
  });

  test('lists newest first', () async {
    await store.save(_codeplug(fill: 1, readAt: DateTime.utc(2026, 1)));
    await store.save(_codeplug(fill: 2, readAt: DateTime.utc(2026, 8)));
    await store.save(_codeplug(fill: 3, readAt: DateTime.utc(2026, 4)));

    final all = await store.list();
    expect(all, hasLength(3));
    for (var i = 1; i < all.length; i++) {
      expect(
        all[i - 1].takenAt.isAfter(all[i].takenAt) ||
            all[i - 1].takenAt == all[i].takenAt,
        isTrue,
      );
    }
  });

  // Regression: each model kept its newest ten backups and its one oldest.
  // Two radios of a model share that pool, since a backup names only the
  // model, so ten sessions after the second radio's first read, the only
  // copy of what it came with was deleted.
  test('keeps the first copy of every radio of a model', () async {
    RadioCodeplug of(int radio, int version, int hour) => _codeplug(
      image: Uint8List.fromList([radio, version, 0, 0]),
      readAt: DateTime.utc(2026, 1, 1, hour),
    );
    await store.save(of(1, 0, 0));
    await store.save(of(2, 0, 1));
    for (var i = 1; i <= 30; i++) {
      await store.save(of(1 + i % 2, i, 1 + i));
    }
    final kept = {
      for (final backup in await store.list())
        (await store.load(backup)).image.take(2).join(','),
    };
    expect(kept, containsAll(['1,0', '2,0']));
    expect(kept, hasLength(32), reason: 'and everything since');
  });

  // Every read saves, so without this each look at an unchanged radio left
  // another copy of the same thing in the list.
  test('re-reading an unchanged radio saves nothing new', () async {
    final factory = await store.save(
      _codeplug(fill: 0x11, readAt: DateTime.utc(2026, 1, 1)),
    );
    for (var i = 0; i < 5; i++) {
      final again = await store.save(
        _codeplug(fill: 0x22, readAt: DateTime.utc(2026, 2, 1 + i)),
      );
      // Identical to the newest: that one is handed back, nothing written.
      expect(again.takenAt, DateTime.utc(2026, 2, 1));
    }
    final all = await store.list();
    expect(all, hasLength(2));
    expect(all.last.file.path, factory.file.path);
    expect((await store.load(all.last)).image.first, 0x11);
  });

  // Regression: the demo radio reads as all 0xFF, and its copies were saved
  // beside real ones. Restored over Bluetooth, one erases a radio.
  test('a blank copy is refused, never saved', () async {
    for (final blank in [
      _codeplug(fill: 0xFF),
      // A cable radio's copy starts with the ident it answered with.
      _codeplug(
        modelId: 'uv5r',
        image: Uint8List(0x1948)
          ..fillRange(0, 0x1948, 0xFF)
          ..setRange(0, 8, [0xAA, 0x30, 0x76, 0x04, 0x00, 0x05, 0x20, 0xDD]),
      ),
    ]) {
      await expectLater(
        store.save(blank),
        throwsA(isA<BlankCodeplugException>()),
      );
    }
    expect(await store.list(), isEmpty);
  });

  test('an unreadable directory is no backups rather than a crash', () async {
    final broken = CodeplugBackupStore(
      dirResolver: () async => throw const FileSystemException('nope'),
    );
    expect(await broken.list(), isEmpty);
  });

  test('a model id with path characters cannot escape the directory', () async {
    final backup = await store.save(_codeplug(modelId: '../../etc/passwd'));
    expect(backup.file.parent.path, endsWith('radio_backups'));
    expect(backup.displayName, isNot(contains('/')));
  });

  test('ignores files that are not backups', () async {
    await store.save(_codeplug());
    await File('${temp.path}/radio_backups/notes.txt').writeAsString('hello');
    expect(await store.list(), hasLength(1));
  });
}
