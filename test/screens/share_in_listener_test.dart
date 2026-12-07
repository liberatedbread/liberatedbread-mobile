// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// A file shared into the app that could not be taken. iOS used to drop a
// file over 32 MB, or one it could not read, without a word: the app came
// to the front for it and showed nothing.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/screens/print_shared_file_screen.dart';

const _channel = MethodChannel('ca.pigscanfly.liberatedbread/share_in');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() => messenger.setMockMethodCallHandler(_channel, null));

  Future<void> pump(WidgetTester tester) async {
    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(
          home: ShareInListener(child: Scaffold(body: Text('home'))),
        ),
      ),
    );
    await tester.pump();
  }

  Future<void> deliver(Map<String, Object?> payload) =>
      messenger.handlePlatformMessage(
        _channel.name,
        _channel.codec.encodeMethodCall(MethodCall('shared', payload)),
        (_) {},
      );

  testWidgets('a file too large to take is said to be, while running', (
    tester,
  ) async {
    await pump(tester);
    await deliver({'error': 'too_large', 'name': 'holiday.mov'});
    await tester.pump();

    expect(find.text('That file is too large to print.'), findsOneWidget);
    expect(find.byType(PrintSharedFileScreen), findsNothing);
    expect(find.text('home'), findsOneWidget);
  });

  testWidgets('a file that could not be read is said to be', (tester) async {
    await pump(tester);
    await deliver({'error': 'unreadable'});
    await tester.pump();

    expect(find.text("That file couldn't be opened."), findsOneWidget);
  });

  testWidgets('the app launched for a file it could not take says so too', (
    tester,
  ) async {
    messenger.setMockMethodCallHandler(_channel, (call) async {
      expect(call.method, 'initialShare');
      return {'error': 'too_large', 'name': 'scan.pdf'};
    });
    await pump(tester);
    await tester.pump();
    await tester.pump();

    expect(find.text('That file is too large to print.'), findsOneWidget);
    expect(find.byType(PrintSharedFileScreen), findsNothing);
  });
}
