// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

import '../core/error_text.dart';
import '../core/local_network.dart';
import '../core/log.dart';
import 'spec_codec.dart' show HttpRequestDto;
import 'tls_trust.dart';

/// The transport half of plain-HTTP device control: send a rendered request
/// to the device's own address.
///
/// [SoapControlClient]'s sibling for the transport with no envelope. Roku ECP
/// is the model: the whole instruction is the method and the path, the body
/// is empty, and there is nothing to resolve first — discovery already knows
/// the host and port from the SSDP LOCATION. Deliberately knows nothing about
/// any device; what to send comes from the spec via the Rust codec.
class HttpControlClient {
  final http.Client _http;
  http.Client? _https;
  final http.Client? _injectedHttps;

  /// Hosts an https request has been addressed to. The fallback trust rule,
  /// for a device whose spec states no TLS policy: excuse the certificate of a
  /// host the caller named, never a blanket "trust anything" on a shared
  /// client. Most of the catalogue is in this state and this is what those
  /// devices have always done.
  final Set<String> _trustedHosts = <String>{};

  /// The policy the SPEC states, when it states one, and the pin store that
  /// serves it. `identification.tls.verification` was parsed by nothing, so
  /// the two specs asking to be pinned got the host rule above — which excuses
  /// a swapped certificate as readily as the real one, since the host is all
  /// it looks at.
  final TlsTrust? _trust;

  /// One request's ceiling. ECP answers in tens of milliseconds on a LAN, so
  /// ten seconds is generous — but a TV in deep standby can sit on a request,
  /// and cutting it off early would misreport a device that was about to say
  /// 200.
  static const timeout = Duration(seconds: 10);

  /// Largest response body this client will buffer.
  ///
  /// The same rule and the same number as the SOAP client's: a query answer
  /// is a few KB of XML or JSON, the DEVICE chooses how much it sends, and
  /// `package:http`'s convenience helpers buffer to completion with no cap —
  /// so an uncapped read is an allocation something on the LAN decides the
  /// size of. Half a megabyte is not a device this app can drive, it is a
  /// broken or hostile host. [_bounded] is where the cap sits, because it has
  /// to sit on the stream read: by the time a caller could measure a buffered
  /// body the allocation has already happened.
  static const maxResponseBytes = 512 * 1024;

  HttpControlClient({
    http.Client? httpClient,
    http.Client? httpsClient,
    this._trust,
  }) : _http = httpClient ?? http.Client(),
       _injectedHttps = httpsClient;

  /// Each device's identity and declared policy, KEYED BY HOST.
  ///
  /// Not a single "current device": this client is a `Provider`, so one
  /// instance is shared by every sender in the app, and a group run drives
  /// several devices through it at once. A single mutable identity would let
  /// the second device's registration land while the first device's handshake
  /// was in flight — pinning one device's certificate under another's name,
  /// and then refusing the real device forever after as "the certificate
  /// changed". The callback is handed the host it is deciding about, so the
  /// host is what selects the policy and the two cannot cross.
  final Map<String, ({String identity, TlsPolicy? policy})> _policies = {};

  /// How many live senders are registered for each host.
  ///
  /// Counted because this client is shared and the registrations are not: the
  /// group runner drives several members at once and closes each sender in a
  /// `finally`, so two saved records pointing at one host — or a device screen
  /// open across a group run — is enough for one sender's close to erase the
  /// policy another is still relying on. The survivor never re-registers (its
  /// own handover is memoized), so its next https send falls through to the
  /// by-host fallback, which `send` has already added this host to. A device
  /// that asked to be pinned would quietly go back to accepting anything.
  final Map<String, int> _registrations = {};

  /// Tell the client which device answers at [host].
  ///
  /// Separate from [send] because pinning has to happen before the handshake
  /// and the store is async while `badCertificateCallback` is not: the pin is
  /// read here so the callback can answer from memory.
  Future<void> useTlsPolicy({
    required String host,
    required String identity,
    required TlsPolicy? policy,
  }) async {
    // The pin is loaded BEFORE the policy is published, and that order is the
    // whole invariant. Published first, a handshake landing in the gap sees a
    // registered trust-on-first-use policy with no pin in hand, takes the
    // first-contact branch — accept anything, and overwrite the stored
    // fingerprint with whatever just answered. Every caller awaiting this
    // before connecting would also close the gap, but that is a discipline
    // rather than a property, and there has already been one caller that got
    // these arguments wrong.
    if (policy != null) await _trust?.prepare(identity);
    // Published UNCONDITIONALLY, and after the pin read for the reason above.
    // `prepare` no longer throws — a store it could not read is recorded there
    // and refuses at the handshake — because a throw here skipped this line
    // and the increment below, leaving the host with no policy at all and the
    // blanket-trust fallback deciding. That is the opposite of what a spec
    // asking to be pinned wants from a transient storage failure.
    _policies[host] = (identity: identity, policy: policy);
    _registrations.update(host, (n) => n + 1, ifAbsent: () => 1);
  }

  /// Forget everything remembered about [host].
  ///
  /// Called when a device screen goes away. Without it `_policies` and
  /// `_trustedHosts` grow for the life of the process on a client every
  /// surface shares — and `_trustedHosts` is the more pointed of the two,
  /// because a host in it is one whose certificate the fallback rule accepts
  /// without looking, forever, on the strength of one https request made once.
  void forgetHost(String host) {
    final remaining = (_registrations[host] ?? 0) - 1;
    if (remaining > 0) {
      _registrations[host] = remaining;
      return;
    }
    _registrations.remove(host);
    _policies.remove(host);
    _trustedHosts.remove(host);
  }

  /// The TLS client, built on first https use so a plain-http app never pays
  /// for it. Trust is per-host, granted the moment a request names the host.
  http.Client get _httpsClient => _https ??=
      _injectedHttps ??
      IOClient(HttpClient()..badCertificateCallback = _evaluateCertificate);

  /// Whether to accept a certificate the platform refused.
  ///
  /// The spec's policy when it states one, through the shared [TlsTrust] so
  /// this client, the WebSocket session and the MQTT session cannot answer the
  /// same question three different ways again. Otherwise the host rule, which
  /// is what every device without a declared policy has always got.
  /// [_evaluateCertificate], for the test that pins the isolation between two
  /// devices sharing this client. Exposed rather than reached through a real
  /// handshake because the thing under test is the DECISION, and standing up
  /// two TLS servers to observe it would test dart:io.
  @visibleForTesting
  bool debugEvaluateCertificate(X509Certificate cert, String host, int port) =>
      _evaluateCertificate(cert, host, port);

  bool _evaluateCertificate(X509Certificate cert, String host, int port) {
    bool byHost(X509Certificate _, String host, int _) =>
        _trustedHosts.contains(host);
    final trust = _trust;
    final registered = _policies[host];
    if (trust == null || registered == null) return byHost(cert, host, port);
    return trust.evaluator(
      identity: registered.identity,
      policy: registered.policy,
      fallback: byHost,
    )(cert, host, port);
  }

  /// Send one rendered request and return the response body.
  ///
  /// The body is returned rather than discarded because query endpoints ride
  /// the same transport; a keypress caller just ignores it. Non-2xx statuses
  /// throw — 403 (and Roku's 400 "Limited mode" spelling of the same answer)
  /// as its own type, because on this transport it is a device policy
  /// ("network control disabled") rather than a network failure, and the
  /// caller should say so instead of suggesting a rescan. Timeouts and
  /// refused connections are user-facing too: the generic "did not accept
  /// that" fallback blamed the button for what is a sleeping TV.
  ///
  /// A 404 is the one status with a second chance, and only when the spec
  /// asked for one: see [HttpRequestDto.pathFallback].
  Future<String> send(String host, int port, HttpRequestDto request) async {
    final body = await _sendOnce(host, port, request, request.path);
    if (body != null) return body;
    // The primary path answered "no such thing". A spec that declares a
    // second spelling for this same invocation gets exactly one more try,
    // against the path Rust rendered beside the first — see
    // `HttpRequestDto.pathFallback`. ESPHome is why: a ratgdo board running
    // firmware up to 2025.12 names the cover `/cover/door/open`, 2026.7 and
    // later `/cover/Door/open`, and only the device knows which it is.
    final fallback = request.pathFallback;
    if (fallback == null) {
      throw HttpControlException(
        '${request.method} ${request.path} failed: HTTP 404 from $host:$port',
      );
    }
    Log.net.debug(
      '${request.path} answered 404 on $host; trying the spec\'s second '
      'spelling $fallback',
    );
    final retried = await _sendOnce(host, port, request, fallback);
    if (retried != null) return retried;
    // Both spellings are gone. Report the PRIMARY, which is what the spec
    // says current firmware serves — naming the legacy path would send a
    // reader looking for the wrong thing.
    throw HttpControlException(
      '${request.method} ${request.path} failed: HTTP 404 from $host:$port '
      '(and its declared fallback $fallback)',
    );
  }

  /// Read [host]'s pin again if the last read failed, before a handshake.
  ///
  /// [useTlsPolicy] runs once per sender, and a pin it could not read (a
  /// locked keychain on a cold start or a resume) left the identity marked
  /// unreadable with nothing on the send path to clear it: every later
  /// handshake was refused for the life of the screen, under a message telling
  /// the user to unlock the phone and try again. The policy stays published
  /// while this runs, so a handshake in the gap still fails closed rather than
  /// taking the first-contact branch.
  Future<void> _rereadUnreadablePin(String host) async {
    final trust = _trust;
    final registered = _policies[host];
    if (trust == null || registered == null || registered.policy == null) {
      return;
    }
    if (trust.isUnreadable(registered.identity)) {
      await trust.prepare(registered.identity);
    }
  }

  /// Send [request] against [path] and return the body, or `null` for a 404.
  ///
  /// A 404 is the ONE status that comes back as a value rather than a throw,
  /// because it is the one the spec's `path_fallback` contract is written
  /// against: an unambiguous "there is no such thing here", which a second
  /// spelling can survive. Every other failure still throws from here — a
  /// timeout, a refused connection, a 401/403, a 5xx — so a command whose
  /// first send was merely slow can never be sent twice.
  Future<String?> _sendOnce(
    String host,
    int port,
    HttpRequestDto request,
    String path,
  ) async {
    // Resolved against the device's address rather than assembled with
    // `Uri(path: ...)`, which treats the whole rendered target as path data:
    // a target carrying a query string (the spec's `/input?name=value`) comes
    // out as `/input%3Fname=value`, a path the device has never heard of. The
    // renderer already produced a valid relative reference — percent-encoding
    // included — so resolving preserves both halves as written.
    // The scheme is the spec's to declare (`identification.default_scheme`):
    // absent means plain http, `https` means the device only answers over
    // TLS — and its certificate is excused for this host alone.
    final secure = request.scheme == 'https';
    final scheme = secure ? 'https' : 'http';
    final device = Uri.parse('$scheme://$host:$port');
    final uri = device.resolve(path);
    // Resolving honours everything a reference carries, so a path spelled
    // `https://elsewhere/` or `//elsewhere/` resolves to ELSEWHERE — with the
    // spec's headers, a stored credential among them, riding along. Refused
    // before a pin is read or a host trusted, let alone a socket opened.
    // Compared as parsed URIs, not against [host]: Uri lowercases a host,
    // and discovery records whatever the device advertised.
    if (uri.scheme != device.scheme ||
        uri.host != device.host ||
        uri.port != device.port) {
      throw ControlForeignTargetException(uri);
    }
    final http.Client client;
    if (secure) {
      await _rereadUnreadablePin(host);
      _trustedHosts.add(host);
      client = _httpsClient;
    } else {
      client = _http;
    }
    final method = request.method.toUpperCase();
    // Refused before anything is built or opened: a method this transport
    // does not speak must never reach the device.
    if (method != 'GET' && method != 'POST' && method != 'PUT') {
      throw HttpControlException(
        'unsupported method ${request.method} for $uri',
      );
    }
    // Abortable so the deadline can actually END the exchange — see
    // [_bounded]. The trigger is per request, never shared: this client is a
    // Provider one group run drives several devices through at once, and a
    // shared trigger would cancel a sibling device's request.
    final abort = Completer<void>();
    final outgoing = http.AbortableRequest(
      method,
      uri,
      abortTrigger: abort.future,
    );
    // The spec's own headers (a Vizio `AUTH` token, rendered by Rust from
    // the stored credential) over the Content-Type inferred from the body.
    // Set BEFORE the body, because `Request.body` reads the declared
    // Content-Type to choose the encoding it writes the bytes in.
    final headers = headersFor(request);
    if (headers != null) outgoing.headers.addAll(headers);
    // GET sends no body at all, as `client.get` did. POST and PUT send the
    // rendered one verbatim — ECP commands carry an empty string and no
    // headers of their own; PUT is the Hue bridge's whole write surface and
    // the Frigidaires', admitted by Rust's SENDABLE_METHODS.
    if (method != 'GET') outgoing.body = request.body;
    // The refusal read below is this request's, not an earlier one's: the
    // record is written only when the certificate callback runs, and a
    // failure that never reaches it (a device switched off, a broker
    // rejecting at ServerHello) would otherwise report the last attempt's
    // reason — "unlock the phone" for a device that is unreachable.
    _trust?.clearRefusal(host);
    final http.Response response;
    try {
      response = await _bounded(client, outgoing, abort);
    } on TimeoutException {
      // A deadline the client raised for itself — an injected one in a test,
      // or a socket timeout underneath — says the same thing ours does.
      // [_bounded]'s own deadline already throws ControlTimeoutException,
      // which is not a TimeoutException and passes straight through here.
      throw const ControlTimeoutException();
    } on HandshakeException catch (e) {
      // The shape a refused certificate ACTUALLY takes. `package:http`'s
      // IOClient wraps only SocketException and HttpException into a
      // ClientException; HandshakeException extends TlsException, which is
      // neither, so it escapes the catch below untouched. That made
      // ControlCertificateChangedException unreachable — the one sentence
      // naming the only recovery there is, never shown, for the exact failure
      // it was written for — and a raw platform exception went to the UI.
      throw _tlsFailure(host, '$e');
    } on http.ClientException catch (e) {
      // First, the one cause that can be the phone's own doing: package:http
      // wraps a failed connect in a ClientException that still carries the
      // socket's errno, and errno 65 on iOS can be the Local Network gate,
      // which is not something a rescan fixes.
      if (localNetworkDeniedText(e, host: host) != null) {
        throw const ControlLocalNetworkDeniedException();
      }
      // A refused certificate arrives here looking exactly like a device that
      // is switched off: `badCertificateCallback` returns a bool, so the
      // handshake failure carries no reason. Asking the policy which it was is
      // the difference between "your Envoy is unreachable" and the one
      // sentence that names the only recovery there is.
      throw _tlsFailure(host, switch (e) {
        final SocketException socket => connectionFailureDetail(socket),
        _ => e.message,
      }, hungUp: isConnectionDropped(e));
    }
    final body = decodeDeviceBody(response);
    if (response.statusCode == 403 ||
        // A firmware-gated API answers 401 until a credential rides along —
        // the Envoy's local endpoints since firmware 7 want the entrez JWT.
        // That is the same device-side policy 403 is ("the device will not
        // serve you yet"), not a network failure, so it gets the same type.
        response.statusCode == 401 ||
        // A Roku in "Limited" control mode answers some gated endpoints with
        // 400 and this body instead of 403 (observed both spellings on one
        // OS 15.2.4 fleet, against the same endpoint, minutes apart). It is
        // the same refusal, so it gets the same exception.
        (response.statusCode == 400 && body.contains('Limited mode'))) {
      throw const ControlRefusedException();
    }
    // The device says there is no such thing here. Handed back as a value so
    // the caller can try the spec's second spelling of this same invocation
    // — and ONLY a 404 is: every other non-2xx throws, because a retry after
    // a timeout or a 5xx could act on a device that already acted.
    if (response.statusCode == 404) return null;
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw HttpControlException(
        '${request.method} $path failed: '
        'HTTP ${response.statusCode} from $uri',
      );
    }
    return body;
  }

  /// Send [request] and buffer its body, refusing past [maxResponseBytes].
  ///
  /// The SOAP client's `_bounded` with the one thing that client cannot do.
  /// Both halves matter and neither was here: the size cap has to sit on the
  /// stream read, because the convenience helpers buffer the whole body
  /// before handing it over, and the deadline has to ABORT rather than merely
  /// stop waiting. A bare `Future.timeout` only abandons the future — the
  /// request stays in flight, holding a socket and a TLS session until the
  /// device or the OS gives up, and a control screen that retries on a
  /// sleeping TV stacks one of those per press. `package:http` 1.6's abort
  /// trigger is what ends it; the deliberately un-timed `Stream` (rather than
  /// `Stream.timeout` on the body) is the SOAP client's choice for the SOAP
  /// client's reason — it never delivers events under fake async.
  Future<http.Response> _bounded(
    http.Client client,
    http.AbortableRequest request,
    Completer<void> abort,
  ) {
    return () async {
      final streamed = await client.send(request);
      final bytes = BytesBuilder(copy: false);
      await for (final chunk in streamed.stream) {
        bytes.add(chunk);
        if (bytes.length > maxResponseBytes) {
          // Throwing out of the `await for` cancels the subscription, and
          // that cancellation is what drops the connection. The abort
          // trigger is deliberately left alone: firing it here would push an
          // error into a stream already being cancelled.
          throw HttpControlException(
            '${request.url} sent more than $maxResponseBytes bytes; '
            'refusing to buffer further',
          );
        }
      }
      return http.Response.bytes(
        bytes.takeBytes(),
        streamed.statusCode,
        request: request,
        headers: streamed.headers,
        reasonPhrase: streamed.reasonPhrase,
      );
    }().timeout(
      timeout,
      onTimeout: () {
        if (!abort.isCompleted) abort.complete();
        throw const ControlTimeoutException();
      },
    );
  }

  /// What a failed handshake with [host] actually means, in the user's words.
  ///
  /// Every refusal used to come back as "presenting a different certificate
  /// than before", which is only one of the three answers the policy can
  /// give — and the wrong one twice over. `standard` pins nothing, so there
  /// is no "before" to differ from; an unreadable pin store says nothing
  /// about the certificate at all. Telling a user to remove and re-add a
  /// device is useless advice for either, and alarming advice for the second.
  ///
  /// [cause] is the failure in the client's words, for the log. [hungUp] is
  /// whether it says the device was there, and dropped the connection.
  Exception _tlsFailure(String host, String cause, {bool hungUp = false}) =>
      switch (_trust?.refusalReason(host)) {
        TlsRefusal.certificateChanged =>
          const ControlCertificateChangedException(),
        TlsRefusal.unverifiableChain =>
          const ControlCertificateUntrustedException(),
        TlsRefusal.pinUnreadable =>
          const ControlCertificatePinUnreadableException(),
        null when hungUp => HttpControlException('$host hung up: $cause'),
        // Not this policy's doing: connection refused, no route, DNS, or a
        // handshake the platform failed for its own reasons.
        null => ControlUnreachableException('$host: $cause'),
      };
}

/// A device's response body as text, UTF-8 first.
///
/// `package:http` decodes a body whose Content-Type states no charset as
/// Latin-1 — what RFC 2616 required and RFC 7231 withdrew — so every byte
/// above 0x7F becomes its own character. A Roku app list naming "Pokémon"
/// reads "PokÃ©mon", and so does every description, query answer and state
/// reply from a device that leaves the charset off, which is most of them.
///
/// A charset the device DID state is the device's to state and is honoured as
/// given. Otherwise the bytes decide: valid UTF-8 is read as UTF-8 (the
/// encoding every one of these devices actually sends), and anything else
/// falls back to Latin-1, which cannot fail — so a genuinely 8-bit body still
/// comes through as text rather than throwing on the way to the screen.
String decodeDeviceBody(http.Response response) {
  final declared = response.headers['content-type']?.toLowerCase();
  if (declared != null && declared.contains('charset=')) return response.body;
  try {
    return utf8.decode(response.bodyBytes);
  } on FormatException {
    return latin1.decode(response.bodyBytes, allowInvalid: true);
  }
}

/// The device took too long to answer (the request deadline passed).
///
/// On the devices this transport exists for that usually means a TV whose
/// network stack is asleep: a Roku in deep standby keeps no ECP server, and
/// PowerOn only reaches one sitting in "Fast TV Start" standby. That is a
/// device state, not an app fault — so it gets a written message rather than
/// the generic "did not accept that" fallback, which blamed the button.
class ControlTimeoutException implements DeviceUnreachable {
  const ControlTimeoutException();
  @override
  String get message =>
      'The device did not answer in time. It may be '
      'asleep or off the network — wake it and try again.';
  @override
  String toString() => 'ControlTimeoutException: $message';
}

/// The device could not be connected to at all (refused, no route).
///
/// [detail] is what the socket said, for the log.
class ControlUnreachableException implements DeviceUnreachable {
  final String? detail;
  const ControlUnreachableException([this.detail]);
  @override
  String get message => deviceUnreachableMessage;
  @override
  String toString() => 'ControlUnreachableException: ${detail ?? message}';
}

/// The request may not have left the phone: iOS's Local Network gate is closed,
/// or its first-use prompt has not been answered.
///
/// A [ControlUnreachableException] — every caller that treats "unreachable"
/// specially (a poll that backs off, a card that greys out) is right to
/// treat this the same — with the message that names the actual fix, and a
/// [LocalNetworkDenial] so a screen can offer Settings beside it.
class ControlLocalNetworkDeniedException extends ControlUnreachableException
    implements LocalNetworkDenial {
  const ControlLocalNetworkDeniedException();
  @override
  String get message => localNetworkDeniedMessage;
  @override
  String toString() => 'ControlLocalNetworkDeniedException: $message';
}

/// The device presented a different certificate than the one it was pinned to.
///
/// Its own type rather than a flavour of unreachable, because the user's next
/// action is completely different: nothing about the network is wrong, and no
/// amount of rescanning or waiting will help. Either the device was reset (or
/// took new firmware) and needs re-pairing, or something is answering in its
/// place — and the app cannot tell which, which is exactly why it refuses
/// rather than guessing and why it has to say so plainly.
class ControlCertificateChangedException implements UserFacingException {
  const ControlCertificateChangedException();
  @override
  String get message =>
      'This device is presenting a different security certificate than it did '
      'before. If you reset it or updated its firmware, use Forget '
      'certificate & retry to pin the new one. If you did not, cancel and '
      'check what is answering at its address.';
}

/// The device's certificate could not be verified, and its spec asked for
/// the platform's own verification (`tls.verification: standard`).
///
/// Nothing was ever pinned here, so nothing CHANGED — telling the user to
/// remove and re-add the device would be advice for a different failure, and
/// re-adding it would not help. What did happen is that the chain does not
/// end at a root this phone trusts, which on a LAN usually means something is
/// intercepting the connection (a filtering router, a captive portal) or the
/// spec is claiming a verification level this device cannot actually offer.
class ControlCertificateUntrustedException implements UserFacingException {
  const ControlCertificateUntrustedException();
  @override
  String get message =>
      'This device\'s security certificate could not be verified. Nothing '
      'about it has changed — it simply is not signed by an authority this '
      'phone trusts. Check that you are on the same network as the device, '
      'with no proxy or sign-in page in between.';
}

/// The device is pinned, but its saved fingerprint could not be read.
///
/// A locked keystore on a backgrounded app, or a desktop with no keyring.
/// The certificate may be perfectly fine: the app refuses because trusting it
/// would mean taking the first-contact branch and OVERWRITING a pin it cannot
/// see — the exact substitution the pin exists to catch. So the message says
/// to try again rather than to re-pair, which would throw the good pin away.
class ControlCertificatePinUnreadableException implements UserFacingException {
  const ControlCertificatePinUnreadableException();
  @override
  String get message =>
      'The saved security fingerprint for this device could not be read, so '
      'the app would not guess. Unlock the phone (or reopen the app) and try '
      'again — there is nothing wrong with the device.';
}

/// The spec aimed a command at an address that is not the device's.
///
/// A rendered path is resolved against the device's own address, and a
/// reference that names its own scheme, host or port (`https://elsewhere/`,
/// `//elsewhere/`) would take the request — spec-declared headers, a stored
/// credential among them — wherever it said. No catalogue spec is written
/// that way, so a path that does it is a broken or hostile spec pack, and the
/// command is refused before anything is opened. The SOAP controlURL, the
/// probes and the WebSocket hand-over already keep to the device's address
/// for the same reason.
///
/// [target] is where it would have gone, for the log; the message does not
/// repeat it, because the user's next step does not depend on it.
class ControlForeignTargetException implements UserFacingException {
  final Uri target;
  const ControlForeignTargetException(this.target);
  @override
  String get message =>
      'This device\'s spec points that command at a different address than '
      'the device\'s own, so it was not sent. If the spec came from a spec '
      'pack, remove that pack.';
  @override
  String toString() => 'ControlForeignTargetException: refused $target';
}

/// The transport failed: a device that hung up, an unexpected status, a bad
/// method.
class HttpControlException implements Exception {
  final String message;
  const HttpControlException(this.message);
  @override
  String toString() => 'HttpControlException: $message';
}

/// The device understood the request and refused it (HTTP 403, or 401 where
/// the gate is a missing credential rather than a disabled setting).
///
/// On the devices this transport exists for, that is a settings toggle, not
/// a fault: since Roku OS 14.1 command endpoints answer 403 until
/// "Control by mobile apps" is enabled on the device itself, and the Envoy's
/// firmware-7+ endpoints want a token this app does not hold. The message
/// stays device-agnostic — the spec documents the exact menu path.
class ControlRefusedException implements UserFacingException {
  const ControlRefusedException();
  @override
  String get message =>
      'The device refused the command. Look for a "control by mobile apps" '
      'or "network control" setting on the device itself and enable it, '
      'then try again.';
}

/// The Content-Type a rendered body should travel under, or none for an
/// empty one.
///
/// package:http labels a string body `text/plain; charset=utf-8` unless told
/// otherwise. WLED tolerates that; a Valetudo (JSON) or a Bose SoundTouch
/// (XML) endpoint is entitled not to, and until the Rust renderer started
/// filling literal `body:` templates nothing here ever sent one. The body's
/// own first character says which of the two it is — the spec vocabulary has
/// no third kind — and an empty body (Roku ECP, Kasa) keeps sending none.
Map<String, String>? contentTypeFor(String body) {
  final trimmed = body.trimLeft();
  if (trimmed.isEmpty) return null;
  final type = trimmed.startsWith('<') ? 'text/xml' : 'application/json';
  return {'Content-Type': '$type; charset=utf-8'};
}

/// Every header a rendered request goes out with, or none.
///
/// The spec's declared headers, already rendered by Rust (placeholders
/// filled, a `credential:`-sourced one from the same stored value a body
/// placeholder reads), plus the Content-Type [contentTypeFor] infers from the
/// body — unless the spec declares its own, in any letter case, which wins:
/// the author who wrote `Content-Type: application/json` on a PUT knows the
/// endpoint better than a guess from the body's first character does. Until
/// this the transport could send no header at all, so Vizio SmartCast's
/// twenty-two admitted key controls each went out unauthenticated and as
/// `text/plain`, and the set answered 403 to every one.
Map<String, String>? headersFor(HttpRequestDto request) {
  final declared = {for (final h in request.headers) h.name: h.value};
  final declaresContentType = declared.keys.any(
    (name) => name.toLowerCase() == 'content-type',
  );
  final inferred = declaresContentType ? null : contentTypeFor(request.body);
  final merged = {...?inferred, ...declared};
  return merged.isEmpty ? null : merged;
}
