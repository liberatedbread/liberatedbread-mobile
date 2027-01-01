// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:liberated_bread_mobile/core/log.dart';
import 'package:liberated_bread_mobile/services/eufy_cloud_service.dart';
import 'package:liberated_bread_mobile/src/rust/api/eufy_api.dart';

import '../helpers/captured_log.dart';

const _account = 'someone@example.com';
const _accountPassword = 'hunter2-the-account-one';
const _sealed = 'U0VBTEVE'; // base64('SEALED') — any opaque blob will do here.
const _clientPub = '04deadbeef';

/// A stand-in for the Rust ECDH seal, so the test needs no native library. It
/// also lets the test prove the *plaintext* password never leaves: whatever it
/// is, what goes on the wire is [_sealed], which is not it.
Future<EufySealedPassword> _fakeSeal(String password) async =>
    const EufySealedPassword(
      sealedBase64: _sealed,
      clientPublicKeyHex: _clientPub,
    );

/// The follow-on host the sign-in reply points at. HTTPS, so [_httpsBase] keeps
/// the token; a test overrides it with http:// to prove the refusal.
const _apiHost = 'https://make-app.ankermake.com';

/// Stand in for the three calls the route makes, recording every request.
MockClient _eufy({
  List<http.Request>? seen,
  Map<String, Object?>? loginOverride,
  int loginStatus = 200,
  Object? listData,
  Object? dskData,
  int dskStatus = 200,
  String domain = _apiHost,
}) {
  return MockClient((request) async {
    seen?.add(request);
    final path = request.url.path;

    if (path.endsWith('/v2/passport/login')) {
      return http.Response(
        jsonEncode(
          loginOverride ??
              {
                'code': 0,
                'data': {
                  'auth_token': 'auth-tok-123',
                  'user_id': 42,
                  'domain': domain,
                },
              },
        ),
        loginStatus,
      );
    }
    if (path.endsWith('/v1/app/query_fdm_list')) {
      return http.Response(
        jsonEncode({
          'code': 0,
          'data':
              listData ??
              [
                {
                  'station_sn': 'ST-001',
                  'station_name': 'Garage E1',
                  'station_model': 'E1',
                  'sku_number': 'A5400',
                  'secret_key': 'aabbccddeeff00112233445566778899',
                  'p2p_did': 'P2P-XYZ',
                  'p2p_license': 'LICENSE',
                  'p2p_conn': 'INIT-STRING',
                  'app_conn': 'APP-INIT-STRING',
                  'ip_addr': '192.0.2.7',
                },
              ],
        }),
        200,
      );
    }
    if (path.endsWith('/v1/app/equipment/get_dsk_keys')) {
      return http.Response(
        jsonEncode({
          'code': 0,
          'data': {
            'dsk_keys':
                dskData ??
                [
                  {
                    'station_sn': 'ST-001',
                    'dsk_key': 'DSK-ABC',
                    'expiration': 1798761600,
                  },
                ],
          },
        }),
        dskStatus,
      );
    }
    return http.Response('unexpected ${request.url}', 404);
  });
}

void main() {
  group('EufyCloudService.fetchAccount', () {
    test('returns the account and its printers with keys merged', () async {
      final service = EufyCloudService(client: _eufy(), seal: _fakeSeal);

      final account = await service.fetchAccount(
        email: _account,
        password: _accountPassword,
        region: 'US',
      );

      expect(account.userId, '42');
      expect(account.email, _account);
      expect(account.devices, hasLength(1));
      final printer = account.devices.single;
      expect(printer.stationSn, 'ST-001');
      expect(printer.name, 'Garage E1');
      expect(printer.model, 'E1');
      expect(printer.sku, 'A5400');
      expect(printer.secretKey, 'aabbccddeeff00112233445566778899');
      expect(printer.p2pDid, 'P2P-XYZ');
      expect(printer.dskKey, 'DSK-ABC', reason: 'merged from the DSK call');
      expect(printer.dskExpiration, '1798761600');
      // Kept for the day there is no cloud to ask.
      expect(printer.p2pLicense, 'LICENSE');
      expect(printer.p2pConn, 'INIT-STRING');
      expect(printer.appConn, 'APP-INIT-STRING');
      expect(printer.address, '192.0.2.7');
    });

    test('walks login, printer list, then DSK keys, in that order', () async {
      final seen = <http.Request>[];
      final service = EufyCloudService(
        client: _eufy(seen: seen),
        seal: _fakeSeal,
      );

      await service.fetchAccount(
        email: _account,
        password: _accountPassword,
        region: 'US',
      );

      expect(seen.map((r) => r.url.path).toList(), [
        '/v2/passport/login',
        '/v1/app/query_fdm_list',
        '/v1/app/equipment/get_dsk_keys',
      ]);
      // The sign-in mints the token; it must not already carry one.
      expect(seen.first.headers['X-Auth-Token'], isNull);
      // Every follow-on call carries it.
      expect(seen[1].headers['X-Auth-Token'], 'auth-tok-123');
      expect(seen[2].headers['X-Auth-Token'], 'auth-tok-123');
    });

    test(
      'sends the sealed password and client key, never the plaintext',
      () async {
        final seen = <http.Request>[];
        final service = EufyCloudService(
          client: _eufy(seen: seen),
          seal: _fakeSeal,
        );

        await service.fetchAccount(
          email: _account,
          password: _accountPassword,
          region: 'DE',
        );

        final login = jsonDecode(seen.first.body) as Map<String, dynamic>;
        expect(login['email'], _account);
        expect(login['password'], _sealed);
        expect(login['ab'], 'DE');
        expect((login['client_secret_info'] as Map)['public_key'], _clientPub);
        // The one that matters: the real password is in no request body.
        for (final request in seen) {
          expect(
            request.body.contains(_accountPassword),
            isFalse,
            reason: 'the account password must never go on the wire in clear',
          );
        }
      },
    );

    test('a US-group region uses the US host, others the EU host', () {
      expect(
        EufyCloudService.hostForRegion('US'),
        'https://make-app.ankermake.com',
      );
      expect(
        EufyCloudService.hostForRegion('ca'),
        'https://make-app.ankermake.com',
      );
      expect(
        EufyCloudService.hostForRegion('DE'),
        'https://make-app-eu.ankermake.com',
      );
      expect(
        EufyCloudService.hostForRegion('GB'),
        'https://make-app-eu.ankermake.com',
      );
    });

    test('the broker is the one beside the API that answered', () async {
      for (final (api, broker) in [
        ('https://make-app.ankermake.com', 'make-mqtt.ankermake.com'),
        ('https://make-app-eu.ankermake.com', 'make-mqtt-eu.ankermake.com'),
      ]) {
        final account =
            await EufyCloudService(
              client: _eufy(domain: api),
              seal: _fakeSeal,
            ).fetchAccount(
              email: _account,
              password: _accountPassword,
              region: 'US',
            );
        expect(account.broker, broker);
      }
    });

    test("the maker's plastic printers are not UV printers", () {
      for (final (model, sku, uv) in [
        ('E1', 'A5400', true),
        ('V8260', null, true),
        (null, null, true),
        ('V8111', null, false),
        ('AnkerMake M5C', null, false),
        ('V8110', 'V8110J23', false),
      ]) {
        expect(
          EufyDevice(
            stationSn: 'ST',
            secretKey: 'k',
            model: model,
            sku: sku,
          ).isUvPrinter,
          uv,
          reason: '$model $sku',
        );
      }
    });

    test('maps a wrong-password code to a readable message', () async {
      final service = EufyCloudService(
        client: _eufy(
          loginOverride: {'code': 26006, 'message': 'account not exist'},
        ),
        seal: _fakeSeal,
      );
      await expectLater(
        service.fetchAccount(email: _account, password: 'nope', region: 'US'),
        throwsA(
          isA<EufyCloudException>().having(
            (e) => e.message,
            'message',
            contains('did not recognise'),
          ),
        ),
      );
    });

    test(
      'says which client it is when signing in, and then the token does',
      () async {
        final seen = <http.Request>[];
        await EufyCloudService(
          client: _eufy(seen: seen),
          seal: _fakeSeal,
        ).fetchAccount(email: _account, password: _accountPassword);
        expect(seen, hasLength(3));
        expect(seen.first.headers['App_name'], 'anker_make');
        expect(seen.first.headers['Model_type'], 'PC');
        for (final request in seen.skip(1)) {
          expect(request.headers, contains('X-Auth-Token'));
          expect(request.headers, isNot(contains('App_name')));
        }
      },
    );

    test('a refused client is not blamed on the password', () async {
      final service = EufyCloudService(
        client: _eufy(
          loginOverride: {'code': 10000, 'msg': 'Failed to request.'},
        ),
        seal: _fakeSeal,
      );
      await expectLater(
        service.fetchAccount(email: _account, password: _accountPassword),
        throwsA(
          isA<EufyCloudException>().having(
            (e) => e.message,
            'message',
            allOf(
              contains('not about your password'),
              endsWith(': Failed to request.'),
            ),
          ),
        ),
      );
    });

    group('the log', () {
      late List<LogRecord> logged;
      setUp(() => logged = captureLog());
      String text() => logged.text;

      test('describes a failed sign-in, without who it was', () async {
        final service = EufyCloudService(
          client: _eufy(
            loginOverride: {
              'code': 10000,
              'msg': 'Failed to request for $_account.',
              'data': {'captcha_id': 'cap-1'},
            },
          ),
          seal: _fakeSeal,
        );
        await expectLater(
          service.fetchAccount(email: _account, password: _accountPassword),
          throwsA(isA<EufyCloudException>()),
        );
        expect(logged.single.level, LogLevel.warning);
        expect(
          text(),
          allOf(
            contains('$_apiHost/v2/passport/login'),
            contains('http=200 code=10000'),
            contains('Failed to request for <redacted>'),
            contains('data={captcha_id}'),
          ),
        );
        for (final secret in [_account, _accountPassword, _sealed, 'cap-1']) {
          expect(text(), isNot(contains(secret)));
        }
      });

      test('has each step of a good one, and none of the keys', () async {
        await EufyCloudService(
          client: _eufy(),
          seal: _fakeSeal,
        ).fetchAccount(email: _account, password: _accountPassword);
        for (final step in ['sign-in', 'printer list', 'printer keys']) {
          expect(text(), contains('eufyMake $step: POST'));
        }
        expect(logged.where((r) => r.level == LogLevel.warning), isEmpty);
        for (final secret in [
          _account,
          _accountPassword,
          _sealed,
          'auth-tok-123',
          'aabbccddeeff00112233445566778899',
          'DSK-ABC',
          'P2P-XYZ',
          'ST-001',
          'LICENSE',
        ]) {
          expect(text(), isNot(contains(secret)));
        }
      });

      test('says what an answer that is not JSON was', () async {
        final service = EufyCloudService(
          client: MockClient(
            (_) async => http.Response(
              '<html>blocked</html>',
              403,
              headers: {'content-type': 'text/html'},
            ),
          ),
          seal: _fakeSeal,
        );
        await expectLater(
          service.fetchAccount(email: _account, password: _accountPassword),
          throwsA(isA<EufyCloudException>()),
        );
        expect(text(), contains('http=403'));
        expect(text(), contains('type=text/html'));
      });
    });

    group('the emailed code', () {
      const asked = {
        'code': 0,
        'data': {
          'auth_token': 'temporary',
          'user_id': '42',
          'fa_info': {'step': 26052, 'info': ''},
        },
      };

      Future<EufyAccount> signIn(
        MockClient client, {
        String? code,
        String? token,
      }) => EufyCloudService(client: client, seal: _fakeSeal).fetchAccount(
        email: _account,
        password: _accountPassword,
        region: 'de',
        emailedCode: code,
        codeToken: token,
      );

      test('is asked for, and the temporary token used for no more', () async {
        for (final reply in [
          asked,
          {...asked, 'code': 26052},
        ]) {
          final seen = <http.Request>[];
          await expectLater(
            signIn(_eufy(seen: seen, loginOverride: reply)),
            throwsA(
              isA<EufyCodeNeeded>()
                  .having((e) => e.token, 'token', 'temporary')
                  .having((e) => e.message, 'message', contains('emailed')),
            ),
          );
          expect(seen, hasLength(1), reason: 'no printers are listed with it');
          expect(seen.single.headers, isNot(contains('X-Auth-Token')));
        }
      });

      test('goes back with the token it was asked with', () async {
        final seen = <http.Request>[];
        final account = await signIn(
          _eufy(seen: seen),
          code: '123456',
          token: 'temporary',
        );
        expect(account.devices, hasLength(1));
        final login = seen.first;
        expect(jsonDecode(login.body)['verify_code'], '123456');
        expect(login.headers['X-Auth-Token'], 'temporary');
        expect(login.headers['Country'], 'DE');
        for (final later in seen.skip(1)) {
          expect(later.headers['X-Auth-Token'], 'auth-tok-123');
          // md5 of the user id, 42.
          expect(later.headers['Gtoken'], 'a1d0c6e83f027327d8461063f4ac58a6');
        }
      });

      test('can be wrong, or too old', () async {
        for (final (code, token, says) in [
          (26050, 'temporary', 'not the code'),
          (26123, 'temporary', 'not the code'),
          (26051, null, 'expired'),
        ]) {
          await expectLater(
            signIn(
              _eufy(loginOverride: {'code': code, 'msg': 'no'}),
              code: '123456',
              token: 'temporary',
            ),
            throwsA(
              isA<EufyCodeNeeded>()
                  .having((e) => e.token, '$code token', token)
                  .having((e) => e.message, '$code', contains(says)),
            ),
          );
        }
      });

      test('is in no log, nor is its token', () async {
        final logged = captureLog();
        await expectLater(
          signIn(
            _eufy(
              loginOverride: {'code': 26050, 'msg': '123456 for temporary'},
            ),
            code: '123456',
            token: 'temporary',
          ),
          throwsA(isA<EufyCodeNeeded>()),
        );
        expect(logged.text, contains('26050'));
        expect(logged.text, isNot(contains('123456')));
        expect(logged.text, isNot(contains('temporary')));
      });
    });

    test(
      'refuses a non-HTTPS follow-on host, carrying no token to it',
      () async {
        final seen = <http.Request>[];
        final service = EufyCloudService(
          client: _eufy(seen: seen, domain: 'http://make-app.ankermake.com'),
          seal: _fakeSeal,
        );
        await expectLater(
          service.fetchAccount(
            email: _account,
            password: _accountPassword,
            region: 'US',
          ),
          throwsA(isA<EufyCloudException>()),
        );
        // Only the sign-in went out; nothing was sent to the insecure host.
        expect(seen.map((r) => r.url.path).toList(), ['/v2/passport/login']);
      },
    );

    test(
      'a bare host with its port is taken as HTTPS, not as a scheme',
      () async {
        for (final (domain, base) in [
          ('make-app.ankermake.com:443', 'https://make-app.ankermake.com:443'),
          ('make-app.ankermake.com', 'https://make-app.ankermake.com'),
          ('HTTPS://make-app.ankermake.com', 'https://make-app.ankermake.com'),
        ]) {
          final seen = <http.Request>[];
          await EufyCloudService(
            client: _eufy(seen: seen, domain: domain),
            seal: _fakeSeal,
          ).fetchAccount(
            email: _account,
            password: _accountPassword,
            region: 'US',
          );
          final list = seen.firstWhere(
            (r) => r.url.path.endsWith('/v1/app/query_fdm_list'),
          );
          expect(
            Uri.parse(base).replace(path: list.url.path),
            list.url,
            reason: domain,
          );
        }
      },
    );

    test(
      'a TLS handshake that fails is a reachable failure, not raw',
      () async {
        final service = EufyCloudService(
          client: MockClient(
            (_) async =>
                throw const HandshakeException('certificate verify failed'),
          ),
          seal: _fakeSeal,
        );
        await expectLater(
          service.fetchAccount(email: _account, password: _accountPassword),
          throwsA(
            isA<EufyCloudException>().having(
              (e) => e.message,
              'message',
              contains('Could not reach eufyMake'),
            ),
          ),
        );
      },
    );

    test('a printer with no local key is skipped', () async {
      final service = EufyCloudService(
        client: _eufy(
          listData: [
            {'station_sn': 'ST-NOKEY', 'station_name': 'No key'},
            {
              'station_sn': 'ST-001',
              'secret_key': 'aabbccddeeff00112233445566778899',
            },
          ],
        ),
        seal: _fakeSeal,
      );
      final account = await service.fetchAccount(
        email: _account,
        password: _accountPassword,
        region: 'US',
      );
      expect(account.devices.map((d) => d.stationSn), ['ST-001']);
    });

    test('an account with no keyed printers is a clear failure', () async {
      final service = EufyCloudService(
        client: _eufy(listData: const <Object?>[]),
        seal: _fakeSeal,
      );
      await expectLater(
        service.fetchAccount(
          email: _account,
          password: _accountPassword,
          region: 'US',
        ),
        throwsA(
          isA<EufyCloudException>().having(
            (e) => e.message,
            'message',
            contains('no eufyMake printers'),
          ),
        ),
      );
    });

    test('a printer whose DSK is missing keeps its other keys', () async {
      for (final client in [
        _eufy(dskData: const <Object?>[]),
        _eufy(dskStatus: 503),
      ]) {
        final account = await EufyCloudService(client: client, seal: _fakeSeal)
            .fetchAccount(
              email: _account,
              password: _accountPassword,
              region: 'US',
            );
        final printer = account.devices.single;
        expect(printer.secretKey, isNotEmpty);
        expect(printer.p2pDid, 'P2P-XYZ');
        expect(printer.dskKey, isNull);
      }
    });

    test('a printer with no MQTT key keeps its P2P ones', () async {
      final service = EufyCloudService(
        client: _eufy(
          listData: [
            {'station_sn': 'ST-001', 'secret_key': '', 'p2p_did': 'P2P-XYZ'},
            {'station_sn': 'ST-002', 'secret_key': null},
          ],
        ),
        seal: _fakeSeal,
      );
      final account = await service.fetchAccount(
        email: _account,
        password: _accountPassword,
        region: 'US',
      );
      final printer = account.devices.single;
      expect((printer.stationSn, printer.dskKey), ('ST-001', 'DSK-ABC'));
      expect(printer.secretKey, isNull);
    });
  });
}
