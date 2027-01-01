// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// Gathering every token and password the app holds into one portable file, so
// someone can move to another client — or off this app entirely — without
// re-pairing a thing.

import 'dart:convert';
import 'dart:io';

import '../core/log.dart';
import '../core/private_directory.dart';
import 'plan_export_service.dart' show ExportedFile;
import 'settings_store.dart';
import 'spec_pack_service.dart' show CacheDirResolver;

/// One stored secret, as a label a person recognises and the value itself.
class SecretEntry {
  /// The storage key, kept verbatim: it is what the value was filed under and
  /// what another copy of this app would look it up by.
  final String key;

  /// A human-readable field name derived from [key] (`password`, `Access
  /// token`), for the on-screen list. The export file carries [key], not this.
  final String field;

  /// The secret. Shown and copied as-is — a Roomba password opens with `:` and
  /// a trimmed or split one is refused without explanation.
  final String value;

  const SecretEntry({
    required this.key,
    required this.field,
    required this.value,
  });
}

/// The secrets of one service, grouped for display.
class SecretGroup {
  final String label;
  final List<SecretEntry> entries;

  const SecretGroup({required this.label, required this.entries});
}

/// Reads the keychain-backed [SettingsStore] and turns it into something a
/// person can carry away: a grouped view for the screen, and a single JSON
/// file for the share sheet.
///
/// Separate from the screen so the grouping and the file-writing are testable
/// without a widget tree, the sibling of [PlanExportService]. The store already
/// holds only secrets and the handful of ids they are filed against, so the
/// export is simply "everything in there", minus any bookkeeping key.
class SecretsExport {
  final SettingsStore _store;
  final CacheDirResolver _resolveDir;

  SecretsExport(this._store, {required CacheDirResolver dirResolver})
    : _resolveDir = dirResolver;

  /// The format tag written into the export, so a reader can recognise it.
  static const String formatId = 'liberated-bread-secrets';
  static const int formatVersion = 1;

  /// Keys that are bookkeeping, not secrets to carry. The fresh-install marker
  /// lives in SharedPreferences rather than here, but it is named defensively
  /// in case that ever changes.
  static const Set<String> _excludedKeys = {'secure_store_install_marker'};

  /// Every stored secret, sorted by key, empty values dropped.
  Future<List<SecretEntry>> entries() async {
    final all = await _store.readAll();
    final keys = all.keys.where(
      (k) => !_excludedKeys.contains(k) && (all[k] ?? '').isNotEmpty,
    );
    final sorted = keys.toList()..sort();
    return [
      for (final key in sorted)
        SecretEntry(key: key, field: _fieldOf(key), value: all[key]!),
    ];
  }

  /// The secrets grouped by the service they belong to, groups sorted with the
  /// recognised ones first and "Other" last.
  Future<List<SecretGroup>> groups() async {
    final byLabel = <String, List<SecretEntry>>{};
    for (final entry in await entries()) {
      byLabel.putIfAbsent(_labelOf(entry.key), () => []).add(entry);
    }
    int rank(String label) {
      final i = _labelOrder.indexOf(label);
      return i == -1 ? _labelOrder.length : i;
    }

    final labels = byLabel.keys.toList()
      ..sort((a, b) {
        final byRank = rank(a).compareTo(rank(b));
        return byRank != 0 ? byRank : a.compareTo(b);
      });
    return [
      for (final label in labels)
        SecretGroup(label: label, entries: byLabel[label]!),
    ];
  }

  /// How many secrets would be exported — for the screen's summary line and to
  /// decide whether there is anything to export at all.
  Future<int> count() async => (await entries()).length;

  /// The portable document: pretty-printed JSON with a format tag, the time,
  /// and the raw `key: value` map, so another tool reads exactly what the
  /// store held.
  Future<String> buildJson() async {
    final map = {for (final e in await entries()) e.key: e.value};
    return const JsonEncoder.withIndent('  ').convert({
      'format': formatId,
      'version': formatVersion,
      'exported_at': DateTime.now().toUtc().toIso8601String(),
      'secrets': map,
    });
  }

  /// This instance's private export directory, created on first use.
  Directory? _privateDir;

  /// Writes the JSON to a private directory in the cache dir, ready for the
  /// share sheet.
  ///
  /// The directory is private (owner-only on POSIX) and swept first, so at
  /// most one export file — containing passwords in clear
  /// text — ever sits on disk, and [clearExports] removes it once the screen
  /// that made it is gone. It must not be a fixed name under the shared
  /// system temp directory: on Linux another user could read it, pre-create
  /// it, or symlink it before this app did.
  Future<ExportedFile> exportFile() async {
    final dir = await _exportDir();
    await _sweep(dir);
    final stamp = DateTime.now().toUtc().toIso8601String().replaceAll(
      RegExp(r'[:.]'),
      '-',
    );
    final name = 'liberated-bread-secrets-$stamp.json';
    final file = File('${dir.path}/$name');
    await file.writeAsString(await buildJson(), flush: true);
    return ExportedFile(file: file, displayName: name);
  }

  /// Delete every export directory written so far, including one a crash
  /// left behind. Called when the export screen is dismissed: the clear-text
  /// file has no business outliving the screen.
  Future<void> clearExports() async {
    _privateDir = null;
    try {
      final base = await _resolveDir();
      await _removeExportDirs(base);
    } catch (e) {
      // Best effort — a file the OS already reclaimed is the goal anyway.
      Log.app.warning('could not clear secret export files: $e');
    }
  }

  Future<Directory> _exportDir() async {
    final held = _privateDir;
    if (held != null) return held;
    final base = await _resolveDir();
    await base.create(recursive: true);
    await _removeExportDirs(base);
    final dir = await base.createTemp('secret_exports-');
    await restrictDirectory(dir);
    return _privateDir = dir;
  }

  Future<void> _removeExportDirs(Directory base) async {
    if (!await base.exists()) return;
    await for (final entity in base.list(followLinks: false)) {
      if (entity is! Directory) continue;
      final name = entity.uri.pathSegments.lastWhere(
        (segment) => segment.isNotEmpty,
        orElse: () => '',
      );
      if (name == 'secret_exports' || name.startsWith('secret_exports-')) {
        try {
          await entity.delete(recursive: true);
        } catch (_) {
          // Best effort; the next pass tries again.
        }
      }
    }
  }

  Future<void> _sweep(Directory dir) async {
    if (!await dir.exists()) {
      await dir.create(recursive: true);
      return;
    }
    await for (final entity in dir.list(followLinks: false)) {
      if (entity is File) await entity.delete();
    }
  }

  // The order groups appear in; anything not here sorts after, before "Other".
  static const List<String> _labelOrder = [
    'Home Assistant',
    'iRobot Roomba',
    'eufyMake',
    'Device sign-ins',
    'Hub devices',
    'Rabbit Air',
    'Casambi',
    'Radio',
    'Other',
  ];

  static String _labelOf(String key) {
    if (key.startsWith('roomba.')) return 'iRobot Roomba';
    if (key.startsWith('eufy.')) return 'eufyMake';
    if (key == 'ha_config' || key == 'ha_device_id' || key.startsWith('ha_')) {
      return 'Home Assistant';
    }
    if (key.startsWith('credential.')) return 'Device sign-ins';
    if (key.startsWith('hub.')) return 'Hub devices';
    if (key.startsWith('rabbitair.')) return 'Rabbit Air';
    if (key.startsWith('casambi.')) return 'Casambi';
    if (key.startsWith('radio.') || key == 'repeaterbook_app_token') {
      return 'Radio';
    }
    return 'Other';
  }

  // A readable field name from the tail of a dotted key; the whole key when it
  // carries no scope (`ha_config`).
  static String _fieldOf(String key) {
    final tail = key.contains('.') ? key.split('.').last : key;
    return tail.replaceAll('_', ' ');
  }
}
