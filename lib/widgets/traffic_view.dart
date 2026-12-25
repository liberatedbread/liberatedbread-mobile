// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:flutter/material.dart';

import '../services/traffic_log.dart';

/// A [TrafficLog], newest at the bottom and kept in view.
class TrafficView extends StatelessWidget {
  final TrafficLog log;
  final bool hex;

  const TrafficView({super.key, required this.log, required this.hex});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: log,
      builder: (context, _) {
        final entries = log.entries;
        if (entries.isEmpty) {
          return Center(
            child: Text(
              'Nothing sent or received yet',
              style: TextStyle(color: scheme.onSurfaceVariant),
            ),
          );
        }
        return SelectionArea(
          child: ListView.builder(
            // From the bottom up, which is what keeps the newest in view.
            reverse: true,
            padding: const EdgeInsets.all(12),
            itemCount: entries.length,
            itemBuilder: (context, index) {
              final entry = entries[entries.length - 1 - index];
              final sent = entry.direction == TrafficDirection.sent;
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Text(
                  '${sent ? '→' : '←'} ${hex ? entry.hex : entry.text}',
                  semanticsLabel:
                      '${sent ? 'Sent' : 'Received'} '
                      '${hex ? entry.hex : entry.text}',
                  style: TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 13,
                    color: sent ? scheme.primary : scheme.onSurface,
                  ),
                ),
              );
            },
          ),
        );
      },
    );
  }
}
