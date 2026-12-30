// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:flutter/material.dart';

/// A titled card of label / value rows — what a read-only device reported,
/// one reading per line, with an optional [footnote] under them.
///
/// Shared by the LAN status screens and the read-only Bluetooth panels so a
/// reading looks, and reads aloud, the same over either transport.
class ReadingRowsCard extends StatelessWidget {
  final String title;
  final List<(String, String)> rows;
  final String? footnote;

  const ReadingRowsCard({
    super.key,
    required this.title,
    required this.rows,
    this.footnote,
  });

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // A heading for VoiceOver's rotor, not only a larger font. Its
            // own node: without `container` the flag merged into the card,
            // and the whole card — every row of it — read as one heading.
            Semantics(
              header: true,
              container: true,
              child: Text(title, style: text.titleMedium),
            ),
            const SizedBox(height: 8),
            for (final (label, value) in rows)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: Text(label)),
                    const SizedBox(width: 12),
                    Flexible(child: Text(value, textAlign: TextAlign.end)),
                  ],
                ),
              ),
            if (footnote != null) ...[
              const SizedBox(height: 8),
              Text(footnote!, style: text.bodySmall),
            ],
          ],
        ),
      ),
    );
  }
}
