// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/error_text.dart';
import '../providers/network_control_provider.dart';
import '../services/android_tv_control_service.dart';
import '../services/lan_session.dart';

/// Pairs with an Android or Google TV: the television shows a code, and
/// whoever can see it types it here.
class AndroidTvPairingCard extends ConsumerStatefulWidget {
  final String host;

  /// Keep what the pairing yielded.
  final Future<void> Function(Map<String, String> credentials) onPaired;

  const AndroidTvPairingCard({
    super.key,
    required this.host,
    required this.onPaired,
  });

  @override
  ConsumerState<AndroidTvPairingCard> createState() =>
      _AndroidTvPairingCardState();
}

class _AndroidTvPairingCardState extends ConsumerState<AndroidTvPairingCard> {
  final _code = TextEditingController();
  AndroidTvPairingFlow? _flow;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    unawaited(_flow?.close());
    _code.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() act) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await act();
    } catch (e) {
      // A mistyped code leaves the pairing open; anything else ended it.
      if (e is! LanSessionKeyException) {
        unawaited(_flow?.close());
        _flow = null;
      }
      if (!mounted) return;
      setState(
        () => _error = friendlyErrorText(
          e,
          context: 'android tv pairing',
          fallback: 'The pairing did not work. Try again.',
        ),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _begin() => _run(() async {
    _code.clear();
    final flow = await ref
        .read(androidTvPairingClientProvider)
        .begin(widget.host);
    if (!mounted) {
      await flow.close();
      return;
    }
    _flow = flow;
  });

  Future<void> _finish() => _run(() async {
    final flow = _flow;
    if (flow == null) return;
    final credentials = await flow.enter(_code.text);
    await flow.close();
    _flow = null;
    await widget.onPaired(credentials);
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final waiting = _flow != null;
    final error = _error;
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Pair with this TV', style: theme.textTheme.titleMedium),
            const SizedBox(height: 4),
            Text(
              waiting
                  ? 'Type the six characters the TV is showing.'
                  : 'The TV will show a code to type in here. Its buttons '
                        'work once that is done.',
              style: theme.textTheme.bodySmall,
            ),
            if (waiting) ...[
              const SizedBox(height: 8),
              TextField(
                controller: _code,
                autofocus: true,
                autocorrect: false,
                enableSuggestions: false,
                maxLength: 6,
                textCapitalization: TextCapitalization.characters,
                decoration: const InputDecoration(labelText: 'Code on the TV'),
                onSubmitted: _busy ? null : (_) => unawaited(_finish()),
              ),
            ],
            if (error != null) ...[
              const SizedBox(height: 8),
              Text(error, style: TextStyle(color: theme.colorScheme.error)),
            ],
            const SizedBox(height: 8),
            FilledButton(
              onPressed: _busy
                  ? null
                  : () => unawaited(waiting ? _finish() : _begin()),
              child: Text(
                _busy
                    ? 'Working…'
                    : waiting
                    ? 'Finish pairing'
                    : 'Start pairing',
              ),
            ),
          ],
        ),
      ),
    );
  }
}
