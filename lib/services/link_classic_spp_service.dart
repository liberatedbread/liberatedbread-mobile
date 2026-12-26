// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';
import 'dart:typed_data';

import '../core/log.dart';
import 'byte_link.dart';
import 'classic_link_service.dart';
import 'classic_spp_service.dart';

/// Classic printers over a [ClassicLinkService], a connection an exchange.
class LinkClassicSppService implements ClassicSppService {
  /// Brother's status frame, the one reply either request waits for.
  static const _statusLength = 32;
  static const _pairingTimeout = Duration(seconds: 90);
  static const _secure = ClassicEndpoint(
    serviceUuid: sppServiceUuid,
    secure: true,
  );

  /// Brother opens some models without asking for authentication and some
  /// with. A paired printer that wants it asks for it itself, so not asking
  /// comes first.
  static const _endpoints = [
    ClassicEndpoint(serviceUuid: sppServiceUuid),
    _secure,
  ];

  final ClassicLinkService _links;
  final Future<void> Function(String address)? _pair;

  /// [pair] is the platform's own way to pair. Without one, opening a secure
  /// link is what makes the system do it.
  const LinkClassicSppService(this._links, {this._pair});

  @override
  Future<void> pair(String address) async {
    if (_pair case final pair?) return pair(address);
    final paired = await _guard(
      address,
      'The system could not list its paired devices. Try again.',
      () => _links.pairedDevices(ask: true),
    );
    final wanted = address.toUpperCase();
    if (paired.any((d) => d.address.toUpperCase() == wanted)) return;
    await _guard(
      address,
      'The system could not pair with the printer. Press its Bluetooth '
      'button, watch for a pairing request, and try again.',
      () async {
        final link = await _links.connect(address, const [
          _secure,
        ], timeout: _pairingTimeout);
        await link.close();
      },
    );
  }

  @override
  Future<Uint8List> request(
    String address,
    List<int> payload, {
    Duration timeout = const Duration(seconds: 12),
  }) => _guard(
    address,
    'The printer is paired, but its SPP status request failed. Turn '
    'Bluetooth off and on at the printer, then try again.',
    () async {
      final frames = await _exchange(
        address,
        payload,
        timeout: timeout,
        settle: Duration.zero,
        last: (_) => true,
      );
      final status = frames.last;
      if (status[0] != 0x80 || status[1] != 0x20 || status[2] != 0x42) {
        throw StateError('the reply was not a Brother status frame');
      }
      return status;
    },
  );

  @override
  Future<List<Uint8List>> sendJob(
    String address,
    List<int> job, {
    required int stopOffset,
    required Set<int> stopValues,
    Duration settle = Duration.zero,
    Duration timeout = const Duration(seconds: 60),
  }) => _guard(
    address,
    'Could not send the label to the printer. Turn Bluetooth off and on at '
    'the printer, then try again.',
    () => _exchange(
      address,
      job,
      timeout: timeout,
      settle: settle,
      last: (frame) => stopValues.contains(frame[stopOffset]),
    ),
    onTimeout:
        'The printer took the label but never said it had finished. Check '
        'the tape and the printer, then try again.',
  );

  Future<List<Uint8List>> _exchange(
    String address,
    List<int> payload, {
    required Duration timeout,
    required Duration settle,
    required bool Function(Uint8List frame) last,
  }) async {
    final clock = Stopwatch()..start();
    final link = await _links.connect(address, _endpoints, timeout: timeout);
    try {
      if (settle > Duration.zero) await Future<void>.delayed(settle);
      final frames = _frames(link, last);
      // Listening before writing, and not left unhandled if the write fails.
      frames.ignore();
      Duration left() {
        final left = timeout - clock.elapsed;
        return left > Duration.zero ? left : Duration.zero;
      }

      // A printer can hold a long label's data back while it prints.
      await link.write(payload, timeout: left());
      return await frames.timeout(left());
    } finally {
      await link.close();
    }
  }

  Future<List<Uint8List>> _frames(
    ByteLink link,
    bool Function(Uint8List frame) last,
  ) async {
    final frames = <Uint8List>[];
    final pending = <int>[];
    await for (final bytes in link.input) {
      pending.addAll(bytes);
      while (pending.length >= _statusLength) {
        final frame = Uint8List.fromList(pending.sublist(0, _statusLength));
        pending.removeRange(0, _statusLength);
        frames.add(frame);
        if (last(frame)) return frames;
      }
    }
    throw const ClassicSppException('The printer ended the connection.');
  }

  Future<T> _guard<T>(
    String address,
    String failure,
    Future<T> Function() run, {
    String? onTimeout,
  }) async {
    try {
      return await run();
    } on ClassicSppException {
      rethrow;
    } on ClassicLinkException catch (e) {
      throw ClassicSppException(e.message);
    } on TimeoutException {
      Log.ble.warning('SPP exchange with $address timed out');
      throw ClassicSppException(onTimeout ?? failure);
    } on Object catch (e) {
      Log.ble.warning('SPP exchange with $address failed', error: e);
      throw ClassicSppException(failure);
    }
  }
}
