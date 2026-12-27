// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// Bluetooth Classic serial connections on Android. The sockets are in
// ClassicSerialHandler.kt.

import 'dart:async';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';

import '../core/log.dart';
import 'byte_link.dart';
import 'classic_link_service.dart';
import 'serial_port_service.dart' show SerialAvailability;

class AndroidClassicLinkService implements ClassicLinkService {
  @visibleForTesting
  static const channel = MethodChannel(
    'ca.pigscanfly.liberatedbread/classic_serial',
  );

  /// The one the app uses: the channel has room for a single listener.
  static final AndroidClassicLinkService shared = AndroidClassicLinkService();

  /// Whether the app may use Bluetooth, asking first when told to.
  final Future<bool> Function({required bool ask}) _allowed;
  final Map<int, _AndroidByteLink> _links = {};

  AndroidClassicLinkService({
    Future<bool> Function({required bool ask})? allowed,
  }) : _allowed = allowed ?? _bluetoothAllowed {
    channel.setMethodCallHandler(_onCall);
  }

  static Future<bool> _bluetoothAllowed({required bool ask}) async {
    const permission = Permission.bluetoothConnect;
    final status = ask ? await permission.request() : await permission.status;
    return status.isGranted;
  }

  Future<void> _onCall(MethodCall call) async {
    final arguments = call.arguments as Map<Object?, Object?>;
    final link = _links[arguments['id']];
    switch (call.method) {
      case 'data':
        link?._input.add(arguments['bytes']! as Uint8List);
      case 'closed':
        link?._dropped();
    }
  }

  @override
  SerialAvailability get availability => const SerialAvailability.supported();

  @override
  Future<List<ClassicDevice>> pairedDevices({bool ask = false}) async {
    if (!await _allowed(ask: ask)) throw const ClassicPermissionException();
    final devices = await channel.invokeListMethod<Map<Object?, Object?>>(
      'paired',
    );
    return [
      for (final device in devices ?? const <Map<Object?, Object?>>[])
        ClassicDevice(
          address: device['address']! as String,
          name: device['name'] as String? ?? '',
          serviceUuids: [
            for (final uuid in device['uuids'] as List<Object?>? ?? const [])
              (uuid! as String).toLowerCase(),
          ],
        ),
    ];
  }

  @override
  Future<ByteLink> connect(
    String address,
    List<ClassicEndpoint> endpoints, {
    required Duration timeout,
  }) async {
    if (!await _allowed(ask: true)) throw const ClassicPermissionException();
    return openFirst(endpoints, timeout, (endpoint, left) async {
      final uuid = endpoint.serviceUuid;
      if (uuid == null) {
        throw const ClassicLinkException(
          'Android can only open this device by a service it does not name.',
        );
      }
      final int id;
      try {
        id = (await channel.invokeMethod<int>('connect', {
          'address': address,
          'uuid': uuid,
          'secure': endpoint.secure,
          'timeoutMs': left.inMilliseconds,
        }))!;
      } on PlatformException catch (e) {
        if (e.code == 'off') {
          throw const ClassicLinkException(
            'Bluetooth is off. Turn it on, then try again.',
          );
        }
        rethrow;
      }
      final link = _AndroidByteLink(id, onClosed: () => _links.remove(id));
      _links[id] = link;
      return link;
    });
  }
}

class _AndroidByteLink implements ByteLink {
  final int _id;
  final void Function() onClosed;
  bool _closed = false;

  /// Reading starts with the first listener, so nothing that arrives early
  /// arrives before there is someone to give it to.
  late final StreamController<Uint8List> _input = StreamController(
    onListen: () => unawaited(
      _call('listen').catchError(
        (Object e) => Log.ble.debug('Classic listen failed', error: e),
      ),
    ),
  );

  _AndroidByteLink(this._id, {required this.onClosed});

  Future<void> _call(String method, [Map<String, Object?> more = const {}]) =>
      AndroidClassicLinkService.channel.invokeMethod<void>(method, {
        'id': _id,
        ...more,
      });

  void _dropped() {
    if (_closed) return;
    _input.addError(
      const ClassicLinkException('The device ended the connection.'),
    );
    unawaited(_input.close());
  }

  @override
  Stream<Uint8List> get input => _input.stream;

  @override
  Future<void> write(
    List<int> bytes, {
    Duration timeout = ByteLink.writeTimeout,
  }) =>
      // The socket's own write waits for as long as the device takes nothing.
      // Closing the link is what ends it.
      _call('write', {'bytes': Uint8List.fromList(bytes)}).timeout(
        timeout,
        onTimeout: () =>
            throw const ClassicLinkException('The device stopped taking data.'),
      );

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    onClosed();
    if (!_input.isClosed) unawaited(_input.close());
    await _call('close');
  }
}
