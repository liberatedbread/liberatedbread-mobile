// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// The ways a LAN device can fail to answer: iOS would not let this app onto the
// local network, or nothing was there. One place, so every transport says the
// same thing about each and every screen can offer the same way out.

import 'dart:io';

import 'package:flutter/foundation.dart' show visibleForTesting;

import 'error_text.dart';
import 'ha_url.dart' show isPrivateIpv4;
import 'log.dart';

/// What a person is told when it may be the Local Network gate that stopped a
/// request.
///
/// Errno 65 is what a closed gate gives: the switch is off, or the first-use
/// prompt is still on screen and has not been answered. It is also what Darwin
/// gives for a device that is off, once nobody has answered for its address.
/// The app sees no difference, so this names both. One sentence for every
/// transport — Home Assistant, hubs, Kasa, WebSocket, MQTT and plain HTTP all
/// reach the same switch.
const String localNetworkDeniedMessage =
    'The device is not reachable. It may be off, or this app may not be '
    'allowed to use your network. If you were just asked, tap Allow and try '
    'again. Otherwise check Local Network in Settings.';

/// A failure that may be the Local Network gate ([localNetworkDeniedMessage]
/// says why only "may"), whatever transport raised it.
///
/// Each transport keeps its own exception family (callers catch those to
/// decide retries and fallbacks), so this is a marker those families'
/// denial subtypes carry. A screen holding the caught object asks
/// `error is LocalNetworkDenial` to know an "Open Settings" action is the
/// useful one; a screen that only kept the text asks
/// [isLocalNetworkDeniedText].
abstract interface class LocalNetworkDenial implements UserFacingException {}

/// What a person is told when nothing answered at a device's address.
///
/// One sentence for every transport, because the next step is the same
/// whatever the device speaks — and is not the one for a device that answered
/// and refused, which is what a screen's own fallback text describes.
const String deviceUnreachableMessage =
    'The device is not reachable. It may be off or have a new address — '
    'try scanning again.';

/// A failure that was nothing answering at the device's address, whatever
/// transport raised it: a marker like [LocalNetworkDenial], and for the same
/// reason.
///
/// Its [message] is [deviceUnreachableMessage] unless silence can mean
/// something more on that transport. What the socket said belongs in
/// `toString`, which is what reaches the log. This is for nothing answering:
/// a device that answered with an error, or hung up ([isConnectionDropped]),
/// is there, and saying otherwise sends its owner looking for it.
abstract interface class DeviceUnreachable implements UserFacingException {}

/// [friendlyErrorText] for a moment when silence has a better explanation
/// than [deviceUnreachableMessage]: there [fallback] covers it too.
///
/// "Try scanning again" is the next step when a press goes unanswered. It is
/// the wrong one straight after a command the device took — it was reachable a
/// moment ago, and a person told otherwise sends the command twice, or takes a
/// TV they have just switched off for a fault. It is also wrong on a device's
/// own setup network, where it has the only address there is.
String silenceExplainedErrorText(
  Object error, {
  required String fallback,
  required String context,
  Logger? log,
}) {
  if (error is DeviceUnreachable && error is! LocalNetworkDenial) {
    (log ?? Log.ui).warning(context, error: error);
    return fallback;
  }
  return friendlyErrorText(
    error,
    fallback: fallback,
    context: context,
    log: log,
  );
}

/// Whether [error] is the far end dropping a connection it had — a busy or
/// crashed device, and proof that there is one.
///
/// ECONNRESET is 54 on Darwin, 104 on Linux and Android, 10054 on Windows;
/// EPIPE, which a write gets, is 32 on all but the last. dart:io's HTTP client
/// has only words for it ("Connection closed before…"), and package:http
/// passes those on.
bool isConnectionDropped(Object error) => error is SocketException
    ? const {32, 54, 104, 10054}.contains(error.osError?.errorCode)
    : '$error'.contains('Connection closed ');

/// What the socket said about [error], for the log.
///
/// Not the exception's own `toString`: package:http's quotes the whole URL,
/// and a rendered path can carry a credential.
String connectionFailureDetail(SocketException error) =>
    switch (error.osError) {
      null => error.message,
      final os => '${error.message} ($os)',
    };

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
/// For a send to a multicast or broadcast address, as a scan makes: nobody has
/// to answer for one of those. On a send to one device this can also be that
/// device being off ([localNetworkDeniedMessage]).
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

/// [localNetworkDeniedMessage] when [error] is — or wraps — what the Local
/// Network gate gives, else null.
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
    // Where a connect was going, but for a refused datagram the address the
    // socket was BOUND to: 0.0.0.0, which says nothing about the peer.
    final named = error.address?.address;
    if (named != null && !_unspecified.contains(named)) peer = named;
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

/// "Any address", which a bound socket has and no peer does.
const _unspecified = {'0.0.0.0', '::'};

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
