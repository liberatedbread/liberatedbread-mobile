// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// The export screen as a view of the SecretsExport service. The grouping,
// the JSON shape and the file-sweeping live in secrets_export_test.dart; this
// holds the screen to showing them and handing the file to the share sheet.

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/providers/file_share_provider.dart'
    show fileShareProvider, hasShareSheetProvider;
import 'package:liberated_bread_mobile/providers/secrets_export_provider.dart';
import 'package:liberated_bread_mobile/screens/secrets_export_screen.dart';
import 'package:liberated_bread_mobile/services/plan_export_service.dart'
    show ExportedFile;
import 'package:liberated_bread_mobile/services/secrets_export.dart';

import '../fakes/in_memory_settings_store.dart';
import '../helpers/surface.dart';

void main() {
  late Directory temp;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('secrets_screen_test');
  });

  // A surface tall enough that the whole scrolling list — warning, groups and
  // the export buttons at the foot — is laid out on screen, so a tap on a
  // button is not a tap into empty space below the fold.
  void tallSurface(WidgetTester tester) {
    useSurface(tester, const Size(1200, 3000));
  }

  tearDown(() async {
    if (await temp.exists()) await temp.delete(recursive: true);
  });

  SecretsExport exportWith(Map<String, String> seed) =>
      SecretsExport(InMemorySettingsStore(seed), dirResolver: () async => temp);

  Widget app(List<Override> overrides) => ProviderScope(
    overrides: overrides,
    child: const MaterialApp(home: SecretsExportScreen()),
  );

  testWidgets('an empty store shows the nothing-yet message', (tester) async {
    await tester.pumpWidget(
      app([secretsExportProvider.overrideWithValue(exportWith({}))]),
    );
    await tester.pumpAndSettle();

    expect(
      find.textContaining('No saved tokens or passwords yet'),
      findsOneWidget,
    );
  });

  testWidgets('shows the warning, the count, the groups and the secret', (
    tester,
  ) async {
    await tester.pumpWidget(
      app([
        secretsExportProvider.overrideWithValue(
          exportWith({
            'roomba.3176D6C8.password': ':1:1486937829:gktkDoYpWaDxCfGh',
            'ha_config': '{"token":"abc"}',
          }),
        ),
      ]),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('clear text'), findsOneWidget);
    expect(find.textContaining('2 saved secrets'), findsOneWidget);
    expect(find.text('Home Assistant'), findsOneWidget);
    expect(find.text('iRobot Roomba'), findsOneWidget);
    expect(
      find.textContaining(':1:1486937829:gktkDoYpWaDxCfGh'),
      findsOneWidget,
    );
  });

  testWidgets('the export button hands the written file to the share sheet', (
    tester,
  ) async {
    tallSurface(tester);
    // A no-IO stand-in for the export: writing a real file needs the OS event
    // loop, which a widget test's fake-async zone does not turn — and what the
    // screen is on the hook for here is the WIRING (button -> export -> share),
    // not the file bytes, which secrets_export_test.dart already pins down.
    final recording = _RecordingExport(
      InMemorySettingsStore({'ha_config': '{"token":"abc"}'}),
    );
    ExportedFile? shared;
    await tester.pumpWidget(
      app([
        secretsExportProvider.overrideWithValue(recording),
        hasShareSheetProvider.overrideWithValue(true),
        fileShareProvider.overrideWithValue((files, {origin}) async {
          shared = files.single;
        }),
      ]),
    );
    await tester.pumpAndSettle();
    expect(
      find.widgetWithText(FilledButton, 'Export as a file…'),
      findsOneWidget,
    );

    await tester.tap(find.byType(FilledButton));
    await tester.pumpAndSettle();

    expect(recording.exportCalls, 1);
    expect(shared, isNotNull);
    expect(shared!.displayName, recording.stub.displayName);
  });

  testWidgets('left while the file is written, shares nothing and clears it', (
    tester,
  ) async {
    tallSurface(tester);
    final recording = _RecordingExport(
      InMemorySettingsStore({'ha_config': 'x'}),
    )..written = Completer();
    var shares = 0;
    await tester.pumpWidget(
      app([
        secretsExportProvider.overrideWithValue(recording),
        hasShareSheetProvider.overrideWithValue(true),
        fileShareProvider.overrideWithValue((files, {origin}) async {
          shares++;
        }),
      ]),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byType(FilledButton));
    await tester.pump();
    await tester.pumpWidget(const SizedBox());
    recording
      ..clearCalls = 0
      ..written!.complete();
    await tester.pump();
    expect(shares, 0);
    expect(recording.clearCalls, 1);
  });

  group('Copy all as JSON', () {
    Future<_FakeClipboard> copyAll(WidgetTester tester) async {
      tallSurface(tester);
      final clipboard = _FakeClipboard(tester);
      await tester.pumpWidget(
        app([
          secretsExportProvider.overrideWithValue(
            exportWith({'ha_config': '{"token":"abc"}'}),
          ),
        ]),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Copy all as JSON'));
      await tester.pump();
      expect(clipboard.text, contains('abc'));
      return clipboard;
    }

    testWidgets('leaves the clipboard after a minute', (tester) async {
      final clipboard = await copyAll(tester);
      await tester.pump(const Duration(seconds: 59));
      expect(clipboard.text, contains('abc'));
      await tester.pump(const Duration(seconds: 2));
      expect(clipboard.text, isEmpty);
    });

    testWidgets('leaves it with the screen', (tester) async {
      final clipboard = await copyAll(tester);
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
      expect(clipboard.text, isEmpty);
    });

    testWidgets('copies nothing when left before the export is built', (
      tester,
    ) async {
      tallSurface(tester);
      final clipboard = _FakeClipboard(tester);
      final built = Completer<String>();
      await tester.pumpWidget(
        app([
          secretsExportProvider.overrideWithValue(
            _SlowExport(InMemorySettingsStore({'ha_config': 'x'}), built),
          ),
        ]),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Copy all as JSON'));
      await tester.pump();
      await tester.pumpWidget(const SizedBox());
      built.complete('{"token":"abc"}');
      await tester.pump();
      await tester.pump(const Duration(seconds: 61));
      expect(clipboard.text, isNull);
      expect(clipboard.writes, 0);
    });

    testWidgets('leaves what was copied over it alone', (tester) async {
      final clipboard = await copyAll(tester);
      clipboard.text = 'a shopping list';
      final writes = clipboard.writes;
      await tester.pump(const Duration(seconds: 61));
      expect(clipboard.text, 'a shopping list');
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
      expect(clipboard.text, 'a shopping list');
      expect(clipboard.writes, writes);
    });
  });
}

/// A clipboard held in the test, answering the platform channel's calls.
class _FakeClipboard {
  String? text;
  int writes = 0;

  _FakeClipboard(WidgetTester tester) {
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      switch (call.method) {
        case 'Clipboard.setData':
          writes++;
          text = (call.arguments as Map)['text'] as String?;
          return null;
        case 'Clipboard.getData':
          return {'text': text};
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
  }
}

/// A [SecretsExport] whose [exportFile] records the call and returns a stub
/// without touching the filesystem, so the share wiring can be exercised in a
/// widget test. The grouping and JSON still come from the real implementation.
class _RecordingExport extends SecretsExport {
  _RecordingExport(super.store) : super(dirResolver: _unusedDir);

  int exportCalls = 0;
  int clearCalls = 0;

  /// Holds [exportFile] back until the test completes it.
  Completer<void>? written;
  final ExportedFile stub = ExportedFile(
    file: File('unused-in-tests.json'),
    displayName: 'unused-in-tests.json',
  );

  static Future<Directory> _unusedDir() async =>
      throw StateError('exportFile is stubbed; the dir resolver is not used');

  @override
  Future<ExportedFile> exportFile() async {
    exportCalls++;
    await written?.future;
    return stub;
  }

  @override
  Future<void> clearExports() async => clearCalls++;
}

/// A [SecretsExport] whose JSON arrives only when the test says so, to leave
/// the screen while it is still being built.
class _SlowExport extends SecretsExport {
  _SlowExport(super.store, this.built)
    : super(dirResolver: () async => Directory.systemTemp);

  final Completer<String> built;

  @override
  Future<String> buildJson() => built.future;
}
