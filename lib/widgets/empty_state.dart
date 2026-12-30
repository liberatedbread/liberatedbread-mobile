// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:flutter/material.dart';

/// What a list screen shows instead of its list: a centred, narrow column of
/// an optional icon, an optional bold title, a muted explanation and an
/// optional way out.
///
/// Shared so "nothing here yet" and "could not load this" look the same on
/// every tab. The 320 cap keeps the explanation a readable paragraph on a
/// tablet rather than one line across the whole screen.
class EmptyState extends StatelessWidget {
  final IconData? icon;
  final String? title;
  final String body;

  /// A button under the text — a retry, typically.
  final Widget? action;

  const EmptyState({
    super.key,
    this.icon,
    this.title,
    required this.body,
    this.action,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 320),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 48, color: scheme.onSurfaceVariant),
              const SizedBox(height: 16),
            ],
            if (title != null) ...[
              Text(
                title!,
                textAlign: TextAlign.center,
                style: text.titleMedium?.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
            ],
            Text(
              body,
              textAlign: TextAlign.center,
              style: text.bodyMedium?.copyWith(
                color: scheme.onSurfaceVariant,
                height: 1.5,
              ),
            ),
            if (action != null) ...[const SizedBox(height: 16), action!],
          ],
        ),
      ),
    );
  }
}
