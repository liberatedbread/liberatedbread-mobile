// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import '../src/rust/api/device_api.dart';
import 'hex.dart';

/// What a resolved BLE action sends besides what the user chose.
///
/// A spec can bind a role to a command WITH values — the Lumalou's night
/// light turns on as `{command: set_light_color, values: {color: 0}}` — and
/// Rust resolves the role only because those values fill the command's blanks.
/// Every sender of an [EntityActionDto] goes through [withFixed]; one that
/// forgot would send a command missing a parameter, which the encoder refuses
/// rather than guessing at.
extension EntityActionParams on EntityActionDto {
  /// [userValues] with the values the spec binds this role to on top. The
  /// spec's win a collision: they are what the binding means.
  Map<String, double> withFixed([Map<String, double> userValues = const {}]) =>
      fixedParams.isEmpty ? userValues : {...userValues, ...fixedParams};
}

/// The command [action] sends, as [spec] declares it. Null when there is no
/// spec to hand or it does not name the command.
CommandDto? commandOfAction(DeviceSpecDto? spec, EntityActionDto action) {
  final service = normalizeUuid(action.serviceUuid);
  final characteristic = normalizeUuid(action.characteristicUuid);
  for (final s in spec?.services ?? const <ServiceDto>[]) {
    if (normalizeUuid(s.uuid) != service) continue;
    for (final c in s.characteristics) {
      if (normalizeUuid(c.uuid) != characteristic) continue;
      for (final command in c.commands) {
        if (command.name == action.commandName) return command;
      }
    }
  }
  return null;
}
