// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// Keeping a copy of what was on the radio before.

import 'dart:io';
import 'dart:typed_data';

import '../core/log.dart';
import 'radio_programmer.dart';
import 'spec_pack_service.dart' show CacheDirResolver;

/// A stored copy of a radio's memory.
class CodeplugBackup {
  final File file;
  final String modelId;
  final DateTime takenAt;

  const CodeplugBackup({
    required this.file,
    required this.modelId,
    required this.takenAt,
  });

  String get displayName => file.uri.pathSegments.last;
}

/// Saves and lists codeplug backups under the app documents directory.
///
/// Every write to a radio is preceded by one. That is not a safety gate
/// bolted onto the feature -- it is the same download-then-upload discipline
/// every programming tool uses, and it is the only thing that makes an
/// unverified protocol a recoverable risk rather than a permanent one.
///
/// Nothing here deletes one. The copy read before the app first touched a
/// radio is the only one of its original programming, and a copy says which
/// model it came from but never which radio, so there is no telling which
/// those are: keeping the newest ten of a model and its one oldest lost what
/// the second radio of that model came with. They are 6 to 33 kB each.
class CodeplugBackupStore {
  static const String _dirName = 'radio_backups';

  final CacheDirResolver _resolveDir;

  CodeplugBackupStore({required CacheDirResolver dirResolver})
    : _resolveDir = dirResolver;

  Future<Directory> _root() async {
    final base = await _resolveDir();
    return Directory('${base.path}/$_dirName');
  }

  /// Save [codeplug], returning the file it landed in.
  ///
  /// Throws [BlankCodeplugException] for one with nothing in it, which would
  /// erase whatever radio it was put back on.
  Future<CodeplugBackup> save(RadioCodeplug codeplug) async {
    if (codeplug.isBlank) {
      throw BlankCodeplugException.fromRadio(codeplug);
    }
    final dir = await _root();
    await dir.create(recursive: true);

    // `<model>_<epoch millis>.bin`. The timestamp goes in the name rather
    // than being read back off the filesystem later, because a file's mtime
    // is not when the radio was read -- a copy, a restore from a phone
    // backup, or a sync all rewrite it, and a backup list ordered by mtime
    // would then be ordered by nothing in particular. The underscore is the
    // separator because model ids contain dashes and do not contain
    // underscores.
    final safeModel = codeplug.modelId.replaceAll(RegExp(r'[^A-Za-z0-9-]'), '');
    // An image identical to the newest one is already saved. Every read
    // saves, so without this each look at an unchanged radio added another
    // copy of the same thing to the list.
    final newest = await _newest(safeModel);
    if (newest != null && await _sameImage(newest, codeplug.image)) {
      return newest;
    }
    final stamp = codeplug.readAt.toUtc().millisecondsSinceEpoch;
    final file = File('${dir.path}/${safeModel}_$stamp.bin');
    await file.writeAsBytes(codeplug.image, flush: true);

    return CodeplugBackup(
      file: file,
      modelId: codeplug.modelId,
      takenAt: codeplug.readAt,
    );
  }

  /// Every backup, newest first. Never throws: no backups is a normal state
  /// and an unreadable directory should not take a screen down.
  Future<List<CodeplugBackup>> list() async {
    try {
      final dir = await _root();
      if (!await dir.exists()) return const [];

      final backups = <CodeplugBackup>[];
      await for (final entry in dir.list()) {
        if (entry is! File || !entry.path.endsWith('.bin')) continue;
        final parsed = parseBackupName(entry.uri.pathSegments.last);
        if (parsed == null) continue;
        backups.add(
          CodeplugBackup(
            file: entry,
            modelId: parsed.modelId,
            takenAt: parsed.takenAt,
          ),
        );
      }
      backups.sort((a, b) => b.takenAt.compareTo(a.takenAt));
      return backups;
    } catch (error) {
      Log.radio.warning('listing codeplug backups failed', error: error);
      return const [];
    }
  }

  /// Read one back, ready to write to a radio.
  Future<RadioCodeplug> load(CodeplugBackup backup) async {
    final bytes = await backup.file.readAsBytes();
    return RadioCodeplug(
      modelId: backup.modelId,
      image: Uint8List.fromList(bytes),
      readAt: backup.takenAt,
    );
  }

  Future<CodeplugBackup?> _newest(String modelPrefix) async {
    for (final backup in await list()) {
      if (backup.modelId == modelPrefix) return backup;
    }
    return null;
  }

  static Future<bool> _sameImage(CodeplugBackup backup, Uint8List image) async {
    try {
      final stored = await backup.file.readAsBytes();
      if (stored.length != image.length) return false;
      for (var i = 0; i < stored.length; i++) {
        if (stored[i] != image[i]) return false;
      }
      return true;
    } catch (_) {
      // Unreadable: save a fresh copy rather than trust it.
      return false;
    }
  }
}

/// Read the model and the read-time back out of a filename.
///
/// Returns null for anything this store did not write, so a stray file in
/// the directory is skipped rather than listed as a backup of nothing. A
/// backup shared out of the app keeps its name, and is known by it when it
/// comes back.
({String modelId, DateTime takenAt})? parseBackupName(String name) {
  if (!name.endsWith('.bin')) return null;
  final stem = name.substring(0, name.length - 4);
  final split = stem.lastIndexOf('_');
  if (split <= 0) return null;
  final millis = int.tryParse(stem.substring(split + 1));
  if (millis == null) return null;
  return (
    modelId: stem.substring(0, split),
    takenAt: DateTime.fromMillisecondsSinceEpoch(millis, isUtc: true),
  );
}
