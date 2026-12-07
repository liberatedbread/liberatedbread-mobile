// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';

import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/device_pictogram.dart';
import '../core/setup_content.dart';
import '../providers/adopt_provider.dart' show wifiNetworkScannerProvider;
import '../providers/ha_provider.dart' show urlOpenerProvider;
import '../providers/wifi_setup_guide_provider.dart';
import '../services/spec_codec.dart';
import '../widgets/numbered_step.dart';
import 'setup_instructions_screen.dart';

/// Walks someone through putting one device on their Wi-Fi by a route the
/// app does not perform itself (see [wifiSetupGuideProvider] for why).
///
/// What the page adds to the spec's steps is everything the spec states as
/// data rather than prose, placed where it is needed: the setup network's
/// name and its passphrase beside "join it", a button for the device's own
/// setup page while the phone is on that network, and — when the spec says
/// so — the sentence that the home network's password crosses unencrypted.
/// The app sends nothing to the device on this page and never asks for the
/// Wi-Fi password: the person types it into the device's own page, or the
/// maker's app.
class WifiSetupGuideScreen extends ConsumerWidget {
  final WifiSetupGuideEntry entry;

  const WifiSetupGuideScreen({super.key, required this.entry});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final routes = entry.routes;

    return Scaffold(
      backgroundColor: scheme.surface,
      appBar: AppBar(title: const Text('Set up on Wi-Fi')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 24, 20, 40),
          children: [
            Center(
              child: Icon(
                DevicePictogram.forDevice(
                  pictogram: entry.pictogram,
                  category: entry.category,
                ),
                size: 56,
                color: scheme.secondary,
              ),
            ),
            const SizedBox(height: 16),
            Semantics(
              header: true,
              child: Text(
                entry.deviceName,
                textAlign: TextAlign.center,
                style: text.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.4,
                ),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              'This app guides you through it. It does not send your Wi-Fi '
              'password to this device itself — you enter it on the '
              'device’s own page or in its maker’s app.',
              textAlign: TextAlign.center,
              style: text.bodyMedium?.copyWith(
                color: scheme.onSurfaceVariant,
                height: 1.5,
              ),
            ),
            const SizedBox(height: 20),
            for (final (i, route) in routes.indexed) ...[
              _RouteCard(
                key: ValueKey('wifi-setup-route-$i'),
                route: route,
                // "Way 1 of 2" only when there is a choice to make.
                position: routes.length > 1 ? (i + 1, routes.length) : null,
              ),
              const SizedBox(height: 12),
            ],
            const SizedBox(height: 4),
            Card(
              margin: EdgeInsets.zero,
              color: scheme.surfaceContainerHighest,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'When it has joined your Wi-Fi',
                      style: text.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Put your phone back on your own Wi-Fi, then scan on '
                      'the Wi-Fi tab. The device shows up there once it is '
                      'on the same network.',
                      style: text.bodyMedium?.copyWith(height: 1.4),
                    ),
                    const SizedBox(height: 12),
                    FilledButton.icon(
                      onPressed: () => Navigator.of(
                        context,
                      ).popUntil((route) => route.isFirst),
                      icon: const Icon(Icons.wifi_find),
                      label: const Text('Back to the Wi-Fi tab'),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            Center(
              child: TextButton.icon(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => SetupInstructionsScreen(
                      deviceName: entry.deviceName,
                      instructions: entry.instructions,
                      afterFailedConnect: false,
                    ),
                  ),
                ),
                icon: const Icon(Icons.menu_book_outlined),
                label: const Text('Everything the catalogue says'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RouteCard extends ConsumerWidget {
  final WifiSetupRoute route;
  final (int, int)? position;

  const _RouteCard({super.key, required this.route, required this.position});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final name = (route.name ?? '').trim();
    final description = (route.description ?? '').trim();
    final profile = route.profile;
    final page = route.setupPage;
    final muted = text.bodySmall?.copyWith(color: scheme.onSurfaceVariant);

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (position case (final n, final of)?) ...[
              Text('Way $n of $of', style: muted),
              const SizedBox(height: 2),
            ],
            Semantics(
              header: true,
              child: Text(
                name.isEmpty ? wifiSetupTypeLabel(route.methodType) : name,
                style: text.titleMedium?.copyWith(fontWeight: FontWeight.w600),
              ),
            ),
            if (name.isNotEmpty) ...[
              const SizedBox(height: 2),
              Text(wifiSetupTypeLabel(route.methodType), style: muted),
            ],
            if (description.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(description, style: text.bodyMedium?.copyWith(height: 1.4)),
            ],
            if (profile != null) ...[
              const SizedBox(height: 12),
              _NetworkFacts(profile: profile),
            ],
            if (route.handoverIsUnencrypted) ...[
              const SizedBox(height: 12),
              _Warning(
                key: const ValueKey('wifi-setup-unencrypted'),
                title: 'Your Wi-Fi password is sent to this device unencrypted',
                detail:
                    (profile?.credentialEncryptionNotes ?? '').trim().isEmpty
                    ? 'It crosses the device’s own setup network in the '
                          'clear. Anyone in radio range who has joined that '
                          'network could read it.'
                    : profile!.credentialEncryptionNotes!.trim(),
              ),
            ],
            if (route.steps.isNotEmpty) ...[
              const SizedBox(height: 16),
              for (final (i, step) in route.steps.indexed)
                NumberedStep(number: i + 1, text: _stepText(step)),
            ],
            if (profile != null || page != null) ...[
              const SizedBox(height: 4),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (profile != null) _WifiSettingsButton(profile: profile),
                  if (page != null)
                    OutlinedButton.icon(
                      key: const ValueKey('wifi-setup-open-page'),
                      onPressed: () => unawaited(_openPage(context, ref, page)),
                      icon: const Icon(Icons.open_in_browser),
                      label: const Text('Open its setup page'),
                    ),
                ],
              ),
              if (page != null) ...[
                const SizedBox(height: 6),
                Text(
                  '$page — opens only while your phone is on the device’s '
                  'setup network.',
                  style: muted,
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }

  /// The step as one paragraph: what to do, then what shows it worked.
  static String _stepText(SetupStepDto step) {
    final action = step.action.trim();
    final expect = (step.expect ?? '').trim();
    if (!hasSetupText(expect)) return action;
    final stop = RegExp(r'[.!?]$').hasMatch(action) ? '' : '.';
    return '$action$stop You should see: $expect';
  }

  static Future<void> _openPage(
    BuildContext context,
    WidgetRef ref,
    Uri page,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    var opened = false;
    try {
      opened = await ref.read(urlOpenerProvider)(page);
    } on Object {
      opened = false;
    }
    if (opened) return;
    messenger.showSnackBar(
      SnackBar(
        content: Text('Could not open a browser. Go to $page yourself.'),
      ),
    );
  }
}

/// The setup network, as the spec states it: what it is called, what its own
/// passphrase is, and where the device answers on it.
class _NetworkFacts extends StatelessWidget {
  final SoftApProfileDto profile;

  const _NetworkFacts({required this.profile});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final examples = profile.ssidExamples
        .where((e) => e.trim().isNotEmpty)
        .take(3)
        .join(', ');
    final passphrase = (profile.passphraseSource ?? '').trim();
    final gateway = (profile.gatewayIp ?? '').trim();

    final rows = <(String, String)>[
      (
        'Network name',
        examples.isEmpty
            ? 'Starts with “${profile.ssidPrefix}”'
            : 'Starts with “${profile.ssidPrefix}” (for example $examples)',
      ),
      if (passphrase.isNotEmpty)
        ('Its password', passphrase)
      else if (profile.openNetwork == true)
        ('Its password', 'None — it is an open network')
      else if (profile.openNetwork == false)
        (
          'Its password',
          'It has one, but the catalogue does not say where to find it. '
              'Check the device’s label or manual.',
        ),
      if (gateway.isNotEmpty) ('Device address', gateway),
    ];

    return Container(
      key: const ValueKey('wifi-setup-network-facts'),
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final (i, (label, value)) in rows.indexed) ...[
            if (i > 0) const SizedBox(height: 8),
            // Stacked, not side by side: a fixed label column breaks words
            // at an accessibility text size.
            MergeSemantics(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: text.labelMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  SelectableText(value, style: text.bodyMedium),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// "Join that network", as far as the platform lets an app help: Android can
/// open the Wi-Fi list; iOS has no public route to it, so there the words
/// say where to go rather than a button that lands somewhere else.
class _WifiSettingsButton extends ConsumerWidget {
  final SoftApProfileDto profile;

  const _WifiSettingsButton({required this.profile});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (defaultTargetPlatform != TargetPlatform.android) {
      final scheme = Theme.of(context).colorScheme;
      return Text(
        'To join it: open the Settings app, tap Wi-Fi and pick the network '
        'starting with “${profile.ssidPrefix}”. Then come back here.',
        style: Theme.of(
          context,
        ).textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
      );
    }
    return OutlinedButton.icon(
      key: const ValueKey('wifi-setup-open-wifi-settings'),
      onPressed: () => unawaited(
        ref
            .read(wifiNetworkScannerProvider)
            .openWifiSettings()
            .catchError((Object _) => false),
      ),
      icon: const Icon(Icons.wifi),
      label: const Text('Open Wi-Fi settings'),
    );
  }
}

class _Warning extends StatelessWidget {
  final String title;
  final String detail;

  const _Warning({super.key, required this.title, required this.detail});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: scheme.tertiaryContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ExcludeSemantics(
            child: Icon(
              Icons.lock_open,
              color: scheme.onTertiaryContainer,
              size: 20,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: text.titleSmall?.copyWith(
                    color: scheme.onTertiaryContainer,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  detail,
                  style: text.bodySmall?.copyWith(
                    color: scheme.onTertiaryContainer,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
