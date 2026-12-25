// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// Bluetooth Classic serial connections that stay open.

import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart' show Guid;

import '../core/error_text.dart';
import '../core/log.dart';
import 'android_classic_link_service.dart';
import 'byte_link.dart';
import 'direct_att/bluez_view.dart';
import 'linux_spp_transport.dart';
import 'serial_port_service.dart' show SerialAvailability;

/// The Serial Port Profile, which every generic serial module offers.
const sppServiceUuid = '00001101-0000-1000-8000-00805f9b34fb';

/// A device the system is paired with.
@immutable
class ClassicDevice {
  final String address;
  final String name;

  /// In full, lowercase. Empty when the system has not asked the device.
  final List<String> serviceUuids;

  const ClassicDevice({
    required this.address,
    required this.name,
    this.serviceUuids = const [],
  });

  bool get offersSerial => serviceUuids.contains(sppServiceUuid);
}

/// A service a stream can be opened on.
@immutable
class ClassicEndpoint {
  final String? serviceUuid;
  final int? channel;

  /// Whether the link is authenticated, which on first contact means pairing.
  final bool secure;

  const ClassicEndpoint({this.serviceUuid, this.channel, this.secure = false});
}

class ClassicLinkException implements UserFacingException {
  @override
  final String message;

  const ClassicLinkException(this.message);

  @override
  String toString() => message;
}

/// The app may not use Bluetooth until the user says so.
class ClassicPermissionException extends ClassicLinkException {
  const ClassicPermissionException()
    : super('Allow Bluetooth ("Nearby devices") to see paired devices.');
}

/// Lists paired devices and opens streams to them.
abstract interface class ClassicLinkService {
  SerialAvailability get availability;

  /// Throws [ClassicPermissionException] when the user has not allowed it and
  /// [ask] is false; with [ask], the system asks them.
  Future<List<ClassicDevice>> pairedDevices({bool ask = false});

  /// Open the first of [endpoints] that answers.
  Future<ByteLink> connect(
    String address,
    List<ClassicEndpoint> endpoints, {
    required Duration timeout,
  });

  factory ClassicLinkService.system() {
    if (Platform.isAndroid) return AndroidClassicLinkService.shared;
    if (Platform.isLinux) return LinuxClassicLinkService();
    return ClassicLinkService.unavailable(
      Platform.isIOS
          ? 'This uses a Bluetooth Classic serial connection, which iOS only '
                'gives apps for Apple-certified accessories. It works from '
                'Android and Linux.'
          : 'This uses a Bluetooth Classic serial connection, which the app '
                'can only open on Android and Linux.',
    );
  }

  const factory ClassicLinkService.unavailable(String why) =
      _UnavailableClassicLinkService;
}

class _UnavailableClassicLinkService implements ClassicLinkService {
  final String why;

  const _UnavailableClassicLinkService(this.why);

  @override
  SerialAvailability get availability => SerialAvailability.unsupported(why);

  @override
  Future<List<ClassicDevice>> pairedDevices({bool ask = false}) async =>
      const [];

  @override
  Future<ByteLink> connect(
    String address,
    List<ClassicEndpoint> endpoints, {
    required Duration timeout,
  }) async => throw ClassicLinkException(why);
}

/// Try each of [endpoints] in turn within [timeout], whichever way [open]
/// opens one. Throws the last failure.
Future<ByteLink> openFirst(
  List<ClassicEndpoint> endpoints,
  Duration timeout,
  Future<ByteLink> Function(ClassicEndpoint endpoint, Duration left) open,
) async {
  final clock = Stopwatch()..start();
  Object? failure;
  for (final endpoint in endpoints) {
    final left = timeout - clock.elapsed;
    if (left <= Duration.zero) break;
    try {
      return await open(endpoint, left);
    } on Object catch (e) {
      Log.ble.info('Classic: ${endpoint.serviceUuid} did not open', error: e);
      failure = e;
    }
  }
  if (failure is ClassicLinkException) throw failure;
  throw const ClassicLinkException(
    'Could not connect. Check that the device is on, nearby and not connected '
    'to another phone, then try again.',
  );
}

/// Linux: BlueZ knows the paired devices, the kernel has the sockets.
class LinuxClassicLinkService implements ClassicLinkService {
  final BluezView _view;

  LinuxClassicLinkService({BluezView? view}) : _view = view ?? BluezView();

  @override
  SerialAvailability get availability => const SerialAvailability.supported();

  @override
  Future<List<ClassicDevice>> pairedDevices({bool ask = false}) async => [
    for (final device in await _view.paired())
      ClassicDevice(
        address: device.address,
        name: device.name,
        serviceUuids: [
          for (final uuid in device.uuids)
            Guid.fromBytes(uuid.value).str128.toLowerCase(),
        ],
      ),
  ];

  @override
  Future<ByteLink> connect(
    String address,
    List<ClassicEndpoint> endpoints, {
    required Duration timeout,
  }) => openFirst(endpoints, timeout, (endpoint, left) async {
    final clock = Stopwatch()..start();
    var channel = endpoint.channel;
    final uuid = endpoint.serviceUuid;
    if (uuid != null) {
      try {
        // The device's own record over the spec's number, which firmware can
        // change.
        channel = await linuxRfcommChannel(address, uuid, left) ?? channel;
      } on Object catch (e) {
        if (channel == null) rethrow;
        Log.ble.debug('no SDP answer; using channel $channel', error: e);
      }
    }
    if (channel == null) {
      throw const ClassicLinkException(
        'The device answered, but does not offer the serial service this '
        'needs.',
      );
    }
    final rest = left - clock.elapsed;
    return openLinuxRfcomm(
      address,
      channel,
      secure: endpoint.secure,
      timeout: rest > Duration.zero ? rest : const Duration(seconds: 1),
    );
  });
}
