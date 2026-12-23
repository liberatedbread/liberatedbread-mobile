// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/ble_discovered_service.dart';
import '../providers/device_spec_match_provider.dart';
import '../providers/device_type_options_provider.dart';
import '../providers/saved_device_provider.dart';
import '../providers/spec_choice_provider.dart';
import '../widgets/catalogue_search.dart';
import '../widgets/device_list_tile.dart';

/// Ask which type [deviceId] is, and remember the answer.
///
/// [current] is the type its screen shows now, if any.
Future<void> chooseDeviceType(
  BuildContext context,
  WidgetRef ref, {
  required String deviceId,
  List<BleDiscoveredService> services = const [],
  String? current,
}) async {
  // Read before the list opens. A device that hangs up while it is open takes
  // the widget that asked with it, and that widget's ref.
  final choices = ref.read(specChoicesProvider.notifier);
  final savedDevices = ref.read(savedDevicesProvider.notifier);
  final answer = await Navigator.of(context).push(
    MaterialPageRoute<DeviceTypeAnswer>(
      builder: (_) => DeviceTypePickerScreen(
        services: services,
        current: current,
        picked: choices[deviceId] != null,
      ),
    ),
  );
  if (answer == null) return;
  await rememberSpecChoice(
    choices: choices,
    savedDevices: savedDevices,
    deviceId: deviceId,
    specKey: answer.specKey,
  );
}

/// What the picker was answered with: a type's key, or a null one for "let the
/// app decide".
typedef DeviceTypeAnswer = ({String? specKey});

/// Every device type the app can drive over Bluetooth, for the user to say
/// which one this is.
///
/// The way out when the app cannot name a device, or names the wrong one: many
/// share one maker's module and its services, and some say nothing about
/// themselves that the catalogue knows. The types that share a service with
/// this device lead. The rest are there to be searched for, each saying that
/// it does not.
class DeviceTypePickerScreen extends ConsumerStatefulWidget {
  /// What the device showed once connected. Empty when nothing was read.
  final List<BleDiscoveredService> services;

  final String? current;

  /// Whether [current] is the user's own earlier pick.
  final bool picked;

  const DeviceTypePickerScreen({
    super.key,
    this.services = const [],
    this.current,
    this.picked = false,
  });

  @override
  ConsumerState<DeviceTypePickerScreen> createState() =>
      _DeviceTypePickerScreenState();
}

class _DeviceTypePickerScreenState
    extends ConsumerState<DeviceTypePickerScreen> {
  String _query = '';

  void _answer(String? specKey) =>
      Navigator.of(context).pop<DeviceTypeAnswer>((specKey: specKey));

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Scaffold(
      backgroundColor: scheme.surface,
      appBar: AppBar(title: const Text('Choose device type')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 24, 20, 40),
          children: [
            Text(
              'The app sends a device the commands written for its type. '
              'Pick only what you know this one to be: another type may '
              'ignore them, or do something you did not ask for.',
              style: text.bodyMedium?.copyWith(
                color: scheme.onSurfaceVariant,
                height: 1.5,
              ),
            ),
            const SizedBox(height: 20),
            if (widget.picked) ...[
              Card(
                margin: EdgeInsets.zero,
                child: ListTile(
                  leading: Icon(Icons.auto_fix_high, color: scheme.secondary),
                  title: const Text('Let the app decide'),
                  subtitle: const Text('Forgets the type you picked'),
                  onTap: () => _answer(null),
                ),
              ),
              const SizedBox(height: 20),
            ],
            ...ref
                .watch(specCatalogueProvider)
                .when(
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
                  data: (catalogue) => _list(
                    deviceTypeOptions(
                      catalogue.specs,
                      discoveredUuids: [
                        for (final s in widget.services) s.uuid,
                      ],
                    ),
                  ),
                ),
          ],
        ),
      ),
    );
  }

  List<Widget> _list(List<DeviceTypeOption> all) {
    if (all.isEmpty) {
      return const [
        CatalogueNote('The catalogue has no Bluetooth device types.'),
      ];
    }
    final query = _query.trim();
    final shown = [
      for (final option in all)
        if (query.isEmpty
            ? option.fits
            : catalogueSearchMatches(
                query,
                deviceName: option.spec.deviceName,
                manufacturer: option.spec.manufacturer,
              ))
          option,
    ];
    return [
      CatalogueSearchField(
        onChanged: (value) => setState(() => _query = value),
      ),
      const SizedBox(height: 20),
      if (query.isNotEmpty || shown.isNotEmpty) ...[
        SectionHeader(
          label: query.isEmpty ? 'Fits this device' : 'Found',
          count: shown.length,
        ),
        const SizedBox(height: 12),
      ],
      for (final option in shown) ...[
        CatalogueDeviceCard(
          deviceName: option.spec.deviceName,
          subtitle: _subtitle(option),
          pictogram: option.spec.identity.pictogram,
          category: option.spec.identity.category,
          trailing: option.key == widget.current
              ? Icons.check
              : Icons.chevron_right,
          onTap: () => _answer(option.key),
        ),
        const SizedBox(height: 10),
      ],
      if (query.isNotEmpty) ...[
        if (shown.isEmpty)
          CatalogueNote('No device type the app can drive matches "$query".'),
      ] else if (shown.isNotEmpty)
        const CatalogueNote('Not here? Search every type the app can drive.')
      else if (widget.services.isEmpty)
        const CatalogueNote(
          'The app has not read what this device offers over Bluetooth, so it '
          'cannot say which types fit. Search for the one you have.',
        )
      else
        const CatalogueNote(
          'No type the app can drive has a Bluetooth service in common with '
          'this device. You can still search for the one you have.',
        ),
    ];
  }

  /// The maker, and how much of the type this device shows.
  String? _subtitle(DeviceTypeOption option) {
    final maker = option.spec.manufacturer.trim();
    final (:present, :declared) = (
      present: option.present,
      declared: option.declared,
    );
    final fit = widget.services.isEmpty || declared == 0
        ? null
        : present == 0
        ? 'None of its Bluetooth services are on this device'
        : present < declared
        ? '$present of its $declared Bluetooth services are on this device'
        : declared == 1
        ? 'Its Bluetooth service is on this device'
        : 'All $declared of its Bluetooth services are on this device';
    final lines = [if (maker.isNotEmpty) maker, ?fit];
    return lines.isEmpty ? null : lines.join('\n');
  }
}
