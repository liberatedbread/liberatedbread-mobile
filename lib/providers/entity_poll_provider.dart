// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/entity_action_params.dart';
import '../core/hex.dart';
import '../services/spec_codec.dart';
import 'ble_provider.dart';
import 'spec_codec_provider.dart';

/// Sends the request a request/response device needs before it reports a
/// reading ([EntityDto.poll]), once however many tiles asked.
///
/// A spec binds one poll command to many entities: every Gocycle reading
/// names `read_dash_data`, every Humsienk BMS reading `read_battery_info`.
/// Each tile owns its own read loop, so without this a dozen tiles mounting
/// together would each write the same request. One write answers all of
/// them, because they all listen to the one characteristic the reply
/// arrives on.
///
/// Deliberately not a timer. The schema states no poll interval, and what a
/// poll costs differs by device: Blue Connect's powers a pool probe for an
/// eight-second measurement off a battery that cannot be changed. So a poll
/// is sent when a reading opens, when the user asks for a new one, and after
/// a command lands in the same service — never on a clock.
class EntityPollCoordinator {
  EntityPollCoordinator(this._ref);

  final Ref _ref;

  /// A request the same key already sent this recently is the same request.
  /// Long enough to fold a screenful of tiles mounting over a few frames
  /// (and their re-reads after one command) into one write; short enough
  /// that a person tapping refresh twice gets two.
  static const coalesceWindow = Duration(seconds: 1);

  final Map<String, Future<void>> _inFlight = {};
  final Map<String, DateTime> _lastSent = {};

  String _key(String deviceId, EntityActionDto poll) =>
      '$deviceId|${normalizeUuid(poll.serviceUuid)}|'
      '${normalizeUuid(poll.characteristicUuid)}|${poll.commandName}';

  /// Write [poll] to the device, unless the same request is in flight or
  /// went out within [coalesceWindow] — then this completes with that send.
  ///
  /// Throws what the encode or the write threw, to every caller sharing the
  /// send: each tile decides for itself whether a failed request is news.
  Future<void> request({
    required String deviceId,
    required String specYaml,
    required EntityActionDto poll,
  }) {
    final commandName = poll.commandName;
    if (commandName == null) return Future.value();
    final key = _key(deviceId, poll);
    final running = _inFlight[key];
    if (running != null) return running;
    final last = _lastSent[key];
    if (last != null && DateTime.now().difference(last) < coalesceWindow) {
      return Future.value();
    }
    final send = _send(key, deviceId, specYaml, poll, commandName).whenComplete(
      () {
        // In braces: what this returned would be waited for, and it is itself.
        _inFlight.remove(key);
      },
    );
    _inFlight[key] = send;
    return send;
  }

  Future<void> _send(
    String key,
    String deviceId,
    String specYaml,
    EntityActionDto poll,
    String commandName,
  ) async {
    final bytes = await _ref
        .read(specCodecProvider)
        .encodeCommand(
          specYaml: specYaml,
          serviceUuid: poll.serviceUuid,
          charUuid: poll.characteristicUuid,
          commandName: commandName,
          params: poll.withFixed(),
        );
    // Straight to the radio, NOT through writeServiceCommand: that bumps
    // serviceWritesProvider, whose listeners re-read and re-poll — a poll
    // that announced itself as a write would trigger the next poll.
    await _ref
        .read(bleServiceProvider)
        .writeCharacteristic(
          deviceId,
          poll.serviceUuid,
          poll.characteristicUuid,
          bytes.toList(),
        );
    // One that failed was not sent: the next may go at once.
    _lastSent[key] = DateTime.now();
  }
}

final entityPollProvider = Provider<EntityPollCoordinator>(
  EntityPollCoordinator.new,
);
