// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:flutter/material.dart';

/// A setup wizard's "working on it" stage: a spinner and one line saying
/// what is happening right now.
class WizardBusy extends StatelessWidget {
  final String label;

  const WizardBusy({super.key, required this.label});

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircularProgressIndicator(),
            const SizedBox(height: 24),
            Text(
              label,
              textAlign: TextAlign.center,
              style: text.bodyLarge?.copyWith(height: 1.5),
            ),
          ],
        ),
      ),
    );
  }
}

/// What a wizard stage is and what it asks for: a bold title over a muted
/// paragraph.
///
/// [centered] is the opening-page form, under a large icon, with a little
/// more air between the two; the form stages keep both left-aligned and
/// tighter. Meant for a scrolling list, whose width it fills.
class StageHeading extends StatelessWidget {
  final String title;
  final String body;
  final bool centered;

  const StageHeading({
    super.key,
    required this.title,
    required this.body,
    this.centered = false,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final align = centered ? TextAlign.center : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          title,
          textAlign: align,
          style: text.headlineSmall?.copyWith(
            fontWeight: FontWeight.w700,
            letterSpacing: -0.4,
          ),
        ),
        SizedBox(height: centered ? 12 : 8),
        Text(
          body,
          textAlign: align,
          style: text.bodyMedium?.copyWith(
            color: scheme.onSurfaceVariant,
            height: 1.5,
          ),
        ),
      ],
    );
  }
}
