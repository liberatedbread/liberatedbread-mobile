// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:flutter/material.dart';

import '../../core/decimal_input.dart';
import '../../core/value_format.dart';

/// A length in millimetres, typed.
///
/// It takes effect on Done or on leaving the field, not at every digit: on
/// the way to 120 the width would be 1 and then 12. While nobody is typing
/// in it, it follows [value].
class MmField extends StatefulWidget {
  final String label;

  /// Null while there is none yet, which shows as an empty field.
  final double? value;
  final double min;
  final double max;
  final ValueChanged<double> onChanged;

  const MmField({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    required this.min,
    required this.max,
  });

  @override
  State<MmField> createState() => _MmFieldState();
}

class _MmFieldState extends State<MmField> {
  late final _text = TextEditingController(text: _shown);
  final _focus = FocusNode();
  String? _error;

  String get _shown => switch (widget.value) {
    final value? => formatMm(value),
    null => '',
  };

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (!_focus.hasFocus) _commit();
    });
  }

  @override
  void didUpdateWidget(MmField old) {
    super.didUpdateWidget(old);
    if (widget.value != old.value && !_focus.hasFocus) {
      _text.text = _shown;
      _error = null;
    }
  }

  void _commit() {
    if (!mounted || _text.text == _shown) return;
    final typed = double.tryParse(normalizeDecimalInput(_text.text));
    final ok = typed != null && typed >= widget.min && typed <= widget.max;
    setState(
      () => _error = ok
          ? null
          : '${formatMm(widget.min)} to ${formatMm(widget.max)}',
    );
    if (ok) widget.onChanged(typed);
  }

  @override
  void dispose() {
    _focus.dispose();
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: _text,
      focusNode: _focus,
      keyboardType: const TextInputType.numberWithOptions(
        decimal: true,
        signed: true,
      ),
      onSubmitted: (_) => _commit(),
      decoration: InputDecoration(
        labelText: widget.label,
        suffixText: 'mm',
        errorText: _error,
        isDense: true,
      ),
    );
  }
}
