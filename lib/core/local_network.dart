// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// Telling "iOS would not let this app onto the local network" apart from
// every other way a LAN device can fail to answer — one place, so every
// transport says the same thing about it and every screen can offer the
// same way out.

import 'dart:io';

import 'package:flutter/foundation.dart' show visibleForTesting;

import 'error_text.dart';
import 'ha_url.dart' show isPrivateIpv4;

/// What a person is told when the Local Network gate stopped a request.
///
/// Covers both states errno 65 stands for: the switch is off, or the
/// first-use prompt is still on screen and has not been answered. One
/// sentence for every transport — Home Assistant, hubs, Kasa, WebSocket,
/// MQTT and plain HTTP all reach the same switch.
const String localNetworkDeniedMessage =
    'Liberated Bread is not allowed to reach devices on your network. '
    'If you were just asked to allow it, tap Allow and try again. '
    'Otherwise turn on Local Network for Liberated Bread in Settings.';

/// A failure that was the Local Network gate, whatever transport raised it.
///
/// Each transport keeps its own exception family (callers catch those to
/// decide retries and fallbacks), so this is a marker those families'
/// denial subtypes carry. A screen holding the caught object asks
/// `error is LocalNetworkDenial` to know an "Open Settings" action is the
/// useful one; a screen that only kept the text asks
/// [isLocalNetworkDeniedText].
abstract interface class LocalNetworkDenial implements UserFacingException {}

/// The plain form of [LocalNetworkDenial], for a caller with no exception
/// family of its own to put it in.
class LocalNetworkDeniedError implements LocalNetworkDenial {
  const LocalNetworkDeniedError();

  @override
  String get message => localNetworkDeniedMessage;

  @override
  String toString() => message;
}

/// Whether [error] is the "Local Network access is off, or the first-use
/// prompt is still up" condition, as opposed to any other socket failure.
///
/// On Darwin a denied or still-pending Local Network permission makes a
/// `sendto()` or `connect()` fail with EHOSTUNREACH — errno 65 — which
/// dart:io surfaces as a [SocketException] (for a datagram, on the socket's
/// stream, closing it). errno 65 means different things on other platforms
/// (ENOPKG on Linux), and no other platform has this permission gate, so this
/// is only ever true on iOS/macOS. A no-network condition on Apple is
/// ENETUNREACH (errno 51) instead, which is deliberately NOT matched here so
/// airplane mode reads as "no network", not "permission denied".
///
/// Pure, so the errno mapping is testable without a socket or a platform.
bool isLocalNetworkDenied(Object error, {required bool isApplePlatform}) =>
    isApplePlatform &&
    error is SocketException &&
    error.osError?.errorCode == 65;

/// Overrides "is this an Apple platform" for [localNetworkDeniedText] when a
/// call does not pass it — so a test on a Linux CI host can drive a
/// transport's own denial path (and one on a Mac can prove the ordinary
/// wording survives). Null in the app.
@visibleForTesting
bool? debugLocalNetworkGatePlatform;

/// [localNetworkDeniedMessage] when [error] is — or wraps — the Local
/// Network gate, else null.
///
/// The one mapper every LAN transport runs its connect failure through
/// before writing "could not reach …" around it. It sees through the
/// wrappers a socket failure arrives in:
///
/// - `package:http`'s client exception for a failed connect, which
///   implements [SocketException] and keeps the OS error;
/// - anything else that only quotes the socket failure in its own
///   description (`… errno = 65 …`), matched on that text as a last resort.
///
/// [host] is where the request was going, when the caller knows. The gate
/// only applies to the local network, and errno 65 to a public address is
/// a real "no route to host" — a Home Assistant behind a public name must
/// not be told to change a setting that has nothing to do with it. A name
/// (`homeassistant.local`, a router's `.lan`) cannot be judged without
/// resolving it, so only a public IPv4 LITERAL — here or on the socket
/// error itself — rules the gate out.
///
/// [isApplePlatform] defaults to the running platform; tests pass it, or
/// set [debugLocalNetworkGatePlatform] to reach a call made inside a
/// transport.
String? localNetworkDeniedText(
  Object error, {
  String? host,
  bool? isApplePlatform,
}) {
  final apple =
      isApplePlatform ??
      debugLocalNetworkGatePlatform ??
      (Platform.isIOS || Platform.isMacOS);
  if (!apple) return null;
  final bool denied;
  String? peer = host;
  if (error is SocketException) {
    denied = error.osError?.errorCode == 65;
    peer = error.address?.address ?? host;
  } else {
    denied = _quotesErrno65.hasMatch('$error');
  }
  if (!denied) return null;
  if (peer != null && _isPublicIpv4Literal(peer)) return null;
  return localNetworkDeniedMessage;
}

/// [localNetworkDeniedText] as a throwable, for a transport with no
/// exception family of its own to subtype.
LocalNetworkDeniedError? localNetworkDenialOf(
  Object error, {
  String? host,
  bool? isApplePlatform,
}) =>
    localNetworkDeniedText(
          error,
          host: host,
          isApplePlatform: isApplePlatform,
        ) ==
        null
    ? null
    : const LocalNetworkDeniedError();

/// Whether [text] — an error line a screen kept as a string — is the Local
/// Network denial, so the screen can put "Open Settings" beside it.
bool isLocalNetworkDeniedText(String? text) =>
    text != null && text.contains(localNetworkDeniedMessage);

final RegExp _quotesErrno65 = RegExp(r'errno\s*=\s*65\b');

bool _isPublicIpv4Literal(String host) {
  final address = InternetAddress.tryParse(host);
  if (address == null || address.type != InternetAddressType.IPv4) {
    return false;
  }
  if (isPrivateIpv4(host)) return false;
  final first = address.rawAddress[0];
  // Multicast and broadcast are the local network too (discovery sends).
  if (first >= 224) return false;
  // Carrier-grade NAT space, which is also where a tailnet lives: not the
  // local network, but not the public internet either — leave it to the
  // gate's own verdict rather than rule it out.
  if (first == 100 && (address.rawAddress[1] & 0xc0) == 64) return false;
  return true;
}
