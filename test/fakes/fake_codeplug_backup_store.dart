// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:io';

import 'package:liberated_bread_mobile/services/codeplug_backup_store.dart';
import 'package:liberated_bread_mobile/services/radio_programmer.dart';

/// A backup store that keeps everything in memory.
///
/// `testWidgets` runs its body inside a fake-async zone where real file I/O
/// never completes -- a disk write in a screen test is not a slow test, it is
/// a hang. The store's own suite covers the filesystem; what a screen test is
/// for is whether the backup happens, and when.
///
/// A backup's place in [_all], which only grows, is carried in its file name
/// the way the real store's file path identifies it.
class FakeCodeplugBackupStore implements CodeplugBackupStore {
  final List<RadioCodeplug> saved = [];
  final List<RadioCodeplug> _all;

  /// [existing] are backups already on "disk" before the test starts, oldest
  /// first.
  ///
  /// It does not copy the real store's skipping of an image identical to
  /// the newest backup: a screen test's saves are told apart by count.
  FakeCodeplugBackupStore({List<RadioCodeplug> existing = const []})
    : _all = [...existing];

  CodeplugBackup _entry(int index) {
    final codeplug = _all[index];
    return CodeplugBackup(
      file: File('/in-memory/${codeplug.modelId}_$index.bin'),
      modelId: codeplug.modelId,
      takenAt: codeplug.readAt,
    );
  }

  /// Refuses a blank copy, as the real store does: a screen that offered it
  /// one has gone wrong before the store has.
  @override
  Future<CodeplugBackup> save(RadioCodeplug codeplug) async {
    if (codeplug.isBlank) {
      throw BlankCodeplugException.fromRadio(codeplug.length);
    }
    saved.add(codeplug);
    _all.add(codeplug);
    return _entry(_all.length - 1);
  }

  /// Newest first, as the real store lists them.
  @override
  Future<List<CodeplugBackup>> list() async => [
    for (var i = _all.length - 1; i >= 0; i--) _entry(i),
  ];

  @override
  Future<RadioCodeplug> load(CodeplugBackup backup) async =>
      _all[int.parse(
        RegExp(r'_(\d+)\.bin$').firstMatch(backup.file.path)!.group(1)!,
      )];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
