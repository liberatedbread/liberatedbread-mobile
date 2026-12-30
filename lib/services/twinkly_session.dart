// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:convert';
import 'dart:math';

import 'package:clock/clock.dart';

import 'http_control_service.dart';
import 'json_fields.dart';
import 'spec_codec.dart' show HttpHeaderDto, HttpRequestDto;

/// The login a Twinkly wants before it takes a command: a random challenge
/// for a token, which goes on every request after it and lasts a few hours.
///
/// Only one token is live at a time, so another app logging in ends this one.
/// That is a refusal to log in again after, not one to report.
class TwinklySession {
  /// What the core calls this login
  /// (`NetworkCapabilitiesDto.signedSession`).
  static const signedSession = 'xled';

  static const _root = '/xled/v1';
  static const _tokenHeader = 'X-Auth-Token';

  /// How long before the token's stated end to stop using it.
  static const _margin = Duration(minutes: 1);

  /// How long a token lasts where the reply does not say.
  static const _usualSeconds = 14400;

  /// Puts one request on the wire and answers the reply's body.
  final Future<String> Function(HttpRequestDto request) _send;

  _Token? _token;
  Future<_Token>? _loggingIn;

  TwinklySession(this._send);

  Future<String> send(HttpRequestDto request) async {
    final reply = await _authorised(request);
    // Setting the colour does not show it while the lights play something
    // else.
    if (request.method == 'POST' && request.path == '$_root/led/color') {
      await _authorised(_post('led/mode', {'mode': 'color'}));
    }
    return reply;
  }

  Future<String> _authorised(HttpRequestDto request) async {
    if (!request.path.startsWith('$_root/') ||
        request.path == '$_root/login' ||
        request.path == '$_root/gestalt') {
      return _checked(request);
    }
    final token = await _live();
    try {
      return await _checked(request, token.value);
    } on ControlRefusedException {
      // Unless another request has already replaced it.
      if (identical(_token, token)) _token = null;
      return _checked(request, (await _live()).value);
    }
  }

  Future<_Token> _live() async {
    final held = _token;
    if (held != null && clock.now().isBefore(held.until)) return held;
    return _loggingIn ??= _login().whenComplete(() => _loggingIn = null);
  }

  Future<_Token> _login() async {
    final random = Random.secure();
    final challenge = [for (var i = 0; i < 32; i++) random.nextInt(256)];
    final reply = tryJsonObject(
      await _checked(_post('login', {'challenge': base64.encode(challenge)})),
    );
    final value = jsonAt(reply, 'authentication_token');
    final answer = jsonAt(reply, 'challenge-response');
    if (value == null || answer == null) {
      throw const HttpControlException('the login answered no token');
    }
    await _checked(_post('verify', {'challenge-response': answer}), value);
    final seconds = int.tryParse(
      jsonAt(reply, 'authentication_token_expires_in') ?? '',
    );
    return _token = _Token(
      value,
      clock.now().add(Duration(seconds: seconds ?? _usualSeconds) - _margin),
    );
  }

  static HttpRequestDto _post(String path, Map<String, String> body) =>
      HttpRequestDto(
        method: 'POST',
        path: '$_root/$path',
        body: jsonEncode(body),
      );

  /// Send [request], under [token] when there is one, and hold the reply to
  /// its own verdict: the HTTP status is 200 for a request it turned down.
  Future<String> _checked(HttpRequestDto request, [String? token]) async {
    final reply = await _send(
      token == null
          ? request
          : HttpRequestDto(
              method: request.method,
              path: request.path,
              body: request.body,
              scheme: request.scheme,
              headers: [
                ...request.headers,
                HttpHeaderDto(name: _tokenHeader, value: token),
              ],
              pathFallback: request.pathFallback,
            ),
    );
    final code = jsonAt(tryJsonObject(reply), 'code');
    if (code != null && code != '1000') {
      throw HttpControlException('${request.path} answered code $code');
    }
    return reply;
  }
}

class _Token {
  final String value;
  final DateTime until;

  const _Token(this.value, this.until);
}
