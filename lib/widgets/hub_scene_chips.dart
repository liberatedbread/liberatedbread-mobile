// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:flutter/material.dart';

/// The scenes of one room behind a hub, the last one recalled marked.
class HubSceneChips extends StatelessWidget {
  final String roomName;
  final List<({int id, String? name})> scenes;
  final int? current;

  /// Null while something is being sent.
  final ValueChanged<int>? onRecall;

  const HubSceneChips({
    super.key,
    required this.roomName,
    required this.scenes,
    required this.current,
    required this.onRecall,
  });

  @override
  Widget build(BuildContext context) {
    final recall = onRecall;
    return Wrap(
      spacing: 8,
      children: [
        for (final (i, scene) in scenes.indexed)
          if (scene.name ?? 'Scene ${i + 1}' case final label)
            ChoiceChip(
              label: Text(label, semanticsLabel: '$label, $roomName'),
              selected: scene.id == current,
              onSelected: recall == null ? null : (_) => recall(scene.id),
            ),
      ],
    );
  }
}
