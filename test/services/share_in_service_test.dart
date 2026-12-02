// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// ShareInService: the Dart half of "Share → Liberated Bread". The native side
// is exercised by the Android build; this pins the channel contract.

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/services/share_in_service.dart';

const _channel = MethodChannel('ca.pigscanfly.liberatedbread/share_in');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() => messenger.setMockMethodCallHandler(_channel, null));

  test('the launch share is decoded once', () async {
    messenger.setMockMethodCallHandler(_channel, (call) async {
      expect(call.method, 'initialShare');
      return {
        'bytes': Uint8List.fromList([1, 2, 3]),
        'mime': 'application/pdf',
        'name': 'label.pdf',
      };
    });
    final service = ShareInService();
    addTearDown(service.dispose);
    final file = await service.initialShare();
    expect(file!.bytes, [1, 2, 3]);
    expect(file.mime, 'application/pdf');
    expect(file.name, 'label.pdf');
  });

  test('no share, an empty share, or no handler is null', () async {
    final service = ShareInService();
    addTearDown(service.dispose);
    // No handler at all (Linux, iOS before "Open in" lands).
    expect(await service.initialShare(), isNull);

    messenger.setMockMethodCallHandler(_channel, (_) async => null);
    expect(await service.initialShare(), isNull);

    messenger.setMockMethodCallHandler(
      _channel,
      (_) async => {'bytes': Uint8List(0)},
    );
    expect(await service.initialShare(), isNull);
  });

  test('a share while running arrives on the stream', () async {
    final service = ShareInService();
    addTearDown(service.dispose);
    final next = service.incoming.first;
    await messenger.handlePlatformMessage(
      _channel.name,
      _channel.codec.encodeMethodCall(
        MethodCall('shared', {
          'bytes': Uint8List.fromList([9]),
          'mime': 'image/png',
        }),
      ),
      (_) {},
    );
    final file = await next.timeout(const Duration(seconds: 1));
    expect(file.bytes, [9]);
    expect(file.name, isNull);
  });

  // Before the fix the handler went in when the home shell mounted, so a
  // share while the terms screen was up reached no handler and was lost.
  test('a share with nobody listening is held for the listener', () async {
    final service = ShareInService();
    addTearDown(service.dispose);
    await messenger.handlePlatformMessage(
      _channel.name,
      _channel.codec.encodeMethodCall(
        MethodCall('shared', {
          'bytes': Uint8List.fromList([7]),
        }),
      ),
      (_) {},
    );
    final held = service.takeWaiting();
    expect(held!.bytes, [7]);
    expect(service.takeWaiting(), isNull, reason: 'handed over once');
  });

  group('a share the native side could not hand over', () {
    Future<void> deliver(Map<String, Object?> payload) =>
        messenger.handlePlatformMessage(
          _channel.name,
          _channel.codec.encodeMethodCall(MethodCall('shared', payload)),
          (_) {},
        );

    test('arrives as a failure with words for it, not as a file', () async {
      final service = ShareInService();
      addTearDown(service.dispose);
      final files = <SharedFile>[];
      final failures = <ShareInFailure>[];
      service.incoming.listen(files.add);
      service.failures.listen(failures.add);

      await deliver({'error': 'too_large', 'name': 'holiday.mov'});
      await deliver({'error': 'unreadable', 'name': 'label.pdf'});
      // An error this build has no name for is still a file that did not
      // open.
      await deliver({'error': 'something_new'});
      await Future<void>.delayed(Duration.zero);

      expect(files, isEmpty);
      expect(failures.map((f) => f.reason), [
        ShareInFailureReason.tooLarge,
        ShareInFailureReason.unreadable,
        ShareInFailureReason.unreadable,
      ]);
      expect(failures[0].name, 'holiday.mov');
      expect(failures[0].message, 'That file is too large to print.');
      expect(failures[1].message, "That file couldn't be opened.");
      expect(failures[2].name, isNull);
    });

    test('the launch share failing is reported, and yields no file', () async {
      messenger.setMockMethodCallHandler(
        _channel,
        (_) async => {'error': 'too_large', 'name': 'scan.pdf'},
      );
      final service = ShareInService();
      addTearDown(service.dispose);
      final next = service.failures.first;

      expect(await service.initialShare(), isNull);
      final failure = await next.timeout(const Duration(seconds: 1));
      expect(failure.reason, ShareInFailureReason.tooLarge);
      expect(failure.name, 'scan.pdf');
    });

    test('with nobody listening it is held for the listener, once', () async {
      final service = ShareInService();
      addTearDown(service.dispose);
      await deliver({'error': 'unreadable'});

      expect(service.takeWaiting(), isNull);
      expect(
        service.takeWaitingFailure()!.reason,
        ShareInFailureReason.unreadable,
      );
      expect(service.takeWaitingFailure(), isNull);
    });

    test('a payload with bytes is a file, whatever else it says', () async {
      final service = ShareInService();
      addTearDown(service.dispose);
      final next = service.incoming.first;
      await deliver({
        'bytes': Uint8List.fromList([1]),
        'error': 'too_large',
      });
      expect((await next.timeout(const Duration(seconds: 1))).bytes, [1]);
      expect(service.takeWaitingFailure(), isNull);
    });
  });
}
