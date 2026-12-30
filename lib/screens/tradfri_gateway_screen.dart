// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/error_text.dart';
import '../core/light_color_params.dart';
import '../core/local_network.dart' show DeviceUnreachable;
import '../models/network_device.dart';
import '../providers/network_control_provider.dart';
import '../services/lan_session.dart';
import '../services/spec_codec.dart';
import '../services/tls_trust.dart';
import '../services/tradfri_control_service.dart';
import '../src/rust/api/lan_crypto_api.dart';
import '../widgets/ad_banner_bar.dart';
import '../widgets/announce.dart';
import '../widgets/confirm_dialog.dart';
import '../widgets/device_failure.dart';
import '../widgets/hub_child_light_card.dart';
import '../widgets/light_swatches.dart';
import '../widgets/hub_scene_chips.dart';
import '../widgets/saved_record_actions.dart';

/// The lights, outlets, blinds and groups behind an IKEA TRÅDFRI gateway.
///
/// Its own screen because a gateway lists bare ids and each has to be read
/// by itself, which the spec's `instances` cannot say. The writes are still
/// the spec's: each kind of thing takes its commands from the entity the
/// spec declares for it.
class TradfriGatewayScreen extends ConsumerStatefulWidget {
  final NetworkDevice device;
  final NetworkControls controls;
  final String? category;
  final String? specKey;

  const TradfriGatewayScreen({
    super.key,
    required this.device,
    required this.controls,
    this.category,
    this.specKey,
  });

  @override
  ConsumerState<TradfriGatewayScreen> createState() =>
      _TradfriGatewayScreenState();
}

class _TradfriGatewayScreenState extends ConsumerState<TradfriGatewayScreen> {
  static const _pollEvery = Duration(seconds: 10);

  late final TradfriGateway _gateway = ref.read(
    tradfriGatewayFactoryProvider,
  )();
  final _code = TextEditingController();
  Map<String, String> _held = const {};
  List<TradfriItemDto>? _items;
  final Set<(bool, int)> _sending = {};

  /// By group. Read once per load, since each is a request of its own.
  final Map<int, List<TradfriScene>> _scenes = {};
  int _loads = 0;

  /// A blind's slider while it is dragged, and until it is read again.
  final Map<int, double> _dragged = {};

  /// The colour last picked for a light. What it reads back is not the colour
  /// that was sent, so nothing else is marked.
  final Map<int, Color> _colors = {};
  Timer? _poll;
  bool _loading = true;
  bool _reading = false;
  bool _pairing = false;
  bool _needsPairing = false;
  String? _error;

  /// How long the gateway takes new accessories for, and about how long it is
  /// away when it restarts.
  static const _wait = 60;

  /// What is being waited for, with the seconds left.
  (String, int)? _waiting;
  Timer? _countdown;

  /// A read that began before the last write tells of the time before it.
  int _writes = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _poll?.cancel();
    _countdown?.cancel();
    _code.dispose();
    unawaited(_gateway.close());
    super.dispose();
  }

  String get _identity => widget.device.credentialIdentity;

  void _failed(Object e, String fallback) {
    if (!mounted) return;
    setState(() {
      if (e is LanSessionKeyException) _needsPairing = true;
      _error = friendlyErrorText(
        e,
        context: 'tradfri gateway',
        fallback: fallback,
      );
    });
  }

  Future<void> _load() async {
    _poll?.cancel();
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      _held = await ref
          .read(deviceCredentialStoreProvider)
          .credentials(_identity);
      if (!mounted) return;
      _needsPairing = !TradfriCredentials.enrolled(_held);
      if (!_needsPairing) await _read();
    } catch (e) {
      _failed(e, 'Could not reach the gateway. Try again.');
    }
    if (!mounted) return;
    setState(() => _loading = false);
    if (_needsPairing) return;
    unawaited(_readScenes());
    // A restart's countdown can begin a load while another is under way.
    _poll?.cancel();
    _poll = Timer.periodic(_pollEvery, (_) {
      // Not over a write, nor over a gateway that just refused the key.
      if (_sending.isEmpty && !_needsPairing) unawaited(_quietly());
    });
  }

  Future<void> _read() async {
    if (_reading) return;
    _reading = true;
    final writes = _writes;
    try {
      final items = await _gateway.items(widget.device.host, _held);
      if (!mounted || writes != _writes) return;
      setState(() {
        _items = items;
        _dragged.clear();
      });
    } finally {
      _reading = false;
    }
  }

  /// After the lights, which are what somebody is waiting for. A room whose
  /// scenes cannot be read keeps the rest of its controls.
  Future<void> _readScenes() async {
    final load = ++_loads;
    for (final item in _items ?? const <TradfriItemDto>[]) {
      if (item.kind != TradfriItemKind.group) continue;
      try {
        final found = await _gateway.scenes(widget.device.host, _held, item.id);
        if (!mounted || load != _loads) return;
        setState(() => _scenes[item.id] = found);
      } on DeviceUnreachable {
        return;
      } catch (_) {
        if (!mounted || load != _loads) return;
      }
    }
  }

  /// A read nobody asked for: what is on the screen stays when it fails.
  Future<void> _quietly() async {
    try {
      await _read();
    } on LanSessionKeyException catch (e) {
      _failed(e, 'Pair with the gateway again.');
    } catch (_) {
      // The next one may do better, and Refresh says why.
    }
  }

  Future<void> _pair() async {
    if (_pairing) return;
    setState(() {
      _pairing = true;
      _error = null;
    });
    try {
      final issued = await _gateway.enrol(widget.device.host, _code.text);
      final store = ref.read(deviceCredentialStoreProvider);
      for (final MapEntry(key: name, :value) in issued.entries) {
        await store.save(_identity, name, value);
      }
      // The label's code opens every gateway session; it is not kept.
      if (!mounted) return;
      _code.clear();
      await _load();
    } catch (e) {
      _failed(e, 'The pairing did not work. Try again.');
    } finally {
      if (mounted) setState(() => _pairing = false);
    }
  }

  /// The entity the spec declares for one kind of thing.
  NetworkEntityDto? _entityFor(TradfriItemKind kind) {
    final (platform, state) = switch (kind) {
      TradfriItemKind.light => ('light', 'get_device'),
      TradfriItemKind.group => ('light', 'get_group'),
      TradfriItemKind.outlet => ('switch', 'get_device'),
      TradfriItemKind.blind => ('cover', 'get_device'),
      TradfriItemKind.other => ('', ''),
    };
    return widget.controls.entities
        .where((e) => e.platform == platform && e.stateCommand == state)
        .firstOrNull;
  }

  NetworkActionDto? _action(TradfriItemDto item, String role) =>
      _entityFor(item.kind)?.actions.where((a) => a.role == role).firstOrNull;

  (bool, int) _keyOf(TradfriItemDto item) =>
      (item.kind == TradfriItemKind.group, item.id);

  Future<bool> _send(
    TradfriItemDto item,
    NetworkActionDto action, [
    double? value,
  ]) {
    final param = action.userParams.firstOrNull;
    return _sendCommand(item, action.commandName, {
      if (param != null && value != null) param: '${value.round()}',
    });
  }

  /// Whether the gateway took it. A failure is on the screen by then.
  Future<bool> _sendCommand(
    TradfriItemDto item,
    String command,
    Map<String, String> values,
  ) async {
    var sent = false;
    final key = _keyOf(item);
    setState(() {
      _sending.add(key);
      _writes++;
      _error = null;
    });
    try {
      await _gateway.send(
        widget.device.host,
        _held,
        specYaml: widget.controls.specYaml,
        commandName: command,
        id: item.id,
        values: values,
      );
      sent = true;
    } catch (e) {
      _dragged.remove(item.id);
      _failed(e, 'The gateway did not take that. Try again.');
    } finally {
      if (mounted) setState(() => _sending.remove(key));
    }
    if (mounted && !_needsPairing) unawaited(_quietly());
    return sent;
  }

  /// The spec's own write for a colour, which no entity binds: it takes two
  /// values where a role takes one.
  static const _setColor = 'light_set_color_xy';

  /// A bulb that is off takes no colour, so it is turned on first.
  Future<void> _paint(TradfriItemDto item, Color color) async {
    setState(() => _colors[item.id] = color);
    final on = _action(item, 'turn_on');
    if (item.isOn != true && on != null && !await _send(item, on)) return;
    if (!mounted) return;
    final (:x, :y) = cieXy(color);
    String raw(double part) => '${(part * 65535).round()}';
    await _sendCommand(item, _setColor, {'x': raw(x), 'y': raw(y)});
  }

  /// A blind moves something a person or a pet may be at.
  Future<void> _move(
    TradfriItemDto item,
    NetworkActionDto action,
    String label, [
    double? value,
  ]) async {
    final sure = await confirmAction(
      context,
      title: '$label ${item.name}?',
      message: 'Make sure nothing is in its way.',
      confirmLabel: label,
    );
    if (!mounted) return;
    if (!sure) {
      setState(() => _dragged.remove(item.id));
      return;
    }
    await _send(item, action, value);
  }

  /// Send one of the gateway's own commands and count [_wait] seconds down
  /// under [waitingFor]. False when the gateway did not take it.
  Future<bool> _gatewayAction(
    String commandName, {
    required String waitingFor,
    required VoidCallback then,
    Map<String, String> values = const {},
    bool endsSession = false,
  }) async {
    // Said from the start: a gateway that restarts may never answer, and that
    // takes a while to be sure of.
    setState(() {
      _error = null;
      _waiting = (waitingFor, _wait);
    });
    announce(context, waitingFor);
    try {
      await _gateway.gatewayAction(
        widget.device.host,
        _held,
        specYaml: widget.controls.specYaml,
        commandName: commandName,
        values: values,
        endsSession: endsSession,
      );
    } catch (e) {
      _waiting = null;
      _failed(e, 'The gateway did not take that. Try again.');
      return false;
    }
    if (!mounted) return false;
    _countdown?.cancel();
    _countdown = Timer.periodic(const Duration(seconds: 1), (timer) {
      final left = _wait - timer.tick;
      setState(() => _waiting = left > 0 ? (waitingFor, left) : null);
      if (left > 0) return;
      timer.cancel();
      then();
    });
    return true;
  }

  Future<void> _addAccessory() async {
    final sure = await confirmAction(
      context,
      title: 'Add a remote or sensor',
      message:
          'For remotes, dimmers and motion sensors. The gateway listens for '
          '$_wait seconds: hold the new one close to it and press its pairing '
          'button.\n\n'
          'A bulb is added another way, by holding a remote that is already '
          'paired close to it.',
      confirmLabel: 'Start',
    );
    if (!sure || !mounted) return;
    await _gatewayAction(
      'set_commissioning_mode',
      values: const {'seconds': '$_wait'},
      waitingFor: 'Listening for a new remote or sensor',
      then: () => unawaited(_quietly()),
    );
  }

  Future<void> _restart() async {
    final sure = await confirmAction(
      context,
      title: 'Restart the gateway?',
      message:
          'Lights keep working from their remotes. This app loses the gateway '
          'for about a minute.',
      confirmLabel: 'Restart',
    );
    if (!sure || !mounted) return;
    final going = await _gatewayAction(
      'reboot_gateway',
      endsSession: true,
      waitingFor: 'The gateway is restarting',
      then: () => unawaited(_load()),
    );
    // Nobody is there to ask until then, and [_load] asks again.
    if (going) _poll?.cancel();
  }

  @override
  Widget build(BuildContext context) {
    final items = _items ?? const <TradfriItemDto>[];
    bool isGroup(TradfriItemDto i) => i.kind == TradfriItemKind.group;
    final others = items.where((i) => i.kind == TradfriItemKind.other);
    final error = _error;
    return Scaffold(
      bottomNavigationBar: DeviceAdBannerBar(
        category: widget.category,
        specKey: widget.specKey,
      ),
      appBar: AppBar(
        title: SavedTitle(
          savedNetwork(widget.device),
          fallback: widget.device.displayName,
        ),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            onPressed: _loading || _pairing ? null : () => unawaited(_load()),
            icon: const Icon(Icons.refresh),
          ),
          DeviceMenuButton(
            savedNetwork(widget.device),
            extras: [
              if (_items != null && !_needsPairing)
                for (final (label, run) in [
                  ('Add a remote or sensor', _addAccessory),
                  ('Restart the gateway', _restart),
                ])
                  (
                    label: label,
                    run: _waiting == null && !_loading
                        ? () => unawaited(run())
                        : null,
                  ),
            ],
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 40),
          children: [
            if (error != null) DeviceFailure(error),
            if (_waiting case (final what, final left))
              _padded(Text('$what: $left s')),
            if (_loading)
              const Padding(
                padding: EdgeInsets.only(top: 48),
                child: Center(child: CircularProgressIndicator()),
              )
            else ...[
              if (_needsPairing) ...[
                _pairingCard(context),
                const SizedBox(height: 12),
              ],
              for (final item in items.where(
                (i) => !isGroup(i) && i.kind != TradfriItemKind.other,
              ))
                _padded(_card(context, item)),
              if (items.any(isGroup)) ...[
                _header(context, 'Groups'),
                for (final item in items.where(isGroup))
                  _padded(_card(context, item)),
              ],
              if (others.isNotEmpty) ...[
                _header(context, 'Remotes and sensors'),
                for (final item in others)
                  ListTile(
                    title: Text(item.name),
                    subtitle: item.model.isEmpty ? null : Text(item.model),
                    trailing: _battery(item),
                  ),
              ],
              if (_items != null && items.isEmpty)
                const Text('The gateway has no devices yet.'),
            ],
          ],
        ),
      ),
    );
  }

  static Widget _padded(Widget child) =>
      Padding(padding: const EdgeInsets.only(bottom: 12), child: child);

  static Widget _header(BuildContext context, String text) => Padding(
    padding: const EdgeInsets.only(top: 8, bottom: 8),
    child: Semantics(
      header: true,
      child: Text(text, style: Theme.of(context).textTheme.titleSmall),
    ),
  );

  static Widget? _battery(TradfriItemDto item) => switch (item.batteryPercent) {
    final int percent => Text('Battery $percent%'),
    null => null,
  };

  Widget _pairingCard(BuildContext context) => Card(
    margin: EdgeInsets.zero,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Pair with this gateway',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 4),
          Text(
            'Type the security code from the label under the gateway. The app '
            'trades it for a key of its own and does not keep the code.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          TextField(
            controller: _code,
            enabled: !_pairing,
            autocorrect: false,
            enableSuggestions: false,
            decoration: const InputDecoration(labelText: 'Security code'),
            onSubmitted: (_) => unawaited(_pair()),
          ),
          const SizedBox(height: 8),
          FilledButton(
            onPressed: _pairing ? null : () => unawaited(_pair()),
            child: Text(_pairing ? 'Pairing…' : 'Pair'),
          ),
        ],
      ),
    ),
  );

  Widget _card(BuildContext context, TradfriItemDto item) {
    final Widget card = switch (item.kind) {
      TradfriItemKind.blind => _blindCard(context, item),
      TradfriItemKind.outlet => _outletCard(item),
      _ => _lightCard(item),
    };
    if (item.reachable) return card;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        card,
        Text(
          'The gateway cannot reach this one. It may be switched off at the '
          'wall.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }

  ValueChanged<bool>? _toggle(TradfriItemDto item) {
    final on = _action(item, 'turn_on');
    final off = _action(item, 'turn_off');
    if (on == null || off == null) return null;
    return (wanted) => unawaited(_send(item, wanted ? on : off));
  }

  Widget _lightCard(TradfriItemDto item) {
    final brightness = _action(item, 'set_brightness');
    final warmth = item.mireds == null
        ? null
        : _action(item, 'set_color_temperature');
    final busy = _sending.contains(_keyOf(item));
    final scenes = item.kind == TradfriItemKind.group
        ? _scenes[item.id] ?? const <TradfriScene>[]
        : const <TradfriScene>[];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        HubChildLightCard(
          label: item.name,
          // What an unreachable light was last is not what it is.
          isOn: item.reachable ? item.isOn : null,
          brightness: item.brightness?.toDouble(),
          brightnessMin: brightness?.min ?? 0,
          brightnessMax: brightness?.max ?? 254,
          busy: busy,
          onToggle: _toggle(item),
          onBrightness: brightness == null
              ? null
              : (value) => unawaited(_send(item, brightness, value)),
        ),
        if (warmth case NetworkActionDto(:final double min, :final double max))
          _slider(
            item,
            label: 'Colour temperature',
            leading: 'Cool',
            trailing: 'Warm',
            min: min,
            max: max,
            reading: item.mireds!.toDouble(),
            onChangeEnd: (value) => unawaited(_send(item, warmth, value)),
          ),
        if (item.hasColour)
          Semantics(
            container: true,
            label: '${item.name} colour',
            explicitChildNodes: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SizedBox(height: 8),
                LightSwatchGrid(
                  selected: switch (_colors[item.id]) {
                    final Color color => nearestLightSwatch(color),
                    null => null,
                  },
                  enabled: !busy,
                  onPick: (color) => unawaited(_paint(item, color)),
                ),
                CustomColorButton(
                  current: _colors[item.id],
                  enabled: !busy,
                  onPick: (color) {
                    if (mounted) unawaited(_paint(item, color));
                  },
                ),
              ],
            ),
          ),
        if (scenes.isNotEmpty)
          HubSceneChips(
            roomName: item.name,
            scenes: scenes,
            current: item.currentScene,
            onRecall: busy
                ? null
                : (scene) => unawaited(
                    _sendCommand(item, 'group_activate_scene', {
                      'scene_id': '$scene',
                    }),
                  ),
          ),
      ],
    );
  }

  Widget _outletCard(TradfriItemDto item) {
    final isOn = item.reachable ? item.isOn : null;
    final toggle = _sending.contains(_keyOf(item)) ? null : _toggle(item);
    return Card(
      margin: EdgeInsets.zero,
      child: isOn == null
          ? ListTile(
              leading: const Icon(Icons.power_outlined),
              title: Text(item.name),
              subtitle: const Text('State unknown'),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final on in const [true, false])
                    TextButton(
                      onPressed: toggle == null ? null : () => toggle(on),
                      child: Text(
                        on ? 'On' : 'Off',
                        semanticsLabel:
                            'Turn ${on ? 'on' : 'off'} ${item.name}',
                      ),
                    ),
                ],
              ),
            )
          : SwitchListTile(
              secondary: const Icon(Icons.power_outlined),
              title: Text(item.name),
              value: isOn,
              onChanged: toggle,
            ),
    );
  }

  Widget _blindCard(BuildContext context, TradfriItemDto item) {
    final busy = _sending.contains(_keyOf(item));
    final position = _action(item, 'set_cover_position');
    final open = item.percentOpen;
    Widget motion(String role, String label, IconData icon) {
      final action = _action(item, role);
      final stops = role == 'stop_cover';
      return Expanded(
        child: OutlinedButton.icon(
          // Stop works while a move is still being sent, and never asks.
          onPressed: action == null || (busy && !stops)
              ? null
              : () => unawaited(
                  stops ? _send(item, action) : _move(item, action, label),
                ),
          icon: Icon(icon, size: 18),
          label: Text(label, semanticsLabel: '$label ${item.name}'),
        ),
      );
    }

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: Column(
          children: [
            Row(
              children: [
                const Icon(Icons.curtains_outlined),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    item.name,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                ?_battery(item),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                motion('open_cover', 'Open', Icons.arrow_upward),
                const SizedBox(width: 8),
                motion('stop_cover', 'Stop', Icons.stop),
                const SizedBox(width: 8),
                motion('close_cover', 'Close', Icons.arrow_downward),
              ],
            ),
            if (position != null && open != null)
              _slider(
                item,
                label: 'Position',
                leading: 'Closed',
                trailing: 'Open',
                min: position.min ?? 0,
                max: position.max ?? 100,
                reading: open.toDouble(),
                onChangeEnd: (value) =>
                    unawaited(_move(item, position, 'Move', value)),
              ),
          ],
        ),
      ),
    );
  }

  Widget _slider(
    TradfriItemDto item, {
    required String label,
    required String leading,
    required String trailing,
    required double min,
    required double max,
    required double reading,
    required ValueChanged<double> onChangeEnd,
  }) {
    final busy = _sending.contains(_keyOf(item));
    return Row(
      children: [
        Text(leading),
        Expanded(
          child: Slider(
            semanticFormatterCallback: (v) =>
                '${item.name} $label ${v.round()}',
            min: min,
            max: max,
            value: (_dragged[item.id] ?? reading).clamp(min, max),
            onChanged: busy
                ? null
                : (value) => setState(() => _dragged[item.id] = value),
            onChangeEnd: busy ? null : onChangeEnd,
          ),
        ),
        Text(trailing),
      ],
    );
  }
}
