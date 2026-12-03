// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';

import '../core/log.dart';
import 'ha_api_client.dart';
import 'ha_roomba_client.dart';
import 'rest980_client.dart';
import 'roomba_control_service.dart';
import 'roomba_credential_store.dart';
import 'spec_codec.dart';

/// The commands a single control actually has to send.
///
/// Almost always one. `dock` is the exception: the robot accepts it only from a
/// paused or stopped state, so a Dock button pressed mid-clean — the moment
/// somebody most wants it — does nothing at all. The spec's own `dock`
/// description says as much: "a consumer offering one 'send home' button sends
/// stop then dock."
///
/// A pure function rather than a branch inside either controller, because both
/// transports owe the same behaviour and a rule implemented twice is a rule
/// that will eventually be implemented once.
List<String> roombaCommandSequence(String commandName) =>
    commandName == 'dock' ? const ['stop', 'dock'] : [commandName];

/// The pause between the steps of a [roombaCommandSequence].
///
/// A `dock` sent the instant after `stop` can reach a robot that has not
/// finished stopping, which drops it for the same reason it drops a `dock`
/// mid-clean. Home Assistant's Roomba integration waits a second between its
/// pause and its dock for this; one second here too.
const roombaStepGap = Duration(seconds: 1);

/// Send [commandName]'s steps through [send], [gap] apart.
Future<void> sendRoombaSequence(
  String commandName,
  Future<void> Function(String step) send, {
  Duration gap = roombaStepGap,
}) async {
  final steps = roombaCommandSequence(commandName);
  for (var i = 0; i < steps.length; i++) {
    if (i > 0 && gap > Duration.zero) await Future<void>.delayed(gap);
    await send(steps[i]);
  }
}

/// How the app talks to a robot: straight at it, or through a rest980 server.
///
/// # Why there are two
///
/// The direct path is the default and needs nothing but the app. It talks the
/// robot's own MQTT-over-TLS protocol — koalazak/dorita980's work, transcribed
/// into this repo's spec and Rust codec.
///
/// [rest980](https://github.com/koalazak/rest980) is dorita980's own HTTP
/// wrapper, by the same author. Pointing the app at one means dorita980 itself
/// is doing the talking, which is the right answer in two cases:
///
///   * **More than one thing wants the robot.** It serves ONE local client at
///     a time and a new connection evicts the old, so an app and a Home
///     Assistant both talking directly fight over the slot. One rest980
///     holding the connection, with everything else speaking HTTP to it, is
///     the fix rather than a workaround.
///   * **Old firmware.** Some robots only offer the `AES128-SHA256` cipher,
///     which the phone's TLS stack retired and gives no way to request — so
///     the direct path cannot reach them at all. Node can select it, so
///     rest980 running on a computer can.
///
/// Both implementations hand back state as the same flattened dotted paths
/// (`state.reported.batPct`), because both run the reply through the same Rust
/// codec. The control screen cannot tell them apart, and that is the point:
/// one set of entities, one renderer, two transports underneath.
abstract class RoombaController {
  /// Open whatever the transport needs open. Idempotent.
  Future<void> connect();

  /// Send one of the spec's commands by name (`clean`, `dock`, …).
  Future<void> sendCommand(String commandName);

  /// State as it arrives, flattened to the paths the spec's entities bind to.
  Stream<Map<String, String>> get state;

  /// Whether this transport can send [commandName] at all.
  ///
  /// Exists because rest980 publishes no endpoint for `find`: the robot can
  /// beep, but that server offers no way to ask. A control surface that drew
  /// the button anyway would be promising something it cannot do, so the
  /// screen asks first and hides what is unsupported.
  bool supports(String commandName);

  /// Release the robot. Not optional on the direct path — see the class doc.
  Future<void> close();
}

/// The default: the app talks the robot's own protocol.
class DirectRoombaController implements RoombaController {
  final RoombaMqttClient _client;
  final String _specYaml;
  final String _host;
  final RoombaCredentials _credentials;
  final Duration _stepGap;

  DirectRoombaController({
    required this._client,
    required this._specYaml,
    required this._host,
    required this._credentials,
    this._stepGap = roombaStepGap,
  });

  @override
  Future<void> connect() => _client.connect(_host, _credentials);

  /// Reconnects first when the robot has dropped us. It serves one local
  /// client and hangs up on this one whenever the iRobot app or Home
  /// Assistant takes the slot, and before this every button press after
  /// that failed with "Not connected" until the user refreshed by hand.
  @override
  Future<void> sendCommand(String commandName) async {
    if (!_client.isConnected) await _client.connect(_host, _credentials);
    await sendRoombaSequence(
      commandName,
      (step) => _client.sendCommand(specYaml: _specYaml, commandName: step),
      gap: _stepGap,
    );
  }

  @override
  Stream<Map<String, String>> get state => _client.state;

  /// Everything the spec declares. The robot's own protocol is the whole
  /// surface, so there is nothing to gate.
  @override
  bool supports(String commandName) => true;

  @override
  Future<void> close() => _client.close();
}

/// The optional path: dorita980 does the talking, over rest980's HTTP API.
class Rest980Controller implements RoombaController {
  final Rest980Client _client;
  final String _baseUrl;

  /// rest980 holds the robot connection and answers questions about it, so
  /// state is polled rather than pushed. Two seconds is what the mission
  /// display needs to feel live without hammering someone's Raspberry Pi.
  static const pollInterval = Duration(seconds: 2);

  final _state = StreamController<Map<String, String>>.broadcast();
  Timer? _poll;

  final Duration _stepGap;

  Rest980Controller({
    required this._client,
    required this._baseUrl,
    this._stepGap = roombaStepGap,
  });

  /// Set by [close]. Checked again AFTER the seed read in [connect], because
  /// that read can take up to the client's timeout and the device screen
  /// closes on dispose without waiting for connect to finish: close() found
  /// no timer to cancel, connect() resumed and installed one, and the poll
  /// ran every two seconds for the life of the process.
  bool _closed = false;

  @override
  Future<void> connect() async {
    if (_poll != null || _closed) return;
    // Poll once up front so the screen has state before the first tick, then
    // settle into the interval.
    await _readState();
    if (_closed) return;
    _poll = Timer.periodic(pollInterval, (_) => unawaited(_readState()));
  }

  /// True while a poll is on the wire. rest980 in front of a busy robot can
  /// answer slower than the interval, and an unguarded `Timer.periodic`
  /// then stacks requests until the slowest one decides the state — each
  /// tick queueing another, none of them cancelled.
  bool _reading = false;

  Future<void> _readState() async {
    if (_reading) return;
    _reading = true;
    try {
      final fields = await _client.state(_baseUrl);
      if (fields.isNotEmpty && !_state.isClosed) _state.add(fields);
    } catch (e) {
      // A poll failure is worth surfacing — a rest980 that has stopped
      // answering looks exactly like a robot that has stopped reporting, and
      // the fix is different.
      if (!_state.isClosed) _state.addError(e);
    } finally {
      _reading = false;
    }
  }

  @override
  Future<void> sendCommand(String commandName) async {
    await sendRoombaSequence(
      commandName,
      (step) => _client.action(_baseUrl, step),
      gap: _stepGap,
    );
  }

  @override
  Stream<Map<String, String>> get state => _state.stream;

  @override
  bool supports(String commandName) => Rest980Client.supports(commandName);

  @override
  /// Stop polling and close the stream. Terminal: the interface offers only
  /// `close`, and every caller treats it as the end of the controller —
  /// the device screen closes on dispose and builds a fresh controller to
  /// reconnect. Leaving the broadcast stream open here (the old split
  /// between `close` and `dispose`) meant it never closed at all, because
  /// nothing ever called `dispose`.
  Future<void> close() async {
    _closed = true;
    _poll?.cancel();
    _poll = null;
    if (!_state.isClosed) await _state.close();
  }

  /// Retained as the name a `StreamController`-shaped object is expected to
  /// answer to; [close] is the whole of it.
  Future<void> dispose() async {
    await close();
  }
}

/// The recommended path: Home Assistant holds the robot, the app asks HA.
///
/// Nothing here talks to the robot. That is the entire point — HA already has
/// the one local connection the robot allows, and a second contender for that
/// slot is what locks people out of their own app.
class HaRoombaController implements RoombaController {
  final HaRoombaClient _client;
  final String _entityId;

  /// HA polls the robot itself (its integration is `local_polling`), so there
  /// is nothing to push here. Matches [Rest980Controller]: live enough for a
  /// mission display, gentle enough for a Pi.
  static const pollInterval = Duration(seconds: 2);

  final _state = StreamController<Map<String, String>>.broadcast();
  Timer? _poll;

  /// What the entity last said it can do. Null until the first read — the
  /// screen asks [supports] before drawing a button, so until HA has answered
  /// the safe reading is "the four core commands", not "nothing".
  HaEntityState? _entity;

  HaRoombaController({required this._client, required this._entityId});

  /// See the rest980 controller's note: a close() that lands during the seed
  /// read must win over the timer connect() is about to install.
  bool _closed = false;

  @override
  Future<void> connect() async {
    if (_poll != null || _closed) return;
    await _read();
    if (_closed) return;
    _poll = Timer.periodic(pollInterval, (_) => unawaited(_read()));
  }

  /// True while a poll is on the wire — see the rest980 controller's note;
  /// a Home Assistant instance under load answers the same way.
  bool _reading = false;

  Future<void> _read() async {
    if (_reading) return;
    _reading = true;
    try {
      final vacuum = await _client.vacuum(_entityId);
      if (vacuum == null) {
        // Missing is not unreachable, and the fix differs: re-adopt vs check
        // the network. Warning, so it reaches a bug report.
        Log.ha.warning('roomba: Home Assistant has no entity $_entityId');
        // HA answered, and it has no such entity. That is a different problem
        // from an unreachable server and must not read as one: the robot was
        // removed or renamed in HA, and re-adopting is the fix.
        if (!_state.isClosed) {
          _state.addError(
            HaServerException(
              404,
              'Home Assistant no longer has $_entityId. It may have been '
              'removed or renamed there.',
            ),
          );
        }
        return;
      }
      _entity = vacuum;

      // Only fetched when the vacuum does not carry the reading itself, so the
      // common case stays one request per tick.
      HaEntityState? binFull;
      if (vacuum.attributes['bin_full'] is! bool) {
        binFull = await _binFull(vacuum);
      }

      final fields = HaRoombaClient.stateFields(vacuum, binFull: binFull);
      if (fields.isNotEmpty && !_state.isClosed) _state.add(fields);
    } catch (e) {
      if (!_state.isClosed) _state.addError(e);
    } finally {
      _reading = false;
    }
  }

  /// The bin-full sibling's entity id once it has been looked up, and whether
  /// that lookup has happened. Null-with-resolved means HA has no such sensor
  /// for this vacuum, which is a fine answer and must not be re-asked every
  /// two seconds.
  String? _binFullId;
  bool _binFullResolved = false;

  /// The bin-full binary_sensor's current state, for a vacuum that does not
  /// report `bin_full` on itself.
  ///
  /// FINDING it needs the whole `binary_sensor` domain, because HA derives an
  /// entity id from the name at creation and does not track later renames, so
  /// composing the sibling's id by string surgery is a guess. READING it does
  /// not. `/api/states` has no domain parameter, so the search downloads Home
  /// Assistant's entire state machine — every entity, with every attribute —
  /// and this runs on [pollInterval], two seconds, for as long as the screen
  /// is open. On an instance with a few hundred entities that is hundreds of
  /// kilobytes a tick, forever, to learn one boolean, and the Pi the whole
  /// path exists to be gentle on is serialising all of it.
  ///
  /// So the search happens ONCE and the ticks after it ask for the one
  /// entity. If HA stops knowing that id — the sensor was renamed or removed
  /// while the screen was open — the next tick searches again rather than
  /// reporting the bin as unknown forever.
  Future<HaEntityState?> _binFull(HaEntityState vacuum) async {
    if (!_binFullResolved) {
      final found = HaRoombaClient.binFullFor(
        vacuum,
        await _client.binarySensors(),
      );
      _binFullId = found?.entityId;
      _binFullResolved = true;
      // The search already carried the state; asking again in the same tick
      // would be a second request for what is in hand.
      return found;
    }
    final id = _binFullId;
    if (id == null) return null;
    final sensor = await _client.binarySensor(id);
    if (sensor == null) _binFullResolved = false;
    return sensor;
  }

  /// One service call per command — and deliberately NOT
  /// [roombaCommandSequence].
  ///
  /// Stop-then-dock exists because the robot's own protocol rejects `dock`
  /// mid-clean. `vacuum.return_to_base` performs that transition itself, so
  /// sending `stop` first would be a spurious extra command — and on an
  /// integration that reports the two asynchronously, a race with itself.
  @override
  Future<void> sendCommand(String commandName) =>
      _client.send(_entityId, commandName);

  @override
  Stream<Map<String, String>> get state => _state.stream;

  @override
  bool supports(String commandName) {
    if (!HaRoombaClient.knows(commandName)) return false;
    final entity = _entity;
    // Before the first read, hide only what no vacuum is guaranteed to have.
    if (entity == null) return commandName != 'find';
    return HaRoombaClient.supports(entity, commandName);
  }

  @override
  /// Stop polling and close the stream. Terminal: the interface offers only
  /// `close`, and every caller treats it as the end of the controller —
  /// the device screen closes on dispose and builds a fresh controller to
  /// reconnect. Leaving the broadcast stream open here (the old split
  /// between `close` and `dispose`) meant it never closed at all, because
  /// nothing ever called `dispose`.
  Future<void> close() async {
    _closed = true;
    _poll?.cancel();
    _poll = null;
    if (!_state.isClosed) await _state.close();
  }

  /// Retained as the name a `StreamController`-shaped object is expected to
  /// answer to; [close] is the whole of it.
  Future<void> dispose() async {
    await close();
  }
}

/// Build the controller a robot is configured for.
///
/// The stored credential is the whole switch — an HA entity id, a rest980 base
/// URL, or neither — and nothing else in the UI branches on the choice.
///
/// Home Assistant wins when both are set. Not arbitrary: both exist to keep
/// exactly one thing holding the robot's single local connection, and if HA is
/// configured then HA is already that thing. Preferring the server would leave
/// two of them contending, which is the failure both settings exist to avoid.
///
/// [haClient] returns null when Home Assistant is not configured in the app at
/// all — a stored entity id is then unusable, and the robot falls back to the
/// path that still works rather than to an error.
RoombaController roombaControllerFor({
  required RoombaCredentials credentials,
  required String host,
  required String specYaml,
  required SpecCodec codec,
  required RoombaMqttClient Function() directClient,
  required Rest980Client Function() restClient,
  HaRoombaClient? Function()? haClient,
}) {
  // The first question anyone asks when a robot will not respond is "which
  // path did it even use" — there are three now, and one of them falls back
  // silently. One line here answers it.
  final entityId = credentials.haEntityId;
  if (entityId != null && entityId.isNotEmpty) {
    final client = haClient?.call();
    if (client != null) {
      Log.hub.info(
        'roomba ${credentials.blid}: via Home Assistant ($entityId)',
      );
      return HaRoombaController(client: client, entityId: entityId);
    }
    // The silent fallback. Worth a warning rather than a debug line: the robot
    // is configured for a transport the app cannot build, so it is about to be
    // driven a way the user did not choose — and on the direct path that means
    // contending for the robot's single client slot with whatever holds it.
    Log.hub.warning(
      'roomba ${credentials.blid}: configured for Home Assistant ($entityId) '
      'but HA is not connected in this app; falling back',
    );
  }
  final baseUrl = credentials.rest980BaseUrl;
  if (baseUrl != null && baseUrl.isNotEmpty) {
    // Host only, never the URL: Log.hub lines carry no paths (see log.dart).
    Log.hub.info(
      'roomba ${credentials.blid}: via rest980 at ${_hostOf(baseUrl)}',
    );
    return Rest980Controller(client: restClient(), baseUrl: baseUrl);
  }
  Log.hub.info('roomba ${credentials.blid}: direct to the robot');
  return DirectRoombaController(
    client: directClient(),
    specYaml: specYaml,
    host: host,
    credentials: credentials,
  );
}

/// Host and port of [url], for logging. Falls back to a placeholder rather
/// than to the raw string, so a malformed address cannot smuggle a path — or
/// anything else — into a log line.
String _hostOf(String url) {
  final uri = Uri.tryParse(url);
  if (uri == null || uri.host.isEmpty) return '<unparseable>';
  return uri.hasPort ? '${uri.host}:${uri.port}' : uri.host;
}
