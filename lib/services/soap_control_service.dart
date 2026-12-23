// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';
import 'dart:io' show SocketException;
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:xml/xml.dart';

import '../core/local_network.dart';
import 'http_control_service.dart' show decodeDeviceBody;
import 'spec_codec.dart' show SoapRequestDto;

/// The transport half of network device control: fetch a UPnP device
/// description, resolve control URLs from it, POST a rendered SOAP request,
/// and parse the reply into name→value pairs.
///
/// Deliberately knows nothing about any device. What to send and what a
/// returned value means live in the spec and are answered by the Rust codec;
/// this class only moves bytes — the same division as BLE, where the platform
/// channel reads a characteristic and Rust decodes it. Everything here
/// follows rules the Wemo spec publishes (`soap_common`, `discovery`), but
/// none of them are Wemo-specific: they are how UPnP control works.
class SoapControlClient {
  final http.Client _http;

  /// One request's ceiling. Wemo devices have a handful of worker threads and
  /// crash when hammered, so the spec's guidance is patient timeouts over
  /// eager retries; 10 s matches pywemo's REQUESTS_TIMEOUT.
  static const timeout = Duration(seconds: 10);

  /// Largest response body this client will buffer. Descriptions and SOAP
  /// envelopes are a few KB; anything past half a megabyte is not a device
  /// we can drive, it is a broken or hostile host on the local network —
  /// and the host chooses the size, so an uncapped read is an allocation
  /// the LAN controls. (`package:http`'s convenience helpers buffer to
  /// completion with no cap, which is why requests go through [_bounded].)
  static const maxResponseBytes = 512 * 1024;

  SoapControlClient({http.Client? httpClient})
    : _http = httpClient ?? http.Client();

  /// Send [request] and buffer its body, refusing past [maxResponseBytes].
  ///
  /// The size cap has to sit on the stream read: the convenience helpers
  /// buffer the whole body before handing it over, so by the time a caller
  /// could measure it the allocation has happened. The deadline is one
  /// `Future.timeout` around the whole exchange, exactly the shape the old
  /// `get(...).timeout(...)` had — deliberately not `Stream.timeout` on the
  /// body, which never delivers events under flutter_test's fake async.
  ///
  /// [what] names the exchange for the timeout message. A bare
  /// `TimeoutException` says only "after 0:00:10" — not which action, not which
  /// host, not which port — and a caller that logs `'$e'` (every one of them,
  /// eventually) then prints a line no one can act on. During adoption a dozen
  /// different exchanges can time out identically, so the deadline names
  /// itself.
  ///
  /// The deadline ABORTS the request through its trigger, as
  /// HttpControlClient's does. A bare `Future.timeout` only abandons the
  /// future: the request stayed in flight holding a socket until the device
  /// or the OS gave up, and a Wemo — a handful of worker threads, known to
  /// crash when hammered — collected one more pending connection per timed-
  /// out screen poll, group read-back and adoption port probe.
  Future<http.Response> _bounded(
    http.AbortableRequest request,
    Completer<void> abort,
    String what,
  ) {
    return () async {
      try {
        final streamed = await _http.send(request);
        final bytes = BytesBuilder(copy: false);
        await for (final chunk in streamed.stream) {
          bytes.add(chunk);
          if (bytes.length > maxResponseBytes) {
            throw SoapTransportException(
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
      } on SocketException catch (e) {
        // package:http's own exception for a failed connect is one of these
        // too, so this has to come before the catch below.
        if (localNetworkDeniedText(e, host: request.url.host) != null) {
          throw const SoapLocalNetworkDeniedException();
        }
        final detail = '$what: ${connectionFailureDetail(e)} (${request.url})';
        if (isConnectionDropped(e)) throw SoapTransportException(detail);
        throw SoapUnreachableException(detail);
      } on http.ClientException catch (e) {
        // Anything else package:http wraps is a server that did answer, and
        // hung up or spoke nonsense.
        throw SoapTransportException('$what: $e');
      }
    }().timeout(
      timeout,
      onTimeout: () {
        if (!abort.isCompleted) abort.complete();
        throw SoapUnreachableException(
          '$what timed out after ${timeout.inSeconds}s '
          '(${request.url})',
        );
      },
    );
  }

  /// Fetch and parse the device's UPnP description.
  ///
  /// The description is the device's own statement of where its services
  /// live. Control paths are resolved from it rather than hardcoded because
  /// the published spellings vary across firmware generations — the one rule
  /// the spec repeats more than any other. Its own path comes from the SSDP
  /// LOCATION the device advertised ([path]); `/setup.xml` is only the
  /// default, for a caller whose sighting predates that being recorded.
  Future<SoapDeviceDescription> fetchDescription(
    String host,
    int port, {
    String path = '/setup.xml',
  }) async {
    final uri = Uri(scheme: 'http', host: host, port: port, path: path);
    final abort = Completer<void>();
    final response = await _bounded(
      http.AbortableRequest('GET', uri, abortTrigger: abort.future),
      abort,
      'description fetch',
    );
    if (response.statusCode != 200) {
      throw SoapTransportException(
        'description fetch failed: HTTP ${response.statusCode} from $uri',
      );
    }
    // Read as UTF-8 when the bytes are UTF-8 — a friendlyName is the first
    // thing the user sees, and "Küche" arriving as "KÃ¼che" is the whole of
    // what Latin-1-by-default does. See [decodeDeviceBody].
    return SoapDeviceDescription.parse(
      decodeDeviceBody(response),
      host: host,
      port: port,
    );
  }

  /// POST one rendered request to the device and return the response values.
  ///
  /// [controlPath] is the path resolved from the device's description for
  /// [request]'s service — fall back to `request.path` only when the
  /// description does not list the service at all.
  Future<Map<String, String>> send(
    String host,
    int port,
    String controlPath,
    SoapRequestDto request, {

    /// The description's `URLBase`, when it declared one. Passed per call
    /// rather than held: one client serves every device on the network.
    String? urlBase,
  }) async {
    final uri = resolveControlUri(
      host: host,
      port: port,
      controlUrl: controlPath,
      urlBase: urlBase,
    );
    final abort = Completer<void>();
    final httpRequest =
        http.AbortableRequest('POST', uri, abortTrigger: abort.future)
          ..headers.addAll({
            // The quotes in SOAPACTION are part of the value; the DTO carries
            // them already. Charset spelling is the one the spec publishes.
            'Content-Type': 'text/xml; charset="utf-8"',
            'SOAPACTION': request.soapAction,
          })
          ..body = request.body;
    final response = await _bounded(httpRequest, abort, request.action);
    final body = decodeDeviceBody(response);
    if (response.statusCode != 200) {
      // UPnP delivers action-level errors as HTTP 500 with a Fault body,
      // and that fault detail is the only diagnostics the device offers —
      // read it before writing the reply off as a transport failure.
      if (response.statusCode == 500) {
        try {
          parseSoapResponse(body, action: request.action);
        } on SoapFaultException {
          rethrow;
        } catch (_) {
          // Not a SOAP body after all; report the transport error below.
        }
      }
      throw SoapTransportException(
        '${request.action} failed: HTTP ${response.statusCode} from $uri',
      );
    }
    return parseSoapResponse(body, action: request.action);
  }

  /// Parse a SOAP response envelope into its named return values.
  ///
  /// The spec's rule verbatim: envelope → Body → first child →
  /// `{child.tag: child.text}`, matching on local names because namespace
  /// prefixes vary. A Body whose child is a Fault is an error, and the fault
  /// text is worth surfacing — it is the only diagnostics the device offers.
  static Map<String, String> parseSoapResponse(
    String xml, {
    required String action,
  }) {
    final XmlDocument document;
    try {
      document = XmlDocument.parse(xml);
    } on XmlException catch (e) {
      throw SoapTransportException('$action returned unparseable XML: $e');
    }
    final body = document.rootElement.childElements.where(
      (e) => e.localName == 'Body',
    );
    if (body.isEmpty) {
      throw SoapTransportException('$action response has no Body element');
    }
    final children = body.first.childElements;
    if (children.isEmpty) {
      throw SoapTransportException('$action response Body is empty');
    }
    final first = children.first;
    if (first.localName == 'Fault') {
      throw SoapFaultException(action: action, detail: first.innerText.trim());
    }
    return {
      for (final value in first.childElements) value.localName: value.innerText,
    };
  }
}

/// A parsed UPnP device description — the identity fields the app shows and
/// the service list control URLs are resolved from.
class SoapDeviceDescription {
  final String host;
  final int port;
  final String? friendlyName;
  final String? deviceType;
  final String? udn;
  final String? serialNumber;
  final String? firmwareVersion;

  /// The Wemo setup.xml `<rtos>`/`<iot>` markers, when present. Together they
  /// select the credential-encryption layout: rtos=1 without iot=1 wants the
  /// method-2 password, which the connect-request render tries first when it
  /// knows. Null on anything that does not carry them (every non-Wemo device).
  final int? rtos;
  final int? iot;

  /// serviceType URN → controlURL, exactly as the device stated them.
  final Map<String, String> controlUrls;

  /// The description's `URLBase`, when it declared one. UDA 1.0 lets relative
  /// `controlURL`s resolve against it; 1.1 deprecated it, so this is usually
  /// null and the description's own address is the base.
  final String? urlBase;

  const SoapDeviceDescription({
    required this.host,
    required this.port,
    required this.controlUrls,
    this.urlBase,
    this.friendlyName,
    this.deviceType,
    this.udn,
    this.serialNumber,
    this.firmwareVersion,
    this.rtos,
    this.iot,
  });

  /// Parse a description document.
  ///
  /// Matches on local element names throughout: the spec records that some
  /// firmware serves the document without the UPnP namespace, and requiring
  /// it would lose exactly those devices.
  factory SoapDeviceDescription.parse(
    String xml, {
    required String host,
    required int port,
  }) {
    final XmlDocument document;
    try {
      document = XmlDocument.parse(xml);
    } on XmlException catch (e) {
      throw SoapTransportException('setup.xml is unparseable: $e');
    }
    final device = document.descendantElements
        .where((e) => e.localName == 'device')
        .firstOrNull;
    if (device == null) {
      throw const SoapTransportException('setup.xml has no <device> element');
    }

    String? text(String name) => device.childElements
        .where((e) => e.localName == name)
        .firstOrNull
        ?.innerText
        .trim();

    // rtos/iot are Wemo-only markers; look through the whole <device> subtree
    // rather than assume they sit at the top, and read them as the integers
    // the method-2 selector compares against.
    int? intField(String name) {
      final raw = device.descendantElements
          .where((e) => e.localName == name)
          .firstOrNull
          ?.innerText
          .trim();
      return raw == null ? null : int.tryParse(raw);
    }

    final controlUrls = <String, String>{};
    for (final service in device.descendantElements.where(
      (e) => e.localName == 'service',
    )) {
      String? field(String name) => service.childElements
          .where((e) => e.localName == name)
          .firstOrNull
          ?.innerText
          .trim();
      final type = field('serviceType');
      final url = field('controlURL');
      if (type != null && url != null && type.isNotEmpty && url.isNotEmpty) {
        controlUrls[type] = url;
      }
    }

    return SoapDeviceDescription(
      host: host,
      port: port,
      urlBase: text('URLBase'),
      friendlyName: text('friendlyName'),
      deviceType: text('deviceType'),
      udn: text('UDN'),
      serialNumber: text('serialNumber'),
      firmwareVersion: text('firmwareVersion'),
      rtos: intField('rtos'),
      iot: intField('iot'),
      controlUrls: controlUrls,
    );
  }

  /// The control path for one request: the device's own answer for the
  /// request's service, else the spec's conventional path.
  ///
  /// Null when neither knows — a real outcome (the WiFiSetup service is only
  /// listed in setup mode), and the caller should say the device does not
  /// offer the service rather than POST to a guessed path.
  String? controlPathFor(SoapRequestDto request) =>
      controlUrls[request.service] ?? request.path;
}

/// Where a `controlURL` from a device description actually points.
///
/// UDA 1.0 allows a service's `controlURL` to be an absolute URL, and
/// Sony/Panasonic-era firmware writes them that way; it also allows a
/// `URLBase` element that relative URLs resolve against. Treated as a bare
/// path — which is what this client did — an absolute one became
/// `http://<host>:<port>/http://<host>/control`, a URL the device answers
/// with 404, reported to the user as the device refusing the command.
///
/// An absolute URL is honoured only when it names the device we are already
/// talking to. A description that points its control endpoint at some OTHER
/// host is either broken or someone else's business: the path is taken and
/// the host is not, rather than POSTing a command — with whatever it carries
/// — to an address the user never chose. (The same rule as the discovery
/// path applies for the same reason.)
Uri resolveControlUri({
  required String host,
  required int port,
  required String controlUrl,
  String? urlBase,
}) {
  final device = Uri(scheme: 'http', host: host, port: port, path: '/');
  final base = (urlBase == null || urlBase.trim().isEmpty)
      ? device
      : (Uri.tryParse(urlBase.trim()) ?? device);
  final resolved = base.hasScheme
      ? base.resolve(controlUrl)
      : device.resolve(controlUrl);
  if (resolved.host.isEmpty) {
    return device.resolve(controlUrl);
  }
  if (resolved.host != host) {
    // Keep the path, drop the host it tried to send us to.
    return Uri(
      scheme: 'http',
      host: host,
      port: port,
      path: resolved.path,
      query: resolved.query.isEmpty ? null : resolved.query,
    );
  }
  return resolved;
}

/// The transport failed: unreachable host, non-200, unparseable reply.
class SoapTransportException implements Exception {
  final String message;
  const SoapTransportException(this.message);
  @override
  String toString() => 'SoapTransportException: $message';
}

/// Nothing answered at the device's address. What a person is told is in
/// [message]; [detail] is which exchange failed and how, for the log.
class SoapUnreachableException extends SoapTransportException
    implements DeviceUnreachable {
  final String detail;
  const SoapUnreachableException(this.detail) : super(deviceUnreachableMessage);
  @override
  String toString() => 'SoapUnreachableException: $detail';
}

/// The request never left the phone: iOS's Local Network gate is closed.
class SoapLocalNetworkDeniedException extends SoapTransportException
    implements LocalNetworkDenial {
  const SoapLocalNetworkDeniedException() : super(localNetworkDeniedMessage);
}

/// The device answered with a SOAP Fault — it understood the request and
/// refused it, which is different from not being reachable at all.
class SoapFaultException implements Exception {
  final String action;
  final String detail;
  const SoapFaultException({required this.action, required this.detail});
  @override
  String toString() =>
      'SoapFaultException: $action was refused'
      '${detail.isEmpty ? '' : ' ($detail)'}';
}

extension<T> on Iterable<T> {
  T? get firstOrNull => isEmpty ? null : first;
}
