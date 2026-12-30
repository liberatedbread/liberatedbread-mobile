// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// The Wi-Fi group executor end to end against canned HTTP: a discrete off
// goes out and reports, the toggle policy sends only on a reading that
// says "on", and every no-send outcome is an honest per-member skip. The
// planning rules themselves are pinned in group_actions_network_test.dart.

import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:liberated_bread_mobile/core/group_actions.dart';
import 'package:liberated_bread_mobile/core/stop_signal.dart';
import 'package:liberated_bread_mobile/services/ecp2_control_service.dart';
import 'package:liberated_bread_mobile/models/network_device.dart';
import 'package:liberated_bread_mobile/services/group_runner.dart';
import 'package:liberated_bread_mobile/services/http_control_service.dart';
import 'package:liberated_bread_mobile/services/hub_credential_store.dart';
import 'package:liberated_bread_mobile/services/hub_http_client.dart';
import 'package:liberated_bread_mobile/services/kasa_control_service.dart';
import 'package:liberated_bread_mobile/services/network_command_sender.dart';
import 'package:liberated_bread_mobile/services/rabbit_air_control_service.dart';
import 'package:liberated_bread_mobile/services/saved_network_device_store.dart';
import 'package:liberated_bread_mobile/services/soap_control_service.dart';
import 'package:liberated_bread_mobile/services/spec_codec.dart';
import 'package:liberated_bread_mobile/services/wake_on_lan_service.dart';

import '../fakes/fake_spec_codec.dart';
import '../fakes/fake_wake_on_lan_client.dart';
import '../fakes/in_memory_settings_store.dart';

NetworkActionDto _action(String role) => NetworkActionDto(
  role: role,
  commandName: 'cmd_$role',
  transport: 'http',
  userParams: const [],
  readBack: const [],
  credentials: const [],
  instanceParams: const [],
);

NetworkEntityDto _powerEntity({
  bool discrete = true,
  bool toggle = false,
  String stateCommand = '',
}) => NetworkEntityDto(
  name: 'Power',
  platform: 'switch',
  stateCommand: stateCommand,
  transport: 'http',
  isInstanced: false,
  options: const [],
  actions: [if (discrete) _action('turn_off'), if (toggle) _action('toggle')],
);

NetworkGroupMember _member(
  List<NetworkEntityDto> entities, {
  String? specYaml = 'yaml',
  String? category = 'tv',
  String? wakeMac,
}) => NetworkGroupMember(
  memberId: 'net:hn:tv.local',
  name: 'Living Room TV',
  category: category,
  record: SavedNetworkDevice(
    id: 'hn:tv.local',
    name: 'Living Room TV',
    lastSeen: DateTime(2026, 1, 1),
    host: '192.0.2.9',
    ssdpPort: 8060,
    ssdpTargets: const ['roku:ecp'],
    wakeMac: wakeMac,
  ),
  specYaml: specYaml,
  entities: entities,
);

/// A Hue bridge that takes whatever it is sent.
class _Bridge extends HubHttpClient {
  final _clock = Stopwatch()..start();
  final sent = <(String, Duration)>[];
  int probes = 0;
  String answersAs = '001788FFFEAABBCC';
  Object? failure;
  Object? writeFailure;

  _Bridge(HubCredentialStore store) : super(credentials: store);

  @override
  Future<HubConfigProbe> fetchConfig(
    String host, {
    String? expectedBridgeId,
  }) async {
    probes++;
    return HubConfigProbe(
      body: '{"bridgeid":"$answersAs"}',
      observedCn: answersAs.toLowerCase(),
    );
  }

  @override
  Future<String> send(
    String host,
    String bridgeId,
    HttpRequestDto request,
  ) async {
    if (failure case final e?) throw e;
    sent.add((bridgeId, _clock.elapsed));
    if (sent.length > 1 && writeFailure != null) throw writeFailure!;
    return '{}';
  }
}

void main() {
  NetworkGroupRunner runner(
    FakeSpecCodec codec,
    MockClient httpClient, {
    CredentialReader Function(NetworkDevice device)? credentialsFor,
    KasaExchange? kasaExchange,
    WakeOnLanClient? wake,
  }) => NetworkGroupRunner(
    wake: wake,
    codec: codec,
    credentialsFor: credentialsFor,
    soap: SoapControlClient(
      httpClient: MockClient(
        (request) async => fail('no SOAP exchange in this test'),
      ),
    ),
    senderFor: ({required device, required specYaml, capabilities}) =>
        NetworkCommandSender(
          host: device.host,
          discoveredControlPort: device.controlPort,
          devicePort: device.port,
          ssdpTargets: device.ssdpTargets,
          specYaml: specYaml,
          // Forwarded, so this fake cannot quietly diverge from the real
          // factory the way the runner's own field type once did.
          capabilities: capabilities,
          codec: codec,
          http: HttpControlClient(httpClient: httpClient),
          soap: SoapControlClient(
            httpClient: MockClient(
              (request) async => fail('no SOAP exchange in this test'),
            ),
          ),
          kasa: KasaControlClient(codec, exchange: kasaExchange),
          rabbitAir: RabbitAirControlClient(codec),
          ecp2: Ecp2ControlService(
            connector: (host, port) async =>
                throw const Ecp2Exception('no ECP2 in this test'),
          ),
        ),
  );

  Future<GroupRunEvent> lastEventOf(Stream<GroupRunEvent> events) async {
    final all = await events.toList();
    expect(all, isNotEmpty);
    return all.last;
  }

  test('a TV with only an off is turned on by a wake signal', () async {
    final wake = FakeWakeOnLanClient();
    final run = runner(
      FakeSpecCodec(),
      MockClient((_) async => fail('a TV that is off answers nothing')),
      wake: wake,
    );
    final off = [_powerEntity()];
    const spec = 'Power-on is Wake-on-LAN';
    final event = await lastEventOf(
      run.run(GroupOp.turnOn, [
        _member(off, specYaml: spec, wakeMac: 'A1B2C3D4E5F6'),
      ], stop: StopSignal()),
    );
    expect(event.status, GroupDeviceStatus.ok);
    expect(event.detail, 'Wake signal sent');
    expect(wake.sent, [('A1B2C3D4E5F6', '192.0.2.9')]);

    // No address, or a spec that says nothing about waking it.
    expect(_member(off, specYaml: spec).ops, isNot(contains(GroupOp.turnOn)));
    expect(
      _member(off, wakeMac: 'A1B2C3D4E5F6').ops,
      isNot(contains(GroupOp.turnOn)),
    );
  });

  group('a paired hub', () {
    const bridgeId = '001788FFFEAABBCC';
    const user = NetworkSourceParamDto(param: 'username', name: 'username');
    const light = NetworkEntityDto(
      name: 'Light',
      platform: 'light',
      stateCommand: 'Lights',
      transport: 'http',
      isInstanced: true,
      options: [],
      actions: [
        NetworkActionDto(
          role: 'turn_off',
          commandName: 'light_off',
          transport: 'http',
          userParams: [],
          readBack: [],
          credentials: [user],
          instanceParams: [NetworkSourceParamDto(param: 'id', name: 'id')],
        ),
      ],
    );

    late HubCredentialStore store;
    late _Bridge bridge;
    late FakeSpecCodec codec;
    setUp(() {
      store = HubCredentialStore(InMemorySettingsStore());
      bridge = _Bridge(store);
      codec = FakeSpecCodec(
        instances: [
          for (final id in ['1', '2', '7'])
            NetworkInstanceDto(id: id, label: 'Light $id'),
        ],
      );
    });

    Future<Map<String, GroupRunEvent>> turnOff({
      String? named = bridgeId,
    }) async {
      final events =
          await NetworkGroupRunner(
            codec: codec,
            soap: SoapControlClient(
              httpClient: MockClient((_) async => fail('')),
            ),
            senderFor: ({required device, required specYaml, capabilities}) =>
                fail('a bridge is never spoken to over the plain sender'),
            hubClient: bridge,
            hubCredentials: store,
          ).run(GroupOp.turnOff, [
            NetworkGroupMember(
              memberId: 'net:hub',
              name: 'Bridge',
              category: 'hub',
              record: SavedNetworkDevice(
                id: 'hub',
                name: 'Bridge',
                lastSeen: DateTime(2026),
                host: '192.0.2.9',
              ),
              specYaml: 'yaml',
              entities: const [light],
              hub: (bridgeId: named, supplied: const {'username'}),
            ),
            _member([], specYaml: null),
          ], stop: StopSignal()).toList();
      return {for (final event in events) event.deviceId: event};
    }

    Future<void> pair() =>
        store.saveCredentials(bridgeId, const HubCredentials(username: 'me'));

    test('has every light written to, under its key and in its time', () async {
      await pair();
      final result = (await turnOff())['net:hub']!;
      expect(result.status, GroupDeviceStatus.ok);
      expect(result.detail, contains('every light'));
      // One question for the lights, then one write each.
      expect(bridge.sent, hasLength(4));
      expect(bridge.sent.map((s) => s.$1).toSet(), {bridgeId});
      expect(
        [for (final call in codec.renderNetworkHttpCommandCalls) call.values],
        [
          for (final id in ['1', '2', '7']) {'username': 'me', 'id': id},
        ],
      );
      for (var i = 2; i < 4; i++) {
        expect(
          bridge.sent[i].$2 - bridge.sent[i - 1].$2,
          greaterThanOrEqualTo(const Duration(milliseconds: 90)),
        );
      }
    });

    test('is asked nothing while it is not paired', () async {
      final result = (await turnOff())['net:hub']!;
      expect(result.status, GroupDeviceStatus.skipped);
      expect(result.detail, 'Pair this bridge first');
      await pair();
      expect(
        (await turnOff(named: null))['net:hub']!.status,
        GroupDeviceStatus.skipped,
      );
      expect(bridge.probes, 0);
      expect(bridge.sent, isEmpty);
    });

    test('is not told its key when another bridge answers', () async {
      await pair();
      bridge.answersAs = '001788FFFE000000';
      final events = await turnOff();
      expect(events['net:hub']!.status, GroupDeviceStatus.failed);
      expect(bridge.sent, isEmpty);
    });

    test('has the rest tried when one light refuses, but not once the '
        'bridge has gone', () async {
      await pair();
      for (final (failure, writes) in [
        (HubApiException(3, 'no such light'), 3),
        (HubUnreachableException('timed out'), 1),
      ]) {
        bridge
          ..sent.clear()
          ..writeFailure = failure;
        final events = await turnOff();
        expect(events['net:hub']!.status, GroupDeviceStatus.failed);
        expect(bridge.sent, hasLength(1 + writes));
      }
    });

    test('that fails its certificate check fails alone', () async {
      await pair();
      bridge.failure = HubTlsException('changed');
      final events = await turnOff();
      expect(events['net:hub']!.status, GroupDeviceStatus.failed);
      expect(events['net:hub']!.detail, contains('may not be the bridge'));
      expect(events['net:hn:tv.local']!.status, GroupDeviceStatus.skipped);
      expect(codec.renderNetworkHttpCommandCalls, isEmpty);
    });
  });

  group('pride mode', () {
    NetworkActionDto action(String role, [List<String> params = const []]) =>
        NetworkActionDto(
          role: role,
          commandName: 'cmd_$role',
          transport: 'http',
          userParams: params,
          readBack: const [],
          credentials: const [],
          instanceParams: const [],
        );

    NetworkEntityDto strip(List<NetworkActionDto> actions) => NetworkEntityDto(
      name: 'Strip',
      platform: 'light',
      stateCommand: '',
      transport: 'http',
      isInstanced: false,
      options: const [],
      actions: actions,
    );

    test('an effect-only strip is told the index the device gave', () async {
      final sent = <String>[];
      final codec = FakeSpecCodec();
      final last = await lastEventOf(
        runner(
          codec,
          MockClient((request) async {
            if (request.method == 'GET') {
              return http.Response('["Solid","Blink","Rainbow"]', 200);
            }
            sent.add(request.url.path);
            return http.Response('', 200);
          }),
        ).run(GroupOp.prideMode, [
          _member([
            strip([
              action('turn_on'),
              action('set_effect', [groupEffectParam]),
            ]),
          ], category: 'light'),
        ], stop: StopSignal()),
      );
      expect(last.status, GroupDeviceStatus.ok);
      expect(sent, ['/fake/cmd_turn_on', '/fake/cmd_set_effect']);
      expect(
        codec.renderNetworkHttpCommandCalls.last.values[groupEffectParam],
        '2',
      );
    });

    test('a device that cannot list effects gets no guessed one', () async {
      final sent = <String>[];
      final last = await lastEventOf(
        runner(
          FakeSpecCodec(),
          MockClient((request) async {
            if (request.method == 'GET') return http.Response('nope', 500);
            sent.add(request.url.path);
            return http.Response('', 200);
          }),
        ).run(GroupOp.prideMode, [
          _member([
            strip([
              action('set_effect', [groupEffectParam]),
            ]),
          ], category: 'light'),
        ], stop: StopSignal()),
      );
      expect(sent, isEmpty);
      // And says so: not "Cancelled", which nobody did, and not ok.
      expect(last.status, GroupDeviceStatus.failed);
      expect(last.detail, contains('rainbow'));
    });

    test('colours advance from the run\'s first position', () async {
      final codec = FakeSpecCodec();
      await lastEventOf(
        runner(
          codec,
          MockClient((request) async => http.Response('', 200)),
        ).run(
          GroupOp.prideMode,
          [
            _member([
              strip([
                action('set_color', ['red', 'green', 'blue']),
              ]),
            ], category: 'light'),
          ],
          firstPosition: 3,
          stop: StopSignal(),
        ),
      );
      expect(codec.renderNetworkHttpCommandCalls.last.values['green'], '255');
    });
  });

  test('a light that cannot show the colour is left as it was', () async {
    NetworkActionDto wired(String role, List<String> params) =>
        NetworkActionDto(
          role: role,
          commandName: role,
          transport: kLimitlessledTransport,
          userParams: params,
          readBack: const [],
          credentials: const [],
          instanceParams: const [],
        );
    final last = await lastEventOf(
      runner(
        FakeSpecCodec(),
        MockClient((_) async => fail('nothing to send')),
      ).run(
        GroupOp.setColor,
        [
          _member([
            NetworkEntityDto(
              name: 'Zone',
              platform: 'light',
              stateCommand: '',
              isInstanced: false,
              options: const [],
              actions: [
                wired('turn_on', const []),
                wired('set_color', const ['hue']),
              ],
            ),
          ], category: 'light'),
        ],
        color: (r: 255, g: 255, b: 255),
        stop: StopSignal(),
      ),
    );
    expect(last.status, GroupDeviceStatus.skipped);
    expect(last.detail, 'Cannot show this colour');
  });

  test('a discrete off is sent and reported', () async {
    final received = <http.Request>[];
    final codec = FakeSpecCodec();
    final events =
        runner(
          codec,
          MockClient((request) async {
            received.add(request);
            return http.Response('', 200);
          }),
        ).run(GroupOp.turnOff, [
          _member([_powerEntity()]),
        ], stop: StopSignal());

    final last = await lastEventOf(events);
    expect(last.status, GroupDeviceStatus.ok);
    expect(last.detail, '1 command sent');
    expect(received.single.url.path, '/fake/cmd_turn_off');
  });

  /// The store is wired whenever the spec DECLARES a credential — including
  /// one no command consumes, like a television's pairing token, which
  /// required_credentials now reports itself. The screen used to carry a
  /// websocket-only carve-out this runner lacked, so a group run re-paired
  /// (Allow prompt and all) a TV whose token was sitting in the store.
  test(
    'a member whose spec declares only a pairing token wires the store',
    () async {
      final codec = FakeSpecCodec(
        networkCredentials: const [
          NetworkCredentialDto(
            name: 'samsung_token',
            neededBy: [],
            mustBeAskedFor: false,
          ),
        ],
      );
      final events =
          runner(
            codec,
            MockClient((request) async => http.Response('', 200)),
            credentialsFor: (_) =>
                () async => {'samsung_token': 'stored-token'},
          ).run(GroupOp.turnOff, [
            _member([_powerEntity()]),
          ], stop: StopSignal());

      final last = await lastEventOf(events);
      expect(last.status, GroupDeviceStatus.ok);
      // The stored token reached the render's value map — proof the reader was
      // wired for a spec whose only credential is the pairing-issued one.
      expect(
        codec.renderNetworkHttpCommandCalls.last.values,
        containsPair('samsung_token', 'stored-token'),
      );
    },
  );

  test('a gated toggle sends only when the reading says on', () async {
    for (final (isOn, sends, status, detail) in [
      (true, 2, GroupDeviceStatus.ok, '1 command sent'),
      (false, 1, GroupDeviceStatus.skipped, 'Already off'),
      (
        null,
        1,
        GroupDeviceStatus.skipped,
        'Power state unknown — the toggle was not sent',
      ),
    ]) {
      final received = <http.Request>[];
      final codec = FakeSpecCodec()
        ..networkReading = (entityName, returned) => isOn == null
            ? null
            : NetworkReadingDto(
                kind: NetworkReadingKind.onOff,
                isOn: isOn,
                raw: '$isOn',
              );
      final events =
          runner(
            codec,
            MockClient((request) async {
              received.add(request);
              return http.Response('{"power": "$isOn"}', 200);
            }),
          ).run(GroupOp.turnOff, [
            _member([
              _powerEntity(
                discrete: false,
                toggle: true,
                stateCommand: 'power_state',
              ),
            ]),
          ], stop: StopSignal());

      final last = await lastEventOf(events);
      expect(last.status, status, reason: 'isOn=$isOn');
      expect(last.detail, detail, reason: 'isOn=$isOn');
      expect(
        received,
        hasLength(sends),
        reason: 'isOn=$isOn: state read${sends == 2 ? " + toggle" : ""}',
      );
    }
  });

  // A light maps `is_on` as a role beside its brightness, and no `value`, so
  // the single read answers null for it — every Wi-Fi light in a group read
  // as "power state unknown", and a turn-off gated on a reading of "on"
  // never went out to one.
  test('a gated toggle reads a light\'s power from its is_on role', () async {
    for (final (isOn, sends, status, detail) in [
      (true, 2, GroupDeviceStatus.ok, '1 command sent'),
      (false, 1, GroupDeviceStatus.skipped, 'Already off'),
    ]) {
      final received = <http.Request>[];
      final roleReads = <String>[];
      final codec = FakeSpecCodec()
        ..networkReading = ((_, _) => null)
        ..networkRoleReadings = (entityName, returned) {
          roleReads.add(entityName);
          return [
            NetworkRoleReadingDto(
              role: 'is_on',
              reading: NetworkReadingDto(
                kind: NetworkReadingKind.onOff,
                isOn: isOn,
                raw: isOn ? '1' : '0',
              ),
            ),
            const NetworkRoleReadingDto(
              role: 'brightness',
              reading: NetworkReadingDto(
                kind: NetworkReadingKind.number,
                number: 60,
                raw: '60',
              ),
            ),
          ];
        };
      final light = NetworkEntityDto(
        name: 'Lamp',
        platform: 'light',
        stateCommand: 'get_state',
        transport: 'http',
        isInstanced: false,
        options: const [],
        actions: [_action('toggle')],
      );
      final events =
          runner(
            codec,
            MockClient((request) async {
              received.add(request);
              return http.Response('{"on": ${isOn ? 1 : 0}}', 200);
            }),
          ).run(GroupOp.turnOff, [
            _member([light]),
          ], stop: StopSignal());

      final last = await lastEventOf(events);
      expect(last.status, status, reason: 'isOn=$isOn');
      expect(last.detail, detail, reason: 'isOn=$isOn');
      expect(received, hasLength(sends), reason: 'isOn=$isOn');
      expect(roleReads, ['Lamp'], reason: 'isOn=$isOn');
    }
  });

  test('a member whose spec never resolved skips honestly', () async {
    final events =
        runner(
          FakeSpecCodec(),
          MockClient((request) async {
            fail('nothing should be sent');
          }),
        ).run(GroupOp.turnOff, [
          _member(const [], specYaml: null),
        ], stop: StopSignal());
    final last = await lastEventOf(events);
    expect(last.status, GroupDeviceStatus.skipped);
    expect(last.detail, 'No spec matched this device');
  });

  test('an op the entities do not support skips honestly', () async {
    final events =
        runner(
          FakeSpecCodec(),
          MockClient((request) async {
            fail('nothing should be sent');
          }),
        ).run(GroupOp.turnOn, [
          _member([_powerEntity()]),
        ], stop: StopSignal());
    final last = await lastEventOf(events);
    expect(last.status, GroupDeviceStatus.skipped);
    expect(last.detail, "Not supported by this device's spec");
  });

  /// The BLE path skips a whole lock-category device; the network path only
  /// skipped switches keyed or classed `lock`. A lock whose bolt is a plain
  /// "Power" switch — turn_off being unlock — was unlocked by "all off".
  test('a lock-category member supports no op and is sent nothing', () async {
    final lock = _member([_powerEntity()], category: 'lock');
    expect(lock.ops, isEmpty);
    // Asking about a device the run leaves alone would say it does not.
    expect(lock.toConfirm(GroupOp.turnOff), isEmpty);
    expect(
      _member([_powerEntity()], category: 'switch').toConfirm(GroupOp.turnOff),
      ['Power'],
    );

    final received = <http.Request>[];
    final events = runner(
      FakeSpecCodec(),
      MockClient((request) async {
        received.add(request);
        return http.Response('', 200);
      }),
    ).run(GroupOp.turnOff, [lock], stop: StopSignal());
    final last = await lastEventOf(events);
    expect(last.status, GroupDeviceStatus.skipped);
    expect(last.detail, "Not supported by this device's spec");
    expect(received, isEmpty);
  });

  test('read ops sit Wi-Fi members out with a reason', () async {
    final events =
        runner(
          FakeSpecCodec(),
          MockClient((request) async {
            fail('nothing should be sent');
          }),
        ).run(GroupOp.readBattery, [
          _member([_powerEntity()]),
        ], stop: StopSignal());
    final last = await lastEventOf(events);
    expect(last.status, GroupDeviceStatus.skipped);
    expect(last.detail, 'Not supported for Wi-Fi devices yet');
  });

  test('a stopped run skips members not yet started', () async {
    final stop = StopSignal()..stop();
    final events =
        runner(
          FakeSpecCodec(),
          MockClient((request) async {
            fail('nothing should be sent');
          }),
        ).run(GroupOp.turnOff, [
          _member([_powerEntity()]),
        ], stop: stop);
    final last = await lastEventOf(events);
    expect(last.status, GroupDeviceStatus.skipped);
    expect(last.detail, 'Cancelled');
  });

  // A plug answers "I have no such module" to a bulb's command, and the run
  // counted that as "1 command sent".
  test('a Kasa command the device refused fails its row, by name', () async {
    final codec = FakeSpecCodec();
    final last = await lastEventOf(
      runner(
        codec,
        MockClient((request) async => fail('no HTTP in this test')),
        kasaExchange: (host, port, request, timeout) async =>
            Uint8List.fromList(
              await codec.kasaEncodeFrame(
                json:
                    '{"smartlife.iot.smartbulb.lightingservice":'
                    '{"err_code":-1,"err_msg":"module not support"}}',
              ),
            ),
      ).run(GroupOp.turnOff, [
        _member([
          const NetworkEntityDto(
            name: 'Light',
            platform: 'light',
            stateCommand: '',
            transport: 'tcp-json',
            isInstanced: false,
            options: [],
            actions: [
              NetworkActionDto(
                role: 'turn_off',
                commandName: 'light_off',
                transport: 'tcp-json',
                userParams: [],
                readBack: [],
                credentials: [],
                instanceParams: [],
              ),
            ],
          ),
        ], category: 'light'),
      ], stop: StopSignal()),
    );
    expect(last.status, GroupDeviceStatus.failed);
    expect(last.detail, contains('refused'));
    expect(last.detail, contains('module not support'));
  });

  test('a member that fails does not fail its neighbours', () async {
    final codec = FakeSpecCodec();
    final events =
        runner(
          codec,
          MockClient((request) async => http.Response('nope', 500)),
        ).run(GroupOp.turnOff, [
          _member([_powerEntity()]),
          _member([_powerEntity()]),
        ], stop: StopSignal());
    final all = await events.toList();
    final outcomes = all.where(
      (e) =>
          e.status == GroupDeviceStatus.failed ||
          e.status == GroupDeviceStatus.ok ||
          e.status == GroupDeviceStatus.skipped,
    );
    expect(outcomes, hasLength(2));
    expect(outcomes.every((e) => e.status == GroupDeviceStatus.failed), isTrue);
  });
}
