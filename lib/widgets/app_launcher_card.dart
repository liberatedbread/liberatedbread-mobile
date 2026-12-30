// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';

import 'package:flutter/material.dart';

import 'small_spinner.dart';

/// Apps to offer on a TV that will open one but not say which it has, by the
/// parameter its spec takes one in. Only what a spec or the app's own maker
/// documents; anything else is typed.
const commonTvApps = <String, List<({String name, String value})>>{
  // Android TV opens whichever app claims a link.
  'app_link': [
    (name: 'Netflix', value: 'https://www.netflix.com/title'),
    (name: 'YouTube', value: 'https://www.youtube.com'),
    (name: 'Plex', value: 'plex://'),
  ],
  // Samsung's own ids.
  'app_id': [(name: 'Web browser', value: 'org.tizen.browser')],
};

/// Opens an app on a TV that cannot say which ones it has: a few common ones,
/// the ones opened from here before, and a field for any other.
class AppLauncherCard extends StatefulWidget {
  final List<({String name, String value})> common;

  /// What was typed and opened before, newest first.
  final List<String> recent;
  final bool busy;

  /// Open one, and say whether the TV took it.
  final Future<bool> Function(String app) onOpen;

  const AppLauncherCard({
    super.key,
    required this.common,
    required this.recent,
    required this.busy,
    required this.onOpen,
  });

  @override
  State<AppLauncherCard> createState() => _AppLauncherCardState();
}

class _AppLauncherCardState extends State<AppLauncherCard> {
  final _typed = TextEditingController();

  @override
  void dispose() {
    _typed.dispose();
    super.dispose();
  }

  Future<void> _openTyped() async {
    final app = _typed.text.trim();
    if (app.isEmpty || widget.busy) return;
    if (await widget.onOpen(app) && mounted) _typed.clear();
  }

  Widget _chips(String title, List<({String name, String value})> apps) =>
      Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: Theme.of(context).textTheme.bodySmall),
            Wrap(
              spacing: 8,
              children: [
                for (final app in apps)
                  ActionChip(
                    label: Text(app.name),
                    onPressed: widget.busy
                        ? null
                        : () => unawaited(widget.onOpen(app.value)),
                  ),
              ],
            ),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) => Card(
    margin: EdgeInsets.zero,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Semantics(
                  container: true,
                  header: true,
                  child: Text(
                    'Open an app',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
              ),
              if (widget.busy) const SmallSpinner(),
            ],
          ),
          if (widget.common.isNotEmpty)
            _chips('Common apps - may not be installed', widget.common),
          if (widget.recent.isNotEmpty)
            _chips('Opened before', [
              for (final app in widget.recent) (name: app, value: app),
            ]),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _typed,
                  autocorrect: false,
                  enableSuggestions: false,
                  textInputAction: TextInputAction.go,
                  decoration: const InputDecoration(
                    isDense: true,
                    border: OutlineInputBorder(),
                    labelText: 'Other app link or id',
                  ),
                  onSubmitted: (_) => unawaited(_openTyped()),
                ),
              ),
              IconButton(
                tooltip: 'Open app',
                icon: const Icon(Icons.open_in_new),
                onPressed: widget.busy ? null : () => unawaited(_openTyped()),
              ),
            ],
          ),
        ],
      ),
    ),
  );
}
