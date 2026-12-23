// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/local_network.dart';
import '../providers/app_settings_provider.dart';

/// What went wrong on a LAN device's screen, with the way to Settings when the
/// cause can be iOS's Local Network switch, and then whatever else the screen
/// offers for it.
class DeviceFailure extends ConsumerWidget {
  final String message;
  final List<Widget> actions;

  const DeviceFailure(this.message, {super.key, this.actions = const []});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          message,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.error,
          ),
        ),
        const SizedBox(height: 16),
        // iOS answers a denied Local Network permission with "no route to
        // host"; the services say what that can mean, and this is the way to
        // the switch.
        if (isLocalNetworkDeniedText(message))
          TextButton.icon(
            onPressed: () => unawaited(ref.read(appSettingsOpenerProvider)()),
            icon: const Icon(Icons.settings, size: 18),
            label: const Text('Open Settings'),
          ),
        ...actions,
      ],
    );
  }
}

/// A scrolling list of [controls], with a [notice] of how using one went held
/// below it.
///
/// As the list's first line a failure was a screen away from a button pressed
/// further down, and the press looked like one that did nothing. Below the
/// list it is in sight wherever the list is scrolled to. Not above it: there
/// it would move every button as it came and went, and put a neighbour under
/// the finger about to press again.
class ControlsWithNotice extends StatelessWidget {
  final Widget controls;
  final Widget? notice;

  const ControlsWithNotice({
    super.key,
    required this.controls,
    required this.notice,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(child: controls),
        if (notice case final notice?)
          Material(
            color: scheme.surfaceContainerHigh,
            child: ConstrainedBox(
              // Large text on a small phone must not crowd the controls out.
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(context).height / 3,
              ),
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
                child: notice,
              ),
            ),
          ),
      ],
    );
  }
}
