// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/error_text.dart';
import '../providers/eufy_provider.dart';
import '../providers/network_control_provider.dart' show tlsTrustProvider;
import '../services/eufy_cloud_service.dart';
import '../services/uv/e1_link.dart';
import '../widgets/cloud_sign_in_form.dart';
import '../widgets/confirm_dialog.dart';
import '../widgets/copyable_field.dart';
import '../widgets/error_card.dart';
import '../widgets/snack.dart';

/// Sign in to eufyMake and keep every printer's local keys.
///
/// The same shape as the iRobot sign-in next door — it even shares the form —
/// because the problem is the same: the keys that let the app drive an E1 (its
/// MQTT payload key and its P2P login key) are only handed out by the cloud, to
/// a signed-in account. After this, they are on the device, the password is not
/// needed again, and an E1 is one of the UV printers.
class EufyAccountScreen extends ConsumerStatefulWidget {
  const EufyAccountScreen({super.key});

  @override
  ConsumerState<EufyAccountScreen> createState() => _EufyAccountScreenState();
}

class _EufyAccountScreenState extends ConsumerState<EufyAccountScreen> {
  bool _busy = false;
  String? _error;

  /// Set while eufyMake waits for the code it emailed.
  EufyCodeNeeded? _codeNeeded;

  /// The printers just saved, or null before a sign-in has worked.
  EufyAccount? _saved;

  Future<bool> _signIn(CloudSignIn signIn) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    var accepted = false;
    // Captured before the first await: the screen may be gone by the time
    // the sign-in answers, and the saved keys must still be announced to the
    // providers holding the old account.
    final container = ProviderScope.containerOf(context, listen: false);
    final store = ref.read(eufyCredentialStoreProvider);
    final trust = ref.read(tlsTrustProvider);
    try {
      final account = await ref
          .read(eufyCloudServiceProvider)
          .fetchAccount(
            email: signIn.email,
            password: signIn.password,
            region: signIn.region,
            emailedCode: signIn.emailedCode,
            // No code, no token: that starts over, and a new code is sent.
            codeToken: signIn.emailedCode == null ? null : _codeNeeded?.token,
          );
      accepted = true;
      _codeNeeded = null;
      await store.save(account);
      // A new sign-in is how a new certificate is accepted.
      await trust.forget(E1CloudLink.pinOf(account));
      container.invalidate(eufyAccountProvider);
      if (mounted) setState(() => _saved = account);
    } catch (e) {
      if (mounted) {
        // Any other failure leaves the field as it is: a code that was asked
        // for is still good after, say, a dropped connection.
        if (e is EufyCodeNeeded) _codeNeeded = e;
        setState(
          () => _error = friendlyErrorText(
            e,
            context: 'eufymake account',
            fallback: accepted
                ? 'eufyMake sent your printers, but their keys could not be '
                      'saved on this device.'
                : 'Could not read your printers from eufyMake.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    return accepted;
  }

  Future<void> _signOut(EufyAccount account) async {
    final confirmed = await confirmAction(
      context,
      title: 'Sign out of eufyMake?',
      message:
          "This phone forgets the account and its printers' keys. Nothing "
          'changes at eufyMake; sign in again to use the printers here.',
      confirmLabel: 'Sign out',
    );
    if (!confirmed || !mounted) return;
    // Captured before the awaits so the keys are still removed and the
    // providers still told when the screen is popped mid-sign-out.
    final container = ProviderScope.containerOf(context, listen: false);
    final trust = ref.read(tlsTrustProvider);
    final store = ref.read(eufyCredentialStoreProvider);
    setState(() => _busy = true);
    try {
      await trust.forget(E1CloudLink.pinOf(account));
      await store.forgetAll();
      if (mounted) showSnack(context, 'Signed out of eufyMake');
    } on Object catch (e) {
      if (mounted) {
        showSnack(
          context,
          friendlyErrorText(
            e,
            context: 'eufymake sign-out',
            fallback: 'Could not remove the sign-in from this phone.',
          ),
        );
      }
    } finally {
      // After a failure too: some of it may have gone.
      container.invalidate(eufyAccountProvider);
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    // Watched for its lifetime: the provider is autoDispose, and this keeps the
    // sign-in's http client open exactly as long as this screen is.
    ref.watch(eufyCloudServiceProvider);
    final saved = _saved;
    final stored = ref.watch(eufyAccountProvider).valueOrNull;
    final error = _error;
    return Scaffold(
      appBar: AppBar(title: const Text('eufyMake sign-in')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (error != null) ...[
              ErrorCard(message: error),
              const SizedBox(height: 16),
            ],
            if (saved == null && stored != null) ...[
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        stored.email.isEmpty ? 'Signed in' : stored.email,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        stored.devices.isEmpty
                            ? 'No printers saved'
                            : [
                                for (final printer in stored.devices)
                                  printer.name ?? 'Unnamed printer',
                              ].join(', '),
                      ),
                      const SizedBox(height: 12),
                      OutlinedButton(
                        onPressed: _busy
                            ? null
                            : () => unawaited(_signOut(stored)),
                        child: const Text('Sign out and remove keys'),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                'Sign in again',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
            ],
            if (saved == null)
              CloudSignInForm(
                // Without a key, an error appearing above it empties it.
                key: const ValueKey('eufy-sign-in'),
                busy: _busy,
                asksForCode: _codeNeeded != null,
                onSubmit: _signIn,
                intro:
                    'Sign in with the account you use in the eufyMake or '
                    'AnkerMake app. This reads each printer\'s keys and saves '
                    'them on this device. A eufyMake E1 is then in the UV '
                    'print studio. On your own network the app talks to it '
                    'directly, and anywhere else through eufyMake\'s cloud. '
                    'Your account password is used to sign in and is never '
                    'saved.',
                emailLabel: 'eufyMake account email',
                emailEmptyError: 'Enter your eufyMake account email',
                passwordLabel: 'eufyMake account password',
                passwordHelper: 'Not stored. Sent only to eufyMake.',
                passwordEmptyError: 'Enter your eufyMake account password',
                regionTitle: 'Account region',
                regionFieldLabel: 'Region code',
                regionHelper:
                    'Two letters. This picks which eufyMake server to use; '
                    'only worth changing if your account was opened in '
                    'another country and no printers turn up.',
                submitLabel: 'Sign in and get my printers',
              )
            else
              ..._results(context, saved),
          ],
        ),
      ),
    );
  }

  List<Widget> _results(BuildContext context, EufyAccount account) {
    final theme = Theme.of(context);
    final printers = account.devices;
    return [
      Row(
        children: [
          Icon(Icons.check_circle, color: theme.colorScheme.primary),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              printers.length == 1
                  ? 'Saved 1 printer to this device'
                  : 'Saved ${printers.length} printers to this device',
              style: theme.textTheme.titleMedium,
            ),
          ),
        ],
      ),
      const SizedBox(height: 8),
      const Text(
        'An E1 is controlled with these keys and not your password: directly '
        'when it is on the same network as this device, and through '
        'eufyMake\'s cloud when it is not. You can export them from Settings '
        'to move to another client.',
      ),
      const SizedBox(height: 16),
      for (final printer in printers)
        Card(
          color: theme.colorScheme.surfaceContainerHighest,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  printer.name ?? 'Unnamed printer',
                  style: theme.textTheme.titleSmall,
                ),
                const SizedBox(height: 12),
                CopyableField(
                  label: 'Station serial',
                  value: printer.stationSn,
                ),
                if (printer.secretKey case final key?)
                  CopyableField(label: 'MQTT key', value: key),
                if (printer.dskKey case final dsk?)
                  CopyableField(label: 'P2P login key', value: dsk),
                if (printer.p2pDid case final did?)
                  CopyableField(label: 'P2P id', value: did),
                if (printer.model case final model?)
                  CopyableField(label: 'Model', value: model),
                if (printer.dskKey == null || printer.p2pDid == null) ...[
                  const SizedBox(height: 8),
                  const Text(
                    'eufyMake did not send all it takes to reach this printer '
                    'over your own network. Sign in again another day to get '
                    'the rest. What was saved before is kept.',
                  ),
                ],
              ],
            ),
          ),
        ),
      const SizedBox(height: 16),
      FilledButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Done'),
      ),
    ];
  }
}
