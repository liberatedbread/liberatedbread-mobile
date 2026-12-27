// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/ha_entity.dart';
import '../services/ha_home.dart';
import '../services/ha_link.dart';
import '../services/saved_ha_entity_store.dart';
import '../services/ws_control_service.dart' show WsConnect, openWsSocket;
import 'ha_provider.dart';
import 'saved_device_provider.dart' show sharedPreferencesProvider;

/// Opens the socket to Home Assistant. A seam for tests.
final haSocketConnectProvider = Provider<WsConnect>((ref) => openWsSocket);

/// The address and token to reach Home Assistant with, or null when it is not
/// set up.
final _haAccessProvider = Provider<({String baseUrl, String token})?>(
  (ref) => ref.watch(
    haConfigProvider.select((config) {
      final c = config.valueOrNull;
      return c == null ? null : (baseUrl: c.baseUrl, token: c.token);
    }),
  ),
);

/// The Home Assistant entities the user chose, in the order they are shown.
final savedHaEntitiesProvider =
    NotifierProvider<SavedHaEntitiesNotifier, List<SavedHaEntity>>(
      SavedHaEntitiesNotifier.new,
    );

class SavedHaEntitiesNotifier extends Notifier<List<SavedHaEntity>> {
  SavedHaEntityStore get _store =>
      SavedHaEntityStore(ref.read(sharedPreferencesProvider));

  @override
  List<SavedHaEntity> build() => _store.load();

  Future<void> replaceAll(List<SavedHaEntity> entities) async {
    await _store.save(entities);
    state = entities;
  }
}

/// Everything there is to choose from, asked afresh each time.
final haEntityListProvider = FutureProvider.autoDispose<List<HaEntity>>((
  ref,
) async {
  final access = ref.watch(_haAccessProvider);
  if (access == null) return const [];
  final link = await HaLink.open(
    baseUrl: access.baseUrl,
    token: access.token,
    connect: ref.watch(haSocketConnectProvider),
  );
  try {
    return await link.entities();
  } finally {
    link.close();
  }
});

/// The live side of [savedHaEntitiesProvider], or null when Home Assistant is
/// not set up. Connected only while the app is in front and something has been
/// chosen.
final haHomeProvider = ChangeNotifierProvider<HaHome?>((ref) {
  final access = ref.watch(_haAccessProvider);
  if (access == null) return null;
  final connect = ref.watch(haSocketConnectProvider);
  final home = HaHome(
    ids: {for (final e in ref.watch(savedHaEntitiesProvider)) e.entityId},
    open: () => HaLink.open(
      baseUrl: access.baseUrl,
      token: access.token,
      connect: connect,
    ),
  );
  final lifecycle = AppLifecycleListener(onHide: home.stop, onShow: home.start);
  ref.onDispose(lifecycle.dispose);
  home.start();
  return home;
});
