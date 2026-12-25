// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/error_text.dart';
import '../core/log.dart';
import '../core/value_format.dart';
import '../providers/classic_link_provider.dart';
import '../providers/saved_device_provider.dart';
import '../providers/spec_codec_provider.dart';
import '../services/classic_device_client.dart';
import '../services/spec_codec.dart';
import '../src/rust/api/classic_api.dart';
import 'safety_advisory_gate.dart';
import 'traffic_view.dart';
import 'typed_command_widget.dart';

/// A device driven over a Bluetooth Classic serial stream, drawn from its
/// spec: what it reads, what it can be set to, and every command it has.
///
/// Opening it connects, once any warning the spec asks for is accepted: the
/// user has already picked the device.
class ClassicDevicePanel extends ConsumerStatefulWidget {
  final String address;
  final String name;
  final ClassicStreamProfile profile;

  /// Whether to keep the device once it has answered. Only for one the
  /// Nearby tab can find again: a saved device is opened from there.
  final bool save;

  const ClassicDevicePanel({
    super.key,
    required this.address,
    required this.name,
    required this.profile,
    this.save = false,
  });

  @override
  ConsumerState<ClassicDevicePanel> createState() => _ClassicDevicePanelState();
}

class _ClassicDevicePanelState extends ConsumerState<ClassicDevicePanel> {
  ClassicDeviceClient? _client;
  String? _unusable;
  late final Future<SafetyAdvisoryDto?> _advisory;

  @override
  void initState() {
    super.initState();
    final links = ref.read(classicLinkServiceProvider);
    if (!links.availability.supported) {
      _unusable = links.availability.reason;
    } else {
      try {
        _client = ClassicDeviceClient(
          links: links,
          address: widget.address,
          name: widget.name,
          specYaml: widget.profile.specYaml,
        );
      } on Object catch (e) {
        _unusable = friendlyErrorText(
          e,
          context: 'Classic spec ${widget.profile.specKey}',
          fallback: 'The app cannot read how to talk to this device.',
        );
      }
    }
    _advisory = ref
        .read(specCodecProvider)
        .loadDeviceSpec(widget.profile.specYaml)
        .then<SafetyAdvisoryDto?>((spec) => spec.safetyAdvisory)
        .catchError((Object e) {
          Log.ble.debug('no safety advisory for the device', error: e);
          return null;
        });
  }

  @override
  void dispose() {
    _client?.dispose();
    super.dispose();
  }

  Future<void> _connect() async {
    final client = _client!;
    await client.connect();
    if (!mounted || client.state != ClassicState.connected) return;
    unawaited(client.refresh());
    if (widget.save) await _save();
  }

  Future<void> _save() async {
    try {
      final saved = ref.read(savedDevicesProvider.notifier);
      await saved.touch(
        id: widget.address,
        name: widget.name,
        seenAt: DateTime.now(),
      );
      await saved.recordMatch(
        id: widget.address,
        category: widget.profile.category ?? 'other',
        specKey: widget.profile.specKey,
      );
    } on Object catch (e) {
      Log.ble.debug('could not save the Classic device', error: e);
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<SafetyAdvisoryDto?>(
    future: _advisory,
    builder: (context, snapshot) {
      // Not the controls first and the warning over them a moment later.
      if (snapshot.connectionState != ConnectionState.done) {
        return const Center(child: CircularProgressIndicator());
      }
      final client = _client;
      final body = client == null
          ? _Unusable(reason: _unusable ?? '')
          : _OnShown(
              run: () => unawaited(_connect()),
              child: ListenableBuilder(
                listenable: client,
                builder: (context, _) => _controls(context, client),
              ),
            );
      final advisory = snapshot.data;
      if (advisory == null) return body;
      return SafetyAdvisoryGate(
        advisory: advisory,
        // By type as well: a unit accepted as one thing is not accepted as a
        // more dangerous one.
        ackKey: '${widget.address}|${widget.profile.specKey}',
        child: body,
      );
    },
  );

  Widget _controls(BuildContext context, ClassicDeviceClient client) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final connected = client.state == ClassicState.connected;
    final plan = client.plan;
    final error = client.error;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
      children: [
        Text(
          switch (client.state) {
            ClassicState.idle => 'Not connected',
            ClassicState.connecting => 'Connecting…',
            ClassicState.connected => 'Connected',
          },
          textAlign: TextAlign.center,
          style: text.titleLarge,
        ),
        if (!connected) ...[
          const SizedBox(height: 8),
          Text(
            [
              'This device is driven over Bluetooth Classic.',
              if (plan.wakeRequired)
                'Wake it first, by its button or lid: asleep, it does not '
                    'answer.',
              if (plan.endpoints.first.secure)
                'The first time, the system will ask to pair with it.',
            ].join(' '),
            textAlign: TextAlign.center,
            style: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
          ),
        ],
        if (error != null) ...[
          const SizedBox(height: 12),
          Text(
            error,
            textAlign: TextAlign.center,
            style: TextStyle(color: scheme.error),
          ),
        ],
        const SizedBox(height: 16),
        Center(
          child: Wrap(
            spacing: 12,
            children: [
              if (client.state == ClassicState.idle)
                FilledButton.icon(
                  onPressed: () => unawaited(_connect()),
                  icon: const Icon(Icons.bluetooth),
                  label: const Text('Connect'),
                )
              else
                OutlinedButton(
                  onPressed: () => unawaited(client.disconnect()),
                  child: Text(connected ? 'Disconnect' : 'Cancel'),
                ),
              if (connected && plan.entities.any((e) => e.stateCommand != null))
                OutlinedButton.icon(
                  onPressed: () => unawaited(client.refresh()),
                  icon: const Icon(Icons.refresh),
                  label: const Text('Read again'),
                ),
            ],
          ),
        ),
        if (connected) ...[
          const SizedBox(height: 16),
          for (final entity in plan.entities)
            _EntityTile(client: client, entity: entity),
          for (final command in plan.commands)
            if (_isClock(command)) _ClockTile(client: client, command: command),
          if (plan.commands.isNotEmpty)
            ExpansionTile(
              title: const Text('All commands'),
              initiallyExpanded: plan.entities.isEmpty,
              // Kept: a command half filled in is not lost to a stray tap.
              maintainState: true,
              children: [
                TypedCommandWidget(
                  deviceId: widget.address,
                  serviceUuid: '',
                  specYaml: widget.profile.specYaml,
                  specChar: CharacteristicDto(
                    uuid: '',
                    name: 'Commands',
                    canRead: false,
                    canWrite: true,
                    canNotify: false,
                    commands: [for (final c in plan.commands) c.command],
                    formatFields: const [],
                  ),
                  sender: client.send,
                ),
              ],
            ),
        ],
        if (client.log.entries.isNotEmpty)
          ExpansionTile(
            title: const Text('Bytes sent and received'),
            children: [
              SizedBox(
                height: 260,
                child: TrafficView(log: client.log, hex: true),
              ),
            ],
          ),
      ],
    );
  }
}

/// Runs [run] once, when [child] is first on screen.
class _OnShown extends StatefulWidget {
  final VoidCallback run;
  final Widget child;

  const _OnShown({required this.run, required this.child});

  @override
  State<_OnShown> createState() => _OnShownState();
}

class _OnShownState extends State<_OnShown> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.run();
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class _Unusable extends StatelessWidget {
  final String reason;

  const _Unusable({required this.reason});

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.fromLTRB(20, 32, 20, 32),
    children: [
      Icon(
        Icons.bluetooth_disabled,
        size: 48,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
      const SizedBox(height: 16),
      Text(
        'Cannot connect from here',
        textAlign: TextAlign.center,
        style: Theme.of(context).textTheme.headlineSmall,
      ),
      const SizedBox(height: 10),
      Text(reason, textAlign: TextAlign.center),
    ],
  );
}

const _clockFields = {'year', 'month', 'day', 'hour', 'minute', 'second'};

/// Whether [command] sets a clock by the calendar, and by nothing the user
/// would have to say.
bool _isClock(ClassicCommandDto command) {
  if (command.command.advanced || !command.command.isEncodable) return false;
  final asked = {
    for (final p in command.command.parameters)
      if (p.userSettable) p.name,
  };
  return _clockFields.containsAll(asked) &&
      asked.containsAll(_clockFields.difference(const {'second'}));
}

/// Runs what a control does, one at a time, and says when it did not work.
mixin _Sends<T extends StatefulWidget> on State<T> {
  bool _busy = false;

  Future<void> _run(Future<void> Function() send, {String? done}) async {
    if (_busy) return;
    setState(() => _busy = true);
    String? said = done;
    try {
      await send();
    } on Object catch (e) {
      said = friendlyErrorText(
        e,
        context: 'Classic control',
        fallback: 'The device did not accept that.',
      );
    }
    if (!mounted) return;
    setState(() => _busy = false);
    if (said != null) {
      ScaffoldMessenger.maybeOf(
        context,
      )?.showSnackBar(SnackBar(content: Text(said)));
    }
  }
}

class _ClockTile extends StatefulWidget {
  final ClassicDeviceClient client;
  final ClassicCommandDto command;

  const _ClockTile({required this.client, required this.command});

  @override
  State<_ClockTile> createState() => _ClockTileState();
}

class _ClockTileState extends State<_ClockTile> with _Sends {
  Future<void> _set() {
    final now = DateTime.now();
    final values = {
      'year': now.year,
      'month': now.month,
      'day': now.day,
      'hour': now.hour,
      'minute': now.minute,
      'second': now.second,
    };
    return widget.client.send(widget.command.command.name, {
      for (final p in widget.command.command.parameters)
        if (p.userSettable)
          // The parameter holds the raw number, and the year is commonly
          // counted from an epoch of the spec's own.
          p.name: (values[p.name]! - (p.valueOffset ?? 0)) / (p.scale ?? 1),
    });
  }

  @override
  Widget build(BuildContext context) => Card(
    child: ListTile(
      leading: const Icon(Icons.schedule),
      title: const Text('Clock'),
      subtitle: const Text('Set it to the time on this phone or computer'),
      trailing: FilledButton.tonal(
        onPressed: _busy
            ? null
            : () => unawaited(_run(_set, done: 'Clock sent')),
        child: const Text('Set'),
      ),
    ),
  );
}

class _EntityTile extends StatefulWidget {
  final ClassicDeviceClient client;
  final ClassicEntityDto entity;

  const _EntityTile({required this.client, required this.entity});

  @override
  State<_EntityTile> createState() => _EntityTileState();
}

class _EntityTileState extends State<_EntityTile> with _Sends {
  /// Where a slider is being dragged to.
  double? _dragged;

  ClassicEntityDto get _entity => widget.entity;

  ClassicActionDto? _action(String role) =>
      _entity.actions.where((a) => a.role == role).firstOrNull;

  /// Send [action], with the control's own [value] where it takes one, then
  /// read back what the device made of it.
  Future<void> _act(ClassicActionDto action, [double? value]) async {
    await widget.client.send(action.command, {
      for (final v in action.values) v.name: v.value,
      ?action.valueParameter: ?value,
    });
    final read = _entity.stateCommand;
    if (read != null) await widget.client.send(read);
  }

  bool? get _isOn {
    final value = widget.client.reading(_entity);
    if (value == null) return null;
    final on = _entity.onValue;
    final raw = value.rawNumber;
    return on == null || raw == null ? value.isOn : raw == on.toDouble();
  }

  String get _readingLabel {
    final value = widget.client.reading(_entity);
    if (value == null) {
      // Only ever volunteered: silence is not a fault.
      return _entity.stateCommand == null ? 'Not reported yet' : '—';
    }
    if (_entity.platform == 'binary_sensor') {
      return switch (_isOn) {
        true => 'Yes',
        false => 'No',
        null => readingText(value),
      };
    }
    final raw = value.rawNumber;
    for (final option in _entity.options) {
      if (raw == option.value.toDouble()) return option.label;
    }
    return readingText(value, unit: _entity.unit);
  }

  Widget? get _control {
    switch (_entity.platform) {
      case 'button':
        final press = _action('press');
        // One that needs a value has no control to take it from.
        if (press == null || press.valueParameter != null) return null;
        return FilledButton.tonal(
          onPressed: _busy
              ? null
              : () => unawaited(_run(() => _act(press), done: 'Sent')),
          child: const Text('Send'),
        );
      case 'switch' || 'light':
        final on = _action('turn_on');
        final off = _action('turn_off');
        if (on == null || off == null) return null;
        return Switch(
          value: _isOn ?? false,
          onChanged: _busy || _isOn == null && _entity.field != null
              ? null
              : (value) => unawaited(_run(() => _act(value ? on : off))),
        );
      case 'select':
        final select = _action('select_option');
        if (select?.valueParameter == null || _entity.options.isEmpty) {
          return null;
        }
        final raw = widget.client.reading(_entity)?.rawNumber;
        return DropdownButton<double>(
          value: _entity.options.any((o) => o.value.toDouble() == raw)
              ? raw
              : null,
          hint: const Text('Choose'),
          items: [
            for (final option in _entity.options)
              DropdownMenuItem(
                value: option.value.toDouble(),
                child: Text(option.label),
              ),
          ],
          onChanged: _busy
              ? null
              : (value) => unawaited(_run(() => _act(select!, value))),
        );
    }
    return null;
  }

  Widget? get _slider {
    final set = _action('set_value');
    final min = _entity.min;
    final max = _entity.max;
    if (_entity.platform != 'number' ||
        set?.valueParameter == null ||
        min == null ||
        max == null ||
        max <= min) {
      return null;
    }
    final now = _dragged ?? widget.client.reading(_entity)?.rawNumber;
    return Slider(
      value: (now ?? min).clamp(min, max),
      min: min,
      max: max,
      divisions: max - min <= 100 ? (max - min).round().clamp(1, 100) : null,
      label: '${(now ?? min).round()}',
      onChanged: _busy ? null : (value) => setState(() => _dragged = value),
      onChangeEnd: (value) => unawaited(
        _run(() => _act(set!, value.roundToDouble())).whenComplete(() {
          if (mounted) setState(() => _dragged = null);
        }),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final control = _control;
    final slider = _slider;
    final reads = _entity.field != null;
    return Card(
      child: Column(
        children: [
          ListTile(
            title: Text(humanizeName(_entity.name)),
            // A list of choices shows the reading itself.
            subtitle:
                reads && !(control != null && _entity.platform == 'select')
                ? Text(_readingLabel)
                : null,
            trailing: control,
          ),
          ?slider,
        ],
      ),
    );
  }
}
