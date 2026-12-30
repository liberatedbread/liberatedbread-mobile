// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// What can be done to a saved device's record, from its row in Saved devices
// and from its own screen.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/log.dart';
import '../models/network_device.dart';
import '../models/radio_target.dart';
import '../models/saved_record.dart';
import '../providers/ble_provider.dart';
import '../providers/device_group_provider.dart';
import '../providers/health_history_provider.dart';
import '../providers/hub_control_provider.dart';
import '../providers/network_control_provider.dart';
import '../providers/panel_resolution_cache_provider.dart';
import '../providers/reading_history_provider.dart';
import '../providers/roomba_provider.dart';
import '../providers/saved_designs_provider.dart';
import '../providers/saved_device_provider.dart';
import '../providers/saved_network_device_provider.dart';
import '../providers/saved_radio_provider.dart';
import '../providers/spec_choice_provider.dart';
import '../services/ble_credentials.dart';
import '../services/saved_device_store.dart';
import '../services/saved_network_device_store.dart';
import '../services/saved_radio_store.dart';
import 'confirm_dialog.dart';
import 'name_prompt_dialog.dart';
import 'snack.dart';

/// Finds a device's saved record, watching for it to change. Null when the
/// device is not saved.
typedef SavedLookup = SavedRecord? Function(WidgetRef ref);

SavedLookup savedBluetooth(String id) =>
    (ref) =>
        ref.watch(savedDevicesProvider).where((d) => d.id == id).firstOrNull;

SavedLookup savedNetwork(NetworkDevice device) => (ref) {
  ref.watch(savedNetworkDevicesProvider);
  return ref.read(savedNetworkDevicesProvider.notifier).savedRecordOf(device);
};

SavedLookup savedRadio(RadioTarget target) => (ref) {
  ref.watch(savedRadiosProvider);
  return ref.read(savedRadiosProvider.notifier).savedRadioFor(target);
};

/// [lookup]'s record. A device's own screen must not fail over a list that
/// cannot be read.
SavedRecord? watchSaved(WidgetRef ref, SavedLookup lookup) {
  try {
    return lookup(ref);
  } on Object catch (e) {
    Log.ui.debug('could not read the saved devices', error: e);
    return null;
  }
}

/// A device's name for its app bar: what the user calls it, or else
/// [fallback].
class SavedTitle extends ConsumerWidget {
  final SavedLookup lookup;
  final String fallback;

  const SavedTitle(this.lookup, {super.key, required this.fallback});

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      Text(watchSaved(ref, lookup)?.label ?? fallback);
}

/// Ask what to call [record], and call it that.
Future<void> renameSaved(BuildContext context, SavedRecord record) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final messenger = ScaffoldMessenger.of(context);
  final answer = await promptForName(
    context,
    title: 'Name this device',
    initial: record.title,
    maxLength: maxDeviceLabelLength,
    clearLabel: record.label == null ? null : "Use the device's own name",
  );
  if (answer == null) return;
  // Saved as it stood, the device's own name is not one the user chose.
  final label = answer == record.ownTitle ? null : answer;
  try {
    switch (record) {
      case SavedDevice(:final id):
        await container.read(savedDevicesProvider.notifier).rename(id, label);
      case SavedNetworkDevice(:final id):
        await container
            .read(savedNetworkDevicesProvider.notifier)
            .rename(id, label);
      case SavedRadio(:final target):
        await container
            .read(savedRadiosProvider.notifier)
            .rename(target, label);
    }
  } on Object catch (e) {
    messenger.sayError(
      e,
      context: 'rename device',
      fallback: 'Could not save this name.',
    );
  }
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
Future<bool> confirmForgetSaved(BuildContext context, SavedRecord record) =>
    _confirmForget(context, record, before: null);

/// [confirmForgetSaved], with [before] run between the answer and the forget.
Future<bool> _confirmForget(
  BuildContext context,
  SavedRecord record, {
  required Future<void> Function()? before,
}) async {
  // Resolved before the first await: a forget should finish even if the user
  // navigates away in the middle of it, and Undo is pressed seconds later,
  // when the groups have to be read as they are then.
  final container = ProviderScope.containerOf(context, listen: false);
  final messenger = ScaffoldMessenger.of(context);
  final confirmed = await confirmAction(
    context,
    title: 'Forget ${record.title}?',
    message: switch (record) {
      SavedNetworkDevice() =>
        'This also removes its stored password and certificate from this '
            'phone and takes it out of any groups it is in. Getting it back '
            'means pairing with the device again.',
      SavedRadio() =>
        'It comes off this list, and which model it is goes with it. Reach '
            'it again from Nearby or over its cable and check it answers to '
            'bring it back. Its backups stay.',
      _ =>
        'It comes off this list and out of any groups it is in. Connect to '
            'it again from the Nearby tab to bring it back.'
            '${_hasReadings(container, record) ? ' The readings saved from it '
                      'stay on this phone. To remove them, clear them on its '
                      'own screen first.' : ''}',
    },
    confirmLabel: 'Forget',
  );
  if (!confirmed) return false;
  try {
    await before?.call();
    switch (record) {
      case final SavedDevice saved:
        await _forgetBluetooth(container, messenger, saved);
      case final SavedNetworkDevice saved:
        await _forgetNetwork(container, messenger, saved);
      case final SavedRadio saved:
        await _forgetRadio(container, messenger, saved);
    }
  } on Object catch (e) {
    messenger.sayError(
      e,
      context: 'forget device',
      fallback: 'Could not forget this device.',
    );
  }
  return true;
}

bool _hasReadings(ProviderContainer container, SavedRecord record) =>
    record is SavedDevice &&
    ((container.read(readingHistoryStoreProvider)?.load(record.id).isNotEmpty ??
            false) ||
        !(container.read(healthHistoryStoreProvider)?.load(record.id).isEmpty ??
            true));

/// Notes which groups [memberId] is in, and where, before it is forgotten.
/// The answer puts it back.
Future<void> Function() _groupRestorer(
  ProviderContainer container,
  String memberId,
) {
  final groups = container.read(deviceGroupsProvider.notifier);
  final memberships = {
    for (final group in container.read(deviceGroupsProvider))
      if (group.deviceIds.contains(memberId))
        group.id: group.deviceIds.indexOf(memberId),
  };
  return () async {
    for (final group in container.read(deviceGroupsProvider)) {
      final at = memberships[group.id];
      if (at == null || group.deviceIds.contains(memberId)) continue;
      final ids = [...group.deviceIds];
      ids.insert(at.clamp(0, ids.length), memberId);
      await groups.update(group.copyWith(deviceIds: ids));
    }
  };
}

Future<void> _forgetBluetooth(
  ProviderContainer container,
  ScaffoldMessengerState messenger,
  SavedDevice saved,
) async {
  // Everything context- or ref-derived is resolved before the next await:
  // both lookups throw once this screen is disposed, and a forget should
  // finish even if the user navigates away mid-write.
  final savedDevices = container.read(savedDevicesProvider.notifier);
  final groups = container.read(deviceGroupsProvider.notifier);
  final rabbitAir = container.read(rabbitAirKeyStoreProvider);
  final credentials = container.read(deviceCredentialStoreProvider);
  // What Undo puts back, noted before any of it goes.
  final specChoices = container.read(specChoicesProvider.notifier);
  final savedDesigns = container.read(savedDesignsStoreProvider);
  final panelResolutions = container.read(panelResolutionCacheProvider);
  final restoreGroups = _groupRestorer(container, saved.id);
  final specChoice = container.read(specChoicesProvider)[saved.id];
  final designs = savedDesigns.load(saved.id);
  final panel = panelResolutions.get(saved.id);
  // The one thing a forget takes that Undo will not put back is a secret:
  // a Rabbit Air driven over BLE keeps its key under this id, a padlock its
  // password. Re-filing a
  // key the user has just been told is gone is not this button's call, and
  // a row that came back without it would look restored and not work — so
  // such a device gets no Undo, only the dialog it has already answered.
  String? secret;
  try {
    secret =
        await rabbitAir.userKey('ble-${saved.id}') ??
        (await credentials.credentials(
          bleCredentialIdentity(saved.id),
        )).values.firstOrNull;
  } on Object {
    // Unreadable is treated as present: no Undo is the safe side.
    secret = '';
  }
  Future<void> undo() async {
    await savedDevices.save(saved);
    await restoreGroups();
    if (specChoice != null) await specChoices.choose(saved.id, specChoice);
    if (designs.isNotEmpty) await savedDesigns.replaceAll(saved.id, designs);
    if (panel != null) {
      await panelResolutions.set(saved.id, panel.width, panel.height);
    }
  }

  final VoidCallback? restore = secret == null ? () => unawaited(undo()) : null;
  await forgetDevice(
    savedDevices: savedDevices,
    groups: groups,
    deviceId: saved.id,
    // A Rabbit Air set up over BLE files its key under the BLE scope.
    rabbitAir: rabbitAir,
    credentials: credentials,
    // A device the Linux router handed over stays direct until forgotten.
    directAtt: container.read(directAttRouterProvider),
    // The per-device preferences keyed by this id. A re-saved device gets
    // the same id back, so without these a removal left the old spec
    // choice, LED designs and panel size to reappear under it.
    specChoices: specChoices,
    savedDesigns: savedDesigns,
    panelResolutions: panelResolutions,
  );
  messenger.showSnackBar(
    SnackBar(
      content: Text('Removed ${saved.title}'),
      // With an action a snack bar otherwise stays until dismissed.
      persist: false,
      action: restore == null
          ? null
          : SnackBarAction(label: 'Undo', onPressed: restore),
    ),
  );
}

Future<void> _forgetNetwork(
  ProviderContainer container,
  ScaffoldMessengerState messenger,
  SavedNetworkDevice saved,
) async {
  final savedDevices = container.read(savedNetworkDevicesProvider.notifier);
  final groups = container.read(deviceGroupsProvider.notifier);
  final trust = container.read(tlsTrustProvider);
  final credentials = container.read(deviceCredentialStoreProvider);
  final roomba = container.read(roombaCredentialStoreProvider);
  final rabbitAir = container.read(rabbitAirKeyStoreProvider);
  final hub = container.read(hubCredentialStoreProvider);
  final memberId = networkMemberId(saved.id);
  final restoreGroups = _groupRestorer(container, memberId);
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
    await restoreGroups();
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
      content: Text('Removed ${saved.title}'),
      // With an action a snack bar otherwise stays until dismissed.
      persist: false,
      action: SnackBarAction(label: 'Undo', onPressed: () => unawaited(undo())),
    ),
  );
  unawaited(bar.closed.then((_) => commit()));
}

Future<void> _forgetRadio(
  ProviderContainer container,
  ScaffoldMessengerState messenger,
  SavedRadio saved,
) async {
  final radios = container.read(savedRadiosProvider.notifier);
  await radios.remove(saved.target);
  messenger.showSnackBar(
    SnackBar(
      content: Text('Removed ${saved.title}'),
      persist: false,
      // The record is all a forgotten radio loses (its backups stay), so
      // putting the same record back undoes it exactly.
      action: SnackBarAction(
        label: 'Undo',
        onPressed: () => unawaited(radios.save(saved)),
      ),
    ),
  );
}

/// A saved device's own screen's menu: what its row in Saved devices can do.
/// Draws nothing for a device that is not saved, unless there is an [extra].
class DeviceMenuButton extends ConsumerWidget {
  final SavedLookup lookup;

  /// Something of the screen's own to put first, greyed when it has no `run`.
  final ({String label, VoidCallback? run})? extra;

  /// What the last item is called.
  final String forgetLabel;

  final bool enabled;

  /// Lets go of the device before its record goes, so that nothing on the
  /// screen saves it again.
  final Future<void> Function()? beforeForget;

  const DeviceMenuButton(
    this.lookup, {
    super.key,
    this.extra,
    this.forgetLabel = 'Forget',
    this.enabled = true,
    this.beforeForget,
  });

  Future<void> _forget(BuildContext context, SavedRecord record) async {
    final navigator = Navigator.of(context);
    final gone = await _confirmForget(context, record, before: beforeForget);
    // Not when the user has already left: that would close another screen.
    if (gone && context.mounted) navigator.pop();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final record = watchSaved(ref, lookup);
    final extra = this.extra;
    if (record == null && extra == null) return const SizedBox.shrink();
    final memberId = record == null ? null : _groupMemberId(record);
    return PopupMenuButton<String>(
      tooltip: 'Device menu',
      enabled: enabled,
      onSelected: (choice) => switch (choice) {
        'extra' => extra?.run?.call(),
        'rename' => unawaited(renameSaved(context, record!)),
        'group' => unawaited(_showGroups(context, memberId!)),
        _ => unawaited(_forget(context, record!)),
      },
      itemBuilder: (_) => [
        if (extra != null)
          PopupMenuItem(
            value: 'extra',
            enabled: extra.run != null,
            child: Text(extra.label),
          ),
        if (record != null) ...[
          const PopupMenuItem(value: 'rename', child: Text('Rename')),
          if (memberId != null)
            const PopupMenuItem(value: 'group', child: Text('Add to a group')),
          PopupMenuItem(value: 'forget', child: Text(forgetLabel)),
        ],
      ],
    );
  }
}

/// What groups know [record] by, or null when it cannot be in one.
String? _groupMemberId(SavedRecord record) => switch (record) {
  SavedDevice(:final id, :final category) when isGroupable(category) => id,
  SavedNetworkDevice(:final id, :final category) when isGroupable(category) =>
    networkMemberId(id),
  _ => null,
};

Future<void> _showGroups(BuildContext context, String memberId) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => _GroupsSheet(memberId),
    );

/// Every group, ticked where [memberId] is in it.
class _GroupsSheet extends ConsumerWidget {
  final String memberId;

  const _GroupsSheet(this.memberId);

  Future<void> _save(
    ScaffoldMessengerState messenger,
    Future<void> Function() write,
  ) async {
    try {
      await write();
    } on Object catch (e) {
      messenger.sayError(
        e,
        context: 'save group',
        fallback: 'Could not save this group.',
      );
    }
  }

  Future<void> _create(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    final notifier = ref.read(deviceGroupsProvider.notifier);
    final name = await promptForName(context, title: 'New group', initial: '');
    if (name == null || name.isEmpty) return;
    await _save(
      messenger,
      () => notifier.create(name: name, deviceIds: [memberId]),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final messenger = ScaffoldMessenger.of(context);
    final notifier = ref.read(deviceGroupsProvider.notifier);
    return ListView(
      shrinkWrap: true,
      children: [
        for (final group in ref.watch(deviceGroupsProvider))
          () {
            final member = group.deviceIds.contains(memberId);
            // A group with nothing in it could not be saved from its own
            // screen either: it is deleted there instead.
            final last = member && group.deviceIds.length == 1;
            return CheckboxListTile(
              title: Text(group.name),
              subtitle: last ? const Text('The only device in it') : null,
              value: member,
              onChanged: last
                  ? null
                  : (add) => unawaited(
                      _save(
                        messenger,
                        () => notifier.update(
                          group.copyWith(
                            deviceIds: [
                              for (final id in group.deviceIds)
                                if (id != memberId) id,
                              if (add ?? false) memberId,
                            ],
                          ),
                        ),
                      ),
                    ),
            );
          }(),
        ListTile(
          leading: const Icon(Icons.add),
          title: const Text('New group'),
          onTap: () => unawaited(_create(context, ref)),
        ),
      ],
    );
  }
}
