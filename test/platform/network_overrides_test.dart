// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// Demo mode promises that nothing it does leaves the machine. dart:io can keep
// that promise for TCP and HTTP (IOOverrides, HttpOverrides), whoever opens
// the connection. For what it cannot, the promise is only as good as the app
// opening every one of them in the one place that asks NetworkOverrides first,
// and a new one written anywhere else would work perfectly well, in every
// test, until a demo talked to somebody's real network.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'platform_config_reader.dart';

void main() {
  /// Where each of the things dart:io cannot stand in for may be opened.
  final only = {
    RegExp(r'\bRawDatagramSocket\s*\.\s*bind\b'):
        'lib/services/datagram_bind.dart',
    RegExp(r'\b(Raw)?Secure(Server)?Socket\s*\.\s*(connect|startConnect)\b'):
        'lib/core/network_overrides.dart',
    RegExp(r'\bInternetAddress\s*\.\s*lookup\b'):
        'lib/core/network_overrides.dart',
    RegExp(r'\bRaw(Server)?Socket\s*\.\s*(connect|startConnect|bind)\b'): null,
    RegExp(r'\bVideoPlayerController\s*\.\s*network'):
        'lib/services/camera_video_player.dart',
  };

  final sources = {
    for (final file
        in Directory('${repoRoot.path}/lib')
            .listSync(recursive: true)
            .whereType<File>()
            .where((f) => f.path.endsWith('.dart')))
      file.path.substring(repoRoot.path.length + 1).replaceAll('\\', '/'):
          stripDartCommentsAndStringContents(file.readAsStringSync()),
  };

  test('every way onto the network that dart:io cannot replace has one door', () {
    expect(sources.length, greaterThan(300), reason: 'lib/ was not read');
    for (final MapEntry(key: opens, value: door) in only.entries) {
      final openers = [
        for (final MapEntry(key: path, value: source) in sources.entries)
          if (opens.hasMatch(source)) path,
      ];
      expect(
        openers,
        door == null ? isEmpty : [door],
        reason:
            '${opens.pattern} opened somewhere demo mode does not know about. '
            'Use bindDatagramSocket, connectSecureSocket or lookUpHost, or add '
            'the check to a door of its own.',
      );
    }
  });

  test('and each door asks before it opens', () {
    for (final door in only.values.nonNulls.toSet()) {
      expect(
        sources[door],
        contains(RegExp(r'\bNetworkOverrides\s*\.\s*global\b')),
        reason: '$door opens connections without asking',
      );
    }
  });
}
