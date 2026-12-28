// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/core/action_confirmation.dart';
import 'package:liberated_bread_mobile/services/spec_codec.dart';

NetworkActionDto _action({
  String? confirm = 'Sure?',
  List<String> values = const [],
  List<String> params = const [],
}) => NetworkActionDto(
  role: 'turn_on',
  commandName: 'power_on',
  transport: 'plain_udp_text',
  userParams: params,
  readBack: const [],
  credentials: const [],
  instanceParams: const [],
  confirm: confirm,
  confirmValues: values,
);

void main() {
  test('only the listed values are asked about', () {
    final mode = _action(values: const ['2', '254'], params: const ['mode']);
    expect(confirmationFor(mode, const {'mode': '2'}), 'Sure?');
    expect(confirmationFor(mode, const {'mode': '2.0'}), 'Sure?');
    expect(confirmationFor(mode, const {'mode': '1'}), isNull);
    expect(confirmationFor(mode, const {}), 'Sure?');
    expect(confirmationFor(_action(), const {}), 'Sure?');
    expect(confirmationFor(_action(confirm: null), const {}), isNull);
  });
}
