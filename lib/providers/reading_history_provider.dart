// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/reading_history_store.dart';
import 'saved_device_provider.dart' show sharedPreferencesProvider;

/// Where measurements are kept, or null when preferences are not wired in
/// this scope: readings then last as long as the screen does.
final readingHistoryStoreProvider = Provider<ReadingHistoryStore?>((ref) {
  try {
    return ReadingHistoryStore(ref.watch(sharedPreferencesProvider));
  } on Object {
    return null;
  }
});

/// One device's measurements, newest first.
final readingHistoryProvider = NotifierProvider.autoDispose
    .family<ReadingHistoryNotifier, List<SavedReading>, String>(
      ReadingHistoryNotifier.new,
    );

class ReadingHistoryNotifier
    extends AutoDisposeFamilyNotifier<List<SavedReading>, String> {
  @override
  List<SavedReading> build(String arg) =>
      ref.watch(readingHistoryStoreProvider)?.load(arg) ?? const [];

  void add(SavedReading reading) {
    state = [reading, ...state].take(ReadingHistoryStore.maxReadings).toList();
    unawaited(ref.read(readingHistoryStoreProvider)?.save(arg, state));
  }

  void clear() {
    state = const [];
    unawaited(ref.read(readingHistoryStoreProvider)?.clear(arg));
  }
}
