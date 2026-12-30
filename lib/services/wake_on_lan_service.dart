// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/device_category.dart';
import '../core/hex.dart';
import 'datagram_bind.dart';

/// Whether a wake signal is a way to turn this device on: a TV whose spec says
/// so. Most TVs stop listening for anything else once they are off.
bool wakesOverLan({required String? category, required String? specYaml}) =>
    DeviceCategory.parse(category) == DeviceCategory.tv &&
    specYaml != null &&
    _wakeWords.hasMatch(specYaml);

final _wakeWords = RegExp('wake[- ]on[- ]lan', caseSensitive: false);

/// The twelve hex digits of a MAC address, however it was typed, or null when
/// [raw] is not one.
String? parseWakeMac(String raw) {
  final hex = normalizeMacHex(raw.replaceAll(RegExp(r'[\s.]'), ''));
  return hex != null && hex.length == 12 && hex != '000000000000' ? hex : null;
}

/// The Wake-on-LAN packet for [mac]: six FF bytes, then the address sixteen
/// times.
Uint8List wakePacket(String mac) {
  final hex = parseWakeMac(mac);
  if (hex == null) throw FormatException('not a MAC address', mac);
  final address = tryParseHex(hex)!;
  return Uint8List.fromList([
    ...List.filled(6, 0xFF),
    for (var i = 0; i < 16; i++) ...address,
  ]);
}

/// Asks a sleeping device to turn on. Nothing answers a wake signal, so all
/// that is known afterwards is that it was sent.
class WakeOnLanClient {
  static const port = 9;
  static const _rounds = 3;

  final Future<RawDatagramSocket> Function() _open;

  WakeOnLanClient({Future<RawDatagramSocket> Function()? bind})
    : _open = bind ?? (() => bindDatagramSocket(InternetAddress.anyIPv4, 0));

  /// Send the packet for [mac] to everyone on the network and to [lastHost],
  /// where the device was last seen. Throws what the system says when none of
  /// it could be sent.
  Future<void> wake(String mac, {required String lastHost}) async {
    final packet = wakePacket(mac);
    final host = InternetAddress.tryParse(lastHost);
    // Some routers and phones drop the all-ones broadcast. A home network is
    // nearly always a /24, and a wrong guess only goes unheard.
    final targets = [
      InternetAddress('255.255.255.255'),
      if (host != null && host.type == InternetAddressType.IPv4) ...[
        InternetAddress('${host.address.replaceFirst(RegExp(r'\d+$'), '')}255'),
        host,
      ],
    ];
    Object? refused;
    var sent = false;
    // A socket each: a refused send closes the socket it was made on, and one
    // refused address must not cost the others.
    for (final target in targets) {
      final socket = await _open();
      Object? error;
      final subscription = socket.listen(
        (_) {},
        onError: (Object e) => error ??= e,
      );
      try {
        socket.broadcastEnabled = true;
        for (var i = 0; i < _rounds && error == null; i++) {
          socket.send(packet, target, port);
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
      } finally {
        await subscription.cancel();
        socket.close();
      }
      error == null ? sent = true : refused ??= error;
    }
    if (!sent && refused != null) throw refused;
  }
}

final wakeOnLanClientProvider = Provider<WakeOnLanClient>(
  (ref) => WakeOnLanClient(),
);
