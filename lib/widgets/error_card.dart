// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:flutter/material.dart';

/// A failure the screen cannot carry on past, in the error-container colours
/// so it reads as the thing to deal with before anything below it.
///
/// [children] go under the message inside the same card — the ways out, when
/// "try again" is not one of them. They are not recoloured: text among them
/// has to ask for `onErrorContainer` itself.
class ErrorCard extends StatelessWidget {
  final String message;
  final List<Widget> children;

  const ErrorCard({super.key, required this.message, this.children = const []});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Text(
      message,
      style: TextStyle(color: scheme.onErrorContainer),
    );
    return Card(
      color: scheme.errorContainer,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: children.isEmpty
            ? text
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [text, ...children],
              ),
      ),
    );
  }
}
