// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/print/saved_labels_store.dart';
import 'saved_device_provider.dart' show sharedPreferencesProvider;

/// The labels the user kept, newest first.
final savedLabelsProvider =
    NotifierProvider<SavedLabelsNotifier, List<SavedLabel>>(
      SavedLabelsNotifier.new,
    );

class SavedLabelsNotifier extends Notifier<List<SavedLabel>> {
  SavedLabelsStore get _store =>
      SavedLabelsStore(ref.read(sharedPreferencesProvider));

  @override
  List<SavedLabel> build() =>
      SavedLabelsStore(ref.watch(sharedPreferencesProvider)).load();

  /// Keep [label]; past the most there may be, the oldest goes.
  Future<void> add(SavedLabel label) {
    state = [label, ...state].take(SavedLabelsStore.maxLabels).toList();
    return _store.save(state);
  }

  Future<void> remove(String id) {
    state = [
      for (final label in state)
        if (label.id != id) label,
    ];
    return _store.save(state);
  }
}
