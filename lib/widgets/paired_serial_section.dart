// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/error_text.dart';
import '../core/log.dart';
import '../models/iot_device.dart';
import '../providers/classic_link_provider.dart';
import '../providers/device_spec_match_provider.dart';
import '../screens/classic_device_screen.dart';
import '../screens/device_screen.dart';
import '../screens/serial_terminal_screen.dart';
import '../services/classic_link_service.dart';
import '../services/spec_codec.dart';
import 'device_list_tile.dart';

/// Paired devices with a serial connection: the ones the catalogue knows open
/// their own controls, the rest a terminal.
class PairedSerialSection extends ConsumerStatefulWidget {
  /// Changes when the list should be asked for again.
  final int revision;

  const PairedSerialSection({super.key, required this.revision});

  @override
  ConsumerState<PairedSerialSection> createState() =>
      _PairedSerialSectionState();
}

class _PairedSerialSectionState extends ConsumerState<PairedSerialSection> {
  List<(ClassicDevice, CatalogueSpec?)> _devices = const [];
  bool _needsPermission = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_list());
  }

  @override
  void didUpdateWidget(PairedSerialSection old) {
    super.didUpdateWidget(old);
    if (widget.revision != old.revision) unawaited(_list());
  }

  Future<void> _list({bool ask = false}) async {
    final links = ref.read(classicLinkServiceProvider);
    if (!links.availability.supported) return;
    try {
      final paired = await links.pairedDevices(ask: ask);
      var specs = const <CatalogueSpec>[];
      if (paired.isNotEmpty) {
        try {
          specs = (await ref.read(specCatalogueProvider.future)).specs;
        } on Object catch (e) {
          Log.ble.debug('no catalogue for the paired devices', error: e);
        }
      }
      if (!mounted) return;
      setState(() {
        _needsPermission = false;
        _error = null;
        _devices = [
          for (final device in paired)
            if (specForPairedDevice(device, specs) case final spec
                when spec != null || device.offersSerial)
              (device, spec),
        ];
      });
    } on ClassicPermissionException {
      if (mounted) setState(() => _needsPermission = true);
    } on Object catch (e) {
      if (!mounted) return;
      setState(
        () => _error = friendlyErrorText(
          e,
          context: 'paired device list',
          fallback: 'Could not list the paired Bluetooth devices.',
        ),
      );
    }
  }

  void _open(ClassicDevice device, CatalogueSpec? spec) {
    final name = device.name.isEmpty ? device.address : device.name;
    final stream = spec == null ? null : classicStreamOf(spec);
    unawaited(
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => stream != null
              ? ClassicDeviceScreen(
                  address: device.address,
                  name: name,
                  profile: stream,
                )
              : spec != null
              // A printer, which has a panel of its own.
              ? DeviceScreen(
                  device: IoTDevice(
                    id: device.address,
                    name: name,
                    rssi: 0,
                    isConnectable: true,
                    discoveredAt: DateTime.now(),
                    serviceUuids: device.serviceUuids,
                  ),
                )
              : _terminal(device, name),
        ),
      ),
    );
  }

  Widget _terminal(ClassicDevice device, String name) => SerialTerminalScreen(
    title: name,
    hasBaudRate: false,
    open: (_) => ref.read(classicLinkServiceProvider).connect(
      device.address,
      const [ClassicEndpoint(serviceUuid: sppServiceUuid, secure: true)],
      timeout: const Duration(seconds: 20),
    ),
  );

  void _openTerminal(ClassicDevice device) {
    final name = device.name.isEmpty ? device.address : device.name;
    unawaited(
      Navigator.of(
        context,
      ).push(MaterialPageRoute<void>(builder: (_) => _terminal(device, name))),
    );
  }

  @override
  Widget build(BuildContext context) {
    final links = ref.watch(classicLinkServiceProvider);
    if (!links.availability.supported) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    final error = _error;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 28),
        SectionHeader(label: 'Bluetooth serial', count: _devices.length),
        const SizedBox(height: 12),
        if (_needsPermission)
          TextButton(
            onPressed: () => unawaited(_list(ask: true)),
            child: const Text('Show paired Bluetooth devices'),
          )
        else if (error != null)
          Text(error, style: TextStyle(color: scheme.error))
        else if (_devices.isEmpty)
          Text(
            'No paired device offers a serial connection. Pair one in the '
            'system\'s Bluetooth settings and it appears here.',
            style: TextStyle(color: scheme.onSurfaceVariant),
          ),
        for (final (device, spec) in _devices) ...[
          DeviceListTile(
            title: device.name.isEmpty ? device.address : device.name,
            subtitle: spec?.deviceName ?? 'Serial terminal',
            detail: device.address,
            icon: Icons.bluetooth,
            onTap: () => _open(device, spec),
            onConfigure: spec != null && device.offersSerial
                ? () => _openTerminal(device)
                : null,
            configureIcon: Icons.terminal,
            configureTooltip: 'Open as serial terminal',
          ),
          const SizedBox(height: 10),
        ],
      ],
    );
  }
}
