// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// A reading the device has to be ASKED for: the spec's `commands: {poll: …}`
// or a BLE `state_command`, which reaches Dart as `EntityDto.poll`. These
// pin when the request goes out (after the subscription its reply arrives
// on, once for however many tiles share it, never on a clock) and what the
// tile says when the request fails or nothing answers.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/models/ble_discovered_service.dart';
import 'package:liberated_bread_mobile/providers/ble_provider.dart';
import 'package:liberated_bread_mobile/providers/spec_codec_provider.dart';
import 'package:liberated_bread_mobile/services/spec_codec.dart';
import 'package:liberated_bread_mobile/widgets/entity_sensor_card.dart';
import 'package:liberated_bread_mobile/widgets/entity_value.dart';

import '../fakes/fake_ble_service.dart';
import '../fakes/fake_spec_codec.dart';

const _svc = '0000fff0-0000-1000-8000-00805f9b34fb';
const _stateChar = '0000fff4-0000-1000-8000-00805f9b34fb';
const _writeChar = '0000fff3-0000-1000-8000-00805f9b34fb';

const _poll = EntityActionDto(
  role: 'poll',
  serviceUuid: _svc,
  characteristicUuid: _writeChar,
  commandName: 'read_dash_data',
  userParams: [],
  fixedParams: {},
);

EntityDto _entity(String name, {EntityActionDto? poll = _poll}) => EntityDto(
  options: const [],
  name: name,
  platform: 'sensor',
  unit: '%',
  stateCharacteristic: _stateChar,
  canNotify: true,
  hasFormat: true,
  onWhenNonzero: false,
  actions: const [],
  variants: const [],
  poll: poll,
);

/// Notify-only, as a request/response device's reply characteristic is: the
/// seed read is skipped and the tile waits on the answer.
const _notifyOnly = BleDiscoveredService(
  uuid: _svc,
  characteristics: [
    BleDiscoveredCharacteristic(
      uuid: _stateChar,
      canRead: false,
      canWrite: false,
      canNotify: true,
    ),
    BleDiscoveredCharacteristic(
      uuid: _writeChar,
      canRead: false,
      canWrite: true,
      canNotify: false,
    ),
  ],
);

const _decoded = <DecodedValueDto>[
  DecodedValueDto(
    name: 'battery_level',
    valueType: 'uint',
    display: '80',
    uintValue: 80,
    rawNumber: 80,
    decodedNumber: 80,
    decodedText: '80',
    decimals: 0,
  ),
];

Widget _host(FakeBleService ble, FakeSpecCodec codec, List<Widget> children) =>
    ProviderScope(
      overrides: [
        bleServiceProvider.overrideWithValue(ble),
        specCodecProvider.overrideWithValue(codec),
      ],
      child: MaterialApp(
        home: Scaffold(body: ListView(children: children)),
      ),
    );

Widget _builder(EntityDto entity, List<EntityLiveValue> seen) =>
    EntityValueBuilder(
      deviceId: 'd',
      serviceUuid: _svc,
      entity: entity,
      specYaml: 'y',
      builder: (context, value) {
        seen.add(value);
        return const SizedBox.shrink();
      },
    );

void main() {
  testWidgets('the request waits for the subscription, then is written once', (
    tester,
  ) async {
    final notify = StreamController<List<int>>.broadcast();
    addTearDown(notify.close);
    final ready = Completer<void>();
    final ble = FakeBleService(
      servicesToReturn: const [_notifyOnly],
      notifyStream: notify.stream,
      notificationReadyCompleter: ready,
    );
    final codec = FakeSpecCodec(decoded: _decoded);
    final seen = <EntityLiveValue>[];

    await tester.pumpWidget(
      _host(ble, codec, [_builder(_entity('Battery'), seen)]),
    );
    await tester.pump();
    expect(ble.subscriptions, [_stateChar]);
    expect(
      ble.writes,
      isEmpty,
      reason: 'a reply to a request sent before the CCCD write is lost',
    );
    expect(seen.last.status, EntityValueStatus.loading);

    ready.complete();
    await tester.pump();
    await tester.pump();
    expect(ble.writes.map((w) => w.charUuid), [_writeChar]);
    expect(codec.encodeCalls.single.commandName, 'read_dash_data');
    expect(
      ble.reads,
      isEmpty,
      reason: 'the reply characteristic is notify-only',
    );

    notify.add(const [80]);
    await tester.pump();
    await tester.pump();
    expect(seen.last.status, EntityValueStatus.live);
    expect(seen.last.decodedNumber, 80);

    // Nothing is left ticking: a poll is an event, not a schedule.
    await tester.pump(const Duration(minutes: 1));
    expect(ble.writes, hasLength(1));
  });

  testWidgets('tiles that share a request send it once between them', (
    tester,
  ) async {
    final notify = StreamController<List<int>>.broadcast();
    addTearDown(notify.close);
    final ble = FakeBleService(
      servicesToReturn: const [_notifyOnly],
      notifyStream: notify.stream,
    );
    final seen = <EntityLiveValue>[];

    await tester.pumpWidget(
      _host(ble, FakeSpecCodec(decoded: _decoded), [
        for (final name in ['Battery', 'Speed', 'Cadence', 'Gear'])
          _builder(_entity(name), seen),
      ]),
    );
    await tester.pump();
    await tester.pump();
    expect(ble.subscriptions, hasLength(4));
    expect(ble.writes, hasLength(1));

    notify.add(const [80]);
    await tester.pump();
    await tester.pump();
    expect(seen.reversed.take(4).every((v) => v.decodedNumber == 80), isTrue);
  });

  testWidgets('an entity with no poll writes nothing', (tester) async {
    final notify = StreamController<List<int>>.broadcast();
    addTearDown(notify.close);
    final ble = FakeBleService(
      servicesToReturn: const [_notifyOnly],
      notifyStream: notify.stream,
    );
    await tester.pumpWidget(
      _host(ble, FakeSpecCodec(decoded: _decoded), [
        _builder(_entity('Battery', poll: null), []),
      ]),
    );
    await tester.pump();
    await tester.pump();
    expect(ble.writes, isEmpty);
  });

  testWidgets('a request that could not be sent says so', (tester) async {
    final notify = StreamController<List<int>>.broadcast();
    addTearDown(notify.close);
    final ble = FakeBleService(
      servicesToReturn: const [_notifyOnly],
      notifyStream: notify.stream,
      writeError: StateError('write refused'),
    );
    final seen = <EntityLiveValue>[];
    await tester.pumpWidget(
      _host(ble, FakeSpecCodec(decoded: _decoded), [
        _builder(_entity('Battery'), seen),
      ]),
    );
    await tester.pump();
    await tester.pump();
    expect(seen.last.status, EntityValueStatus.error);
    expect(seen.last.error, isNotEmpty);
  });

  testWidgets('a request nothing answers ends the wait', (tester) async {
    final notify = StreamController<List<int>>.broadcast();
    addTearDown(notify.close);
    final ble = FakeBleService(
      servicesToReturn: const [_notifyOnly],
      notifyStream: notify.stream,
    );
    final seen = <EntityLiveValue>[];
    await tester.pumpWidget(
      _host(ble, FakeSpecCodec(decoded: _decoded), [
        _builder(_entity('Battery'), seen),
      ]),
    );
    await tester.pump();
    await tester.pump();
    expect(seen.last.status, EntityValueStatus.loading);

    await tester.pump(const Duration(seconds: 16));
    expect(seen.last.status, EntityValueStatus.error);
    expect(seen.last.error, 'The device did not answer.');

    // And a late answer still lands.
    notify.add(const [80]);
    await tester.pump();
    await tester.pump();
    expect(seen.last.status, EntityValueStatus.live);
  });

  testWidgets('a polled tile offers a refresh, which asks again', (
    tester,
  ) async {
    final notify = StreamController<List<int>>.broadcast();
    addTearDown(notify.close);
    final ble = FakeBleService(
      servicesToReturn: const [_notifyOnly],
      notifyStream: notify.stream,
    );
    await tester.pumpWidget(
      _host(ble, FakeSpecCodec(decoded: _decoded), [
        EntitySensorCard(
          deviceId: 'd',
          serviceUuid: _svc,
          entity: _entity('Battery'),
          specYaml: 'y',
        ),
      ]),
    );
    await tester.pump();
    await tester.pump();
    expect(ble.writes, hasLength(1));
    notify.add(const [80]);
    await tester.pump();
    await tester.pump();
    expect(find.text('80'), findsOneWidget);
    expect(
      find.byTooltip('Updates live'),
      findsNothing,
      reason: 'it does not update by itself',
    );

    // Past the coalescing window, so this is a second request and not the
    // first one counted twice.
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 1100)),
    );
    await tester.tap(find.byTooltip('Refresh Battery'));
    await tester.pump();
    await tester.pump();
    expect(ble.writes, hasLength(2));
  });

  testWidgets(
    'a polled reading with no notifications is read back on refresh',
    (tester) async {
      const readOnly = BleDiscoveredService(
        uuid: _svc,
        characteristics: [
          BleDiscoveredCharacteristic(
            uuid: _stateChar,
            canRead: true,
            canWrite: false,
            canNotify: false,
          ),
          BleDiscoveredCharacteristic(
            uuid: _writeChar,
            canRead: false,
            canWrite: true,
            canNotify: false,
          ),
        ],
      );
      final readValues = {
        _stateChar: [80],
      };
      final ble = FakeBleService(
        servicesToReturn: const [readOnly],
        readValues: readValues,
      );
      final codec = FakeSpecCodec(
        decodedFor: (charUuid, bytes) => [
          DecodedValueDto(
            name: 'battery_level',
            valueType: 'uint',
            display: '${bytes[0]}',
            uintValue: bytes[0],
            rawNumber: bytes[0].toDouble(),
            decodedNumber: bytes[0].toDouble(),
            decodedText: '${bytes[0]}',
            decimals: 0,
          ),
        ],
      );
      const entity = EntityDto(
        options: [],
        name: 'Battery',
        platform: 'sensor',
        unit: '%',
        stateCharacteristic: _stateChar,
        canNotify: false,
        hasFormat: true,
        valueField: 'battery_level',
        onWhenNonzero: false,
        actions: [],
        variants: [],
        poll: _poll,
      );
      await tester.pumpWidget(
        _host(ble, codec, [
          const EntitySensorCard(
            deviceId: 'd',
            serviceUuid: _svc,
            entity: entity,
            specYaml: 'y',
          ),
        ]),
      );
      await tester.pumpAndSettle();
      expect(find.text('80'), findsOneWidget);
      final readsBefore = ble.reads.length;

      readValues[_stateChar] = [55];
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 1100)),
      );
      await tester.tap(find.byTooltip('Refresh Battery'));
      await tester.pumpAndSettle();
      expect(ble.reads.length, greaterThan(readsBefore));
      expect(find.text('55'), findsOneWidget);
    },
  );

  testWidgets('a streaming tile keeps its live mark and has no refresh', (
    tester,
  ) async {
    final notify = StreamController<List<int>>.broadcast();
    addTearDown(notify.close);
    final ble = FakeBleService(
      servicesToReturn: const [_notifyOnly],
      notifyStream: notify.stream,
    );
    await tester.pumpWidget(
      _host(ble, FakeSpecCodec(decoded: _decoded), [
        EntitySensorCard(
          deviceId: 'd',
          serviceUuid: _svc,
          entity: _entity('Battery', poll: null),
          specYaml: 'y',
        ),
      ]),
    );
    await tester.pump();
    expect(find.byTooltip('Updates live'), findsOneWidget);
    expect(find.byIcon(Icons.refresh), findsNothing);
  });

  group('a reading that is only ever read', () {
    const readOnly = BleDiscoveredService(
      uuid: _svc,
      characteristics: [
        BleDiscoveredCharacteristic(
          uuid: _stateChar,
          canRead: true,
          canWrite: false,
          canNotify: false,
        ),
      ],
    );
    EntityDto entity(String name) => EntityDto(
      options: const [],
      name: name,
      platform: 'sensor',
      stateCharacteristic: _stateChar,
      canNotify: false,
      hasFormat: true,
      valueField: 'battery_level',
      onWhenNonzero: false,
      actions: const [],
      variants: const [],
    );
    Widget card(String name) => EntitySensorCard(
      deviceId: 'd',
      serviceUuid: _svc,
      entity: entity(name),
      specYaml: 'y',
    );

    testWidgets('is read again on a tap, by every tile that shows it, and '
        'never by itself', (tester) async {
      final ble = FakeBleService(servicesToReturn: const [readOnly]);
      await tester.pumpWidget(
        _host(ble, FakeSpecCodec(decoded: _decoded), [
          card('Battery'),
          card('Charger'),
        ]),
      );
      await tester.pumpAndSettle();
      await tester.pump(const Duration(minutes: 5));
      expect(ble.reads, hasLength(2));

      await tester.tap(find.byTooltip('Refresh Battery'));
      await tester.pumpAndSettle();
      expect(ble.reads, hasLength(4));
      expect(ble.writes, isEmpty);
    });

    testWidgets('keeps its value when reading it again fails', (tester) async {
      final ble = FakeBleService(servicesToReturn: const [readOnly]);
      await tester.pumpWidget(
        _host(ble, FakeSpecCodec(decoded: _decoded), [card('Battery')]),
      );
      await tester.pumpAndSettle();
      ble.readError = StateError('gone');
      await tester.tap(find.byTooltip('Refresh Battery'));
      await tester.pumpAndSettle();
      expect(ble.reads, hasLength(2));
      expect(find.text('80'), findsOneWidget);
    });
  });
}
