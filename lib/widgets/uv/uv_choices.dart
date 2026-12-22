// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:flutter/material.dart';

/// A row of chips to pick one of [all] with.
class UvChoices<T> extends StatelessWidget {
  final List<T> all;
  final T selected;
  final String Function(T) label;
  final ValueChanged<T> onSelected;

  const UvChoices(
    this.all, {
    super.key,
    required this.selected,
    required this.label,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 8,
    children: [
      for (final each in all)
        ChoiceChip(
          label: Text(label(each)),
          selected: each == selected,
          onSelected: (_) => onSelected(each),
        ),
    ],
  );
}
