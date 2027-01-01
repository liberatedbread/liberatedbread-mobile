// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';

import 'package:flutter/material.dart';

import '../core/error_text.dart';
import '../services/spec_codec.dart';
import 'announce.dart';

/// The card a device shows when its spec names a value the app has to be
/// given before anything on the screen will work.
///
/// The generic form of the Rabbit Air panel's user-key prompt, which is where
/// the shape comes from: name the missing thing, say where a person finds it,
/// take it, store it. What makes this one generic is that every word of it
/// comes from the spec — the credential's name and the sentence describing it
/// are the spec author's, so a device added to the catalogue tomorrow gets a
/// working prompt with no UI written for it.
///
/// Only credentials the spec says must be ASKED for reach here. One a pairing
/// flow issues is that flow's to obtain — prompting for it teaches people to
/// paste secrets a button press was about to hand over — and one no command
/// consumes is a question no answer improves. `mustBeAskedFor` is that rule,
/// resolved in Rust beside the spec that states it.
class DeviceCredentialsCard extends StatelessWidget {
  /// What is still missing, in the spec's own order.
  final List<NetworkCredentialDto> missing;

  /// Store one value under its spec-declared name. Returning re-reads the
  /// screen's state, so the caller owns the reload.
  final Future<void> Function(String name, String value) onSave;

  /// What to say instead of that these are missing, when they are held and
  /// being replaced.
  final String? title;
  final String? message;

  const DeviceCredentialsCard({
    super.key,
    required this.missing,
    required this.onSave,
    this.title,
    this.message,
  });

  @override
  Widget build(BuildContext context) {
    if (missing.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.key_outlined, color: theme.colorScheme.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    title ??
                        (missing.length == 1
                            ? 'This device needs one more thing'
                            : 'This device needs ${missing.length} more '
                                  'things'),
                    style: theme.textTheme.titleMedium,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              // Said once, at the top: the per-credential rows below carry the
              // spec's own description, which is the part that differs.
              message ??
                  'Its controls stay unavailable until then — a command sent '
                      'without these has nowhere to go.',
              style: theme.textTheme.bodySmall,
            ),
            for (final credential in missing) ...[
              const SizedBox(height: 12),
              _CredentialRow(
                credential: credential,
                onSave: (value) => onSave(credential.name, value),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _CredentialRow extends StatelessWidget {
  final NetworkCredentialDto credential;
  final Future<void> Function(String value) onSave;

  const _CredentialRow({required this.credential, required this.onSave});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final description = credential.description;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(credential.name, style: theme.textTheme.titleSmall),
        if (description != null && description.isNotEmpty)
          Text(description.trim(), style: theme.textTheme.bodySmall),
        const SizedBox(height: 6),
        Align(
          alignment: Alignment.centerLeft,
          child: FilledButton.icon(
            onPressed: () => unawaited(
              promptForCredential(
                context,
                credential: credential,
                onSave: onSave,
              ),
            ),
            icon: const Icon(Icons.edit_outlined),
            label: Text('Enter ${credential.name}'),
          ),
        ),
      ],
    );
  }
}

/// Asks for [credential] and hands what was entered to [onSave], saying so if
/// that fails.
Future<void> promptForCredential(
  BuildContext context, {
  required NetworkCredentialDto credential,
  required Future<void> Function(String value) onSave,
}) async {
  // Captured BEFORE the awaits: the card can be gone by the time the save
  // fails, and the messenger outlives it.
  final messenger = ScaffoldMessenger.of(context);
  final entered = await showDialog<String>(
    context: context,
    builder: (_) => _CredentialDialog(credential: credential),
  );
  if (entered == null) return;
  try {
    await onSave(entered);
  } catch (e) {
    // A locked keystore — the platform keychain refusing while the device
    // is locked — used to escape this chain as an unhandled async error:
    // the card still said the value was missing and nothing told the
    // person why. The value they typed is not echoed back; it may be a
    // secret. Nor is the exception: a platform error is implementation
    // detail, and may carry a path or account identifier.
    final message = friendlyErrorText(
      e,
      context: 'store ${credential.name}',
      fallback: 'Could not store ${credential.name}. Try again.',
    );
    messenger.showSnackBar(SnackBar(content: Text(message)));
  }
}

/// The entry dialog, stateful so it OWNS its controller: the State outlives
/// the pop animation, so by the time the framework calls dispose the caret
/// frame a focused field schedules has already run — which is the sequencing
/// the old "deliberately not disposed" comment was hand-rolling, minus the
/// ChangeNotifier leaked per prompt.
class _CredentialDialog extends StatefulWidget {
  final NetworkCredentialDto credential;
  const _CredentialDialog({required this.credential});

  @override
  State<_CredentialDialog> createState() => _CredentialDialogState();
}

class _CredentialDialogState extends State<_CredentialDialog> {
  final _controller = TextEditingController();

  /// Hidden by default, for every credential. What lands here can be a
  /// password (Dyson's sticker Wi-Fi password) or a token, and it was typed
  /// in clear — on screen and in the app-switcher snapshot. The spec carries
  /// no secret flag and guessing from the name misses one, so all are
  /// hidden and 'Show' is one tap for a serial that needs checking.
  bool _obscured = true;
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final value = _controller.text.trim();
    if (value.isEmpty) {
      final message = 'Enter ${widget.credential.name}.';
      setState(() => _error = message);
      announce(context, message, assertive: true);
      return;
    }
    Navigator.of(context).pop(value);
  }

  @override
  Widget build(BuildContext context) {
    final credential = widget.credential;
    return AlertDialog(
      scrollable: true,
      title: Text(credential.name),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (credential.description?.isNotEmpty ?? false) ...[
            Text(credential.description!.trim()),
            const SizedBox(height: 12),
          ],
          TextField(
            controller: _controller,
            autofocus: true,
            autocorrect: false,
            // What lands here is a serial, a client id, a token: the
            // keyboard's suggestion model must not learn it and offer it
            // back in other apps' text fields.
            // Both stay off with the text shown too: un-obscuring must not
            // bring back autocorrect or the suggestion model.
            enableSuggestions: false,
            obscureText: _obscured,
            decoration: InputDecoration(
              isDense: true,
              border: const OutlineInputBorder(),
              errorText: _error,
              suffixIcon: IconButton(
                tooltip: _obscured ? 'Show' : 'Hide',
                icon: Icon(_obscured ? Icons.visibility : Icons.visibility_off),
                onPressed: () => setState(() => _obscured = !_obscured),
              ),
            ),
            onChanged: (_) {
              if (_error != null) setState(() => _error = null);
            },
            onSubmitted: (_) => _submit(),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          // An empty value is not a credential: stored, it would render a
          // path with a blank segment and reach the device as a request
          // for somebody else's resource.
          onPressed: _submit,
          child: const Text('Save'),
        ),
      ],
    );
  }
}
