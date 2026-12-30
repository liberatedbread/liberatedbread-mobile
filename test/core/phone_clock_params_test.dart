// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// Which commands the phone can answer whole, and that it leaves the rest.
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/core/phone_clock_params.dart';
import 'package:liberated_bread_mobile/services/spec_codec.dart';

typedef _Field = (String name, double? min, double? max);

const _calendar = <_Field>[
  ('month', 1, 12),
  ('day', 1, 31),
  ('hour', 0, 23),
  ('minute', 0, 59),
  ('second', 0, 59),
];

CommandDto _command(
  String name,
  List<_Field> fields, {
  String description = '',
  String valueType = 'uint8',
  String? fieldDescription,
}) => CommandDto(
  name: name,
  description: description,
  parameters: [
    for (final (name, min, max) in fields)
      ParameterDto(
        name: name,
        valueType: name == 'year' && (max ?? 0) > 255 ? 'uint16' : valueType,
        min: min,
        max: max,
        description: fieldDescription,
        userSettable: true,
      ),
  ],
  isFixed: false,
  isEncodable: true,
  advanced: false,
);

void main() {
  // A Wednesday.
  final now = DateTime(2026, 12, 30, 14, 5, 9);
  const date = {'month': 12.0, 'day': 30.0};
  const time = {'hour': 14.0, 'minute': 5.0, 'second': 9.0};

  test('a full year and a two-digit one', () {
    expect(
      clockFill(
        _command('set_clock', [('year', 2000, 2099), ..._calendar]),
        now,
      ),
      {'year': 2026, ...date, ...time},
    );
    expect(
      clockFill(_command('set_clock', [('year', 0, 99), ..._calendar]), now),
      {'year': 26, ...date, ...time},
    );
  });

  test('a year in a byte could be counted from anywhere', () {
    for (final year in const <_Field>[('year', 0, 255), ('year', null, null)]) {
      expect(clockFill(_command('set_clock', [year, ..._calendar]), now), null);
    }
  });

  test('a weekday only where Monday is 1', () {
    Map<String, double>? fill(_Field weekday) => clockFill(
      _command('set_time', [('year', 0, 99), ..._calendar, weekday]),
      now,
    );
    expect(fill(('weekday', 1, 7))!['weekday'], 3);
    expect(fill(('day_of_week', 1, 7))!['day_of_week'], 3);
    expect(fill(('weekday', 0, 6)), null);
    expect(fill(('day_of_week', 0, 6)), null);
  });

  test('seconds since 1970, unless the spec counts them another way', () {
    Map<String, double>? fill(String description) => clockFill(
      _command(
        'set_time',
        [('unix_time', null, null)],
        valueType: 'uint32',
        fieldDescription: description,
      ),
      now,
    );
    expect(fill('Seconds since 1970, UTC.'), {
      'unix_time': now.millisecondsSinceEpoch ~/ 1000,
    });
    expect(fill('Unix seconds minus 1262304000.'), null);
    expect(fill('Local wall-clock seconds, local time as if UTC.'), null);
  });

  test('a calendar in UTC is not the time on this phone', () {
    expect(
      clockFill(
        _command('set_clock', [
          ('year', 0, 99),
          ..._calendar,
        ], description: 'The current UTC date-time.'),
        now,
      ),
      null,
    );
  });

  test('anything it does not know, and anything that is not a clock', () {
    const year = ('year', 0.0, 99.0);
    expect(
      clockFill(
        _command('set_clock', [year, ..._calendar, ('checksum', 0, 127)]),
        now,
      ),
      null,
    );
    expect(clockFill(_command('set_clock', _calendar), now), null);
    expect(clockFill(_command('set_timer', [year, ..._calendar]), now), null);
    expect(
      clockFill(_command('set_start_time', [year, ..._calendar]), now),
      null,
    );
    expect(clockFill(_command('read_clock', const []), now), null);
  });
}
