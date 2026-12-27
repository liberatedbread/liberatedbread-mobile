// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:shared_preferences/shared_preferences.dart';

import 'prefs_json_list.dart';

/// A Home Assistant entity the user chose to have in this app.
///
/// The name and room are what they were when it was chosen, for showing before
/// Home Assistant answers and when it does not.
class SavedHaEntity {
  final String entityId;
  final String name;
  final String? area;

  const SavedHaEntity({required this.entityId, required this.name, this.area});

  Map<String, dynamic> toJson() => {
    'entityId': entityId,
    'name': name,
    if (area != null) 'area': area,
  };

  /// Null for a record that cannot be read, so it costs only itself.
  static SavedHaEntity? fromJson(Map<String, dynamic> json) {
    final id = json['entityId'];
    final name = json['name'];
    final area = json['area'];
    if (id is! String || !id.contains('.') || name is! String) return null;
    return SavedHaEntity(
      entityId: id,
      name: name,
      area: area is String ? area : null,
    );
  }
}

class SavedHaEntityStore {
  static const _key = 'saved_ha_entities_v1';
  final SharedPreferences _prefs;

  const SavedHaEntityStore(this._prefs);

  List<SavedHaEntity> load() =>
      loadPrefsJsonList(_prefs, _key, SavedHaEntity.fromJson);

  Future<void> save(List<SavedHaEntity> entities) =>
      savePrefsJsonList(_prefs, _key, entities, (e) => e.toJson());
}
