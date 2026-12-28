// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/error_text.dart';
import '../core/log.dart';
import '../providers/saved_device_provider.dart';
import '../services/classic_alarm_store.dart';
import '../services/classic_device_client.dart';
import 'confirm_dialog.dart';

enum _Repeat { daily, weekdays, once }

const _dayNames = {
  DateTime.monday: 'Mon',
  DateTime.tuesday: 'Tue',
  DateTime.wednesday: 'Wed',
  DateTime.thursday: 'Thu',
  DateTime.friday: 'Fri',
  DateTime.saturday: 'Sat',
  DateTime.sunday: 'Sun',
};

/// The alarms a device keeps and rings by itself, with no phone near.
///
/// Every change goes to the device at once, as the whole list: a slot left
/// alone would keep ringing whatever it last held.
class ClassicAlarmsCard extends ConsumerStatefulWidget {
  final ClassicDeviceClient client;

  /// What to file the list under.
  final String device;

  const ClassicAlarmsCard({
    super.key,
    required this.client,
    required this.device,
  });

  @override
  ConsumerState<ClassicAlarmsCard> createState() => _ClassicAlarmsCardState();
}

class _ClassicAlarmsCardState extends ConsumerState<ClassicAlarmsCard> {
  late final ClassicAlarmStore _store = ClassicAlarmStore(
    ref.read(sharedPreferencesProvider),
    device: widget.device,
  );
  late ClassicAlarmList? _list = _store.load();
  bool _sending = false;
  String? _error;

  List<ClassicAlarm> get _alarms => _list?.alarms ?? const [];

  Future<void> _change(List<ClassicAlarm> alarms) async {
    if (_list == null) {
      final replace = await confirmAction(
        context,
        title: 'Replace the alarms on the device?',
        message:
            'The device cannot tell the app which alarms it holds. Setting '
            'one here clears all the others, including any set with another '
            'app.',
        confirmLabel: 'Replace',
      );
      if (!replace || !mounted) return;
    }
    alarms.sort(
      (a, b) => (a.hour * 60 + a.minute).compareTo(b.hour * 60 + b.minute),
    );
    final list = ClassicAlarmList(alarms, sent: false);
    setState(() => _list = list);
    // Here too, not only as it is sent: that waits for a send under way, and
    // the link can go before it.
    try {
      await _store.save(list);
    } on Object catch (e) {
      Log.ble.warning('Could not save the alarms', error: e);
    }
    if (mounted) await _send();
  }

  Future<void> _send() async {
    // The run under way sends whatever the list has become.
    if (_sending) return;
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      while (true) {
        final list = _list!;
        await _store.save(list);
        final now = DateTime.now();
        await widget.client.setAlarms([
          for (final alarm in list.alarms)
            if (alarm.on && !alarm.isPast(now)) alarm.toDto(now),
        ]);
        // Changed while it was being sent.
        if (!identical(list, _list)) continue;
        _list = ClassicAlarmList(list.alarms, sent: true);
        await _store.save(_list!);
        if (_list!.sent) break;
      }
    } on Object catch (e) {
      _error = friendlyErrorText(
        e,
        context: 'sending alarms',
        fallback: 'The alarms could not be sent.',
      );
    } finally {
      _sending = false;
      if (mounted) setState(() {});
    }
  }

  Future<void> _add() async {
    final time = await _pickTime(TimeOfDay.now());
    if (time == null) return;
    await _change([
      ..._alarms,
      ClassicAlarm(hour: time.hour, minute: time.minute),
    ]);
  }

  Future<void> _replace(ClassicAlarm old, ClassicAlarm? alarm) => _change([
    for (final a in _alarms)
      if (identical(a, old)) ?alarm else a,
  ]);

  Future<void> _retime(ClassicAlarm old) async {
    final time = await _pickTime(TimeOfDay(hour: old.hour, minute: old.minute));
    if (time == null) return;
    await _replace(
      old,
      old.date == null
          ? ClassicAlarm(
              hour: time.hour,
              minute: time.minute,
              weekdays: old.weekdays,
            )
          : ClassicAlarm.once(time.hour, time.minute, DateTime.now()),
    );
  }

  Future<void> _repeat(ClassicAlarm old, _Repeat repeat) async {
    final ClassicAlarm alarm;
    switch (repeat) {
      case _Repeat.once:
        alarm = ClassicAlarm.once(old.hour, old.minute, DateTime.now());
      case _Repeat.daily:
        alarm = ClassicAlarm(hour: old.hour, minute: old.minute);
      case _Repeat.weekdays:
        final days = await showDialog<Set<int>>(
          context: context,
          builder: (_) => _DaysDialog(old.daily ? const {} : old.weekdays),
        );
        if (days == null || !mounted) return;
        alarm = ClassicAlarm(
          hour: old.hour,
          minute: old.minute,
          weekdays: days,
        );
    }
    await _replace(old, alarm);
  }

  Future<TimeOfDay?> _pickTime(TimeOfDay initial) async {
    final time = await showTimePicker(context: context, initialTime: initial);
    return mounted ? time : null;
  }

  Widget _row(BuildContext context, ClassicAlarm alarm) {
    final time = TimeOfDay(hour: alarm.hour, minute: alarm.minute);
    final date = alarm.date;
    final past = alarm.isPast(DateTime.now());
    final plan = widget.client.plan;
    final repeat = date != null
        ? _Repeat.once
        : alarm.daily
        ? _Repeat.daily
        : _Repeat.weekdays;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: TextButton(
        style: TextButton.styleFrom(alignment: Alignment.centerLeft),
        onPressed: () => unawaited(_retime(alarm)),
        child: Text(
          time.format(context),
          style: Theme.of(context).textTheme.headlineSmall,
        ),
      ),
      subtitle: Padding(
        padding: const EdgeInsets.only(left: 12),
        child: Align(
          alignment: Alignment.centerLeft,
          child: DropdownButton<_Repeat>(
            value: repeat,
            isDense: true,
            underline: const SizedBox.shrink(),
            items: [
              const DropdownMenuItem(
                value: _Repeat.daily,
                child: Text('Every day'),
              ),
              if (plan.alarmWeekdays || repeat == _Repeat.weekdays)
                DropdownMenuItem(
                  value: _Repeat.weekdays,
                  child: Text(
                    repeat == _Repeat.weekdays
                        ? [
                            for (final MapEntry(:key, :value)
                                in _dayNames.entries)
                              if (alarm.weekdays.contains(key)) value,
                          ].join(', ')
                        : 'Some days',
                  ),
                ),
              if (plan.alarmOnce || repeat == _Repeat.once)
                DropdownMenuItem(
                  value: _Repeat.once,
                  child: Text(
                    date == null
                        ? 'Once'
                        : past
                        ? 'Once, already past'
                        : 'Once, ${MaterialLocalizations.of(context).formatShortMonthDay(date)}',
                  ),
                ),
            ],
            onChanged: (repeat) => unawaited(_repeat(alarm, repeat!)),
          ),
        ),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Switch(
            value: alarm.on && !past,
            onChanged: (on) =>
                unawaited(_replace(alarm, alarm.switched(on, DateTime.now()))),
          ),
          IconButton(
            tooltip: 'Delete alarm',
            icon: const Icon(Icons.delete_outline),
            onPressed: () => unawaited(_replace(alarm, null)),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final slots = widget.client.plan.alarmSlots;
    final list = _list;
    final error = _error;
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Icon(Icons.alarm),
                const SizedBox(width: 16),
                Expanded(
                  child: Text(
                    'Alarms',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                TextButton.icon(
                  onPressed: _alarms.length >= slots
                      ? null
                      : () => unawaited(_add()),
                  icon: const Icon(Icons.add),
                  label: const Text('Add'),
                ),
              ],
            ),
            for (final alarm in _alarms) _row(context, alarm),
            const SizedBox(height: 4),
            Text(
              list == null
                  ? 'None set from here. The device keeps up to $slots and '
                        'rings them by itself.'
                  : _sending
                  ? 'Sending…'
                  : list.sent
                  ? 'Sent. The device does not confirm what it holds, so '
                        'check that the first one rings.'
                  : 'These are not all on the device yet.',
              style: TextStyle(
                color: list != null && !list.sent && !_sending
                    ? scheme.error
                    : scheme.onSurfaceVariant,
              ),
            ),
            if (error != null)
              Text(error, style: TextStyle(color: scheme.error)),
            if (list != null && !list.sent && !_sending)
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton.tonal(
                  onPressed: () => unawaited(_send()),
                  child: const Text('Send again'),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _DaysDialog extends StatefulWidget {
  final Set<int> days;

  const _DaysDialog(this.days);

  @override
  State<_DaysDialog> createState() => _DaysDialogState();
}

class _DaysDialogState extends State<_DaysDialog> {
  late final Set<int> _days = {...widget.days};

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Ring on'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            children: [
              for (final MapEntry(:key, :value) in _dayNames.entries)
                FilterChip(
                  label: Text(value),
                  selected: _days.contains(key),
                  onSelected: (on) =>
                      setState(() => on ? _days.add(key) : _days.remove(key)),
                ),
            ],
          ),
          const SizedBox(height: 12),
          const Text(
            'The device cannot confirm the days, so check that it rings on '
            'the right ones.',
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: _days.isEmpty ? null : () => Navigator.pop(context, _days),
        child: const Text('Set'),
      ),
    ],
  );
}
