// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart' show md5;
import 'package:http/http.dart' as http;

import '../core/error_text.dart';
import '../core/ha_url.dart' show isPrivateIpv4;
import '../core/log.dart';
import '../src/rust/api/eufy_api.dart';
import 'pppp_link.dart' show p2pIdForLog;

/// Signs in to a eufyMake / AnkerMake (Anker "passport") account and reads back
/// each printer's local keys, then gets out of the way.
///
/// # Why this exists
///
/// A eufyMake E1 is driven through its maker's MQTT broker, or over a P2P
/// tunnel on the local network, but the keys to both are only handed out by
/// the cloud, once, to a signed-in account. This is that one sign-in: after
/// it, the keys are on the device and the account is not needed again. It
/// mirrors the iRobot route next door — the shape is the same, only the vendor
/// and the crypto differ.
///
/// It keeps everything the reply has on P2P, used yet or not. The day it is
/// needed is the day this cloud cannot be asked.
///
/// # The account password
///
/// Sealed and sent, never stored. The sealing is an ECDH-P256 exchange against
/// a fixed, app-embedded server key (done in Rust, where the curve lives — see
/// `rust/src/api/eufy_api.rs`); the plaintext password exists in a parameter
/// for the length of [fetchAccount] and nowhere else. `eufy_cloud_service_test`
/// asserts, with a store that fails on any write, that nothing is persisted.
///
/// # HTTPS
///
/// The two fixed regional hosts are HTTPS constants. The follow-on host comes
/// back from the sign-in (`data.domain`), so it is attacker-influenceable the
/// way a hard-coded URL is not — [_httpsBase] refuses a non-HTTPS one rather
/// than carrying the auth token to it in the clear.
class EufyCloudService {
  final http.Client _client;
  final EufyPasswordSealer _seal;

  EufyCloudService({http.Client? client, EufyPasswordSealer? seal})
    : _client = client ?? http.Client(),
      _seal = seal ?? ((password) => sealEufyPassword(password: password));

  /// US-group regions share one host; everything else is served from the EU
  /// host. From the spec's region table (device-specs eufymake-e1.yaml).
  static const _usGroup = {
    'US',
    'CA',
    'MX',
    'BR',
    'AR',
    'CU',
    'BS',
    'AU',
    'NZ',
  };
  static const _usHost = 'https://make-app.ankermake.com';
  static const _euHost = 'https://make-app-eu.ankermake.com';

  static const timeout = Duration(seconds: 20);

  /// Which client this is, for the sign-in. Without both of these the server
  /// answers any sign-in at all with code 10000, "Failed to request.", before
  /// it looks at the account. Tried against it on 2026-12-28 with an account
  /// that does not exist: with them the answer is the one for a wrong password.
  static const _clientHeaders = {'App_name': 'anker_make', 'Model_type': 'PC'};

  /// The MQTT broker beside [apiHost]: the one for US accounts, or the EU's.
  static String brokerFor(String apiHost) => apiHost.contains('-eu.')
      ? 'make-mqtt-eu.ankermake.com'
      : 'make-mqtt.ankermake.com';

  /// The regional sign-in host for a two-letter [region] code.
  static String hostForRegion(String region) =>
      _usGroup.contains(region.toUpperCase()) ? _usHost : _euHost;

  /// Sign in and return the account's printers with their local keys.
  ///
  /// Throws [EufyCloudException] with text meant to be shown. When that is an
  /// [EufyCodeNeeded], eufyMake has emailed the owner a code: call this again
  /// with it as [emailedCode], and with that exception's token as [codeToken].
  Future<EufyAccount> fetchAccount({
    required String email,
    required String password,
    String region = 'US',
    String? emailedCode,
    String? codeToken,
  }) async {
    final host = hostForRegion(region);
    final sealed = await _seal(password);
    final session = await _login(
      host: host,
      email: email,
      sealed: sealed,
      region: region.toUpperCase(),
      emailedCode: emailedCode,
      codeToken: codeToken,
    );
    final devices = await _devices(session);
    return EufyAccount(
      userId: session.userId,
      email: email,
      broker: brokerFor(session.apiHost),
      devices: devices,
    );
  }

  Future<_Session> _login({
    required String host,
    required String email,
    required EufySealedPassword sealed,
    required String region,
    required String? emailedCode,
    required String? codeToken,
  }) async {
    final body = await _postJson(
      Uri.parse('$host/v2/passport/login'),
      {
        'email': email,
        // The sealed password: base64(AES-CBC(ECDH key, password)). The
        // plaintext is never in this map.
        'password': sealed.sealedBase64,
        'client_secret_info': {'public_key': sealed.clientPublicKeyHex},
        'ab': region,
        'login_id': '',
        'verify_code': emailedCode ?? '',
        'time_zone': 'UTC',
      },
      'sign-in',
      headers: {
        ..._clientHeaders,
        // This is the call that mints the token. There is one before that only
        // to say which emailed code is being answered.
        if (codeToken != null) ...{
          'X-Auth-Token': codeToken,
          'Country': region,
        },
      },
      secrets: [email, ?emailedCode, ?codeToken],
    );
    final data = body['data'];
    final token = data is Map ? _text(data['auth_token']) : null;

    final code = body['code'];
    switch (code) {
      case 26052:
        throw EufyCodeNeeded(_codeSent, token: token ?? codeToken);
      case 26050 || 26123:
        throw EufyCodeNeeded(
          'That is not the code eufyMake emailed. Check it and try again, or '
          'leave the code empty to be sent a new one.',
          token: codeToken,
        );
      case 26051:
        throw const EufyCodeNeeded(
          'That code has expired. Leave it empty and sign in again to be sent '
          'a new one.',
          token: null,
        );
      case final num code when code != 0:
        throw EufyCloudException(_loginCodeMessage(code.toInt(), body));
    }

    if (data is! Map) {
      throw const EufyCloudException(
        'eufyMake signed in but returned nothing this could read.',
      );
    }
    // Code 0 and not signed in: the token here is only for sending the emailed
    // code back with. A device eufyMake trusts skips this.
    final fa = data['fa_info'];
    if (fa is Map && fa['step'] != null && fa['step'] != 0) {
      Log.hub.info('eufyMake wants the emailed code (step ${fa['step']})');
      throw EufyCodeNeeded(_codeSent, token: token);
    }

    final userId = data['user_id'];
    if (token == null || userId == null) {
      throw const EufyCloudException(
        'eufyMake signed in but did not return the token needed to list your '
        'printers.',
      );
    }
    // The account's assigned host for the follow-on calls, HTTPS or nothing;
    // falls back to the regional sign-in host when the reply names none.
    final domain = data['domain'];
    final apiHost = (domain is String && domain.trim().isNotEmpty)
        ? _httpsBase(domain.trim())
        : host;
    return _Session(
      apiHost: apiHost,
      authToken: token,
      userId: userId.toString(),
    );
  }

  Future<List<EufyDevice>> _devices(_Session session) async {
    final listBody = await _postJson(
      Uri.parse('${session.apiHost}/v1/app/query_fdm_list'),
      {
        'device_sn': '',
        'num': 100,
        'orderby': '',
        'page': 0,
        'station_sn': '',
        'time_zone': 'UTC',
      },
      'printer list',
      headers: session.headers,
      secrets: session.secrets,
    );
    final list = listBody['data'];
    if (list is! List) {
      final detail = _errorDetail(listBody);
      throw EufyCloudException(
        'eufyMake returned no printers for this account'
        '${detail == null ? '' : ': $detail'}.',
      );
    }

    // With either way to it: its MQTT key, or its P2P id.
    final machines = <String, Map<Object?, Object?>>{
      for (final entry in list)
        if (entry case {'station_sn': final Object sn} when '$sn'.isNotEmpty)
          if (_text(entry['secret_key']) != null ||
              _text(entry['p2p_did']) != null)
            '$sn': entry,
    };
    if (machines.isEmpty) {
      throw const EufyCloudException(
        'That account has no eufyMake printers with a local key on it. If you '
        'have more than one account, try the other one.',
      );
    }

    final dsks = await _dskKeys(session, machines.keys.toList());

    final devices = [
      for (final MapEntry(key: sn, value: machine) in machines.entries)
        EufyDevice(
          stationSn: sn,
          name: machine['station_name']?.toString(),
          model: machine['station_model']?.toString(),
          sku: machine['sku_number']?.toString(),
          secretKey: _text(machine['secret_key']),
          dskKey: dsks[sn]?.key,
          dskExpiration: dsks[sn]?.expiration,
          p2pDid: _text(machine['p2p_did']),
          p2pLicense: machine['p2p_license']?.toString(),
          p2pConn: machine['p2p_conn']?.toString(),
          appConn: machine['app_conn']?.toString(),
          address: machine['ip_addr']?.toString(),
        ),
    ];
    // The keys are exactly what must never reach a log line: only which came.
    Log.hub.info('eufyMake account returned ${devices.length} printer(s)');
    for (final device in devices) {
      final address = device.address;
      final p2pId = device.p2pDid;
      Log.hub.debug(
        'eufyMake printer: ${logFields({'model': device.model, 'uv': device.isUvPrinter, 'mqttKey': redact(device.secretKey), 'p2pKey': redact(device.dskKey), 'p2pId': p2pId == null ? null : p2pIdForLog(p2pId), 'address': address == null || isPrivateIpv4(address) ? address : '<not a local one>', 'fields': _fieldNames(machines[device.stationSn])})}',
      );
    }
    if (machines.length < list.length) {
      Log.hub.debug(
        'eufyMake listed ${list.length - machines.length} more, with no serial '
        'number or no key',
      );
    }
    return devices;
  }

  /// The per-printer P2P login keys (DSK), by station serial. A printer has
  /// none when the reply omits it, or when there is no reply, rather than the
  /// whole sign-in failing: its MQTT key and P2P id are still worth saving.
  Future<Map<String, ({String key, String? expiration})>> _dskKeys(
    _Session session,
    List<String> stationSns,
  ) async {
    final Map<String, dynamic> body;
    try {
      body = await _postJson(
        Uri.parse('${session.apiHost}/v1/app/equipment/get_dsk_keys'),
        {'station_sns': stationSns, 'invalid_dsks': <String, Object?>{}},
        'printer keys',
        headers: session.headers,
        secrets: session.secrets,
      );
    } on EufyCloudException catch (e) {
      Log.hub.warning('eufyMake sent no P2P keys', error: e);
      return const {};
    }
    final data = body['data'];
    final keys = data is Map ? data['dsk_keys'] : null;
    return {
      if (keys is List)
        for (final entry in keys)
          if (entry case {
            'station_sn': final Object sn,
            'dsk_key': final String key,
          } when key.isNotEmpty)
            '$sn': (key: key, expiration: _text(entry['expiration'])),
    };
  }

  /// [value] as text, or null when there is nothing in it.
  static String? _text(Object? value) {
    final text = value?.toString() ?? '';
    return text.isEmpty ? null : text;
  }

  static const _codeSent =
      'eufyMake has emailed you a code. Enter it below and sign in again.';

  String _loginCodeMessage(int code, Map<String, dynamic> body) {
    final detail = _errorDetail(body);
    final suffix = detail == null ? '' : ': $detail';
    return switch (code) {
      26006 ||
      26108 ||
      26156 => 'eufyMake did not recognise that email and password$suffix.',
      100032 || 100033 =>
        'eufyMake wants a captcha solved, which this app cannot show yet. Sign '
            'in once in the eufyMake app, then try here again$suffix.',
      26015 || 26105 =>
        'That eufyMake account is not activated yet — open the email eufyMake '
            'sent when it was created$suffix.',
      26084 => 'eufyMake has locked that account$suffix.',
      100023 =>
        'eufyMake says that is too many tries. Wait a while before the next '
            'one$suffix.',
      10000 =>
        'eufyMake turned this app away before looking at the account (code '
            '10000), so this is not about your password. Its sign-in has '
            'probably changed$suffix.',
      _ => 'eufyMake rejected the sign-in (code $code)$suffix.',
    };
  }

  // ── HTTP plumbing ─────────────────────────────────────────────────────────

  /// POST [body] and return the JSON object that comes back.
  ///
  /// Every exchange is logged: where it went, how long it took, and what the
  /// reply was. A reply is described and never quoted, since a good one is made
  /// of keys: its `code`, the server's own message, and the NAMES of its
  /// fields. [secrets] are masked in that message, in case it repeats one.
  Future<Map<String, dynamic>> _postJson(
    Uri uri,
    Map<String, Object?> body,
    String what, {
    required Map<String, String> headers,
    List<String> secrets = const [],
  }) async {
    final watch = Stopwatch()..start();
    void log(String outcome, {bool failed = false}) {
      final line = redactAll(
        'eufyMake $what: POST ${logSafeUrl(uri)} $outcome '
        'after ${formatElapsed(watch.elapsed)}',
        secrets,
      );
      failed ? Log.hub.warning(line) : Log.hub.debug(line);
    }

    final http.Response response;
    try {
      response = await _client
          .post(
            uri,
            headers: {'Content-Type': 'application/json', ...headers},
            body: jsonEncode(body),
          )
          .timeout(timeout);
    } on SocketException catch (e) {
      log('could not connect: ${e.message} (${e.osError})', failed: true);
      throw EufyCloudException(
        'Could not reach eufyMake for the $what (${e.message}). If you have '
        'already blocked this network from the internet, that block is why.',
      );
    } on IOException catch (e) {
      // A failed TLS handshake is not wrapped by package:http.
      log('could not connect: $e', failed: true);
      throw EufyCloudException('Could not reach eufyMake for the $what ($e).');
    } on TimeoutException {
      log('got no answer', failed: true);
      throw EufyCloudException(
        'eufyMake did not answer the $what within ${timeout.inSeconds}s.',
      );
    } on http.ClientException catch (e) {
      log('failed: ${e.message}', failed: true);
      throw EufyCloudException('The $what failed: ${e.message}');
    }

    Object? decoded;
    try {
      decoded = jsonDecode(response.body);
    } on FormatException {
      // Described below by what it is instead.
    }
    final reply = decoded is Map<String, dynamic> ? decoded : null;
    final code = reply?['code'];
    log(
      'answered ${logFields({'http': response.statusCode, 'code': code, 'message': reply == null ? null : _errorDetail(reply), 'fields': _fieldNames(reply), 'data': _fieldNames(reply?['data']), 'type': response.headers['content-type'], 'bytes': response.bodyBytes.length})}',
      failed: response.statusCode >= 400 || reply == null || code != 0,
    );

    if (response.statusCode >= 400) {
      final detail = decoded is Map ? _errorDetail(decoded) : null;
      throw EufyCloudException(
        'eufyMake answered the $what with HTTP ${response.statusCode}'
        '${detail == null ? '' : ': $detail'}.',
      );
    }
    if (decoded == null) {
      throw EufyCloudException("eufyMake's $what reply was not JSON.");
    }
    if (reply == null) {
      throw EufyCloudException(
        "eufyMake's $what reply was not the object this expects.",
      );
    }
    return reply;
  }

  /// What is in [value], with nothing it says: the names of an object's
  /// fields, or how long a list is.
  static String? _fieldNames(Object? value) => switch (value) {
    null => null,
    final Map<Object?, Object?> map => '{${map.keys.join(',')}}',
    final List<Object?> list => '[${list.length}]',
    _ => value.runtimeType.toString(),
  };

  /// A base URL from the sign-in reply, HTTPS or nothing. The auth token rides
  /// on every follow-on request, so a plaintext host would leak it.
  static String _httpsBase(String raw) {
    final value = raw.trim();
    // `://` and not a bare colon: `make-app.ankermake.com:443` is a host
    // with its port, not a URL of scheme `make-app.ankermake.com`.
    final scheme = RegExp(r'^([A-Za-z][A-Za-z0-9+.-]*)://').firstMatch(value);
    if (scheme == null) return 'https://$value';
    if (scheme.group(1)!.toLowerCase() == 'https') return value;
    throw EufyCloudException(
      'eufyMake answered with an insecure address ($value). Your sign-in '
      'token rides on the next request, so it is only ever sent over HTTPS — '
      'nothing was sent.',
    );
  }

  /// eufyMake's own words for a failure, capped because it goes on screen.
  static String? _errorDetail(Map<Object?, Object?> body) {
    final message = body['message'] ?? body['msg'];
    if (message is! String || message.trim().isEmpty) return null;
    // Its own full stop too: this goes in the middle of a sentence.
    final text = message.trim().replaceFirst(RegExp(r'\.+$'), '');
    if (text.isEmpty) return null;
    return text.length <= 200 ? text : '${text.substring(0, 200)}…';
  }

  void close() => _client.close();
}

/// The callable that seals an account password for the sign-in. Defaults to the
/// Rust [sealEufyPassword]; injected in tests so they need no native library.
typedef EufyPasswordSealer =
    Future<EufySealedPassword> Function(String password);

/// The sign-in waits for the code eufyMake emailed. [token] says which one, and
/// goes back with it; null when only a new code will do.
class EufyCodeNeeded extends EufyCloudException {
  final String? token;
  const EufyCodeNeeded(super.message, {required this.token});
}

class _Session {
  final String apiHost;
  final String authToken;
  final String userId;
  const _Session({
    required this.apiHost,
    required this.authToken,
    required this.userId,
  });

  /// What a request made as this account carries: the two a client that is
  /// known to work sends.
  Map<String, String> get headers => {
    'X-Auth-Token': authToken,
    'Gtoken': md5.convert(utf8.encode(userId)).toString(),
  };

  List<String> get secrets => headers.values.toList();
}

/// One printer on the account, with the keys that drive it after sign-in.
/// They are passwords, not ids: whoever has them has the printer. The account
/// can roll them, and [dskKey] expires.
class EufyDevice {
  /// The printer's station serial — its stable identity and store key.
  final String stationSn;
  final String? name;
  final String? model;
  final String? sku;

  /// The MQTT payload key (AES-CBC under a fixed IV), per printer. Hex. Only
  /// the way through the cloud needs it.
  final String? secretKey;

  /// The ThroughTek P2P login key (DSK), when the account handed one back.
  final String? dskKey;

  /// When [dskKey] expires, as the cloud put it. The spec does not say in what
  /// unit, so it is kept and not acted on.
  final String? dskExpiration;

  /// The ThroughTek P2P device id.
  final String? p2pDid;

  /// What the P2P stack is started with, as the cloud gave it. Nothing here
  /// needs these on a local network so far, and only the cloud has them.
  final String? p2pLicense;
  final String? p2pConn;
  final String? appConn;

  /// Its address on its own network when it was last heard from, by the cloud
  /// or by this app.
  final String? address;

  const EufyDevice({
    required this.stationSn,
    this.secretKey,
    this.name,
    this.model,
    this.sku,
    this.dskKey,
    this.dskExpiration,
    this.p2pDid,
    this.p2pLicense,
    this.p2pConn,
    this.appConn,
    this.address,
  });

  /// Whether this is a UV printer. The same account holds the maker's plastic
  /// printers, the AnkerMake M5 and M5C, whose models are V8111 and V8110.
  /// Anything not known to be one of those counts, so that an E1 under a name
  /// not seen here is not left out.
  bool get isUvPrinter =>
      !RegExp('M5|V811', caseSensitive: false).hasMatch('$model $sku');
}

/// The whole of what a sign-in yields: the account id, the email the MQTT
/// broker is logged in to with, and the printers.
class EufyAccount {
  /// MQTT username is `eufy_` + this.
  final String userId;

  /// MQTT password is the account email.
  final String email;

  /// The host of the MQTT broker for this account's part of the world.
  final String broker;
  final List<EufyDevice> devices;
  const EufyAccount({
    required this.userId,
    required this.email,
    required this.broker,
    required this.devices,
  });
}

/// A failure in the eufyMake sign-in, with a message meant to be shown as-is.
class EufyCloudException extends MessageException {
  const EufyCloudException(super.message);
}
