// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/device_category.dart';
import '../core/value_format.dart' show relativeTime;
import '../core/vendor_names.dart';
import '../models/iot_device.dart';
import '../models/radio_profile.dart';
import '../models/radio_target.dart';
import '../models/saved_record.dart';
import '../providers/ble_provider.dart';
import '../providers/device_description_provider.dart';
import '../providers/device_spec_match_provider.dart' show parseSpecKey;
import '../providers/network_control_provider.dart';
import '../providers/roomba_provider.dart';
import '../providers/printer_provider.dart';
import '../providers/saved_device_provider.dart';
import '../providers/saved_network_device_provider.dart';
import '../providers/saved_radio_provider.dart';
import '../services/number_registry.dart';
import '../services/saved_device_store.dart';
import '../services/roomba_credential_store.dart';
import '../services/saved_network_device_store.dart';
import '../services/saved_radio_store.dart';
import '../widgets/app_settings_menu.dart';
import '../widgets/device_list_tile.dart';
import '../widgets/empty_state.dart';
import '../widgets/print/printer_picker_sheet.dart';
import '../widgets/saved_record_actions.dart';
import '../widgets/snack.dart';
import 'device_screen.dart';
import 'network_controls_launcher.dart';
import 'radio_device_screen.dart';
import 'roomba_identity.dart';
import 'roomba_transport_screen.dart';

/// The devices the user has already paired with.
///
/// Previously a "History" section pinned to the bottom of the scan screen,
/// where it was below however many strangers' earbuds the last scan turned up.
/// A device you have already set up is the one you come back to, so it gets a
/// destination of its own rather than a footer.
class SavedDevicesScreen extends ConsumerWidget {
  const SavedDevicesScreen({super.key});

  /// Reconnect to a saved device.
  ///
  /// A saved record carries no live RSSI — it's a pointer, not a sighting — so
  /// the reconstructed device is marked connectable and lets the device screen
  /// surface the real outcome if it's out of range.
  ///
  /// Stops the scan first, for the same reason [ScanScreen] does before it
  /// connects: connecting while a scan is running is flaky on both platforms.
  /// It matters more here, not less — the shell holds the scan tab in an
  /// [IndexedStack], so a scan the user started and then walked away from is
  /// still running natively while they tap a saved device on another tab.
  /// Errors are swallowed because a scan that was never started, or has already
  /// stopped, must not block a reconnect.
  Future<void> _reconnect(
    BuildContext context,
    WidgetRef ref,
    SavedDevice saved,
  ) async {
    final navigator = Navigator.of(context);
    await ref.read(bleServiceProvider).stopScan().catchError((Object _) {});
    await navigator.push(
      MaterialPageRoute<void>(
        builder: (_) => DeviceScreen(
          device: IoTDevice(
            id: saved.id,
            name: saved.name,
            rssi: 0,
            isConnectable: true,
            discoveredAt: DateTime.now(),
          ),
        ),
      ),
    );
  }

  /// Open a saved network device's control screen at its cached address.
  ///
  /// The controls re-resolve from the recorded spec identity; the cached
  /// host/ports are the last sighting, so a device whose lease moved fails
  /// with the screen's own "could not reach — try scanning again" rather
  /// than anything new.
  ///
  /// Goes through the same launcher the scan list uses, so a saved robot whose
  /// password is not on this handset reaches the adoption wizard instead of a
  /// control screen that can only report errors.
  Future<void> _openNetwork(
    BuildContext context,
    WidgetRef ref,
    SavedNetworkDevice saved,
    NetworkControls controls,
  ) => openNetworkControls(
    context: context,
    ref: ref,
    device: saved.toNetworkDevice(),
    controls: controls,
    category: saved.category,
    specKey: saved.specKey,
  );

  /// Reopen a saved radio's screen.
  ///
  /// A Bluetooth radio stops the scan first, for the same reason
  /// [_reconnect] does. A cable radio has no scan to stop.
  Future<void> _openRadio(
    BuildContext context,
    WidgetRef ref,
    SavedRadio radio,
  ) async {
    final navigator = Navigator.of(context);
    if (radio.transport == RadioTransport.ble) {
      await ref.read(bleServiceProvider).stopScan().catchError((Object _) {});
    }
    await navigator.push(
      MaterialPageRoute<void>(
        builder: (_) => RadioDeviceScreen(
          target: radio.target,
          initialProfile: radioProfileById(radio.radioProfileId),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final saved = ref.watch(savedDevicesProvider);
    final savedNetwork = ref.watch(savedNetworkDevicesProvider);
    final savedRadios = ref.watch(savedRadiosProvider);
    // An asset-label action per row, once there is a label printer to put
    // it on; until then the row stays as it was.
    final canPrintLabels =
        ref.watch(savedPrintersProvider).valueOrNull?.isNotEmpty ?? false;
    final registry = ref.watch(numberRegistryProvider);
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      backgroundColor: scheme.surface,
      appBar: AppBar(
        title: const Text('Saved devices'),
        actions: const [AppSettingsMenuButton()],
      ),
      body: SafeArea(
        child: saved.isEmpty && savedNetwork.isEmpty && savedRadios.isEmpty
            ? const EmptyState(
                icon: Icons.memory,
                title: 'No saved devices yet',
                body:
                    'Connect to a device or a radio from the Nearby tab and '
                    'it will show up here, ready to reconnect without '
                    'scanning again.',
              )
            : ListView(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
                children: [
                  if (saved.isNotEmpty) ...[
                    // "Bluetooth", beside "Wi-Fi" and "Radios" — not
                    // "Paired": most of these were only ever connected to,
                    // and on an iPhone the app never pairs anything.
                    SectionHeader(label: 'Bluetooth', count: saved.length),
                    const SizedBox(height: 12),
                    for (final device in saved) ...[
                      DeviceListTile(
                        title: device.title,
                        subtitle: _under(device, 'Saved'),
                        detail: relativeTime(device.lastSeen),
                        icon: Icons.memory,
                        // The address is all a saved record keeps, so run it
                        // through the registry the same way a scan result is —
                        // a saved device you cannot place by name is exactly
                        // as confusing here as it is in the scan list.
                        description: _savedDescription(registry, device),
                        onTap: () => _reconnect(context, ref, device),
                        onPrintLabel: canPrintLabels
                            ? () => unawaited(
                                printLabelOnSavedPrinter(
                                  context,
                                  ref,
                                  deviceAssetLabel(
                                    name: device.title,
                                    address: device.id,
                                  ),
                                ),
                              )
                            : null,
                        onRename: () => unawaited(renameSaved(context, device)),
                        onForget: () =>
                            unawaited(confirmForgetSaved(context, device)),
                      ),
                      const SizedBox(height: 10),
                    ],
                  ],
                  if (savedNetwork.isNotEmpty) ...[
                    SectionHeader(label: 'Wi-Fi', count: savedNetwork.length),
                    const SizedBox(height: 12),
                    for (final device in savedNetwork) ...[
                      _NetworkSavedTile(
                        device: device,
                        onPrintLabel: canPrintLabels
                            ? () => unawaited(
                                printLabelOnSavedPrinter(
                                  context,
                                  ref,
                                  deviceAssetLabel(
                                    name: device.title,
                                    address: device.host,
                                  ),
                                ),
                              )
                            : null,
                        onOpen: (controls) =>
                            _openNetwork(context, ref, device, controls),
                        onForget: () =>
                            unawaited(confirmForgetSaved(context, device)),
                      ),
                      const SizedBox(height: 10),
                    ],
                  ],
                  if (savedRadios.isNotEmpty) ...[
                    SectionHeader(label: 'Radios', count: savedRadios.length),
                    const SizedBox(height: 12),
                    for (final radio in savedRadios) ...[
                      DeviceListTile(
                        title: radio.title,
                        subtitle: _under(
                          radio,
                          radioProfileById(radio.radioProfileId)?.displayName ??
                              'Radio',
                        ),
                        detail: relativeTime(radio.lastSeen),
                        icon: Icons.settings_input_antenna,
                        description: '${radio.transport.label} · ${radio.id}',
                        onTap: () => _openRadio(context, ref, radio),
                        onRename: () => unawaited(renameSaved(context, radio)),
                        onForget: () =>
                            unawaited(confirmForgetSaved(context, radio)),
                      ),
                      const SizedBox(height: 10),
                    ],
                  ],
                ],
              ),
      ),
    );
  }

  /// A saved id is a MAC on Android/Linux and a CoreBluetooth UUID on Apple
  /// platforms; [NumberRegistry.vendorForMac] validates and returns null for
  /// the latter, so the id goes straight through.
  String _savedDescription(
    AsyncValue<NumberRegistry> registry,
    SavedDevice device,
  ) {
    final raw = registry.valueOrNull?.vendorForMac(device.id);
    final vendor = raw == null ? null : vendorPhrase(displayVendorName(raw));
    return [savedIdLabel(device.id), ?vendor].join(' · ');
  }
}

/// What a row says under [record]'s name: [kind], or the device's own name
/// where the user gave it another.
String _under(SavedRecord record, String kind) =>
    record.label == null ? kind : record.ownTitle;

final RegExp _uuidShape = RegExp(
  r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-'
  r'[0-9a-fA-F]{12}$',
);

/// How a saved Bluetooth device's id is shown on its row.
///
/// A MAC address is shown whole: it is printed on the device's label and is
/// how someone tells two of the same model apart. On Apple platforms the id
/// is instead a 36-character UUID CoreBluetooth made up for this phone —
/// printed nowhere, meaning nothing to anybody, and long enough to push
/// everything else off the line. Its last four characters still tell two
/// same-named rows apart, which is all it was ever good for.
String savedIdLabel(String id) {
  if (!_uuidShape.hasMatch(id)) return id;
  return 'ID …${id.substring(id.length - 4).toUpperCase()}';
}

/// What a saved Wi-Fi row says when it cannot be opened.
const String noControlsLabel = 'Controls unavailable';

/// …and why, when it is tapped.
const String noControlsReason =
    'The device definition this was saved with is no longer installed, so '
    'its controls cannot be shown. Find it again from the Wi-Fi tab, or '
    'reinstall the device definition pack it came from.';

/// One saved Wi-Fi device row. A ConsumerWidget of its own because the
/// controls re-resolve per row (the same family the Wi-Fi scan tile
/// watches), and a row whose spec no longer resolves must render disabled
/// rather than take the whole list down.
class _NetworkSavedTile extends ConsumerWidget {
  final SavedNetworkDevice device;
  final void Function(NetworkControls controls) onOpen;
  final VoidCallback onForget;
  final VoidCallback? onPrintLabel;

  const _NetworkSavedTile({
    required this.device,
    required this.onOpen,
    required this.onForget,
    this.onPrintLabel,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Through the one inverse of specKeyOf: a hand split demanding exactly
    // two parts left a row whose manufacturer holds a `|` with no controls.
    final parts = parseSpecKey(device.specKey);
    final resolving = parts != null
        ? ref.watch(
            networkControlsProvider(
              NetworkControlRequest(
                deviceName: parts.deviceName,
                manufacturer: parts.manufacturer,
                ssdpTargets: device.ssdpTargets,
                knownVariants: device.variants,
              ),
            ),
          )
        : null;
    final controls = resolving?.valueOrNull;
    // Resolved, and to nothing: the definition this device was saved with is
    // not among the ones installed now (a pack was removed, or replaced by
    // one that no longer describes it). Distinct from still loading, which
    // is a moment and needs no explanation.
    final unavailable =
        controls == null && (resolving == null || !resolving.isLoading);
    final category = DeviceCategory.parse(device.category);
    // A robot serves ONE local client at a time, and a new connection evicts
    // the last, so which thing holds that slot — this app, a rest980 server,
    // or Home Assistant — is a real setting. RoombaTransportScreen is where
    // it is answered, and until now nothing in the app could reach it with a
    // robot's credentials, so the choice could be made once at adoption and
    // never revised. This is that entry point.
    final blid = roombaBlidFor(device.txt, controls);
    return DeviceListTile(
      title: device.title,
      subtitle: _under(device, category?.label ?? 'Wi-Fi'),
      detail: relativeTime(device.lastSeen),
      icon: category?.icon ?? Icons.router_outlined,
      // A row that cannot be opened says so, and says why when tapped: it
      // used to sit there greyed and inert, indistinguishable from a bug.
      description: unavailable
          ? '${device.host} · $noControlsLabel'
          : device.host,
      descriptionMaxLines: unavailable ? null : 1,
      enabled: !unavailable,
      onTap: controls != null
          ? () => onOpen(controls)
          : (unavailable
                ? () => ScaffoldMessenger.of(context).say(noControlsReason)
                : null),
      onPrintLabel: onPrintLabel,
      onConfigure: blid != null
          ? () => _chooseTransport(context, ref, blid)
          : null,
      configureTooltip: blid != null ? 'How to reach this robot' : null,
      onRename: () => unawaited(renameSaved(context, device)),
      onForget: onForget,
    );
  }

  /// Opens the transport chooser for a saved robot.
  ///
  /// The screen gets the stored credentials. A robot adopted through Home
  /// Assistant has credentials with no password, so the screen offers only
  /// the HA section — re-picking its entity still works; the direct and
  /// rest980 paths need the local password this phone does not hold.
  Future<void> _chooseTransport(
    BuildContext context,
    WidgetRef ref,
    String blid,
  ) async {
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    RoombaCredentials? stored;
    try {
      stored = await ref.read(roombaCredentialStoreProvider).credentials(blid);
    } catch (error) {
      if (!context.mounted) return;
      messenger.sayError(
        error,
        fallback: "Could not read this robot's stored password.",
        context: 'roomba transport chooser',
      );
      return;
    }
    if (!context.mounted) return;
    if (stored == null) {
      // Nothing usable stored: no password and no Home Assistant entity. A
      // robot adopted through HA holds an entity, so it goes on to the
      // chooser below, which offers it only the HA section. The text used
      // to say this robot "can only be reached through Home Assistant" —
      // the one path it does not have. Tapping the row is what reaches the
      // adoption wizard (openNetworkControls), so say that.
      messenger.say(
        'This robot is not set up on this phone yet: no password and no '
        'Home Assistant link. Tap it to set it up.',
      );
      return;
    }
    await navigator.push<void>(
      MaterialPageRoute(
        builder: (_) => RoombaTransportScreen(credentials: stored),
      ),
    );
  }
}
