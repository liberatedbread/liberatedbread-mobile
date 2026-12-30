// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/core/plain_commands.dart';
import 'package:liberated_bread_mobile/services/spec_codec.dart';

void main() {
  bool plain(String name, [List<ParameterDto> parameters = const []]) =>
      isPlainCommand(
        CommandDto(
          name: name,
          description: '',
          parameters: parameters,
          isFixed: parameters.isEmpty,
          isEncodable: true,
          advanced: false,
        ),
        DateTime(2026),
      );

  test('talk between app and device is not plain, wherever the word is', () {
    expect(plain('set_celsius'), isTrue);
    for (final name in [
      'serial_number_read',
      'trigger_sensor_read',
      'get_battery',
      'im_here_poll',
      'set_packet_ack',
      'v2_request_serial',
      'delete_measurements',
    ]) {
      expect(plain(name), isFalse, reason: name);
    }
  });

  test('what a blind or a valve must have first is plain', () {
    // Nothing else gives them their PIN.
    expect(plain('login'), isTrue);
    expect(plain('authenticate'), isTrue);
  });

  test('every value left to the user must be a choice or a stated range', () {
    ParameterDto p(
      String type, {
      double? min,
      double? max,
      double? byDefault,
    }) => ParameterDto(
      name: 'value',
      valueType: type,
      min: min,
      max: max,
      default_: byDefault,
      userSettable: true,
    );
    expect(plain('set_interval', [p('uint8', min: 1, max: 10)]), isTrue);
    expect(plain('set_interval', [p('uint8', byDefault: 5)]), isTrue);
    expect(plain('set_sound', [p('bool')]), isTrue);
    expect(plain('set_interval', [p('uint8')]), isFalse);
    expect(plain('set_interval', [p('uint8', min: 1)]), isFalse);
    expect(plain('set_target', [p('bytes', min: 0, max: 1)]), isFalse);
  });
}
