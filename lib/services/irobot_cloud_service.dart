// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../core/error_text.dart';
import '../core/log.dart';
import 'roomba_credential_store.dart';

/// Reads a robot's BLID and local password out of iRobot's own API, using the
/// owner's account, and then gets out of the way.
///
/// # Why this exists at all
///
/// It is the route with the fewest steps: sign in, and every robot on the
/// account is ready. The account-free one — hold HOME, send the disclosure
/// probe — is offered beside it and works offline, but it does one robot at a
/// time and does not always complete: dorita980's README says it stopped
/// working on the latest firmware. This is dorita980's
/// `get-roomba-password-cloud`, transcribed.
///
/// # What it is not
///
/// It is not a control path. Nothing about talking to the robot afterwards
/// needs an account, and the credentials this returns are byte-for-byte the
/// ones the local handshake would have produced. Once they are in the keychain
/// the account is never needed again — which matters, because the very next
/// thing the guide tells the owner to do is firewall the robot, and that
/// breaks this route permanently.
///
/// # The account password
///
/// Passed in, used for exactly one request, and never written anywhere: not to
/// the keychain, not to preferences, not to a log. It lives in a parameter for
/// the duration of [fetchCredentials] and is gone when that future completes.
/// `irobot_cloud_service_test.dart` asserts that with a store that fails the
/// test if anything is written to it.
///
/// And that one request is HTTPS or it does not happen. Only
/// [discoveryHost] is known ahead of time; the address the password is posted
/// to comes back from that call, so it is attacker-influenceable in exactly
/// the way a hard-coded URL is not. Every base is checked before it is used
/// and a non-HTTPS one throws — see [_httpsBase].
class IRobotCloudService {
  final http.Client _client;

  /// Where the regional endpoints are discovered. The only host this class
  /// knows without being told; everything else comes back from here.
  static const discoveryHost = 'disc-prod.iot.irobotapi.com';

  /// The country asked for when the directory has no sign-in for the one it
  /// was given.
  ///
  /// Checked live on 2026-12-21: the directory answers any country with 200,
  /// and leaves the `gigya` block out for one iRobot does not serve (CN, or a
  /// typo). Every country it does serve — US, CA, BR, GB, DE, FR, JP, AU — was
  /// handed the same Gigya data centre and the same API base, so the US entry
  /// is the same sign-in, not a different region's.
  static const fallbackCountry = 'US';

  /// The client identifier the login call carries. A constant of the protocol,
  /// taken from dorita980 — the API rejects a request without one.
  static const appId = 'ANDROID-C7FB240E-DF34-42D7-AE4E-A8C17079A294';

  /// Generous, because this runs on someone's phone over their home Wi-Fi and
  /// three sequential round trips to a cloud API is the slowest thing the
  /// adoption wizard does.
  static const timeout = Duration(seconds: 20);

  IRobotCloudService({http.Client? client}) : _client = client ?? http.Client();

  /// Log in once and return every robot on the account.
  ///
  /// [countryCode] is what the endpoint directory is asked for. A country it
  /// has no sign-in for falls back to [fallbackCountry] rather than failing:
  /// it defaults to the phone's locale, which says nothing about where the
  /// iRobot account was opened.
  ///
  /// Throws [IRobotCloudException] with text meant to be shown. The three
  /// failures a user actually hits — wrong password, no robots on the account,
  /// and "you already firewalled it" — read differently on purpose.
  Future<List<RoombaCredentials>> fetchCredentials({
    required String email,
    required String password,
    String countryCode = 'US',
  }) async {
    final endpoints = await _discoverEndpoints(countryCode);
    final assertion = await _gigyaLogin(
      endpoints: endpoints,
      email: email,
      password: password,
    );
    return _robots(endpoints: endpoints, assertion: assertion);
  }

  Future<Map<String, dynamic>> _directory(String countryCode) => _getJson(
    Uri.https(discoveryHost, '/v1/discover/endpoints', {
      'country_code': countryCode,
    }),
    'endpoint discovery',
  );

  Future<_Endpoints> _discoverEndpoints(String countryCode) async {
    var body = await _directory(countryCode);
    if (_firstString(body, const ['gigya', 'api_key']) == null &&
        countryCode != fallbackCountry) {
      Log.hub.info(
        'iRobot has no sign-in for $countryCode; using $fallbackCountry',
      );
      body = await _directory(fallbackCountry);
    }

    final apiKey = _firstString(body, const ['gigya', 'api_key']);
    final gigyaBase = _firstString(body, const ['gigya', 'datacenter_domain']);
    // The iRobot API base is per deployment: `deployments` maps each id to
    // its own block and `current_deployment` names the live one. There is no
    // top-level `httpBase` in the live reply, so reading only that (as this
    // once did) failed every sign-in at this step.
    final deployment = body['current_deployment'];
    final httpBase =
        (deployment is String
            ? _firstString(body, ['deployments', deployment, 'httpBase'])
            : null) ??
        _firstString(body, const ['httpBase']);

    if (apiKey == null || gigyaBase == null || httpBase == null) {
      throw const IRobotCloudException(
        "iRobot's endpoint directory did not return the fields this sign-in "
        'needs. Their API may have changed — try the HOME-button route, or '
        'use dorita980 on a computer.',
      );
    }
    // The directory returns a bare domain for Gigya and a full URL for the
    // iRobot API. Normalising both here keeps the two call sites from each
    // guessing which they were handed.
    return _Endpoints(
      apiKey: apiKey,
      gigyaBase: _httpsBase(_gigyaAccountsHost(gigyaBase), 'sign-in'),
      httpBase: _httpsBase(httpBase, 'robot list'),
    );
  }

  /// Gigya's sign-in host for a data centre: `accounts.` + the domain the
  /// directory names (`us1.gigya.com` → `accounts.us1.gigya.com`). The
  /// directory hands back the bare data-centre domain, and posting the login
  /// to that domain itself reaches no sign-in endpoint. A value that already
  /// names a host or a URL is left alone.
  static String _gigyaAccountsHost(String datacenterDomain) {
    final value = datacenterDomain.trim();
    if (value.contains('://') || value.startsWith('accounts.')) return value;
    return 'accounts.$value';
  }

  /// A base URL from the endpoint directory, normalised, and HTTPS or nothing.
  ///
  /// The directory is a network reply, and its two bases decide where the
  /// account password and then the Gigya assertion are POSTed. This used to
  /// accept whatever came back as long as it began with the four letters
  /// `http`, which is true of `http://` — so a directory reply (or anyone able
  /// to answer as one: a DNS answer, a captive portal, a proxy) could name a
  /// plaintext endpoint and the account password would go to it in the clear,
  /// over the user's own network, with nothing on screen to say so.
  ///
  /// Fails closed instead. HTTPS is not a preference here; it is the only
  /// reason it is acceptable to ask for the password at all, and the
  /// HOME-button route exists for the user who cannot get a good answer from
  /// this one.
  ///
  /// A bare domain — the shape Gigya's `datacenter_domain` has — is still
  /// promoted to `https://`, which is what it always meant.
  static String _httpsBase(String raw, String what) {
    final value = raw.trim();
    final scheme = RegExp(r'^([A-Za-z][A-Za-z0-9+.-]*):').firstMatch(value);
    if (scheme == null) return 'https://$value';
    if (scheme.group(1)!.toLowerCase() == 'https') return value;
    throw IRobotCloudException(
      "iRobot's endpoint directory answered with an insecure address for the "
      '$what ($value). This sign-in sends your iRobot account password, so it '
      'is only ever made over HTTPS — nothing was sent. Use the HOME-button '
      'route instead, which needs no account at all.',
    );
  }

  Future<_GigyaAssertion> _gigyaLogin({
    required _Endpoints endpoints,
    required String email,
    required String password,
  }) async {
    final uri = Uri.parse('${endpoints.gigyaBase}/accounts.login');
    // Belt and braces, at the one line that actually carries the password:
    // [_httpsBase] has already refused a plaintext base, and this refuses a
    // request that reached here over any other route — a later edit to the
    // normalisation, a redirect followed into `http`, an interpolation that
    // produced something Uri parses differently than expected.
    if (uri.scheme != 'https') {
      throw const IRobotCloudException(
        'The iRobot sign-in would not have been encrypted, so your account '
        'password was not sent. Use the HOME-button route instead, which '
        'needs no account at all.',
      );
    }
    final body = await _postForm(uri, {
      'apiKey': endpoints.apiKey,
      'loginID': email,
      // The one place the account password appears. It is not logged, not
      // stored, and not returned; it exists in this map and nowhere else.
      'password': password,
      'targetEnv': 'mobile',
      'format': 'json',
    }, 'iRobot sign-in');

    final errorCode = body['errorCode'];
    if (errorCode is num && errorCode != 0) {
      // Gigya's own message is usually right ("Invalid loginID or password")
      // and is far more useful than anything we could substitute.
      final detail = body['errorMessage'] ?? body['errorDetails'];
      throw IRobotCloudException(
        'iRobot rejected the sign-in${detail == null ? '' : ': $detail'}.',
      );
    }

    final uid = body['UID'];
    final signature = body['UIDSignature'];
    final timestamp = body['signatureTimestamp'];
    if (uid is! String || signature is! String || timestamp == null) {
      throw const IRobotCloudException(
        'iRobot signed you in but did not return the assertion needed to list '
        'your robots.',
      );
    }
    return _GigyaAssertion(
      uid: uid,
      signature: signature,
      timestamp: timestamp.toString(),
    );
  }

  Future<List<RoombaCredentials>> _robots({
    required _Endpoints endpoints,
    required _GigyaAssertion assertion,
  }) async {
    final uri = Uri.parse('${endpoints.httpBase}/v2/login');
    final body = await _postJson(uri, {
      'app_id': appId,
      // Read the account's existing robots; do not claim ownership of
      // anything. Claiming would be a side effect on someone else's account
      // that this app has no business causing.
      'assume_robot_ownership': 0,
      'gigya': {
        'signature': assertion.signature,
        'timestamp': assertion.timestamp,
        'uid': assertion.uid,
      },
    }, 'robot list');

    final robots = body['robots'];
    if (robots is! Map) {
      final detail = _errorDetail(body);
      throw IRobotCloudException(
        'iRobot returned no robots for this account'
        '${detail == null ? '' : ': $detail'}.',
      );
    }

    final found = <RoombaCredentials>[];
    robots.forEach((blid, value) {
      if (value is! Map) return;
      final password = value['password'];
      if (password is! String || password.isEmpty) return;
      found.add(
        RoombaCredentials(
          blid: blid.toString(),
          password: password,
          name: value['name']?.toString(),
          sku: value['sku']?.toString(),
        ),
      );
    });

    if (found.isEmpty) {
      throw IRobotCloudException(
        robots.isEmpty
            ? 'That account has no robots on it. If you have more than one '
                  'iRobot account, try the other one.'
            // The account knows the robot but holds no password for it, so a
            // different account is not the answer.
            : 'That account has no robots with a local password. The 2025 '
                  'models (105, 205, Combo 405) do not have one: they only '
                  'talk to iRobot\'s cloud, and this app cannot control them.',
      );
    }
    // Count only. The BLIDs and passwords are exactly what must never reach a
    // log line.
    Log.hub.info('iRobot account returned ${found.length} robot(s)');
    return found;
  }

  // ── HTTP plumbing ─────────────────────────────────────────────────────────

  Future<Map<String, dynamic>> _getJson(Uri uri, String what) =>
      _send(() => _client.get(uri), uri, what);

  Future<Map<String, dynamic>> _postForm(
    Uri uri,
    Map<String, String> fields,
    String what,
  ) => _send(() => _client.post(uri, body: fields), uri, what);

  Future<Map<String, dynamic>> _postJson(
    Uri uri,
    Map<String, Object?> body,
    String what,
  ) => _send(
    () => _client.post(
      uri,
      headers: const {'Content-Type': 'application/json'},
      body: jsonEncode(body),
    ),
    uri,
    what,
  );

  Future<Map<String, dynamic>> _send(
    Future<http.Response> Function() request,
    Uri uri,
    String what,
  ) async {
    final http.Response response;
    try {
      response = await request().timeout(timeout);
    } on SocketException catch (e) {
      // The likeliest cause by far, and worth naming: the guide tells people
      // to firewall the robot, and someone who did that first lands here.
      throw IRobotCloudException(
        'Could not reach iRobot for the $what (${e.message}). If you have '
        'already blocked this network from iRobot, that block is why — the '
        'HOME-button route still works offline.',
      );
    } on TimeoutException {
      throw IRobotCloudException(
        'iRobot did not answer the $what within ${timeout.inSeconds}s.',
      );
    } on http.ClientException catch (e) {
      throw IRobotCloudException('The $what failed: ${e.message}');
    }

    if (response.statusCode >= 400) {
      // The robot-list call reports a refusal as HTTP 500 with the reason in
      // a JSON body ("Invalid Login Signature"), so the status alone reads as
      // iRobot being down when it is not.
      final detail = _errorDetailIn(response.body);
      throw IRobotCloudException(
        'iRobot answered the $what with HTTP ${response.statusCode}'
        '${detail == null ? '' : ': $detail'}.',
      );
    }
    final Object? decoded;
    try {
      decoded = jsonDecode(response.body);
    } on FormatException {
      throw IRobotCloudException("iRobot's $what reply was not JSON.");
    }
    if (decoded is! Map<String, dynamic>) {
      throw IRobotCloudException(
        "iRobot's $what reply was not the object this expects.",
      );
    }
    return decoded;
  }

  /// iRobot's own words for a failure, from an `errorMessage` field, or null
  /// when the reply carries none. Capped, because it goes on screen.
  static String? _errorDetail(Map<Object?, Object?> body) {
    final message = body['errorMessage'];
    if (message is! String || message.trim().isEmpty) return null;
    final text = message.trim();
    return text.length <= 200 ? text : '${text.substring(0, 200)}…';
  }

  static String? _errorDetailIn(String body) {
    try {
      final decoded = jsonDecode(body);
      return decoded is Map ? _errorDetail(decoded) : null;
    } on FormatException {
      return null;
    }
  }

  /// Read a string from a nested path, tolerating either a nested object or a
  /// flattened key. The endpoint directory has been seen both ways across
  /// regions, and a client that only knows one shape fails in exactly one
  /// country.
  static String? _firstString(Map<String, dynamic> body, List<String> path) {
    Object? cursor = body;
    for (final key in path) {
      if (cursor is! Map) return null;
      cursor = cursor[key];
    }
    if (cursor is String && cursor.isNotEmpty) return cursor;
    // Flattened fallback: the last path segment at the top level.
    final flat = body[path.last];
    return flat is String && flat.isNotEmpty ? flat : null;
  }

  void close() => _client.close();
}

class _Endpoints {
  final String apiKey;
  final String gigyaBase;
  final String httpBase;
  const _Endpoints({
    required this.apiKey,
    required this.gigyaBase,
    required this.httpBase,
  });
}

class _GigyaAssertion {
  final String uid;
  final String signature;
  final String timestamp;
  const _GigyaAssertion({
    required this.uid,
    required this.signature,
    required this.timestamp,
  });
}

/// A failure in the account route, with a message meant to be shown as-is.
class IRobotCloudException implements UserFacingException {
  @override
  final String message;
  const IRobotCloudException(this.message);
  @override
  String toString() => message;
}
