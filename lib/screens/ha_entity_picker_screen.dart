// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/error_text.dart';
import '../core/ha_url.dart';
import '../models/ha_entity.dart';
import '../providers/ha_home_provider.dart';
import '../providers/ha_provider.dart';
import '../services/ha_api_client.dart';
import '../services/saved_ha_entity_store.dart';
import '../widgets/device_list_tile.dart' show SectionHeader;
import '../widgets/ha_entity_card.dart';

/// Choose which of Home Assistant's devices to have in this app, room by room.
///
/// Chosen rather than all taken: a Home Assistant of any age holds hundreds of
/// entities, most of them nobody's idea of a device.
class HaEntityPickerScreen extends ConsumerStatefulWidget {
  const HaEntityPickerScreen({super.key});

  static Future<void> open(BuildContext context) => Navigator.of(
    context,
  ).push(MaterialPageRoute<void>(builder: (_) => const HaEntityPickerScreen()));

  @override
  ConsumerState<HaEntityPickerScreen> createState() =>
      _HaEntityPickerScreenState();
}

class _HaEntityPickerScreenState extends ConsumerState<HaEntityPickerScreen> {
  static const _noRoom = 'No room';
  static const _gone = 'Not in Home Assistant any more';

  late final Set<String> _chosen = {
    for (final e in ref.read(savedHaEntitiesProvider)) e.entityId,
  };
  String _search = '';

  /// Every row by room: rooms by name, then what has none, then what was
  /// chosen once and is gone, so that it can be let go of.
  Map<String, List<SavedHaEntity>> _rooms(List<HaEntity> entities) {
    int byName(String a, String b) =>
        a.toLowerCase().compareTo(b.toLowerCase());
    final rows = [
      for (final e in entities)
        SavedHaEntity(entityId: e.id, name: e.state.friendlyName, area: e.area),
    ]..sort((a, b) => byName(a.name, b.name));
    final areas = {for (final r in rows) ?r.area}.toList()..sort(byName);
    final present = {for (final e in entities) e.id};
    return {
      for (final area in areas) area: [...rows.where((r) => r.area == area)],
      _noRoom: [...rows.where((r) => r.area == null)],
      _gone: [
        for (final e in ref.read(savedHaEntitiesProvider))
          if (!present.contains(e.entityId)) e,
      ],
    };
  }

  Future<void> _save(Map<String, List<SavedHaEntity>> rooms) async {
    final navigator = Navigator.of(context);
    await ref.read(savedHaEntitiesProvider.notifier).replaceAll([
      for (final room in rooms.values)
        for (final row in room)
          if (_chosen.contains(row.entityId)) row,
    ]);
    navigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    final list = ref.watch(haEntityListProvider);
    final rooms = switch (list) {
      AsyncData(:final value) => _rooms(value),
      _ => null,
    };
    return Scaffold(
      appBar: AppBar(
        title: const Text('Choose devices'),
        actions: [
          TextButton(
            onPressed: rooms == null ? null : () => _save(rooms),
            child: const Text('Save'),
          ),
        ],
      ),
      body: SafeArea(
        child: switch (list) {
          AsyncError(:final error) => _error(error),
          AsyncData(:final value) => _list(rooms!, {
            for (final e in value) e.id: e.state,
          }),
          _ => const Center(child: CircularProgressIndicator()),
        },
      ),
    );
  }

  Widget _error(Object error) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            error is HaApiException
                ? friendlyHaMessage(
                    error,
                    urlKind: classifyHaUrl(
                      ref.read(haConfigProvider).valueOrNull?.baseUrl ?? '',
                    ),
                  )
                : friendlyErrorText(
                    error,
                    context: 'list Home Assistant entities',
                    fallback: 'Could not list your Home Assistant devices.',
                  ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: () => ref.invalidate(haEntityListProvider),
            child: const Text('Try again'),
          ),
        ],
      ),
    ),
  );

  Widget _list(
    Map<String, List<SavedHaEntity>> rooms,
    Map<String, HaEntityState> states,
  ) {
    final needle = _search.trim().toLowerCase();
    bool found(String room, SavedHaEntity e) =>
        '$room ${e.name} ${e.entityId}'.toLowerCase().contains(needle);
    // Flat, so that only the rows on screen are built.
    final rows = <Object>[
      for (final MapEntry(key: room, value: entities) in rooms.entries)
        if (entities.where((e) => found(room, e)).toList() case final shown
            when shown.isNotEmpty) ...[
          room,
          ...shown,
        ],
    ];
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: TextField(
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.search),
              hintText: 'Search by name or room',
              border: OutlineInputBorder(),
            ),
            onChanged: (value) => setState(() => _search = value),
          ),
        ),
        Expanded(
          child: rows.isEmpty
              ? Center(
                  child: Text(
                    needle.isEmpty
                        ? 'Home Assistant has nothing this app can show yet.'
                        : 'Nothing found.',
                  ),
                )
              : ListView.builder(
                  itemCount: rows.length,
                  itemBuilder: (context, i) => switch (rows[i]) {
                    final SavedHaEntity entity => _row(
                      entity,
                      states[entity.entityId],
                    ),
                    final room => Padding(
                      padding: const EdgeInsets.fromLTRB(16, 20, 16, 4),
                      child: SectionHeader(label: '$room'),
                    ),
                  },
                ),
        ),
      ],
    );
  }

  Widget _row(SavedHaEntity entity, HaEntityState? state) {
    final status = state == null ? '' : haStateText(state);
    return CheckboxListTile(
      secondary: Icon(haEntityIcon(entity.entityId)),
      title: Text(entity.name),
      // The id as well: two "Temperature"s are told apart by nothing else.
      subtitle: Text(
        [entity.entityId, if (status.isNotEmpty) status].join(' · '),
      ),
      value: _chosen.contains(entity.entityId),
      onChanged: (chosen) => setState(
        () => chosen!
            ? _chosen.add(entity.entityId)
            : _chosen.remove(entity.entityId),
      ),
    );
  }
}
