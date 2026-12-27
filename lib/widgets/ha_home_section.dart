// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/ha_url.dart';
import '../providers/ha_home_provider.dart';
import '../providers/ha_provider.dart';
import '../screens/ha_entity_picker_screen.dart';
import '../services/ha_api_client.dart';
import 'device_list_tile.dart' show SectionHeader;
import 'ha_entity_card.dart';

/// The Home Assistant part of the Saved tab: what the user chose, and the way
/// to choose. Only to be shown once Home Assistant is set up.
class HaHomeSection extends ConsumerWidget {
  const HaHomeSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final saved = ref.watch(savedHaEntitiesProvider);
    final home = ref.watch(haHomeProvider);
    if (home == null) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    final error = home.error;
    final urlKind = classifyHaUrl(
      ref.watch(haConfigProvider).valueOrNull?.baseUrl ?? '',
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: SectionHeader(
                label: 'Home Assistant',
                count: saved.isEmpty ? null : saved.length,
              ),
            ),
            TextButton(
              onPressed: () => HaEntityPickerScreen.open(context),
              child: const Text('Choose'),
            ),
          ],
        ),
        const SizedBox(height: 4),
        if (saved.isEmpty)
          Text(
            'Choose lights, switches and more from your Home Assistant to '
            'control them here.',
            style: TextStyle(color: scheme.onSurfaceVariant),
          ),
        if (error != null) ...[
          Row(
            children: [
              Icon(Icons.cloud_off_outlined, color: scheme.error),
              const SizedBox(width: 12),
              Expanded(child: Text(friendlyHaMessage(error, urlKind: urlKind))),
              TextButton(onPressed: home.retryNow, child: const Text('Retry')),
            ],
          ),
          const SizedBox(height: 8),
        ],
        for (final entity in saved) ...[
          HaEntityCard(
            key: ValueKey(entity.entityId),
            saved: entity,
            state: home.states[entity.entityId],
            live: home.live,
            urlKind: urlKind,
            onCall: (service, {data = const {}}) =>
                home.call(entity.entityId, service, data: data),
          ),
          const SizedBox(height: 10),
        ],
        const SizedBox(height: 10),
      ],
    );
  }
}
