// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/core/ha_sensor_mapping.dart';
import 'package:liberated_bread_mobile/core/unit_display.dart';
import 'package:liberated_bread_mobile/models/ha_sensor.dart';
import 'package:liberated_bread_mobile/services/spec_codec.dart';

const _statusChar = CharacteristicDto(
  uuid: '0000fff2-0000-1000-8000-00805f9b34fb',
  name: 'Status',
  canRead: true,
  canWrite: false,
  canNotify: true,
  commands: [],
  formatFields: [],
);

const _customChar = CharacteristicDto(
  uuid: '12345678-9abc-def0-1234-56789abcdef0',
  name: 'Environment',
  canRead: true,
  canWrite: false,
  canNotify: false,
  commands: [],
  formatFields: [],
);

void main() {
  // The card and the HA registration used to keep separate alias tables
  // that had already drifted ('°c' was HA-only): a spelling in one table
  // only puts '°C' on the card while HA registers the raw unit and drops
  // the temperature class. One table now; 'k' is the only HA-only extra.
  test('HA unit spellings agree with the card for every alias', () {
    for (final unit in const [
      'c', 'C', 'degC', '°c', '°C', 'f', 'F', 'degF', '°f', '°F', //
      'lux', 'lx', 'percent', 'pct', '%', 'hPa', 'W', 'mV', 'dBm',
    ]) {
      expect(normalizeHaUnit(unit), displayUnit(unit), reason: unit);
    }
    expect(displayUnit('°c'), '°C');
    expect(normalizeHaUnit('k'), 'K');
    expect(haClassAndUnit('temperature', 'degC'), (
      deviceClass: 'temperature',
      unit: '°C',
    ));
  });

  group('haUniqueId', () {
    test('uses the assigned number for Bluetooth-base UUIDs', () {
      expect(
        haUniqueId(
          'AA:BB:CC',
          '0000fff2-0000-1000-8000-00805f9b34fb',
          'power_state',
        ),
        'ogiot_aa_bb_cc_fff2_power_state',
      );
    });

    test('uses the first 8 hex chars for vendor UUIDs', () {
      expect(
        haUniqueId('d1', '12345678-9abc-def0-1234-56789abcdef0', 'temp'),
        'ogiot_d1_12345678_temp',
      );
    });

    test('keeps several characteristics of one UUID apart', () {
      const uuid = '00002a6e-0000-1000-8000-00805f9b34fb';
      expect(haUniqueId('d', uuid, 't'), 'ogiot_d_2a6e_t');
      expect(haUniqueId('d', '$uuid#1', 't'), 'ogiot_d_2a6e_1_t');
      expect(haUniqueId('d', '$uuid#2', 't'), 'ogiot_d_2a6e_2_t');
    });

    test('same field name on two characteristics stays unique', () {
      final a = haUniqueId('d', _statusChar.uuid, 'level');
      final b = haUniqueId('d', _customChar.uuid, 'level');
      expect(a, isNot(b));
    });
  });

  group('isReading', () {
    DecodedValueDto field(String name, {String? unit}) => DecodedValueDto(
      name: name,
      valueType: 'uint',
      display: '1',
      uintValue: 1,
      unit: unit,
    );

    test('no part of a packet is one', () {
      for (final name in const [
        // Framing.
        'header', 'frame_header', 'payload_length', 'raw_length_plus_one', //
        'opcode', 'opcode_echo', 'command', 'cmd_id', 'message_type', 'type',
        'sequence', 'frame_counter', 'request_id', 'start_of_frame', 'prefix',
        // Checksums.
        'checksum', 'xor_checksum', 'crc_low', 'crc16',
        // Bytes without a meaning.
        'reserved', 'reserved2', 'reserved_17', 'unknown', 'unknown_3_4',
        'observed_zero_padding', 'v3_trailing_byte', 'Reserved',
        // Key exchanges.
        'challenge', 'session_nonce', 'step2_seed', 'device_salt',
        'validation_key', 'device_public_key', 'signature', 'dsk', 'udsk',
      ]) {
        expect(isReading(field(name)), isFalse, reason: name);
      }
    });

    test('a name that only looks alike still is', () {
      for (final name in const [
        'blind_length', 'length', 'body_type', 'child_lock', 'head_position', //
        'error_flag', 'unit_flag', 'event_type', 'workout_type', 'probe_type',
        'frame_style', 'salt_level', 'time_signature', 'last_command',
        'battery_raw', 'raw_temperature', 'type_c_power', 'keypad_locked',
        'seed_type', 'status', 'session_id', 'markers',
      ]) {
        expect(isReading(field(name)), isTrue, reason: name);
      }
    });

    test('a declared unit settles it, unless what it counts is bytes', () {
      expect(isReading(field('unknown_3', unit: 'V')), isTrue);
      expect(isReading(field('unknown_3', unit: '')), isFalse);
      expect(isReading(field('payload_length', unit: 'bytes')), isFalse);
      expect(isReading(field('download_size', unit: 'bytes')), isTrue);
    });
  });

  group('mapDecodedValue', () {
    test('bool becomes a binary_sensor with bool state', () {
      final sensor = mapDecodedValue(
        deviceId: 'AA:BB',
        deviceName: 'Bulb',
        specChar: _statusChar,
        value: const DecodedValueDto(
          name: 'power_state',
          valueType: 'bool',
          display: 'on',
          boolValue: true,
        ),
      );
      expect(sensor.type, 'binary_sensor');
      expect(sensor.state, true);
      expect(sensor.deviceClass, isNull);
      expect(sensor.unitOfMeasurement, isNull);
      expect(sensor.name, 'Bulb Status Power state');
      expect(sensor.icon, 'mdi:lightbulb');
    });

    test('battery field maps to battery device class with %', () {
      final sensor = mapDecodedValue(
        deviceId: 'AA:BB',
        deviceName: 'Bulb',
        specChar: _statusChar,
        value: const DecodedValueDto(
          name: 'battery_percent',
          valueType: 'uint',
          display: '85',
          uintValue: 85,
          rawNumber: 85.0,
          decodedNumber: 85.0,
          decodedText: '85',
          decimals: 0,
        ),
      );
      expect(sensor.type, 'sensor');
      expect(sensor.state, 85);
      expect(sensor.deviceClass, 'battery');
      expect(sensor.unitOfMeasurement, '%');
      expect(sensor.icon, 'mdi:battery');
    });

    test('plain numeric field is a unitless sensor', () {
      final sensor = mapDecodedValue(
        deviceId: 'AA:BB',
        deviceName: 'Bulb',
        specChar: _statusChar,
        value: const DecodedValueDto(
          name: 'brightness',
          valueType: 'uint',
          display: '80',
          uintValue: 80,
          rawNumber: 80.0,
          decodedNumber: 80.0,
          decodedText: '80',
          decimals: 0,
        ),
      );
      expect(sensor.type, 'sensor');
      expect(sensor.state, 80);
      expect(sensor.deviceClass, isNull);
      expect(sensor.icon, 'mdi:lightbulb');
    });

    test('numeric temperature gets the icon but no device class', () {
      // Specs carry no unit info, so °C vs °F is unknowable and HA rejects a
      // unitless `temperature` device class for statistics.
      final temp = mapDecodedValue(
        deviceId: 'd',
        deviceName: 'Env',
        specChar: _customChar,
        value: const DecodedValueDto(
          name: 'temperature',
          valueType: 'int',
          display: '21',
          intValue: 21,
          rawNumber: 21.0,
          decodedNumber: 21.0,
          decodedText: '21',
          decimals: 0,
        ),
      );
      expect(temp.deviceClass, isNull);
      expect(temp.icon, 'mdi:thermometer');
      expect(temp.state, 21);
    });

    test('string-valued temperature field gets no device class', () {
      // A string state on a numeric device class is an invalid HA state.
      final temp = mapDecodedValue(
        deviceId: 'd',
        deviceName: 'Env',
        specChar: _customChar,
        value: const DecodedValueDto(
          name: 'temperature_label',
          valueType: 'string',
          display: 'warm',
          stringValue: 'warm',
        ),
      );
      expect(temp.deviceClass, isNull);
      expect(temp.state, 'warm');
    });

    test('numeric humidity gets the device class and % unit', () {
      final humidity = mapDecodedValue(
        deviceId: 'd',
        deviceName: 'Env',
        specChar: _customChar,
        value: const DecodedValueDto(
          name: 'humidity',
          valueType: 'uint',
          display: '40',
          uintValue: 40,
          rawNumber: 40.0,
          decodedNumber: 40.0,
          decodedText: '40',
          decimals: 0,
        ),
      );
      expect(humidity.deviceClass, 'humidity');
      // HA numeric device classes need a unit.
      expect(humidity.unitOfMeasurement, '%');
    });

    test('string-valued humidity field gets no device class or unit', () {
      final humidity = mapDecodedValue(
        deviceId: 'd',
        deviceName: 'Env',
        specChar: _customChar,
        value: const DecodedValueDto(
          name: 'humidity_status',
          valueType: 'string',
          display: 'dry',
          stringValue: 'dry',
        ),
      );
      expect(humidity.deviceClass, isNull);
      expect(humidity.unitOfMeasurement, isNull);
      expect(humidity.state, 'dry');
    });

    test('non-numeric value falls back to display text', () {
      final sensor = mapDecodedValue(
        deviceId: 'd',
        deviceName: 'Dev',
        specChar: _customChar,
        value: const DecodedValueDto(
          name: 'mode',
          valueType: 'string',
          display: 'eco',
        ),
      );
      expect(sensor.type, 'sensor');
      expect(sensor.state, 'eco');
    });

    test('webhook payloads have the expected shape', () {
      final sensor = mapDecodedValue(
        deviceId: 'AA:BB',
        deviceName: 'Bulb',
        specChar: _statusChar,
        value: const DecodedValueDto(
          name: 'battery_percent',
          valueType: 'uint',
          display: '85',
          uintValue: 85,
          rawNumber: 85.0,
          decodedNumber: 85.0,
          decodedText: '85',
          decimals: 0,
        ),
      );
      expect(sensor.toWebhookJson(), {
        'unique_id': 'ogiot_aa_bb_fff2_battery_percent',
        'name': 'Bulb Status Battery percent',
        'type': 'sensor',
        'state': 85,
        'device_class': 'battery',
        'unit_of_measurement': '%',
        'state_class': 'measurement',
        'entity_category': 'diagnostic',
        'icon': 'mdi:battery',
        'attributes': <String, dynamic>{},
      });
      expect(sensor.toState().toWebhookJson(), {
        'unique_id': 'ogiot_aa_bb_fff2_battery_percent',
        'type': 'sensor',
        'state': 85,
        'icon': 'mdi:battery',
        'attributes': <String, dynamic>{},
      });
    });
  });

  group('mapDecodedValue reads the spec rather than guessing', () {
    HaSensorRegistration map(DecodedValueDto value) => mapDecodedValue(
      deviceId: 'd',
      deviceName: 'Env',
      specChar: _customChar,
      value: value,
    );

    DecodedValueDto number(String name, double value, {String? unit}) =>
        DecodedValueDto(
          name: name,
          valueType: 'float',
          display: '$value',
          rawNumber: value,
          decodedNumber: value,
          decimals: 1,
          unit: unit,
        );

    test('asks for statistics only on what goes up and down', () {
      expect(map(number('temperature', 21, unit: 'C')).stateClass, isNotNull);
      expect(map(number('supply', 12, unit: 'V')).stateClass, 'measurement');
      // A running total averaged is a wrong chart nobody can correct later.
      expect(map(number('energy', 5, unit: 'kWh')).stateClass, isNull);
      expect(map(number('odometer', 5, unit: 'km')).stateClass, isNull);
      expect(map(number('level', 5)).stateClass, isNull);
    });

    test('a switch never claims statistics: HA refuses the sensor', () {
      final sensor = map(
        const DecodedValueDto(
          name: 'battery_low',
          valueType: 'bool',
          display: 'on',
          boolValue: true,
        ),
      );
      expect(sensor.toWebhookJson(), isNot(contains('state_class')));
    });

    test('a number that is not one is sent as unknown', () {
      // jsonEncode throws on these, which failed every reading beside them.
      for (final value in [double.nan, double.infinity]) {
        final sensor = map(number('temperature', value, unit: 'C'));
        expect(sensor.state, isNull);
        expect(sensor.unitOfMeasurement, '°C');
      }
    });

    test('forwards the DECODED value, not the wire integer', () {
      // The state a device sends and the state HA records for good must be
      // the same quantity. Forwarding the raw byte put centidegrees into
      // long-term statistics, where they are not correctable later — the app
      // rendered 23.5 °C on screen and HA charted 2350.
      final sensor = map(
        const DecodedValueDto(
          name: 'temperature',
          valueType: 'int',
          display: '2350',
          intValue: 2350,
          rawNumber: 2350.0,
          decodedNumber: 23.5,
          decodedText: '23.50',
          decimals: 2,
          scale: 0.01,
          unit: '°C',
        ),
      );
      expect(sensor.state, 23.5);
      expect(sensor.unitOfMeasurement, '°C');
      expect(
        sensor.deviceClass,
        'temperature',
        reason: 'the spec now supplies the unit that makes the class valid',
      );
    });

    test('applies an offset scaling', () {
      final sensor = map(
        const DecodedValueDto(
          name: 'temp_raw',
          valueType: 'uint',
          display: '100',
          uintValue: 100,
          rawNumber: 100.0,
          decodedNumber: 135.0,
          decodedText: '135.0',
          decimals: 1,
          scale: 0.5,
          valueOffset: 85,
          unit: '°F',
        ),
      );
      expect(sensor.state, 135.0);
      expect(sensor.deviceClass, 'temperature');
      expect(sensor.unitOfMeasurement, '°F');
    });

    test('an untransformed field still sends an int, not a double', () {
      // 85 reads better than 85.0 in HA, and this is the common case: 69 of
      // the 92 bundled format fields declare no number semantics at all.
      expect(
        map(
          const DecodedValueDto(
            name: 'brightness',
            valueType: 'uint',
            display: '80',
            uintValue: 80,
            rawNumber: 80.0,
            decodedNumber: 80.0,
            decodedText: '80',
            decimals: 0,
          ),
        ).state,
        isA<int>().having((s) => s, 'value', 80),
      );
    });

    test('a transform with decimals does not leak float error', () {
      // 23 * 0.1 is 2.3000000000000003 in binary floating point, and that is
      // what reached the server.
      final sensor = map(
        const DecodedValueDto(
          name: 'level',
          valueType: 'uint',
          display: '23',
          uintValue: 23,
          rawNumber: 23.0,
          decodedNumber: 2.3000000000000003,
          decodedText: '2.3',
          decimals: 1,
          scale: 0.1,
        ),
      );
      expect(sensor.state, 2.3);
    });

    test('a float32 reading keeps the places Rust rendered it at', () {
      // The Hot Wheels portal's `speed_raw` is a bare float32 (b0 1c 14 3e)
      // with no scale or offset, so the transform implies no decimals — and
      // recomputing them here rounded 0.1446 into HA as 0. Rust already said
      // how many places the reading has; the forwarder sends those.
      final sensor = map(
        const DecodedValueDto(
          name: 'speed_raw',
          valueType: 'float',
          display: '0.14464068412780762',
          rawNumber: 0.14464068412780762,
          decodedNumber: 0.14464068412780762,
          decodedText: '0.144641',
          decimals: 6,
        ),
      );
      expect(sensor.state, isA<double>().having((s) => s, 'value', 0.144641));
    });

    test('a reading Rust gave no decimals still derives them', () {
      // A DTO built without the field's number semantics in hand (decimals
      // null) falls back to the transform's own places.
      final sensor = map(
        const DecodedValueDto(
          name: 'level',
          valueType: 'uint',
          display: '23',
          uintValue: 23,
          rawNumber: 23.0,
          decodedNumber: 2.3000000000000003,
          decodedText: '2.3',
          scale: 0.1,
        ),
      );
      expect(sensor.state, 2.3);
    });

    test(
      'a declared unit overrides the conventional one, and drops the class',
      () {
        // `battery_voltage` in millivolts is not a percentage. The name-only
        // mapping labelled it one, and HA charted volts as a battery level.
        final sensor = map(
          const DecodedValueDto(
            name: 'battery_voltage',
            valueType: 'uint',
            display: '3700',
            uintValue: 3700,
            rawNumber: 3700.0,
            decodedNumber: 3700.0,
            decodedText: '3700',
            decimals: 0,
            unit: 'mV',
          ),
        );
        expect(sensor.deviceClass, isNull);
        expect(sensor.unitOfMeasurement, 'mV');
        expect(sensor.state, 3700);
      },
    );

    test('a unit that follows a device setting is never stated', () {
      // The same raw 165 is 165 °C or 165 °F depending on the device's own
      // configuration, so neither the unit nor the class can be claimed.
      final sensor = map(
        const DecodedValueDto(
          name: 'probe_temperature',
          valueType: 'uint',
          display: '165',
          uintValue: 165,
          rawNumber: 165.0,
          decodedNumber: 165.0,
          decodedText: '165',
          decimals: 0,
          unit: 'C',
          unitSource: 'device_setting',
        ),
      );
      expect(sensor.unitOfMeasurement, isNull);
      expect(sensor.deviceClass, isNull);
      expect(sensor.state, 165);
    });

    test('an enumerated field forwards its name, not its code', () {
      // HA automations and history key on the state string; "5" is only
      // meaningful with the spec open.
      final sensor = map(
        const DecodedValueDto(
          name: 'liquid_state',
          valueType: 'uint',
          display: '5',
          uintValue: 5,
          rawNumber: 5.0,
          decodedNumber: 5.0,
          decodedText: '5',
          decimals: 0,
          valueLabel: 'heating',
        ),
      );
      expect(sensor.state, 'heating');
      expect(sensor.deviceClass, isNull, reason: 'a name is not a measurement');
      expect(sensor.unitOfMeasurement, isNull);
    });

    test('spec unit spellings are normalized to what HA accepts', () {
      // Specs write C, °C and degC across the catalogue; HA knows one.
      for (final spelling in ['C', '°C', 'degC']) {
        final sensor = map(
          DecodedValueDto(
            name: 'temperature',
            valueType: 'int',
            display: '21',
            intValue: 21,
            rawNumber: 21.0,
            decodedNumber: 21.0,
            decodedText: '21',
            decimals: 0,
            unit: spelling,
          ),
        );
        expect(sensor.unitOfMeasurement, '°C', reason: spelling);
        expect(sensor.deviceClass, 'temperature', reason: spelling);
      }
    });
  });
}
