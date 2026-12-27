// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import '../services/ha_api_client.dart' show HaEntityState;

export '../services/ha_api_client.dart' show HaEntityState;

/// What this app can do with a kind of Home Assistant entity.
///
/// Locks, covers and alarm panels are not here yet, on purpose: they move or
/// open things, and need asking first.
enum HaEntityKind {
  light,

  /// On or off, and nothing more.
  toggle,

  /// Does something when pressed, and has no state of its own.
  press,
  reading,
  onOffReading;

  /// Null for a kind the app does not offer.
  static HaEntityKind? of(String entityId) =>
      switch (entityId.split('.').first) {
        'light' => light,
        'switch' || 'input_boolean' || 'fan' => toggle,
        'button' || 'input_button' || 'scene' || 'script' => press,
        'sensor' => reading,
        'binary_sensor' => onOffReading,
        _ => null,
      };

  bool get isControl => this != reading && this != onOffReading;
}

/// The service that presses [entityId].
String haPressService(String entityId) => switch (entityId.split('.').first) {
  final d && ('button' || 'input_button') => '$d.press',
  final d => '$d.turn_on',
};

/// An entity Home Assistant has, as listed for choosing from.
class HaEntity {
  final HaEntityState state;

  /// The room it is in, or its device is. Null when nobody has said.
  final String? area;

  const HaEntity(this.state, {this.area});

  String get id => state.entityId;
}

/// Whether [light] can be dimmed: it can unless on and off is all it has.
bool haLightDims(HaEntityState light) {
  final modes = light.attributes['supported_color_modes'];
  return modes is List && modes.any((m) => m != 'onoff' && m != 'unknown');
}

/// How bright [light] is, 1 to 100, or null when it is off or does not say.
int? haLightPercent(HaEntityState light) {
  final raw = light.attributes['brightness'];
  if (raw is! num || raw <= 0) return null;
  return (raw * 100 / 255).round().clamp(1, 100);
}

/// Put together what Home Assistant answers from its states and its three
/// registries. Pure, so the joining can be tested without a server.
List<HaEntity> listHaEntities({
  required List<Map<String, dynamic>> states,
  required Object? registry,
  required List<Map<String, dynamic>> devices,
  required List<Map<String, dynamic>> areas,
}) {
  final areaNames = {for (final a in areas) a['area_id']: a['name']};
  final deviceAreas = {for (final d in devices) d['id']: d['area_id']};
  final entries = <Object?, Map<String, dynamic>>{
    if (registry case {'entities': final List<dynamic> list})
      for (final entry in list)
        if (entry is Map<String, dynamic>) entry['ei']: entry,
  };
  final entities = <HaEntity>[];
  for (final json in states) {
    final id = json['entity_id'];
    if (id is! String || HaEntityKind.of(id) == null) continue;
    // Not every entity has an entry: one set up in YAML without a unique id
    // is only among the states, and is as real as the others.
    final entry = entries[id];
    if (entry?['hb'] == true || entry?['ec'] != null) continue;
    final area = areaNames[entry?['ai'] ?? deviceAreas[entry?['di']]];
    entities.add(
      HaEntity(
        HaEntityState.fromJson(json),
        area: area is String ? area : null,
      ),
    );
  }
  return entities;
}

/// [states] after one `subscribe_entities` event. Home Assistant abbreviates
/// these: `a` added, `r` removed, `c` changed; and within an entity `s` its
/// state and `a` its attributes, a change holding `+` what is new and `-` the
/// names of what is gone.
Map<String, HaEntityState> applyEntityEvent(
  Map<String, HaEntityState> states,
  Map<String, dynamic> event,
) {
  final next = Map.of(states);
  if (event['a'] case final Map<String, dynamic> added) {
    for (final MapEntry(key: id, :value) in added.entries) {
      if (value is! Map<String, dynamic>) continue;
      final attributes = value['a'];
      next[id] = HaEntityState(
        entityId: id,
        state: '${value['s'] ?? 'unknown'}',
        attributes: attributes is Map<String, dynamic> ? attributes : const {},
      );
    }
  }
  if (event['r'] case final List<dynamic> removed) removed.forEach(next.remove);
  if (event['c'] case final Map<String, dynamic> changed) {
    for (final MapEntry(key: id, :value) in changed.entries) {
      final old = next[id];
      if (old == null || value is! Map<String, dynamic>) continue;
      final plus = value['+'];
      final minus = value['-'];
      final added = plus is Map ? plus['a'] : null;
      final gone = minus is Map ? minus['a'] : null;
      next[id] = HaEntityState(
        entityId: id,
        state: plus is Map && plus['s'] != null ? '${plus['s']}' : old.state,
        attributes: {
          for (final MapEntry(:key, :value) in old.attributes.entries)
            if (gone is! List || !gone.contains(key)) key: value,
          if (added is Map<String, dynamic>) ...added,
        },
      );
    }
  }
  return next;
}
