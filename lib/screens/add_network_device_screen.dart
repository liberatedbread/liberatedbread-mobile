// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/device_category.dart';
import '../core/error_text.dart';
import '../models/network_device.dart';
import '../providers/device_spec_match_provider.dart';
import '../providers/network_control_provider.dart';
import '../providers/saved_network_device_provider.dart';
import '../providers/scan_match_provider.dart';
import '../services/spec_codec.dart';
import 'network_controls_launcher.dart';

/// Open a Wi-Fi device by its address and what it is.
///
/// For the devices a scan cannot find or cannot name: an SP108E announces
/// nothing at all, and a Magic Home controller answers a probe that every
/// module of its chipset answers. The user knows both facts the scan is
/// missing, so this asks for them and then hands over to the same controls a
/// scanned device gets.
class AddNetworkDeviceScreen extends ConsumerStatefulWidget {
  /// The address to start from, for a scan result nothing recognised.
  final String? host;

  const AddNetworkDeviceScreen({super.key, this.host});

  @override
  ConsumerState<AddNetworkDeviceScreen> createState() =>
      _AddNetworkDeviceScreenState();
}

class _AddNetworkDeviceScreenState
    extends ConsumerState<AddNetworkDeviceScreen> {
  late final _host = TextEditingController(text: widget.host);
  final _search = TextEditingController();
  bool _opening = false;
  String? _error;

  @override
  void dispose() {
    _host.dispose();
    _search.dispose();
    super.dispose();
  }

  /// Whether a spec describes something with an address on the network. Every
  /// Wi-Fi spec states at least one of these; no Bluetooth-only one does.
  static bool _isOnNetwork(SpecIdentityDto spec) =>
      spec.defaultPort != null ||
      spec.mdnsServiceTypes.isNotEmpty ||
      spec.ssdpSearchTargets.isNotEmpty ||
      spec.lanProtocols.isNotEmpty;

  List<SpecIdentityDto> _matches(List<SpecIdentityDto> all) {
    final words = _search.text.toLowerCase().split(RegExp(r'\s+'));
    final byKey = <String, SpecIdentityDto>{
      for (final spec in all)
        if (_isOnNetwork(spec) &&
            words.every(
              '${spec.deviceName} ${spec.manufacturer}'.toLowerCase().contains,
            ))
          specKeyOf(spec.deviceName, spec.manufacturer): spec,
    };
    return byKey.values.toList()..sort(
      (a, b) =>
          a.deviceName.toLowerCase().compareTo(b.deviceName.toLowerCase()),
    );
  }

  /// What was typed, without the scheme a pasted URL has: with it, a port
  /// that is the scheme's own (`http://…:80`) would not count as given.
  Uri? get _address => Uri.tryParse(
    '//${_host.text.trim().replaceFirst(RegExp('^[A-Za-z][A-Za-z0-9+.-]*://'), '')}',
  );

  Future<void> _open(SpecIdentityDto spec) async {
    final address = _address;
    if (address == null || address.host.isEmpty) {
      setState(() => _error = 'Enter the address of the device first.');
      return;
    }
    final port = address.hasPort ? address.port : null;
    if (port != null && (port < 1 || port > 65535)) {
      setState(() => _error = 'A port is between 1 and 65535.');
      return;
    }
    setState(() {
      _opening = true;
      _error = null;
    });
    try {
      final controls = await ref.read(
        networkControlsProvider(
          NetworkControlRequest(
            deviceName: spec.deviceName,
            manufacturer: spec.manufacturer,
            ssdpTargets: const [],
          ),
        ).future,
      );
      if (!mounted) return;
      if (controls == null) {
        setState(
          () => _error =
              'This app recognizes the ${spec.deviceName} but has no controls '
              'for it over Wi-Fi yet.',
        );
        return;
      }
      final device = NetworkDevice(
        host: address.host,
        port: port,
        name: spec.deviceName,
        // Nothing discovered it, and nothing should claim to have.
        sources: const {},
        discoveredAt: DateTime.now(),
      );
      final specKey = specKeyOf(spec.deviceName, spec.manufacturer);
      await ref
          .read(savedNetworkDevicesProvider.notifier)
          .touch(device, category: spec.category, specKey: specKey);
      if (!mounted) return;
      await openNetworkControls(
        context: context,
        ref: ref,
        device: device,
        controls: controls,
        category: spec.category,
        specKey: specKey,
      );
    } catch (e) {
      if (!mounted) return;
      setState(
        () => _error = friendlyErrorText(
          e,
          context: 'add a device by address',
          fallback: 'That device could not be added.',
        ),
      );
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final specs = ref.watch(specIdentitiesProvider).valueOrNull;
    final matches = specs == null ? const <SpecIdentityDto>[] : _matches(specs);
    return Scaffold(
      appBar: AppBar(title: const Text('Add by address')),
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Some Wi-Fi devices never announce themselves. Enter the '
                    'address your router shows for the device, then pick what '
                    'it is.',
                    style: text.bodyMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    key: const ValueKey('add-device-host'),
                    controller: _host,
                    autocorrect: false,
                    enableSuggestions: false,
                    keyboardType: TextInputType.url,
                    decoration: const InputDecoration(
                      labelText: 'IP address or hostname',
                      hintText: '192.168.1.50',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    key: const ValueKey('add-device-search'),
                    controller: _search,
                    autocorrect: false,
                    decoration: const InputDecoration(
                      labelText: 'Brand or model',
                      prefixIcon: Icon(Icons.search),
                      border: OutlineInputBorder(),
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                  if (_error case final error?) ...[
                    const SizedBox(height: 12),
                    Text(
                      error,
                      style: text.bodyMedium?.copyWith(color: scheme.error),
                    ),
                  ],
                ],
              ),
            ),
            Expanded(
              child: specs == null
                  ? const Center(child: CircularProgressIndicator())
                  : matches.isEmpty
                  ? const Center(child: Text('No Wi-Fi device by that name.'))
                  : ListView.builder(
                      itemCount: matches.length,
                      itemBuilder: (context, i) {
                        final spec = matches[i];
                        return ListTile(
                          leading: Icon(
                            DeviceCategory.parse(spec.category)?.icon ??
                                Icons.router_outlined,
                          ),
                          title: Text(spec.deviceName),
                          subtitle: Text(spec.manufacturer),
                          enabled: !_opening,
                          onTap: () => _open(spec),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
