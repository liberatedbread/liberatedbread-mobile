// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';
import '../core/unit_display.dart';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/error_text.dart';
import '../core/decimal_input.dart';
import '../core/local_network.dart';
import '../models/ble_discovered_service.dart';
import '../providers/app_settings_provider.dart';
import '../providers/ble_provider.dart';
import '../providers/network_control_provider.dart';
import '../providers/spec_codec_provider.dart';
import '../screens/rabbit_air_setup_screen.dart';
import '../services/rabbit_air_ble_client.dart';
import '../services/rabbit_air_ble_control.dart';
import '../services/rabbit_air_control_service.dart';
import '../services/rabbit_air_control_transport.dart';
import '../services/rabbit_air_key_store.dart';
import '../services/spec_codec.dart';
import 'announce.dart';
import 'device_failure.dart';
import 'small_spinner.dart';
import 'snack.dart';

/// The Rabbit Air control surface — power, mode, fan speed, sensors and the
/// two extra switches — rendered the same over either transport.
///
/// Extracted from NetworkDeviceScreen so the BLE device screen can offer the
/// identical panel: a purifier matched over BLE speaks the very same
/// envelopes, just framed onto a GATT characteristic instead of UDP. What
/// differs between the two screens lives behind [RabbitAirControlTransport];
/// what is the same — the key-entry card, the clock-sync-then-poll flow, the
/// entity cards, the send-and-re-poll discipline — lives here, once.
///
/// Renders a Column: embed it in the parent's scroll view. The parent's
/// refresh affordance calls [RabbitAirControlsPanelState.refresh] through a
/// GlobalKey.
class RabbitAirControlsPanel extends ConsumerStatefulWidget {
  final String specYaml;
  final List<NetworkEntityDto> entities;
  final RabbitAirControlTransport transport;

  const RabbitAirControlsPanel({
    super.key,
    required this.specYaml,
    required this.entities,
    required this.transport,
  });

  @override
  ConsumerState<RabbitAirControlsPanel> createState() =>
      RabbitAirControlsPanelState();
}

class RabbitAirControlsPanelState
    extends ConsumerState<RabbitAirControlsPanel> {
  final Map<String, Map<String, String>> _stateByCommand = {};
  final Map<String, NetworkReadingDto?> _readings = {};

  /// Names of entities a send is in flight for, disabling their controls.
  final Set<String> _sending = {};

  /// The user key this session is driving the device under, or null when
  /// none is stored — which is what brings up the key-entry card instead of
  /// the controls.
  String? _key;

  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(refresh());
  }

  /// Every distinct state call the declared entities need — usually one
  /// (`get_state`).
  Set<String> get _stateCommands => widget.entities
      .map((e) => e.stateCommand)
      .where((command) => command.isNotEmpty)
      .toSet();

  /// (Re)load: resolve the key, sync the device clock (once per session, via
  /// the spec's `time_sync` command), then poll every state command and
  /// re-decode every entity from the replies.
  Future<void> refresh() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      _key ??= await widget.transport.userKey();
      final key = _key;
      if (key != null) await _refreshState();
      if (mounted) setState(() => _loading = false);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = friendlyErrorText(
          e,
          context: 'device control',
          // A wrong key and an unreachable purifier look the same from
          // here (no reply, or none that decrypts), so the text names both
          // and the panel offers the way to re-enter the key below it.
          fallback:
              'Could not reach the purifier. Check that it is on this '
              'network. If it was reset, enter its new user key or set it '
              'up again over Bluetooth.',
        );
      });
    }
  }

  Future<void> _refreshState() async {
    final key = _key;
    if (key == null) return; // No key, nothing to poll — the card is up.
    final codec = ref.read(specCodecProvider);
    final transport = widget.transport;

    await transport.syncClock(specYaml: widget.specYaml, userKey: key);
    for (final command in _stateCommands) {
      final request = await codec.renderNetworkRabbitAirStateRequest(
        specYaml: widget.specYaml,
        stateCommand: command,
        requestId: transport.nextRequestId(),
        deviceTs: transport.deviceTs(),
      );
      final reply = await transport.send(request, userKey: key);
      _stateByCommand[command] = rabbitAirStateFields(reply);
    }
    await _decodeEntities();
  }

  /// Decode every entity from whatever `_stateByCommand` currently holds.
  Future<void> _decodeEntities() async {
    final codec = ref.read(specCodecProvider);
    for (final entity in widget.entities) {
      final returned = _stateByCommand[entity.stateCommand];
      _readings[entity.name] = returned == null
          ? null
          : await codec.readNetworkEntity(
              specYaml: widget.specYaml,
              entityName: entity.name,
              returned: returned,
            );
    }
    if (mounted) setState(() {});
  }

  /// Send one action, then re-poll: the reply acknowledges the request, it
  /// does not report the resulting state, so the control snaps to the
  /// purifier's true state whether or not the write took.
  ///
  /// The two halves fail differently and say so differently — a refused
  /// command is "try again", a failed re-poll is "it took, but the values
  /// below may be stale".
  Future<void> _send(
    NetworkEntityDto entity,
    NetworkActionDto action, {
    String? value,
  }) async {
    if (_sending.contains(entity.name)) return;
    setState(() {
      _sending.add(entity.name);
      _error = null;
    });
    try {
      final key = _key;
      if (key == null) {
        throw const RabbitAirControlException(
          'no user key is stored for this purifier',
        );
      }
      final values = <String, String>{};
      if (value != null && action.userParams.isNotEmpty) {
        values[action.userParams.first] = value;
      }
      final codec = ref.read(specCodecProvider);
      final transport = widget.transport;
      await transport.syncClock(specYaml: widget.specYaml, userKey: key);
      final request = await codec.renderNetworkRabbitAirCommand(
        specYaml: widget.specYaml,
        commandName: action.commandName,
        values: values,
        requestId: transport.nextRequestId(),
        deviceTs: transport.deviceTs(),
      );
      if (rabbitAirRefused(await transport.send(request, userKey: key))) {
        throw const RabbitAirRefusedException();
      }
      // The re-poll has its own catch, because by here the purifier HAS
      // taken the command. Sharing the catch below reported a failed
      // re-read as "The purifier did not accept that. Try again." — wrong
      // twice over: it did accept it, and trying again would send the
      // command a second time. What actually went wrong is that the panel no
      // longer knows what the purifier is set to.
      try {
        if (_stateCommands.isNotEmpty) await _refreshState();
      } catch (e) {
        _sayFailed(
          silenceExplainedErrorText(
            e,
            context: 'device control read-back',
            fallback:
                'The purifier took that, but the app could not read back '
                'what it did — the values here may be out of date.',
          ),
          // It has just read a command under this key.
          offerKey: false,
          offerSettings: e is LocalNetworkDenial,
        );
      }
    } catch (e) {
      _sayFailed(
        friendlyErrorText(
          e,
          context: 'device control',
          fallback: 'The purifier did not accept that. Try again.',
        ),
        // A saved but wrong key answers every press with silence, so one that
        // was answered had the right one.
        offerKey: e is! RabbitAirRefusedException,
        offerSettings: e is LocalNetworkDenial,
      );
    } finally {
      if (mounted) setState(() => _sending.remove(entity.name));
    }
  }

  /// Say that a press failed where it can be seen from any control: the top
  /// of this panel can be a screen above the one that was pressed.
  ///
  /// There is room for one way out, and Settings comes first: what may never
  /// have left the phone says nothing about the key.
  void _sayFailed(
    String text, {
    bool offerKey = false,
    bool offerSettings = false,
  }) {
    if (!mounted) return;
    // Read now: the panel can be gone before this is pressed.
    final openSettings = ref.read(appSettingsOpenerProvider);
    ScaffoldMessenger.maybeOf(context)
      ?..clearSnackBars()
      ..showSnackBar(
        SnackBar(
          content: Text(text),
          duration: const Duration(seconds: 8),
          // With an action a snack bar otherwise stays until dismissed.
          persist: false,
          action: offerSettings
              ? SnackBarAction(
                  label: 'Open Settings',
                  onPressed: () => unawaited(openSettings()),
                )
              : offerKey
              ? SnackBarAction(
                  label: _changeKeyLabel,
                  onPressed: () {
                    if (mounted) unawaited(_promptRabbitAirKey());
                  },
                )
              : null,
        ),
      );
    // Said aloud as well: a snack bar is a live region only on Android.
    announce(context, text, assertive: true);
  }

  static const _changeKeyLabel = 'Enter a different user key';
  static const _setUpLabel = 'Set up over Bluetooth';

  NetworkActionDto? _actionFor(NetworkEntityDto entity, String role) {
    for (final action in entity.actions) {
      if (action.role == role) return action;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final entities = widget.entities;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_error case final error?)
          Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: DeviceFailure(
              error,
              actions: [
                // A saved but wrong key (copied from another purifier,
                // mistyped) used to be a dead end: the entry card shows only
                // while no key is stored, so every retry reused the bad one
                // and the only way out was forgetting the whole device.
                if (_key != null &&
                    !_loading &&
                    !isLocalNetworkDeniedText(error)) ...[
                  TextButton.icon(
                    onPressed: () => unawaited(_promptRabbitAirKey()),
                    icon: const Icon(Icons.key_outlined),
                    label: const Text(_changeKeyLabel),
                  ),
                  TextButton.icon(
                    onPressed: () => unawaited(_setUpOverBluetooth()),
                    icon: const Icon(Icons.bluetooth_searching),
                    label: const Text(_setUpLabel),
                  ),
                ],
              ],
            ),
          ),
        if (_loading) ...[
          const SizedBox(height: 48),
          const Center(child: CircularProgressIndicator()),
          const SizedBox(height: 16),
          Center(
            child: Text(
              'Asking the device...',
              style: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
        ] else if (_key == null) ...[
          // Every exchange with this purifier is encrypted under its user
          // key, and none is stored — so the entry card IS the control
          // surface until the owner supplies one.
          _rabbitAirKeyCard(),
        ] else ...[
          // Readings and plain controls first, in the order the spec
          // declares them — but not a select: the mode picker goes last, so
          // the layout keeps a stable position as readings land.
          for (final entity in entities.where(
            (entity) => entity.platform != 'select',
          )) ...[_entityCard(entity), const SizedBox(height: 12)],
          for (final entity in entities.where(
            (entity) => entity.platform == 'select',
          )) ...[_entityCard(entity), const SizedBox(height: 12)],
        ],
      ],
    );
  }

  Widget _entityCard(NetworkEntityDto entity) {
    switch (entity.platform) {
      case 'switch':
        return _switchCard(entity);
      case 'select':
        return _selectCard(entity);
      case 'number':
        return _numberCard(entity);
      default:
        return _sensorCard(entity);
    }
  }

  /// The card shown for a purifier with no stored user key: what the key is,
  /// the two ways to one, and the way in to each. Copying it out of the vendor
  /// app comes first, because setting the purifier up again makes a NEW key and
  /// shuts out everything holding the old one. There is no third way: a
  /// purifier that has a key does not give it out. The key is a long-lived local
  /// secret — entered once here, stored in the platform keychain, and never
  /// sent anywhere but to the purifier it belongs to.
  Widget _rabbitAirKeyCard() {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return Card(
      margin: EdgeInsets.zero,
      color: scheme.secondaryContainer,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.key_outlined, color: scheme.onSecondaryContainer),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'This purifier needs its user key',
                    style: text.titleSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: scheme.onSecondaryContainer,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'Rabbit Air encrypts local control with a per-device key. '
              'There are two ways to get one.\n\n'
              'Already set up with the Rabbit Air app? Copy its key: open '
              'the device page, tap the three-dot menu, choose Rename, then '
              'tap the device name. It shows the 32-character User key.\n\n'
              'Or set the purifier up here over Bluetooth: this app makes a '
              'new key and saves it for you. The new key replaces the old '
              'one, so the Rabbit Air app and anything else using the old '
              'key stop working with this purifier.',
              style: text.bodySmall?.copyWith(
                color: scheme.onSecondaryContainer,
              ),
            ),
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerRight,
              // Wraps, so large text stacks the two instead of cutting one.
              child: Wrap(
                alignment: WrapAlignment.end,
                spacing: 8,
                runSpacing: 4,
                children: [
                  OutlinedButton.icon(
                    onPressed: () => unawaited(_setUpOverBluetooth()),
                    icon: const Icon(Icons.bluetooth_searching),
                    label: const Text(_setUpLabel),
                  ),
                  FilledButton.icon(
                    onPressed: () => unawaited(_promptRabbitAirKey()),
                    icon: const Icon(Icons.edit_outlined),
                    label: const Text('Enter user key'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Set the purifier up from scratch, which makes and stores a new key.
  ///
  /// No device is handed over, though one may be connected: it has to be put in
  /// setup mode first, which drops the link and changes the name it advertises,
  /// so the setup screen looks for it. The key is read again on the way back,
  /// because the one held here may be the one setup just replaced.
  Future<void> _setUpOverBluetooth() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const RabbitAirSetupScreen()),
    );
    if (!mounted) return;
    _key = null;
    await refresh();
  }

  /// The key-entry dialog: 32 hex characters, validated before anything is
  /// stored — a typo here is a purifier that never answers, so the dialog
  /// says so immediately instead. On save the panel reloads, and the first
  /// poll proves the key against the device.
  Future<void> _promptRabbitAirKey() async {
    // Captured before the await: the panel may rebuild under the dialog.
    final messenger = ScaffoldMessenger.maybeOf(context);
    final entered = await showDialog<String>(
      context: context,
      builder: (context) => const _RabbitAirKeyDialog(),
    );
    if (entered == null || !mounted) return;
    try {
      await widget.transport.saveUserKey(entered);
    } catch (e) {
      // A keychain refusal (errSecInteractionNotAllowed on a locked
      // iPhone) used to escape the unawaited() caller as an unhandled
      // error while the card silently stayed up. The text never echoes the
      // key.
      messenger?.sayError(
        e,
        context: 'store Rabbit Air user key',
        fallback: 'Could not store the Rabbit Air user key.',
      );
      return;
    }
    if (!mounted) return;
    setState(() => _key = entered);
    await refresh();
  }

  Widget _card({required Widget child}) => Card(
    margin: EdgeInsets.zero,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: child,
    ),
  );

  Widget _switchCard(NetworkEntityDto entity) {
    final reading = _readings[entity.name];
    final isOn = reading?.isOn;
    final turnOn = _actionFor(entity, 'turn_on');
    final turnOff = _actionFor(entity, 'turn_off');
    final busy = _sending.contains(entity.name);

    return _card(
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  entity.name,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (isOn == null)
                  Text(
                    'State unknown',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
          if (busy)
            const SmallSpinner(size: 24)
          else if (isOn == null) ...[
            // Not a Switch: `isOn ?? false` drew a purifier nobody had heard
            // from as Off, one flip away from sending the opposite of what
            // was meant. Two buttons promise nothing about where it is now.
            OutlinedButton(
              onPressed: turnOn == null
                  ? null
                  : () => unawaited(_send(entity, turnOn)),
              child: const Text('On'),
            ),
            const SizedBox(width: 8),
            OutlinedButton(
              onPressed: turnOff == null
                  ? null
                  : () => unawaited(_send(entity, turnOff)),
              child: const Text('Off'),
            ),
          ] else
            // No name of its own: the Card around this row is one semantics
            // node, so the entity's name above is already what a screen
            // reader says with the switch (pinned by a test — a label here
            // would say it twice).
            Switch(
              value: isOn,
              onChanged: (turnOn == null || turnOff == null)
                  ? null
                  : (wantOn) =>
                        unawaited(_send(entity, wantOn ? turnOn : turnOff)),
            ),
        ],
      ),
    );
  }

  Widget _selectCard(NetworkEntityDto entity) {
    final reading = _readings[entity.name];
    final action = _actionFor(entity, 'select_option');
    final busy = _sending.contains(entity.name);
    // Rabbit Air selects take their options from the spec's own table, so
    // "which is current" is decoded from a state reading.
    final currentRaw = reading?.kind == NetworkReadingKind.option
        ? reading?.raw
        : null;

    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  entity.name,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (busy) const SmallSpinner(),
            ],
          ),
          if (reading?.kind == NetworkReadingKind.unknownOption)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                // Never renamed to a known option: an unrecognised mode
                // shown as "off" would lie about a running purifier.
                'Unrecognized state (${reading!.raw})',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final option in entity.options)
                ChoiceChip(
                  label: Text(option.label),
                  selected: option.raw == currentRaw,
                  onSelected: (busy || action == null)
                      ? null
                      : (_) =>
                            unawaited(_send(entity, action, value: option.raw)),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _numberCard(NetworkEntityDto entity) {
    final reading = _readings[entity.name];
    final action = _actionFor(entity, 'set_value');
    final busy = _sending.contains(entity.name);
    final unit = displayUnit(entity.unit);

    return _card(
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  entity.name,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  reading == null
                      ? 'Unknown'
                      : '${reading.raw}${unit == null ? '' : ' $unit'}',
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              ],
            ),
          ),
          if (busy)
            const SmallSpinner(size: 24)
          else if (action != null)
            IconButton(
              tooltip: 'Set ${entity.name}',
              icon: const Icon(Icons.edit_outlined),
              onPressed: () => unawaited(_editNumber(entity, action)),
            ),
        ],
      ),
    );
  }

  Future<void> _editNumber(
    NetworkEntityDto entity,
    NetworkActionDto action,
  ) async {
    final controller = TextEditingController(
      text: _readings[entity.name]?.number?.toStringAsFixed(0) ?? '',
    );
    final min = entity.setpointMin;
    final max = entity.setpointMax;
    final entered = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Set ${entity.name}'),
        content: TextField(
          controller: controller,
          keyboardType: TextInputType.number,
          autofocus: true,
          decoration: InputDecoration(
            suffixText: displayUnit(entity.unit),
            helperText: switch ((min, max)) {
              (final double lo, final double hi) =>
                'Between ${lo.toStringAsFixed(0)} and ${hi.toStringAsFixed(0)}',
              (final double lo, null) => 'At least ${lo.toStringAsFixed(0)}',
              _ => null,
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(controller.text.trim()),
            child: const Text('Send'),
          ),
        ],
      ),
    );
    // NOT disposed here, for the reason _promptRabbitAirKey above gives: the
    // dialog's pop animation still builds the TextField for a few frames
    // after showDialog returns, and a focused field schedules a caret frame
    // that touches the controller — disposed, that is a notifyListeners
    // assertion in debug and a use-after-dispose in release. Dialog-scoped;
    // collected with the tree.
    if (entered == null || entered.isEmpty || !mounted) return;
    // A decimal comma read as the point, and nothing that is not finite:
    // "NaN" parses and slips past every bound comparison.
    final value = double.tryParse(normalizeDecimalInput(entered));
    if (value == null ||
        !value.isFinite ||
        (min != null && value < min) ||
        (max != null && value > max)) {
      _sayFailed('That is not a value the device accepts.');
      return;
    }
    await _send(entity, action, value: value.toStringAsFixed(0));
  }

  Widget _sensorCard(NetworkEntityDto entity) =>
      RabbitAirReadingCard(entity: entity, reading: _readings[entity.name]);
}

/// A Rabbit Air entity rendered as a pure reading: the name, and the decoded
/// value with its unit. This is the controls panel's sensor card, shared with
/// the setup-mode info panel, where EVERY entity is read-only — a switch's
/// on/off, a select's current option and a number's value all read through
/// the same [NetworkReadingDto] kinds.
class RabbitAirReadingCard extends StatelessWidget {
  final NetworkEntityDto entity;
  final NetworkReadingDto? reading;

  const RabbitAirReadingCard({
    super.key,
    required this.entity,
    required this.reading,
  });

  @override
  Widget build(BuildContext context) {
    final unit = displayUnit(entity.unit);
    final value = switch (reading?.kind) {
      null => 'Unknown',
      NetworkReadingKind.option => reading!.label ?? reading!.raw,
      NetworkReadingKind.onOff => switch (reading!.isOn) {
        true => 'On',
        false => 'Off',
        null => 'Unknown',
      },
      _ => '${reading!.raw}${unit == null ? '' : ' $unit'}',
    };
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: Row(
          children: [
            Expanded(
              child: Text(
                entity.name,
                style: Theme.of(
                  context,
                ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
              ),
            ),
            Text(value, style: Theme.of(context).textTheme.bodyLarge),
          ],
        ),
      ),
    );
  }
}

/// The BLE device screen's Rabbit Air surface: owns the BLE transport pieces
/// (a [RabbitAirBleClient] bound to the screen's existing connection, and the
/// [RabbitAirBleControl] over it) so the shared [RabbitAirControlsPanel] can
/// stay transport-agnostic. The connection itself stays the device screen's —
/// disposing this widget releases only the notification subscription.
class RabbitAirBleControlsPanel extends ConsumerStatefulWidget {
  final String deviceId;
  final String specYaml;
  final List<NetworkEntityDto> entities;

  /// The services the device screen already discovered, forwarded so the
  /// client skips a second discovery round-trip.
  final List<BleDiscoveredService> services;

  /// Drawn over the controls and scrolled with them: pinned above them, it
  /// would leave a small phone no room for any.
  final Widget? leading;

  const RabbitAirBleControlsPanel({
    super.key,
    required this.deviceId,
    required this.specYaml,
    required this.entities,
    required this.services,
    this.leading,
  });

  @override
  ConsumerState<RabbitAirBleControlsPanel> createState() =>
      _RabbitAirBleControlsPanelState();
}

class _RabbitAirBleControlsPanelState
    extends ConsumerState<RabbitAirBleControlsPanel> {
  late final RabbitAirBleClient _client;
  late final RabbitAirBleControl _transport;

  @override
  void initState() {
    super.initState();
    final codec = ref.read(specCodecProvider);
    _client = RabbitAirBleClient(ref.read(bleServiceProvider), codec);
    _transport = RabbitAirBleControl(
      client: _client,
      codec: codec,
      keyStore: ref.read(rabbitAirKeyStoreProvider),
      deviceId: widget.deviceId,
      specYaml: widget.specYaml,
      services: widget.services,
    );
  }

  @override
  void dispose() {
    unawaited(_client.disconnect());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.fromLTRB(8, 8, 8, 40),
    children: [
      ?widget.leading,
      Padding(
        // Keyed, so what they have loaded stays when [leading] comes or goes.
        key: const ValueKey('controls'),
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
        child: RabbitAirControlsPanel(
          specYaml: widget.specYaml,
          entities: widget.entities,
          transport: _transport,
        ),
      ),
    ],
  );
}

/// The key-entry dialog, owning (and disposing) its controller — the old
/// inline dialog left it undisposed because the pop animation still built
/// the field after showDialog returned; a State's dispose runs after that.
class _RabbitAirKeyDialog extends StatefulWidget {
  const _RabbitAirKeyDialog();

  @override
  State<_RabbitAirKeyDialog> createState() => _RabbitAirKeyDialogState();
}

class _RabbitAirKeyDialogState extends State<_RabbitAirKeyDialog> {
  final _controller = TextEditingController();
  String? _validation;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _save() {
    final key = _controller.text.trim();
    if (!RabbitAirKeyStore.isValidUserKey(key)) {
      const message = 'The user key is exactly 32 hex characters (0-9, a-f).';
      setState(() => _validation = message);
      announce(context, message, assertive: true);
      return;
    }
    Navigator.of(context).pop(key);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Rabbit Air user key'),
    content: TextField(
      controller: _controller,
      autofocus: true,
      autocorrect: false,
      // The key encrypts every exchange with the purifier; the keyboard's
      // suggestion model must not learn it and offer it in other apps. Not
      // obscured: a 32-character hex key is transcribed by eye and has to
      // be checkable.
      enableSuggestions: false,
      maxLength: 32,
      decoration: InputDecoration(
        isDense: true,
        border: const OutlineInputBorder(),
        hintText: '32 hex characters, from the Rabbit Air app',
        helperText: 'Device page → Rename → tap the device name',
        errorText: _validation,
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Cancel'),
      ),
      FilledButton(onPressed: _save, child: const Text('Save')),
    ],
  );
}
