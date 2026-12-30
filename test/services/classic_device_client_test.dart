// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// The conversation with a Classic device, against the real spec and codec and
// a scripted pill box.
import 'dart:io';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/services/classic_device_client.dart';
import 'package:liberated_bread_mobile/services/classic_link_service.dart';

import '../fakes/fake_classic_links.dart';
import '../helpers/host_rust_lib.dart';

String _spec(String name) => File(
  'vendor/protocol-specs/device-specs/devices/$name.yaml',
).readAsStringSync();

Future<Object?> failureOf(Future<Object?> sent) async {
  try {
    await sent;
    return null;
  } on Object catch (e) {
    return e;
  }
}

void main() {
  late bool rust;
  setUpAll(() async => rust = await initHostRustLib());

  late FakePillBox box;
  late FakeClassicLinks links;

  void withBox(
    String description,
    void Function(FakeAsync async, ClassicDeviceClient client) body, {
    String spec = 'quin-pillcalendar',
    String name = 'A170',
  }) => test(description, () {
    if (!rust) return markTestSkipped('Rust lib not loaded');
    box = FakePillBox();
    links = FakeClassicLinks(reply: box.answer);
    fakeAsync((async) {
      final client = ClassicDeviceClient(
        links: links,
        address: '00:00:5E:00:53:01',
        name: name,
        specYaml: _spec(spec),
      );
      body(async, client);
      client.dispose();
      async.elapse(const Duration(seconds: 20));
    });
  });

  void connect(FakeAsync async, ClassicDeviceClient client) {
    client.connect();
    async.elapse(const Duration(seconds: 2));
    expect(client.error, isNull);
    expect(client.state, ClassicState.connected);
  }

  withBox('connects without pairing, introduces itself and reads', (
    async,
    client,
  ) {
    connect(async, client);
    expect(links.connects.single.single.serviceUuid, sppServiceUuid);
    expect(links.connects.single.single.secure, isFalse);
    expect(links.written.map((w) => w[2]).take(2), [0x06, 0x04]);

    client.refresh();
    async.elapse(const Duration(seconds: 2));
    final battery = client.plan.entities.firstWhere((e) => e.name == 'Battery');
    expect(readingText(client.reading(battery)!, unit: battery.unit), '90 %');
  });

  withBox('a box that rings by its clock has it set on connecting', (
    async,
    client,
  ) {
    final before = DateTime.now();
    connect(async, client);
    // The handshake, then the spec's send_first: set_time_format 00, and
    // the clock in local time.
    expect(links.written, hasLength(4));
    expect(links.written[2], [0x23, 0x53, 0x02, 0x00]);
    final clock = links.written[3];
    expect(clock.sublist(0, 3), [0x23, 0x53, 0x01]);
    expect(clock, hasLength(9));
    expect(clock[3], isIn([before.year - 2000, DateTime.now().year - 2000]));
    expect(clock[4], isIn([before.month, DateTime.now().month]));
  });

  withBox('a box whose model is not known keeps no alarms, so its clock is '
      'not set unasked', (async, client) {
    expect(client.plan.alarmSlots, 0);
    connect(async, client);
    expect(links.written.map((w) => w[2]), [0x06, 0x04]);
  }, name: 'Pill box');

  withBox('a setting that shares a frame is sent back as the box has it', (
    async,
    client,
  ) {
    box.volume = 0;
    connect(async, client);
    links.written.clear();
    client.send('set_ring', {'ring_type': 2});
    async.elapse(const Duration(seconds: 2));
    expect(links.written, [
      [0x23, 0x47, 0x05, 0x00],
      [0x23, 0x53, 0x05, 2, 0],
    ]);
  });

  withBox('with nothing to send back, nothing is sent', (async, client) {
    connect(async, client);
    links.written.clear();
    box.silent = true;
    Object? failure;
    failureOf(
      client.send('set_ring', {'ring_type': 2}),
    ).then((e) => failure = e);
    async.elapse(const Duration(seconds: 10));
    expect(failure, isA<ClassicDeviceException>());
    expect(links.written, [
      [0x23, 0x47, 0x05, 0x00],
    ]);
    // And the next command is not held up by it.
    box.silent = false;
    String? said;
    client.send('query_battery').then((s) => said = s);
    async.elapse(const Duration(seconds: 1));
    expect(said, contains('90 %'));
  });

  withBox('an answer that cannot be read is not made up from an old one', (
    async,
    client,
  ) {
    connect(async, client);
    client.send('query_ring');
    async.elapse(const Duration(seconds: 2));
    links.written.clear();
    // The right start, and nothing after it.
    links.reply = (_) => [
      [0x26, 0x47, 0x05],
    ];
    Object? failure;
    failureOf(
      client.send('set_ring', {'ring_type': 2}),
    ).then((e) => failure = e);
    async.elapse(const Duration(seconds: 10));
    expect(failure, isA<ClassicDeviceException>());
    expect(links.written, [
      [0x23, 0x47, 0x05, 0x00],
    ]);
  });

  withBox('a box that stops taking data is let go, not waited on', (
    async,
    client,
  ) {
    connect(async, client);
    links.stalled = true;
    Object? failure;
    failureOf(client.send('query_battery')).then((e) => failure = e);
    async.elapse(const Duration(seconds: 20));
    expect(failure, isNotNull);
    expect(client.state, ClassicState.idle);
    expect(client.error, contains('stopped taking'));
    expect(links.link!.closed, isTrue);
    links.stalled = false;
    connect(async, client);
  });

  withBox('commands go out one at a time, spaced as the spec asks', (
    async,
    client,
  ) {
    connect(async, client);
    links.written.clear();
    client.send('clear_alarm_slot', {'slot': 7});
    client.send('query_battery');
    async.elapse(const Duration(milliseconds: 40));
    expect(links.written, [
      [0x23, 0x53, 3, 7, 0, 0, 1, 1, 1, 1, 1, 0],
    ]);
    async.elapse(const Duration(milliseconds: 40));
    expect(links.written, hasLength(2));
  });

  withBox('what the box volunteers is shown', (async, client) {
    connect(async, client);
    final charging = client.plan.entities.firstWhere(
      (e) => e.name == 'Charging',
    );
    expect(client.reading(charging), isNull);
    links.link!.push([0x40, 0x47, 0x03, 0x11]);
    async.flushMicrotasks();
    expect(client.reading(charging)?.rawNumber, 0x11);
  });

  withBox('a box that hangs up fails what was waiting, at once', (
    async,
    client,
  ) {
    connect(async, client);
    box.silent = true;
    Object? failure;
    failureOf(client.send('query_battery')).then((e) => failure = e);
    async.elapse(const Duration(milliseconds: 100));
    links.link!.hangUp();
    async.flushMicrotasks();
    expect(failure, isA<ClassicDeviceException>());
    expect(client.state, ClassicState.idle);
    expect(client.error, isNotNull);
    expect(links.link!.closed, isTrue);
    // And it can be connected to again.
    box.silent = false;
    connect(async, client);
  });

  withBox('a box that never answers the handshake is let go', (async, client) {
    box.silent = true;
    client.connect();
    async.elapse(const Duration(seconds: 30));
    expect(client.state, ClassicState.idle);
    expect(client.error, contains('did not answer'));
    expect(links.link!.closed, isTrue);
  });

  withBox('giving up while connecting closes the link and says nothing', (
    async,
    client,
  ) {
    box.silent = true;
    client.connect();
    async.elapse(const Duration(milliseconds: 200));
    client.disconnect();
    async.elapse(const Duration(seconds: 30));
    expect(client.state, ClassicState.idle);
    expect(client.error, isNull);
    expect(links.link!.closed, isTrue);
  });

  withBox(
    'an OBD adapter is asked in text and answers in text',
    (async, client) {
      links.reply = (written) => [
        'ATZ\r\r\rELM327 '.codeUnits,
        'v1.5\r\r>'.codeUnits,
      ];
      connect(async, client);
      links.written.clear();
      String? said;
      client.send('reset').then((s) => said = s);
      async.elapse(const Duration(seconds: 1));
      expect(links.written.single, 'ATZ\r'.codeUnits);
      expect(said, 'ATZ\nELM327 v1.5');
    },
    spec: 'obd2-bluetooth-adapter',
    name: 'OBDII',
  );
}
