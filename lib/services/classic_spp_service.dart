// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:bluez/bluez.dart';

import '../core/error_text.dart';
import '../core/log.dart';
import 'classic_link_service.dart';
import 'direct_att/bluez_view.dart';
import 'external_accessory_spp_service.dart';
import 'link_classic_spp_service.dart';

abstract interface class ClassicSppService {
  Future<void> pair(String address);

  Future<Uint8List> request(
    String address,
    List<int> payload, {
    Duration timeout,
  });

  /// Write a whole job to the printer's SPP socket and return the status
  /// frames it pushed back, ending with the first whose byte at
  /// [stopOffset] is one of [stopValues].
  Future<List<Uint8List>> sendJob(
    String address,
    List<int> job, {
    required int stopOffset,
    required Set<int> stopValues,
    Duration settle,
    Duration timeout,
  });

  /// The platform's own, over [links] where it has RFCOMM sockets.
  factory ClassicSppService.system(ClassicLinkService links) {
    // iOS has no RFCOMM socket; what it has is ExternalAccessory, for the
    // printers that are Apple-certified. See ExternalAccessorySppService.
    // That needs their protocol declared in Info.plist, which it is not
    // until Brother issues a PPID: until then an iPhone is told why.
    if (Platform.isIOS) return ClassicSppService.ios();
    if (Platform.isAndroid) {
      return LinkClassicSppService(links);
    }
    if (!Platform.isLinux) {
      return const ClassicSppService.unavailable(
        'This printer uses Bluetooth Classic SPP, which this platform cannot '
        'open from the app. Pair it in system settings or use its network '
        'connection instead.',
      );
    }
    final view = BluezView();
    final pairing = BluezPairing((address) async {
      final device = await view.device(address);
      return device == null ? null : _BluezDevice(device);
    });
    return LinkClassicSppService(links, pair: pairing.pair);
  }

  /// An iPhone's or iPad's: the certified-accessory pipe when Info.plist
  /// declares Brother's protocol ([declared], which follows
  /// [brotherAccessoryDeclared]), and otherwise one that answers with
  /// [brotherClassicNotOnIos].
  factory ClassicSppService.ios({bool declared = brotherAccessoryDeclared}) =>
      declared
      ? ExternalAccessorySppService()
      : const ClassicSppService.unavailable(brotherClassicNotOnIos);

  /// Answers everything it is asked with [why] it cannot.
  const factory ClassicSppService.unavailable(String why) =
      _UnavailableClassicSppService;
}

/// Why [service] can do nothing, when it is one made by
/// [ClassicSppService.unavailable]; null for one that works.
String? classicSppUnavailableReason(ClassicSppService service) =>
    service is _UnavailableClassicSppService ? service.why : null;

class ClassicSppException implements UserFacingException {
  @override
  final String message;

  const ClassicSppException(this.message);

  @override
  String toString() => message;
}

class _UnavailableClassicSppService implements ClassicSppService {
  final String why;

  const _UnavailableClassicSppService(this.why);

  @override
  Future<void> pair(String address) async => throw ClassicSppException(why);

  @override
  Future<Uint8List> request(
    String address,
    List<int> payload, {
    Duration timeout = const Duration(seconds: 12),
  }) async => throw ClassicSppException(why);

  @override
  Future<List<Uint8List>> sendJob(
    String address,
    List<int> job, {
    required int stopOffset,
    required Set<int> stopValues,
    Duration settle = Duration.zero,
    Duration timeout = const Duration(seconds: 60),
  }) async => throw ClassicSppException(why);
}

abstract interface class ClassicBluetoothAdapter {
  bool get pairable;
  Future<void> setPairable(bool value);
}

abstract interface class ClassicBluetoothDevice {
  bool get paired;
  ClassicBluetoothAdapter get adapter;
  Future<void> pair();
  Future<void> cancelPairing();
}

typedef ClassicDeviceLoader =
    Future<ClassicBluetoothDevice?> Function(String address);

class _BluezAdapter implements ClassicBluetoothAdapter {
  final BlueZAdapter inner;

  const _BluezAdapter(this.inner);

  @override
  bool get pairable => inner.pairable;

  @override
  Future<void> setPairable(bool value) => inner.setPairable(value);
}

class _BluezDevice implements ClassicBluetoothDevice {
  final BlueZDevice inner;

  const _BluezDevice(this.inner);

  @override
  bool get paired => inner.paired;

  @override
  ClassicBluetoothAdapter get adapter => _BluezAdapter(inner.adapter);

  @override
  Future<void> pair() => inner.pair();

  @override
  Future<void> cancelPairing() => inner.cancelPairing();
}

/// Pairs a printer through BlueZ. A plain secure connection would pair it
/// too, but only while the adapter happens to be pairable.
class BluezPairing {
  final ClassicDeviceLoader _loadDevice;
  final Duration pairingTimeout;

  BluezPairing(
    this._loadDevice, {
    this.pairingTimeout = const Duration(seconds: 90),
  });

  Future<void> pair(String address) async {
    final device = await _device(address);
    if (device.paired) return;
    final adapter = device.adapter;
    final wasPairable = adapter.pairable;
    try {
      if (!wasPairable) await adapter.setPairable(true);
      await device.pair().timeout(pairingTimeout);
    } on TimeoutException {
      await device.cancelPairing().catchError((Object _) {});
      Log.ble.warning('Classic pairing timed out for $address');
      throw const ClassicSppException(
        'Pairing timed out. Press the printer’s Bluetooth button and try '
        'again.',
      );
    } on Object catch (e) {
      Log.ble.warning('Classic pairing failed for $address', error: e);
      throw const ClassicSppException(
        'The system could not pair with the printer. Press its Bluetooth '
        'button, watch for a pairing request, and try again.',
      );
    } finally {
      if (!wasPairable) {
        await adapter.setPairable(false).catchError((Object e) {
          Log.ble.warning(
            'could not restore the adapter pairable flag',
            error: e,
          );
        });
      }
    }
    final confirmed = await _device(address);
    if (!confirmed.paired) {
      throw const ClassicSppException(
        'The system did not save a Bluetooth bond for the printer. Try '
        'pairing again.',
      );
    }
  }

  Future<ClassicBluetoothDevice> _device(String address) async {
    final device = await _loadDevice(address);
    if (device == null) {
      throw const ClassicSppException(
        'The printer is no longer visible to Bluetooth. Turn its Bluetooth '
        'on and scan again.',
      );
    }
    return device;
  }
}
