// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:flutter/material.dart';

import '../../core/decimal_input.dart';
import '../../services/uv/uv_export_service.dart' show formatMm;

/// A length in millimetres, typed.
///
/// It takes effect on Done or on leaving the field, not at every digit: on
/// the way to 120 the width would be 1 and then 12. While nobody is typing
/// in it, it follows [value].
class MmField extends StatefulWidget {
  final String label;
  final double value;
  final double min;
  final double max;
  final ValueChanged<double> onChanged;

  const MmField({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.min = double.negativeInfinity,
    this.max = double.infinity,
  });

  @override
  State<MmField> createState() => _MmFieldState();
}

class _MmFieldState extends State<MmField> {
  late final _text = TextEditingController(text: formatMm(widget.value));
  final _focus = FocusNode();
  String? _error;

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
      _text.text = formatMm(widget.value);
      _error = null;
    }
  }

  void _commit() {
    if (!mounted || _text.text == formatMm(widget.value)) return;
    final typed = double.tryParse(normalizeDecimalInput(_text.text));
    final ok =
        typed != null &&
        typed.isFinite &&
        typed >= widget.min &&
        typed <= widget.max;
    setState(() => _error = ok ? null : _range);
    if (ok) widget.onChanged(typed);
  }

  String get _range => widget.min.isFinite && widget.max.isFinite
      ? '${formatMm(widget.min)} to ${formatMm(widget.max)}'
      : widget.min.isFinite
      ? 'At least ${formatMm(widget.min)}'
      : 'A number';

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
