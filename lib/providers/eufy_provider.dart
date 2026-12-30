// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/eufy_cloud_service.dart';
import '../services/eufy_credential_store.dart';
import '../services/pppp_link.dart';
import '../services/uv/e1_link.dart';
import '../services/uv/e1_printer.dart';
import 'network_control_provider.dart' show tlsTrustProvider;
import 'settings_store_provider.dart';
import 'spec_codec_provider.dart';

/// A eufyMake sign-in's printers and keys, on the same secure settings store
/// everything else is kept on. A test overriding [settingsStoreProvider] gets
/// an in-memory store here for free.
final eufyCredentialStoreProvider = Provider<EufyCredentialStore>(
  (ref) => EufyCredentialStore(ref.watch(settingsStoreProvider)),
);

/// The eufyMake cloud sign-in, `autoDispose` so its HTTP client lives exactly
/// as long as the screen that watches it — the sibling of
/// `iRobotCloudServiceProvider`, and `autoDispose` for the same reason: closing
/// the screen closes the client.
final eufyCloudServiceProvider = Provider.autoDispose<EufyCloudService>((ref) {
  final service = EufyCloudService();
  ref.onDispose(service.close);
  return service;
});

/// The stored sign-in with its printers, or null when there is none.
/// Invalidated by a new sign-in, a sign-out, and a forgotten printer.
final eufyAccountProvider = FutureProvider<EufyAccount?>(
  (ref) => ref.watch(eufyCredentialStoreProvider).account(),
);

/// How an E1 is looked for on this network.
final ppppFindProvider = Provider<PpppFind>((ref) => PpppLink.find);

/// How a P2P session with an E1 on this network is opened.
final ppppOpenProvider = Provider<PpppOpen>((ref) => PpppLink.open);

/// The E1s of the stored sign-in. New ones after a new sign-in, and no sooner:
/// they may be on screen.
final e1PrintersProvider = Provider<List<E1Printer>>((ref) {
  final account = ref.watch(eufyAccountProvider.select((a) => a.valueOrNull));
  if (account == null) return const [];
  final store = ref.watch(eufyCredentialStoreProvider);
  final find = ref.watch(ppppFindProvider);
  final printers = [
    for (final printer in account.devices.where((d) => d.isUvPrinter))
      E1Printer(
        id: printer.stationSn,
        name: printer.name ?? 'eufyMake E1',
        // On its own network first. The cloud is for when it is not there.
        connect: (hear) => openE1Link(
          local: printer.p2pDid == null || printer.secretKey == null
              ? null
              : () async => E1LocalLink.open(
                  hear,
                  // Where it was found last, which the sign-in did not know.
                  printer:
                      await store.credentials(printer.stationSn) ?? printer,
                  open: ref.read(ppppOpenProvider),
                  foundAt: (address) =>
                      unawaited(store.foundAt(printer.stationSn, address)),
                ),
          cloud: () => E1CloudLink.open(
            hear,
            codec: ref.read(specCodecProvider),
            connect: E1CloudLink.pinned(ref.read(tlsTrustProvider), account),
            account: account,
            printer: printer,
          ),
        ),
        isNearby: () => isE1Nearby(printer.stationSn, store: store, find: find),
        forget: () async {
          await store.forgetDevice(printer.stationSn);
          ref.invalidate(eufyAccountProvider);
        },
      ),
  ];
  for (final printer in printers) {
    ref.onDispose(printer.dispose);
  }
  return printers;
});
