// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:flutter/material.dart';

import '../core/decimal_input.dart';
import 'announce.dart';

/// Ask for a number, or null when the user thinks better of it. What
/// [problem] says of one that will not do is shown, and the dialog stays.
Future<double?> promptForNumber(
  BuildContext context, {
  required String title,
  required String initial,
  required String? unit,
  required String? Function(double value) problem,
  String? helperText,
  String confirmLabel = 'OK',
}) => showDialog<double>(
  context: context,
  builder: (context) => _NumberDialog(
    title: title,
    initial: initial,
    unit: unit,
    problem: problem,
    helperText: helperText,
    confirmLabel: confirmLabel,
  ),
);

class _NumberDialog extends StatefulWidget {
  final String title;
  final String initial;
  final String? unit;
  final String? helperText;
  final String confirmLabel;
  final String? Function(double value) problem;

  const _NumberDialog({
    required this.title,
    required this.initial,
    required this.unit,
    required this.helperText,
    required this.confirmLabel,
    required this.problem,
  });

  @override
  State<_NumberDialog> createState() => _NumberDialogState();
}

class _NumberDialogState extends State<_NumberDialog> {
  // Owned here and not by the caller: the field is still being drawn while
  // the dialog closes.
  late final _field = TextEditingController(text: widget.initial)
    ..selection = TextSelection(
      baseOffset: 0,
      extentOffset: widget.initial.length,
    );
  String? _error;

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  void _done() {
    final value = double.tryParse(normalizeDecimalInput(_field.text));
    final problem = value == null || !value.isFinite
        ? 'Enter a number.'
        : widget.problem(value);
    if (problem == null) return Navigator.of(context).pop(value);
    setState(() => _error = problem);
    // Focus stays on the button, so nothing else would say it.
    announce(context, problem, assertive: true);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: Text(widget.title),
    content: TextField(
      controller: _field,
      autofocus: true,
      // Signed and decimal: the digits-only pad on iOS has neither a minus nor
      // a decimal key.
      keyboardType: const TextInputType.numberWithOptions(
        signed: true,
        decimal: true,
      ),
      decoration: InputDecoration(
        border: const OutlineInputBorder(),
        labelText: 'Value',
        suffixText: widget.unit,
        helperText: widget.helperText,
        errorText: _error,
      ),
      onSubmitted: (_) => _done(),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Cancel'),
      ),
      FilledButton(onPressed: _done, child: Text(widget.confirmLabel)),
    ],
  );
}
