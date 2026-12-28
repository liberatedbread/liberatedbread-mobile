// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// Asking before something that cannot be taken back.

import 'package:flutter/material.dart';

import '../core/value_format.dart';
import '../services/spec_codec.dart';

/// Ask before an action that changes something for good, and answer true
/// only for its confirm button — never for Cancel, a back gesture or a tap
/// outside the dialog.
///
/// [warning] colours a warning sign above the title. [dangerous] colours the
/// confirm button as the one to think about.
Future<bool> confirmAction(
  BuildContext context, {
  required String title,
  required String message,
  required String confirmLabel,
  String cancelLabel = 'Cancel',
  Color? warning,
  bool dangerous = false,
}) async {
  final scheme = Theme.of(context).colorScheme;
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      // Without it, a question longer than the screen just loses its end.
      scrollable: true,
      icon: warning == null
          ? null
          : Icon(Icons.warning_amber_rounded, color: warning),
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(cancelLabel),
        ),
        FilledButton(
          style: dangerous
              ? FilledButton.styleFrom(
                  backgroundColor: scheme.error,
                  foregroundColor: scheme.onError,
                )
              : null,
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(confirmLabel),
        ),
      ],
    ),
  );
  return confirmed ?? false;
}

/// Ask before a command that starts something, in the words that came with it
/// ([askFirst], null for one that starts nothing). [label] names what is sent.
///
/// [params] are the values going with it. All of them zero is a stop, and a
/// stop never waits for an answer.
Future<bool> confirmStart(
  BuildContext context, {
  required String? askFirst,
  required String label,
  Iterable<double> params = const [],
}) async {
  if (askFirst == null) return true;
  if (params.isNotEmpty && params.every((v) => v == 0)) return true;
  return confirmAction(
    context,
    title: '$label?',
    message: askFirst,
    confirmLabel: 'Start',
  );
}

/// Show the spec's own warning about an `advanced` [command] before it is
/// sent, or a general one where the spec gives no reason.
Future<bool> confirmAdvancedCommand(
  BuildContext context,
  CommandDto command, {
  String confirmLabel = 'Send',
}) {
  final reason = command.advancedReason?.trim() ?? '';
  return confirmAction(
    context,
    title: humanizeName(command.name),
    message: reason.isNotEmpty
        ? reason
        : 'This command can change how the device behaves in ways that '
              'outlast this app. Send it only if you know what it does.',
    confirmLabel: confirmLabel,
    warning: Theme.of(context).colorScheme.error,
  );
}

/// Ask before anything that opens a lock, answering true only for Unlock.
///
/// One helper for every card that can actuate a lock — the bolt switch and a
/// lock's momentary buttons — so the wording and the Cancel default cannot
/// drift. A lock whose spec modelled unlocking as a `button` used to fire on
/// one tap under a generic 'Press', while the switch beside it asked first.
Future<bool> confirmUnlock(BuildContext context, String entityName) =>
    confirmAction(
      context,
      title: 'Unlock $entityName?',
      message: 'This opens the lock for anyone at the door.',
      confirmLabel: 'Unlock',
    );

/// Ask before a lock's momentary action that is not known to open it — a
/// button press or a role nobody draws — answering true only for the
/// action's own label.
///
/// Every such action on a lock still asks (see `BleEntityActionCard.isLock`:
/// what a button does is not guessed from its name). But [confirmUnlock]'s
/// 'Unlock X? This opens the lock…' told the user a 'Lock' or 'Beep' button
/// would open the door, and titled BioKey's own 'Unlock' button 'Unlock
/// Unlock?'. This names what will be sent and keeps the warning conditional.
Future<bool> confirmLockAction(BuildContext context, String actionLabel) =>
    confirmAction(
      context,
      title: 'Send "$actionLabel" to this lock?',
      message:
          'The spec does not say whether this opens the lock. If it does, '
          'it opens it for anyone at the door.',
      confirmLabel: actionLabel,
    );
