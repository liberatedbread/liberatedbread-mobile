// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:flutter/material.dart';

import '../services/wake_on_lan_service.dart';
import 'announce.dart';

/// What a TV has to allow for a wake signal to do anything.
const wakeHint =
    'The TV must allow being turned on over the network. LG calls it Turn On '
    'Via WiFi or Wake on LAN, Samsung Power On with Mobile.';

/// Ask for the MAC address a wake signal needs. Answers it, or null when the
/// person thought better of it.
Future<String?> askWakeMac(BuildContext context, {String? current}) =>
    showDialog<String>(
      context: context,
      builder: (_) => _WakeMacDialog(current: current),
    );

class _WakeMacDialog extends StatefulWidget {
  final String? current;

  const _WakeMacDialog({this.current});

  @override
  State<_WakeMacDialog> createState() => _WakeMacDialogState();
}

class _WakeMacDialogState extends State<_WakeMacDialog> {
  late final _controller = TextEditingController(text: widget.current);
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final mac = parseWakeMac(_controller.text);
    if (mac == null) {
      const message = 'Enter 12 digits and letters A to F';
      setState(() => _error = message);
      announce(context, message, assertive: true);
      return;
    }
    Navigator.of(context).pop(mac);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: const Text('The TV’s MAC address'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Turning the TV on needs this. Find it in the TV’s settings, under '
          'Network or About, or in your router’s list of devices. Use the one '
          'for how the TV is connected, Wi-Fi or cable.',
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _controller,
          autofocus: true,
          autocorrect: false,
          enableSuggestions: false,
          textCapitalization: TextCapitalization.characters,
          textInputAction: TextInputAction.done,
          decoration: InputDecoration(
            labelText: 'MAC address',
            hintText: 'A1:B2:C3:D4:E5:F6',
            errorText: _error,
            errorMaxLines: 3,
          ),
          onSubmitted: (_) => _submit(),
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Cancel'),
      ),
      FilledButton(onPressed: _submit, child: const Text('Turn on')),
    ],
  );
}
