// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// Tuya's LAN control, with the local key the device's owner supplies. The
// frames and their encryption are Rust's (`protocol::tuya_control`).
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import '../src/rust/api/lan_crypto_api.dart';
import 'lan_session.dart';

/// The transport a Tuya action resolves to: its handler's name.
const kTuyaTransport = 'tuya_lan';

/// Why a write asks first, or null for one that does not.
///
/// The only Tuya device here is a gas alarm. Silencing it, or shortening how
/// long it sounds, takes away the warning people nearby rely on. A write this
/// does not know asks too.
String? tuyaWarning(String commandName) => switch (commandName) {
  'muffle_alarm' =>
    'This silences the alarm that is sounding. It does not make the gas go '
        'away. If you smell gas or do not know why it went off, leave and '
        'call for help from outside.',
  'audible_alarm_off' =>
    'The sensor will stay silent when it finds gas, so nobody nearby is '
        'warned until the sound is turned on again.',
  'set_alarm_duration' =>
    'This changes how long the alarm sounds when the sensor finds gas. A '
        'short time is easy to miss, and at 0 it may not sound at all.',
  'audible_alarm_on' || 'self_test' || 'set_alarm_melody' => null,
  _ => 'This changes how the gas alarm works. Send it only if you are sure.',
};

class TuyaControl extends SocketLanSession {
  /// The device pushes changes; this is how old a reading may get between.
  static const _fresh = Duration(seconds: 10);

  final TuyaSession _session;
  final String _specYaml;
  Map<String, String> _readings = const {};
  bool _ready = false;
  bool _reported = false;
  bool? _accepted;
  DateTime? _asked;

  TuyaControl._(
    Socket socket,
    String host,
    this._session,
    this._specYaml,
    Duration timeout,
  ) : super(socket, host, timeout);

  static const _wrongKey = LanSessionKeyException(
    'The device does not share this local key. Pairing it with its app again '
    'makes a new key.',
  );

  static Future<LanSession> open(
    LanSessionTarget target, {
    int? port,
    Duration timeout = const Duration(seconds: 6),
  }) async {
    final key = target.credentials[tuyaLocalKeyName()] ?? '';
    if (key.isEmpty) {
      throw const LanSessionKeyException('Enter the local key first.');
    }
    final id = target.txt['gwId'] ?? '';
    final version = target.txt['version'] ?? '';
    if (id.isEmpty || version.isEmpty) {
      throw const LanSessionException(
        'This app does not know the device\'s Tuya id yet. Scan for devices '
        'on the same network and open it from there.',
      );
    }
    final TuyaSession session;
    try {
      session = await TuyaSession.open(
        specYaml: target.specYaml,
        version: version,
        deviceId: id,
        localKey: key,
      );
    } catch (e) {
      throw lanSessionFailure(e, target.host);
    }
    // The session closes it.
    // ignore: close_sinks
    final Socket socket;
    try {
      socket = await Socket.connect(
        target.host,
        port ?? tuyaControlPort(),
        timeout: timeout,
      );
    } catch (e) {
      session.dispose();
      throw lanSessionFailure(e, target.host);
    }
    final control = TuyaControl._(
      socket,
      target.host,
      session,
      target.specYaml,
      timeout,
    );
    try {
      control._take(session.start());
      if (!await control.waitFor(() => control._ready)) {
        throw const LanSessionException('The device did not answer.');
      }
    } catch (_) {
      await control.close();
      rethrow;
    }
    return control;
  }

  /// A Tuya device answers what it cannot decrypt by hanging up.
  @override
  LanSessionException get closedEarly => _readings.isEmpty
      ? const LanSessionKeyException(
          'The device closed the connection. The local key may be wrong, or '
          'another app may be connected to it.',
        )
      : super.closedEarly;

  @override
  void onData(Uint8List data) => _take(_session.receive(data: data));

  void _take(TuyaStepDto step) {
    if (step.wrongKey) {
      finish(_wrongKey);
      return;
    }
    write(step.send);
    _ready = step.ready;
    _readings = step.readings;
    _reported |= step.reported;
    _accepted = step.accepted ?? _accepted;
  }

  @override
  Future<Map<String, String>> state() => inTurn(() async {
    final asked = _asked;
    if (asked != null && DateTime.now().difference(asked) < _fresh) {
      if (isOpen) return _readings;
    }
    if (!isOpen) await waitFor(() => false);
    _reported = false;
    write(_session.query());
    if (!await waitFor(() => _reported)) {
      throw const LanSessionException('The device did not answer.');
    }
    _asked = DateTime.now();
    return _readings;
  });

  @override
  Future<void> send(String commandName, Map<String, String> values) =>
      inTurn(() async {
        if (!isOpen) await waitFor(() => false);
        final Uint8List frame;
        try {
          frame = await _session.control(
            specYaml: _specYaml,
            commandName: commandName,
            values: values,
          );
        } catch (e) {
          throw lanSessionFailure(e, host);
        }
        _accepted = null;
        // What was read before says nothing about what this does.
        _asked = null;
        write(frame);
        if (!await waitFor(() => _accepted != null)) {
          throw const LanSessionException(
            'The device did not say whether it took that. Check it before '
            'relying on it.',
          );
        }
        if (_accepted == false) {
          throw const LanSessionException('The device refused that.');
        }
      });

  @override
  void released() => _session.dispose();
}
