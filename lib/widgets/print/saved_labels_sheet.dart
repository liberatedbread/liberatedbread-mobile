// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers/saved_labels_provider.dart';
import '../../services/print/saved_labels_store.dart';
import '../confirm_dialog.dart';

/// The labels kept on this phone, to pick one from, and [current] to keep
/// with them; null when there is nothing on it to keep.
Future<SavedLabel?> showSavedLabels(
  BuildContext context, {
  required SavedLabel? current,
}) => showModalBottomSheet<SavedLabel>(
  context: context,
  showDragHandle: true,
  isScrollControlled: true,
  builder: (_) => _SavedLabelsSheet(current: current),
);

class _SavedLabelsSheet extends ConsumerWidget {
  final SavedLabel? current;

  const _SavedLabelsSheet({required this.current});

  Future<void> _delete(
    BuildContext context,
    WidgetRef ref,
    SavedLabel label,
  ) async {
    final labels = ref.read(savedLabelsProvider.notifier);
    final confirmed = await confirmAction(
      context,
      title: 'Delete this label?',
      message: label.title,
      confirmLabel: 'Delete',
    );
    if (confirmed) await labels.remove(label.id);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final labels = ref.watch(savedLabelsProvider);
    final label = current;
    final kept = label != null && labels.any(label.sameAs);
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.75,
        ),
        child: ListView(
          shrinkWrap: true,
          children: [
            ListTile(
              leading: const Icon(Icons.bookmark_add_outlined),
              title: Text(kept ? 'This label is saved' : 'Save this label'),
              subtitle: label == null
                  ? const Text(
                      'Type something on it first. Photos are not kept.',
                    )
                  : null,
              enabled: label != null && !kept,
              onTap: () =>
                  unawaited(ref.read(savedLabelsProvider.notifier).add(label!)),
            ),
            const Divider(height: 1),
            if (labels.isEmpty)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Text('No saved labels yet.'),
              ),
            for (final saved in labels)
              ListTile(
                title: Text(
                  saved.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: saved.details.isEmpty
                    ? null
                    : Text(
                        saved.details,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                trailing: IconButton(
                  tooltip: 'Delete ${saved.title}',
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () => unawaited(_delete(context, ref, saved)),
                ),
                onTap: () => Navigator.of(context).pop(saved),
              ),
          ],
        ),
      ),
    );
  }
}
