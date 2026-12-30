// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// The phone's time, as a device's own clock command takes it.
import '../services/spec_codec.dart';
import 'value_format.dart';

/// The phone's time as [command] takes it: the parameters whose names say what
/// part of the time they are.
Map<String, double> phoneClockParams(CommandDto command, DateTime now) {
  final offset = now.timeZoneOffset.inMinutes;
  return {
    for (final p in command.parameters)
      if (p.userSettable && p.default_ == null)
        if (switch (p.name) {
              'hour' || 'hours' => now.hour,
              'minute' || 'minutes' => now.minute,
              'second' || 'seconds' => now.second,
              'day' => now.day,
              'month' => now.month,
              'year' => (p.max ?? 9999) < 100 ? now.year % 100 : now.year,
              // Monday is 1, as in Dart, on every device that asks.
              'day_of_week' => now.weekday,
              'weekday' when p.min == 1 && p.max == 7 => now.weekday,
              // The day as a flag, Monday the lowest.
              'weekdays' => 1 << (now.weekday - 1),
              'epoch' ||
              'unix_time' ||
              'timestamp' => now.millisecondsSinceEpoch ~/ 1000,
              'tz_sign' => offset < 0 ? 0 : 1,
              'tz_offset_minutes' => offset.abs(),
              'language' => 0,
              _ => null,
            }
            case final value?)
          p.name: value.toDouble(),
  };
}

const _clockWords = {'clock', 'time', 'date', 'datetime', 'rtc'};
const _otherWords = {
  'timer', 'alarm', 'schedule', 'countdown', 'start', 'duration', //
};
const _epochNames = {'epoch', 'unix_time', 'timestamp'};

/// Everything [command] asks for, when it is a clock being set and [now]
/// answers all of it. Null when anything about it would be a guess: a clock
/// set wrong is worse than one set by hand.
Map<String, double>? clockFill(CommandDto command, DateTime now) {
  final words = command.name.toLowerCase().split('_').toSet();
  if (words.intersection(_clockWords).isEmpty ||
      words.intersection(_otherWords).isNotEmpty) {
    return null;
  }
  final open = [
    for (final p in command.parameters)
      if (p.userSettable && p.default_ == null) p,
  ];
  final values = phoneClockParams(command, now);
  if (open.any((p) => !values.containsKey(p.name))) return null;

  final names = {for (final p in open) p.name};
  final said = [
    command.description,
    for (final p in command.parameters) ?p.description,
  ].join(' ');
  if (names.length == 1 && _epochNames.contains(names.single)) {
    // Not every count starts in 1970, and some are of the time on the wall.
    if (RegExp('minus|local (wall|time)').hasMatch(said)) return null;
  } else {
    const allowed = {
      'year', 'month', 'day', 'hour', 'hours', 'minute', 'minutes', //
      'second', 'seconds', 'day_of_week', 'weekday',
    };
    if (!names.containsAll({'year', 'month', 'day'}) ||
        !(names.contains('hour') || names.contains('hours')) ||
        !(names.contains('minute') || names.contains('minutes')) ||
        !allowed.containsAll(names) ||
        said.contains('UTC')) {
      return null;
    }
  }
  for (final p in open) {
    // From Monday as 1, or from who knows what.
    if (p.name == 'day_of_week' && (p.min != 1 || p.max != 7)) return null;
    final range = rangeFor(p.valueType, p.min, p.max);
    final value = values[p.name]!;
    if (value < range.min || value > range.max) return null;
  }
  return values;
}
