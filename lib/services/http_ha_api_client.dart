// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../core/local_network.dart';
import '../models/ha_sensor.dart';
import 'bounded_http.dart';
import 'ha_api_client.dart';

/// [HaApiClient] over HTTP, speaking Home Assistant's mobile_app API:
/// registration via `POST /api/mobile_app/registrations` (Bearer token),
/// then unauthenticated pushes to `POST /api/webhook/{webhook_id}`.
class HttpHaApiClient implements HaApiClient {
  static const _timeout = Duration(seconds: 10);

  /// Largest response body this client will buffer. Home Assistant's whole
  /// state machine can be large, but a host that keeps sending past this is
  /// not an instance this app can drive.
  static const maxResponseBytes = 32 * 1024 * 1024;

  final http.Client _client;

  HttpHaApiClient(this._client);

  @override
  Future<HaRegistrationResult> registerDevice({
    required String baseUrl,
    required String token,
    required Map<String, dynamic> deviceInfo,
  }) async {
    final response = await _post(
      Uri.parse('$baseUrl/api/mobile_app/registrations'),
      headers: {
        'Authorization': 'Bearer $token',
        'Content-Type': 'application/json',
      },
      body: jsonEncode(deviceInfo),
    );
    _throwForStatus(response);
    try {
      final json = jsonDecode(response.body) as Map<String, dynamic>;
      return HaRegistrationResult(
        webhookId: json['webhook_id'] as String,
        cloudhookUrl: json['cloudhook_url'] as String?,
        remoteUiUrl: json['remote_ui_url'] as String?,
      );
    } on FormatException catch (e) {
      throw _malformed(response.statusCode, 'registration', e);
    } on TypeError catch (e) {
      throw _malformed(response.statusCode, 'registration', e);
    }
  }

  @override
  Future<void> registerSensor({
    required String baseUrl,
    required String webhookId,
    required HaSensorRegistration sensor,
  }) async {
    final response = await _postWebhook(baseUrl, webhookId, {
      'type': 'register_sensor',
      'data': sensor.toWebhookJson(),
    });
    _webhookReply(response, 'register_sensor');
  }

  @override
  Future<List<HaWebhookSensorResult>> updateSensorStates({
    required String baseUrl,
    required String webhookId,
    required List<HaSensorState> states,
  }) async {
    final response = await _postWebhook(baseUrl, webhookId, {
      'type': 'update_sensor_states',
      'data': [for (final s in states) s.toWebhookJson()],
    });
    return _parseUpdateResults(response);
  }

  @override
  Future<List<HaEntityState>> entitiesInDomain({
    required String baseUrl,
    required String token,
    required String domain,
  }) async {
    final response = await _get(Uri.parse('$baseUrl/api/states'), token);
    _throwForStatus(response);
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is! List) {
        throw _malformed(response.statusCode, 'states', 'not a list');
      }
      final prefix = '$domain.';
      return [
        for (final entry in decoded)
          if (entry is Map<String, dynamic> &&
              (entry['entity_id'] as String?)?.startsWith(prefix) == true)
            HaEntityState.fromJson(entry),
      ];
    } on FormatException catch (e) {
      throw _malformed(response.statusCode, 'states', e);
    } on TypeError catch (e) {
      throw _malformed(response.statusCode, 'states', e);
    }
  }

  @override
  Future<HaEntityState?> entityState({
    required String baseUrl,
    required String token,
    required String entityId,
  }) async {
    final response = await _get(
      Uri.parse('$baseUrl/api/states/$entityId'),
      token,
    );
    // A 404 here means "no such entity", which is a real answer rather than a
    // wrong address — unlike the 404 the mobile_app registration can get.
    if (response.statusCode == 404) return null;
    _throwForStatus(response);
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is! Map<String, dynamic>) {
        throw _malformed(response.statusCode, 'state', 'not an object');
      }
      return HaEntityState.fromJson(decoded);
    } on FormatException catch (e) {
      throw _malformed(response.statusCode, 'state', e);
    } on TypeError catch (e) {
      throw _malformed(response.statusCode, 'state', e);
    }
  }

  @override
  Future<Set<String>> loadedComponents({
    required String baseUrl,
    required String token,
  }) async {
    final response = await _get(Uri.parse('$baseUrl/api/components'), token);
    _throwForStatus(response);
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is! List) {
        throw _malformed(response.statusCode, 'components', 'not a list');
      }
      return {
        for (final entry in decoded)
          if (entry is String) entry,
      };
    } on FormatException catch (e) {
      throw _malformed(response.statusCode, 'components', e);
    }
  }

  @override
  Future<void> callService({
    required String baseUrl,
    required String token,
    required String domain,
    required String service,
    required String entityId,
  }) async {
    final response = await _post(
      Uri.parse('$baseUrl/api/services/$domain/$service'),
      headers: {
        'Authorization': 'Bearer $token',
        'Content-Type': 'application/json',
      },
      body: jsonEncode({'entity_id': entityId}),
    );
    _throwForStatus(response);
  }

  /// A connect failure as the exception the caller shows: the Local Network
  /// gate when that is what stopped it, "could not reach" otherwise.
  static HaNetworkException _unreachable(Uri url, Object error, String detail) {
    if (localNetworkDeniedText(error, host: url.host) != null) {
      return const HaLocalNetworkDeniedException();
    }
    return HaNetworkException('Could not reach ${url.host}: $detail');
  }

  /// Run one request under the timeout, with whatever stopped it turned
  /// into this client's exceptions.
  Future<http.Response> _guarded(
    String method,
    Uri url, {
    Map<String, String>? headers,
    String? body,
  }) async {
    final abort = Completer<void>();
    final request = http.AbortableRequest(
      method,
      url,
      abortTrigger: abort.future,
    )..followRedirects = false;
    if (headers != null) request.headers.addAll(headers);
    if (body != null) request.body = body;
    try {
      return await sendBounded(
        _client,
        request,
        abort,
        timeout: _timeout,
        maxBytes: maxResponseBytes,
        tooLarge: () => const HaServerException(
          200,
          'response body was larger than $maxResponseBytes bytes',
        ),
        timedOut: () =>
            HaNetworkException('Connection to ${url.host} timed out'),
      );
    } on SocketException catch (e) {
      throw _unreachable(url, e, e.message);
    } on TimeoutException {
      throw HaNetworkException('Connection to ${url.host} timed out');
    } on http.ClientException catch (e) {
      throw _unreachable(url, e, e.message);
    }
  }

  Future<http.Response> _get(Uri url, String token) =>
      _guarded('GET', url, headers: {'Authorization': 'Bearer $token'});

  Future<http.Response> _postWebhook(
    String baseUrl,
    String webhookId,
    Map<String, dynamic> payload,
  ) {
    return _post(
      Uri.parse('$baseUrl/api/webhook/$webhookId'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode(payload),
    );
  }

  Future<http.Response> _post(
    Uri url, {
    required Map<String, String> headers,
    required String body,
  }) => _guarded('POST', url, headers: headers, body: body);

  static void _throwForStatus(http.Response response) {
    final status = response.statusCode;
    if (status >= 200 && status < 300) return;
    if (status == 401 || status == 403) throw const HaAuthException();
    if (status == 404) throw const HaNotFoundException();
    throw HaServerException(status, response.body);
  }

  /// The JSON object a webhook command answered with, once it is known to mean
  /// the command ran. See the exceptions for the 2xx replies that do not.
  static Map<String, dynamic> _webhookReply(
    http.Response response,
    String context,
  ) {
    if (response.statusCode == 410) {
      throw const HaRegistrationRemovedException();
    }
    _throwForStatus(response);
    if (response.body.trim().isEmpty) throw const HaWebhookUnknownException();
    final Object? decoded;
    try {
      decoded = jsonDecode(response.body);
    } on FormatException catch (e) {
      throw _malformed(response.statusCode, context, e);
    }
    if (decoded is! Map<String, dynamic>) {
      throw _malformed(response.statusCode, context, 'not an object');
    }
    if (decoded.isEmpty) throw const HaRejectedException();
    return decoded;
  }

  /// `update_sensor_states` returns `{unique_id: {"success": bool, ...}}`,
  /// with an `error.code` (e.g. `not_registered`) on failures.
  ///
  /// A 2xx with a malformed/unexpected body is surfaced as an
  /// [HaApiException] (via [HaServerException]) so callers keep seeing only
  /// the typed exception contract, never a raw [FormatException]/[TypeError].
  static List<HaWebhookSensorResult> _parseUpdateResults(
    http.Response response,
  ) {
    final decoded = _webhookReply(response, 'update_sensor_states');
    try {
      return [
        for (final entry in decoded.entries)
          if (entry.value is Map<String, dynamic>)
            HaWebhookSensorResult(
              uniqueId: entry.key,
              success: (entry.value as Map<String, dynamic>)['success'] == true,
              errorCode:
                  ((entry.value as Map<String, dynamic>)['error']
                          as Map<String, dynamic>?)?['code']
                      as String?,
            ),
      ];
    } on TypeError catch (e) {
      throw _malformed(response.statusCode, 'update_sensor_states', e);
    }
  }

  /// Wraps a body-parse failure on an otherwise-successful response in the
  /// typed exception hierarchy. [HaApiException] itself is sealed and cannot
  /// be instantiated, so [HaServerException] carries the diagnostic.
  static HaServerException _malformed(
    int statusCode,
    String context,
    Object cause,
  ) => HaServerException(
    statusCode,
    'malformed $context response body ($cause)',
  );
}
