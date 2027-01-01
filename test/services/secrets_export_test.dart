// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/services/secrets_export.dart';

import '../fakes/in_memory_settings_store.dart';

void main() {
  late Directory temp;
  late InMemorySettingsStore store;
  late SecretsExport export;

  // A realistic spread of what the keychain holds: a Roomba password, the
  // Home Assistant config blob, a TV sign-in, a radio token, and something
  // unrecognised — plus an empty value that must be dropped.
  Map<String, String> seed() => {
    'roomba.3176D6C8.password': ':1:1486937829:gktkDoYpWaDxCfGh',
    'roomba.3176D6C8.name': 'Downstairs',
    'ha_config': '{"baseUrl":"http://ha.local:8123","token":"abc.def.ghi"}',
    'ha_device_id': 'dev-123',
    'credential.vizio-smartcast.auth_token': 'Zx1y2',
    'repeaterbook_app_token': 'rb-token-9',
    'something.unknown.key': 'keep-me',
    'roomba.3176D6C8.last_ip': '', // empty: not a secret, dropped
  };

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('secrets_export_test');
    store = InMemorySettingsStore(seed());
    export = SecretsExport(store, dirResolver: () async => temp);
  });

  tearDown(() async {
    if (await temp.exists()) await temp.delete(recursive: true);
  });

  test('entries drop empty values and sort by key', () async {
    final entries = await export.entries();
    final keys = [for (final e in entries) e.key];

    expect(keys, isNot(contains('roomba.3176D6C8.last_ip')));
    expect(keys, equals([...keys]..sort()));
    expect(await export.count(), keys.length);
    expect(keys.length, 7);
  });

  test('a field name is derived from the tail of the key', () async {
    final entries = await export.entries();
    final byKey = {for (final e in entries) e.key: e.field};

    expect(byKey['roomba.3176D6C8.password'], 'password');
    expect(byKey['credential.vizio-smartcast.auth_token'], 'auth token');
    expect(byKey['ha_config'], 'ha config');
  });

  test(
    'groups carry the right labels, recognised first and Other last',
    () async {
      final groups = await export.groups();
      final labels = [for (final g in groups) g.label];

      expect(labels.first, 'Home Assistant'); // ha_config + ha_device_id
      expect(labels.last, 'Other'); // something.unknown.key
      expect(labels, contains('iRobot Roomba'));
      expect(labels, contains('Device sign-ins'));
      expect(labels, contains('Radio'));

      final roomba = groups.firstWhere((g) => g.label == 'iRobot Roomba');
      expect(roomba.entries.map((e) => e.key), [
        'roomba.3176D6C8.name',
        'roomba.3176D6C8.password',
      ]);
    },
  );

  test('the JSON document round-trips the raw keys and values', () async {
    final decoded =
        jsonDecode(await export.buildJson()) as Map<String, dynamic>;

    expect(decoded['format'], SecretsExport.formatId);
    expect(decoded['version'], SecretsExport.formatVersion);
    expect(DateTime.parse(decoded['exported_at'] as String).isUtc, isTrue);

    final secrets = (decoded['secrets'] as Map).cast<String, String>();
    final expected = {...seed()}..removeWhere((_, v) => v.isEmpty);
    expect(secrets, equals(expected));
    // The clear-text password is present verbatim — a trimmed one is refused.
    expect(
      secrets['roomba.3176D6C8.password'],
      ':1:1486937829:gktkDoYpWaDxCfGh',
    );
  });

  test(
    'exportFile writes the JSON in a private secret_exports directory',
    () async {
      final exported = await export.exportFile();

      expect(await exported.file.exists(), isTrue);
      expect(
        exported.file.parent.path,
        startsWith('${temp.path}/secret_exports-'),
      );
      expect(exported.displayName, startsWith('liberated-bread-secrets-'));
      expect(exported.displayName, endsWith('.json'));

      final decoded =
          jsonDecode(await exported.file.readAsString())
              as Map<String, dynamic>;
      expect((decoded['secrets'] as Map), isNotEmpty);
      if (!Platform.isWindows) {
        // Owner-only: no other user can list it or read the clear-text export.
        final stat = await exported.file.parent.stat();
        expect(stat.mode & 0x1FF, 0x1C0, reason: 'expected mode 0700');
      }
    },
  );

  test(
    'each export sweeps the last, so one clear-text file exists at a time',
    () async {
      final first = await export.exportFile();
      final second = await export.exportFile();

      expect(first.file.path, isNot(second.file.path));
      expect(await first.file.exists(), isFalse);
      expect(await second.file.exists(), isTrue);

      final dir = second.file.parent;
      final files = await dir.list().where((e) => e is File).toList();
      expect(files, hasLength(1));
    },
  );

  test(
    'a leftover export directory from a crash is swept on the next one',
    () async {
      final stale = await Directory('${temp.path}/secret_exports').create();
      final staleFile = File('${stale.path}/old.json')
        ..writeAsStringSync('{"secrets":{"ha_config":"old"}}');

      final exported = await export.exportFile();

      expect(await staleFile.exists(), isFalse);
      expect(await stale.exists(), isFalse);
      expect(await exported.file.exists(), isTrue);
    },
  );

  test('clearExports removes the written file', () async {
    final exported = await export.exportFile();
    expect(await exported.file.exists(), isTrue);

    await export.clearExports();
    expect(await exported.file.exists(), isFalse);
  });

  test('an empty store exports nothing', () async {
    final empty = SecretsExport(
      InMemorySettingsStore(),
      dirResolver: () async => temp,
    );
    expect(await empty.count(), 0);
    expect(await empty.groups(), isEmpty);

    final decoded = jsonDecode(await empty.buildJson()) as Map<String, dynamic>;
    expect((decoded['secrets'] as Map), isEmpty);
  });
}
