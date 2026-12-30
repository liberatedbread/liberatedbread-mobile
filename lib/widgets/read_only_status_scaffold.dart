// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:flutter/material.dart';

import '../models/network_device.dart';
import '../services/spec_codec.dart';
import 'ad_banner_bar.dart';
import 'read_only_commands_card.dart';
import 'saved_record_actions.dart';

/// The spec's read-only surface, or null when it has none or could not be
/// read.
///
/// A failure is swallowed on purpose: the list of refused commands is a
/// courtesy, and the readings do not depend on it. Nothing the app can send
/// changes if it is missing.
Future<ReadOnlySurfaceDto?> loadReadOnlySurface(
  SpecCodec codec,
  String specYaml,
) async {
  try {
    return await codec.readOnlySurface(specYaml: specYaml);
  } on Object catch (_) {
    return null;
  }
}

/// The page every LAN read-only status screen is: the device's name, the
/// "this app only reads" notice first, the screen's own [children], and the
/// commands the spec knows but this app refuses to send last.
///
/// Presentation only. Each screen still loads its own [surface] — it needs
/// the surface's default port before it can open a connection, and when that
/// happens is the screen's business — and still words and places its own
/// errors, which differ.
class ReadOnlyStatusScaffold extends StatelessWidget {
  final NetworkDevice device;

  /// What the device-targeted ad banner is chosen by; see
  /// [DeviceAdBannerBar].
  final String? category;
  final String? specKey;

  /// Null until loaded, and for good when it could not be: the notice then
  /// shows without an advisory and the refused-commands card is left out.
  final ReadOnlySurfaceDto? surface;
  final List<Widget>? actions;
  final ScrollViewKeyboardDismissBehavior? keyboardDismissBehavior;
  final List<Widget> children;

  const ReadOnlyStatusScaffold({
    super.key,
    required this.device,
    this.category,
    this.specKey,
    required this.surface,
    this.actions,
    this.keyboardDismissBehavior,
    required this.children,
  });

  @override
  Widget build(BuildContext context) {
    final surface = this.surface;
    return Scaffold(
      bottomNavigationBar: DeviceAdBannerBar(
        category: category,
        specKey: specKey,
      ),
      appBar: AppBar(
        title: SavedTitle(savedNetwork(device), fallback: device.displayName),
        actions: [...?actions, DeviceMenuButton(savedNetwork(device))],
      ),
      body: SafeArea(
        child: ListView(
          keyboardDismissBehavior: keyboardDismissBehavior,
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 40),
          children: [
            ReadOnlyNotice(advisory: surface?.safetyAdvisory),
            const SizedBox(height: 12),
            ...children,
            if (surface != null)
              ReadOnlyCommandsCard(commands: surface.commands),
          ],
        ),
      ),
    );
  }
}
