// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0

import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/core/decoded_number.dart';
import 'package:liberated_bread_mobile/core/group_actions.dart';
import 'package:liberated_bread_mobile/core/temperature_display.dart';
import 'package:liberated_bread_mobile/core/pride_flags.dart' show Rgb;
import 'package:liberated_bread_mobile/models/ble_discovered_service.dart';
import 'package:liberated_bread_mobile/services/spec_codec.dart';
import '../helpers/spec_dtos.dart';

// -- DTO builders (find_device_test idiom: hand-built, no codec needed) ------

const _svc = '0000fff0-0000-1000-8000-00805f9b34fb';
const _cmdChar = '0000fff1-0000-1000-8000-00805f9b34fb';
const _stateChar = '0000fff2-0000-1000-8000-00805f9b34fb';

EntityActionDto _action(
  String role, {
  String? commandName = 'cmd',
  String serviceUuid = _svc,
  String charUuid = _cmdChar,
  List<String> userParams = const [],
  double? min,
  double? max,
}) => EntityActionDto(
  fixedParams: const {},
  role: role,
  serviceUuid: serviceUuid,
  characteristicUuid: charUuid,
  commandName: commandName,
  userParams: userParams,
  min: min,
  max: max,
);

EntityDto _entity(
  String name, {
  String? platform,
  String? key,
  String? deviceClass,
  String? stateCharacteristic,
  bool hasFormat = false,
  List<EntityActionDto> actions = const [],
  String? valueField,
  double? valueScale,
  double? precision,
  String? unit,
  List<String> variants = const [],
}) => EntityDto(
  options: const [],
  name: name,
  platform: platform,
  key: key,
  deviceClass: deviceClass,
  stateCharacteristic: stateCharacteristic,
  canNotify: false,
  hasFormat: hasFormat,
  valueField: valueField,
  valueScale: valueScale,
  precision: precision,
  unit: unit,
  onWhenNonzero: false,
  actions: actions,
  variants: variants,
);

DeviceSpecDto _spec({
  List<EntityDto> entities = const [],
  List<ServiceDto> services = const [],
  String? category,
}) => testDeviceSpec(
  category: category,
  deviceName: 'Test Device',
  manufacturer: 'Test Co',
  manufacturerStatus: 'abandoned',
  serviceUuids: const [_svc],
  services: services,
  entities: entities,
);

BleDiscoveredService _discovered({
  String serviceUuid = _svc,
  String charUuid = _cmdChar,
  bool canWrite = true,
  bool canRead = false,
}) => BleDiscoveredService(
  uuid: serviceUuid,
  characteristics: [
    BleDiscoveredCharacteristic(
      uuid: charUuid,
      canRead: canRead,
      canWrite: canWrite,
      canNotify: false,
    ),
  ],
);

DecodedValueDto _decoded(
  String name, {
  int? uintValue,
  double? scale,
  String? unit,
  String? valueLabel,
}) => DecodedValueDto(
  name: name,
  valueType: 'uint8',
  display: '$uintValue',
  uintValue: uintValue,
  // Shaped the way the Rust decoder fills a DTO in: the transform is applied
  // there, and the reading rows read the answer.
  rawNumber: uintValue?.toDouble(),
  decodedNumber: uintValue == null ? null : uintValue * (scale ?? 1.0),
  decodedText: uintValue == null
      ? null
      : (uintValue * (scale ?? 1.0)).toStringAsFixed(
          decimalsForTransform(scale: scale),
        ),
  decimals: decimalsForTransform(scale: scale),
  scale: scale,
  unit: unit,
  valueLabel: valueLabel,
);

void main() {
  group('supportedGroupOps', () {
    test('light action roles map onto the command ops', () {
      final spec = _spec(
        entities: [
          _entity(
            'Bulb',
            platform: 'light',
            actions: [
              _action('turn_on'),
              _action('turn_off'),
              _action('set_brightness'),
            ],
          ),
        ],
      );
      expect(supportedGroupOps(spec), {
        GroupOp.turnOn,
        GroupOp.turnOff,
        GroupOp.setBrightness,
      });
    });

    test('an action without a command name does not count', () {
      final spec = _spec(
        entities: [
          _entity(
            'Bulb',
            platform: 'light',
            actions: [_action('turn_on', commandName: null)],
          ),
        ],
      );
      expect(supportedGroupOps(spec), isEmpty);
    });

    test('leaves out an action that has a question to ask', () {
      final on = _action('turn_on');
      final spec = _spec(
        category: 'light',
        entities: [
          _entity(
            'Heater',
            platform: 'switch',
            actions: [
              EntityActionDto(
                fixedParams: const {},
                role: on.role,
                serviceUuid: on.serviceUuid,
                characteristicUuid: on.characteristicUuid,
                commandName: on.commandName,
                userParams: const [],
                askFirst: const AskFirstDto(
                  message: 'Heat?',
                  confirmLabel: 'Heat',
                  params: [],
                ),
              ),
              _action('turn_off'),
            ],
          ),
        ],
      );
      expect(supportedGroupOps(spec), {GroupOp.turnOff});
    });

    // The schema has no lock platform: SESAME's and Yale's bolts are
    // switches whose turn_off is `unlock`. The device screen asks before any
    // switch on a lock moves; a group run cannot ask, so it must not send.
    test('a lock\'s switches are not group commands; its battery is', () {
      final spec = _spec(
        category: 'lock',
        entities: [
          _entity(
            'Lock',
            platform: 'switch',
            actions: [
              _action('turn_on', commandName: 'lock'),
              _action('turn_off', commandName: 'unlock'),
            ],
          ),
          _entity(
            'Battery',
            platform: 'sensor',
            deviceClass: 'battery',
            stateCharacteristic: _stateChar,
            hasFormat: true,
          ),
        ],
      );
      expect(supportedGroupOps(spec), {GroupOp.readBattery});
      expect(
        resolveGroupWrites(
          op: GroupOp.turnOff,
          spec: spec,
          services: [_discovered()],
        ),
        isEmpty,
      );
    });

    test('a switch marked as a lock is skipped on any device', () {
      final spec = _spec(
        entities: [
          _entity(
            'Lock Remotes',
            platform: 'switch',
            key: 'lock',
            actions: [_action('turn_off', commandName: 'unlock_remotes')],
          ),
          _entity(
            'Light',
            platform: 'light',
            actions: [_action('turn_off', commandName: 'light_off')],
          ),
        ],
      );
      final writes = resolveGroupWrites(
        op: GroupOp.turnOff,
        spec: spec,
        services: [_discovered()],
      );
      expect(writes.map((w) => w.commandName), ['light_off']);
    });

    test('roles on non light/switch platforms are not group commands', () {
      // A climate set_value must never ride along into "turn all on".
      final spec = _spec(
        entities: [
          _entity('Heat', platform: 'climate', actions: [_action('turn_on')]),
        ],
      );
      expect(supportedGroupOps(spec), isEmpty);
    });

    test('a readable battery entity offers the battery op', () {
      final spec = _spec(
        entities: [
          _entity(
            'Battery',
            platform: 'sensor',
            deviceClass: 'battery',
            stateCharacteristic: _stateChar,
            hasFormat: true,
          ),
        ],
      );
      expect(supportedGroupOps(spec), {GroupOp.readBattery});
    });

    test('a declared SIG battery service offers the battery op without a '
        'format block', () {
      final spec = _spec(
        services: const [
          ServiceDto(
            uuid: batteryServiceUuid,
            name: 'Battery',
            characteristics: [
              CharacteristicDto(
                uuid: batteryLevelCharUuid,
                name: 'Battery Level',
                canRead: true,
                canWrite: false,
                canNotify: false,
                commands: [],
                formatFields: [],
              ),
            ],
          ),
        ],
      );
      expect(supportedGroupOps(spec), {GroupOp.readBattery});
    });

    test(
      'sensor entities offer the snapshot op; batteries do not double up',
      () {
        final spec = _spec(
          entities: [
            _entity(
              'Temperature',
              platform: 'sensor',
              stateCharacteristic: _stateChar,
              hasFormat: true,
            ),
            _entity(
              'Battery',
              platform: 'sensor',
              deviceClass: 'battery',
              stateCharacteristic: _stateChar,
              hasFormat: true,
            ),
          ],
        );
        expect(supportedGroupOps(spec), {
          GroupOp.readSensors,
          GroupOp.readBattery,
        });
      },
    );
  });

  group('resolveGroupWrites', () {
    // The seeblue-motorcycle-led shape: two same-named lights on two
    // dialects, told apart only by variant, both writing one characteristic.
    final familySpec = _spec(
      entities: [
        _entity(
          'Motorcycle LEDs',
          platform: 'light',
          variants: const ['Direct'],
          actions: [_action('turn_on', commandName: 'direct_power_on')],
        ),
        _entity(
          'Motorcycle LEDs',
          platform: 'light',
          variants: const ['LEDGlow-V2'],
          actions: [_action('turn_on', commandName: 'ledglow_v2_power_on')],
        ),
      ],
    );

    // Before the fix a null/empty narrowing let BOTH dialects' frames go out
    // back to back on the same characteristic.
    test('an unidentified family member gets one dialect, as the panel '
        'sends', () {
      for (final narrowing in const <List<String>?>[null, []]) {
        final writes = resolveGroupWrites(
          op: GroupOp.turnOn,
          spec: familySpec,
          services: [_discovered()],
          matchedVariants: narrowing,
        );
        expect(writes.map((w) => w.commandName), [
          'direct_power_on',
        ], reason: 'narrowing $narrowing');
      }
    });

    test('an identified family member gets its own dialect', () {
      final writes = resolveGroupWrites(
        op: GroupOp.turnOn,
        spec: familySpec,
        services: [_discovered()],
        matchedVariants: const ['LEDGlow-V2'],
      );
      expect(writes.map((w) => w.commandName), ['ledglow_v2_power_on']);
    });

    test('two unscoped switches on one characteristic both write', () {
      // Guards against "fixing" the above with a characteristic dedupe: a
      // multi-outlet switch drives every relay through one characteristic.
      final writes = resolveGroupWrites(
        op: GroupOp.turnOn,
        spec: _spec(
          entities: [
            _entity(
              'Outlet',
              platform: 'switch',
              actions: [_action('turn_on', commandName: 'relay_1_on')],
            ),
            _entity(
              'Outlet',
              platform: 'switch',
              actions: [_action('turn_on', commandName: 'relay_2_on')],
            ),
          ],
        ),
        services: [_discovered()],
      );
      expect(writes.map((w) => w.commandName), ['relay_1_on', 'relay_2_on']);
    });

    final onOffSpec = _spec(
      entities: [
        _entity(
          'Bulb',
          platform: 'light',
          actions: [
            _action('turn_on'),
            _action('turn_off', commandName: 'power_off'),
          ],
        ),
      ],
    );

    test('resolves a write when the pair is discovered and writable', () {
      final writes = resolveGroupWrites(
        op: GroupOp.turnOff,
        spec: onOffSpec,
        services: [_discovered()],
      );
      final write = writes.single;
      expect(write.commandName, 'power_off');
      expect(write.serviceUuid, _svc);
      expect(write.charUuid, _cmdChar);
      expect(write.params, isEmpty);
    });

    test('an undiscovered characteristic resolves nothing', () {
      final writes = resolveGroupWrites(
        op: GroupOp.turnOff,
        spec: onOffSpec,
        services: [
          _discovered(charUuid: '0000aaaa-0000-1000-8000-00805f9b34fb'),
        ],
      );
      expect(writes, isEmpty);
    });

    test('a discovered but unwritable characteristic resolves nothing', () {
      final writes = resolveGroupWrites(
        op: GroupOp.turnOff,
        spec: onOffSpec,
        services: [_discovered(canWrite: false)],
      );
      expect(writes, isEmpty);
    });

    test(
      'the same characteristic under a different service does not count',
      () {
        // Vendor channels reuse char UUIDs; the pair must match, not the char.
        final writes = resolveGroupWrites(
          op: GroupOp.turnOff,
          spec: onOffSpec,
          services: [
            _discovered(serviceUuid: '0000eee0-0000-1000-8000-00805f9b34fb'),
          ],
        );
        expect(writes, isEmpty);
      },
    );

    test('a parameter the group has no value for is omitted, not zeroed', () {
      // Mirrors the light card. Sending 0.0 for `warmth` wrote a real zero
      // to every member of the group for a knob nobody chose; omitting it
      // leaves the spec default (or a visible ParameterMissing) to the
      // encoder.
      final spec = _spec(
        entities: [
          _entity(
            'Bulb',
            platform: 'light',
            actions: [
              _action(
                'set_brightness',
                userParams: const ['brightness', 'warmth'],
                max: 100,
              ),
            ],
          ),
        ],
      );
      final writes = resolveGroupWrites(
        op: GroupOp.setBrightness,
        spec: spec,
        services: [_discovered()],
        brightnessPercent: 50,
      );
      expect(writes.single.params, {'brightness': 50.0});
    });

    test('switch on/off sends no parameters', () {
      final spec = _spec(
        entities: [
          _entity('Plug', platform: 'switch', actions: [_action('turn_on')]),
        ],
      );
      final writes = resolveGroupWrites(
        op: GroupOp.turnOn,
        spec: spec,
        services: [_discovered()],
      );
      expect(writes.single.params, isEmpty);
    });

    test(
      'a light turn_on that carries color parameters gets full-on white',
      () {
        final spec = _spec(
          entities: [
            _entity(
              'LEDs',
              platform: 'light',
              actions: [
                _action(
                  'turn_on',
                  commandName: 'set_rgb_color',
                  userParams: const ['red', 'green', 'blue'],
                ),
              ],
            ),
          ],
        );
        final writes = resolveGroupWrites(
          op: GroupOp.turnOn,
          spec: spec,
          services: [_discovered()],
        );
        expect(writes.single.params, {
          'red': 255.0,
          'green': 255.0,
          'blue': 255.0,
        });
      },
    );

    test('brightness maps percent onto the declared device range', () {
      expect(
        brightnessDeviceValue(_action('set_brightness', min: 0, max: 100), 50),
        50.0,
      );
      expect(
        brightnessDeviceValue(_action('set_brightness', min: 1, max: 255), 50),
        128.0,
      );
      // No declared bounds: the light card's 0..255 assumption.
      expect(brightnessDeviceValue(_action('set_brightness'), 50), 128.0);
      expect(
        brightnessDeviceValue(_action('set_brightness', min: 5, max: 100), 0),
        5.0,
      );
      expect(
        brightnessDeviceValue(_action('set_brightness', min: 5, max: 100), 100),
        100.0,
      );
      // Out-of-range percents clamp instead of extrapolating.
      expect(
        brightnessDeviceValue(_action('set_brightness', min: 0, max: 100), 140),
        100.0,
      );
    });

    test('brightness fills the named slider parameter and omits the rest', () {
      final spec = _spec(
        entities: [
          _entity(
            'Strip',
            platform: 'light',
            actions: [
              _action(
                'set_brightness',
                userParams: const ['brightness', 'mystery'],
                min: 0,
                max: 100,
              ),
            ],
          ),
        ],
      );
      final writes = resolveGroupWrites(
        op: GroupOp.setBrightness,
        spec: spec,
        services: [_discovered()],
        brightnessPercent: 40,
      );
      expect(
        writes.single.params,
        {'brightness': 40.0},
        reason: 'a knob nobody chose is left to the encoder, not zeroed',
      );
    });

    test("'level' is honoured as the slider parameter name", () {
      final spec = _spec(
        entities: [
          _entity(
            'Strip',
            platform: 'light',
            actions: [
              _action(
                'set_brightness',
                userParams: const ['level'],
                min: 0,
                max: 200,
              ),
            ],
          ),
        ],
      );
      final writes = resolveGroupWrites(
        op: GroupOp.setBrightness,
        spec: spec,
        services: [_discovered()],
        brightnessPercent: 50,
      );
      expect(writes.single.params, {'level': 100.0});
    });
  });

  group('resolveBatteryReads', () {
    final specBattery = _spec(
      entities: [
        _entity(
          'Battery',
          platform: 'sensor',
          deviceClass: 'battery',
          stateCharacteristic: _stateChar,
          hasFormat: true,
          valueField: 'battery',
        ),
      ],
    );

    test('the spec battery entity wins over the SIG service', () {
      final reads = resolveBatteryReads(
        spec: specBattery,
        services: [
          _discovered(charUuid: _stateChar, canRead: true, canWrite: false),
          _discovered(
            serviceUuid: batteryServiceUuid,
            charUuid: batteryLevelCharUuid,
            canRead: true,
            canWrite: false,
          ),
        ],
      );
      final read = reads.single;
      expect(read.specBased, isTrue);
      expect(read.charUuid, _stateChar);
      expect(read.entity, isNotNull);
    });

    test('falls back to SIG when the spec battery char was not discovered', () {
      final reads = resolveBatteryReads(
        spec: specBattery,
        services: [
          _discovered(
            serviceUuid: batteryServiceUuid,
            charUuid: batteryLevelCharUuid,
            canRead: true,
            canWrite: false,
          ),
        ],
      );
      final read = reads.single;
      expect(read.specBased, isFalse);
      expect(read.label, 'Battery');
    });

    test('SIG path works with no spec at all', () {
      final reads = resolveBatteryReads(
        spec: null,
        services: [
          _discovered(
            serviceUuid: batteryServiceUuid,
            charUuid: batteryLevelCharUuid,
            canRead: true,
            canWrite: false,
          ),
        ],
      );
      expect(reads.single.specBased, isFalse);
    });

    test('2a19 under a vendor service is not the battery profile', () {
      final reads = resolveBatteryReads(
        spec: null,
        services: [
          _discovered(
            serviceUuid: _svc,
            charUuid: batteryLevelCharUuid,
            canRead: true,
            canWrite: false,
          ),
        ],
      );
      expect(reads, isEmpty);
    });

    test('an unreadable battery level resolves nothing', () {
      final reads = resolveBatteryReads(
        spec: null,
        services: [
          _discovered(
            serviceUuid: batteryServiceUuid,
            charUuid: batteryLevelCharUuid,
            canRead: false,
            canWrite: false,
          ),
        ],
      );
      expect(reads, isEmpty);
    });

    test('variant entities binding the same characteristic read it once', () {
      final spec = _spec(
        entities: [
          for (final variant in ['Gen 1', 'Gen 2'])
            _entity(
              'Battery ($variant)',
              platform: 'sensor',
              deviceClass: 'battery',
              stateCharacteristic: _stateChar,
              hasFormat: true,
            ),
        ],
      );
      final reads = resolveBatteryReads(
        spec: spec,
        services: [
          _discovered(charUuid: _stateChar, canRead: true, canWrite: false),
        ],
      );
      expect(reads, hasLength(1));
    });
  });

  group('read service binding', () {
    test(
      'reads bind to the service the spec declares, not discovery order',
      () {
        // The device also exposes the same characteristic UUID under a vendor
        // service that discovery happens to list first. Reading THAT one and
        // decoding it with this entity's format would report garbage as a
        // healthy value — the spec says which service it meant.
        final spec = _spec(
          entities: [
            _entity(
              'Battery',
              platform: 'sensor',
              deviceClass: 'battery',
              stateCharacteristic: batteryLevelCharUuid,
              hasFormat: true,
            ),
          ],
          services: const [
            ServiceDto(
              uuid: batteryServiceUuid,
              name: 'Battery',
              characteristics: [
                CharacteristicDto(
                  uuid: batteryLevelCharUuid,
                  name: 'Level',
                  canRead: true,
                  canWrite: false,
                  canNotify: false,
                  commands: [],
                  formatFields: [],
                ),
              ],
            ),
          ],
        );
        final reads = resolveBatteryReads(
          spec: spec,
          services: [
            _discovered(
              serviceUuid: _svc,
              charUuid: batteryLevelCharUuid,
              canRead: true,
              canWrite: false,
            ),
            _discovered(
              serviceUuid: batteryServiceUuid,
              charUuid: batteryLevelCharUuid,
              canRead: true,
              canWrite: false,
            ),
          ],
        );
        expect(reads.single.serviceUuid, batteryServiceUuid);
      },
    );

    test('a characteristic the spec declares under no service keeps the '
        'discovery-order fallback', () {
      final spec = _spec(
        entities: [
          _entity(
            'Temperature',
            platform: 'sensor',
            stateCharacteristic: _stateChar,
            hasFormat: true,
          ),
        ],
      );
      final reads = resolveSensorReads(
        spec: spec,
        services: [
          _discovered(charUuid: _stateChar, canRead: true, canWrite: false),
        ],
      );
      expect(reads.single.serviceUuid, _svc);
    });
  });

  test('battery reads narrow to the matched variant before the dedupe', () {
    final spec = _spec(
      entities: [
        for (final variant in const ['A', 'B'])
          _entity(
            'Battery',
            platform: 'sensor',
            deviceClass: 'battery',
            stateCharacteristic: _stateChar,
            hasFormat: true,
            valueField: 'battery_${variant.toLowerCase()}',
            variants: [variant],
          ),
      ],
    );
    final reads = resolveBatteryReads(
      spec: spec,
      services: [
        _discovered(charUuid: _stateChar, canRead: true, canWrite: false),
      ],
      matchedVariants: const ['B'],
    );
    expect(reads.single.entity!.valueField, 'battery_b');
  });

  group('resolveSensorReads', () {
    test('caps the snapshot and dedupes variant bindings by name', () {
      final spec = _spec(
        entities: [
          for (var i = 0; i < 10; i++)
            _entity(
              'Reading $i',
              platform: 'sensor',
              stateCharacteristic: _stateChar,
              hasFormat: true,
            ),
          _entity(
            'Reading 0', // variant duplicate of the first
            platform: 'sensor',
            stateCharacteristic: _stateChar,
            hasFormat: true,
          ),
        ],
      );
      final reads = resolveSensorReads(
        spec: spec,
        services: [
          _discovered(charUuid: _stateChar, canRead: true, canWrite: false),
        ],
        cap: 4,
      );
      expect(reads, hasLength(4));
      expect(
        [for (final r in reads) r.label],
        ['Reading 0', 'Reading 1', 'Reading 2', 'Reading 3'],
      );
    });

    // Two variants bind the same-named reading to ONE characteristic in
    // different formats (the dialect split the write path was narrowed
    // for). Without narrowing, the first-declared variant claimed the name
    // and the group decoded variant B's bytes with A's format.
    test('narrows to the matched variant before the name dedupe', () {
      final spec = _spec(
        entities: [
          _entity(
            'Temperature',
            platform: 'sensor',
            stateCharacteristic: _stateChar,
            hasFormat: true,
            valueField: 'temp_a',
            variants: const ['A'],
          ),
          _entity(
            'Temperature',
            platform: 'sensor',
            stateCharacteristic: _stateChar,
            hasFormat: true,
            valueField: 'temp_b',
            variants: const ['B'],
          ),
        ],
      );
      final services = [
        _discovered(charUuid: _stateChar, canRead: true, canWrite: false),
      ];
      expect(
        resolveSensorReads(
          spec: spec,
          services: services,
          matchedVariants: const ['B'],
        ).single.entity!.valueField,
        'temp_b',
      );
      expect(
        resolveSensorReads(
          spec: spec,
          services: services,
        ).single.entity!.valueField,
        'temp_a',
        reason: 'no narrowing keeps the shipped first-wins behaviour',
      );
    });

    test('battery entities are excluded — they have their own op', () {
      final spec = _spec(
        entities: [
          _entity(
            'Battery',
            platform: 'sensor',
            deviceClass: 'battery',
            stateCharacteristic: _stateChar,
            hasFormat: true,
          ),
        ],
      );
      expect(
        resolveSensorReads(
          spec: spec,
          services: [
            _discovered(charUuid: _stateChar, canRead: true, canWrite: false),
          ],
        ),
        isEmpty,
      );
    });

    test(
      'a notify-only characteristic is skipped — group reads are one-shot',
      () {
        final spec = _spec(
          entities: [
            _entity(
              'Temperature',
              platform: 'sensor',
              stateCharacteristic: _stateChar,
              hasFormat: true,
            ),
          ],
        );
        expect(
          resolveSensorReads(
            spec: spec,
            services: [
              _discovered(
                charUuid: _stateChar,
                canRead: false,
                canWrite: false,
              ),
            ],
          ),
          isEmpty,
        );
      },
    );
  });

  group('setting a colour', () {
    // A light whose colour command takes [params], as its spec declares them.
    DeviceSpecDto light(Map<String, double> params, {String? effect}) => _spec(
      category: 'light',
      services: [
        ServiceDto(
          uuid: _svc,
          name: 'Control',
          characteristics: [
            CharacteristicDto(
              uuid: _cmdChar,
              name: 'Command',
              canRead: false,
              canWrite: true,
              canNotify: false,
              commands: [
                CommandDto(
                  name: 'cmd',
                  description: 'Colour',
                  isFixed: false,
                  isEncodable: true,
                  advanced: false,
                  parameters: [
                    for (final MapEntry(key: name, value: max)
                        in params.entries)
                      ParameterDto(
                        name: name,
                        valueType: 'uint16',
                        min: 0,
                        max: max,
                        labels: effect == null ? null : [effect],
                        userSettable: true,
                      ),
                  ],
                ),
              ],
              formatFields: const [],
            ),
          ],
        ),
      ],
      entities: [
        _entity(
          'Lamp',
          platform: 'light',
          actions: [
            _action('turn_on', commandName: 'on'),
            _action(
              effect == null ? 'set_color' : 'set_effect',
              userParams: params.keys.toList(),
            ),
          ],
        ),
      ],
    );

    List<GroupWrite> set(DeviceSpecDto spec, Rgb? color) => resolveGroupWrites(
      op: GroupOp.setColor,
      spec: spec,
      services: [_discovered()],
      color: color,
    );
    const green = (r: 0, g: 255, b: 0);
    const white = (r: 255, g: 255, b: 255);

    test('a light is on, then the colour, in the parts it takes', () {
      for (final (params, sent) in [
        (
          {'red': 255.0, 'green': 255.0, 'blue': 255.0},
          {'red': 0.0, 'green': 255.0, 'blue': 0.0},
        ),
        (
          {'hue': 360.0, 'saturation': 1000.0, 'value': 1000.0},
          {'hue': 120.0, 'saturation': 1000.0, 'value': 1000.0},
        ),
      ]) {
        final spec = light(params);
        expect(supportedGroupOps(spec), contains(GroupOp.setColor));
        final writes = set(spec, green);
        expect([for (final w in writes) w.commandName], ['on', 'cmd']);
        expect(writes.last.params, sent);
      }
    });

    test('a light told only a hue is not turned on for white', () {
      final spec = light({'hue': 255});
      expect(set(spec, green), hasLength(2));
      expect(set(spec, white), isEmpty);
    });

    test('no colour, or one it cannot be told in full, sends nothing', () {
      expect(
        set(light({'red': 255, 'green': 255, 'blue': 255}), null),
        isEmpty,
      );
      final half = light({'hue': 360, 'mystery': 9});
      expect(supportedGroupOps(half), isNot(contains(GroupOp.setColor)));
      expect(set(half, green), isEmpty);
    });

    test('a light with only a rainbow has no colour to set', () {
      final spec = light({'effect': 0}, effect: 'Rainbow');
      expect(supportedGroupOps(spec), contains(GroupOp.prideMode));
      expect(supportedGroupOps(spec), isNot(contains(GroupOp.setColor)));
      expect(set(spec, green), isEmpty);
    });
  });

  group('groupReadingDisplay', () {
    test('SIG battery renders the pinned field with its SIG unit', () {
      const read = GroupRead(
        serviceUuid: batteryServiceUuid,
        charUuid: batteryLevelCharUuid,
        specBased: false,
        label: 'Battery',
      );
      expect(
        groupReadingDisplay(read, [_decoded('battery_percent', uintValue: 87)]),
        '87 %',
      );
    });

    test('spec reads follow the entity value field, scale and unit', () {
      final read = GroupRead(
        serviceUuid: _svc,
        charUuid: _stateChar,
        specBased: true,
        entity: _entity(
          'Temperature',
          platform: 'sensor',
          stateCharacteristic: _stateChar,
          hasFormat: true,
          valueField: 'temperature',
          unit: '°C',
        ),
        label: 'Temperature',
      );
      final decoded = [
        _decoded('flags', uintValue: 1),
        _decoded('temperature', uintValue: 235, scale: 0.1),
      ];
      expect(groupReadingDisplay(read, decoded), '23.5 °C');
      expect(
        groupReadingDisplay(read, decoded, show: TemperatureUnit.fahrenheit),
        '74.3 °F',
      );
    });

    test('a code-table label wins over the number', () {
      final read = GroupRead(
        serviceUuid: _svc,
        charUuid: _stateChar,
        specBased: true,
        entity: _entity(
          'State',
          platform: 'sensor',
          stateCharacteristic: _stateChar,
          hasFormat: true,
        ),
        label: 'State',
      );
      expect(
        groupReadingDisplay(read, [
          _decoded('state', uintValue: 5, valueLabel: 'heating'),
        ]),
        'heating',
      );
    });

    test('a value field the decode did not produce renders nothing', () {
      final read = GroupRead(
        serviceUuid: _svc,
        charUuid: _stateChar,
        specBased: true,
        entity: _entity(
          'Ghost',
          platform: 'sensor',
          stateCharacteristic: _stateChar,
          hasFormat: true,
          valueField: 'missing',
        ),
        label: 'Ghost',
      );
      expect(
        groupReadingDisplay(read, [_decoded('other', uintValue: 1)]),
        isNull,
      );
      expect(groupReadingDisplay(read, const []), isNull);
    });
  });

  group('switchesToConfirm', () {
    EntityDto onOff(String name, {String? platform, String? deviceClass}) =>
        _entity(
          name,
          platform: platform ?? 'switch',
          deviceClass: deviceClass,
          actions: [_action('turn_on'), _action('turn_off')],
        );

    test('names each switch the op presses, and no light', () {
      final mug = _spec(
        category: 'appliance',
        entities: [
          _entity(
            'Heating',
            platform: 'switch',
            actions: [_action('turn_off')],
          ),
          onOff('Child Lock'),
          onOff('Night Light', platform: 'light'),
        ],
      );
      expect(switchesToConfirm(GroupOp.turnOff, mug), [
        'Heating',
        'Child Lock',
      ]);
      expect(switchesToConfirm(GroupOp.turnOn, mug), ['Child Lock']);
    });

    test('an outlet is named by what it feeds, and a strip once', () {
      final strip = _spec(
        category: 'switch',
        entities: [
          onOff('Outlet 1', deviceClass: 'outlet'),
          onOff('Outlet 2', deviceClass: 'outlet'),
          onOff('Status LED'),
        ],
      );
      expect(switchesToConfirm(GroupOp.turnOn, strip), [
        'whatever it powers',
        'Status LED',
      ]);
    });

    test('light, pictures and sound need no question', () {
      for (final category in ['light', 'display', 'speaker', 'tv']) {
        final spec = _spec(category: category, entities: [onOff('Power')]);
        expect(supportedGroupOps(spec), {
          GroupOp.turnOn,
          GroupOp.turnOff,
        }, reason: category);
        expect(
          switchesToConfirm(GroupOp.turnOn, spec),
          isEmpty,
          reason: category,
        );
        expect(
          switchesToConfirm(GroupOp.turnOff, spec),
          isEmpty,
          reason: category,
        );
      }
    });

    test('a command with its own question is left out of a group', () {
      const water = EntityActionDto(
        role: 'turn_on',
        serviceUuid: 's',
        characteristicUuid: 'c',
        commandName: 'open',
        userParams: [],
        fixedParams: {},
        askFirst: AskFirstDto(
          message: 'Water flows.',
          confirmLabel: 'Start',
          params: [],
        ),
      );
      final lamp = _spec(
        category: 'light',
        entities: [
          _entity(
            'Fountain',
            platform: 'switch',
            actions: [water, _action('turn_off')],
          ),
        ],
      );
      expect(supportedGroupOps(lamp), {GroupOp.turnOff});
      expect(switchesToConfirm(GroupOp.turnOn, lamp), isEmpty);
    });

    // A spec pack can be newer than the app.
    test('a kind the app has never heard of is asked about', () {
      for (final category in [null, 'espresso_machine']) {
        final spec = _spec(category: category, entities: [onOff('Boiler')]);
        expect(switchesToConfirm(GroupOp.turnOn, spec), ['Boiler']);
      }
    });

    test('only on and off ask', () {
      final spec = _spec(category: 'switch', entities: [onOff('Relay')]);
      for (final op in GroupOp.values) {
        final asks = op == GroupOp.turnOn || op == GroupOp.turnOff;
        expect(
          switchesToConfirm(op, spec),
          asks ? ['Relay'] : isEmpty,
          reason: op.name,
        );
      }
    });

    test('nothing is asked about a lock, which is sent nothing', () {
      final lock = _spec(category: 'lock', entities: [onOff('Bolt')]);
      expect(switchesToConfirm(GroupOp.turnOff, lock), isEmpty);
    });
  });
}
