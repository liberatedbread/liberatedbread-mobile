// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/entity_action_params.dart';
import '../core/error_text.dart';
import '../core/light_color_params.dart';
import '../core/sound_analysis.dart';
import '../services/sound_source.dart';
import '../services/spec_codec.dart';
import 'announce.dart';
import 'decoded_value_widget.dart';

/// Where the sound goes: a light's colour, or a panel's own spectrum bars.
class PhoneMusicTarget {
  const PhoneMusicTarget({
    required this.serviceUuid,
    required this.charUuid,
    required this.command,
    this.fixed = const {},
  });

  final String serviceUuid;
  final String charUuid;
  final CommandDto command;

  /// Values the light's entity pins, such as a zone.
  final Map<String, double> fixed;

  static final _band = RegExp(r'^l(\d+)$');

  bool get isBars => command.parameters.any((p) => _band.hasMatch(p.name));

  /// What to send for [sound], shown as [color].
  Map<String, double> params(SoundFrame sound, HSVColor color, double gain) {
    if (isBars) {
      return {
        for (final p in command.parameters)
          if (_band.firstMatch(p.name) case final match?)
            p.name:
                (sound.bands[(int.parse(match.group(1)!) - 1) %
                            soundBandCount] *
                        gain.clamp(0, 1.5) *
                        p.max!)
                    .clamp(0, p.max!)
                    .roundToDouble()
          else if (p.userSettable && p.default_ == null)
            p.name: p.min ?? 0,
      };
    }
    return {
      ...lightColorParams(color.toColor(), command.parameters),
      // Brightness is already in the colour, unless the colour cannot say.
      for (final p in command.parameters)
        if (p.name == 'brightness' || p.name == 'level') p.name: p.max ?? 100,
      ...fixed,
    };
  }
}

/// The target for [spec]'s device, or null when nothing on it can follow the
/// phone.
PhoneMusicTarget? phoneMusicTarget(
  DeviceSpecDto spec,
  Iterable<EntityDto> shown,
) {
  CommandDto? find(String charUuid, String? name) => [
    for (final s in spec.services)
      for (final c in s.characteristics)
        if (c.uuid == charUuid) ...c.commands,
  ].where((c) => c.name == name && c.isEncodable).firstOrNull;

  for (final entity in shown.where((e) => e.platform == 'light')) {
    final action = entity.actions
        .where((a) => a.role == 'set_color')
        .firstOrNull;
    if (action == null || action.askFirst != null) continue;
    final command = find(action.characteristicUuid, action.commandName);
    if (command == null) continue;
    final known = {
      ...lightColorParams(const Color(0xFFFF0000), command.parameters).keys,
      'brightness',
      'level',
    };
    // An x and y cannot say how bright, which is what swells with the sound.
    if (action.userParams.every(known.contains) &&
        !action.userParams.contains('x')) {
      return PhoneMusicTarget(
        serviceUuid: action.serviceUuid,
        charUuid: action.characteristicUuid,
        command: command,
        fixed: action.withFixed(),
      );
    }
  }
  for (final service in spec.services) {
    for (final char in service.characteristics) {
      for (final command in char.commands) {
        if (command.name == 'set_rhythm_mode' && command.isEncodable) {
          final target = PhoneMusicTarget(
            serviceUuid: service.uuid,
            charUuid: char.uuid,
            command: command,
          );
          if (target.isBars) return target;
        }
      }
    }
  }
  return null;
}

/// Music mode by the phone's microphone, for as long as this is on screen and
/// switched on.
class PhoneMusicCard extends ConsumerStatefulWidget {
  final String deviceId;
  final String specYaml;
  final PhoneMusicTarget target;

  const PhoneMusicCard({
    super.key,
    required this.deviceId,
    required this.specYaml,
    required this.target,
  });

  @override
  ConsumerState<PhoneMusicCard> createState() => _PhoneMusicCardState();
}

class _PhoneMusicCardState extends ConsumerState<PhoneMusicCard>
    with WidgetsBindingObserver, AutomaticKeepAliveClientMixin {
  StreamSubscription<Uint8List>? _sound;
  SoundAnalyzer _analyzer = SoundAnalyzer(sampleRate: SoundSource.sampleRate);
  HSVColor _color = const HSVColor.fromAHSV(1, 0, 1, 0.1);
  SoundFrame? _latest;
  double _gain = 1;
  bool _on = false;
  bool _writing = false;
  int _epoch = 0;
  String? _error;

  /// Often enough to follow a beat, and few enough writes for a cheap
  /// controller's Bluetooth.
  static const _interval = Duration(milliseconds: 120);

  // Scrolled away, it goes on; only leaving the screen ends it.
  @override
  bool get wantKeepAlive => _on;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // No listening from the background.
    if (_on &&
        (state == AppLifecycleState.paused ||
            state == AppLifecycleState.hidden)) {
      unawaited(_stop());
    }
  }

  @override
  void didUpdateWidget(PhoneMusicCard old) {
    super.didUpdateWidget(old);
    final retargeted =
        old.deviceId != widget.deviceId ||
        old.specYaml != widget.specYaml ||
        old.target.serviceUuid != widget.target.serviceUuid ||
        old.target.charUuid != widget.target.charUuid ||
        old.target.command.name != widget.target.command.name;
    if (!retargeted) return;
    if (_on) unawaited(_stop());
    _error = null;
    _latest = null;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _epoch++;
    // The provider stops the microphone when its last listener goes.
    unawaited(_sound?.cancel());
    super.dispose();
  }

  Future<void> _start() async {
    final epoch = ++_epoch;
    setState(() {
      _on = true;
      _error = null;
      _latest = null;
    });
    updateKeepAlive();
    _analyzer = SoundAnalyzer(sampleRate: SoundSource.sampleRate);
    try {
      final stream = await ref.read(soundSourceProvider).start();
      if (!mounted || epoch != _epoch) return;
      _sound = stream.listen(
        (pcm) {
          final frame = _analyzer.add(pcm);
          if (frame == null) return;
          _latest = frame;
          unawaited(_pump(epoch));
        },
        onError: (Object e) => _stop(error: e),
        onDone: () {
          if (epoch == _epoch) unawaited(_stop());
        },
      );
    } catch (e) {
      if (epoch == _epoch) await _stop(error: e);
    }
  }

  Future<void> _stop({Object? error}) async {
    _epoch++;
    final sound = _sound;
    _sound = null;
    if (mounted) {
      final message = error == null
          ? null
          : friendlyErrorText(
              error,
              context: 'follow music on ${widget.deviceId}',
              fallback: 'The lights stopped following the music.',
            );
      setState(() {
        _on = false;
        if (message != null) _error = message;
      });
      updateKeepAlive();
      if (message != null) announce(context, message, assertive: true);
    }
    final source = mounted ? ref.read(soundSourceProvider) : null;
    // Not after the cancel: the microphone goes off at once.
    unawaited(sound?.cancel());
    await source?.stop();
  }

  /// One write at a time, always of the newest sound: what arrives while a
  /// slow link is busy is skipped, not queued.
  Future<void> _pump(int epoch) async {
    if (_writing) return;
    _writing = true;
    try {
      final frame = _latest;
      if (frame == null || epoch != _epoch || !mounted) return;
      _latest = null;
      setState(() => _color = soundColor(frame, _color, gain: _gain));
      final pause = Future<void>.delayed(_interval);
      await sendServiceCommand(
        ProviderScope.containerOf(context, listen: false),
        deviceId: widget.deviceId,
        specYaml: widget.specYaml,
        serviceUuid: widget.target.serviceUuid,
        charUuid: widget.target.charUuid,
        commandName: widget.target.command.name,
        params: widget.target.params(frame, _color, _gain),
      );
      await pause;
    } catch (e) {
      if (epoch == _epoch) await _stop(error: e);
    } finally {
      _writing = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    // Watched so the microphone is let go of with this card.
    ref.watch(soundSourceProvider);
    final scheme = Theme.of(context).colorScheme;
    return Card(
      margin: const EdgeInsets.fromLTRB(8, 4, 8, 12),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SwitchListTile(
              key: const ValueKey('phone-music-switch'),
              contentPadding: EdgeInsets.zero,
              secondary: Icon(
                Icons.mic_none,
                color: _on && !widget.target.isBars
                    ? _color.withValue(1).toColor()
                    : null,
              ),
              title: const Text('Follow music with this phone'),
              subtitle: const Text(
                'Uses the microphone while this is on. Nothing is recorded.',
              ),
              value: _on,
              onChanged: (on) => unawaited(on ? _start() : _stop()),
            ),
            if (_on)
              Row(
                children: [
                  const Text('Sensitivity'),
                  Expanded(
                    child: Slider(
                      value: _gain,
                      min: 0.4,
                      max: 2,
                      semanticFormatterCallback: (v) =>
                          'Sensitivity ${(v * 50).round()}%',
                      onChanged: (v) => setState(() => _gain = v),
                    ),
                  ),
                ],
              ),
            if (_error != null)
              Text(_error!, style: TextStyle(color: scheme.error)),
          ],
        ),
      ),
    );
  }
}
