// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/device_category.dart';
import '../core/error_text.dart';
import '../core/value_format.dart' show relativeTime;
import '../core/vendor_names.dart';
import '../models/iot_device.dart';
import '../models/radio_profile.dart';
import '../models/radio_target.dart';
import '../providers/ble_provider.dart';
import '../providers/device_description_provider.dart';
import '../providers/device_group_provider.dart';
import '../providers/device_spec_match_provider.dart' show parseSpecKey;
import '../providers/ble_session_provider.dart' show bleCredentialIdentity;
import '../providers/hub_control_provider.dart' show hubCredentialStoreProvider;
import '../providers/network_control_provider.dart';
import '../providers/roomba_provider.dart';
import '../providers/panel_resolution_cache_provider.dart';
import '../providers/printer_provider.dart';
import '../providers/saved_designs_provider.dart';
import '../providers/saved_device_provider.dart';
import '../providers/saved_network_device_provider.dart';
import '../providers/saved_radio_provider.dart';
import '../providers/spec_choice_provider.dart';
import '../services/number_registry.dart';
import '../services/saved_device_store.dart';
import '../services/roomba_credential_store.dart';
import '../services/saved_network_device_store.dart';
import '../services/saved_radio_store.dart';
import '../widgets/app_settings_menu.dart';
import '../widgets/device_list_tile.dart';
import '../widgets/print/printer_picker_sheet.dart';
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

  /// Ask before forgetting. The close icon sits on the trailing edge of a
  /// row whose whole surface is the reconnect tap target, so a thumb aimed
  /// at the row lands on it easily — and what it does has no undo: a Wi-Fi
  /// device's stored password, certificate pin and group memberships go with
  /// the record, and getting them back means the device's own pairing dance
  /// (a Roomba's Home button, a Hue bridge's link button). Every other
  /// destructive flow in the app confirms first; this one was the exception.
  ///
  /// Returns false when the dialog was dismissed or cancelled.
  Future<bool> _confirmForget(
    BuildContext context,
    String name,
    String consequence,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Forget $name?'),
        content: Text(consequence),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Forget'),
          ),
        ],
      ),
    );
    return confirmed == true;
  }

  Future<void> _forget(
    BuildContext context,
    WidgetRef ref,
    SavedDevice saved,
  ) async {
    final confirmed = await _confirmForget(
      context,
      saved.name.isNotEmpty ? saved.name : 'Unknown device',
      'It comes off this list and out of any groups it is in. Connect to it '
      'again from the Nearby tab to bring it back.',
    );
    // The dialog is modal, so the screen is normally still here — but the
    // dialog resolves null on a route pop too, and a context that is gone
    // has no messenger to look up.
    if (!confirmed || !context.mounted) return;
    // Everything context- or ref-derived is resolved before the next await:
    // both lookups throw once this screen is disposed, and a forget should
    // finish even if the user navigates away mid-write.
    final messenger = ScaffoldMessenger.of(context);
    final savedDevices = ref.read(savedDevicesProvider.notifier);
    final groups = ref.read(deviceGroupsProvider.notifier);
    final rabbitAir = ref.read(rabbitAirKeyStoreProvider);
    final credentials = ref.read(deviceCredentialStoreProvider);
    // What Undo puts back, noted before any of it goes. The container rather
    // than the ref: Undo is pressed seconds later, possibly from another
    // tab's worth of rebuilds away, and it has to see the groups as they are
    // then, not as they were.
    final container = ProviderScope.containerOf(context, listen: false);
    final specChoices = ref.read(specChoicesProvider.notifier);
    final savedDesigns = ref.read(savedDesignsStoreProvider);
    final panelResolutions = ref.read(panelResolutionCacheProvider);
    final memberships = {
      for (final group in ref.read(deviceGroupsProvider))
        if (group.deviceIds.contains(saved.id))
          group.id: group.deviceIds.indexOf(saved.id),
    };
    final specChoice = ref.read(specChoicesProvider)[saved.id];
    final designs = savedDesigns.load(saved.id);
    final panel = panelResolutions.get(saved.id);
    // The one thing a forget takes that Undo will not put back is a secret:
    // a Rabbit Air driven over BLE keeps its key under this id, and a device
    // that only listens to its owner keeps their details. Re-filing a
    // key the user has just been told is gone is not this button's call, and
    // a row that came back without it would look restored and not work — so
    // such a device gets no Undo, only the dialog it has already answered.
    String? secret;
    try {
      final held = await credentials.credentials(
        bleCredentialIdentity(saved.id),
      );
      secret =
          await rabbitAir.userKey('ble-${saved.id}') ??
          (held.isEmpty ? null : '');
    } on Object {
      // Unreadable is treated as present: no Undo is the safe side.
      secret = '';
    }
    Future<void> undo() async {
      await savedDevices.save(saved);
      for (final group in container.read(deviceGroupsProvider)) {
        final at = memberships[group.id];
        if (at == null || group.deviceIds.contains(saved.id)) continue;
        final ids = [...group.deviceIds];
        ids.insert(at.clamp(0, ids.length), saved.id);
        await groups.update(group.copyWith(deviceIds: ids));
      }
      if (specChoice != null) await specChoices.choose(saved.id, specChoice);
      if (designs.isNotEmpty) await savedDesigns.replaceAll(saved.id, designs);
      if (panel != null) {
        await panelResolutions.set(saved.id, panel.width, panel.height);
      }
    }

    final VoidCallback? restore = secret == null
        ? () => unawaited(undo())
        : null;
    await forgetDevice(
      savedDevices: savedDevices,
      groups: groups,
      deviceId: saved.id,
      // A Rabbit Air set up over BLE files its key under the BLE scope.
      rabbitAir: rabbitAir,
      credentials: credentials,
      // A device the Linux router handed over stays direct until forgotten.
      directAtt: ref.read(directAttRouterProvider),
      // The per-device preferences keyed by this id. A re-saved device gets
      // the same id back, so without these a removal left the old spec
      // choice, LED designs and panel size to reappear under it.
      specChoices: specChoices,
      savedDesigns: savedDesigns,
      panelResolutions: panelResolutions,
    );
    messenger.showSnackBar(
      SnackBar(
        content: Text('Removed ${saved.name}'),
        // With an action a snack bar otherwise stays until dismissed.
        persist: false,
        action: restore == null
            ? null
            : SnackBarAction(label: 'Undo', onPressed: restore),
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

  Future<void> _forgetNetwork(
    BuildContext context,
    WidgetRef ref,
    SavedNetworkDevice saved,
  ) async {
    final confirmed = await _confirmForget(
      context,
      saved.name.isNotEmpty ? saved.name : 'Unknown device',
      'This also removes its stored password and certificate from this '
      'phone and takes it out of any groups it is in. Getting it back means '
      'pairing with the device again.',
    );
    if (!confirmed || !context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final savedDevices = ref.read(savedNetworkDevicesProvider.notifier);
    final groups = ref.read(deviceGroupsProvider.notifier);
    // Everything ref-derived is resolved now: the secrets go seconds later
    // (below), by which time this screen may be gone.
    final container = ProviderScope.containerOf(context, listen: false);
    final trust = ref.read(tlsTrustProvider);
    final credentials = ref.read(deviceCredentialStoreProvider);
    final roomba = ref.read(roombaCredentialStoreProvider);
    final rabbitAir = ref.read(rabbitAirKeyStoreProvider);
    final hub = ref.read(hubCredentialStoreProvider);
    final memberId = networkMemberId(saved.id);
    final memberships = {
      for (final group in ref.read(deviceGroupsProvider))
        if (group.deviceIds.contains(memberId))
          group.id: group.deviceIds.indexOf(memberId),
    };
    Future<void> wipe() => forgetNetworkDevice(
      savedDevices: savedDevices,
      groups: groups,
      deviceId: saved.id,
      // Forgetting the device forgets its certificate too. A refused
      // certificate says "re-pair it if the device was reset", and this is
      // the only thing that is.
      trust: trust,
      // …and whatever its spec said it needed, for the same reason.
      credentials: credentials,
      deviceMac: saved.toNetworkDevice().advertisedMac,
      // The two secrets that are not "spec credentials": a Roomba's local
      // password is filed under its blid, a Rabbit Air's key under the
      // hostname it was provisioned as. Neither store had a caller here, so
      // "forget" left both behind while telling the user it had not.
      roomba: roomba,
      rabbitAir: rabbitAir,
      blid: saved.txt['blid'],
      hostname: saved.hostname,
      host: saved.host,
      // What the record says its pins were actually keyed by at write time.
      recordedIdentity: saved.credentialIdentity,
      // …and every identity it was ever keyed under (host changes re-key it),
      // so a pin/credential left under an old host key is cleared too.
      recordedIdentities: saved.credentialIdentities,
      // A Hue bridge's whitelist username, client key, TLS pin and scheme,
      // filed under the bridgeid it advertised. forgetNetworkDevice took
      // these but this caller passed neither, so Remove said "Removed" and
      // a re-added bridge silently reused the stale pairing (or kept
      // refusing a factory-reset one on its old pin).
      hub: hub,
      bridgeId: saved.txt['bridgeid'],
    );

    // Two steps, so that there can be an Undo at all. The row and its group
    // memberships go now; the stored password, certificate pin and pairing
    // go when the "Removed" bar does — unless Undo was pressed first. Those
    // secrets cannot be put back once deleted (re-filing one means the
    // device's own pairing dance), and a row restored without them would
    // look restored and not work, so the only honest Undo is one that
    // happens before they are gone.
    //
    // The delay must not become a way to keep them: leaving the app while
    // the bar is up finishes the forget at once, since a backgrounded app
    // may never run again. [wipe] repeats the prune and the removal, which
    // are no-ops by then.
    await groups.pruneDevice(memberId);
    await savedDevices.remove(saved.id);
    var settled = false;
    AppLifecycleListener? lifecycle;
    Future<void> commit() async {
      if (settled) return;
      settled = true;
      lifecycle?.dispose();
      await wipe();
    }

    Future<void> undo() async {
      if (settled) return;
      settled = true;
      lifecycle?.dispose();
      await savedDevices.save(saved);
      for (final group in container.read(deviceGroupsProvider)) {
        final at = memberships[group.id];
        if (at == null || group.deviceIds.contains(memberId)) continue;
        final ids = [...group.deviceIds];
        ids.insert(at.clamp(0, ids.length), memberId);
        await groups.update(group.copyWith(deviceIds: ids));
      }
    }

    lifecycle = AppLifecycleListener(
      onStateChange: (state) {
        if (state == AppLifecycleState.resumed ||
            state == AppLifecycleState.inactive) {
          return;
        }
        unawaited(commit());
      },
    );
    final bar = messenger.showSnackBar(
      SnackBar(
        content: Text('Removed ${saved.name}'),
        // With an action a snack bar otherwise stays until dismissed.
        persist: false,
        action: SnackBarAction(
          label: 'Undo',
          onPressed: () => unawaited(undo()),
        ),
      ),
    );
    unawaited(bar.closed.then((_) => commit()));
  }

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

  Future<void> _forgetRadio(
    BuildContext context,
    WidgetRef ref,
    SavedRadio radio,
  ) async {
    // The radio row is the same DeviceListTile as the others, trailing close
    // icon and all, but it was the one forget that went on the first tap.
    final confirmed = await _confirmForget(
      context,
      radio.target.displayName,
      forgetRadioConsequence,
    );
    if (!confirmed || !context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final radios = ref.read(savedRadiosProvider.notifier);
    await radios.remove(radio.target);
    messenger.showSnackBar(
      SnackBar(
        content: Text('Removed ${radio.target.displayName}'),
        persist: false,
        // The record is all a forgotten radio loses (its backups stay), so
        // putting the same record back undoes it exactly.
        action: SnackBarAction(
          label: 'Undo',
          onPressed: () => unawaited(
            radios.touch(
              target: radio.target,
              seenAt: radio.lastSeen,
              radioProfileId: radio.radioProfileId,
            ),
          ),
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
            ? const _EmptyState()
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
                        title: device.name.isNotEmpty
                            ? device.name
                            : 'Unknown device',
                        subtitle: 'Saved',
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
                                    name: device.name,
                                    address: device.id,
                                  ),
                                ),
                              )
                            : null,
                        onForget: () => _forget(context, ref, device),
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
                                    name: device.name,
                                    address: device.host,
                                  ),
                                ),
                              )
                            : null,
                        onOpen: (controls) =>
                            _openNetwork(context, ref, device, controls),
                        onForget: () => _forgetNetwork(context, ref, device),
                      ),
                      const SizedBox(height: 10),
                    ],
                  ],
                  if (savedRadios.isNotEmpty) ...[
                    SectionHeader(label: 'Radios', count: savedRadios.length),
                    const SizedBox(height: 12),
                    for (final radio in savedRadios) ...[
                      DeviceListTile(
                        title: radio.target.displayName,
                        subtitle:
                            radioProfileById(
                              radio.radioProfileId,
                            )?.displayName ??
                            'Radio',
                        detail: relativeTime(radio.lastSeen),
                        icon: Icons.settings_input_antenna,
                        description: '${radio.transport.label} · ${radio.id}',
                        onTap: () => _openRadio(context, ref, radio),
                        onForget: () => _forgetRadio(context, ref, radio),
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
      title: device.name.isNotEmpty ? device.name : 'Unknown device',
      subtitle: category?.label ?? 'Wi-Fi',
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
                ? () => ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text(noControlsReason)),
                  )
                : null),
      onPrintLabel: onPrintLabel,
      onConfigure: blid != null
          ? () => _chooseTransport(context, ref, blid)
          : null,
      configureTooltip: blid != null ? 'How to reach this robot' : null,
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
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            friendlyErrorText(
              error,
              fallback: "Could not read this robot's stored password.",
              context: 'roomba transport chooser',
            ),
          ),
        ),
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
      messenger.showSnackBar(
        const SnackBar(
          content: Text(
            'This robot is not set up on this phone yet: no password and no '
            'Home Assistant link. Tap it to set it up.',
          ),
        ),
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

class _EmptyState extends StatelessWidget {
  const _EmptyState();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 320),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.memory, size: 48, color: scheme.onSurfaceVariant),
            const SizedBox(height: 16),
            Text(
              'No saved devices yet',
              textAlign: TextAlign.center,
              style: text.titleMedium?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            Text(
              'Connect to a device or a radio from the Nearby tab and it '
              'will show up here, ready to reconnect without scanning again.',
              textAlign: TextAlign.center,
              style: text.bodyMedium?.copyWith(
                color: scheme.onSurfaceVariant,
                height: 1.5,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
