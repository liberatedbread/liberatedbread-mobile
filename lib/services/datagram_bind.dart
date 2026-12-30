// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:io';

import 'package:flutter/foundation.dart' show visibleForTesting;

import '../core/log.dart';
import '../core/network_overrides.dart';

/// The shape of [bindDatagramSocket] — and of package:multicast_dns's
/// `RawDatagramSocketFactory` — so the scan service can be handed a binder
/// that returns a socket behaving like a refused one, without a network.
/// That case is the one dart:io makes easy to get wrong: `send()` never
/// throws, the SocketException arrives on the stream, and only a fake that
/// puts it there can prove a transport meets it where it lands.
typedef DatagramBinder =
    Future<RawDatagramSocket> Function(
      dynamic host,
      int port, {
      bool reuseAddress,
      bool reusePort,
      int ttl,
    });

/// Bind a UDP datagram socket, tolerating platforms that reject SO_REUSEPORT.
///
/// Desktop Linux and macOS support SO_REUSEPORT and need it so several listeners
/// can share the mDNS 5353 port. Android's bionic libc does not implement it, so
/// `RawDatagramSocket.bind(..., reusePort: true)` THROWS a `SocketException`
/// there ("reusePort not supported on this platform") rather than falling back.
/// package:multicast_dns's `MDnsClient.start()` always asks for
/// `reusePort: true`, so on Android the whole mDNS transport threw and was lost —
/// the SSDP/LIFX/Kasa transports (which never set reusePort) still ran, which is
/// why a scan found some devices but never the mDNS-only ones.
///
/// Every UDP socket the app opens comes from here, which is how demo mode gives
/// it one that goes nowhere (see [NetworkOverrides]).
///
/// The signature matches multicast_dns's `RawDatagramSocketFactory` typedef so
/// this can be passed straight to `MDnsClient(rawDatagramSocketFactory: ...)`.
/// When `reusePort` is requested it is tried first and, if the platform rejects
/// it, the bind is retried once without it — a single MDnsClient owns the port
/// on mobile, so dropping SO_REUSEPORT there costs nothing. `reuseAddress` is
/// supported everywhere and is the option that lets a bind coexist with a
/// well-behaved holder of the port.
///
/// Neither is asked for on port 0, "any free port": Linux takes a shareable
/// socket as leave to hand out one already in use by another shareable socket,
/// and one of the two then gets the other's replies.
Future<RawDatagramSocket> bindDatagramSocket(
  dynamic host,
  int port, {
  bool reuseAddress = true,
  bool reusePort = false,
  int ttl = 1,
}) {
  if (NetworkOverrides.global case final network?) {
    return Future.value(network.datagramSocket());
  }
  Future<RawDatagramSocket> bind({required bool reusePort}) =>
      RawDatagramSocket.bind(
        host,
        port,
        reuseAddress: reuseAddress && port != 0,
        reusePort: reusePort,
        ttl: ttl,
      );
  if (!reusePort || port == 0) return bind(reusePort: false);
  if (!reusePortSupported()) {
    _noteReusePortUnsupported();
    return bind(reusePort: false);
  }
  return withReusePortFallback(bind);
}

/// Whether this platform's dart:io honours SO_REUSEPORT. A test replaces it.
///
/// Not Android, whose engine binds without it and prints "Dart Socket ERROR:
/// ... `reusePort` not supported" for every socket that asked, about eight a
/// scan. Not asking there gives the same sockets and one line a session.
@visibleForTesting
bool Function() reusePortSupported = _platformSupportsReusePort;

bool _platformSupportsReusePort() => !Platform.isAndroid;

bool _reusePortNoted = false;

void _noteReusePortUnsupported() {
  if (_reusePortNoted) return;
  _reusePortNoted = true;
  Log.net.info(
    'SO_REUSEPORT is not supported on this platform; UDP listeners bind '
    'with SO_REUSEADDR only (noted once per session)',
  );
}

/// Restore [reusePortSupported] and forget that the once-a-session note was
/// logged. Call from `tearDown`.
@visibleForTesting
void debugResetReusePort() {
  reusePortSupported = _platformSupportsReusePort;
  _reusePortNoted = false;
}

/// Run [bind] with SO_REUSEPORT enabled; on the `SocketException` a platform
/// without SO_REUSEPORT support throws (Android), run it again with the option
/// disabled and return that instead.
///
/// Kept separate from [bindDatagramSocket] so the fallback decision is testable
/// without a real socket: [bind] is any function of `reusePort`. Only a
/// `SocketException` triggers the retry — any other error (and a second failure
/// of the retry itself) propagates unchanged, so a genuinely unavailable port
/// still surfaces its error instead of being masked.
Future<T> withReusePortFallback<T>(
  Future<T> Function({required bool reusePort}) bind,
) async {
  try {
    return await bind(reusePort: true);
  } on SocketException {
    return await bind(reusePort: false);
  }
}
