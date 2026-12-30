// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:flutter/foundation.dart' show immutable;
import 'package:shared_preferences/shared_preferences.dart';

import '../prefs_json_list.dart';
import 'label_content.dart';

/// A text label the user kept, to print again on any printer.
@immutable
class SavedLabel {
  final String id;

  /// Without its date line: a label printed again carries the day it is
  /// printed, so only [withDate] is kept.
  final LabelContent content;
  final bool withDate;

  const SavedLabel._({
    required this.id,
    required this.content,
    required this.withDate,
  });

  SavedLabel.of(LabelContent content, {required this.withDate, DateTime? now})
    : id = (now ?? DateTime.now()).microsecondsSinceEpoch.toString(),
      content = LabelContent(
        lines: content.copyWith(dateLine: () => null).printedLines,
        size: content.size,
        qrData: content.hasQr ? content.qrData!.trim() : null,
        alongTape: content.alongTape,
      );

  /// Whether printing either gives the same label.
  bool sameAs(SavedLabel other) =>
      other.content == content && other.withDate == withDate;

  /// What it is known by in a list.
  String get title =>
      content.lines.firstOrNull ?? content.qrData ?? "Today's date";

  /// The rest of what is on it.
  String get details => [
    ...content.lines.skip(1),
    if (content.hasQr && content.lines.isNotEmpty) 'QR code',
    if (withDate && (content.lines.isNotEmpty || content.hasQr)) 'date',
  ].join(' · ');

  Map<String, dynamic> toJson() => {
    'id': id,
    'lines': content.lines,
    'size': content.size.name,
    'qr': ?content.qrData,
    'alongTape': content.alongTape,
    'withDate': withDate,
  };

  static SavedLabel? fromJson(Map<String, dynamic> json) {
    final id = jsonNonEmptyString(json['id']);
    final label = LabelContent(
      lines: jsonStringList(json['lines']).take(LabelContent.maxLines).toList(),
      size:
          LabelTextSize.values.asNameMap()[json['size']] ??
          LabelTextSize.medium,
      qrData: jsonNonEmptyString(json['qr']),
      alongTape: json['alongTape'] == true,
    );
    final withDate = json['withDate'] == true;
    if (id == null || (label.isEmpty && !withDate)) return null;
    return SavedLabel._(id: id, content: label, withDate: withDate);
  }
}

/// Keeps [SavedLabel]s on this phone, newest first. Only what the user asked
/// to keep: what is on a label can be personal.
class SavedLabelsStore {
  static const _key = 'saved_labels_v1';
  static const maxLabels = 50;

  final SharedPreferences _prefs;

  const SavedLabelsStore(this._prefs);

  List<SavedLabel> load() =>
      loadPrefsJsonList(_prefs, _key, SavedLabel.fromJson);

  Future<void> save(List<SavedLabel> labels) =>
      savePrefsJsonList(_prefs, _key, labels, (label) => label.toJson());
}
