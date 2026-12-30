// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// The iOS half of Bluetooth Classic: an ExternalAccessory byte pipe for
// Apple-certified printers. The Swift is not compiled by any host test, so
// this pins the contract ExternalAccessoryLink (Dart) relies on — the
// channel, its methods and error codes — and the Info.plist key without
// which iOS opens no session at all.
//
// That key is deliberately absent for now: declaring Brother's protocol
// needs a Brother-issued PPID in the App Review notes, and there is none
// yet. The first group pins the absent state as a whole (no key, a comment
// that says why and how to restore it, a Dart flag that agrees, a handler
// that is not started). When the PPID arrives, turn that group round with
// the plist; the rest of the file already describes the handler that comes
// back.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/services/classic_spp_service.dart';
import 'package:liberated_bread_mobile/services/external_accessory_spp_service.dart';

void main() {
  // ExternalAccessoryLink sets a channel handler when it is made.
  TestWidgetsFlutterBinding.ensureInitialized();
  final swift = File('ios/Runner/AppDelegate.swift').readAsStringSync();
  final plist = File('ios/Runner/Info.plist').readAsStringSync();

  group('Brother\'s accessory protocol is not declared without a PPID', () {
    // The comment that stands in for the key quotes it, so look at the
    // plist with its comments taken out.
    final comments = RegExp(r'<!--.*?-->', dotAll: true);
    final live = plist.replaceAll(comments, '');
    final explanation = comments
        .allMatches(plist)
        .map((m) => m.group(0)!.replaceAll(RegExp(r'\s+'), ' '))
        .where((c) => c.contains('UISupportedExternalAccessoryProtocols'))
        .toList();

    test('Info.plist has no UISupportedExternalAccessoryProtocols key', () {
      expect(
        live,
        isNot(contains('UISupportedExternalAccessoryProtocols')),
        reason:
            'App Review holds an app that declares an MFi protocol until '
            'its notes carry the accessory maker\'s PPID. Put the key back '
            'only with the PPID in hand, and flip brotherAccessoryDeclared '
            'and this group in the same commit.',
      );
      expect(live, isNot(contains(brotherAccessoryProtocol)));
      expect(brotherAccessoryProtocol, 'com.brother.ptcbp');
    });

    test('a comment in its place says why, and how to bring it back', () {
      expect(explanation, hasLength(1));
      final comment = explanation.single;
      expect(comment, contains('NOT declared'));
      expect(comment, contains('We do not have a PPID yet'));
      // The steps: apply to Brother, the review notes, the key itself with
      // the one string the service opens, and the Dart flag and this test.
      expect(comment, contains('Brother\'s MFi approval portal'));
      expect(comment, contains('ca.pigscanfly.liberatedbread'));
      expect(comment, contains('App Review Information, Notes'));
      expect(
        comment,
        contains(
          '<key>UISupportedExternalAccessoryProtocols</key> <array> '
          '<string>$brotherAccessoryProtocol</string> </array>',
        ),
      );
      expect(comment, contains('brotherAccessoryDeclared'));
      expect(
        comment,
        contains('test/platform/ios_external_accessory_test.dart'),
      );
    });

    test('Dart agrees: an iPhone is told, and is not handed the pipe', () {
      expect(brotherAccessoryDeclared, isFalse);
      final service = ClassicSppService.ios();
      expect(service, isNot(isA<ExternalAccessorySppService>()));
      expect(classicSppUnavailableReason(service), brotherClassicNotOnIos);
      // The words are for an iPhone's screen: no other platform in them
      // (Guideline 2.3.10), and what is missing named plainly.
      expect(brotherClassicNotOnIos, contains('not available on iPhone'));
      expect(
        brotherClassicNotOnIos,
        isNot(matches(RegExp('Android|Linux|Windows|macOS'))),
      );
      // And the pipe is still what comes back with the key.
      expect(
        ClassicSppService.ios(declared: true),
        isA<ExternalAccessorySppService>(),
      );
    });

    test('the handler is not started when no protocol is declared', () {
      expect(
        swift.replaceAll(RegExp(r'\s+'), ' '),
        contains(
          'if !ExternalAccessoryHandler.declaredProtocols.isEmpty, '
          'let registrar = engineBridge.pluginRegistry.registrar( '
          'forPlugin: "ExternalAccessoryHandler")',
        ),
      );
    });
  });

  test('the handler is registered and held for the app\'s lifetime', () {
    expect(swift, contains('import ExternalAccessory'));
    expect(
      swift,
      contains('private var externalAccessory: ExternalAccessoryHandler?'),
    );
    expect(
      swift,
      contains(
        'externalAccessory = ExternalAccessoryHandler(messenger: registrar.messenger())',
      ),
    );
  });

  test('the channel and its methods are the ones Dart calls', () {
    expect(swift, contains('name: "${ExternalAccessoryLink.channelName}"'));
    for (final method in [
      'accessories',
      'showPicker',
      'open',
      'write',
      'close',
    ]) {
      expect(swift, contains('case "$method":'), reason: method);
    }
    // And the two it calls back with.
    expect(swift, contains('channel.invokeMethod(\n          "data"'));
    expect(swift, contains('channel.invokeMethod("closed", arguments: nil)'));
  });

  test('every error code Dart maps to words is one the Swift sends', () {
    for (final code in [
      'picker_cancelled',
      'picker_not_found',
      'picker_failed',
      'not_connected',
      'open_failed',
      'not_open',
    ]) {
      expect(swift, contains('code: "$code"'), reason: code);
    }
  });

  test('only accessories speaking a declared protocol are offered', () {
    // connectedAccessories lists every MFi accessory on the phone; one whose
    // protocol is not in Info.plist cannot be opened and must not be shown.
    expect(swift, contains('"UISupportedExternalAccessoryProtocols"'));
    expect(
      swift,
      contains('accessory.protocolStrings.contains { declared.contains(\$0) }'),
    );
    expect(
      swift,
      contains('EASession(accessory: accessory, forProtocol: proto)'),
    );
  });

  test('a session that ends on its own tells Dart, and a requested close '
      'does not', () {
    expect(swift, contains('case .endEncountered, .errorOccurred:'));
    expect(swift, contains('name: .EAAccessoryDidDisconnect'));
    expect('closeSession(notify: true)'.allMatches(swift), hasLength(2));
    // open() replacing a session, and Dart's close.
    expect('closeSession(notify: false)'.allMatches(swift), hasLength(2));
  });

  test('writes are queued and drained as the stream takes them', () {
    expect(swift, contains('outbox.append(bytes.data)'));
    expect(swift, contains('case .hasSpaceAvailable:\n      drain()'));
    expect(swift, contains('outbox.removeFirst(written)'));
  });
}
