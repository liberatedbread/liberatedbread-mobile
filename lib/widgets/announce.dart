// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// Saying a change aloud to a screen reader.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';

/// Tell a screen reader about a change it would otherwise not mention: a
/// status line that swaps silently while focus is still on the control that
/// was just used, so a refused command sounded exactly like one that worked.
///
/// Polite by default; [assertive] interrupts what is being read, for a
/// failure or a lost link. Does nothing for a [context] that is no longer in
/// the tree or has no view to announce into.
void announce(BuildContext context, String message, {bool assertive = false}) {
  if (!context.mounted) return;
  final view = View.maybeOf(context);
  if (view == null) return;
  unawaited(
    SemanticsService.sendAnnouncement(
      view,
      message,
      Directionality.of(context),
      assertiveness: assertive ? Assertiveness.assertive : Assertiveness.polite,
    ),
  );
}

/// Show a failed command's [text] in a snack bar and say it aloud.
///
/// Said aloud as well: the card's status line swaps silently and a snack bar
/// is a live region only on Android, so with VoiceOver a refused command
/// sounded exactly like one that worked.
void sayFailure(BuildContext context, String text) {
  ScaffoldMessenger.maybeOf(
    context,
  )?.showSnackBar(SnackBar(content: Text(text)));
  announce(context, text, assertive: true);
}
