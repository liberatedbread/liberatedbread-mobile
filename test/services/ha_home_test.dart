// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';
import 'dart:convert';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/services/ha_api_client.dart';
import 'package:liberated_bread_mobile/services/ha_home.dart';
import 'package:liberated_bread_mobile/services/ha_link.dart';
import 'package:liberated_bread_mobile/services/ws_control_service.dart';

import '../fakes/fake_home_assistant.dart';
import '../fakes/scripted_ws_socket.dart';

void main() {
  late FakeHomeAssistant ha;
  setUp(
    () =>
        ha = FakeHomeAssistant()
          ..states['light.bed'] = ('off', {'friendly_name': 'Bed'}),
  );

  Future<HaLink> open({String baseUrl = 'http://ha:8123', String? token}) =>
      HaLink.open(
        baseUrl: baseUrl,
        token: token ?? ha.token,
        connect: ha.connect,
      );

  group('HaLink', () {
    test('is as secure as the address it is given', () async {
      await open();
      await open(baseUrl: 'https://ha.example/sub');
      expect(ha.urls, [
        'ws://ha:8123/api/websocket',
        'wss://ha.example/sub/api/websocket',
      ]);
    });

    test('a refused token says so and hangs up', () async {
      await expectLater(open(token: 'no'), throwsA(isA<HaAuthException>()));
      expect(ha.socket.closed, isTrue);
    });

    test('a failure to connect is a network failure', () async {
      ha.unreachable = const WsConnectionException('refused');
      await expectLater(open(), throwsA(isA<HaNetworkException>()));
      ha.unreachable = const WsLocalNetworkDeniedException();
      await expectLater(open(), throwsA(isA<HaLocalNetworkDeniedException>()));
    });

    test('a server that never signs us in is given up on', () {
      fakeAsync((async) {
        final silent = ScriptedWsSocket();
        Object? error;
        HaLink.open(
          baseUrl: 'http://ha',
          token: 't',
          connect: (_, _) async => silent,
        ).then<void>((_) {}, onError: (Object e) => error = e);
        async.elapse(const Duration(seconds: 11));
        expect(error, isA<HaNetworkException>());
        expect(silent.closed, isTrue);
      });
    });

    test('lists entities, and one failing list fails as itself', () async {
      final link = await open();
      expect((await link.entities()).single.id, 'light.bed');
      ha.refusals['config/area_registry/list'] = {
        'code': 'unauthorized',
        'message': 'Unauthorized',
      };
      await expectLater(
        link.entities(),
        throwsA(
          isA<HaCommandException>().having(
            (e) => e.code,
            'code',
            'unauthorized',
          ),
        ),
      );
    });

    test('a call carries its data and target, once', () async {
      final link = await open();
      await link.callService(
        'light.bed',
        'light.turn_on',
        data: {'brightness_pct': 40},
      );
      expect(ha.calls.single, {
        'id': 1,
        'type': 'call_service',
        'domain': 'light',
        'service': 'turn_on',
        'service_data': {'brightness_pct': 40},
        'target': {'entity_id': 'light.bed'},
      });
    });

    test('a connection lost mid-call fails the call', () async {
      final quiet = ScriptedWsSocket()..send(jsonEncode({'type': 'auth_ok'}));
      final link = await HaLink.open(
        baseUrl: 'http://ha',
        token: 't',
        connect: (_, _) async => quiet,
      );
      final call = expectLater(
        link.callService('light.bed', 'light.turn_on'),
        throwsA(isA<HaNetworkException>()),
      );
      await quiet.hangUp();
      await call;
      await link.done;
    });

    test('nonsense on the wire is ignored', () async {
      final link = await open();
      for (final frame in ['{', '[]', '{"type":"result","id":99}', 'null']) {
        ha.socket.send(frame);
      }
      expect(await link.entities(), hasLength(1));
    });
  });

  group('HaHome', () {
    HaHome home({Set<String> ids = const {'light.bed'}}) {
      final home = HaHome(ids: ids, open: open);
      addTearDown(home.dispose);
      return home;
    }

    test('with nothing chosen never connects', () async {
      home(ids: const {}).start();
      await pumpEventQueue();
      expect(ha.urls, isEmpty);
    });

    test('follows the states it was asked for', () async {
      final h = home(ids: {'light.bed', 'light.gone'})..start();
      await pumpEventQueue();
      expect(h.live, isTrue);
      expect(h.states.keys, ['light.bed']);
      ha.change('light.bed', 'on', plus: {'brightness': 128});
      await pumpEventQueue();
      expect(h.states['light.bed']!.state, 'on');
      expect(h.states['light.bed']!.friendlyName, 'Bed');
    });

    test('keeps what it knew when the connection goes, and comes back', () {
      fakeAsync((async) {
        final h = HaHome(ids: {'light.bed'}, open: open)..start();
        async.flushMicrotasks();
        expect(h.live, isTrue);
        ha.unreachable = const WsConnectionException('gone');
        unawaited(ha.socket.hangUp());
        async.flushMicrotasks();
        expect(h.live, isFalse);
        expect(h.error, isA<HaNetworkException>());
        expect(h.states['light.bed']!.state, 'off');

        // 2 s, 5 s, 15 s: three tries, not one a second.
        async.elapse(const Duration(seconds: 23));
        expect(ha.urls, hasLength(4));
        ha.unreachable = null;
        async.elapse(const Duration(seconds: 60));
        expect(h.live, isTrue);
        expect(h.error, isNull);
        h.dispose();
        async.flushMicrotasks();
      });
    });

    test('does not keep trying a refused token', () {
      fakeAsync((async) {
        final h = HaHome(
          ids: {'light.bed'},
          open: () => open(token: 'old'),
        )..start();
        async.elapse(const Duration(hours: 1));
        expect(ha.urls, hasLength(1));
        expect(h.error, isA<HaAuthException>());
        h.retryNow();
        async.elapse(const Duration(hours: 1));
        expect(ha.urls, hasLength(2));
        h.dispose();
      });
    });

    test('stop lets go for good, start takes it up again', () {
      fakeAsync((async) {
        final h = HaHome(ids: {'light.bed'}, open: open)..start();
        async.flushMicrotasks();
        h.stop();
        async.elapse(const Duration(hours: 1));
        expect(ha.socket.closed, isTrue);
        expect(ha.sockets, hasLength(1));
        expect(h.error, isNull);
        h.start();
        async.flushMicrotasks();
        expect(h.live, isTrue);
        h.dispose();
      });
    });

    test('stopped and started while still connecting ends up connected', () {
      fakeAsync((async) {
        final h = HaHome(ids: {'light.bed'}, open: open)
          ..start()
          ..stop()
          ..start();
        async.flushMicrotasks();
        expect(h.live, isTrue);
        expect(ha.sockets.where((s) => !s.closed), hasLength(1));
        h.dispose();
      });
    });

    test('a call without a connection fails at once', () async {
      await expectLater(
        home().call('light.bed', 'light.turn_on'),
        throwsA(isA<HaNetworkException>()),
      );
    });
  });
}
