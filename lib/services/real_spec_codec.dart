// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';
import 'dart:collection';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show visibleForTesting;

import '../core/hex.dart' show normalizeUuid;
import '../src/rust/api/device_api.dart' as rust;
import '../src/rust/api/print_api.dart' as print_rust;
import '../src/rust/api/readonly_api.dart' as readonly_rust;
import '../src/rust/api/spec_handle.dart' as handles;
import 'spec_codec.dart';

/// Production [SpecCodec] backed by the Rust core via flutter_rust_bridge.
///
/// Most methods are a thin pass-through to the generated FFI function, so the
/// behavior is identical to calling the bindings directly — the indirection
/// exists only so the UI can be tested against a fake.
///
/// The exceptions are the calls a connected device makes over and over:
/// `decodeValue`, `encodeCommand`, `encodeEntityValue` and the network state
/// poll. Their signatures still take the spec's YAML, but when this codec is
/// already holding the parse for that exact string it sends a handle instead
/// — a pointer rather than up to 123 KB of text, re-encoded on the UI isolate
/// once per subscribed widget per notification.
///
/// See [_held] for what "that exact string" means and why a miss costs
/// nothing.
class RealSpecCodec implements SpecCodec {
  /// Parses this codec is holding, keyed by the IDENTITY of the YAML string
  /// they were parsed from.
  ///
  /// Identity, not equality, and deliberately: hashing an 85 KB string to
  /// look it up would cost a good share of what the lookup saves, while
  /// `identityHashCode` is the object's own header hash. It is also enough.
  /// Every repeated caller reads the text out of one long-lived place — the
  /// matched spec a device screen holds for as long as it is open — so the
  /// hot path passes one string instance, over and over.
  ///
  /// A caller that rebuilds the text per call simply misses, and a miss is
  /// not a penalty: [_holdSpec] starts the parse for next time while THIS
  /// call goes by value, exactly as it did before handles existed. So the
  /// worst case is the old cost, not twice it.
  final Map<String, handles.LoadedSpec> _handles = HashMap(
    equals: identical,
    hashCode: identityHashCode,
  );

  /// Parses in flight, so a burst of notifications on a cold spec starts one
  /// parse rather than one per packet.
  final Map<String, Future<void>> _holding = HashMap(
    equals: identical,
    hashCode: identityHashCode,
  );

  /// Order [_handles] keys were filed in, oldest first, for eviction.
  final List<String> _handleOrder = [];

  /// How many parses this codec holds at once.
  ///
  /// A device screen needs one, a group run a handful. The bound exists
  /// because spec packs can be installed from arbitrary URLs and each parse
  /// is real memory; past it the oldest is dropped. Dropping means dropping
  /// the Dart reference only — never `dispose()`, which would pull the Rust
  /// object out from under a call that is already encoding its pointer. The
  /// finalizer releases it once nothing holds it, which is exactly the
  /// question we cannot answer here.
  static const _maxHeldSpecs = 8;

  /// The most recent decodes, newest last, for the packet-fanout memo. See
  /// [_memoisedDecode].
  final List<_DecodeMemo> _recentDecodes = [];

  /// How many recent decodes the memo keeps.
  ///
  /// One entry per (spec, service, characteristic) actively notifying is all
  /// it needs — an Airthings streams one combined packet to seven tiles — so
  /// this is generous for the real workload and small enough that the linear
  /// identity scan is cheaper than hashing anything.
  static const _maxRecentDecodes = 8;

  /// Whether this codec owns ONE connection's notification stream (see
  /// `bleSpecCodecProvider`): its decodes then reassemble frames a spec's
  /// declared envelope splits across packets. The process-wide codec is
  /// stateless and must stay so — it serves every device and group read.
  final bool streamDecoding;
  Future<void> _decodeTail = Future<void>.value();

  /// This connection's stream handles (`loadStreamSpec`), by spec text.
  /// Never one from [_handles], which are stateless and shared: Rust keeps
  /// the reassembly buffers inside the handle, so the handle IS the scope.
  final _streamHandles = <String, Future<handles.LoadedSpec>>{};

  /// The fragment each (service, characteristic) buffer was fed last, by
  /// identity. See [_decodeFragment].
  final _lastFragments = <String, _Fragment>{};

  RealSpecCodec({this.streamDecoding = false});

  /// Push one notification into its reassembly buffer — exactly once,
  /// however many widgets ask.
  ///
  /// Every subscriber to a characteristic is handed the same `List<int>`
  /// instance per notification (the BLE layer shares one notify per
  /// characteristic), and a raw GATT tile and an entity card for the same
  /// characteristic are both mounted at once. Pushing that fragment twice
  /// corrupts every split frame (head, head, tail, tail), so the second
  /// caller gets the first caller's answer.
  ///
  /// Not the bounded [_memoisedDecode]: an entry there can be evicted
  /// between two callers. Here there is one slot per normalized (service,
  /// characteristic) — the scope of a Rust reassembly buffer, so a UUID
  /// repeated under two services does not have one service's packet evict
  /// the other's — and a slot is only ever replaced by that buffer's next
  /// packet. A caller may omit the service, which Rust resolves to the spec's
  /// declaring one, so a match is looked for in every slot of the
  /// characteristic whose service does not contradict the caller's: identity
  /// of the bytes is what makes two calls one packet. A failed decode is kept
  /// too: its bytes were consumed, and retrying them would be the double
  /// push.
  Future<List<DecodedValueDto>> _decodeFragment(
    String yaml,
    String? serviceUuid,
    String charUuid,
    List<int> bytes,
  ) {
    final char = normalizeUuid(charUuid);
    final service = serviceUuid == null ? null : normalizeUuid(serviceUuid);
    final last = _lastFragments.values
        .where(
          (f) =>
              identical(f.bytes, bytes) &&
              f.char == char &&
              f.yaml == yaml &&
              (f.service == null || service == null || f.service == service),
        )
        .firstOrNull;
    final Future<List<DecodedValueDto>> result;
    if (last != null) {
      result = last.result;
    } else {
      result = _decodeStream(yaml, serviceUuid, charUuid, bytes);
      _lastFragments['${service ?? ''}|$char'] = _Fragment(
        yaml,
        service,
        char,
        bytes,
        result,
      );
    }
    // Each caller gets its own list, as from [_memoisedDecode].
    return result.then(List<DecodedValueDto>.of);
  }

  Future<List<DecodedValueDto>> _decodeStream(
    String yaml,
    String? serviceUuid,
    String charUuid,
    List<int> bytes,
  ) {
    final result = _decodeTail.then((_) async {
      // A parse failure propagates with the parser's own diagnostic, and is
      // not kept: held, it would be served to every later packet.
      final held = await _streamHandles.putIfAbsent(yaml, () {
        final loading = handles.loadStreamSpec(yaml: yaml);
        loading.then<void>(
          (_) {},
          onError: (Object _, StackTrace _) {
            if (identical(_streamHandles[yaml], loading)) {
              _streamHandles.remove(yaml);
            }
          },
        );
        return loading;
      });
      return held.decodeValue(
        serviceUuid: serviceUuid,
        charUuid: charUuid,
        bytes: bytes,
      );
    });
    _decodeTail = result.then<void>(
      (_) {},
      onError: (Object error, StackTrace stack) {},
    );
    return result;
  }

  /// The parse this codec holds for [yaml], or null when it holds none yet.
  ///
  /// Synchronous on purpose: the notification path must be able to choose
  /// between the handle and the by-value call without an extra event-loop
  /// turn.
  handles.LoadedSpec? _held(String? yaml) {
    if (yaml == null) return null;
    final held = _handles[yaml];
    // A handle a caller disposed is not usable and must not be served again.
    if (held != null && held.isDisposed) {
      _handles.remove(yaml);
      _handleOrder.remove(yaml);
      return null;
    }
    return held;
  }

  /// Start holding the parse for [yaml], if it is not held or being held
  /// already. Returns when the parse is available (or has failed).
  ///
  /// A parse failure is swallowed: the by-value path raises the same error
  /// with the same message for the same spec, and this call's only job is to
  /// make the NEXT call cheaper.
  Future<void> _holdSpec(String yaml) {
    final holding = _holding[yaml];
    if (holding != null) return holding;
    if (_handles.containsKey(yaml)) return Future.value();
    final future = () async {
      try {
        hold(yaml, await handles.loadSpec(yaml: yaml));
      } catch (_) {
        // Left unheld; the by-value path reports the failure.
      } finally {
        // removeWhere, not remove: `remove` hands back the future it
        // removed — this one — and discarding a future is exactly what the
        // analyzer is right to complain about everywhere else.
        _holding.removeWhere((key, _) => identical(key, yaml));
      }
    }();
    _holding[yaml] = future;
    return future;
  }

  /// File an already-built parse under [yaml].
  ///
  /// The catalogue calls this: a spec it has already parsed becomes the
  /// screen's handle with no second parse and no YAML crossing.
  void hold(String yaml, handles.LoadedSpec spec) {
    if (!_handles.containsKey(yaml)) _handleOrder.add(yaml);
    _handles[yaml] = spec;
    while (_handleOrder.length > _maxHeldSpecs) {
      _handles.remove(_handleOrder.removeAt(0));
    }
  }

  /// How many recent packets the decode memo is holding, and how many parses
  /// this codec holds. Both are internal bookkeeping with no caller in `lib`;
  /// the golden suite reads them to prove that a packet fanned out to seven
  /// widgets crosses the boundary once, and that a disposed parse is dropped.
  @visibleForTesting
  int get memoisedPacketCount => _recentDecodes.length;

  @visibleForTesting
  int get heldParseCount => _handles.length;

  @visibleForTesting
  int get streamParseCount => _streamHandles.length;

  /// Parse [yaml] now and hold it, so later calls about this same string
  /// instance ship a handle. For a caller that knows a spec is about to be
  /// used repeatedly; everything else warms itself on its first call.
  Future<void> prepareSpec(String yaml) => _holdSpec(yaml);

  @override
  Future<DeviceSpecDto> loadDeviceSpec(String yaml) =>
      rust.loadDeviceSpec(yaml: yaml);

  @override
  Future<SpecCatalogue> loadCatalogue(
    Map<String, String> specs, {
    void Function(int loaded, int total)? onProgress,
  }) => RustSpecCatalogue.load(this, specs, onProgress: onProgress);

  @override
  Future<List<String>> bleVariantNamesForDevice({
    required String yaml,
    required String deviceName,
    required List<String> serviceUuids,
  }) => rust.bleVariantNamesForDevice(
    specYaml: yaml,
    deviceName: deviceName,
    serviceUuids: serviceUuids,
  );

  @override
  Future<List<MatchResult>> matchDeviceToSpec({
    required List<DeviceSpecDto> specs,
    required String deviceName,
    required List<String> advertisedServiceUuids,
  }) => rust.matchDeviceToSpec(
    specs: specs,
    deviceName: deviceName,
    advertisedServiceUuids: advertisedServiceUuids,
  );

  @override
  Future<List<ScanMatch>> matchScannedDevice({
    required List<SpecIdentityDto> identities,
    required ScannedDeviceDto device,
  }) => rust.matchScannedDevice(identities: identities, device: device);

  @override
  Future<List<ScanMatch>> matchNetworkDevice({
    required List<SpecIdentityDto> identities,
    required NetworkDeviceDto device,
  }) => rust.matchNetworkDevice(identities: identities, device: device);

  @override
  Future<Uint8List> encodeCommand({
    String? specYaml,
    String? serviceUuid,
    required String charUuid,
    required String commandName,
    required Map<String, double> params,
  }) {
    final held = _held(specYaml);
    if (held != null) {
      return held.encodeCommand(
        serviceUuid: serviceUuid,
        charUuid: charUuid,
        commandName: commandName,
        params: params,
      );
    }
    if (specYaml != null) unawaited(_holdSpec(specYaml));
    return rust.encodeCommand(
      specYaml: specYaml,
      serviceUuid: serviceUuid,
      charUuid: charUuid,
      commandName: commandName,
      params: params,
    );
  }

  @override
  Future<List<Uint8List>> encodeCommandWritesWithCredentials({
    required String specYaml,
    String? serviceUuid,
    required String charUuid,
    required String commandName,
    required Map<String, double> params,
    required Map<String, List<int>> credentials,
  }) => rust.encodeCommandWritesWithCredentials(
    specYaml: specYaml,
    serviceUuid: serviceUuid,
    charUuid: charUuid,
    commandName: commandName,
    params: params,
    credentials: {
      for (final e in credentials.entries) e.key: Uint8List.fromList(e.value),
    },
  );

  @override
  Future<List<Uint8List>> encodeCommandWrites({
    String? specYaml,
    String? serviceUuid,
    required String charUuid,
    required String commandName,
    required Map<String, double> params,
  }) {
    final held = _held(specYaml);
    if (held != null) {
      return held.encodeCommandWrites(
        serviceUuid: serviceUuid,
        charUuid: charUuid,
        commandName: commandName,
        params: params,
      );
    }
    if (specYaml != null) unawaited(_holdSpec(specYaml));
    return rust.encodeCommandWrites(
      specYaml: specYaml,
      serviceUuid: serviceUuid,
      charUuid: charUuid,
      commandName: commandName,
      params: params,
    );
  }

  @override
  Future<List<DecodedValueDto>> decodeValue({
    String? specYaml,
    String? serviceUuid,
    required String charUuid,
    required List<int> bytes,
  }) {
    if (streamDecoding && specYaml != null) {
      return _decodeFragment(specYaml, serviceUuid, charUuid, bytes);
    }
    // The hot one. A notify-driven sensor tile lands here several times a
    // second, once per subscribed widget, and every one of those used to
    // re-encode the whole spec on the UI isolate to decode a few bytes.
    // Held handles are stateless (`loadSpec`), so the warm door and the cold
    // one answer alike: a frame split across packets is reassembled only by
    // a connection's own stream codec, never in this shared cache.
    final held = _held(specYaml);
    if (held != null) {
      return _memoisedDecode(
        specYaml,
        serviceUuid,
        charUuid,
        bytes,
        () => held.decodeValue(
          serviceUuid: serviceUuid,
          charUuid: charUuid,
          bytes: bytes,
        ),
      );
    }
    if (specYaml != null) unawaited(_holdSpec(specYaml));
    return _memoisedDecode(
      specYaml,
      serviceUuid,
      charUuid,
      bytes,
      () => rust.decodeValue(
        specYaml: specYaml,
        serviceUuid: serviceUuid,
        charUuid: charUuid,
        bytes: bytes,
      ),
    );
  }

  /// One decode per packet, however many widgets ask for it.
  ///
  /// The BLE layer refcounts a notify subscription at the CCCD, so one
  /// notification is delivered to every subscriber as THE SAME `List<int>`
  /// instance — and on an Airthings that is six sensor tiles plus the raw
  /// service card all decoding the one combined packet, which was six extra
  /// crossings of the boundary for an answer already computed.
  ///
  /// Keyed by identity throughout (the byte list, the spec text), so the memo
  /// can only serve a caller that was handed the very object a previous
  /// caller decoded. Equal-but-distinct bytes miss and decode again, which is
  /// the safe direction: a device that sends the same bytes twice gets two
  /// decodes rather than one stale answer.
  ///
  /// Each caller gets its own list, so a consumer that sorts or trims what it
  /// was given cannot reach into another widget's reading.
  Future<List<DecodedValueDto>> _memoisedDecode(
    String? specYaml,
    String? serviceUuid,
    String charUuid,
    List<int> bytes,
    Future<List<DecodedValueDto>> Function() decode,
  ) {
    for (final memo in _recentDecodes) {
      if (memo.matches(specYaml, serviceUuid, charUuid, bytes)) {
        return memo.result.then(List<DecodedValueDto>.of);
      }
    }
    final result = decode();
    _recentDecodes.add(
      _DecodeMemo(specYaml, serviceUuid, charUuid, bytes, result),
    );
    if (_recentDecodes.length > _maxRecentDecodes) _recentDecodes.removeAt(0);
    // A failed decode must not be remembered: the next notification on that
    // characteristic deserves its own attempt, and a caller that retries the
    // same packet after a transient failure should get a real call.
    return result
        .catchError((Object error, StackTrace stack) {
          _recentDecodes.removeWhere((memo) => identical(memo.result, result));
          throw error;
        })
        .then(List<DecodedValueDto>.of);
  }

  @override
  Future<List<ServiceDto>> identifyStandardProfiles(
    List<String> serviceUuids,
  ) => rust.identifyStandardProfiles(serviceUuids: serviceUuids);

  @override
  Future<List<DecodedValueDto>> decodeStandardValue({
    required String serviceUuid,
    required String charUuid,
    List<List<int>> recent = const [],
    required List<int> bytes,
  }) => rust.decodeStandardValue(
    serviceUuid: serviceUuid,
    charUuid: charUuid,
    recent: [for (final frame in recent) Uint8List.fromList(frame)],
    bytes: bytes,
  );

  @override
  Future<EntityWriteDto> encodeEntityValue({
    required String specYaml,
    required String entityName,
    int? entityIndex,
    required double value,
    List<int>? current,
  }) {
    if (current != null) {
      return rust.encodeEntityValueInto(
        specYaml: specYaml,
        entityName: entityName,
        entityIndex: entityIndex,
        value: value,
        current: current,
      );
    }
    final held = _held(specYaml);
    if (held != null) {
      return held.encodeEntityValue(
        entityName: entityName,
        entityIndex: entityIndex,
        value: value,
      );
    }
    unawaited(_holdSpec(specYaml));
    return rust.encodeEntityValue(
      specYaml: specYaml,
      entityName: entityName,
      entityIndex: entityIndex,
      value: value,
    );
  }

  @override
  Future<ImageWritePlanDto> encodeImageFrame({
    required String specYaml,
    required int width,
    required int height,
    required List<int> rgb,
    required int frameIndex,
    required int maxPayloadPerWrite,
    Map<String, int> options = const {},
  }) => options.isEmpty
      ? rust.encodeImageFrame(
          specYaml: specYaml,
          width: width,
          height: height,
          rgb: rgb,
          frameIndex: frameIndex,
          maxPayloadPerWrite: maxPayloadPerWrite,
        )
      : rust.encodeImageFrameWithOptions(
          specYaml: specYaml,
          width: width,
          height: height,
          rgb: rgb,
          maxPayloadPerWrite: maxPayloadPerWrite,
          options: options,
        );

  @override
  Future<ImageWritePlanDto> encodeImageAnimation({
    required String specYaml,
    required int width,
    required int height,
    required List<List<int>> frames,
    required int delayMs,
    required int maxPayloadPerWrite,
  }) => rust.encodeImageAnimation(
    specYaml: specYaml,
    width: width,
    height: height,
    frames: [for (final f in frames) Uint8List.fromList(f)],
    delayMs: delayMs,
    maxPayloadPerWrite: maxPayloadPerWrite,
  );

  @override
  Future<PanelProbeDto?> panelProbe({
    required String specYaml,
    required int localSecondsOfDay,
  }) =>
      rust.panelProbe(specYaml: specYaml, localSecondsOfDay: localSecondsOfDay);

  @override
  Future<ImageWritePlanDto?> encodeCommandExchange({
    String? specYaml,
    String? serviceUuid,
    required String charUuid,
    required String commandName,
    required Map<String, double> params,
    required int maxPayloadPerWrite,
  }) => rust.encodeCommandExchange(
    specYaml: specYaml,
    serviceUuid: serviceUuid,
    charUuid: charUuid,
    commandName: commandName,
    params: params,
    maxPayloadPerWrite: maxPayloadPerWrite,
  );

  @override
  Future<String?> standardCommandNeeds({
    required String serviceUuid,
    required String charUuid,
  }) => rust.standardCommandNeeds(serviceUuid: serviceUuid, charUuid: charUuid);

  @override
  Future<ImageWritePlanDto> encodeStandardCommand({
    required String serviceUuid,
    required String charUuid,
    required String commandName,
    required Map<String, double> params,
    required List<int> state,
  }) => rust.encodeStandardCommand(
    serviceUuid: serviceUuid,
    charUuid: charUuid,
    commandName: commandName,
    params: params,
    state: state,
  );

  @override
  Future<List<DigitalStateDto>> decodeDigitals(List<int> bytes, {int? count}) =>
      rust.decodeDigitals(bytes: bytes, count: count);

  @override
  Future<List<int>> encodeDigital({
    required int count,
    required int index,
    required bool on,
  }) => rust.encodeDigital(count: count, index: index, on_: on);

  @override
  Future<AnalogFormatDto> describeAnalog({
    List<int>? presentation,
    List<int>? validRange,
  }) => rust.describeAnalog(
    presentation: _bytesOrNull(presentation),
    validRange: _bytesOrNull(validRange),
  );

  @override
  Future<double?> decodeAnalog(List<int> bytes, {List<int>? presentation}) =>
      rust.decodeAnalog(bytes: bytes, presentation: _bytesOrNull(presentation));

  @override
  Future<List<int>> encodeAnalog(
    double value, {
    List<int>? presentation,
    List<int>? validRange,
  }) => rust.encodeAnalog(
    value: value,
    presentation: _bytesOrNull(presentation),
    validRange: _bytesOrNull(validRange),
  );

  static Uint8List? _bytesOrNull(List<int>? bytes) =>
      bytes == null ? null : Uint8List.fromList(bytes);

  @override
  Future<PanelResolutionDto?> panelResolutionFromReply({
    required String specYaml,
    required List<List<int>> notifications,
  }) => rust.panelResolutionFromReply(
    specYaml: specYaml,
    notifications: [for (final n in notifications) Uint8List.fromList(n)],
  );

  @override
  Future<PanelResolutionDto?> advertisedResolution({
    required String specYaml,
    required Map<int, List<int>> manufacturerData,
  }) => rust.advertisedResolution(
    specYaml: specYaml,
    manufacturerData: [
      for (final e in manufacturerData.entries)
        (e.key, Uint8List.fromList(e.value)),
    ],
  );

  @override
  Future<PanelResolutionDto?> deviceInfoResolution({
    required List<List<int>> notifications,
  }) => rust.deviceInfoResolution(
    notifications: [for (final n in notifications) Uint8List.fromList(n)],
  );

  @override
  Future<NetworkEntitySurfaceDto> networkEntitiesForDevice({
    required String specYaml,
    required List<String> ssdpTargets,
    List<String> knownVariants = const [],
  }) => rust.networkEntitiesForVariants(
    specYaml: specYaml,
    ssdpTargets: ssdpTargets,
    variants: knownVariants,
  );

  @override
  Future<NetworkEntitySurfaceDto> networkEntitiesForStateKeys({
    required String specYaml,
    required List<String> ssdpTargets,
    required Map<String, Map<String, String>> stateKeys,
  }) => rust.networkEntitiesForStateKeys(
    specYaml: specYaml,
    ssdpTargets: ssdpTargets,
    stateKeys: stateKeys,
  );

  @override
  Future<NetworkCapabilitiesDto> networkCapabilities({
    required String specYaml,
  }) => rust.networkCapabilities(specYaml: specYaml);

  @override
  Future<List<NetworkCredentialDto>> credentialsForDevice(String specYaml) =>
      rust.credentialsForDevice(specYaml: specYaml);

  @override
  Future<NetworkPinPairingDto?> networkPinPairing(String specYaml) =>
      rust.networkPinPairing(specYaml: specYaml);

  @override
  Future<String> deriveCredentialValue({
    required String derivation,
    required String value,
  }) => rust.deriveCredentialValue(derivation: derivation, value: value);

  @override
  Future<SoapRequestDto> renderNetworkCommand({
    required String specYaml,
    required String commandName,
    required Map<String, String> values,
  }) => rust.renderNetworkCommand(
    specYaml: specYaml,
    commandName: commandName,
    values: values,
  );

  @override
  Future<HttpRequestDto> renderNetworkHttpCommand({
    required String specYaml,
    required String commandName,
    required Map<String, String> values,
  }) => rust.renderNetworkHttpCommand(
    specYaml: specYaml,
    commandName: commandName,
    values: values,
  );

  @override
  Future<HttpRequestDto> renderNetworkHttpStateRequest({
    required String specYaml,
    required String stateCommand,
    required Map<String, String> values,
  }) {
    // The network side's hot path: every open network device re-renders this
    // on a four-second poll, per entity.
    final held = _held(specYaml);
    if (held != null) {
      return held.renderNetworkHttpStateRequest(
        stateCommand: stateCommand,
        values: values,
      );
    }
    unawaited(_holdSpec(specYaml));
    return rust.renderNetworkHttpStateRequest(
      specYaml: specYaml,
      stateCommand: stateCommand,
      values: values,
    );
  }

  @override
  Future<List<StateTopicFallbackDto>> specStateTopicFallbacks({
    required String specYaml,
  }) => rust.specStateTopicFallbacks(specYaml: specYaml);

  @override
  Future<BleHandshakeDto> specBleHandshake({required String specYaml}) =>
      rust.specBleHandshake(specYaml: specYaml);

  @override
  Future<List<NetworkInstanceDto>> listNetworkInstances({
    required String specYaml,
    required String entityName,
    required String stateReply,
  }) {
    final held = _held(specYaml);
    if (held != null) {
      return held.listNetworkInstances(
        entityName: entityName,
        stateReply: stateReply,
      );
    }
    unawaited(_holdSpec(specYaml));
    return rust.listNetworkInstances(
      specYaml: specYaml,
      entityName: entityName,
      stateReply: stateReply,
    );
  }

  @override
  Future<List<NetworkRoleReadingDto>> readNetworkInstance({
    required String specYaml,
    required String entityName,
    required String stateReply,
    required String instanceId,
  }) {
    final held = _held(specYaml);
    if (held != null) {
      return held.readNetworkInstance(
        entityName: entityName,
        stateReply: stateReply,
        instanceId: instanceId,
      );
    }
    unawaited(_holdSpec(specYaml));
    return rust.readNetworkInstance(
      specYaml: specYaml,
      entityName: entityName,
      stateReply: stateReply,
      instanceId: instanceId,
    );
  }

  @override
  Future<SoapRequestDto> renderNetworkStateRequest({
    required String specYaml,
    required String stateCommand,
  }) {
    final held = _held(specYaml);
    if (held != null) {
      return held.renderNetworkStateRequest(stateCommand: stateCommand);
    }
    unawaited(_holdSpec(specYaml));
    return rust.renderNetworkStateRequest(
      specYaml: specYaml,
      stateCommand: stateCommand,
    );
  }

  @override
  Future<YeelightRequestDto> renderNetworkYeelightCommand({
    required String specYaml,
    required String commandName,
    required Map<String, String> values,
  }) => rust.renderNetworkYeelightCommand(
    specYaml: specYaml,
    commandName: commandName,
    values: values,
  );

  @override
  Future<YeelightRequestDto> renderNetworkYeelightStateRequest({
    required String specYaml,
    required String stateCommand,
  }) => rust.renderNetworkYeelightStateRequest(
    specYaml: specYaml,
    stateCommand: stateCommand,
  );

  @override
  Future<List<int>> yeelightEncodeLine({required String json}) =>
      rust.yeelightEncodeLine(json: json);

  @override
  Future<YeelightReplyDto> yeelightDecodeReply({
    required String requestJson,
    required String line,
  }) => rust.yeelightDecodeReply(requestJson: requestJson, line: line);

  @override
  Future<PlainLanRequestDto> renderNetworkPlainCommand({
    required String specYaml,
    required String commandName,
    required Map<String, String> values,
  }) => rust.renderNetworkPlainCommand(
    specYaml: specYaml,
    commandName: commandName,
    values: values,
  );

  @override
  Future<PlainLanRequestDto> renderNetworkPlainStateRequest({
    required String specYaml,
    required String stateCommand,
  }) => rust.renderNetworkPlainStateRequest(
    specYaml: specYaml,
    stateCommand: stateCommand,
  );

  @override
  Future<PlainLanReplyDto> plainLanDecodeReply({required List<int> payload}) =>
      rust.plainLanDecodeReply(payload: payload);

  @override
  Future<PlainLanReplyDto> plainLanDecodeBinaryReply({
    required List<int> request,
    required List<int> payload,
  }) => rust.plainLanDecodeBinaryReply(request: request, payload: payload);

  @override
  Future<Uint8List> plainLanSettle({
    required PlainLanFrameDto frame,
    required Map<String, String> fields,
  }) => rust.plainLanSettle(frame: frame, fields: fields);

  @override
  Future<String?> plainLanRefusal({
    required List<int> payload,
    required Map<String, String> fields,
  }) => rust.plainLanRefusal(payload: payload, fields: fields);

  @override
  Future<Map<String, String>?> binaryDiscoveryFields({
    required List<int> datagram,
  }) => rust.binaryDiscoveryFields(datagram: datagram);

  @override
  Future<String> renderNetworkWebsocketQuery({
    required String specYaml,
    required String uri,
    required int requestId,
  }) => rust.renderNetworkWebsocketQuery(
    specYaml: specYaml,
    uri: uri,
    requestId: requestId,
  );

  @override
  Future<Uint8List?> plainLanAddress({
    required List<int> payload,
    required PlainLanAskDto ask,
    required List<int> answer,
  }) => rust.plainLanAddress(payload: payload, ask: ask, answer: answer);

  @override
  Future<PlainLanReplyDto> plainLanDecodeTaggedReply({
    required List<int> payload,
  }) => rust.plainLanDecodeTaggedReply(payload: payload);

  @override
  Future<PlainLanReplyDto> plainLanDecodeSlipReply({
    required List<int> payload,
    required Map<int, String> names,
  }) => rust.plainLanDecodeSlipReply(payload: payload, names: names);

  @override
  Future<List<LimitlessledFrameDto>> renderNetworkLimitlessledCommand({
    required String specYaml,
    required String commandName,
    required Map<String, String> values,
  }) => rust.renderNetworkLimitlessledCommand(
    specYaml: specYaml,
    commandName: commandName,
    values: values,
  );

  @override
  Future<Uint8List> renderNetworkPopledCommand({
    required String specYaml,
    required String commandName,
    required Map<String, String> values,
  }) => rust.renderNetworkPopledCommand(
    specYaml: specYaml,
    commandName: commandName,
    values: values,
  );

  @override
  Future<PopledUdpSendDto> popledUdpFrame({
    required int seq,
    required List<int> body,
  }) => rust.popledUdpFrame(seq: seq, body: body);

  @override
  Future<List<PopledUdpReplyDto>> popledUdpReadReplies({
    required List<Uint8List> datagrams,
  }) => rust.popledUdpReadReplies(datagrams: datagrams);

  @override
  Future<Map<String, String>?> popledUdpDiscoveryFields({
    required List<int> datagram,
  }) => rust.popledUdpDiscoveryFields(datagram: datagram);

  @override
  Future<Uint8List> popledUdpPanelQuery() => rust.popledUdpPanelQuery();

  @override
  Future<List<Uint8List>> popledUdpUploadBodies({
    required String specYaml,
    required int width,
    required int height,
    required List<Uint8List> frames,
    required int delayMs,
  }) => rust.popledUdpUploadBodies(
    specYaml: specYaml,
    width: width,
    height: height,
    frames: frames,
    delayMs: delayMs,
  );

  @override
  Future<List<String>?> parseSensemeDiscoveryReply({
    required List<int> datagram,
  }) => rust.parseSensemeDiscoveryReply(datagram: datagram);

  @override
  Future<KasaRequestDto> renderNetworkKasaCommand({
    required String specYaml,
    required String commandName,
    required Map<String, String> values,
  }) => rust.renderNetworkKasaCommand(
    specYaml: specYaml,
    commandName: commandName,
    values: values,
  );

  @override
  Future<KasaRequestDto> renderNetworkKasaStateRequest({
    required String specYaml,
    required String stateCommand,
  }) => rust.renderNetworkKasaStateRequest(
    specYaml: specYaml,
    stateCommand: stateCommand,
  );

  @override
  Future<List<int>> kasaEncodeFrame({required String json}) =>
      rust.kasaEncodeFrame(json: json);

  @override
  Future<String> kasaDecodeFrame({required List<int> frame}) =>
      rust.kasaDecodeFrame(frame: frame);

  @override
  Future<List<int>> kasaEncryptDatagram({required String json}) =>
      rust.kasaEncryptDatagram(json: json);

  @override
  Future<String> kasaDecodeDatagram({required List<int> datagram}) =>
      rust.kasaDecodeDatagram(datagram: datagram);

  @override
  Future<TuyaBroadcastDto?> tuyaParseBroadcast({required List<int> datagram}) =>
      rust.tuyaParseBroadcast(datagram: datagram);

  @override
  Future<RabbitAirRequestDto> renderNetworkRabbitAirCommand({
    required String specYaml,
    required String commandName,
    required Map<String, String> values,
    required int requestId,
    required int deviceTs,
  }) => rust.renderNetworkRabbitAirCommand(
    specYaml: specYaml,
    commandName: commandName,
    values: values,
    requestId: requestId,
    deviceTs: deviceTs,
  );

  @override
  Future<RabbitAirRequestDto> renderNetworkRabbitAirStateRequest({
    required String specYaml,
    required String stateCommand,
    required int requestId,
    required int deviceTs,
  }) => rust.renderNetworkRabbitAirStateRequest(
    specYaml: specYaml,
    stateCommand: stateCommand,
    requestId: requestId,
    deviceTs: deviceTs,
  );

  @override
  Future<int> rabbitAirPort() => rust.rabbitAirPort();

  @override
  Future<List<int>> rabbitAirEncryptDatagram({
    required String userKey,
    required String plaintext,
  }) => rust.rabbitAirEncryptDatagram(userKey: userKey, plaintext: plaintext);

  @override
  Future<String> rabbitAirDecryptDatagram({
    required String userKey,
    required List<int> datagram,
  }) => rust.rabbitAirDecryptDatagram(userKey: userKey, datagram: datagram);

  @override
  Future<int> rabbitAirTimeSyncOffset({
    required String replyJson,
    required int localNowSecs,
  }) => rust.rabbitAirTimeSyncOffset(
    replyJson: replyJson,
    localNowSecs: localNowSecs,
  );

  @override
  Future<List<List<int>>> rabbitAirBleFrame({
    required List<int> payload,
    required int chunkSize,
  }) => rust.rabbitAirBleFrame(payload: payload, chunkSize: chunkSize);

  @override
  Future<int?> rabbitAirBleExpectedPayloadLen({
    required List<int> firstChunk,
  }) => rust.rabbitAirBleExpectedPayloadLen(firstChunk: firstChunk);

  @override
  Future<String> renderRabbitAirSetupEnvelope({
    required int id,
    required int cmd,
    String? dataJson,
  }) => rust.renderRabbitAirSetupEnvelope(id: id, cmd: cmd, dataJson: dataJson);

  @override
  Future<String> rabbitAirGenerateUserKey() => rust.rabbitAirGenerateUserKey();

  @override
  Future<String> rabbitAirBleServiceUuid() => rust.rabbitAirBleServiceUuid();

  @override
  Future<String> rabbitAirBleCommandCharacteristicUuid() =>
      rust.rabbitAirBleCommandCharacteristicUuid();

  @override
  Future<int> rabbitAirBleMtu() => rust.rabbitAirBleMtu();
  @override
  Future<List<int>> roombaDiscoveryProbe() => rust.roombaDiscoveryProbe();

  @override
  Future<RoombaAnnouncementDto?> roombaParseAnnouncement({
    required List<int> datagram,
  }) => rust.roombaParseAnnouncement(datagram: datagram);

  @override
  Future<List<int>> roombaPasswordProbe() => rust.roombaPasswordProbe();

  @override
  Future<String> roombaParsePasswordReply({required List<int> reply}) =>
      rust.roombaParsePasswordReply(reply: reply);

  @override
  Future<RoombaRequestDto> renderNetworkRoombaCommand({
    required String specYaml,
    required String commandName,
    required int epochSeconds,
  }) => rust.renderNetworkRoombaCommand(
    specYaml: specYaml,
    commandName: commandName,
    epochSeconds: epochSeconds,
  );

  @override
  Future<Map<String, String>> roombaStateFields({required String payload}) =>
      rust.roombaStateFields(payload: payload);

  @override
  Future<List<int>> roombaConnectPacket({
    required String blid,
    required String password,
  }) => rust.roombaConnectPacket(blid: blid, password: password);

  @override
  Future<WebSocketSurfaceDto?> websocketSurface(String specYaml) =>
      rust.websocketSurface(specYaml: specYaml);

  @override
  Future<WebSocketFrameDto> renderNetworkWebsocketCommand({
    required String specYaml,
    required String commandName,
    required Map<String, String> values,
    required int requestId,
  }) => rust.renderNetworkWebsocketCommand(
    specYaml: specYaml,
    commandName: commandName,
    values: values,
    requestId: requestId,
  );

  @override
  Future<List<int>> mqttConnectPacket({
    required String clientId,
    String? username,
    String? password,
  }) => rust.mqttConnectPacket(
    clientId: clientId,
    username: username,
    password: password,
  );

  @override
  Future<MqttRequestDto> renderNetworkMqttCommand({
    required String specYaml,
    required String commandName,
    required Map<String, String> values,
  }) => rust.renderNetworkMqttCommand(
    specYaml: specYaml,
    commandName: commandName,
    values: values,
  );

  @override
  Future<String> fillMqttStateTopic({
    required String topic,
    required Map<String, String> values,
  }) => rust.fillMqttStateTopic(topic: topic, values: values);

  @override
  Future<List<int>> mqttSubscribePacket({
    required String topic,
    required int packetId,
  }) => rust.mqttSubscribePacket(topic: topic, packetId: packetId);

  @override
  Future<List<int>> mqttPublishPacket({
    required String topic,
    required List<int> payload,
  }) => rust.mqttPublishPacket(topic: topic, payload: payload);

  @override
  Future<List<int>> mqttPingreqPacket() => rust.mqttPingreqPacket();

  @override
  Future<List<int>> mqttDisconnectPacket() => rust.mqttDisconnectPacket();

  @override
  Future<MqttParsedDto> mqttParseIncoming({required List<int> buffer}) =>
      rust.mqttParseIncoming(buffer: buffer);

  @override
  Future<NetworkReadingDto?> readNetworkEntity({
    required String specYaml,
    required String entityName,
    required Map<String, String> returned,
  }) {
    // The other half of the four-second poll: one of these per entity per
    // tick, each of which re-sent the spec.
    final held = _held(specYaml);
    if (held != null) {
      return held.readNetworkEntity(entityName: entityName, returned: returned);
    }
    unawaited(_holdSpec(specYaml));
    return rust.readNetworkEntity(
      specYaml: specYaml,
      entityName: entityName,
      returned: returned,
    );
  }

  @override
  Future<List<NetworkRoleReadingDto>> readNetworkEntityRoles({
    required String specYaml,
    required String entityName,
    required Map<String, String> returned,
  }) {
    // A light's half of the poll, beside readNetworkEntity: the held spec,
    // not the YAML again.
    final held = _held(specYaml);
    if (held != null) {
      return held.readNetworkEntityRoles(
        entityName: entityName,
        returned: returned,
      );
    }
    unawaited(_holdSpec(specYaml));
    return rust.readNetworkEntityRoles(
      specYaml: specYaml,
      entityName: entityName,
      returned: returned,
    );
  }

  @override
  Future<StoredUploadPlanDto> encodeStoredImage({
    required String specYaml,
    int? maxWrite,
    required int width,
    required int height,
    required List<int> rgb,
    required String name,
    required int cid,
    required int timeSecs,
    required String scroll,
    required int speed,
    required int sequence,
  }) => rust.encodeStoredImage(
    specYaml: specYaml,
    maxWrite: maxWrite,
    width: width,
    height: height,
    rgb: rgb,
    name: name,
    cid: cid,
    timeSecs: timeSecs,
    scroll: scroll,
    speed: speed,
    sequence: sequence,
  );

  @override
  Future<StoredUploadPlanDto> encodeStoredText({
    required String specYaml,
    int? maxWrite,
    required int textWidth,
    required int textHeight,
    required List<int> bits,
    required String name,
    required int cid,
    required int timeSecs,
    required String scroll,
    required int speed,
    required int sequence,
  }) => rust.encodeStoredText(
    specYaml: specYaml,
    maxWrite: maxWrite,
    textWidth: textWidth,
    textHeight: textHeight,
    bits: bits,
    name: name,
    cid: cid,
    timeSecs: timeSecs,
    scroll: scroll,
    speed: speed,
    sequence: sequence,
  );

  @override
  Future<StoredUploadPlanDto> encodeStoredAnimation({
    required String specYaml,
    int? maxWrite,
    required int width,
    required int height,
    required List<List<int>> frames,
    required String name,
    required int cid,
    required int frameMs,
    required int sequence,
  }) => rust.encodeStoredAnimation(
    specYaml: specYaml,
    maxWrite: maxWrite,
    width: width,
    height: height,
    frames: frames.map(Uint8List.fromList).toList(),
    name: name,
    cid: cid,
    frameMs: frameMs,
    sequence: sequence,
  );

  @override
  Future<List<StoredUploadEventDto>> decodeStoredUploadEvents({
    required String specYaml,
    required List<List<int>> notifications,
  }) => rust.decodeStoredUploadEvents(
    specYaml: specYaml,
    notifications: [for (final n in notifications) Uint8List.fromList(n)],
  );

  @override
  Future<StoredUploadEventDto?> decodeStoredUploadEvent({
    required String specYaml,
    required List<int> bytes,
  }) => rust.decodeStoredUploadEvent(
    specYaml: specYaml,
    bytes: Uint8List.fromList(bytes),
  );

  @override
  Future<StoredPlayDto> encodeStoredPlay({
    required String specYaml,
    required int cid,
    required int sequence,
  }) => rust.encodeStoredPlay(specYaml: specYaml, cid: cid, sequence: sequence);

  @override
  Future<int> lifxPort() => rust.lifxPort();

  @override
  Future<Uint8List> renderLifxCommand({
    required String action,
    required Map<String, double> params,
    required String targetMac,
    required int sequence,
  }) => rust.renderLifxCommand(
    action: action,
    params: params,
    targetMac: targetMac,
    sequence: sequence,
  );

  @override
  Future<Uint8List> buildLifxDiscoveryProbe({required int sequence}) =>
      rust.buildLifxDiscoveryProbe(sequence: sequence);

  @override
  Future<Uint8List> buildLifxStateRequest({
    required String targetMac,
    required int sequence,
  }) => rust.buildLifxStateRequest(targetMac: targetMac, sequence: sequence);

  @override
  Future<Uint8List> buildLifxZonesRequest({
    required String targetMac,
    required int start,
    required int end,
    required int sequence,
  }) => rust.buildLifxZonesRequest(
    targetMac: targetMac,
    start: start,
    end: end,
    sequence: sequence,
  );

  @override
  Future<LifxServiceDto> parseLifxStateService({required List<int> bytes}) =>
      rust.parseLifxStateService(bytes: bytes);

  @override
  Future<LifxStateDto> decodeLifxState({required List<int> bytes}) =>
      rust.decodeLifxState(bytes: bytes);

  @override
  Future<LifxZonesDto> decodeLifxZones({required List<int> bytes}) =>
      rust.decodeLifxZones(bytes: bytes);

  @override
  Future<int> lifxDefaultSecurity() => rust.lifxDefaultSecurity();

  @override
  Future<Uint8List> buildLifxGetAccessPoints({required int sequence}) =>
      rust.buildLifxGetAccessPoints(sequence: sequence);

  @override
  Future<Uint8List> renderLifxSetAccessPoint({
    required String ssid,
    required String password,
    required int security,
    required int sequence,
  }) => rust.renderLifxSetAccessPoint(
    ssid: ssid,
    password: password,
    security: security,
    sequence: sequence,
  );

  @override
  Future<LifxAccessPointDto> decodeLifxAccessPoint({
    required List<int> bytes,
  }) => rust.decodeLifxAccessPoint(bytes: bytes);

  @override
  Future<List<SoftApProfileDto>> softApProfiles(List<String> specYamls) =>
      rust.softApProfiles(specYamls: specYamls);

  @override
  Future<SetupInstructionsDto?> setupInstructions(String specYaml) =>
      rust.setupInstructions(specYaml: specYaml);

  @override
  Future<List<BleProvisioningProfileDto>> bleProvisioningProfiles(
    List<String> specYamls,
  ) => rust.bleProvisioningProfiles(specYamls: specYamls);

  @override
  Future<int?> matchBleProvisioningName({
    required List<BleProvisioningProfileDto> profiles,
    required String advertisedName,
  }) => rust.matchBleProvisioningName(
    profiles: profiles,
    advertisedName: advertisedName,
  );

  @override
  Future<int?> matchSoftApSsid({
    required List<SoftApProfileDto> profiles,
    required String ssid,
  }) => rust.matchSoftApSsid(profiles: profiles, ssid: ssid);

  @override
  Future<List<WemoConnectAttemptDto>> renderWemoConnectRequests({
    required String specYaml,
    required String metaInfo,
    required String ssid,
    required String auth,
    required String encrypt,
    required String channel,
    required String passphrase,
    int? rtos,
    int? iot,
  }) => rust.renderWemoConnectRequests(
    specYaml: specYaml,
    metaInfo: metaInfo,
    ssid: ssid,
    auth: auth,
    encrypt: encrypt,
    channel: channel,
    passphrase: passphrase,
    rtos: rtos,
    iot: iot,
  );

  @override
  Future<WemoJoinStatus> wemoNetworkStatus({required String code}) =>
      rust.wemoNetworkStatus(code: code);

  @override
  Future<List<WemoAccessPointDto>> parseWemoApList({required String apList}) =>
      rust.parseWemoApList(apList: apList);

  @override
  Future<PlaylistWritesDto> encodeSetPlaylist({
    required String specYaml,
    required List<int> cids,
    required List<int> slots,
    required int sequence,
  }) => rust.encodeSetPlaylist(
    specYaml: specYaml,
    cids: cids,
    slots: slots,
    sequence: sequence,
  );

  @override
  Future<List<EffectEntryDto>> decodeEffectList({
    required String specYaml,
    required List<int> bytes,
  }) => rust.decodeEffectList(
    specYaml: specYaml,
    bytes: Uint8List.fromList(bytes),
  );

  @override
  Future<StoredPlayDto> encodePlaySpeed({
    required String specYaml,
    required int speed,
    required int sequence,
  }) => rust.encodePlaySpeed(
    specYaml: specYaml,
    speed: speed,
    sequence: sequence,
  );

  @override
  Future<StoredPlayDto> encodeAutorunMode({
    required String specYaml,
    required int mode,
    required int sequence,
  }) => rust.encodeAutorunMode(
    specYaml: specYaml,
    mode: mode,
    sequence: sequence,
  );

  @override
  Future<StoredPlayDto> encodeBookmarkEnable({
    required String specYaml,
    required int listId,
    required int sequence,
  }) => rust.encodeBookmarkEnable(
    specYaml: specYaml,
    listId: listId,
    sequence: sequence,
  );

  @override
  Future<StoredPlayDto> encodeBookmarkClear({
    required String specYaml,
    required int listId,
    required int sequence,
  }) => rust.encodeBookmarkClear(
    specYaml: specYaml,
    listId: listId,
    sequence: sequence,
  );

  @override
  Future<StoredPlayDto> encodeRemoveApp({
    required String specYaml,
    required int cid,
    required int sequence,
  }) => rust.encodeRemoveApp(specYaml: specYaml, cid: cid, sequence: sequence);

  @override
  Future<StoredPlayDto> encodeRemoveAllApps({
    required String specYaml,
    required int sequence,
  }) => rust.encodeRemoveAllApps(specYaml: specYaml, sequence: sequence);

  @override
  Future<Uint8List> brotherQlStatusRequest() => rust.brotherQlStatusRequest();

  @override
  Future<BrotherQlStatusDto> decodeBrotherQlStatus({
    required List<int> reply,
  }) => rust.decodeBrotherQlStatus(reply: reply);

  @override
  Future<Uint8List> renderBrotherQlTestLabel({
    required String specYaml,
    required BrotherQlJobParamsDto params,
  }) => rust.renderBrotherQlTestLabel(specYaml: specYaml, params: params);

  @override
  Future<CameraDto?> cameraForDevice({required String specYaml}) =>
      rust.cameraForDevice(specYaml: specYaml);

  @override
  Future<RasterPrintDto?> rasterPrintForSpec({
    required String specYaml,
    String? variant,
  }) => print_rust.rasterPrintForSpec(specYaml: specYaml, variant: variant);

  @override
  Future<ImageWritePlanDto> encodePrintJob({
    required String specYaml,
    required int width,
    required int height,
    required List<int> rgb,
    required int maxPayloadPerWrite,
    int? density,
    int? paperType,
  }) => print_rust.encodePrintJob(
    specYaml: specYaml,
    width: width,
    height: height,
    rgb: rgb,
    maxPayloadPerWrite: maxPayloadPerWrite,
    density: density,
    paperType: paperType,
  );

  @override
  Future<Uint8List> prepareMonoRaster({
    required Uint8List rgba,
    required int width,
    required int height,
    required PrintDither dither,
    required int threshold,
  }) => print_rust.preparePrintRaster(
    rgba: rgba,
    width: width,
    height: height,
    dither: dither,
    threshold: threshold,
  );

  @override
  Future<ReadOnlySurfaceDto?> readOnlySurface({required String specYaml}) =>
      readonly_rust.readOnlySurface(specYaml: specYaml);

  @override
  Future<bool> ippStatusSupported({required String specYaml}) =>
      print_rust.ippStatusSupported(specYaml: specYaml);

  @override
  Future<Uint8List> ippStatusRequest({
    required String printerUri,
    required int requestId,
  }) => print_rust.ippGetPrinterAttributesRequest(
    printerUri: printerUri,
    requestId: requestId,
  );

  @override
  Future<IppPrinterStatusDto> decodeIppStatus({required List<int> reply}) =>
      print_rust.decodeIppPrinterAttributes(reply: reply);

  @override
  Future<LabelCanvasDto> brotherQlLabelCanvas({
    required String specYaml,
    required BrotherQlJobParamsDto params,
  }) => print_rust.brotherQlLabelCanvas(specYaml: specYaml, params: params);

  @override
  Future<Uint8List> renderBrotherQlJob({
    required String specYaml,
    required BrotherQlJobParamsDto params,
    required Uint8List rgb,
    required int width,
    required int height,
    int copies = 1,
  }) => print_rust.renderBrotherQlJob(
    specYaml: specYaml,
    params: params,
    rgb: rgb,
    width: width,
    height: height,
    copies: copies,
  );

  @override
  Future<String?> rasterPrintVariantForName({
    required String specYaml,
    required String deviceName,
  }) => print_rust.rasterPrintVariantForName(
    specYaml: specYaml,
    deviceName: deviceName,
  );

  @override
  Future<Uint8List> brotherPtStatusRequest({
    required String specYaml,
    String? variant,
  }) => print_rust.brotherPtStatusRequest(specYaml: specYaml, variant: variant);

  @override
  Future<BrotherPtStatusDto> decodeBrotherPtStatus({
    required List<int> reply,
  }) => print_rust.decodeBrotherPtStatus(reply: reply);

  @override
  Future<String?> describePrintRefusal({
    required String specYaml,
    required List<int> reply,
  }) => print_rust.describePrintRefusal(specYaml: specYaml, reply: reply);

  @override
  Future<LabelCanvasDto> brotherPtLabelCanvas({
    required String specYaml,
    String? variant,
    required int tapeWidthMm,
  }) => print_rust.brotherPtLabelCanvas(
    specYaml: specYaml,
    variant: variant,
    tapeWidthMm: tapeWidthMm,
  );

  @override
  Future<Uint8List> renderBrotherPtJob({
    required String specYaml,
    String? variant,
    required int tapeWidthMm,
    required Uint8List rgb,
    required int width,
    required int height,
  }) => print_rust.renderBrotherPtJob(
    specYaml: specYaml,
    variant: variant,
    tapeWidthMm: tapeWidthMm,
    rgb: rgb,
    width: width,
    height: height,
  );
}

/// The catalogue, parsed once and kept in Rust.
///
/// What crosses the boundary on a load is the YAML going out (which it had to
/// anyway) and one light entry per spec coming back. What used to cross was
/// 203 full `DeviceSpecDto`s, decoded on the UI isolate as a single ~70-77 ms
/// burst timed, on a cold app, to land exactly as the first scan results
/// appeared. What used to cross on every `matchDeviceToSpec` — once per
/// connect, and again on every spec-choice change — was all 203 of them
/// again, encoded on the UI isolate: ~16-31 ms a call. Here a match sends two
/// strings and gets indices back.
class RustSpecCatalogue implements SpecCatalogue {
  final RealSpecCodec _codec;
  final handles.CatalogueHandle _handle;

  @override
  final List<CatalogueSpec> specs;

  @override
  final List<SpecLoadFailureDto> failures;

  RustSpecCatalogue._(this._codec, this._handle, this.specs, this.failures);

  /// Parse [yamls] into a Rust-side catalogue, [catalogueChunkSize] specs per
  /// event-loop turn.
  ///
  /// Chunked rather than issued as one call so neither the YAML encode on the
  /// way out nor the entry decode on the way back lands as one long
  /// synchronous block: the loader is warmed from `main()` while the first
  /// screen is building, and a burst there is a dropped frame.
  static Future<SpecCatalogue> load(
    RealSpecCodec codec,
    Map<String, String> yamls, {
    void Function(int loaded, int total)? onProgress,
    int chunkSize = catalogueChunkSize,
  }) async {
    final entries = yamls.entries.toList();
    final handles.CatalogueHandle handle;
    try {
      handle = await handles.newCatalogue();
    } catch (e) {
      // The first FFI call. A native library that failed to load throws here,
      // before any spec is parsed, and used to reject the whole load: the
      // provider went AsyncError and every screen watching it showed an
      // error the user could do nothing about. The app carries on without
      // the core instead, as main() decided it should, and the provider's
      // per-key failures still carry the one reason.
      if (!isBridgeUninitialised(e)) rethrow;
      return EmptySpecCatalogue([
        for (final key in yamls.keys)
          SpecLoadFailureDto(key: key, message: '$e'),
      ]);
    }
    final failures = <SpecLoadFailureDto>[];
    for (var start = 0; start < entries.length; start += chunkSize) {
      final chunk = entries.skip(start).take(chunkSize).toList();
      failures.addAll(
        await handle.addSpecs(
          keys: [for (final e in chunk) e.key],
          yamls: [for (final e in chunk) e.value],
        ),
      );
      onProgress?.call(start + chunk.length, entries.length);
    }
    // Keys come back exactly as they went in, so the entry order is the
    // caller's order minus whatever failed to parse — which is how the YAML
    // is rejoined to it.
    final byKey = {for (final e in entries) e.key: e.value};
    final dtos = await handle.entries();
    return RustSpecCatalogue._(codec, handle, [
      for (final dto in dtos) CatalogueSpec.fromDto(dto, byKey[dto.key] ?? ''),
    ], failures);
  }

  @override
  Future<List<UdpProbeDto>> udpBroadcastProbes() =>
      _handle.udpBroadcastProbes();

  @override
  Future<List<SsdpNameQueryDto>> ssdpNameQueries() => _handle.ssdpNameQueries();

  // Only the device crosses: the identities and parses stay in Rust.
  @override
  Future<List<ScanMatch>> matchScanned(ScannedDeviceDto device) =>
      _handle.matchScanned(device: device);

  @override
  Future<List<ScanMatch>> matchNetwork(NetworkDeviceDto device) =>
      _handle.matchNetwork(device: device);

  @override
  Future<SpecModelDto?> findModel(int index, String number) =>
      _handle.findModel(index: index, number: number);

  @override
  Future<List<SoftApProfileDto>> softApProfiles(List<int> indices) =>
      _handle.softApProfiles(indices: indices);

  @override
  Future<List<BleProvisioningProfileDto>> bleProvisioningProfiles(
    List<int> indices,
  ) => _handle.bleProvisioningProfiles(indices: indices);

  @override
  Future<List<SetupInstructionsDto?>> setupInstructions(List<int> indices) =>
      _handle.setupInstructions(indices: indices);

  @override
  Future<List<SpecMatch>> matchDevice({
    required String deviceName,
    required List<String> serviceUuids,
  }) async {
    final matches = await _handle.matchDevice(
      deviceName: deviceName,
      serviceUuids: serviceUuids,
    );
    return [
      for (final match in matches)
        SpecMatch(
          entry: specs[match.index],
          matchedByNamePrefix: match.matchedByNamePrefix,
          confidence: match.confidence,
          matchedServiceUuids: match.matchedServiceUuids,
        ),
    ];
  }

  @override
  Future<DeviceSpecDto> specAt(int index) async {
    // One call, two results: the DTO the screen draws, and the parse behind
    // it handed to the codec so the screen's first decodeValue (and every one
    // after it) ships a pointer instead of the spec's text.
    final spec = await _handle.specAt(index: index);
    _codec.hold(specs[index].yaml, spec);
    return spec.dto();
  }
}

/// The last packet one reassembly buffer was fed. See
/// [RealSpecCodec._decodeFragment].
class _Fragment {
  final String yaml;

  /// Normalized; null when the caller named no service.
  final String? service;

  /// Normalized.
  final String char;
  final List<int> bytes;
  final Future<List<DecodedValueDto>> result;

  _Fragment(this.yaml, this.service, this.char, this.bytes, this.result);
}

/// One remembered decode, matched by the identity of what it decoded.
///
/// See [RealSpecCodec._memoisedDecode] for why identity and not equality.
class _DecodeMemo {
  final String? specYaml;
  final String? serviceUuid;
  final String charUuid;
  final List<int> bytes;
  final Future<List<DecodedValueDto>> result;

  _DecodeMemo(
    this.specYaml,
    this.serviceUuid,
    this.charUuid,
    this.bytes,
    this.result,
  );

  bool matches(
    String? specYaml,
    String? serviceUuid,
    String charUuid,
    List<int> bytes,
  ) =>
      identical(this.bytes, bytes) &&
      identical(this.specYaml, specYaml) &&
      this.serviceUuid == serviceUuid &&
      this.charUuid == charUuid;
}
