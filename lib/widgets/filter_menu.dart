// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:flutter/material.dart';

/// One choice out of a list, as wide as its card. A long list is found by
/// typing: 213 effects are too many to scroll through.
class FilterMenu extends StatelessWidget {
  final String label;
  final double? value;
  final List<({double value, String label})> choices;

  /// Null while there is nothing to be done about it.
  final ValueChanged<double>? onPick;

  /// More choices than this and the list can be typed into.
  static const _longList = 20;

  const FilterMenu({
    super.key,
    required this.label,
    required this.value,
    required this.choices,
    required this.onPick,
  });

  @override
  Widget build(BuildContext context) => DropdownMenu<double>(
    // Back to nothing picked, as after a refusal, the menu would go on
    // showing what was.
    key: ValueKey(value == null),
    label: Text(label),
    initialSelection: value,
    enabled: onPick != null,
    expandedInsets: EdgeInsets.zero,
    menuHeight: 320,
    enableFilter: choices.length > _longList,
    requestFocusOnTap: choices.length > _longList,
    dropdownMenuEntries: [
      for (final c in choices)
        DropdownMenuEntry(value: c.value, label: c.label),
    ],
    onSelected: (v) {
      if (v != null) onPick?.call(v);
    },
  );
}
