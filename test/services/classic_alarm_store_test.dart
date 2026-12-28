// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/services/classic_alarm_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final noon = DateTime(2026, 12, 31, 12);

  test('a one-off rings the next time round, over a year end too', () {
    expect(ClassicAlarm.once(12, 1, noon).date, DateTime(2026, 12, 31, 12, 1));
    expect(ClassicAlarm.once(12, 0, noon).date, DateTime(2027, 1, 1, 12));
    final past = ClassicAlarm.once(8, 0, DateTime(2026, 12, 30, 7));
    expect(past.isPast(noon), isTrue);
    expect(past.switched(true, noon).date, DateTime(2027, 1, 1, 8));
    expect(const ClassicAlarm(hour: 8, minute: 0).isPast(noon), isFalse);
  });

  test('chosen days are kept, switched off and on too', () {
    const alarm = ClassicAlarm(hour: 8, minute: 0, weekdays: {1, 7});
    final back = ClassicAlarm.fromJson(
      alarm.switched(false, noon).switched(true, noon).toJson(),
    )!;
    expect(back.weekdays, {1, 7});
    expect((back.daily, back.on), (false, true));
    expect(back.toDto(noon).weekdays, [1, 7]);
    // Never turned into a daily one by days that cannot be read.
    for (final days in [
      <int>[],
      [0],
      [8],
      ['1'],
      'Mon',
    ]) {
      final json = {...alarm.toJson(), 'weekdays': days};
      expect(ClassicAlarm.fromJson(json), isNull, reason: '$days');
    }
  });

  test(
    'a list comes back as it was; one that lost an alarm is unsent',
    () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final store = ClassicAlarmStore(prefs, device: 'box');
      expect(store.load(), isNull);
      await store.save(
        ClassicAlarmList([
          const ClassicAlarm(hour: 8, minute: 30, on: false),
          ClassicAlarm.once(9, 0, noon),
        ], sent: true),
      );
      final back = store.load()!;
      expect(back.sent, isTrue);
      expect((back.alarms[0].hour, back.alarms[0].on), (8, false));
      expect(back.alarms[1].date, DateTime(2027, 1, 1, 9));
      expect(ClassicAlarmStore(prefs, device: 'other').load(), isNull);

      await prefs.setString(
        'classic_alarms_v1:box',
        '{"alarms":[{"hour":9,"minute":0,"on":true,"date":"soon"}],"sent":true}',
      );
      expect(store.load()!.alarms, isEmpty);
      expect(store.load()!.sent, isFalse);
      await prefs.setString('classic_alarms_v1:box', '{');
      expect(store.load(), isNull);
    },
  );
}
