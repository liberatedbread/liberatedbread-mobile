// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// What can be done to a saved device's record, from its row in Saved devices
// and from its own screen.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/log.dart';
import '../models/network_device.dart';
import '../models/radio_target.dart';
import '../models/saved_record.dart';
import '../providers/saved_device_provider.dart';
import '../providers/saved_network_device_provider.dart';
import '../providers/saved_radio_provider.dart';
import '../services/saved_device_store.dart';
import '../services/saved_network_device_store.dart';
import '../services/saved_radio_store.dart';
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
