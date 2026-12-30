// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/error_text.dart';
import '../models/iot_device.dart';
import '../providers/classic_printer_provider.dart';
import '../services/classic_spp_service.dart';
import '../services/external_accessory_spp_service.dart';

/// The way in to Bluetooth Classic label printers on an iPhone or iPad.
///
/// A Classic printer never appears in a scan there: CoreBluetooth scans Low
/// Energy only. What iOS offers instead is its own sheet of nearby
/// Apple-certified accessories, and a list of the ones already connected —
/// so this card is both: the connected printers this build can drive, and a
/// button that opens the system sheet to connect another.
///
/// While Info.plist does not declare Brother's protocol
/// ([brotherAccessoryDeclared]) iOS would find no printer through that
/// sheet, so the card has no button and says [brotherClassicNotOnIos]
/// instead: someone looking for their printer here is told, not left to try.
///
/// Renders nothing where the Classic service is neither of those (every
/// platform but iOS, and demo mode).
class CertifiedAccessoriesCard extends ConsumerStatefulWidget {
  /// Open the device screen for an accessory.
  final void Function(IoTDevice device) onOpen;

  const CertifiedAccessoriesCard({super.key, required this.onOpen});

  /// Whether the card has anything to show for [service]; where it has not,
  /// the screen leaves out the space around it too.
  static bool shownFor(ClassicSppService service) =>
      service is ExternalAccessorySppService || _notOffered(service);

  static bool _notOffered(ClassicSppService service) =>
      classicSppUnavailableReason(service) == brotherClassicNotOnIos;

  @override
  ConsumerState<CertifiedAccessoriesCard> createState() =>
      _CertifiedAccessoriesCardState();
}

class _CertifiedAccessoriesCardState
    extends ConsumerState<CertifiedAccessoriesCard> {
  bool _picking = false;
  String? _error;

  Future<void> _pick(ExternalAccessorySppService service) async {
    if (_picking) return;
    setState(() {
      _picking = true;
      _error = null;
    });
    try {
      await service.showPicker();
    } on Object catch (e) {
      if (mounted) {
        setState(
          () => _error = friendlyErrorText(
            e,
            context: 'accessory picker',
            fallback: 'Could not connect to that accessory.',
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _picking = false);
        ref.invalidate(externalAccessoriesProvider);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final service = ref.watch(classicSppServiceProvider);
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    if (service is! ExternalAccessorySppService) {
      if (!CertifiedAccessoriesCard._notOffered(service)) {
        return const SizedBox.shrink();
      }
      return Card(
        key: const ValueKey('certified-accessories-not-offered'),
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                header: true,
                child: Text(
                  'Bluetooth label printers',
                  style: text.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '$brotherClassicNotOnIos Label printers that use Bluetooth '
                'Low Energy show up in a scan as usual.',
                style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
      );
    }
    final accessories =
        ref.watch(externalAccessoriesProvider).valueOrNull ?? const [];
    return Card(
      key: const ValueKey('certified-accessories'),
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              header: true,
              child: Text(
                'Bluetooth label printers',
                style: text.titleMedium?.copyWith(fontWeight: FontWeight.w600),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Brother P-touch and QL printers use Bluetooth Classic, which '
              'a scan cannot see. Connect one here.',
              style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
            ),
            for (final accessory in accessories)
              ListTile(
                key: ValueKey('accessory-${accessory.deviceId}'),
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.print_outlined),
                title: Text(accessory.name),
                subtitle: Text(
                  [
                    if (accessory.manufacturer.isNotEmpty)
                      accessory.manufacturer,
                    'Connected to this phone',
                  ].join(' · '),
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => widget.onOpen(
                  IoTDevice(
                    id: accessory.deviceId,
                    name: accessory.name,
                    rssi: 0,
                    isConnectable: true,
                    discoveredAt: DateTime.now(),
                  ),
                ),
              ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(
                _error!,
                style: text.bodySmall?.copyWith(color: scheme.error),
              ),
            ],
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: _picking ? null : () => unawaited(_pick(service)),
              icon: const Icon(Icons.bluetooth_searching),
              label: Text(
                accessories.isEmpty
                    ? 'Connect a label printer'
                    : 'Connect another printer',
              ),
            ),
          ],
        ),
      ),
    );
  }
}
