// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// The app's own settings, tools and reference screens, as one labelled menu
// that every top-level tab puts in its app bar.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/uv_printer_provider.dart';
import '../screens/about_screen.dart';
import '../screens/diagnostics_screen.dart';
import '../screens/eufy_account_screen.dart';
import '../screens/ha_settings_screen.dart';
import '../screens/irobot_account_screen.dart';
import '../screens/secrets_export_screen.dart';
import '../screens/spec_pack_settings_screen.dart';
import '../screens/temperature_unit_screen.dart';
import '../screens/uv_studio_screen.dart';

/// Where the app-wide screens live.
enum AppSettingsDestination {
  uvStudio(Icons.layers_outlined, 'UV print studio'),
  homeAssistant(Icons.home_outlined, 'Home Assistant'),
  specPacks(Icons.extension_outlined, 'Device Spec Packs'),
  temperatureUnits(Icons.thermostat_outlined, 'Temperature units'),
  iRobotSignIn(Icons.cleaning_services_outlined, 'iRobot sign-in'),
  eufyMakeSignIn(Icons.print_outlined, 'eufyMake sign-in'),
  exportSecrets(Icons.vpn_key_outlined, 'Export tokens & passwords'),
  diagnostics(Icons.bug_report_outlined, 'Diagnostics'),
  about(Icons.info_outline, 'About');

  final IconData icon;

  /// The menu entry, which is also the title of the screen it opens.
  final String label;

  const AppSettingsDestination(this.icon, this.label);

  /// The screen this opens.
  Widget screen() => switch (this) {
    uvStudio => const UvStudioScreen(),
    homeAssistant => const HaSettingsScreen(),
    specPacks => const SpecPackSettingsScreen(),
    temperatureUnits => const TemperatureUnitScreen(),
    iRobotSignIn => const IRobotAccountScreen(),
    eufyMakeSignIn => const EufyAccountScreen(),
    exportSecrets => const SecretsExportScreen(),
    diagnostics => const DiagnosticsScreen(),
    // Privacy policy, disclaimer, licences: the Terms gate shows them once
    // and never again, and App Review wants the privacy policy reachable
    // from inside the app.
    about => const AboutScreen(),
  };
}

/// The overflow menu for the screens that belong to the app rather than to
/// any one tab: the UV print studio (while there is a printer for it, see
/// [uvPrintersProvider]), Home Assistant, device definition packs,
/// the unit temperatures are shown in,
/// the iRobot and eufyMake account sign-ins, the tokens-and-passwords export,
/// diagnostics, About.
///
/// These used to hang off the Nearby tab alone — and Home Assistant as a bare
/// house icon, which reads as "Home" — so someone who only ever used the
/// Wi-Fi tab had no way to find them. Every tab's app bar carries this now,
/// and every entry says what it is in words.
///
/// The sign-ins and Home Assistant are also on the Wi-Fi setup screen
/// (`AdoptDeviceScreen`), where someone setting up a device looks first.
class AppSettingsMenuButton extends ConsumerWidget {
  const AppSettingsMenuButton({super.key});

  /// The button's tooltip and VoiceOver name.
  static const String tooltip = 'More';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final printsUv = ref.watch(uvPrintersProvider).isNotEmpty;
    return PopupMenuButton<AppSettingsDestination>(
      tooltip: tooltip,
      onSelected: (item) => Navigator.push(
        context,
        MaterialPageRoute<void>(builder: (_) => item.screen()),
      ),
      itemBuilder: (_) => [
        for (final item in AppSettingsDestination.values)
          if (item != AppSettingsDestination.uvStudio || printsUv)
            PopupMenuItem(
              value: item,
              child: ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(item.icon),
                title: Text(item.label),
              ),
            ),
      ],
    );
  }
}
