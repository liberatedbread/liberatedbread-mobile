// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/radio_profile.dart';
import '../providers/ble_pairing_guide_provider.dart';
import '../widgets/catalogue_search.dart';
import '../widgets/device_list_tile.dart';
import '../widgets/numbered_step.dart';
import 'adopt_device_screen.dart' show adoptDrivesBleProvisioning;
import 'radio_screen.dart';
import 'setup_instructions_screen.dart';

/// The handheld radios [query] names. They are not in the BLE catalogue
/// (each family has its own codec, set up from the Radio tab), so a search
/// for "baofeng" used to say the app might not know the device, about a
/// radio it programs over Bluetooth. Not for one or two letters, which are in
/// some radio's name whatever is being typed.
List<RadioProfile> radiosMatchingSearch(String query) => [
  if (query.trim().length >= 3)
    for (final radio in radioProfiles)
      if (catalogueSearchMatches(
        query,
        deviceName: radio.displayName,
        manufacturer: 'radio handheld walkie-talkie ham',
      ))
        radio,
];

/// How to get a new Bluetooth device ready to connect, per device, from the
/// catalogue's own `device.setup` prose — the Nearby tab's counterpart of the
/// Wi-Fi tab's adopt picker.
///
/// A guide rather than a flow: a BLE device takes no credentials, so there is
/// nothing for the app to send. What the person needs is how to wake THIS
/// device into pairing mode (hold which button, for how long, what the light
/// does), and then the scan they came from. The general steps sit at the top;
/// each row opens that device's own instructions.
class BlePairingGuideScreen extends ConsumerStatefulWidget {
  const BlePairingGuideScreen({super.key});

  @override
  ConsumerState<BlePairingGuideScreen> createState() =>
      _BlePairingGuideScreenState();
}

class _BlePairingGuideScreenState extends ConsumerState<BlePairingGuideScreen> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final guide = ref.watch(blePairingGuideProvider);

    return Scaffold(
      backgroundColor: scheme.surface,
      appBar: AppBar(title: const Text('Pair a Bluetooth device')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 24, 20, 40),
          children: [
            Center(
              child: Icon(
                Icons.bluetooth_searching,
                size: 56,
                color: scheme.secondary,
              ),
            ),
            const SizedBox(height: 24),
            Text(
              'Pairing a new device',
              textAlign: TextAlign.center,
              style: text.headlineSmall?.copyWith(
                fontWeight: FontWeight.w700,
                letterSpacing: -0.4,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              'Bluetooth devices connect from inside this app — there is no '
              'Wi-Fi to set up. Three steps:',
              textAlign: TextAlign.center,
              style: text.bodyMedium?.copyWith(
                color: scheme.onSurfaceVariant,
                height: 1.5,
              ),
            ),
            const SizedBox(height: 20),
            const NumberedStep(
              number: 1,
              text:
                  'Put the device in pairing mode. Find it below for how — '
                  'many need nothing more than switching on.',
            ),
            const NumberedStep(
              number: 2,
              text:
                  'Close the maker’s app if it is open. Many of these '
                  'devices take one connection at a time.',
            ),
            const NumberedStep(
              number: 3,
              text:
                  'Go back to Nearby and scan. Tap the device when it '
                  'appears. If your phone asks to pair or for a PIN, accept '
                  'it.',
            ),
            const SizedBox(height: 28),
            ...guide.when(
              loading: () => const [
                Center(
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: CircularProgressIndicator(),
                  ),
                ),
              ],
              error: (_, _) => const [
                CatalogueNote('Could not read the device catalogue.'),
              ],
              data: _list,
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _list(List<BlePairingGuideEntry> all) {
    if (all.isEmpty) {
      return const [
        CatalogueNote('No pairing instructions are in the catalogue yet.'),
      ];
    }
    final shown = [
      for (final entry in all)
        if (catalogueSearchMatches(
          _query,
          deviceName: entry.deviceName,
          manufacturer: entry.manufacturer,
        ))
          entry,
    ];
    final radios = radiosMatchingSearch(_query);
    return [
      CatalogueSearchField(
        onChanged: (value) => setState(() => _query = value),
      ),
      const SizedBox(height: 20),
      SectionHeader(label: 'Which device?', count: shown.length),
      const SizedBox(height: 12),
      if (radios.isNotEmpty) ...[
        _radioCard(context, radios),
        const SizedBox(height: 10),
      ] else if (shown.isEmpty)
        CatalogueNote(
          'Nothing matches "${_query.trim()}". The catalogue may not know '
          'this device yet — it can still be scanned for and connected to. '
          'Handheld radios are set up from the Radio tab.',
        ),
      for (final entry in shown) ...[
        _deviceCard(entry),
        const SizedBox(height: 10),
      ],
    ];
  }

  /// Radios are not paired like the rest: say so, name the ones the search
  /// found, and open the Radio screen.
  Widget _radioCard(BuildContext context, List<RadioProfile> radios) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.settings_input_antenna, color: scheme.secondary),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'Handheld radios',
                    style: text.titleMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'Set up from the Radio tab rather than paired here: '
              '${radios.map((r) => r.displayName).join('; ')}.',
              style: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 8),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: FilledButton.tonal(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(builder: (_) => const RadioScreen()),
                ),
                child: const Text('Open Radio'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _deviceCard(BlePairingGuideEntry entry) => CatalogueDeviceCard(
    deviceName: entry.deviceName,
    subtitle: _subtitle(entry),
    pictogram: entry.pictogram,
    category: entry.category,
    onTap: () => Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SetupInstructionsScreen(
          deviceName: entry.deviceName,
          instructions: entry.instructions,
          afterFailedConnect: false,
        ),
      ),
    ),
  );

  /// The maker, and — for a Wi-Fi device that takes its network details
  /// over Bluetooth — where that finishes, because scanning for it and
  /// tapping it (the steps above) does not. The app's own adopt flow when it
  /// can drive the conversation; otherwise the device's own steps say how.
  static String? _subtitle(BlePairingGuideEntry entry) {
    final maker = entry.manufacturer.trim();
    final hint = !entry.provisionsWifiOverBle
        ? null
        : adoptDrivesBleProvisioning(entry.protocolHandler)
        ? 'Joins your Wi-Fi: set it up from Wi-Fi › Set up a new Wi-Fi device'
        : 'Joins your Wi-Fi: its steps say how to send it your network';
    final lines = [if (maker.isNotEmpty) maker, ?hint];
    return lines.isEmpty ? null : lines.join('\n');
  }
}
