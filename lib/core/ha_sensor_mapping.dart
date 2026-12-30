// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0

// Pure mapping from spec-decoded BLE values to Home Assistant sensor
// definitions. Kept free of I/O so it can be unit-tested exhaustively.

import '../models/ha_sensor.dart';
import '../services/spec_codec.dart';
import 'decoded_number.dart';
import 'unit_display.dart';
import 'value_format.dart';

/// Stable Home Assistant `unique_id` for one decoded field of one
/// characteristic on one device. The characteristic UUID is included so the
/// same field name on two characteristics never collides.
///
/// The `ogiot_` prefix is the stable key for already-registered HA entities:
/// renaming it would orphan every existing sensor, so it is deliberately kept
/// through the rebrand.
String haUniqueId(String deviceId, String charUuid, String fieldName) {
  return 'ogiot_${_sanitize(deviceId)}_${_shortUuid(charUuid)}'
      '_${_sanitize(fieldName)}';
}

/// Names for part of a packet rather than for anything the device measures or
/// does: its framing and checksum, bytes nobody has put a meaning to, and what
/// a key exchange passes.
///
/// A spec lays out every byte of a frame and says only in prose which of them
/// are a reading, so this goes by the name, until specs can mark such a field
/// themselves. It leaves a name alone that a reading could go by: a part it
/// misses is one dull entity in Home Assistant, a reading it caught would
/// never get there.
final RegExp _packetField = RegExp(
  [
    // One word says it, wherever it stands: "opcode_echo", "unknown_15".
    r'(?:^|_)(?:checksum|cmd|crc|dummy|filler|header|magic|marker|nonce|'
        r'opcode|padding|preamble|reserved|rfu|terminator|trailing|unknown|'
        r'unused)\d*(?:_|$)',
    // Two together do: "payload_length", where "blind_length" is a reading.
    r'(?:^|_)(?:command|data|frame|inner|message|outer|packet|payload|raw|'
        r'record|reply|request|response)_(?:command|counter|flags?|id|index|'
        r'kind|length|size|type|version)(?:_|$)',
    r'(?:^|_)(?:(?:private|public|session|shared|validation)_key|'
        r'(?:device|session)_salt|seed)$',
    r'^(?:body_length|challenge|command|prefix|seq(?:uence)?(?:_number)?|'
        r'signature|start_of_frame|sub_type|type|type_length|u?dsk)$',
  ].join('|'),
);

/// Whether [value] is something the device measures or does, and so worth an
/// entity in Home Assistant, rather than part of the packet it came in.
///
/// A unit settles it whatever the name: nobody gives padding a voltage. Bytes
/// are the exception, being what a frame's own length is counted in.
bool isReading(DecodedValueDto value) {
  final unit = value.unit;
  if (unit != null && unit.isNotEmpty && unit != 'bytes') return true;
  return !_packetField.hasMatch(value.name.toLowerCase());
}

/// Units Home Assistant accepts for each numeric device class it is worth
/// claiming, keyed by the class.
///
/// HA validates this pairing and rejects the registration outright when it
/// does not hold, so a class is only ever claimed once the spec has supplied a
/// unit from the matching set. That is the whole reason this table exists
/// rather than a hardcoded unit per class: the unit is the spec's to state.
const Map<String, Set<String>> _deviceClassUnits = {
  'battery': {'%'},
  'humidity': {'%'},
  'temperature': {'°C', '°F', 'K'},
  'illuminance': {'lx'},
  'pressure': {'hPa', 'Pa', 'kPa', 'bar', 'mbar', 'psi'},
  'atmospheric_pressure': {'hPa', 'Pa', 'kPa', 'mbar'},
  'power': {'W', 'kW'},
  'energy': {'Wh', 'kWh'},
  'voltage': {'V', 'mV'},
  'current': {'A', 'mA'},
  'signal_strength': {'dB', 'dBm'},
};

/// Units of what goes up and down, for which an hourly average, low and high
/// mean something. Home Assistant keeps statistics only on request, and keeps
/// them for good, so what might be a running total (energy, distance, volume)
/// is left out: nothing in a spec says yet which of those a field is.
final Set<String> _measurementUnits = {
  for (final MapEntry(:key, :value) in _deviceClassUnits.entries)
    if (key != 'energy') ...value,
  'rpm',
  'ppm',
  'bpm',
};

/// Spellings HA needs beyond the display ones.
///
/// Specs write temperature units as `C`, `°C` and `degC` across the
/// catalogue; HA only knows the middle one. The shared spellings live in
/// [displayUnit]'s table so the card and the HA registration cannot drift
/// apart; only what a reader should see verbatim but HA must not stays here
/// (`k` is not unambiguous enough to rewrite on a card).
const Map<String, String> _haOnlyAliases = {'k': 'K'};

/// [unit] in the spelling Home Assistant expects, or null when the spec gave
/// none.
String? normalizeHaUnit(String? unit) {
  final shown = displayUnit(unit);
  if (shown == null) return null;
  return _haOnlyAliases[shown.toLowerCase()] ?? shown;
}

/// Units that are safe to assume when a spec names none.
///
/// Only where the quantity fixes the unit: a field called `battery_percent`
/// is a percentage whatever the spec forgot to say, and most of the catalogue
/// forgets — 69 of 92 bundled format fields carry no `unit` at all.
/// Temperature is deliberately absent: °C and °F are both ordinary answers,
/// so assuming either would be inventing the one number HA records forever.
const Map<String, String> _conventionalUnits = {
  'battery': '%',
  'humidity': '%',
};

/// The device class and unit to register a field under.
///
/// Two things resolved together because HA validates them as a pair and drops
/// the entity when they disagree. The class is inferred from the field name —
/// the spec's `format:` block has no device-class vocabulary of its own — but
/// the UNIT is the spec's to state: a declared `unit` always wins, and is
/// what decides whether the inferred class survives.
///
/// So a field named `battery_voltage` declaring `unit: "mV"` registers as a
/// plain sensor reading millivolts rather than as a battery percentage, and a
/// temperature field finally gets its `temperature` class now that specs
/// carry `unit: "°C"` — which the previous name-only mapping could not do,
/// because it had nothing but the name to go on.
({String? deviceClass, String? unit}) haClassAndUnit(
  String fieldName,
  String? specUnit,
) {
  final declared = normalizeHaUnit(specUnit);
  final lower = fieldName.toLowerCase();
  final guess = switch (lower) {
    _ when lower.contains('battery') => 'battery',
    _ when lower.contains('humid') => 'humidity',
    _ when lower.contains('temp') => 'temperature',
    _ when lower.contains('lux') || lower.contains('illumin') => 'illuminance',
    _ when lower.contains('pressure') => 'pressure',
    _ => null,
  };
  if (guess == null) return (deviceClass: null, unit: declared);
  final unit = declared ?? _conventionalUnits[guess];
  final accepted = _deviceClassUnits[guess]?.contains(unit) ?? false;
  // A unit the class does not accept keeps the unit and drops the class: the
  // spec knows what it measured, the name only guessed what it was.
  return (deviceClass: accepted ? guess : null, unit: unit);
}

/// Map one decoded value to the sensor definition to register/update in HA.
///
/// The state sent is the DECODED value — `raw * scale + value_offset`, or the
/// `values:` code-table name for an enumerated field — not the wire integer.
/// A device-reported status sends an unknown state and a `status` attribute,
/// preserving the measurement's registration while no number is available.
/// Forwarding the raw byte put centidegrees and half-degree-offset counts into
/// Home Assistant's long-term statistics, where they are permanent: a reading
/// this app renders as 23.5 °C was recorded as 2350.
HaSensorRegistration mapDecodedValue({
  required String deviceId,
  required String deviceName,
  required CharacteristicDto specChar,
  required DecodedValueDto value,
}) {
  final fieldName = value.name.toLowerCase();
  final isBinary = value.boolValue != null || value.valueType == 'bool';
  final decoded = decodedNumberOf(value);

  // An enumerated field's state is its name, not its code: HA charts and
  // automations key on the state string, and "5" means nothing there either.
  final label = value.valueLabel;
  final status = !isBinary && decoded == null ? label : null;

  // Three state shapes take neither a numeric device class nor a unit:
  //  - a bool and an enumerated name are not measurements, and HA rejects
  //    both on those state types;
  //  - a field whose `unit_source` is `device_setting` HAS a unit, but not
  //    one anybody here can name — the same raw number is °C or °F depending
  //    on how the device is configured. It is dropped outright rather than
  //    routed through the conventional-unit fallback, which would otherwise
  //    quietly re-invent the thing this case exists to refuse.
  // A status temporarily replaces a measurement without changing the field's
  // declared identity. Its class and unit therefore survive a numeric →
  // disconnected → numeric sequence, including a disconnected-first one.
  final measured =
      !isBinary &&
      (status != null || (label == null && decoded != null)) &&
      !unitFollowsDeviceSetting(value);
  final resolved = measured
      ? haClassAndUnit(fieldName, value.unit)
      : (deviceClass: null, unit: null);
  final unit = resolved.unit;
  final deviceClass = resolved.deviceClass;

  var icon = 'mdi:bluetooth';
  if (deviceClass == 'battery' || fieldName.contains('battery')) {
    icon = 'mdi:battery';
  } else if (deviceClass == 'humidity' || fieldName.contains('humid')) {
    icon = 'mdi:water-percent';
  } else if (deviceClass == 'temperature' || fieldName.contains('temp')) {
    icon = 'mdi:thermometer';
  } else if (fieldName.contains('power') || fieldName.contains('brightness')) {
    icon = 'mdi:lightbulb';
  }

  final Object? state;
  if (isBinary) {
    state = value.boolValue ?? false;
  } else if (status != null) {
    state = null;
  } else if (label != null) {
    state = label;
  } else if (decoded != null) {
    state = _haNumber(decoded, value);
  } else {
    state = value.stringValue ?? value.display;
  }

  return HaSensorRegistration(
    uniqueId: haUniqueId(deviceId, specChar.uuid, value.name),
    name:
        '$deviceName ${humanizeName(specChar.name)} '
        '${humanizeName(value.name)}',
    type: isBinary ? 'binary_sensor' : 'sensor',
    state: state,
    deviceClass: deviceClass,
    unitOfMeasurement: unit,
    stateClass: _measurementUnits.contains(unit) ? 'measurement' : null,
    entityCategory: deviceClass == 'battery' ? 'diagnostic' : null,
    icon: icon,
    // Empty attributes on the next numeric reading clear a previous status.
    attributes: {'status': ?status},
  );
}

/// [decoded] as the narrowest JSON number that still says what the transform
/// produced.
///
/// An untransformed integer field stays an `int`, exactly as before — the
/// common case, and `85` reads better than `85.0` in HA. A reading with
/// decimals sends a double rounded to the places it actually carries, so float
/// error in `raw * 0.1` does not reach the server as 23.000000000000004.
///
/// The places are the ones Rust rendered [DecodedValueDto.decodedText] at, not
/// re-derived here from `scale`/`valueOffset`: the transform alone cannot see
/// a float32 field, whose fraction is on the wire rather than in the scale.
/// Re-deriving it sent the Hot Wheels portal's bare-float 0.1446 m/s to HA as
/// 0. Only a DTO built without the field's semantics in hand carries no
/// decimals, and only that falls back to the transform's.
///
/// Null, which Home Assistant shows as unknown, for a NaN or an infinity: a
/// float32 field can hold either, and JSON can carry neither.
num? _haNumber(double decoded, DecodedValueDto value) {
  if (!decoded.isFinite) return null;
  final decimals =
      value.decimals ??
      decimalsForTransform(scale: value.scale, valueOffset: value.valueOffset);
  if (decimals == 0) return decoded.round();
  return double.parse(decoded.toStringAsFixed(decimals));
}

String _sanitize(String raw) =>
    raw.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '_');

/// The 4-hex assigned number for Bluetooth-base UUIDs
/// (`0000xxxx-0000-1000-8000-00805f9b34fb`), else the first 8 hex chars.
/// One of several of a UUID keeps its number: `2a56_1`.
String _shortUuid(String uuid) {
  if (uuid.split('#') case [final uuid, final instance]) {
    return '${_shortUuid(uuid)}_$instance';
  }
  final hex = uuid.toLowerCase().replaceAll('-', '');
  if (hex.length == 32 &&
      hex.startsWith('0000') &&
      hex.endsWith('00001000800000805f9b34fb')) {
    return hex.substring(4, 8);
  }
  return hex.length >= 8 ? hex.substring(0, 8) : hex;
}
