// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:flutter/material.dart';

/// The outline every entity card is drawn in: a low surface, an 18 radius
/// and a hairline border. Only the decoration is shared — each card keeps
/// its own padding and margin, which do differ.
BoxDecoration entityCardDecoration(ColorScheme scheme) => BoxDecoration(
  color: scheme.surfaceContainerLow,
  borderRadius: BorderRadius.circular(18),
  border: Border.all(color: scheme.outlineVariant),
);

/// The 44px rounded tile at the head of a control card, holding the
/// entity's icon.
///
/// [background] and [foreground] carry a card's state tint — a lit bulb's
/// colour, an alarm — and fall back to the secondary container pair.
class EntityIconTile extends StatelessWidget {
  final IconData icon;
  final Color? background;
  final Color? foreground;

  const EntityIconTile({
    super.key,
    required this.icon,
    this.background,
    this.foreground,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: 44,
      height: 44,
      decoration: BoxDecoration(
        color: background ?? scheme.secondaryContainer,
        borderRadius: BorderRadius.circular(13),
      ),
      child: Icon(
        icon,
        color: foreground ?? scheme.onSecondaryContainer,
        size: 22,
      ),
    );
  }
}

/// An entity's name as the card's heading, so a screen reader can jump from
/// one control card to the next.
///
/// [container] gives the heading its own semantics node. Without it the
/// header flag merges into whatever node encloses the card; the light cards
/// need the separate node (see their call sites), the others have not been
/// moved over and keep the merged form their tests describe.
class EntityCardTitle extends StatelessWidget {
  final String name;
  final int maxLines;
  final bool container;

  const EntityCardTitle(
    this.name, {
    super.key,
    this.maxLines = 1,
    this.container = false,
  });

  @override
  Widget build(BuildContext context) => Semantics(
    container: container,
    header: true,
    child: Text(
      name,
      style: Theme.of(
        context,
      ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
      maxLines: maxLines,
      overflow: TextOverflow.ellipsis,
    ),
  );
}
