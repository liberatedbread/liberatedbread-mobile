// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// Finding one device type among the catalogue's hundreds: the search box, its
// matching, and the row, shared by the pairing guide and the type picker.
import 'package:flutter/material.dart';

import '../core/device_pictogram.dart';

/// Whether [query] finds a device: name or maker, case-insensitively, so
/// "ember" finds the mug and "govee" every Govee light. Every word must match,
/// so "govee strip" narrows rather than widens. An empty query finds all.
bool catalogueSearchMatches(
  String query, {
  required String deviceName,
  required String manufacturer,
}) {
  final haystack = '$deviceName $manufacturer'.toLowerCase();
  return query
      .toLowerCase()
      .split(RegExp(r'\s+'))
      .where((t) => t.isNotEmpty)
      .every(haystack.contains);
}

/// The box to type that query into. [onChanged] hears every edit, clearing
/// included.
class CatalogueSearchField extends StatefulWidget {
  final ValueChanged<String> onChanged;

  const CatalogueSearchField({super.key, required this.onChanged});

  @override
  State<CatalogueSearchField> createState() => _CatalogueSearchFieldState();
}

class _CatalogueSearchFieldState extends State<CatalogueSearchField> {
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: _search,
    builder: (context, value, _) => TextField(
      controller: _search,
      // A product name, not prose: autocorrect turning "Govee" into "Give"
      // empties the list.
      autocorrect: false,
      enableSuggestions: false,
      textInputAction: TextInputAction.search,
      decoration: InputDecoration(
        labelText: 'Search by name or maker',
        prefixIcon: const Icon(Icons.search),
        border: const OutlineInputBorder(),
        suffixIcon: value.text.isEmpty
            ? null
            : IconButton(
                tooltip: 'Clear search',
                icon: const Icon(Icons.clear),
                onPressed: () {
                  _search.clear();
                  widget.onChanged('');
                },
              ),
      ),
      onChanged: widget.onChanged,
    ),
  );
}

/// One device type: its glyph, its name, and what there is to say about it.
class CatalogueDeviceCard extends StatelessWidget {
  final String deviceName;
  final String? subtitle;

  /// The spec's `device.pictogram` and `device.category`, for the glyph.
  final String? pictogram;
  final String? category;
  final IconData trailing;
  final VoidCallback onTap;

  const CatalogueDeviceCard({
    super.key,
    required this.deviceName,
    required this.subtitle,
    required this.pictogram,
    required this.category,
    this.trailing = Icons.chevron_right,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Card(
      margin: EdgeInsets.zero,
      child: ListTile(
        leading: Icon(
          DevicePictogram.forDevice(pictogram: pictogram, category: category),
          color: scheme.secondary,
        ),
        title: Text(
          deviceName,
          style: text.titleMedium?.copyWith(fontWeight: FontWeight.w600),
        ),
        subtitle: switch (subtitle) {
          null => null,
          final line => Text(
            line,
            style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
          ),
        },
        trailing: Icon(trailing),
        onTap: onTap,
      ),
    );
  }
}

/// A quiet line where a list has nothing, or nothing more, to show.
class CatalogueNote extends StatelessWidget {
  final String message;

  const CatalogueNote(this.message, {super.key});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Text(
      message,
      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
        color: Theme.of(context).colorScheme.onSurfaceVariant,
        height: 1.5,
      ),
    ),
  );
}
