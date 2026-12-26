// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';

import '../core/error_text.dart';
import '../services/byte_link.dart';
import '../services/traffic_log.dart';
import '../widgets/traffic_view.dart';

/// The usual speeds, slowest first.
const serialBaudRates = [
  1200,
  2400,
  4800,
  9600,
  19200,
  38400,
  57600,
  115200,
  230400,
  460800,
  921600,
];

enum _LineEnding {
  none('No line ending', ''),
  lf('LF', '\n'),
  cr('CR', '\r'),
  crlf('CR LF', '\r\n');

  final String label;
  final String characters;

  const _LineEnding(this.label, this.characters);
}

/// Bytes typed as hex, spaced or not; null when they are not that.
List<int>? parseHexBytes(String text) {
  final digits = text.replaceAll(
    RegExp(r'0x|[\s,:]', caseSensitive: false),
    '',
  );
  if (digits.isEmpty ||
      digits.length.isOdd ||
      !RegExp(r'^[0-9a-fA-F]+$').hasMatch(digits)) {
    return null;
  }
  return [
    for (var i = 0; i < digits.length; i += 2)
      int.parse(digits.substring(i, i + 2), radix: 16),
  ];
}

/// A serial line to type at: a USB adapter, or a Bluetooth serial module.
class SerialTerminalScreen extends StatefulWidget {
  final String title;

  /// Opens the line. [baudRate] means something only when [hasBaudRate].
  final Future<ByteLink> Function(int baudRate) open;

  /// Whether the speed is the user's to choose. A Bluetooth module's is set
  /// on the module, which leaves nothing to ask: the line opens with the
  /// screen.
  final bool hasBaudRate;

  const SerialTerminalScreen({
    super.key,
    required this.title,
    required this.open,
    required this.hasBaudRate,
  });

  @override
  State<SerialTerminalScreen> createState() => _SerialTerminalScreenState();
}

class _SerialTerminalScreenState extends State<SerialTerminalScreen> {
  final TrafficLog _log = TrafficLog();
  final TextEditingController _input = TextEditingController();
  final FocusNode _focus = FocusNode();
  int _baudRate = 9600;
  _LineEnding _ending = _LineEnding.crlf;
  bool _hex = false;
  bool _opening = false;
  ByteLink? _link;
  StreamSubscription<List<int>>? _received;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (widget.hasBaudRate) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_open());
    });
  }

  @override
  void dispose() {
    final link = _link;
    _link = null;
    unawaited(_received?.cancel());
    unawaited(link?.close().catchError((Object _) {}));
    _log.dispose();
    _input.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _open() async {
    if (_opening || _link != null) return;
    setState(() {
      _opening = true;
      _error = null;
    });
    try {
      final link = await widget.open(_baudRate);
      if (!mounted) {
        await link.close();
        return;
      }
      _received = link.input.listen(
        (bytes) => _log.add(TrafficDirection.received, bytes),
        onError: (Object e) => _ended(link, e),
        onDone: () => _ended(link, null),
      );
      setState(() => _link = link);
      _focus.requestFocus();
    } on Object catch (e) {
      if (!mounted) return;
      setState(
        () => _error = friendlyErrorText(
          e,
          context: 'serial terminal',
          fallback: 'Could not open the connection.',
        ),
      );
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  void _ended(ByteLink link, Object? cause) {
    if (_link != link) return;
    unawaited(_close());
    setState(
      () => _error = cause == null
          ? 'The connection ended.'
          : friendlyErrorText(
              cause,
              context: 'serial terminal',
              fallback: 'The connection was lost.',
            ),
    );
  }

  Future<void> _close() async {
    final link = _link;
    if (link == null) return;
    setState(() => _link = null);
    unawaited(_received?.cancel());
    _received = null;
    try {
      await link.close();
    } on Object catch (e) {
      friendlyErrorText(e, context: 'closing the serial line', fallback: '');
    }
  }

  Future<void> _send() async {
    final link = _link;
    if (link == null) return;
    final List<int> bytes;
    if (_hex) {
      final parsed = parseHexBytes(_input.text);
      if (parsed == null) {
        setState(() => _error = 'Type whole bytes in hex, like 41 54 0D.');
        return;
      }
      bytes = parsed;
    } else {
      bytes = utf8.encode('${_input.text}${_ending.characters}');
    }
    if (bytes.isEmpty) return;
    setState(() => _error = null);
    try {
      await link.write(bytes);
      if (!mounted) return;
      _log.add(TrafficDirection.sent, bytes);
      _input.clear();
    } on Object catch (e) {
      if (!mounted) return;
      setState(
        () => _error = friendlyErrorText(
          e,
          context: 'serial terminal send',
          fallback: 'That could not be sent.',
        ),
      );
    }
    _focus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final open = _link != null;
    final error = _error;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title),
        actions: [
          IconButton(
            tooltip: _hex ? 'Show as text' : 'Show as hex',
            icon: Icon(_hex ? Icons.abc : Icons.hexagon_outlined),
            onPressed: () => setState(() => _hex = !_hex),
          ),
          IconButton(
            tooltip: 'Clear',
            icon: const Icon(Icons.delete_sweep_outlined),
            onPressed: _log.clear,
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: Wrap(
                spacing: 16,
                runSpacing: 8,
                alignment: WrapAlignment.center,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (widget.hasBaudRate)
                    DropdownButton<int>(
                      value: _baudRate,
                      items: [
                        for (final rate in serialBaudRates)
                          DropdownMenuItem(
                            value: rate,
                            child: Text('$rate baud, 8N1'),
                          ),
                      ],
                      // Set when the port is opened.
                      onChanged: open || _opening
                          ? null
                          : (rate) => setState(() => _baudRate = rate!),
                    ),
                  if (open)
                    OutlinedButton(
                      onPressed: () => unawaited(_close()),
                      child: const Text('Disconnect'),
                    )
                  else
                    FilledButton(
                      onPressed: _opening ? null : () => unawaited(_open()),
                      child: Text(_opening ? 'Connecting…' : 'Connect'),
                    ),
                ],
              ),
            ),
            if (error != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Text(error, style: TextStyle(color: scheme.error)),
              ),
            const Divider(height: 1),
            Expanded(
              child: TrafficView(log: _log, hex: _hex),
            ),
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _input,
                      focusNode: _focus,
                      enabled: open,
                      autocorrect: false,
                      enableSuggestions: false,
                      textInputAction: TextInputAction.send,
                      decoration: InputDecoration(
                        labelText: _hex ? 'Bytes in hex' : 'Text to send',
                      ),
                      onSubmitted: (_) => unawaited(_send()),
                    ),
                  ),
                  if (!_hex)
                    PopupMenuButton<_LineEnding>(
                      tooltip: 'Line ending: ${_ending.label}',
                      icon: const Icon(Icons.keyboard_return),
                      initialValue: _ending,
                      onSelected: (ending) => setState(() => _ending = ending),
                      itemBuilder: (_) => [
                        for (final ending in _LineEnding.values)
                          PopupMenuItem(
                            value: ending,
                            child: Text(ending.label),
                          ),
                      ],
                    ),
                  IconButton(
                    tooltip: 'Send',
                    icon: const Icon(Icons.send),
                    onPressed: open ? () => unawaited(_send()) : null,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
