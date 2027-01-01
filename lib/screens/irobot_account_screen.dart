// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/error_text.dart';
import '../providers/roomba_provider.dart';
import '../services/roomba_credential_store.dart';
import '../widgets/copyable_field.dart';
import '../widgets/error_card.dart';
import '../widgets/irobot_sign_in_form.dart';
import '../widgets/local_access_notice.dart';

/// Sign in to iRobot and keep every robot's local password.
///
/// The same sign-in the adoption wizard offers, without needing a robot on
/// screen first. That matters because a docked, idle Roomba turns its Wi-Fi
/// off and does not answer a scan, so "find the robot, then sign in" had the
/// order backwards for the common case. Once the passwords are here, a robot
/// found later opens straight to its controls.
class IRobotAccountScreen extends ConsumerStatefulWidget {
  const IRobotAccountScreen({super.key});

  @override
  ConsumerState<IRobotAccountScreen> createState() =>
      _IRobotAccountScreenState();
}

class _IRobotAccountScreenState extends ConsumerState<IRobotAccountScreen> {
  bool _busy = false;
  String? _error;

  /// The robots just saved, or null before a sign-in has worked.
  List<RoombaCredentials>? _saved;

  Future<bool> _signIn(IRobotSignIn signIn) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    var accepted = false;
    try {
      final store = ref.read(roombaCredentialStoreProvider);
      final robots = await ref
          .read(iRobotCloudServiceProvider)
          .fetchCredentials(
            email: signIn.email,
            password: signIn.password,
            countryCode: signIn.country,
          );
      accepted = true;
      await store.saveAll(robots);
      if (mounted) setState(() => _saved = robots);
    } catch (e) {
      if (mounted) {
        setState(
          () => _error = friendlyErrorText(
            e,
            context: 'irobot account',
            fallback: accepted
                ? 'iRobot sent your robots, but their passwords could not be '
                      'saved on this device.'
                : 'Could not read your robots from iRobot.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    return accepted;
  }

  @override
  Widget build(BuildContext context) {
    // Watched for its lifetime: the provider is autoDispose, and this keeps
    // the sign-in's http client open exactly as long as this screen is.
    ref.watch(iRobotCloudServiceProvider);
    final saved = _saved;
    final error = _error;
    return Scaffold(
      appBar: AppBar(title: const Text('iRobot sign-in')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (error != null) ...[
              ErrorCard(message: error),
              const SizedBox(height: 16),
            ],
            if (saved == null)
              IRobotSignInForm(
                // Without a key, an error appearing above it empties it.
                key: const ValueKey('irobot-sign-in'),
                busy: _busy,
                onSubmit: _signIn,
              )
            else
              ..._results(context, saved),
          ],
        ),
      ),
    );
  }

  List<Widget> _results(BuildContext context, List<RoombaCredentials> robots) {
    final theme = Theme.of(context);
    // The account gives a password for every robot, and some models have
    // nothing at home that would take it.
    final unreachable = {
      for (final robot in robots)
        robot.blid: ref.watch(unreachableRoombaProvider(robot.sku)).valueOrNull,
    };
    return [
      Row(
        children: [
          Icon(Icons.check_circle, color: theme.colorScheme.primary),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              robots.length == 1
                  ? 'Saved 1 robot to this device'
                  : 'Saved ${robots.length} robots to this device',
              style: theme.textTheme.titleMedium,
            ),
          ),
        ],
      ),
      if (unreachable.containsValue(null)) ...[
        const SizedBox(height: 8),
        const Text(
          'Next, scan on the Wi-Fi tab and tap a robot: it opens without '
          'asking for anything. A docked robot sleeps and will not show up, '
          'so press any button on it to wake it.',
        ),
      ],
      const SizedBox(height: 16),
      for (final robot in robots)
        Card(
          color: theme.colorScheme.surfaceContainerHighest,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  robot.name ?? 'Unnamed robot',
                  style: theme.textTheme.titleSmall,
                ),
                const SizedBox(height: 12),
                CopyableField(label: 'BLID', value: robot.blid),
                CopyableField(label: 'Password', value: robot.password),
                if (robot.sku case final sku?)
                  CopyableField(label: 'Model', value: sku),
                if (unreachable[robot.blid] case final model?)
                  LocalAccessNotice.unreachableModel(
                    model,
                    padding: const EdgeInsets.only(top: 12),
                  ),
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
