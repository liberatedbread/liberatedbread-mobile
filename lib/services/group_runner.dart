// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';

import '../core/device_category.dart';
import '../core/error_text.dart';
import '../core/group_actions.dart';
import '../core/hex.dart';
import '../core/local_network.dart';
import '../core/log.dart';
import '../core/pride_flags.dart';
import '../core/stop_signal.dart';
import '../core/temperature_display.dart';
import '../models/ble_discovered_service.dart';
import '../models/network_device.dart';
import '../widgets/led_image_widget.dart' show maxInitialFixedCanvas;
import 'ble_connect_within.dart';
import 'ble_service.dart';
import 'ble_write_plan_runner.dart';
import 'light_effect_list.dart';
import 'hub_credential_store.dart';
import 'hub_http_client.dart';
import 'hue_bridge_vocabulary.dart';
import 'network_command_sender.dart';
import 'panel_size_query.dart';
import 'saved_network_device_store.dart';
import 'session_ble_service.dart';
import 'soap_control_service.dart';
import 'spec_codec.dart';
import 'wake_on_lan_service.dart';

/// One device taking part in a group run. [spec]/[specYaml] come from the
/// saved match when the app has one; a member without them still runs — the
/// runner asks [GroupSpecResolver] after discovery, and the battery op's SIG
/// path needs no spec at all.
class GroupMember {
  final String id;

  /// The device's own name, which its spec is matched by.
  final String name;

  /// What it is called on screen.
  final String title;

  /// The kind recorded for it, which can be known when [spec] is not.
  final String? category;
  final DeviceSpecDto? spec;
  final String? specYaml;

  /// What [spec] supports, derived once at construction. The detail screen
  /// re-renders every row on every run event and the runner checks each
  /// member again, and none of them should walk the spec's entity tree per
  /// look. Empty when [spec] is null — which means "unknown until connect",
  /// not "nothing works": the runner can still resolve a spec after
  /// discovery, and the battery read needs none at all.
  final Set<GroupOp> specOps;

  GroupMember({
    required this.id,
    required this.name,
    String? title,
    this.category,
    this.spec,
    this.specYaml,
  }) : title = title ?? name,
       specOps = spec == null ? const {} : supportedGroupOps(spec);

  /// What a group's [op] would switch here that needs a yes first
  /// ([switchesToConfirm]).
  ///
  /// A member with no spec yet is matched once it connects, and then switched
  /// like any other, so it is asked about too, unless it is of a kind that
  /// needs no question: the one recorded for it, or else [groupKind], what an
  /// automatic group is made of.
  List<String> toConfirm(GroupOp op, {DeviceCategory? groupKind}) {
    if (spec case final spec?) return switchesToConfirm(op, spec);
    final kind = DeviceCategory.parse(category) ?? groupKind;
    return groupOpAsksFirst(op, kind) ? const ['not identified yet'] : const [];
  }
}

/// What a group is told of a hub it has in it: which bridge the sighting said
/// it was, null when it did not say, and the names of what a stored pairing
/// with it can fill in, none being no pairing. The secrets are read when a run
/// needs them.
typedef HubGroupPairing = ({String? bridgeId, Set<String> supplied});

const _hubNotPaired = 'Pair this bridge first';

/// A pairing is filed under the bridge's id, which only some scans hear.
const _hubNotNamed = 'Scan for this bridge again first';

/// One Wi-Fi device taking part in a group run — the network counterpart of
/// [GroupMember]. Everything a run needs is resolved before it starts:
/// [record] carries the cached address, [specYaml]/[entities] the resolved
/// controls (null/empty when the spec no longer resolves — the member still
/// appears, and the runner reports the honest skip), and [ops] what those
/// entities support, from the same [supportedNetworkGroupOps] the op
/// buttons read — none at all for a lock-category device, the network half of
/// the BLE path's whole-device lock skip: a lock's bolt need not be keyed or
/// classed as one, and its turn_off is unlock.
class NetworkGroupMember {
  /// The namespaced member id (`net:<store id>`), which is how this member
  /// is keyed in [DeviceGroup.deviceIds] and in [GroupRunEvent.deviceId].
  final String memberId;
  final String name;

  /// What it is called on screen.
  final String title;
  final String? category;
  final SavedNetworkDevice record;
  final String? specYaml;
  final List<NetworkEntityDto> entities;

  /// What a run asks this device before sending it anything, because its spec
  /// covers several models and tells them apart by these replies
  /// ([NetworkControls.stateProbes]).
  final List<NetworkStateProbeDto> stateProbes;

  /// What the spec says about the control path — the declared port, the URL
  /// scheme, the TLS policy, the protocol handler. Carried because the sender
  /// needs it to reach the device the same way the device screen does; a group
  /// run that leaves it out is not the same exchange, whatever the wiring
  /// comment says.
  final NetworkCapabilitiesDto? capabilities;

  /// Set for a hub, whose place in a group is every light behind it.
  final HubGroupPairing? hub;
  final Set<GroupOp> ops;

  /// Why a hub has no part in a run, or null when it has one.
  String? get hubBlocked => switch (hub) {
    null => null,
    (bridgeId: null, supplied: _) => _hubNotNamed,
    (bridgeId: _, :final supplied) => supplied.isEmpty ? _hubNotPaired : null,
  };

  NetworkGroupMember({
    required this.memberId,
    required this.name,
    String? title,
    required this.record,
    this.category,
    this.specYaml,
    this.capabilities,
    this.entities = const [],
    this.stateProbes = const [],
    this.hub,
  }) : title = title ?? name,
       ops = DeviceCategory.parse(category) == DeviceCategory.lock
           ? const <GroupOp>{}
           : {
               ...supportedNetworkGroupOps(
                 entities,
                 suppliedCredentials: hub?.supplied ?? const {},
               ),
               // A Wi-Fi popled panel shows pride as a picture, which no
               // entity states: its light has no colour to set.
               if (isPopledPanel(capabilities)) GroupOp.prideMode,
               if (record.macToWake != null &&
                   wakesOverLan(category: category, specYaml: specYaml))
                 GroupOp.turnOn,
             };

  /// [GroupMember.toConfirm] for a Wi-Fi member. Nothing for one the run leaves
  /// out ([ops]), like a lock.
  List<String> toConfirm(GroupOp op) => ops.contains(op)
      ? networkSwitchesToConfirm(
          op,
          entities,
          category: category,
          suppliedCredentials: hub?.supplied ?? const {},
        )
      : const [];
}

/// Where one member is in the run. `queued` is the UI's initial row state;
/// the runner itself starts reporting at `connecting`.
enum GroupDeviceStatus {
  queued,
  connecting,
  discovering,
  running,
  ok,
  skipped,
  failed,
}

/// One completed reading for a member row ("Battery" -> "87 %").
class GroupReading {
  final String label;
  final String value;

  const GroupReading({required this.label, required this.value});
}

/// Progress report for one member. [detail] carries the skip/failure reason
/// or a completion summary; [readings] carry what a read op decoded.
class GroupRunEvent {
  final String deviceId;
  final GroupDeviceStatus status;
  final String? detail;
  final List<GroupReading> readings;

  const GroupRunEvent({
    required this.deviceId,
    required this.status,
    this.detail,
    this.readings = const [],
  });

  /// The member was left alone, and [detail] says why.
  const GroupRunEvent.skipped(this.deviceId, String this.detail)
    : status = GroupDeviceStatus.skipped,
      readings = const [];

  /// The member was tried and it did not work; [detail] says how.
  const GroupRunEvent.failed(this.deviceId, String this.detail)
    : status = GroupDeviceStatus.failed,
      readings = const [];
}

/// Why a run left a member alone that it was not told it may switch: the device
/// is not what the question took it for. Opening it records what it is, and the
/// group asks about it from then on.
const _notConfirmed = 'Needs your OK. Open it first';

/// Another colour would have gone out: a light told only a hue has no white.
const _colorNotShown = 'Cannot show this colour';

/// What picking a bridge for a group picks.
const everyLightOnBridge = 'Every light on this bridge';

/// What [NetworkGroupRunner._sendDirect] got done, and what of it failed.
typedef _DirectResult = ({
  int sent,
  int tried,
  List<(Object, StackTrace)> failed,
});

/// Resolves a spec for a member the app has no stored match for, from what
/// discovery found — the same matching the device screen would do on connect.
typedef GroupSpecResolver =
    Future<({DeviceSpecDto spec, String yaml})?> Function(
      GroupMember member,
      List<BleDiscoveredService> services,
    );

/// Executes one group operation across a group's members, one device at a
/// time, reporting per-device progress as a stream.
///
/// Strictly sequential on purpose: flutter_blue_plus serializes all BLE work
/// behind one process-wide mutex whose waits are untimed, so "parallel"
/// connections would only queue invisibly — and a wedged one would stall the
/// queue with no way to say which device is at fault. Sequential-with-timeouts
/// keeps every stall attributable and every step cancellable between devices.
///
/// Every connection is closed in a `finally`, which async* also runs when the
/// listener cancels mid-run — leaving a group member connected in the
/// background would block the next thing that wants the radio.
class GroupRunner {
  final BleService _ble;
  final SpecCodec _codec;
  final GroupSpecResolver? _resolveSpec;

  /// A belt over [BleService.connect]'s own internal 15s timeout, so a
  /// platform call that never returns cannot wedge the whole run.
  static const defaultConnectTimeout = Duration(seconds: 20);
  static const discoverTimeout = Duration(seconds: 10);

  /// Per read/write. Generous for one GATT round trip; short enough that a
  /// dead link fails one member, not the evening.
  static const ioTimeout = Duration(seconds: 8);

  /// A command to a device that is signed in to first, and that has to say it
  /// did as asked.
  static const sessionTimeout = Duration(seconds: 45);

  static Duration _timeoutFor(List<int> packet) =>
      SessionBleService.isBody(packet) ? sessionTimeout : ioTimeout;

  /// A whole picture going over the link, chunk by acknowledged chunk.
  static const prideUploadTimeout = Duration(seconds: 90);

  /// How long each flag stays up on a panel that holds an animation: long
  /// enough to read, and for a room of panels to be on different ones.
  static const prideFlagSeconds = 8;

  /// [defaultConnectTimeout] unless a test shortens it.
  final Duration connectTimeout;

  /// Between a connect that failed transiently and the one retry.
  final Duration connectRetryPause;

  /// [prideUploadTimeout] unless a test shortens it.
  final Duration uploadTimeout;

  /// A panel's size as remembered from an earlier connection, for a panel that
  /// has no query to ask it with. Null in a fixture.
  final ({int width, int height})? Function(String deviceId)? _rememberedSize;

  /// Which of a spec's variants a member is, where its owner has said. Null in
  /// a fixture.
  final Future<List<String>?> Function(String deviceId, DeviceSpecDto spec)?
  _knownVariants;

  /// The unit the user reads temperatures in. Null in a fixture.
  final TemperatureUnit Function()? _temperatureUnit;

  /// How long [queryPanelSize] listens; a test shortens it.
  final Duration panelQueryListen;

  GroupRunner({
    required this._ble,
    required this._codec,
    this._resolveSpec,
    this._rememberedSize,
    this._knownVariants,
    this._temperatureUnit,
    this.connectTimeout = defaultConnectTimeout,
    this.connectRetryPause = const Duration(seconds: 2),
    this.uploadTimeout = prideUploadTimeout,
    this.panelQueryListen = const Duration(milliseconds: 1500),
  });

  /// [firstPosition] is where these members start in pride mode's alternation,
  /// so a group's BLE and Wi-Fi halves do not both begin on the same flag.
  ///
  /// [confirmed] holds the ids of the members whose switches the user has said
  /// yes to ([GroupMember.toConfirm]). Any other member that turns out to have
  /// a switch that needs one is left alone, so a caller that does not ask
  /// cannot switch a heater on by forgetting to.
  Stream<GroupRunEvent> run(
    GroupOp op,
    List<GroupMember> members, {
    Set<String> confirmed = const {},
    double? brightnessPercent,
    Rgb? color,
    int firstPosition = 0,
    required StopSignal stop,
  }) async* {
    // A scan may still be running behind the shell (the Nearby tab pauses
    // off-tab only after a grace period), and connecting mid-scan is flaky on
    // both platforms — same reason the saved-devices screen stops it first.
    await _ble.stopScan().catchError((Object _) {});

    for (final (index, member) in members.indexed) {
      if (stop.stopped) {
        yield GroupRunEvent.skipped(member.id, 'Cancelled');
        continue;
      }

      // Rule a member out from its spec alone before spending radio time on
      // it. Only for command ops with a known spec: read ops always get a
      // chance (the SIG battery path needs no spec), and a member with no
      // stored match may still resolve one after discovery.
      final knownSpec = member.spec;
      if (op.isCommand && knownSpec != null && !member.specOps.contains(op)) {
        yield GroupRunEvent.skipped(
          member.id,
          "Not supported by this device's spec",
        );
        continue;
      }

      yield GroupRunEvent(
        deviceId: member.id,
        status: GroupDeviceStatus.connecting,
      );

      GroupRunEvent result;
      // Whether this member's connect resolved, i.e. whether the run holds
      // a claim to release. See connectWithin for the connect it times out.
      var connected = false;
      try {
        try {
          await connectWithin(_ble, member.id, connectTimeout);
        } on TimeoutException {
          // The whole allowance is spent: this one is reported, not retried,
          // or a group of absent devices takes twice as long to say so.
          rethrow;
        } catch (e) {
          // Once more for the failure that says nothing about the device: a
          // link torn down a moment ago (a previous member's, or this one's)
          // refuses the next connect outright, and in a run of many devices
          // that is not a rare coincidence.
          if (stop.stopped || !isTransientConnectFailure(e)) rethrow;
          Log.ble.info('group connect to ${member.id} failed; retrying: $e');
          await Future<void>.delayed(connectRetryPause);
          await connectWithin(_ble, member.id, connectTimeout);
        }
        connected = true;
        yield GroupRunEvent(
          deviceId: member.id,
          status: GroupDeviceStatus.discovering,
        );
        final services = await _ble
            .discoverServices(member.id)
            .timeout(discoverTimeout);

        var spec = knownSpec;
        var specYaml = member.specYaml;
        if (spec == null && _resolveSpec != null) {
          try {
            // Timed like every other await in this pipeline: a matcher that
            // hangs (FFI, pack load) must not wedge the generator — an
            // un-timed suspension here can't even be cancelled, because the
            // finally-disconnect only runs when the generator resumes.
            final resolved = await _resolveSpec(
              member,
              services,
            ).timeout(discoverTimeout);
            spec = resolved?.spec;
            specYaml = resolved?.yaml;
          } on TimeoutException {
            // Proceed spec-less: battery still works through the SIG path,
            // and command ops report an honest skip.
          }
        }

        yield GroupRunEvent(
          deviceId: member.id,
          status: GroupDeviceStatus.running,
        );
        result = op == GroupOp.prideMode
            ? await _runPride(
                member,
                spec,
                specYaml,
                services,
                firstPosition + index,
                stop,
              )
            : op.isCommand
            ? await _runCommands(
                op,
                member,
                spec,
                specYaml,
                services,
                brightnessPercent,
                color,
                confirmed: confirmed.contains(member.id),
              )
            : await _runReads(op, member, spec, specYaml, services);
      } catch (e) {
        result = GroupRunEvent.failed(
          member.id,
          friendlyErrorText(
            e,
            context: 'group ${op.name} on ${member.id}',
            fallback: 'Could not reach this device.',
            log: Log.ble,
          ),
        );
      } finally {
        // Also reached when the listener cancels mid-member: async* runs
        // enclosing finally blocks on cancel, so no connection outlives a run.
        //
        // Only with a claim: a release for a connect that never resolved
        // found no claim and made the platform disconnect, which cancelled
        // whichever connect was running — another owner's included.
        if (connected) {
          await _ble.disconnect(member.id).catchError((Object _) {});
        }
      }
      yield result;
    }
  }

  /// The variants this member matched, or null when the question cannot be
  /// answered — a codec failure, a spec that declares none.
  ///
  /// Null and empty both read as "do not narrow" downstream, which is the
  /// behaviour that shipped before variant scoping: a device we cannot
  /// identify keeps every control rather than losing all of them.
  Future<List<String>?> _matchedVariants(
    GroupMember member,
    DeviceSpecDto spec,
    String specYaml,
    List<BleDiscoveredService> services,
  ) async {
    try {
      final known = await _knownVariants?.call(member.id, spec);
      if (known != null) return known;
      return await _codec.bleVariantNamesForDevice(
        yaml: specYaml,
        deviceName: member.name,
        serviceUuids: [for (final s in services) normalizeUuid(s.uuid)],
      );
    } catch (e) {
      Log.ble.debug('variant narrowing unavailable for ${member.id}: $e');
      return null;
    }
  }

  Future<GroupRunEvent> _runCommands(
    GroupOp op,
    GroupMember member,
    DeviceSpecDto? spec,
    String? specYaml,
    List<BleDiscoveredService> services,
    double? brightnessPercent,
    Rgb? color, {
    required bool confirmed,
  }) async {
    if (spec == null || specYaml == null) {
      return GroupRunEvent.skipped(member.id, 'No spec matched this device');
    }
    if (!confirmed && switchesToConfirm(op, spec).isNotEmpty) {
      return GroupRunEvent.skipped(member.id, _notConfirmed);
    }
    // Which model this member actually is, judged on what it advertised —
    // the same narrowing the device screen and the treadmill card apply. A
    // family spec can declare two same-named entities on two dialects sharing
    // one writable characteristic, and without this a single "turn on" writes
    // BOTH dialects' frames back to back.
    final matchedVariants = await _matchedVariants(
      member,
      spec,
      specYaml,
      services,
    );
    List<GroupWrite> writesFor(Rgb? color) => resolveGroupWrites(
      op: op,
      spec: spec,
      services: services,
      brightnessPercent: brightnessPercent,
      color: color,
      matchedVariants: matchedVariants,
    );
    final writes = writesFor(color);
    if (writes.isEmpty) {
      if (writesFor(prideColorAt(0)).isNotEmpty) {
        return GroupRunEvent.skipped(member.id, _colorNotShown);
      }
      // The spec promised the verb but this unit doesn't carry the
      // characteristic (family specs describe bigger variants) — say so
      // rather than silently dropping the device from the group.
      return GroupRunEvent.skipped(
        member.id,
        supportedGroupOps(spec, matchedVariants: matchedVariants).contains(op)
            ? 'Not found on this device'
            : "Not supported by this device's spec",
      );
    }
    for (final write in writes) {
      await _sendWrite(member, specYaml, write);
    }
    return GroupRunEvent(
      deviceId: member.id,
      status: GroupDeviceStatus.ok,
      detail: writes.length == 1
          ? '1 command sent'
          : '${writes.length} commands sent',
    );
  }

  /// Encode and send one resolved write, as however many packets the command
  /// takes. The codec is asked for the pair, not just the characteristic:
  /// UUIDs repeat across services with different command tables.
  Future<void> _sendWrite(
    GroupMember member,
    String specYaml,
    GroupWrite write,
  ) async {
    final exchanged = await runCommandExchange(
      _ble,
      _codec,
      deviceId: member.id,
      specYaml: specYaml,
      serviceUuid: write.serviceUuid,
      charUuid: write.charUuid,
      commandName: write.commandName,
      params: write.params,
      writeTimeout: ioTimeout,
    );
    if (exchanged) return;
    final packets = await _codec.encodeCommandWrites(
      specYaml: specYaml,
      serviceUuid: write.serviceUuid,
      charUuid: write.charUuid,
      commandName: write.commandName,
      params: write.params,
    );
    final ble = _ble;
    if (packets.length > 1 && ble is BlePacketWriter) {
      // Whole, so that nothing else written to the device lands inside it.
      await ble
          .writeCharacteristicPackets(
            member.id,
            write.serviceUuid,
            write.charUuid,
            packets,
          )
          .timeout(ioTimeout * packets.length);
      return;
    }
    for (final packet in packets) {
      await ble
          .writeCharacteristic(
            member.id,
            write.serviceUuid,
            write.charUuid,
            packet,
          )
          .timeout(_timeoutFor(packet));
    }
  }

  /// Pride mode on one member: a picture if it can hold one, else a colour.
  Future<GroupRunEvent> _runPride(
    GroupMember member,
    DeviceSpecDto? spec,
    String? specYaml,
    List<BleDiscoveredService> services,
    int position,
    StopSignal stop,
  ) async {
    GroupRunEvent skip(String detail) =>
        GroupRunEvent.skipped(member.id, detail);
    if (spec == null || specYaml == null) {
      return skip('No spec matched this device');
    }
    final picture = imageSurfaceForPride(spec);
    if (picture != null) {
      return _sendPridePicture(member, spec, specYaml, picture, position, stop);
    }
    final matchedVariants = await _matchedVariants(
      member,
      spec,
      specYaml,
      services,
    );
    final writes = resolvePrideColorWrites(
      spec: spec,
      services: services,
      color: prideColorAt(position),
      matchedVariants: matchedVariants,
    );
    if (writes.isEmpty) {
      return skip("Can't show a picture or a colour");
    }
    for (final write in writes) {
      await _sendWrite(member, specYaml, write);
    }
    return GroupRunEvent(
      deviceId: member.id,
      status: GroupDeviceStatus.ok,
      detail: 'Rainbow colour set',
    );
  }

  Future<GroupRunEvent> _sendPridePicture(
    GroupMember member,
    DeviceSpecDto spec,
    String specYaml,
    PridePicture picture,
    int position,
    StopSignal stop,
  ) async {
    final (:width, :height) = await _prideCanvas(member, spec, specYaml);
    final payload = await writePayloadFor(_ble, member.id, timeout: ioTimeout);

    final ImageWritePlanDto plan;
    final String detail;
    if (picture == PridePicture.rainbow) {
      plan = await _codec.encodeImageFrame(
        specYaml: specYaml,
        width: width,
        height: height,
        rgb: renderRainbowGradient(width, height),
        frameIndex: 0,
        maxPayloadPerWrite: payload,
      );
      detail = 'Rainbow set';
    } else if (spec.imageUpload?.animatedUpload ?? false) {
      // Every flag, starting from this member's own, so panels side by side
      // are on different flags as well as changing.
      plan = await _codec.encodeImageAnimation(
        specYaml: specYaml,
        width: width,
        height: height,
        frames: [
          for (var i = 0; i < prideFlags.length; i++)
            renderPrideFlag(prideFlagAt(position + i), width, height),
        ],
        delayMs: prideFlagSeconds * 1000,
        maxPayloadPerWrite: payload,
      );
      detail = 'Alternating ${prideFlags.length} flags';
    } else {
      final flag = prideFlagAt(position);
      plan = await _codec.encodeImageFrame(
        specYaml: specYaml,
        width: width,
        height: height,
        rgb: renderPrideFlag(flag, width, height),
        frameIndex: 0,
        maxPayloadPerWrite: payload,
      );
      detail = '${flag.name} flag set';
    }
    // A deadline that stops the plan rather than only ceasing to wait for it:
    // left running, it would finish over whatever was sent next.
    final planStop = StopSignal();
    final deadline = Timer(uploadTimeout, planStop.stop);
    unawaited(stop.whenStopped.then((_) => planStop.stop()));
    try {
      await runImageWritePlan(
        _ble,
        member.id,
        plan,
        stop: planStop,
        writeTimeout: ioTimeout,
      );
    } on ImagePlanStoppedException {
      return GroupRunEvent(
        deviceId: member.id,
        status: stop.stopped
            ? GroupDeviceStatus.skipped
            : GroupDeviceStatus.failed,
        detail: stop.stopped ? 'Cancelled' : 'The upload took too long.',
      );
    } finally {
      deadline.cancel();
    }
    return GroupRunEvent(
      deviceId: member.id,
      status: GroupDeviceStatus.ok,
      detail: detail,
    );
  }

  /// The canvas to draw for [member]: what it says, what was remembered, or
  /// what its spec states, in that order. Bounded, because a spec's maximum
  /// is not always a screen.
  Future<({int width, int height})> _prideCanvas(
    GroupMember member,
    DeviceSpecDto spec,
    String specYaml,
  ) async {
    final upload = spec.imageUpload;
    final maxWidth = upload?.maxWidth;
    final maxHeight = upload?.maxHeight;
    // Where the spec states no maximum there is still one, as in the editor:
    // a reply of 65535x65535 is 12 GB of canvas.
    bool fits(({int width, int height}) size) =>
        size.width >= 1 &&
        size.height >= 1 &&
        size.width <= (maxWidth ?? maxInitialFixedCanvas) &&
        size.height <= (maxHeight ?? maxInitialFixedCanvas);
    if (upload?.resolutionDeviceReported ?? false) {
      final asked = await queryPanelSize(
        _ble,
        _codec,
        member.id,
        specYaml,
        listen: panelQueryListen,
        writeTimeout: ioTimeout,
      );
      if (asked != null && fits(asked)) return asked;
      final remembered = _rememberedSize?.call(member.id);
      if (remembered != null && fits(remembered)) return remembered;
      // Unknown: draw at the size the editor would open at. A flag cropped by
      // a bigger panel beats one refused for being too big for a smaller one.
      return (
        width: initialPanelSide(maxWidth),
        height: initialPanelSide(maxHeight),
      );
    }
    return (
      width: fixedPanelSide(maxWidth, other: maxHeight),
      height: fixedPanelSide(maxHeight, other: maxWidth),
    );
  }

  Future<GroupRunEvent> _runReads(
    GroupOp op,
    GroupMember member,
    DeviceSpecDto? spec,
    String? specYaml,
    List<BleDiscoveredService> services,
  ) async {
    // The same narrowing the write path applies: a family spec binding one
    // reading per variant on a shared characteristic otherwise decoded the
    // snapshot in whichever variant's format was declared first, while the
    // device screen read the matched variant's.
    final matchedVariants = specYaml == null || spec == null
        ? null
        : await _matchedVariants(member, spec, specYaml, services);
    final List<GroupRead> reads;
    switch (op) {
      case GroupOp.readBattery:
        reads = resolveBatteryReads(
          spec: spec,
          services: services,
          matchedVariants: matchedVariants,
        );
        if (reads.isEmpty) {
          return GroupRunEvent.skipped(
            member.id,
            'No battery reading on this device',
          );
        }
      case GroupOp.readSensors:
        if (spec == null || specYaml == null) {
          return GroupRunEvent.skipped(
            member.id,
            'No spec matched this device',
          );
        }
        reads = resolveSensorReads(
          spec: spec,
          services: services,
          matchedVariants: matchedVariants,
        );
        if (reads.isEmpty) {
          return GroupRunEvent.skipped(
            member.id,
            'No readable sensors on this device',
          );
        }
      default:
        throw StateError('not a read op: $op');
    }

    final readings = <GroupReading>[];
    var succeeded = 0;
    Object? lastError;
    for (final read in reads) {
      try {
        final bytes = await _ble
            .readCharacteristic(member.id, read.serviceUuid, read.charUuid)
            .timeout(ioTimeout);
        final decoded = await _codec.decodeValue(
          // A spec read decodes in the member spec's dialect; the SIG battery
          // fallback decodes through the standard profile, which the codec
          // selects from the service UUID when no spec is given.
          specYaml: read.specBased ? specYaml : null,
          serviceUuid: read.serviceUuid,
          charUuid: read.charUuid,
          bytes: bytes,
        );
        final display = groupReadingDisplay(
          read,
          decoded,
          show: _temperatureUnit?.call() ?? TemperatureUnit.asReported,
        );
        readings.add(
          GroupReading(label: read.label, value: display ?? 'Unavailable'),
        );
        if (display != null) succeeded++;
      } catch (e) {
        // One reading failing shouldn't blank the others — degrade this row
        // and keep going. Only a device where nothing read at all fails.
        lastError = e;
        readings.add(GroupReading(label: read.label, value: 'Unavailable'));
      }
    }
    if (succeeded == 0 && lastError != null) {
      throw lastError; // Surfaced by run()'s catch as a per-device failure.
    }
    return GroupRunEvent(
      deviceId: member.id,
      status: GroupDeviceStatus.ok,
      readings: readings,
    );
  }
}

/// Executes one group operation across a group's Wi-Fi members.
///
/// Deliberately CONCURRENT, unlike [GroupRunner]: that runner's strict
/// sequencing exists because flutter_blue_plus serializes all BLE work
/// behind one process-wide untimed mutex, and none of that reasoning
/// applies to independent HTTP exchanges — ten TVs turned off one at a
/// time with generous timeouts would just be slow. A small worker pool
/// bounds the burst instead, and each member is still strictly sequential
/// within itself (its SOAP read-backs demand that much).
class NetworkGroupRunner {
  final SpecCodec _codec;
  final SoapControlClient _soap;

  /// The same factory the device screen uses — INCLUDING `capabilities`,
  /// which this type used to omit.
  ///
  /// Dropping an optional argument from a function type is silent: the call
  /// compiled, and every sender a group built came out with
  /// `capabilities == null`. Three things followed. The spec's `default_port`
  /// stopped being the fallback, so the fix that made a hand-added device
  /// sendable was a no-op here. A Roku in a group sent to whatever port its
  /// SSDP LOCATION advertised instead of the 8060 its spec pins, and opened no
  /// signed session. And the TLS policy registered on the app-wide HTTP client
  /// as `policy: null`, overwriting the device screen's pinned registration
  /// and downgrading the Envoy and the SmartCast to blanket trust for the rest
  /// of the session.
  final NetworkCommandSenderFactory _senderFor;

  /// A ceiling over one member's whole turn — resolve, state read, sends —
  /// so a device that blackholes traffic fails its own row, not the run.
  /// Well above the transports' own per-request timeouts (10 s), because a
  /// member's turn is several exchanges.
  static const memberTimeout = Duration(seconds: 45);

  /// In-flight members at once. Enough to make a room feel instant; small
  /// enough not to burst-flood a home AP with simultaneous TCP opens.
  static const concurrency = 4;

  /// The credentials stored for one device, for the members whose spec names
  /// any. Null in a fixture, which reads as "none stored" — the same thing a
  /// device that needs none gets.
  final CredentialReader Function(NetworkDevice device)? _credentialsFor;

  /// Told which models a member's own replies proved it to be, for the next
  /// look at the group to start from. Null in a fixture.
  final Future<void> Function(SavedNetworkDevice record, List<String> variants)?
  _recordVariants;

  final WakeOnLanClient _wake;

  /// The pinned client a hub is spoken to with, and the pairings it is spoken
  /// to under. Null in a fixture with no hub in it.
  final HubHttpClient? _hubClient;
  final HubCredentialStore? _hubCredentials;

  /// Between two writes to one hub, which passes them on over a radio that
  /// takes about ten a second.
  static const hubWritePause = Duration(milliseconds: 100);

  NetworkGroupRunner({
    required this._codec,
    required this._soap,
    required this._senderFor,
    this._credentialsFor,
    this._recordVariants,
    this._hubClient,
    this._hubCredentials,
    WakeOnLanClient? wake,
  }) : _wake = wake ?? WakeOnLanClient();

  /// [firstPosition] and [confirmed] as on [GroupRunner.run].
  Stream<GroupRunEvent> run(
    GroupOp op,
    List<NetworkGroupMember> members, {
    Set<String> confirmed = const {},
    double? brightnessPercent,
    Rgb? color,
    int firstPosition = 0,
    required StopSignal stop,
  }) {
    final controller = StreamController<GroupRunEvent>();
    var next = 0;
    var live = 0;

    void pump() {
      while (live < concurrency && next < members.length) {
        final position = firstPosition + next;
        final member = members[next++];
        if (stop.stopped) {
          controller.add(GroupRunEvent.skipped(member.memberId, 'Cancelled'));
          continue;
        }
        live++;
        // The timeout reports; it does not release the slot. `.timeout` only
        // completes the future you are holding — the work behind it keeps
        // running, keeps its sender open and keeps talking to the network.
        // Freeing the slot on it let `pump` start a fifth member while four
        // were still in flight, which is precisely what `concurrency` exists
        // to prevent (a burst of simultaneous TCP opens at a home AP). So the
        // event goes out at the deadline and the slot is held until the work
        // genuinely settles.
        //
        // A per-member stop is tripped at the same moment, so the abandoned
        // run unwinds at its next checkpoint instead of finishing an
        // operation nobody is waiting for. Every underlying step has its own
        // ceiling (connect, discover, io), so "settles" is bounded even for a
        // device that has stopped answering.
        final memberStop = StopSignal();
        unawaited(stop.whenStopped.then((_) => memberStop.stop()));
        var reported = false;
        void report(GroupRunEvent event) {
          if (reported || controller.isClosed) return;
          reported = true;
          controller.add(event);
        }

        final deadline = Timer(memberTimeout, () {
          report(
            GroupRunEvent.failed(
              member.memberId,
              'The device did not answer in time.',
            ),
          );
          memberStop.stop();
        });

        _runMember(
              op,
              member,
              brightnessPercent,
              op == GroupOp.prideMode ? prideColorAt(position) : color,
              position,
              memberStop,
              confirmed: confirmed.contains(member.memberId),
            )
            .then(
              report,
              onError: (Object e, StackTrace st) {
                // Without this, a throw anywhere in the member — plan resolution,
                // sender construction, a credential reader — became an unhandled
                // zone error while the row rendered "running" forever: report
                // never fired, and whenComplete below had already cancelled the
                // deadline that was the only other way out.
                Log.net.warning(
                  'group member ${member.memberId} failed',
                  error: e,
                  stackTrace: st,
                );
                report(
                  GroupRunEvent.failed(
                    member.memberId,
                    friendlyErrorText(
                      e,
                      fallback: 'Something went wrong driving this device.',
                      log: Log.net,
                    ),
                  ),
                );
              },
            )
            .whenComplete(() {
              deadline.cancel();
              live--;
              pump();
              if (live == 0 && next >= members.length) {
                unawaited(controller.close());
              }
            });
        controller.add(
          GroupRunEvent(
            deviceId: member.memberId,
            status: GroupDeviceStatus.running,
          ),
        );
      }
      if (live == 0 && next >= members.length && !controller.isClosed) {
        unawaited(controller.close());
      }
    }

    controller.onListen = pump;
    return controller.stream;
  }

  Future<GroupRunEvent> _runMember(
    GroupOp op,
    NetworkGroupMember member,
    double? brightnessPercent,
    Rgb? color,
    int position,
    StopSignal stop, {
    required bool confirmed,
  }) async {
    GroupRunEvent skip(String detail) =>
        GroupRunEvent.skipped(member.memberId, detail);

    if (!op.isCommand) {
      // Battery/sensor sweeps are BLE ops today; a Wi-Fi member sits those
      // out with a reason rather than vanishing from the run.
      return skip('Not supported for Wi-Fi devices yet');
    }
    final specYaml = member.specYaml;
    if (specYaml == null) return skip('No spec matched this device');
    if (member.hub case final hub?) {
      return _runHub(
        op,
        member,
        hub.bridgeId,
        specYaml,
        brightnessPercent,
        color,
        stop,
        confirmed: confirmed,
      );
    }
    if (!member.ops.contains(op)) {
      return skip("Not supported by this device's spec");
    }
    if (op == GroupOp.prideMode && isPopledPanel(member.capabilities)) {
      return _runPopledPride(member, specYaml, position, stop);
    }
    final mac = member.record.macToWake;
    if (op == GroupOp.turnOn &&
        mac != null &&
        !supportedNetworkGroupOps(member.entities).contains(op)) {
      // Nothing its spec lists turns it on, only this.
      await _wake.wake(mac, lastHost: member.record.host);
      return GroupRunEvent(
        deviceId: member.memberId,
        status: GroupDeviceStatus.ok,
        detail: 'Wake signal sent',
      );
    }

    final device = member.record.toNetworkDevice();
    final sender = _senderFor(
      device: device,
      specYaml: specYaml,
      capabilities: member.capabilities,
    );
    // A group-built sender never had these, so its state reads rendered with
    // an empty map and a Hue bridge's `/api/{username}/lights` failed on a
    // value the app was holding. Wired only when this member's spec names a
    // credential, for the reason the device screen gives: the store is the
    // platform keychain and most of the catalogue needs nothing from it.
    final credentialsFor = _credentialsFor;
    if (credentialsFor != null) {
      // The SPEC's answer, the same question the device screen asks. Reads
      // count too — the Hue bridge's /api/{username}/sensors needs the value
      // with no ACTION declaring it — so the old action-level gate left
      // exactly those reads rendering from an empty map. Still spec-gated,
      // for the reason the screen gives: the store is the platform keychain
      // and most of the catalogue must never touch it.
      final declared = await _codec.credentialsForDevice(specYaml);
      if (declared.isNotEmpty) {
        sender.useCredentials(credentialsFor(device));
      }
    }
    try {
      final (:entities, :replies) = await _identify(member, specYaml, sender);
      // A bulb's address can have come to belong to a plug since the question.
      if (!confirmed &&
          networkSwitchesToConfirm(
            op,
            entities,
            category: member.category,
          ).isNotEmpty) {
        return skip(_notConfirmed);
      }
      GroupNetworkPlan planFor(Rgb? color) => resolveNetworkGroupPlan(
        op: op,
        entities: entities,
        brightnessPercent: brightnessPercent,
        color: color,
      );
      final plan = planFor(color);
      if (plan.isEmpty) {
        return skip(
          planFor(prideColorAt(0)).isEmpty
              ? 'Not found on this device'
              : _colorNotShown,
        );
      }

      // The description, only if something in the plan rides SOAP — the
      // same rule the control screen applies: asking a Roku for setup.xml
      // turns a working device into an error.
      SoapDeviceDescription? description;
      if (_needsDescription(plan)) {
        final device = member.record;
        // The sender's rule, not the device's: discovery first, then the port
        // the spec declares. Asking `toNetworkDevice().controlPort` here meant
        // the discovered one alone, so a device added by hand worked from its
        // own screen and was skipped in a group — the same fact, answered two
        // ways, which is what putting the rule on the sender was for.
        final port = sender.controlPort;
        if (port == null) {
          return skip('No control port is known for this device');
        }
        description = await _soap.fetchDescription(
          device.host,
          port,
          path: device.ssdpDescriptionPath ?? '/setup.xml',
        );
      }

      final direct = await _sendDirect(
        member,
        plan.direct,
        stop,
        children: (send) => _children(send, specYaml, sender, replies),
        send: (action, values) =>
            sender.sendAction(action, values, description: description),
      );
      var sent = direct.sent;

      var effectsMissing = 0;
      for (final effect in plan.rainbowEffects) {
        if (stop.stopped) break;
        final names = await fetchEffectNames(
          codec: _codec,
          specYaml: specYaml,
          sender: sender,
        );
        final index = names == null ? null : rainbowEffectIndex(names);
        if (index == null) {
          effectsMissing++;
          continue;
        }
        await sender.sendAction(effect.action, {
          groupEffectParam: '$index',
        }, description: description);
        sent++;
      }

      var alreadyOff = 0;
      var stateUnknown = 0;
      for (final toggle in plan.gated) {
        if (stop.stopped) break;
        final isOn = await _readIsOn(
          toggle.entity,
          specYaml,
          sender,
          description: description,
        );
        if (isOn == true) {
          await sender.sendAction(toggle.action, {}, description: description);
          sent++;
        } else if (isOn == false) {
          alreadyOff++;
        } else {
          // Unknown blocks the toggle and nothing else: a failed read is
          // packet loss or a moved lease as often as it is standby, and a
          // blind toggle would turn a sleeping device on.
          stateUnknown++;
        }
      }

      if (_partsFailed(direct, op, member) case final failed?) return failed;
      // A strip whose rainbow could not be found got, at most, switched on:
      // "1 command sent" would read as the rainbow showing, and "Cancelled"
      // as the user's doing.
      if (effectsMissing > 0) {
        return GroupRunEvent.failed(
          member.memberId,
          'Could not find a rainbow effect on this device',
        );
      }
      if (sent > 0) {
        return GroupRunEvent(
          deviceId: member.memberId,
          status: GroupDeviceStatus.ok,
          detail: sent == 1 ? '1 command sent' : '$sent commands sent',
        );
      }
      if (alreadyOff > 0 && stateUnknown == 0) return skip('Already off');
      if (stateUnknown > 0) {
        return skip('Power state unknown — the toggle was not sent');
      }
      // Not the user's doing: a power strip that listed no outlets.
      if (!stop.stopped) return skip('Not found on this device');
      return skip('Cancelled');
    } catch (e) {
      return GroupRunEvent.failed(member.memberId, _failureText(e, op, member));
    } finally {
      await sender.close();
    }
  }

  /// Every light behind a paired hub, one write each.
  Future<GroupRunEvent> _runHub(
    GroupOp op,
    NetworkGroupMember member,
    String? bridgeId,
    String specYaml,
    double? brightnessPercent,
    Rgb? color,
    StopSignal stop, {
    required bool confirmed,
  }) async {
    GroupRunEvent skip(String detail) =>
        GroupRunEvent.skipped(member.memberId, detail);
    final client = _hubClient;
    final host = member.record.host;
    try {
      if (bridgeId == null) return skip(_hubNotNamed);
      final paired = await _hubCredentials?.credentials(bridgeId);
      if (paired == null || client == null) return skip(_hubNotPaired);
      final supplied = HueBridgeVocabulary.suppliedBy(paired);
      if (!confirmed &&
          networkSwitchesToConfirm(
            op,
            member.entities,
            category: member.category,
            suppliedCredentials: supplied,
          ).isNotEmpty) {
        return skip(_notConfirmed);
      }
      final plan = resolveNetworkGroupPlan(
        op: op,
        entities: member.entities,
        brightnessPercent: brightnessPercent,
        color: color,
        suppliedCredentials: supplied,
      );
      if (plan.direct.isEmpty) {
        return skip("Not supported by this device's spec");
      }
      // An address can have come to belong to another bridge, and this one's
      // key is not for it.
      if (await HueBridgeVocabulary.confirmedBridgeId(client, host) !=
          bridgeId) {
        throw HubTlsException('another bridge answered for $bridgeId');
      }

      final replies = <String, String>{};
      var first = true;
      final result = await _sendDirect(
        member,
        plan.direct,
        stop,
        children: (send) async {
          final command = send.entity.stateCommand;
          final reply = replies[command] ??= await client.send(
            host,
            bridgeId,
            await _codec.renderNetworkHttpStateRequest(
              specYaml: specYaml,
              stateCommand: command,
              values: HueBridgeVocabulary.credentialValues(
                send.entity.actions,
                paired,
              ),
            ),
          );
          return _childValues(send, specYaml, reply);
        },
        send: (action, values) async {
          if (!first) await Future<void>.delayed(hubWritePause);
          first = false;
          final request = await _codec.renderNetworkHttpCommand(
            specYaml: specYaml,
            commandName: action.commandName,
            values: {
              ...HueBridgeVocabulary.credentialValues([action], paired),
              ...values,
            },
          );
          await client.send(host, bridgeId, request);
        },
      );
      if (_partsFailed(result, op, member) case final failed?) return failed;
      if (result.sent == 0) {
        return skip(
          stop.stopped ? 'Cancelled' : 'No lights on this bridge yet',
        );
      }
      return GroupRunEvent(
        deviceId: member.memberId,
        status: GroupDeviceStatus.ok,
        detail: stop.stopped
            ? '${result.sent} commands sent'
            : 'Sent to every light on this bridge',
      );
    } catch (e) {
      return GroupRunEvent.failed(member.memberId, _failureText(e, op, member));
    }
  }

  /// Send each of [sends] to every one of the things it stands for.
  Future<_DirectResult> _sendDirect(
    NetworkGroupMember member,
    List<GroupNetworkSend> sends,
    StopSignal stop, {
    required Future<List<Map<String, String>>> Function(GroupNetworkSend send)
    children,
    required Future<void> Function(
      NetworkActionDto action,
      Map<String, String> values,
    )
    send,
  }) async {
    var sent = 0;
    // Of the things one entity stands for, like the outlets of a strip.
    var tried = 0;
    final failed = <(Object, StackTrace)>[];
    for (final each in sends) {
      if (stop.stopped) break;
      final targets = await children(each);
      for (final target in targets) {
        if (stop.stopped) break;
        if (targets.length > 1) tried++;
        try {
          await send(each.action, {...each.values, ...target});
          sent++;
        } catch (e, st) {
          // One outlet's failure must not leave the rest of them on.
          if (targets.length == 1 || _hubGone(e)) rethrow;
          Log.net.debug('one part of ${member.memberId} failed: $e');
          failed.add((e, st));
        }
      }
    }
    if (failed.firstOrNull case (final error, final trace) when sent == 0) {
      Error.throwWithStackTrace(error, trace);
    }
    return (sent: sent, tried: tried, failed: failed);
  }

  /// Nothing more sent to this hub could arrive, and each try takes its time.
  static bool _hubGone(Object error) =>
      error is HubUnreachableException ||
      error is HubAuthException ||
      error is HubTlsException;

  static GroupRunEvent? _partsFailed(
    _DirectResult result,
    GroupOp op,
    NetworkGroupMember member,
  ) => switch (result.failed.firstOrNull) {
    null => null,
    (final error, _) => GroupRunEvent.failed(
      member.memberId,
      '${result.failed.length} of its ${result.tried} parts did not '
      'do this. ${_failureText(error, op, member)}',
    ),
  };

  static String _failureText(
    Object error,
    GroupOp op,
    NetworkGroupMember member,
  ) => friendlyErrorText(
    error,
    context: 'group ${op.name} on ${member.memberId}',
    fallback: switch (error) {
      HubAuthException() =>
        'The bridge no longer recognises this app. Pair again.',
      HubTlsException() =>
        'This may not be the bridge you paired with. Open it to see more.',
      _ => 'Could not reach this device.',
    },
    log: Log.net,
  );

  /// The controls this member has, asked of the device where its spec needs
  /// it to be.
  ///
  /// A family spec tells some models apart only by what they reply
  /// (`state_probe`), and [NetworkGroupMember.entities] holds every model's
  /// controls until one has: a plug in a group was sent its family's bulb
  /// commands as well as its own, and refused them. Asked on every run rather
  /// than trusted from the last, since it is one exchange and an address can
  /// come to belong to another device. [replies] is what was said, by command.
  Future<({List<NetworkEntityDto> entities, Map<String, String> replies})>
  _identify(
    NetworkGroupMember member,
    String specYaml,
    NetworkCommandSender sender,
  ) async {
    final fields = <String, Map<String, String>>{};
    final replies = <String, String>{};
    (Object, StackTrace)? missed;
    for (final probe in member.stateProbes) {
      try {
        final reply = await sender.readState(
          probe.command,
          transport: probe.transport,
        );
        if (reply == null) continue;
        fields[probe.command] = reply.fields;
        if (reply.raw case final raw?) replies[probe.command] = raw;
      } catch (e, st) {
        // Nobody there to ask the rest of. Once something has answered it is
        // one question gone missing, and that must not cost the others.
        if (e is DeviceUnreachable && fields.isEmpty) rethrow;
        // Nor must a reading some models do not have: a mains light has no
        // battery.
        Log.net.debug('"${probe.command}" from ${member.memberId}: $e');
        missed ??= (e, st);
      }
    }
    final List<String> variants;
    final List<NetworkEntityDto> entities;
    if (fields.isEmpty) {
      (variants, entities) = (const [], member.entities);
    } else {
      final surface = await _codec.networkEntitiesForStateKeys(
        specYaml: specYaml,
        ssdpTargets: member.record.ssdpTargets,
        stateKeys: fields,
      );
      (variants, entities) = (surface.probeVariants, surface.entities);
    }
    if (missed case (final error, final trace) when variants.isEmpty) {
      Error.throwWithStackTrace(error, trace);
    }
    if (missed == null && variants.isNotEmpty) {
      try {
        await _recordVariants?.call(member.record, variants);
      } catch (e) {
        // For the next look at the group, not for this run.
        Log.net.warning('could not keep the model of ${member.memberId}: $e');
      }
    }
    return (entities: entities, replies: replies);
  }

  /// The values that address each thing [send] goes to: one empty map for an
  /// ordinary control, and one per child for an entity that has them.
  Future<List<Map<String, String>>> _children(
    GroupNetworkSend send,
    String specYaml,
    NetworkCommandSender sender,
    Map<String, String> replies,
  ) async {
    final params = send.action.instanceParams;
    if (params.isEmpty) return const [{}];
    final command = send.entity.stateCommand;
    final reply =
        replies[command] ??
        (await sender.readState(
          command,
          transport: send.action.transport,
        ))?.raw;
    if (reply == null) return const [];
    return _childValues(send, specYaml, reply);
  }

  Future<List<Map<String, String>>> _childValues(
    GroupNetworkSend send,
    String specYaml,
    String reply,
  ) async {
    final children = await _codec.listNetworkInstances(
      specYaml: specYaml,
      entityName: send.entity.name,
      stateReply: reply,
    );
    return [
      for (final child in children)
        {for (final param in send.action.instanceParams) param.param: child.id},
    ];
  }

  /// Pride on a Wi-Fi popled panel: every flag as one looping GIF, starting
  /// from this member's own, uploaded over UDP the way the BLE path uploads
  /// it to the backpack. That upload is the BLE one carried over Wi-Fi, which
  /// no panel has been seen to take yet (rust/src/protocol/popled_udp.rs).
  Future<GroupRunEvent> _runPopledPride(
    NetworkGroupMember member,
    String specYaml,
    int position,
    StopSignal stop,
  ) async {
    final device = member.record.toNetworkDevice();
    final sender = _senderFor(
      device: device,
      specYaml: specYaml,
      capabilities: member.capabilities,
    );
    try {
      final client = sender.popledClient;
      final port = sender.popledPort;
      ImageUploadDto? upload;
      try {
        upload = (await _codec.loadDeviceSpec(specYaml)).imageUpload;
      } on Object catch (e) {
        // Bounds unknown: the panel's answer, or the editor's default size.
        Log.net.debug('no picture bounds for ${member.memberId}: $e');
      }
      final maxWidth = upload?.maxWidth;
      final maxHeight = upload?.maxHeight;
      var width = initialPanelSide(maxWidth);
      var height = initialPanelSide(maxHeight);
      try {
        final asked = await client.panelSize(device.host, port);
        if (asked != null &&
            asked.width >= 1 &&
            asked.height >= 1 &&
            (maxWidth == null || asked.width <= maxWidth) &&
            (maxHeight == null || asked.height <= maxHeight)) {
          width = asked.width;
          height = asked.height;
        }
      } on Object catch (e) {
        // The size is a nicety; the upload says whether the panel is there.
        Log.net.debug('no panel size from ${device.host}: $e');
      }
      if (stop.stopped) {
        return GroupRunEvent.skipped(member.memberId, 'Cancelled');
      }
      final bodies = await _codec.popledUdpUploadBodies(
        specYaml: specYaml,
        width: width,
        height: height,
        frames: [
          for (var i = 0; i < prideFlags.length; i++)
            renderPrideFlag(prideFlagAt(position + i), width, height),
        ],
        delayMs: GroupRunner.prideFlagSeconds * 1000,
      );
      await client.sendAll(device.host, port, bodies, stop: stop);
      return GroupRunEvent(
        deviceId: member.memberId,
        status: GroupDeviceStatus.ok,
        detail: 'Alternating ${prideFlags.length} flags',
      );
    } catch (e) {
      return GroupRunEvent(
        deviceId: member.memberId,
        status: stop.stopped
            ? GroupDeviceStatus.skipped
            : GroupDeviceStatus.failed,
        detail: stop.stopped
            ? 'Cancelled'
            : friendlyErrorText(
                e,
                context: 'group pride on ${member.memberId}',
                fallback: 'Could not reach this device.',
                log: Log.net,
              ),
      );
    } finally {
      await sender.close();
    }
  }

  bool _needsDescription(GroupNetworkPlan plan) {
    // Asked of the sender, which owns the list. This was a fourth copy of it
    // and the stalest: it treated websocket and mqtt as SOAP, so a television
    // or a Bambu in a group sent the runner off to fetch a /setup.xml the
    // device does not serve, burning the whole 10s HTTP timeout before any
    // send happened. Two other copies were retired to this same call in the
    // change that introduced it; this one is two lines above the hunk that did
    // it. (`lifx` differs from the sender's list too, but inertly: a LIFX
    // action cannot reach a group plan — `kGroupSendableTransports` excludes
    // it — and a LIFX send from the device screen bypasses the sender.)
    bool soap(NetworkActionDto action) =>
        !NetworkCommandSender.isIndependentTransport(action);
    return plan.direct.any((send) => soap(send.action)) ||
        plan.gated.any(
          (toggle) =>
              soap(toggle.action) ||
              toggle.entity.transport == null ||
              toggle.entity.transport == 'soap',
        );
  }

  /// Read one entity's power state and decode it through the same codec
  /// reads the device screen uses, so a group row and the screen cannot
  /// disagree about what a reading means. Null — from a failed exchange as
  /// much as an undecodable one — means unknown.
  ///
  /// The `is_on` role first: a light maps its power as that role beside its
  /// brightness and declares no `value`, so [SpecCodec.readNetworkEntity]
  /// answers null for every one, and a turn-off gated on "on" never went
  /// out to a Wi-Fi light. The single reading stays the answer for an
  /// entity whose mapping names a `value` (a plug's relay state).
  Future<bool?> _readIsOn(
    NetworkEntityDto entity,
    String specYaml,
    NetworkCommandSender sender, {
    SoapDeviceDescription? description,
  }) async {
    try {
      final Map<String, String> returned;
      if (entity.transport == 'http') {
        final reply = await sender.readState(
          entity.stateCommand,
          transport: 'http',
        );
        if (reply == null) return null;
        returned = reply.fields;
      } else {
        final desc = description;
        if (desc == null) return null;
        final request = await _codec.renderNetworkStateRequest(
          specYaml: specYaml,
          stateCommand: entity.stateCommand,
        );
        final path = desc.controlPathFor(request);
        if (path == null) return null;
        returned = await _soap.send(
          desc.host,
          desc.port,
          path,
          request,
          urlBase: desc.urlBase,
        );
      }
      final roles = await _codec.readNetworkEntityRoles(
        specYaml: specYaml,
        entityName: entity.name,
        returned: returned,
      );
      for (final role in roles) {
        if (role.role == 'is_on') return role.reading.isOn;
      }
      final reading = await _codec.readNetworkEntity(
        specYaml: specYaml,
        entityName: entity.name,
        returned: returned,
      );
      return reading?.isOn;
    } catch (e) {
      Log.net.debug('group state read failed for ${entity.name}: $e');
      return null;
    }
  }
}
