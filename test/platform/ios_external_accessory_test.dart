// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// The iOS half of Bluetooth Classic: an ExternalAccessory byte pipe for
// Apple-certified printers. The Swift is not compiled by any host test, so
// this pins the contract ExternalAccessoryLink (Dart) relies on — the
// channel, its methods and error codes, and the Info.plist key without
// which iOS opens no session at all.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/services/external_accessory_spp_service.dart';

void main() {
  final swift = File('ios/Runner/AppDelegate.swift').readAsStringSync();
  final plist = File('ios/Runner/Info.plist').readAsStringSync();

  test('Info.plist declares exactly the protocol string Dart asks for', () {
    final block = RegExp(
      r'<key>UISupportedExternalAccessoryProtocols</key>\s*<array>(.*?)</array>',
      dotAll: true,
    ).firstMatch(plist);
    expect(block, isNotNull, reason: 'iOS opens no EASession without the key');
    final declared = RegExp(
      r'<string>([^<]+)</string>',
    ).allMatches(block!.group(1)!).map((m) => m.group(1)).toList();
    // One string, and it is the one the service opens. A string added here
    // without a driver behind it is an App Review question with no answer.
    expect(declared, [brotherAccessoryProtocol]);
    expect(brotherAccessoryProtocol, 'com.brother.ptcbp');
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
