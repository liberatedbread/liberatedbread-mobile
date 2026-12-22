// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// Fetching a Casambi network's key, and keeping it. The replies are made up
// after the public clients the specs pin; no real network was read.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:liberated_bread_mobile/services/casambi_cloud_service.dart';
import 'package:liberated_bread_mobile/services/casambi_network_store.dart';

import '../fakes/in_memory_settings_store.dart';

const _uuid = '0a1b2c3d4e5f';
final _low = '1' * 32;
final _high = '2' * 32;

Map<String, Object?> _evolution() => {
  'name': ' Office ',
  'protocolVersion': 11,
  'keyStore': {
    'keys': [
      {'id': 1, 'type': 1, 'role': 1, 'name': 'guest', 'key': _low},
      {'id': 7, 'type': 1, 'role': 3, 'name': 'admin', 'key': _high},
      {'id': 8, 'type': 1, 'role': 3, 'name': 'later', 'key': _low},
      {'id': 9, 'type': 1, 'role': 9, 'name': 'broken', 'key': 'zz'},
    ],
  },
  'units': [
    {'deviceID': 5, 'name': 'Desk', 'address': '0102030405AA', 'type': 9},
    {'deviceID': 6, 'name': '', 'address': '01:02:03:04:05:bb'},
    {'deviceID': 0, 'name': 'nobody'},
  ],
  'grid': {
    'cells': [
      {'type': 2, 'groupID': 3, 'name': 'Kitchen', 'cells': <Object>[]},
      {'type': 1, 'unit': 5},
    ],
  },
  'scenes': [
    {'sceneID': 2, 'name': 'Dinner'},
  ],
};

void main() {
  final asked = <http.Request>[];
  setUp(asked.clear);

  CasambiCloudService service({
    int signIn = 200,
    Object? network,
    Object? id = 'net-1',
  }) => CasambiCloudService(
    client: MockClient((request) async {
      asked.add(request);
      return switch (request.method) {
        'GET' => http.Response(jsonEncode({'id': id}), 200),
        'POST' => http.Response(
          jsonEncode({'session': 'tok', 'network': 'net-1', 'keyID': 7}),
          signIn,
        ),
        _ => http.Response(
          jsonEncode({'status': 'FETCHED', 'network': network ?? _evolution()}),
          200,
        ),
      };
    }),
  );

  Matcher says(String text) => throwsA(
    isA<CasambiAccountException>().having(
      (e) => e.message,
      'message',
      contains(text),
    ),
  );

  test('the three requests, and what is kept of the last', () async {
    final network = await service().fetchNetwork(
      networkId: '0A:1B:2C:3D:4E:5F',
      password: 'hunter2',
    );
    expect(asked.map((r) => '${r.method} ${r.url}'), [
      'GET https://api.casambi.com/network/uuid/$_uuid',
      'POST https://api.casambi.com/network/net-1/session',
      'PUT https://api.casambi.com/network/net-1/',
    ]);
    // The password goes to the one request that needs it.
    expect(asked.where((r) => r.body.contains('hunter2')), [asked[1]]);
    expect(asked[2].headers['X-Casambi-Session'], 'tok');
    expect(jsonDecode(asked[2].body), containsPair('revision', 0));

    expect((network.id, network.name), (_uuid, 'Office'));
    // The most rights, and the first of two that tie.
    expect((network.key, network.keyId), (_high, 7));
    expect(network.targets.map((t) => (t.kind, t.id, t.name)), [
      (CasambiTargetKind.group, 3, 'Kitchen'),
      (CasambiTargetKind.unit, 5, 'Desk'),
      (CasambiTargetKind.unit, 6, 'Light 6'),
      (CasambiTargetKind.scene, 2, 'Dinner'),
    ]);
    expect(network.members, ['0102030405aa', '0102030405bb']);
  });

  test('a Classic network has a visitor key and no number', () {
    final network = CasambiCloudService.parseNetwork(_uuid, {
      'visitorKey': _low,
      'managerKey': _high,
    });
    expect((network.key, network.keyId), (_low, 0));
    expect(network.name, isNull);
    expect(network.targets, isEmpty);
  });

  test('each refusal says what to do about it', () async {
    Future<void> fetch(CasambiCloudService service, [String id = _uuid]) =>
        service.fetchNetwork(networkId: id, password: 'x');

    await expectLater(fetch(service(), 'my network'), says('network ID'));
    expect(asked, isEmpty);
    await expectLater(fetch(service(signIn: 401)), says('that password'));
    await expectLater(fetch(service(signIn: 503)), says('having trouble'));
    await expectLater(fetch(service(network: {'name': 'x'})), says('a key'));
    asked.clear();
    // An id is put into a path, so it has to look like one.
    await expectLater(
      fetch(service(id: '../elsewhere')),
      says('does not understand'),
    );
    expect(asked, hasLength(1));
    await expectLater(
      fetch(
        CasambiCloudService(
          client: MockClient((_) async => throw http.ClientException('down')),
        ),
      ),
      says('Could not reach Casambi'),
    );
  });

  test('a network is found by any of its lights', () async {
    final settings = InMemorySettingsStore({'casambi.old.network': 'not json'});
    final store = CasambiNetworkStore(settings);
    final network = CasambiCloudService.parseNetwork(_uuid, _evolution());
    await store.save(network.withMember('01:02:03:04:05:06'));

    for (final light in ['01:02:03:04:05:06', '01:02:03:04:05:AA']) {
      final found = await store.networkOf(light);
      expect(found?.key, _high);
      expect(found?.targets, network.targets);
    }
    // Where the platform hides addresses, the advertisement says it instead.
    const phoneOnly = 'E621E1F8-C36C-495A-93FC-0C247A3E6E5F';
    expect(await store.networkOf(phoneOnly), isNull);
    expect(await store.join(phoneOnly, 'ffffffffffff'), isFalse);
    expect(await store.join(phoneOnly, _uuid), isTrue);
    expect(await store.join(phoneOnly, _uuid), isFalse);
    final found = await store.networkOf(phoneOnly);
    expect(found?.name, 'Office');

    await store.forget(found!);
    expect(await store.networkOf(phoneOnly), isNull);
    expect(settings.values.keys, ['casambi.old.network']);
  });
}
