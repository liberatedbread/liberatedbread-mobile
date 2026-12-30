// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/providers/saved_device_provider.dart';
import 'package:liberated_bread_mobile/providers/saved_labels_provider.dart';
import 'package:liberated_bread_mobile/services/print/label_content.dart';
import 'package:liberated_bread_mobile/services/print/saved_labels_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/container.dart';

void main() {
  test('a label comes back as it was, but for the day', () async {
    SharedPreferences.setMockInitialValues({});
    final store = SavedLabelsStore(await SharedPreferences.getInstance());
    final label = SavedLabel.of(
      const LabelContent(
        lines: ['Oats ', '', 'Jar 2'],
        size: LabelTextSize.large,
        qrData: 'https://example.com',
        alongTape: true,
        dateLine: '30 Jul 2026',
      ),
      withDate: true,
    );
    await store.save([label]);
    final back = store.load().single;
    expect(back.sameAs(label), isTrue);
    expect(back.id, label.id);
    expect(back.content.lines, ['Oats', 'Jar 2']);
    expect(back.content.dateLine, isNull);
    expect(back.withDate, isTrue);
  });

  test('an entry that says nothing costs only itself', () async {
    SharedPreferences.setMockInitialValues({
      'saved_labels_v1': jsonEncode([
        {'id': '1'},
        {
          'lines': ['no id'],
        },
        'nonsense',
        {
          'id': '2',
          'lines': ['Rye'],
          'size': 'huge',
        },
      ]),
    });
    final store = SavedLabelsStore(await SharedPreferences.getInstance());
    expect(store.load().single.title, 'Rye');
    expect(store.load().single.content.size, LabelTextSize.medium);
  });

  test('the newest come first, and the oldest make way', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final container = testContainer([
      sharedPreferencesProvider.overrideWithValue(prefs),
    ]);
    final labels = container.read(savedLabelsProvider.notifier);
    for (var i = 0; i <= SavedLabelsStore.maxLabels; i++) {
      await labels.add(
        SavedLabel.of(
          LabelContent(lines: ['Jar $i']),
          withDate: false,
          now: DateTime(2026).add(Duration(days: i)),
        ),
      );
    }
    final kept = SavedLabelsStore(prefs).load();
    expect(kept, hasLength(SavedLabelsStore.maxLabels));
    expect(kept.first.title, 'Jar ${SavedLabelsStore.maxLabels}');
    expect(kept.last.title, 'Jar 1');
  });
}
