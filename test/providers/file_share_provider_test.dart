// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/providers/file_share_provider.dart';
import 'package:liberated_bread_mobile/services/plan_export_service.dart'
    show ExportedFile;

void main() {
  test('files go to one share sheet together', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    const channel = MethodChannel('dev.fluttercommunity.plus/share');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final shared = <Map<Object?, Object?>>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      shared.add(call.arguments as Map<Object?, Object?>);
      return 'done';
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final container = ProviderContainer();
    addTearDown(container.dispose);

    await container.read(fileShareProvider)([
      for (final name in ['colour', 'height'])
        ExportedFile(
          file: File('/nowhere/$name.png'),
          displayName: '$name.png',
        ),
    ], origin: const Rect.fromLTWH(1, 2, 3, 4));

    final sheet = shared.single;
    expect(sheet['paths'], ['/nowhere/colour.png', '/nowhere/height.png']);
    // Without these an iPad shares nothing.
    expect(
      [
        for (final side in ['X', 'Y', 'Width', 'Height']) sheet['origin$side'],
      ],
      [1, 2, 3, 4],
    );
  });

  testWidgets('a share sheet always has somewhere to point', (tester) async {
    expect(shareOriginOf(null).isEmpty, isFalse);

    late BuildContext nothingToSee;
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: Builder(
            builder: (context) {
              nothingToSee = context;
              return const SizedBox.shrink();
            },
          ),
        ),
      ),
    );
    expect(shareOriginOf(nothingToSee).center, const Offset(400, 300));
    expect(shareOriginOf(nothingToSee).isEmpty, isFalse);
  });
}
