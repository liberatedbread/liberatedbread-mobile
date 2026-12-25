// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';

import 'package:flutter/foundation.dart';

import '../core/ha_sensor_mapping.dart';
import '../core/ha_url.dart';
import '../core/log.dart';
import '../models/ha_config.dart';
import '../models/ha_sensor.dart';
import 'ha_api_client.dart';
import 'spec_codec.dart';
import '../core/error_text.dart';

/// Observable health of the forwarder, surfaced on the settings screen.
///
/// Records survive disposal as no-ops, and that is load-bearing rather than
/// defensive tidiness. A flush is an in-flight HTTP call; the provider that
/// owns this notifier is disposed whenever its ProviderScope goes away — the
/// user leaving the app, or a screen being torn down — and the flush then
/// finishes afterwards and reports its outcome. `notifyListeners()` on a
/// disposed ChangeNotifier ASSERTS in debug builds, so without this the app
/// throws on teardown for anyone running a debug build, with a stack that
/// names the framework rather than the race. Nothing is lost by dropping the
/// update: there is by definition no listener left to tell.
class HaForwarderStatus extends ChangeNotifier {
  DateTime? _lastSuccess;
  String? _lastError;
  bool _disposed = false;

  DateTime? get lastSuccess => _lastSuccess;
  String? get lastError => _lastError;

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  void _recordSuccess(DateTime at) {
    if (_disposed) return;
    _lastSuccess = at;
    _lastError = null;
    notifyListeners();
  }

  void _recordError(String message) {
    if (_disposed) return;
    _lastError = message;
    notifyListeners();
  }
}

/// Forwards spec-decoded BLE values to Home Assistant as sensor updates.
///
/// This is the app->HA half of companion mode. It sits behind the decoded-
/// value flow (see DecodedValueWidget) and never throws: forwarding is a
/// best-effort side channel that must not break local device control.
/// Webhook calls are serialized on a single queue and coalesced per sensor
/// (latest state wins) with a minimum interval between flushes, so a chatty
/// notify characteristic cannot hammer the HA server.
///
/// An MQTT publisher or a two-way HA->BLE command channel would plug in at
/// this same seam by swapping the [HaApiClient].
class HaSensorForwarder {
  final HaApiClient _api;
  final Future<HaConfig?> Function() _readConfig;
  final Duration _minSendInterval;

  final HaForwarderStatus status = HaForwarderStatus();

  final Map<String, String> _deviceNames = {};

  /// Sensor ids already registered with the webhook in [_cacheWebhookId].
  /// A different webhook (re-registration, new HA instance) invalidates it.
  final Set<String> _registeredIds = {};
  String? _cacheWebhookId;

  final Map<String, HaSensorRegistration> _pendingRegistrations = {};
  final Map<String, HaSensorState> _pendingStates = {};
  Future<void> _queue = Future.value();
  bool _flushScheduled = false;
  DateTime? _lastFlush;

  HaSensorForwarder({
    required this._api,
    required this._readConfig,
    this._minSendInterval = const Duration(seconds: 1),
  });

  /// Remember a device's display name for friendlier HA entity names.
  /// Called once per connection; forwarding works without it (falls back to
  /// the device id).
  void noteDeviceName(String deviceId, String name) {
    _deviceNames[deviceId] = name;
  }

  /// Queue freshly decoded values for forwarding. Safe to call unawaited and
  /// with forwarding unconfigured - it no-ops quietly. The returned future
  /// completes when the values have been flushed (or dropped).
  Future<void> onDecodedValues({
    required String deviceId,
    required CharacteristicDto specChar,
    required List<DecodedValueDto> values,
  }) {
    final readings = values.where(isReading).toList();
    // A frame of nothing else must not spend the interval between sends that
    // the next reading waits out.
    if (readings.isEmpty) return Future.value();
    for (final value in readings) {
      final sensor = mapDecodedValue(
        deviceId: deviceId,
        deviceName: _deviceNames[deviceId] ?? deviceId,
        specChar: specChar,
        value: value,
      );
      // Keep the full registration for every value; the flush decides which
      // ones actually need a register_sensor call against the webhook that
      // is current at that moment.
      _pendingRegistrations[sensor.uniqueId] = sensor;
      _pendingStates[sensor.uniqueId] = sensor.toState();
    }
    return _scheduleFlush();
  }

  /// Completes when all currently queued work has finished (test hook).
  Future<void> get idle => _queue;

  Future<void> _scheduleFlush() {
    if (!_flushScheduled) {
      _flushScheduled = true;
      _queue = _queue.then((_) => _flush());
    }
    return _queue;
  }

  /// Why nothing is being sent, as last logged; null while it is.
  String? _notSendingReason;

  /// Say [reason] once, not once per reading: most people have no Home
  /// Assistant, and the line repeating through the log told them nothing.
  void _sayNotSending(String reason) {
    if (_pendingStates.isEmpty || _notSendingReason == reason) return;
    _notSendingReason = reason;
    Log.ha.debug(reason);
  }

  Future<void> _flush() async {
    try {
      final last = _lastFlush;
      if (last != null) {
        final wait = _minSendInterval - DateTime.now().difference(last);
        if (wait > Duration.zero) await Future<void>.delayed(wait);
      }
      // Values arriving during the wait above ride along in this flush.
      _flushScheduled = false;
      _lastFlush = DateTime.now();

      final config = await _readConfig();
      if (config == null || !config.isRegistered) {
        // Disconnected: whatever was registered belongs to a dead webhook.
        _sayNotSending(
          'Home Assistant is not set up, so readings stay in this app',
        );
        _registeredIds.clear();
        _cacheWebhookId = null;
        _pendingRegistrations.clear();
        _pendingStates.clear();
        return;
      }
      if (_cacheWebhookId != config.webhookId) {
        // New registration or different HA instance since the last flush.
        Log.ha.info('webhook changed; re-registering sensors on this flush');
        _registeredIds.clear();
        _cacheWebhookId = config.webhookId;
      }
      if (!config.enabled) {
        _sayNotSending(
          'sending to Home Assistant is turned off, so readings stay in this '
          'app',
        );
        _pendingRegistrations.clear();
        _pendingStates.clear();
        return;
      }

      _notSendingReason = null;

      final registrations = _pendingRegistrations.values
          .where((s) => !_registeredIds.contains(s.uniqueId))
          .toList();
      _pendingRegistrations.clear();
      final states = List.of(_pendingStates.values);
      _pendingStates.clear();

      // A redundant scheduled flush (pending already drained) has no work -
      // don't record a phantom "update sent" on the status.
      if (registrations.isEmpty && states.isEmpty) return;

      try {
        for (final sensor in registrations) {
          await _api.registerSensor(
            baseUrl: config.baseUrl,
            webhookId: config.webhookId!,
            sensor: sensor,
          );
          _registeredIds.add(sensor.uniqueId);
        }
        if (states.isNotEmpty) {
          final results = await _api.updateSensorStates(
            baseUrl: config.baseUrl,
            webhookId: config.webhookId!,
            states: states,
          );
          // HA forgot a sensor (e.g. device entry re-added): re-register it
          // on the next sighting instead of updating into the void.
          var forgotten = 0;
          for (final result in results) {
            if (!result.success && result.errorCode == 'not_registered') {
              _registeredIds.remove(result.uniqueId);
              forgotten++;
            }
          }
          // Counted, not logged per sensor: one line per flush, not per entity.
          if (forgotten > 0) {
            Log.ha.info(
              '$forgotten sensor(s) unknown to HA; re-registering on '
              'the next reading',
            );
          }
        }
        // Debug, not info: with a chatty notify characteristic this is once per
        // minSendInterval. It is on by default in debug builds, which is the
        // desktop-iteration case, and off from profile builds up.
        Log.ha.debug(
          'flushed ${states.length} state(s), '
          '${registrations.length} new registration(s)',
        );
        status._recordSuccess(DateTime.now());
      } catch (e) {
        // Best-effort recovery: put back what we failed to send so the next
        // flush retries it, rather than silently dropping the reading. This
        // matters most for read-only characteristics read once. We do NOT
        // reschedule here - that would hammer a down server every interval;
        // the next BLE reading (or a manual refresh) drives the retry.
        _requeue(registrations, states);
        Log.ha.warning(
          'flush failed; requeued ${registrations.length} registration(s) '
          'and ${states.length} state(s)',
          error: e,
        );
        // Classified from the address the flush used, so a public or tailnet
        // address is not told "same network? try Tailscale" in the background
        // when the setup form words the same failure for its address.
        status._recordError(
          _statusErrorText(e, urlKind: classifyHaUrl(config.baseUrl)),
        );
      }
    } catch (e) {
      // Failure before any work was captured (config read / interval wait).
      _flushScheduled = false;
      Log.ha.warning('flush aborted before any work was captured', error: e);
      // No config was read, so no address to classify: the generic wording.
      status._recordError(_statusErrorText(e, urlKind: null));
    }
  }

  /// Restore captured work after a failed flush. Newer values that arrived
  /// during the flush already sit in the pending maps and win, so only
  /// entries with no fresher pending value are put back.
  void _requeue(
    List<HaSensorRegistration> registrations,
    List<HaSensorState> states,
  ) {
    for (final sensor in registrations) {
      if (!_registeredIds.contains(sensor.uniqueId)) {
        _pendingRegistrations.putIfAbsent(sensor.uniqueId, () => sensor);
      }
    }
    for (final state in states) {
      _pendingStates.putIfAbsent(state.uniqueId, () => state);
    }
  }
}

/// Text for [HaForwarderStatus.lastError], which the settings screen shows.
///
/// Typed HA failures get the same wording the setup form uses; anything else
/// (a platform channel blowing up, a StateError) gets a generic line, with the
/// real error going to the log — never to the screen.
///
/// [urlKind] classifies the address the failure came from; null when none
/// was read.
String _statusErrorText(Object e, {required HaUrlKind? urlKind}) =>
    e is HaApiException
    ? friendlyHaMessage(e, urlKind: urlKind)
    : friendlyErrorText(
        e,
        context: 'HA forward',
        fallback: 'Could not send the last update to Home Assistant.',
        // File the line under `ha` rather than the `ui` default: this is the
        // background forwarder, not a screen.
        log: Log.ha,
      );
