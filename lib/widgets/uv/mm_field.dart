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

  /// Told when what was typed is no length this takes, for a caller that must
  /// not go on with the last one. The typing stays, with what is wrong with it.
  final VoidCallback? onInvalid;

  const MmField({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    required this.min,
    required this.max,
    this.onInvalid,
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
    // A value taken away because of what was typed leaves the typing alone.
    final refused = _error != null && widget.value == null;
    if (widget.value != old.value && !_focus.hasFocus && !refused) {
      _text.text = _shown;
      _error = null;
    }
  }

  void _commit() {
    if (!mounted) return;
    if (_text.text == _shown) {
      if (_error != null) setState(() => _error = null);
      return;
    }
    final typed = double.tryParse(normalizeDecimalInput(_text.text));
    final ok = typed != null && typed >= widget.min && typed <= widget.max;
    setState(
      () => _error = ok
          ? null
          : '${formatMm(widget.min)} to ${formatMm(widget.max)}',
    );
    ok ? widget.onChanged(typed) : widget.onInvalid?.call();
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
