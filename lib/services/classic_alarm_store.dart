// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../src/rust/api/classic_api.dart' show ClassicAlarmDto;

/// An alarm the app asked a device to keep. Devices like the pill boxes
/// cannot say what they hold, so what was asked is all there is to show.
@immutable
class ClassicAlarm {
  final int hour;
  final int minute;
  final bool on;

  /// The day a one-off rings; null for one that repeats.
  final DateTime? date;

  /// The days a repeating one rings, as [DateTime.weekday] counts them.
  final Set<int> weekdays;

  static const everyDay = {1, 2, 3, 4, 5, 6, 7};

  const ClassicAlarm({
    required this.hour,
    required this.minute,
    this.on = true,
    this.weekdays = everyDay,
  }) : date = null;

  const ClassicAlarm._once({
    required this.hour,
    required this.minute,
    this.on = true,
    required DateTime this.date,
  }) : weekdays = const {};

  /// One that rings once, the next time it is [hour]:[minute].
  factory ClassicAlarm.once(int hour, int minute, DateTime now) {
    final today = DateTime(now.year, now.month, now.day, hour, minute);
    return ClassicAlarm._once(
      hour: hour,
      minute: minute,
      date: today.isAfter(now)
          ? today
          : DateTime(now.year, now.month, now.day + 1, hour, minute),
    );
  }

  bool get daily => weekdays.length == everyDay.length;

  /// A one-off whose time has been and gone.
  bool isPast(DateTime now) => date != null && !date!.isAfter(now);

  /// This one switched [on] or off. A one-off switched on rings next time
  /// round, not on a day already gone.
  ClassicAlarm switched(bool on, DateTime now) {
    final date = on && isPast(now)
        ? ClassicAlarm.once(hour, minute, now).date
        : this.date;
    return date == null
        ? ClassicAlarm(hour: hour, minute: minute, on: on, weekdays: weekdays)
        : ClassicAlarm._once(hour: hour, minute: minute, on: on, date: date);
  }

  /// How the device is told of it, on the day [now].
  ClassicAlarmDto toDto(DateTime now) {
    final day = date ?? now;
    return ClassicAlarmDto(
      weekdays: Uint8List.fromList(weekdays.toList()),
      year: day.year,
      month: day.month,
      day: day.day,
      hour: hour,
      minute: minute,
    );
  }

  Map<String, Object?> toJson() => {
    'hour': hour,
    'minute': minute,
    'on': on,
    if (date case final date?)
      'date': date.toIso8601String()
    else if (!daily)
      'weekdays': weekdays.toList(),
  };

  static ClassicAlarm? fromJson(Object? json) {
    if (json case {
      'hour': final int hour,
      'minute': final int minute,
      'on': final bool on,
    } when hour >= 0 && hour < 24 && minute >= 0 && minute < 60) {
      final date = json['date'];
      final day = date is String ? DateTime.tryParse(date) : null;
      // Not turned into a daily one by a date that cannot be read.
      if (date != null && day == null) return null;
      if (day != null) {
        return ClassicAlarm._once(
          hour: hour,
          minute: minute,
          on: on,
          date: day,
        );
      }
      final days = json['weekdays'];
      if (days == null) return ClassicAlarm(hour: hour, minute: minute, on: on);
      if (days is! List || days.isEmpty || !days.every(everyDay.contains)) {
        return null;
      }
      return ClassicAlarm(
        hour: hour,
        minute: minute,
        on: on,
        weekdays: days.cast<int>().toSet(),
      );
    }
    return null;
  }
}

/// The alarms asked of one device, and whether it has been sent them.
@immutable
class ClassicAlarmList {
  final List<ClassicAlarm> alarms;
  final bool sent;

  const ClassicAlarmList(this.alarms, {required this.sent});
}

class ClassicAlarmStore {
  final SharedPreferences _prefs;
  final String _key;

  ClassicAlarmStore(this._prefs, {required String device})
    : _key = 'classic_alarms_v1:$device';

  /// Null when the app has never set this device's alarms.
  ClassicAlarmList? load() {
    final raw = _prefs.getString(_key);
    if (raw == null) return null;
    try {
      if (jsonDecode(raw) case {
        'alarms': final List<Object?> alarms,
        'sent': final bool sent,
      }) {
        final read = [for (final a in alarms) ?ClassicAlarm.fromJson(a)];
        // One lost means the device no longer matches the list.
        return ClassicAlarmList(
          read,
          sent: sent && read.length == alarms.length,
        );
      }
    } on FormatException {
      // Unreadable is as good as never set: it asks before replacing.
    }
    return null;
  }

  Future<void> save(ClassicAlarmList list) => _prefs.setString(
    _key,
    jsonEncode({
      'alarms': [for (final a in list.alarms) a.toJson()],
      'sent': list.sent,
    }),
  );
}
