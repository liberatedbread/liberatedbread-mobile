// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/error_text.dart';
import '../core/log.dart';
import '../models/network_device.dart';
import '../providers/network_control_provider.dart';
import '../providers/spec_codec_provider.dart';
import '../services/json_fields.dart';
import '../services/network_command_sender.dart';
import '../services/spec_codec.dart';
import 'announce.dart';

/// Pairs with a TV that shows a PIN and trades it for a key, where the spec
/// describes the exchange as two HTTP commands.
class NetworkPinPairingCard extends ConsumerStatefulWidget {
  final NetworkDevice device;
  final NetworkControls controls;
  final NetworkPinPairingDto pairing;

  /// Whether the TV turned away a key this phone holds.
  final bool again;

  /// Keep what the pairing yielded.
  final Future<void> Function(Map<String, String> credentials) onPaired;

  const NetworkPinPairingCard({
    super.key,
    required this.device,
    required this.controls,
    required this.pairing,
    required this.onPaired,
    this.again = false,
  });

  @override
  ConsumerState<NetworkPinPairingCard> createState() =>
      _NetworkPinPairingCardState();
}

/// Why the TV said no, in words, and whether its PIN is still good.
class _PinPairingException implements UserFacingException {
  @override
  final String message;
  final bool pinStillShown;

  const _PinPairingException(this.message, {this.pinStillShown = false});
}

class _NetworkPinPairingCardState extends ConsumerState<NetworkPinPairingCard> {
  final _pin = TextEditingController();

  /// This card's own, so leaving the screen can still take the PIN off the TV.
  late final NetworkCommandSender _sender;
  late final SpecCodec _codec;

  /// What the TV answered when it put up the PIN, by the parameter each part
  /// goes back in. Null when it is showing none.
  Map<String, String>? _echoes;
  bool _busy = false;

  /// The request in hand, or the last one.
  Future<void> _running = Future.value();
  String? _error;

  @override
  void initState() {
    super.initState();
    _codec = ref.read(specCodecProvider);
    _sender = ref.read(networkCommandSenderFactoryProvider)(
      device: widget.device,
      specYaml: widget.controls.specYaml,
      capabilities: widget.controls.capabilities,
    );
  }

  @override
  void dispose() {
    // After the request in hand: the PIN it puts up is not wanted either.
    unawaited(_running.then((_) => _cancel()).whenComplete(_sender.close));
    _pin.dispose();
    super.dispose();
  }

  Future<Map<String, dynamic>?> _ask(
    String command,
    Map<String, String> values,
  ) async => tryJsonObject(
    await _sender.sendHttpRequest(
      await _codec.renderNetworkHttpCommand(
        specYaml: widget.controls.specYaml,
        commandName: command,
        values: values,
      ),
    ),
  );

  Future<void> _cancel() async {
    final echoes = _echoes;
    final command = widget.pairing.cancelCommand;
    _echoes = null;
    if (echoes == null || command == null) return;
    try {
      await _ask(command, echoes);
    } catch (e) {
      Log.net.debug('could not cancel the pairing: $e');
    }
  }

  Future<void> _run(Future<void> Function() act) =>
      _busy ? _running : _running = _attempt(act);

  Future<void> _attempt(Future<void> Function() act) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await act();
    } catch (e) {
      if (e is _PinPairingException && !e.pinStillShown) _echoes = null;
      if (!mounted) return;
      final error = friendlyErrorText(
        e,
        context: 'pin pairing',
        fallback: 'The pairing did not work. Try again.',
      );
      setState(() => _error = error);
      announce(context, error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _begin() => _run(() async {
    _pin.clear();
    await _cancel();
    final reply = await _ask(widget.pairing.startCommand, const {});
    final echoes = {
      for (final echo in widget.pairing.echoes)
        echo.param: ?jsonAt(reply, echo.field),
    };
    if (smartCastRefusal(reply) != null ||
        echoes.length != widget.pairing.echoes.length) {
      throw _refusal(reply);
    }
    _echoes = echoes;
  });

  Future<void> _finish() => _run(() async {
    final echoes = _echoes;
    final pin = _pin.text.trim();
    if (echoes == null || pin.isEmpty) return;
    final reply = await _ask(widget.pairing.confirmCommand, {
      ...echoes,
      widget.pairing.pinParam: pin,
    });
    final key = jsonAt(reply, widget.pairing.replyPath) ?? '';
    if (smartCastRefusal(reply) != null || key.isEmpty) throw _refusal(reply);
    _echoes = null;
    await widget.onPaired({widget.pairing.credential: key});
  });

  static _PinPairingException _refusal(Map<String, dynamic>? reply) =>
      switch (smartCastRefusal(reply)) {
        'PAIRING_DENIED' => const _PinPairingException(
          'That is not the PIN on the TV. Check it and try again.',
          pinStillShown: true,
        ),
        'VALUE_OUT_OF_RANGE' => const _PinPairingException(
          'The TV could not read that PIN. Type only what it shows.',
          pinStillShown: true,
        ),
        'BLOCKED' => const _PinPairingException(
          'The TV is already pairing with something. Finish or cancel that '
          'on the TV, then try again.',
        ),
        'MAX_CHALLENGES_EXCEEDED' => const _PinPairingException(
          'Too many wrong PINs. Ask the TV for a new one.',
        ),
        _ => const _PinPairingException(
          'The TV did not finish the pairing. Ask it for a new PIN.',
        ),
      };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final waiting = _echoes != null;
    final error = _error;
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.again ? 'Pair with this TV again' : 'Pair with this TV',
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: 4),
            Text(
              waiting
                  ? 'Type the PIN the TV is showing.'
                  : widget.again
                  ? 'The TV no longer accepts this phone. It will show a new '
                        'PIN to type in here.'
                  : 'The TV will show a PIN to type in here. Its buttons work '
                        'once that is done.',
              style: theme.textTheme.bodySmall,
            ),
            if (waiting) ...[
              const SizedBox(height: 8),
              TextField(
                controller: _pin,
                autofocus: true,
                autocorrect: false,
                enableSuggestions: false,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'PIN on the TV'),
                onSubmitted: (_) => unawaited(_finish()),
              ),
            ],
            if (error != null) ...[
              const SizedBox(height: 8),
              Text(error, style: TextStyle(color: theme.colorScheme.error)),
            ],
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton(
                  onPressed: _busy
                      ? null
                      : () => unawaited(waiting ? _finish() : _begin()),
                  child: Text(
                    _busy
                        ? 'Working…'
                        : waiting
                        ? 'Finish pairing'
                        : 'Show PIN on the TV',
                  ),
                ),
                if (waiting)
                  TextButton(
                    onPressed: _busy ? null : () => unawaited(_begin()),
                    child: const Text('Show a new PIN'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
