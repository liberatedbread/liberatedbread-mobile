// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:convert';
import 'dart:typed_data';

import 'package:liberated_bread_mobile/services/spec_codec.dart';

/// Configurable fake [SpecCodec] for widget/unit tests. Returns hand-built DTOs
/// and canned bytes so the typed-control UI can be exercised without the native
/// Rust library, and records encode calls for assertions.
class FakeSpecCodec implements SpecCodec {
  /// Returned by [loadDeviceSpec] (yaml is ignored). If null and no [loadError]
  /// is set, [loadDeviceSpec] throws.
  final DeviceSpecDto? spec;

  /// Returned by [matchDeviceToSpec].
  final List<MatchResult> matches;

  /// Returned by [matchScannedDevice]. Either a fixed list, or a function of
  /// the observed device so one fake can answer differently per device — which
  /// is what a scan-list ordering test needs.
  final List<ScanMatch> Function(ScannedDeviceDto device)? scanMatches;

  /// Every device [matchScannedDevice] was asked about, in call order.
  final List<ScannedDeviceDto> scanMatchCalls = [];

  /// Returned by [matchNetworkDevice], as a function of the observed host.
  final List<ScanMatch> Function(NetworkDeviceDto device)? networkMatches;

  /// Every host [matchNetworkDevice] was asked about, in call order.
  final List<NetworkDeviceDto> networkMatchCalls = [];

  /// Returned by [encodeCommand].
  final Uint8List encoded;

  /// Optional ordered packets returned by [encodeCommandWrites].
  final List<Uint8List>? encodedWrites;

  /// Returned by [decodeValue] when [decodedFor] is null.
  final List<DecodedValueDto> decoded;

  /// Answers [decodeValue] per characteristic and bytes, ahead of [decoded].
  /// A single canned answer made every card's read bytes decorative: a card
  /// that decoded the wrong characteristic, or showed a stale decode after a
  /// rebind, rendered the same text either way.
  final List<DecodedValueDto> Function(String charUuid, List<int> bytes)?
  decodedFor;

  /// Every [decodeValue] call, in order — what a card asked to have decoded.
  final List<({String? serviceUuid, String charUuid, List<int> bytes})>
  decodeCalls = [];

  /// Per-YAML spec overrides for [loadDeviceSpec], keyed by the YAML string.
  /// Lets a test bundle several distinct specs.
  final Map<String, DeviceSpecDto>? specByYaml;

  final Object? loadError;
  final Object? encodeError;
  final Object? decodeError;
  final Object? encodeImageError;
  final Object? encodeEntityValueError;

  /// Returned by [encodeEntityValue]; defaults to a write of [encoded]
  /// targeting service 'srv' / characteristic 'chr'.
  final EntityWriteDto? entityWrite;

  /// Setpoints requested through [encodeEntityValue], in DECODED units — what
  /// a card believes the user picked.
  final List<({String entityName, double value})> encodeEntityValueCalls = [];

  /// The `entityIndex` each [encodeEntityValue] call carried, in call order —
  /// beside [encodeEntityValueCalls] rather than in it so that record's shape
  /// stays what existing tests destructure.
  final List<int?> encodeEntityValueIndexes = [];

  /// The `current` frame each [encodeEntityValue] call carried.
  final List<List<int>?> encodeEntityValueCurrents = [];

  /// Returned by [encodeImageFrame]; defaults to a single write echoing the
  /// pixels, targeting service 'srv' / characteristic 'chr'.
  final ImageWritePlanDto? imagePlan;

  /// Returned by [encodeStoredImage]; defaults to a single uploader write plus
  /// a play write, so a widget test can drive the "Save to device" flow.
  final StoredUploadPlanDto? storedPlan;

  final Object? encodeStoredError;

  final List<
    ({
      String? serviceUuid,
      String charUuid,
      String commandName,
      Map<String, double> params,
    })
  >
  encodeCalls = [];

  final List<
    ({
      // Recorded because it is snapshotted at enqueue time alongside the
      // geometry: a send that carries one frame's dimensions and another
      // spec's YAML is the failure the snapshot exists to prevent, and it
      // is invisible unless the pairing is observable here.
      String specYaml,
      int width,
      int height,
      List<int> rgb,
      int frameIndex,
      int maxPayloadPerWrite,
    })
  >
  encodeImageCalls = [];

  /// Returned by [networkEntitiesForDevice], as a function of the SSDP
  /// targets so one fake can answer per model.
  final List<NetworkEntityDto> Function(List<String> ssdpTargets)?
  networkEntities;

  /// The hidden-entity names [networkEntitiesForDevice]'s surface carries —
  /// declared controls the resolver could not offer.
  final List<String> networkHiddenNames;
  final List<NetworkActionDto> networkExtraActions;

  /// The [NetworkEntitySurfaceDto.addressedLightActions] both surfaces carry.
  List<NetworkActionDto> addressedLightActions = const [];

  /// The variant-probe commands both network surfaces carry.
  final List<NetworkStateProbeDto> networkStateProbes;

  /// Returned by [networkCapabilities]; null answers an empty capability set.
  final NetworkCapabilitiesDto? networkCapabilitiesResult;

  /// Returned by [credentialsForDevice] — what the spec says a client must
  /// hold. Empty means a device that names no credential, which is most of
  /// the catalogue.
  final List<NetworkCredentialDto> networkCredentials;

  /// Answers [networkEntitiesForStateKeys] as a function of the flattened
  /// state replies — the probe-narrowed surface. Null falls back to
  /// [networkEntities], i.e. "the replies changed nothing".
  final List<NetworkEntityDto> Function(
    Map<String, Map<String, String>> stateKeys,
  )?
  networkEntitiesForState;

  /// The models [networkEntitiesForStateKeys] says the replies proved.
  final List<String> networkProbeVariants;

  /// Every [networkEntitiesForDevice] call's known variants, in order.
  final List<List<String>> knownVariantsCalls = [];

  /// Every [networkEntitiesForStateKeys] call's replies, in order.
  final List<Map<String, Map<String, String>>>
  networkEntitiesForStateKeysCalls = [];

  /// Returned by [renderNetworkCommand] / [renderNetworkStateRequest]; the
  /// action/soapAction carry the command or state-command name so a transport
  /// test can tell requests apart.
  SoapRequestDto Function(String name, Map<String, String> values)?
  networkRequest;

  /// Every rendered command, in call order, with the values it carried —
  /// including read-back values, which is what the Crock-Pot tests assert on.
  final List<({String commandName, Map<String, String> values})>
  renderNetworkCommandCalls = [];

  /// Returned by [renderNetworkHttpCommand]; the default renders the
  /// keypress shape (`POST /fake/<command>`) so a screen test can assert on
  /// the path without configuring anything.
  HttpRequestDto Function(String name, Map<String, String> values)?
  networkHttpRequest;

  /// Every rendered plain-HTTP command, in call order.
  final List<({String commandName, Map<String, String> values})>
  renderNetworkHttpCommandCalls = [];

  /// Returned by [listNetworkInstances]. Defaults to no children.
  List<NetworkInstanceDto> instances;

  /// Returned by [readNetworkInstance], as a function of the instance id.
  List<NetworkRoleReadingDto> Function(String instanceId)? instanceReadings;

  /// Thrown by the http render calls when set — how a test stands in for an
  /// unpaired render (missing credential) failing visibly.
  final Object? httpRenderError;

  /// Returned by [readNetworkEntity], as a function of entity name and the
  /// returned values.
  NetworkReadingDto? Function(String entityName, Map<String, String> returned)?
  networkReading;

  /// Returned by [readNetworkEntityRoles], as a function of entity name and
  /// the returned values. Defaults to no roles — what the real reader gives
  /// an entity whose mapping names only `value`.
  List<NetworkRoleReadingDto> Function(
    String entityName,
    Map<String, String> returned,
  )?
  networkRoleReadings;

  /// Returned by [renderNetworkKasaCommand] / [renderNetworkKasaStateRequest];
  /// the default echoes the command name into a JSON object so a transport
  /// test can tell requests apart.
  KasaRequestDto Function(String name, Map<String, String> values)?
  networkKasaRequest;

  /// Every rendered Kasa command, in call order, with the values it carried.
  final List<({String commandName, Map<String, String> values})>
  renderNetworkKasaCommandCalls = [];

  /// Every rendered Yeelight command, in call order, with its values.
  final List<({String commandName, Map<String, String> values})>
  renderNetworkYeelightCommandCalls = [];

  /// Every rendered handler-less command, in call order, with its values.
  final List<({String commandName, Map<String, String> values})>
  renderNetworkPlainCommandCalls = [];

  /// What [renderNetworkPlainCommand] and its state twin return; the default
  /// is a WiZ-shaped JSON datagram naming the command.
  PlainLanRequestDto Function(String name)? plainLanRequest;

  /// Every rendered LimitlessLED command, in call order, with its values.
  final List<({String commandName, Map<String, String> values})>
  renderNetworkLimitlessledCommandCalls = [];

  /// Returned by [renderNetworkRabbitAirCommand] /
  /// [renderNetworkRabbitAirStateRequest]; the default builds a
  /// structurally-true envelope echoing the command name as `cmd`, so a
  /// transport test can tell requests apart and match on the request id.
  RabbitAirRequestDto Function(
    String name,
    Map<String, String> values,
    int requestId,
    int deviceTs,
  )?
  networkRabbitAirRequest;

  /// Every rendered Rabbit Air command, in call order, with the values it
  /// carried.
  final List<({String commandName, Map<String, String> values})>
  renderNetworkRabbitAirCommandCalls = [];

  /// The write budgets passed to the stored encoders, in call order.
  final List<int?> storedMaxWrites = [];

  /// Every [encodeStoredImage] call, in order, for assertions.
  final List<
    ({
      String specYaml,
      int width,
      int height,
      List<int> rgb,
      String name,
      int cid,
      int timeSecs,
      String scroll,
      int speed,
      int sequence,
    })
  >
  encodeStoredCalls = [];

  FakeSpecCodec({
    this.spec,
    this.matches = const [],
    this.scanMatches,
    this.networkMatches,
    Uint8List? encoded,
    this.encodedWrites,
    this.decoded = const [],
    this.decodedFor,
    this.specByYaml,
    this.loadError,
    this.encodeError,
    this.decodeError,
    this.encodeImageError,
    this.imagePlan,
    this.storedPlan,
    this.storedPlay,
    this.storedUploadEvents,
    this.encodeStoredError,
    this.encodeEntityValueError,
    this.entityWrite,
    this.networkEntities,
    this.networkCredentials = const [],
    this.networkHiddenNames = const [],
    this.networkExtraActions = const [],
    this.networkStateProbes = const [],
    this.cameraResult,
    this.networkCapabilitiesResult,
    this.rasterPrintResult,
    this.brotherLabelCanvas,
    this.ippStatus = false,
    this.ippStatusResult,
    this.readOnlySurfaceResult,
    this.networkEntitiesForState,
    this.networkProbeVariants = const [],
    this.networkRequest,
    this.networkHttpRequest,
    this.networkReading,
    this.networkRoleReadings,
    this.instances = const [],
    this.instanceReadings,
    this.httpRenderError,
    this.networkKasaRequest,
    this.networkRabbitAirRequest,
    this.stateTopicFallbacks = const [],
    this.handshake,
    this.handshakeError,
  }) : encoded = encoded ?? Uint8List(0);

  /// Variant names this fake narrows a BLE device to, when a test cares.
  ///
  /// Empty by default, which is what the real one returns for a device
  /// matching no variant — so every test that does not set it sees the whole
  /// entity list, exactly as before this existed.
  List<String> Function(String deviceName, List<String> serviceUuids)?
  bleVariantNames;

  @override
  Future<List<String>> bleVariantNamesForDevice({
    required String yaml,
    required String deviceName,
    required List<String> serviceUuids,
  }) async => bleVariantNames?.call(deviceName, serviceUuids) ?? const [];

  @override
  @override
  Future<DeviceSpecDto> loadDeviceSpec(String yaml) async {
    if (loadError != null) throw loadError!;
    final mapped = specByYaml?[yaml];
    if (mapped != null) return mapped;
    final s = spec;
    if (s == null) throw StateError('FakeSpecCodec: no spec configured');
    return s;
  }

  /// Builds the catalogue out of this fake's own [loadDeviceSpec] and
  /// [matchDeviceToSpec], which is what [FallbackSpecCatalogue] is for: a
  /// codec with no native handles still answers every catalogue question,
  /// just by value.
  @override
  Future<SpecCatalogue> loadCatalogue(
    Map<String, String> specs, {
    void Function(int loaded, int total)? onProgress,
  }) => FallbackSpecCatalogue.load(this, specs, onProgress: onProgress);

  @override
  Future<List<MatchResult>> matchDeviceToSpec({
    required List<DeviceSpecDto> specs,
    required String deviceName,
    required List<String> advertisedServiceUuids,
  }) async => matches;

  @override
  Future<List<ScanMatch>> matchScannedDevice({
    required List<SpecIdentityDto> identities,
    required ScannedDeviceDto device,
  }) async {
    scanMatchCalls.add(device);
    return scanMatches?.call(device) ?? const [];
  }

  @override
  Future<List<ScanMatch>> matchNetworkDevice({
    required List<SpecIdentityDto> identities,
    required NetworkDeviceDto device,
  }) async {
    networkMatchCalls.add(device);
    return networkMatches?.call(device) ?? const [];
  }

  @override
  Future<Uint8List> encodeCommand({
    String? specYaml,
    String? serviceUuid,
    required String charUuid,
    required String commandName,
    required Map<String, double> params,
  }) async {
    encodeCalls.add((
      serviceUuid: serviceUuid,
      charUuid: charUuid,
      commandName: commandName,
      params: Map.of(params),
    ));
    if (encodeError != null) throw encodeError!;
    return encoded;
  }

  /// The credentials of the last [encodeCommandWritesWithCredentials] call.
  Map<String, List<int>>? encodedCredentials;

  @override
  Future<List<Uint8List>> encodeCommandWritesWithCredentials({
    required String specYaml,
    String? serviceUuid,
    required String charUuid,
    required String commandName,
    required Map<String, double> params,
    required Map<String, List<int>> credentials,
  }) {
    encodedCredentials = credentials;
    return encodeCommandWrites(
      specYaml: specYaml,
      serviceUuid: serviceUuid,
      charUuid: charUuid,
      commandName: commandName,
      params: params,
    );
  }

  @override
  Future<List<Uint8List>> encodeCommandWrites({
    String? specYaml,
    String? serviceUuid,
    required String charUuid,
    required String commandName,
    required Map<String, double> params,
  }) async {
    final writes = encodedWrites;
    if (writes == null) {
      return [
        await encodeCommand(
          specYaml: specYaml,
          serviceUuid: serviceUuid,
          charUuid: charUuid,
          commandName: commandName,
          params: params,
        ),
      ];
    }
    encodeCalls.add((
      serviceUuid: serviceUuid,
      charUuid: charUuid,
      commandName: commandName,
      params: Map.of(params),
    ));
    if (encodeError != null) throw encodeError!;
    return writes;
  }

  @override
  Future<List<DecodedValueDto>> decodeValue({
    String? specYaml,
    String? serviceUuid,
    required String charUuid,
    required List<int> bytes,
  }) async {
    decodeCalls.add((
      serviceUuid: serviceUuid,
      charUuid: charUuid,
      bytes: List.of(bytes),
    ));
    if (decodeError != null) throw decodeError!;
    return decodedFor?.call(charUuid, bytes) ?? decoded;
  }

  @override
  Future<List<ServiceDto>> identifyStandardProfiles(
    List<String> serviceUuids,
  ) async => const [];

  @override
  Future<List<DecodedValueDto>> decodeStandardValue({
    required String serviceUuid,
    required String charUuid,
    List<List<int>> recent = const [],
    required List<int> bytes,
  }) async => const [];

  @override
  Future<EntityWriteDto> encodeEntityValue({
    required String specYaml,
    required String entityName,
    int? entityIndex,
    required double value,
    List<int>? current,
  }) async {
    encodeEntityValueCurrents.add(current);
    encodeEntityValueCalls.add((entityName: entityName, value: value));
    encodeEntityValueIndexes.add(entityIndex);
    if (encodeEntityValueError != null) throw encodeEntityValueError!;
    return entityWrite ??
        EntityWriteDto(
          serviceUuid: 'srv',
          characteristicUuid: 'chr',
          bytes: encoded,
        );
  }

  /// The options of the last [encodeImageFrame].
  Map<String, int>? encodeImageOptions;

  @override
  Future<ImageWritePlanDto> encodeImageFrame({
    required String specYaml,
    required int width,
    required int height,
    required List<int> rgb,
    required int frameIndex,
    required int maxPayloadPerWrite,
    Map<String, int> options = const {},
  }) async {
    encodeImageOptions = options;
    encodeImageCalls.add((
      specYaml: specYaml,
      width: width,
      height: height,
      rgb: List.of(rgb),
      frameIndex: frameIndex,
      maxPayloadPerWrite: maxPayloadPerWrite,
    ));
    if (encodeImageError != null) throw encodeImageError!;
    return imagePlan ??
        ImageWritePlanDto(
          serviceUuid: 'srv',
          writes: [
            ImageWriteDto(
              characteristicUuid: 'chr',
              bytes: Uint8List.fromList(rgb),
            ),
          ],
          // One packet consumed, like a real single-packet frame.
          nextFrameIndex: frameIndex + 1,
          replyWaits: const [],
        );
  }

  /// The resolution [advertisedResolution] returns — a test sets it to simulate
  /// a device that advertises its panel size. Null (default) means "not
  /// advertised", the common case.
  PanelResolutionDto? advertisedResolutionResult;

  /// The manufacturer data [advertisedResolution] was last called with.
  Map<int, List<int>>? advertisedResolutionArg;

  @override
  Future<PanelResolutionDto?> advertisedResolution({
    required String specYaml,
    required Map<int, List<int>> manufacturerData,
  }) async {
    advertisedResolutionArg = manufacturerData;
    return advertisedResolutionResult;
  }

  /// The arguments of the last [encodeImageAnimation].
  List<List<int>>? animationFrames;
  int? animationDelayMs;

  @override
  Future<ImageWritePlanDto> encodeImageAnimation({
    required String specYaml,
    required int width,
    required int height,
    required List<List<int>> frames,
    required int delayMs,
    required int maxPayloadPerWrite,
  }) async {
    animationFrames = frames;
    animationDelayMs = delayMs;
    return encodeImageFrame(
      specYaml: specYaml,
      width: width,
      height: height,
      rgb: frames.first,
      frameIndex: 0,
      maxPayloadPerWrite: maxPayloadPerWrite,
    );
  }

  /// Returned by [panelProbe]; null means the handler has no such query.
  PanelProbeDto? panelProbeResult;

  @override
  Future<PanelProbeDto?> panelProbe({
    required String specYaml,
    required int localSecondsOfDay,
  }) async => panelProbeResult;

  /// Returned by [encodeCommandExchange]; null means the command is a write.
  ImageWritePlanDto? exchangePlan;

  @override
  Future<ImageWritePlanDto?> encodeCommandExchange({
    String? specYaml,
    String? serviceUuid,
    required String charUuid,
    required String commandName,
    required Map<String, double> params,
    required int maxPayloadPerWrite,
  }) async => exchangePlan;

  @override
  Future<String?> standardCommandNeeds({
    required String serviceUuid,
    required String charUuid,
  }) async => null;

  @override
  Future<ImageWritePlanDto> encodeStandardCommand({
    required String serviceUuid,
    required String charUuid,
    required String commandName,
    required Map<String, double> params,
    required List<int> state,
  }) => throw UnimplementedError();

  @override
  Future<List<DigitalStateDto>> decodeDigitals(
    List<int> bytes, {
    int? count,
  }) async => const [];

  @override
  Future<List<int>> encodeDigital({
    required int count,
    required int index,
    required bool on,
  }) => throw UnimplementedError();

  @override
  Future<AnalogFormatDto> describeAnalog({
    List<int>? presentation,
    List<int>? validRange,
  }) => throw UnimplementedError();

  @override
  Future<double?> decodeAnalog(
    List<int> bytes, {
    List<int>? presentation,
  }) async => null;

  @override
  Future<List<int>> encodeAnalog(
    double value, {
    List<int>? presentation,
    List<int>? validRange,
  }) => throw UnimplementedError();

  /// Returned by [panelResolutionFromReply].
  PanelResolutionDto? panelReplyResolution;

  @override
  Future<PanelResolutionDto?> panelResolutionFromReply({
    required String specYaml,
    required List<List<int>> notifications,
  }) async => panelReplyResolution;

  /// The resolution [deviceInfoResolution] returns — a test sets it to simulate
  /// a device whose DeviceInfo push carried a size. Null (default) means the
  /// query found none.
  PanelResolutionDto? deviceInfoResolutionResult;

  /// How many times [deviceInfoResolution] was called (i.e. a DeviceInfo query
  /// actually ran — should stay 0 when the advertisement or cache answered).
  int deviceInfoResolutionCalls = 0;

  /// The notifications [deviceInfoResolution] was last given (so a test can
  /// check the buffered connect-time push was folded in).
  List<List<int>>? deviceInfoResolutionArg;

  @override
  Future<PanelResolutionDto?> deviceInfoResolution({
    required List<List<int>> notifications,
  }) async {
    deviceInfoResolutionCalls++;
    deviceInfoResolutionArg = notifications;
    return deviceInfoResolutionResult;
  }

  @override
  Future<NetworkEntitySurfaceDto> networkEntitiesForDevice({
    required String specYaml,
    required List<String> ssdpTargets,
    List<String> knownVariants = const [],
  }) async {
    knownVariantsCalls.add(knownVariants);
    return NetworkEntitySurfaceDto(
      entities: networkEntities?.call(ssdpTargets) ?? const [],
      hiddenNames: networkHiddenNames,
      extraActions: networkExtraActions,
      addressedLightActions: addressedLightActions,
      stateProbes: networkStateProbes,
      probeVariants: const [],
    );
  }

  @override
  Future<NetworkEntitySurfaceDto> networkEntitiesForStateKeys({
    required String specYaml,
    required List<String> ssdpTargets,
    required Map<String, Map<String, String>> stateKeys,
  }) async {
    networkEntitiesForStateKeysCalls.add(stateKeys);
    final refined = networkEntitiesForState?.call(stateKeys);
    return NetworkEntitySurfaceDto(
      entities: refined ?? networkEntities?.call(ssdpTargets) ?? const [],
      hiddenNames: networkHiddenNames,
      extraActions: networkExtraActions,
      addressedLightActions: addressedLightActions,
      stateProbes: networkStateProbes,
      probeVariants: networkProbeVariants,
    );
  }

  @override
  Future<NetworkCapabilitiesDto> networkCapabilities({
    required String specYaml,
  }) async =>
      networkCapabilitiesResult ??
      const NetworkCapabilitiesDto(
        mqttClientIdGenerated: false,
        tlsSelfSigned: false,
        advertisedPortUnreliable: false,
      );

  @override
  Future<List<NetworkCredentialDto>> credentialsForDevice(
    String specYaml,
  ) async => networkCredentials;

  /// Returned by [networkPinPairing].
  NetworkPinPairingDto? pinPairing;

  @override
  Future<NetworkPinPairingDto?> networkPinPairing(String specYaml) async =>
      pinPairing;

  @override
  Future<String> deriveCredentialValue({
    required String derivation,
    required String value,
  }) async => 'derived:$derivation:$value';

  @override
  Future<SoapRequestDto> renderNetworkCommand({
    required String specYaml,
    required String commandName,
    required Map<String, String> values,
  }) async {
    renderNetworkCommandCalls.add((commandName: commandName, values: values));
    return networkRequest?.call(commandName, values) ??
        _defaultRequest(commandName);
  }

  @override
  Future<HttpRequestDto> renderNetworkHttpCommand({
    required String specYaml,
    required String commandName,
    required Map<String, String> values,
  }) async {
    renderNetworkHttpCommandCalls.add((
      commandName: commandName,
      values: values,
    ));
    if (httpRenderError != null) throw httpRenderError!;
    return networkHttpRequest?.call(commandName, values) ??
        HttpRequestDto(method: 'POST', path: '/fake/$commandName', body: '');
  }

  @override
  Future<HttpRequestDto> renderNetworkHttpStateRequest({
    required String specYaml,
    required String stateCommand,
    required Map<String, String> values,
  }) async {
    if (httpRenderError != null) throw httpRenderError!;
    return networkHttpRequest?.call(stateCommand, values) ??
        HttpRequestDto(method: 'GET', path: '/fake/$stateCommand', body: '');
  }

  /// Thrown by [specBleHandshake] when a test wants the connect path to meet
  /// a codec that cannot answer.
  final Object? handshakeError;

  /// Returned by [specStateTopicFallbacks] — the spec's declared pairs of
  /// state-topic spellings.
  final List<StateTopicFallbackDto> stateTopicFallbacks;

  /// Returned by [specBleHandshake]. Defaults to no handshake, which is what
  /// all but six vendored specs declare.
  final BleHandshakeDto? handshake;

  /// Every spec YAML [specBleHandshake] was asked about, in call order.
  final List<String> handshakeCalls = [];

  @override
  Future<List<StateTopicFallbackDto>> specStateTopicFallbacks({
    required String specYaml,
  }) async => stateTopicFallbacks;

  @override
  Future<BleHandshakeDto> specBleHandshake({required String specYaml}) async {
    handshakeCalls.add(specYaml);
    if (handshakeError != null) throw handshakeError!;
    return handshake ??
        const BleHandshakeDto(steps: [], described: [], replies: []);
  }

  @override
  Future<List<NetworkInstanceDto>> listNetworkInstances({
    required String specYaml,
    required String entityName,
    required String stateReply,
  }) async => instances;

  @override
  Future<List<NetworkRoleReadingDto>> readNetworkInstance({
    required String specYaml,
    required String entityName,
    required String stateReply,
    required String instanceId,
  }) async => instanceReadings?.call(instanceId) ?? const [];

  @override
  Future<SoapRequestDto> renderNetworkStateRequest({
    required String specYaml,
    required String stateCommand,
  }) async =>
      networkRequest?.call(stateCommand, const {}) ??
      _defaultRequest(stateCommand);

  static SoapRequestDto _defaultRequest(String name) => SoapRequestDto(
    service: 'urn:Fake:service:basicevent:1',
    action: name,
    soapAction: '"urn:Fake:service:basicevent:1#$name"',
    path: '/upnp/control/basicevent1',
    body: '<fake action="$name"/>',
  );

  @override
  Future<NetworkReadingDto?> readNetworkEntity({
    required String specYaml,
    required String entityName,
    required Map<String, String> returned,
  }) async => networkReading?.call(entityName, returned);

  @override
  Future<List<NetworkRoleReadingDto>> readNetworkEntityRoles({
    required String specYaml,
    required String entityName,
    required Map<String, String> returned,
  }) async => networkRoleReadings?.call(entityName, returned) ?? const [];

  @override
  Future<YeelightRequestDto> renderNetworkYeelightCommand({
    required String specYaml,
    required String commandName,
    required Map<String, String> values,
  }) async {
    renderNetworkYeelightCommandCalls.add((
      commandName: commandName,
      values: values,
    ));
    return YeelightRequestDto(
      json: '{"id":1,"method":"$commandName","params":[]}',
    );
  }

  @override
  Future<YeelightRequestDto> renderNetworkYeelightStateRequest({
    required String specYaml,
    required String stateCommand,
  }) async => const YeelightRequestDto(
    json: '{"id":1,"method":"get_prop","params":["power","bright"]}',
  );

  PlainLanRequestDto _plainLanRequest(String name) =>
      plainLanRequest?.call(name) ??
      PlainLanRequestDto(
        transport: 'plain_udp_json',
        payload: utf8.encode('{"method":"$name"}'),
        port: 38899,
      );

  @override
  Future<PlainLanRequestDto> renderNetworkPlainCommand({
    required String specYaml,
    required String commandName,
    required Map<String, String> values,
  }) async {
    renderNetworkPlainCommandCalls.add((
      commandName: commandName,
      values: values,
    ));
    return _plainLanRequest(commandName);
  }

  @override
  Future<PlainLanRequestDto> renderNetworkPlainStateRequest({
    required String specYaml,
    required String stateCommand,
  }) async => _plainLanRequest(stateCommand);

  /// Fields [plainLanDecodeBinaryReply] reports for any frame, or null for a
  /// frame it cannot read.
  Map<String, String>? binaryReplyFields;

  /// Every (request, payload) pair [plainLanDecodeBinaryReply] was given.
  final binaryReplies = <({List<int> request, List<int> payload})>[];

  @override
  Future<PlainLanReplyDto> plainLanDecodeBinaryReply({
    required List<int> request,
    required List<int> payload,
  }) async {
    binaryReplies.add((request: request, payload: payload));
    return PlainLanReplyDto(
      isReply: binaryReplyFields != null,
      fields: binaryReplyFields ?? const {},
    );
  }

  /// Fills nothing: the bytes of a fake request are whatever a test says.
  @override
  Future<Uint8List> plainLanSettle({
    required PlainLanFrameDto frame,
    required Map<String, String> fields,
  }) async => frame.payload;

  /// What [plainLanRefusal] answers; the default allows everything.
  String? plainRefusal;

  @override
  Future<String?> plainLanRefusal({
    required List<int> payload,
    required Map<String, String> fields,
  }) async => plainRefusal;

  /// What [binaryDiscoveryFields] answers; the default names nothing.
  Map<String, String>? Function(List<int> datagram)? binaryDiscovery;

  @override
  Future<Map<String, String>?> binaryDiscoveryFields({
    required List<int> datagram,
  }) async => binaryDiscovery?.call(datagram);

  /// The webOS request envelope, which is all a fake set needs to see.
  @override
  Future<String> renderNetworkWebsocketQuery({
    required String specYaml,
    required String uri,
    required int requestId,
  }) async => jsonEncode({
    'id': requestId,
    'type': 'request',
    'uri': uri,
    'payload': <String, Object?>{},
  });

  @override
  Future<Uint8List?> plainLanAddress({
    required List<int> payload,
    required PlainLanAskDto ask,
    required List<int> answer,
  }) async => Uint8List.fromList(payload);

  @override
  Future<PlainLanReplyDto> plainLanDecodeTaggedReply({
    required List<int> payload,
  }) async => const PlainLanReplyDto(isReply: false, fields: {});

  @override
  Future<PlainLanReplyDto> plainLanDecodeSlipReply({
    required List<int> payload,
    required Map<int, String> names,
  }) async => const PlainLanReplyDto(isReply: false, fields: {});

  // The Rust decoder's rules in small: a JSON object is a reply, its `error`
  // a refusal, its members flattened to dotted paths with booleans as 1/0.
  @override
  Future<PlainLanReplyDto> plainLanDecodeReply({
    required List<int> payload,
  }) async {
    const nothing = PlainLanReplyDto(isReply: false, fields: {});
    final Object? decoded;
    try {
      decoded = jsonDecode(utf8.decode(payload, allowMalformed: true));
    } on FormatException {
      return nothing;
    }
    if (decoded is! Map) return nothing;
    final fields = <String, String>{};
    void flatten(Object? value, String prefix) {
      if (value is Map) {
        value.forEach(
          (k, v) => flatten(v, prefix.isEmpty ? '$k' : '$prefix.$k'),
        );
      } else if (value is bool) {
        fields[prefix] = value ? '1' : '0';
      } else if (value != null) {
        fields[prefix] = value is String ? value : jsonEncode(value);
      }
    }

    flatten(decoded, '');
    final error = decoded['error'];
    return PlainLanReplyDto(
      isReply: true,
      errorMessage: error == null
          ? null
          : (error is Map ? error['message'] as String? : null) ?? '$error',
      fields: fields,
    );
  }

  @override
  Future<List<int>> yeelightEncodeLine({required String json}) async =>
      utf8.encode('$json\r\n');

  // The Rust decoder's rules in small, so a client test can drive a whole
  // exchange with no native library; rust/src/protocol/yeelight.rs is what is
  // tested against the spec's literal frames.
  @override
  Future<YeelightReplyDto> yeelightDecodeReply({
    required String requestJson,
    required String line,
  }) async {
    const nothing = YeelightReplyDto(answersRequest: false, fields: {});
    final Object? decoded;
    try {
      decoded = jsonDecode(line);
    } on FormatException {
      return nothing;
    }
    if (decoded is! Map || decoded.containsKey('method')) return nothing;
    final request = jsonDecode(requestJson) as Map;
    final error = decoded['error'];
    if (error is Map) {
      return YeelightReplyDto(
        answersRequest: true,
        errorCode: (error['code'] as num?)?.toInt(),
        errorMessage: error['message'] as String?,
        fields: const {},
      );
    }
    final result = decoded['result'];
    if (decoded['id'] != request['id'] || result is! List) return nothing;
    final names = request['params'] as List;
    return YeelightReplyDto(
      answersRequest: true,
      fields: request['method'] == 'get_prop' && names.length == result.length
          ? {
              for (var i = 0; i < names.length; i++)
                '${names[i]}': '${result[i]}',
            }
          : const {},
    );
  }

  @override
  Future<List<LimitlessledFrameDto>> renderNetworkLimitlessledCommand({
    required String specYaml,
    required String commandName,
    required Map<String, String> values,
  }) async {
    renderNetworkLimitlessledCommandCalls.add((
      commandName: commandName,
      values: values,
    ));
    return [
      LimitlessledFrameDto(
        bytes: Uint8List.fromList(const [0x42, 0x00, 0x55]),
        delayAfterMs: 0,
      ),
    ];
  }

  /// Every rendered Wi-Fi popled command, in call order, with its values.
  final List<({String commandName, Map<String, String> values})>
  renderNetworkPopledCommandCalls = [];

  /// Every popled upload asked for: its size, frame count and frame delay.
  final List<({int width, int height, int frames, int delayMs})>
  popledUploadCalls = [];

  /// What [popledUdpDiscoveryFields] answers; the default names nothing.
  Map<String, String>? Function(List<int> datagram)? popledDiscovery;

  @override
  Future<Uint8List> renderNetworkPopledCommand({
    required String specYaml,
    required String commandName,
    required Map<String, String> values,
  }) async {
    renderNetworkPopledCommandCalls.add((
      commandName: commandName,
      values: values,
    ));
    return Uint8List.fromList([0xC1, 0x02, ...utf8.encode(commandName)]);
  }

  /// A toy framing, not the panel's: `[seq lo, seq hi, ...body]` in one
  /// datagram, so a fake panel can echo the sequence it was sent. The real
  /// bytes are pinned in rust/src/protocol/popled_udp.rs.
  @override
  Future<PopledUdpSendDto> popledUdpFrame({
    required int seq,
    required List<int> body,
  }) async => PopledUdpSendDto(
    seq: seq,
    datagrams: [
      Uint8List.fromList([seq & 0xFF, seq >> 8, ...body]),
    ],
    gapMs: 0,
  );

  /// The toy framing's replies: `[seq lo, seq hi, 0x82, status]` acknowledges,
  /// `[seq lo, seq hi, 0x83, width?, height?]` answers; anything else is
  /// nothing.
  @override
  Future<List<PopledUdpReplyDto>> popledUdpReadReplies({
    required List<Uint8List> datagrams,
  }) async => [
    for (final d in datagrams)
      if (d.length >= 4 && d[2] == 0x82)
        PopledUdpReplyDto(
          seq: d[0] | d[1] << 8,
          ackStatus: d[3],
          answer: false,
          fields: const {},
        )
      else if (d.length >= 3 && d[2] == 0x83)
        PopledUdpReplyDto(
          seq: d[0] | d[1] << 8,
          answer: true,
          width: d.length >= 5 ? d[3] : null,
          height: d.length >= 5 ? d[4] : null,
          fields: const {},
        ),
  ];

  @override
  Future<Map<String, String>?> popledUdpDiscoveryFields({
    required List<int> datagram,
  }) async => popledDiscovery?.call(datagram);

  @override
  Future<Uint8List> popledUdpPanelQuery() async =>
      Uint8List.fromList(const [0xC1, 0x03, 0x0A, 0x00, 0x1B, 0x00]);

  /// One body per frame between a fixed preamble and commit, so a caller can
  /// count what it sent.
  @override
  Future<List<Uint8List>> popledUdpUploadBodies({
    required String specYaml,
    required int width,
    required int height,
    required List<Uint8List> frames,
    required int delayMs,
  }) async {
    popledUploadCalls.add((
      width: width,
      height: height,
      frames: frames.length,
      delayMs: delayMs,
    ));
    return [
      Uint8List.fromList(const [0xC1, 0x02, 0x04, 0x02, 0x00, 0x01]),
      for (var i = 0; i < frames.length; i++)
        Uint8List.fromList([0xC1, 0x02, 0x09, i]),
      Uint8List.fromList(const [0xC1, 0x02, 0x35]),
    ];
  }

  /// What [parseSensemeDiscoveryReply] answers; the default splits on `;` the
  /// way a well-behaved reply with no escapes would.
  List<String>? Function(List<int> datagram)? sensemeReply;

  @override
  Future<List<String>?> parseSensemeDiscoveryReply({
    required List<int> datagram,
  }) async {
    final override = sensemeReply;
    if (override != null) return override(datagram);
    final text = utf8.decode(datagram, allowMalformed: true);
    if (!text.startsWith('(') || !text.endsWith(')')) return null;
    return text.substring(1, text.length - 1).split(';');
  }

  @override
  Future<KasaRequestDto> renderNetworkKasaCommand({
    required String specYaml,
    required String commandName,
    required Map<String, String> values,
  }) async {
    renderNetworkKasaCommandCalls.add((
      commandName: commandName,
      values: values,
    ));
    return networkKasaRequest?.call(commandName, values) ??
        KasaRequestDto(json: '{"cmd":"$commandName"}');
  }

  @override
  Future<KasaRequestDto> renderNetworkKasaStateRequest({
    required String specYaml,
    required String stateCommand,
  }) async =>
      networkKasaRequest?.call(stateCommand, const {}) ??
      KasaRequestDto(json: '{"cmd":"$stateCommand"}');

  // The XOR-autokey cipher, implemented here so the fake round-trips exactly
  // as the Rust codec does — a KasaControlClient test can drive a full
  // encode → exchange → decode cycle with no native library.
  static List<int> _kasaEncrypt(List<int> plain) {
    var key = 0xAB;
    return [for (final b in plain) key ^= b];
  }

  static List<int> _kasaDecrypt(List<int> cipher) {
    var key = 0xAB;
    final out = <int>[];
    for (final b in cipher) {
      out.add(key ^ b);
      key = b;
    }
    return out;
  }

  @override
  Future<List<int>> kasaEncodeFrame({required String json}) async {
    final body = _kasaEncrypt(utf8.encode(json));
    final len = body.length;
    return [
      (len >> 24) & 0xFF,
      (len >> 16) & 0xFF,
      (len >> 8) & 0xFF,
      len & 0xFF,
      ...body,
    ];
  }

  @override
  Future<String> kasaDecodeFrame({required List<int> frame}) async {
    if (frame.length < 4) throw const FormatException('short Kasa frame');
    final len =
        (frame[0] << 24) | (frame[1] << 16) | (frame[2] << 8) | frame[3];
    return utf8.decode(_kasaDecrypt(frame.sublist(4, 4 + len)));
  }

  @override
  Future<List<int>> kasaEncryptDatagram({required String json}) async =>
      _kasaEncrypt(utf8.encode(json));

  @override
  Future<String> kasaDecodeDatagram({required List<int> datagram}) async =>
      utf8.decode(_kasaDecrypt(datagram));

  /// The Tuya broadcast this fake will return for any datagram, or null (the
  /// default) to model "not a Tuya frame". Tests set it to drive the transport
  /// without a live device.
  TuyaBroadcastDto? tuyaBroadcast;

  @override
  Future<TuyaBroadcastDto?> tuyaParseBroadcast({
    required List<int> datagram,
  }) async => tuyaBroadcast;

  // ── Rabbit Air ────────────────────────────────────────────────────────────
  // The fake's stand-in for the AES-128-CBC datagram crypto, round-tripping
  // exactly as the Rust codec does so a RabbitAirControlClient test can drive
  // a full encrypt → exchange → decrypt cycle with no native library. The key
  // is bound INTO the fake ciphertext, so decrypting under a different key
  // fails — the fake's answer to the real cipher's bad-padding rejection.

  @override
  Future<RabbitAirRequestDto> renderNetworkRabbitAirCommand({
    required String specYaml,
    required String commandName,
    required Map<String, String> values,
    required int requestId,
    required int deviceTs,
  }) async {
    renderNetworkRabbitAirCommandCalls.add((
      commandName: commandName,
      values: values,
    ));
    return networkRabbitAirRequest?.call(
          commandName,
          values,
          requestId,
          deviceTs,
        ) ??
        RabbitAirRequestDto(
          json: '{"id":$requestId,"cmd":"$commandName","ts":$deviceTs}',
          requestId: requestId,
        );
  }

  @override
  Future<RabbitAirRequestDto> renderNetworkRabbitAirStateRequest({
    required String specYaml,
    required String stateCommand,
    required int requestId,
    required int deviceTs,
  }) async =>
      networkRabbitAirRequest?.call(
        stateCommand,
        const {},
        requestId,
        deviceTs,
      ) ??
      RabbitAirRequestDto(
        json: '{"id":$requestId,"cmd":"$stateCommand","ts":$deviceTs}',
        requestId: requestId,
      );

  @override
  Future<int> rabbitAirPort() async => 9009;

  @override
  Future<List<int>> rabbitAirEncryptDatagram({
    required String userKey,
    required String plaintext,
  }) async {
    if (!RegExp(r'^[0-9a-fA-F]{32}$').hasMatch(userKey)) {
      throw const FormatException('the user key is 32 hex characters');
    }
    return [...utf8.encode('$userKey\n$plaintext'), ...List.filled(16, 0xAB)];
  }

  @override
  Future<String> rabbitAirDecryptDatagram({
    required String userKey,
    required List<int> datagram,
  }) async {
    if (datagram.length < 17) {
      throw const FormatException('short Rabbit Air datagram');
    }
    final body = utf8.decode(datagram.sublist(0, datagram.length - 16));
    final split = body.indexOf('\n');
    if (split < 0 || body.substring(0, split) != userKey) {
      throw const FormatException('does not decrypt under this user key');
    }
    return body.substring(split + 1);
  }

  @override
  Future<int> rabbitAirTimeSyncOffset({
    required String replyJson,
    required int localNowSecs,
  }) async {
    final decoded = jsonDecode(replyJson);
    if (decoded is! Map ||
        decoded['error'] != null && decoded['error'] != false) {
      throw const FormatException('time-sync reply carries an error');
    }
    final data = decoded['data'];
    final ts = data is Map ? data['ts'] : null;
    if (ts is! int) throw const FormatException('no data.ts');
    return ts - localNowSecs;
  }

  // ── Rabbit Air BLE framing ────────────────────────────────────────────────
  // The pure byte functions re-implemented honestly — framing is cheap enough
  // that mimicking the Rust codec exactly beats a canned answer a test could
  // drift away from.

  @override
  Future<List<List<int>>> rabbitAirBleFrame({
    required List<int> payload,
    required int chunkSize,
  }) async {
    if (chunkSize < 3) {
      throw const FormatException(
        'a chunk must carry the 2-byte length prefix plus 1 payload byte',
      );
    }
    if (payload.length > 0xFFFF) {
      throw const FormatException('the payload must fit the u16 prefix');
    }
    final framed = [
      payload.length & 0xFF,
      (payload.length >> 8) & 0xFF,
      ...payload,
    ];
    return [
      for (var i = 0; i < framed.length; i += chunkSize)
        framed.sublist(
          i,
          i + chunkSize > framed.length ? framed.length : i + chunkSize,
        ),
    ];
  }

  @override
  Future<int?> rabbitAirBleExpectedPayloadLen({
    required List<int> firstChunk,
  }) async =>
      firstChunk.length < 2 ? null : firstChunk[0] | (firstChunk[1] << 8);

  @override
  Future<String> renderRabbitAirSetupEnvelope({
    required int id,
    required int cmd,
    String? dataJson,
  }) async {
    var data = '';
    if (dataJson != null) {
      final decoded = jsonDecode(dataJson);
      if (decoded is! Map) {
        throw const FormatException('setup data must be a JSON object');
      }
      data = ',"data":${jsonEncode(decoded)}';
    }
    return '{"id":$id,"cmd":$cmd$data}';
  }

  @override
  Future<String> rabbitAirGenerateUserKey() async =>
      '0123456789ABCDEF0123456789ABCDEF';

  @override
  Future<String> rabbitAirBleServiceUuid() async =>
      '366048ae-9f36-43cf-8004-010c0c9fa52e';

  @override
  Future<String> rabbitAirBleCommandCharacteristicUuid() async =>
      '53ef7d7d-c244-42bd-9064-a1569a521ca9';

  @override
  Future<int> rabbitAirBleMtu() async => 515;
  // ── Roomba ────────────────────────────────────────────────────────────────
  //
  // Implemented for real rather than canned, the same way the Kasa cipher above
  // is: a RoombaMqttClient test drives connect -> subscribe -> publish -> parse
  // against a loopback socket, and canned bytes would only prove the fake
  // agrees with itself. A hand copy of `protocol::roomba`, so it must be
  // updated with it; test/fakes/fake_spec_codec_roomba_parity_test.dart runs
  // the password reply through both (when the host Rust lib is built), which
  // is the only thing that makes a divergence fail.

  @override
  Future<List<int>> roombaDiscoveryProbe() async => utf8.encode('irobotmcs');

  @override
  Future<RoombaAnnouncementDto?> roombaParseAnnouncement({
    required List<int> datagram,
  }) async {
    final Object? decoded;
    try {
      decoded = jsonDecode(utf8.decode(datagram));
    } catch (_) {
      return null;
    }
    if (decoded is! Map) return null;
    final hostname = decoded['hostname']?.toString() ?? '';
    String? blid;
    for (final prefix in const ['Roomba-', 'iRobot-']) {
      if (hostname.startsWith(prefix) && hostname.length > prefix.length) {
        blid = hostname.substring(prefix.length);
        break;
      }
    }
    if (blid == null) return null;
    String field(String key) =>
        decoded is Map ? (decoded[key]?.toString() ?? '') : '';
    return RoombaAnnouncementDto(
      ver: field('ver'),
      hostname: hostname,
      blid: blid,
      robotname: field('robotname'),
      ip: field('ip'),
      mac: field('mac'),
      sw: field('sw'),
      sku: field('sku'),
      proto: field('proto'),
    );
  }

  @override
  Future<List<int>> roombaPasswordProbe() async => const [
    0xf0,
    0x05,
    0xef,
    0xcc,
    0x3b,
    0x29,
    0x00,
  ];

  @override
  Future<String> roombaParsePasswordReply({required List<int> reply}) async {
    // Mirrors protocol::roomba::parse_password_reply: [0xf0][length], the
    // probe's magic echoed back, a status byte (0x03: cannot disclose), then
    // the password up to the declared length, cut at the first NUL.
    const unsupported = [0xf0, 0x05, 0xef, 0xcc, 0x3b, 0x29, 0x03];
    bool matches(int from, int to) => List.generate(
      to - from,
      (i) => reply[from + i] == unsupported[from + i],
    ).every((ok) => ok);
    if (reply.length >= unsupported.length &&
        reply[0] == 0xf0 &&
        matches(2, 7)) {
      throw StateError('cannot disclose its password locally; use the account');
    }
    if (reply.length < 8) {
      throw StateError('the robot was not in disclosure mode');
    }
    if (reply[0] != 0xf0) throw StateError('reply opens with not 0xf0');
    final end = 2 + reply[1];
    if (reply.length < end) throw StateError('reply was cut short');
    if (end <= 7) throw StateError('reply carries no password');
    final credential = reply.sublist(7, end).takeWhile((b) => b != 0).toList();
    if (credential.isEmpty) throw StateError('reply carries an empty password');
    if (!credential.every((b) => b >= 0x20 && b < 0x7f)) {
      throw StateError('password bytes are not printable ASCII');
    }
    return ascii.decode(credential);
  }

  @override
  Future<RoombaRequestDto> renderNetworkRoombaCommand({
    required String specYaml,
    required String commandName,
    required int epochSeconds,
  }) async => RoombaRequestDto(
    topic: 'cmd',
    payload: jsonEncode({
      'command': commandName,
      'time': epochSeconds,
      'initiator': 'localApp',
    }),
  );

  @override
  Future<Map<String, String>> roombaStateFields({
    required String payload,
  }) async {
    final Object? decoded;
    try {
      decoded = jsonDecode(payload);
    } catch (_) {
      return const {};
    }
    final out = <String, String>{};
    void walk(Object? node, String prefix) {
      if (node is Map) {
        node.forEach((key, value) {
          walk(value, prefix.isEmpty ? '$key' : '$prefix.$key');
        });
      } else if (node is bool) {
        out[prefix] = node ? '1' : '0';
      } else if (node is String || node is num) {
        out[prefix] = '$node';
      }
    }

    walk(decoded, '');
    return out;
  }

  static void _mqttString(List<int> out, String value) {
    final bytes = utf8.encode(value);
    out
      ..add((bytes.length >> 8) & 0xFF)
      ..add(bytes.length & 0xFF)
      ..addAll(bytes);
  }

  static List<int> _mqttPacket(int header, List<int> body) {
    final out = <int>[header];
    var length = body.length;
    do {
      var byte = length % 128;
      length ~/= 128;
      if (length > 0) byte |= 0x80;
      out.add(byte);
    } while (length > 0);
    return out..addAll(body);
  }

  @override
  Future<List<int>> roombaConnectPacket({
    required String blid,
    required String password,
  }) async {
    final body = <int>[];
    _mqttString(body, 'MQTT');
    body
      ..add(0x04)
      ..add(0xC2)
      ..add(0x00)
      ..add(0x3C);
    _mqttString(body, blid);
    _mqttString(body, blid);
    _mqttString(body, password);
    return _mqttPacket(0x10, body);
  }

  /// Recorded by [mqttConnectPacket] — a test asserts what the session said
  /// it was without decoding a packet.
  ({String clientId, String? username, String? password})? mqttConnectArgs;

  /// Returned by [renderNetworkMqttCommand]; if [mqttRenderError] is set, the
  /// call throws it instead.
  MqttRequestDto mqttRequest = const MqttRequestDto(
    topic: 'test/topic',
    payload: 'TEST',
  );
  Object? mqttRenderError;

  /// Every command [renderNetworkMqttCommand] was asked for, in order.
  final mqttRenderCalls =
      <({String commandName, Map<String, String> values})>[];

  /// Returned by [websocketSurface]; null means the spec declares none.
  WebSocketSurfaceDto? websocketSurfaceResult;

  /// Returned by [renderNetworkWebsocketCommand]. Either a fixed frame, or a
  /// function of the command name so one fake can answer per command — which
  /// is what a two-channel device needs.
  WebSocketFrameDto Function(String commandName, int requestId)?
  websocketFrameFor;

  /// Every command [renderNetworkWebsocketCommand] was asked for, in order.
  final websocketRenderCalls =
      <({String commandName, Map<String, String> values, int requestId})>[];

  @override
  Future<WebSocketSurfaceDto?> websocketSurface(String specYaml) async =>
      websocketSurfaceResult;

  @override
  Future<WebSocketFrameDto> renderNetworkWebsocketCommand({
    required String specYaml,
    required String commandName,
    required Map<String, String> values,
    required int requestId,
  }) async {
    websocketRenderCalls.add((
      commandName: commandName,
      values: values,
      requestId: requestId,
    ));
    final build = websocketFrameFor;
    if (build != null) return build(commandName, requestId);
    return WebSocketFrameDto(channel: 'main', text: '{"cmd":"$commandName"}');
  }

  @override
  Future<List<int>> mqttConnectPacket({
    required String clientId,
    String? username,
    String? password,
  }) async {
    mqttConnectArgs = (
      clientId: clientId,
      username: username,
      password: password,
    );
    // Real bytes, not a stub: a test that asserts what went on the wire is
    // asserting this. Flags are built from what is present, the way the Rust
    // codec does, so a credential-free CONNECT differs here too.
    final body = <int>[];
    _mqttString(body, 'MQTT');
    var flags = 0x02; // clean session
    if (username != null) flags |= 0x80;
    if (password != null) flags |= 0x40;
    body
      ..add(0x04)
      ..add(flags)
      ..add(0x00)
      ..add(0x3C);
    _mqttString(body, clientId);
    if (username != null) _mqttString(body, username);
    if (password != null) _mqttString(body, password);
    return _mqttPacket(0x10, body);
  }

  @override
  Future<MqttRequestDto> renderNetworkMqttCommand({
    required String specYaml,
    required String commandName,
    required Map<String, String> values,
  }) async {
    mqttRenderCalls.add((commandName: commandName, values: values));
    if (mqttRenderError != null) throw mqttRenderError!;
    return mqttRequest;
  }

  @override
  Future<String> fillMqttStateTopic({
    required String topic,
    required Map<String, String> values,
  }) async {
    // Mirrors the real codec: exact-name fill, and a value carrying the MQTT
    // topic language is refused rather than widening the subscription. Test
    // values are otherwise benign, so a simple replace matches the real
    // single-pass result.
    var filled = topic;
    values.forEach((name, value) {
      if (!topic.contains('{$name}')) return;
      if (value.contains(RegExp(r'[/+#]'))) {
        throw ArgumentError(
          'the value for {$name} carries a topic separator '
          'or wildcard ($value); it would rewrite the state topic',
        );
      }
      filled = filled.replaceAll('{$name}', value);
    });
    return filled;
  }

  @override
  Future<List<int>> mqttSubscribePacket({
    required String topic,
    required int packetId,
  }) async {
    final body = <int>[(packetId >> 8) & 0xFF, packetId & 0xFF];
    _mqttString(body, topic);
    body.add(0x00);
    return _mqttPacket(0x82, body);
  }

  @override
  Future<List<int>> mqttPublishPacket({
    required String topic,
    required List<int> payload,
  }) async {
    final body = <int>[];
    _mqttString(body, topic);
    body.addAll(payload);
    return _mqttPacket(0x30, body);
  }

  @override
  Future<List<int>> mqttPingreqPacket() async => const [0xC0, 0x00];

  @override
  Future<List<int>> mqttDisconnectPacket() async => const [0xE0, 0x00];

  @override
  Future<MqttParsedDto> mqttParseIncoming({required List<int> buffer}) async {
    final packets = <MqttIncomingDto>[];
    var cursor = 0;
    while (cursor < buffer.length) {
      final header = buffer[cursor];
      var value = 0;
      var multiplier = 1;
      var lengthBytes = 0;
      var complete = false;
      while (cursor + 1 + lengthBytes < buffer.length) {
        final byte = buffer[cursor + 1 + lengthBytes];
        value += (byte & 0x7F) * multiplier;
        lengthBytes++;
        if (byte & 0x80 == 0) {
          complete = true;
          break;
        }
        multiplier *= 128;
      }
      if (!complete) break;
      final start = cursor + 1 + lengthBytes;
      if (start + value > buffer.length) break;
      final body = buffer.sublist(start, start + value);

      switch (header >> 4) {
        case 2:
          packets.add(
            MqttIncomingDto(
              kind: 'connack',
              topic: '',
              payload: Uint8List(0),
              code: body.length > 1 ? body[1] : 0,
            ),
          );
        case 9:
          packets.add(
            MqttIncomingDto(
              kind: body.skip(2).contains(0x80) ? 'suback_refused' : 'suback',
              topic: '',
              payload: Uint8List(0),
              code: body.length > 1 ? (body[0] << 8) | body[1] : 0,
            ),
          );
        case 3:
          final topicLen = (body[0] << 8) | body[1];
          final topic = utf8.decode(body.sublist(2, 2 + topicLen));
          final skip = ((header >> 1) & 0x03) > 0 ? 2 : 0;
          packets.add(
            MqttIncomingDto(
              kind: 'publish',
              topic: topic,
              payload: Uint8List.fromList(body.sublist(2 + topicLen + skip)),
              code: 0,
            ),
          );
        case 13:
          packets.add(
            MqttIncomingDto(
              kind: 'pingresp',
              topic: '',
              payload: Uint8List(0),
              code: 0,
            ),
          );
        default:
          packets.add(
            MqttIncomingDto(
              kind: 'other',
              topic: '',
              payload: Uint8List(0),
              code: header >> 4,
            ),
          );
      }
      cursor = start + value;
    }
    return MqttParsedDto(packets: packets, consumed: cursor);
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
  }) async {
    storedMaxWrites.add(maxWrite);
    encodeStoredCalls.add((
      specYaml: specYaml,
      width: width,
      height: height,
      rgb: List.of(rgb),
      name: name,
      cid: cid,
      timeSecs: timeSecs,
      scroll: scroll,
      speed: speed,
      sequence: sequence,
    ));
    if (encodeStoredError != null) throw encodeStoredError!;
    return storedPlan ?? _defaultStoredPlan(cid, rgb);
  }

  /// Every [encodeStoredText] call, in order.
  final List<
    ({
      String name,
      int cid,
      int textWidth,
      int textHeight,
      String scroll,
      int sequence,
    })
  >
  encodeTextCalls = [];

  /// Every [encodeStoredAnimation] call, in order.
  final List<
    ({
      String name,
      int cid,
      int width,
      int height,
      int frameCount,
      int frameMs,
      int sequence,
    })
  >
  encodeAnimationCalls = [];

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
  }) async {
    storedMaxWrites.add(maxWrite);
    encodeTextCalls.add((
      name: name,
      cid: cid,
      textWidth: textWidth,
      textHeight: textHeight,
      scroll: scroll,
      sequence: sequence,
    ));
    if (encodeStoredError != null) throw encodeStoredError!;
    return storedPlan ?? _defaultStoredPlan(cid, bits);
  }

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
  }) async {
    storedMaxWrites.add(maxWrite);
    encodeAnimationCalls.add((
      name: name,
      cid: cid,
      width: width,
      height: height,
      frameCount: frames.length,
      frameMs: frameMs,
      sequence: sequence,
    ));
    if (encodeStoredError != null) throw encodeStoredError!;
    return storedPlan ?? _defaultStoredPlan(cid, const [7]);
  }

  /// Maps a raw response-characteristic notification to an upload event; a
  /// test that exercises the wait-for-commit path supplies this. Defaults to
  /// "every notification is the completion", so a test only has to emit one
  /// byte on the notify stream.
  StoredUploadEventDto? Function(List<int> bytes)? storedUploadEvents;

  /// Every notification [decodeStoredUploadEvent] was asked about.
  final List<List<int>> decodeUploadEventCalls = [];

  /// One notification at a time, like the single-decode: the fake does not
  /// fragment, so a window is its notifications' events in order.
  @override
  Future<List<StoredUploadEventDto>> decodeStoredUploadEvents({
    required String specYaml,
    required List<List<int>> notifications,
  }) async => [
    for (final n in notifications)
      ?await decodeStoredUploadEvent(specYaml: specYaml, bytes: n),
  ];

  @override
  Future<StoredUploadEventDto?> decodeStoredUploadEvent({
    required String specYaml,
    required List<int> bytes,
  }) async {
    decodeUploadEventCalls.add(List.of(bytes));
    final map = storedUploadEvents;
    if (map != null) return map(bytes);
    return StoredUploadEventDto(
      kind: StoredUploadEventKind.complete,
      code: BigInt.zero,
      resumeOffset: BigInt.zero,
      progress: BigInt.zero,
    );
  }

  /// Returned by [encodeStoredPlay]; defaults to a single framed write on the
  /// command channel, mirroring [_defaultStoredPlan]'s play write.
  final StoredPlayDto? storedPlay;

  /// Every ([cid], [sequence]) [encodeStoredPlay] was asked to replay, in order.
  final List<({int cid, int sequence})> encodeStoredPlayCalls = [];

  @override
  Future<StoredPlayDto> encodeStoredPlay({
    required String specYaml,
    required int cid,
    required int sequence,
  }) async {
    encodeStoredPlayCalls.add((cid: cid, sequence: sequence));
    if (encodeStoredError != null) throw encodeStoredError!;
    return storedPlay ??
        StoredPlayDto(
          serviceUuid: 'srv',
          write: ImageWriteDto(
            characteristicUuid: 'ddp',
            bytes: Uint8List.fromList(const [2]),
          ),
        );
  }

  // ── LIFX (binary UDP) ───────────────────────────────────────────────────

  /// Bytes returned by every LIFX builder/render method. A test that only
  /// checks a send happened does not need to configure this.
  Uint8List lifxBytes = Uint8List.fromList(const [1, 2, 3]);

  /// Returned by [decodeLifxState]; defaults to a powered-off warm white.
  LifxStateDto? lifxState;

  /// Returned by [decodeLifxZones]; defaults to no zones.
  LifxZonesDto? lifxZones;

  /// Returned by [parseLifxStateService].
  LifxServiceDto? lifxService;

  /// Every [renderLifxCommand] call, in order, with the params it carried.
  final List<
    ({
      String action,
      Map<String, double> params,
      String targetMac,
      int sequence,
    })
  >
  renderLifxCalls = [];

  @override
  Future<int> lifxPort() async => 56700;

  @override
  Future<Uint8List> renderLifxCommand({
    required String action,
    required Map<String, double> params,
    required String targetMac,
    required int sequence,
  }) async {
    renderLifxCalls.add((
      action: action,
      params: Map.of(params),
      targetMac: targetMac,
      sequence: sequence,
    ));
    return lifxBytes;
  }

  @override
  Future<Uint8List> buildLifxDiscoveryProbe({required int sequence}) async =>
      lifxBytes;

  @override
  Future<Uint8List> buildLifxStateRequest({
    required String targetMac,
    required int sequence,
  }) async => lifxBytes;

  @override
  Future<Uint8List> buildLifxZonesRequest({
    required String targetMac,
    required int start,
    required int end,
    required int sequence,
  }) async => lifxBytes;

  @override
  Future<LifxServiceDto> parseLifxStateService({
    required List<int> bytes,
  }) async =>
      lifxService ??
      const LifxServiceDto(mac: 'd0:73:d5:aa:bb:cc', service: 1, port: 56700);

  @override
  Future<LifxStateDto> decodeLifxState({required List<int> bytes}) async =>
      lifxState ??
      const LifxStateDto(
        powerOn: false,
        red: 255,
        green: 255,
        blue: 255,
        brightness: 255,
        hue: 0,
        saturation: 0,
        kelvin: 3500,
        label: 'LIFX Z',
      );

  @override
  Future<LifxZonesDto> decodeLifxZones({required List<int> bytes}) async =>
      lifxZones ?? const LifxZonesDto(zonesCount: 0, zoneIndex: 0, colors: []);

  /// Returned by [decodeLifxAccessPoint].
  LifxAccessPointDto? lifxAccessPoint;

  /// Every [renderLifxSetAccessPoint] call, in order — so a provisioning test
  /// can assert the SSID/password/security handed over, without a real strip.
  final List<({String ssid, String password, int security, int sequence})>
  setAccessPointCalls = [];

  @override
  Future<int> lifxDefaultSecurity() async => 5;

  @override
  Future<Uint8List> buildLifxGetAccessPoints({required int sequence}) async =>
      lifxBytes;

  @override
  Future<Uint8List> renderLifxSetAccessPoint({
    required String ssid,
    required String password,
    required int security,
    required int sequence,
  }) async {
    setAccessPointCalls.add((
      ssid: ssid,
      password: password,
      security: security,
      sequence: sequence,
    ));
    return lifxBytes;
  }

  @override
  Future<LifxAccessPointDto> decodeLifxAccessPoint({
    required List<int> bytes,
  }) async =>
      lifxAccessPoint ??
      const LifxAccessPointDto(
        ssid: 'HomeNet',
        security: 5,
        isOpen: false,
        strength: -40,
        channel: 11,
      );

  /// Returned by [softApProfiles].
  List<SoftApProfileDto> softApProfilesResult = const [];

  /// Returned by [setupInstructions]. Either a fixed value, or a function of the
  /// YAML asked about so one fake can answer differently per spec. Null (the
  /// default function result) means "this spec has no instructions".
  SetupInstructionsDto? Function(String specYaml)? setupInstructionsFor;

  /// Every YAML [setupInstructions] was asked about, in call order.
  final List<String> setupInstructionsCalls = [];

  /// Returned by [matchSoftApSsid].
  int? Function(String ssid)? matchSoftApSsidFor;

  /// Returned by [bleProvisioningProfiles].
  List<BleProvisioningProfileDto> bleProvisioningProfilesResult = const [];

  /// Returned by [matchBleProvisioningName]. The default applies the real
  /// exact/prefix rule to [bleProvisioningProfilesResult], so a test that sets
  /// up profiles gets honest matching without also stubbing the matcher.

  /// Returned by [renderWemoConnectRequests]; if [wemoConnectError] is set, the
  /// call throws it instead (the short-passphrase path).
  List<WemoConnectAttemptDto> wemoConnectRequests = const [
    WemoConnectAttemptDto(
      method: 1,
      addLengths: true,
      request: SoapRequestDto(
        service: 'urn:Belkin:service:WiFiSetup:1',
        action: 'ConnectHomeNetwork',
        soapAction: '"urn:Belkin:service:WiFiSetup:1#ConnectHomeNetwork"',
        path: '/upnp/control/WiFiSetup1',
        body: '<connect/>',
      ),
    ),
  ];
  Object? wemoConnectError;

  /// The (rtos, iot) the last [renderWemoConnectRequests] was called with, so a
  /// test can assert the setup.xml selectors are threaded through.
  (int?, int?)? lastWemoConnectSelectors;

  /// Returned by [wemoNetworkStatus].
  WemoJoinStatus wemoStatus = WemoJoinStatus.connected;

  /// Returned by [parseWemoApList].
  List<WemoAccessPointDto> wemoApList = const [];

  @override
  Future<List<SoftApProfileDto>> softApProfiles(List<String> specYamls) async =>
      softApProfilesResult;

  @override
  Future<SetupInstructionsDto?> setupInstructions(String specYaml) async {
    setupInstructionsCalls.add(specYaml);
    return setupInstructionsFor?.call(specYaml);
  }

  int? Function(String advertisedName)? matchBleProvisioningNameFor;

  @override
  Future<List<BleProvisioningProfileDto>> bleProvisioningProfiles(
    List<String> specYamls,
  ) async => bleProvisioningProfilesResult;

  @override
  Future<int?> matchBleProvisioningName({
    required List<BleProvisioningProfileDto> profiles,
    required String advertisedName,
  }) async {
    if (matchBleProvisioningNameFor != null) {
      return matchBleProvisioningNameFor!(advertisedName);
    }
    final name = advertisedName.trim().toLowerCase();
    for (var i = 0; i < profiles.length; i++) {
      final declared = profiles[i].advertisedName.toLowerCase();
      if (declared.isEmpty) continue;
      final hit = profiles[i].exactName
          ? name == declared
          : name.startsWith(declared);
      if (hit) return i;
    }
    return null;
  }

  @override
  Future<int?> matchSoftApSsid({
    required List<SoftApProfileDto> profiles,
    required String ssid,
  }) async => matchSoftApSsidFor?.call(ssid);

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
  }) async {
    lastWemoConnectSelectors = (rtos, iot);
    if (wemoConnectError != null) throw wemoConnectError!;
    return wemoConnectRequests;
  }

  @override
  Future<WemoJoinStatus> wemoNetworkStatus({required String code}) async =>
      wemoStatus;

  @override
  Future<List<WemoAccessPointDto>> parseWemoApList({
    required String apList,
  }) async => wemoApList;

  /// Every [encodeSetPlaylist] call's cids, in order.
  final List<List<int>> encodeSetPlaylistCalls = [];

  @override
  Future<PlaylistWritesDto> encodeSetPlaylist({
    required String specYaml,
    required List<int> cids,
    required List<int> slots,
    required int sequence,
  }) async {
    encodeSetPlaylistCalls.add(List.of(cids));
    if (encodeStoredError != null) throw encodeStoredError!;
    return PlaylistWritesDto(
      serviceUuid: 'srv',
      writes: [
        ImageWriteDto(
          characteristicUuid: 'ddp',
          bytes: Uint8List.fromList(const [4]),
        ),
        ImageWriteDto(
          characteristicUuid: 'ddp',
          bytes: Uint8List.fromList(const [5]),
        ),
      ],
    );
  }

  /// Entries [decodeEffectList] returns, keyed by nothing — a test sets this.
  List<EffectEntryDto> effectListEntries = const [];

  @override
  Future<List<EffectEntryDto>> decodeEffectList({
    required String specYaml,
    required List<int> bytes,
  }) async => effectListEntries;

  /// Every play-speed value [encodePlaySpeed] was asked to set, in order.
  final List<int> encodePlaySpeedCalls = [];

  @override
  Future<StoredPlayDto> encodePlaySpeed({
    required String specYaml,
    required int speed,
    required int sequence,
  }) async {
    encodePlaySpeedCalls.add(speed);
    return _framedStub();
  }

  /// Every autorun mode [encodeAutorunMode] was asked to set, in order.
  final List<int> encodeAutorunModeCalls = [];

  @override
  Future<StoredPlayDto> encodeAutorunMode({
    required String specYaml,
    required int mode,
    required int sequence,
  }) async {
    encodeAutorunModeCalls.add(mode);
    return _framedStub();
  }

  /// Every cid [encodeRemoveApp] was asked to delete, in order.
  final List<int> encodeRemoveAppCalls = [];

  @override
  Future<StoredPlayDto> encodeRemoveApp({
    required String specYaml,
    required int cid,
    required int sequence,
  }) async {
    encodeRemoveAppCalls.add(cid);
    return _framedStub();
  }

  /// Every [encodeBookmarkEnable] call's listId, in order.
  final List<int> encodeBookmarkEnableCalls = [];

  @override
  Future<StoredPlayDto> encodeBookmarkEnable({
    required String specYaml,
    required int listId,
    required int sequence,
  }) async {
    encodeBookmarkEnableCalls.add(listId);
    return _framedStub();
  }

  /// Every [encodeBookmarkClear] call's listId, in order.
  final List<int> encodeBookmarkClearCalls = [];

  @override
  Future<StoredPlayDto> encodeBookmarkClear({
    required String specYaml,
    required int listId,
    required int sequence,
  }) async {
    encodeBookmarkClearCalls.add(listId);
    return _framedStub();
  }

  /// How many times [encodeRemoveAllApps] was called.
  int encodeRemoveAllAppsCalls = 0;

  @override
  Future<StoredPlayDto> encodeRemoveAllApps({
    required String specYaml,
    required int sequence,
  }) async {
    encodeRemoveAllAppsCalls++;
    return _framedStub();
  }

  StoredPlayDto _framedStub() => StoredPlayDto(
    serviceUuid: 'srv',
    write: ImageWriteDto(
      characteristicUuid: 'ddp',
      bytes: Uint8List.fromList(const [9]),
    ),
  );

  /// When set, [_defaultStoredPlan] carries this as its response characteristic
  /// so the widget can subscribe to the notify channel (needed to exercise the
  /// DeviceInfo-query path). Null keeps the default no-notify behaviour so
  /// existing tests are unaffected.
  String? storedResponseChar;

  StoredUploadPlanDto _defaultStoredPlan(int cid, List<int> body) =>
      StoredUploadPlanDto(
        serviceUuid: 'srv',
        uploadWrites: [
          ImageWriteDto(
            characteristicUuid: 'uploader',
            bytes: Uint8List.fromList(body),
          ),
        ],
        playWrite: ImageWriteDto(
          characteristicUuid: 'ddp',
          bytes: Uint8List.fromList(const [1]),
        ),
        responseCharacteristicUuid: storedResponseChar,
        cid: cid,
      );

  // Brother QL: printer tests drive the real codec (pure, deterministic) with a
  // fake print-service seam, so these are unused here.
  @override
  Future<Uint8List> brotherQlStatusRequest() =>
      throw UnimplementedError('brotherQlStatusRequest');

  @override
  Future<BrotherQlStatusDto> decodeBrotherQlStatus({
    required List<int> reply,
  }) => throw UnimplementedError('decodeBrotherQlStatus');

  @override
  Future<Uint8List> renderBrotherQlTestLabel({
    required String specYaml,
    required BrotherQlJobParamsDto params,
  }) => throw UnimplementedError('renderBrotherQlTestLabel');

  /// Returned by [cameraForDevice] — null (no camera) unless a camera-view test
  /// sets it to exercise the card.
  final CameraDto? cameraResult;

  @override
  Future<CameraDto?> cameraForDevice({required String specYaml}) async =>
      cameraResult;

  /// Returned by [rasterPrintForSpec] — null (not a printer) unless a
  /// printing test sets it.
  final RasterPrintDto? rasterPrintResult;

  @override
  Future<RasterPrintDto?> rasterPrintForSpec({
    required String specYaml,
    String? variant,
  }) async {
    rasterPrintVariants.add(variant);
    return rasterPrintResult;
  }

  /// The darkness and stock each [encodePrintJob] call asked for. The canvas
  /// is in [encodeImageCalls], as any other frame's.
  final List<({int? density, int? paperType})> printJobOptions = [];

  @override
  Future<ImageWritePlanDto> encodePrintJob({
    required String specYaml,
    required int width,
    required int height,
    required List<int> rgb,
    required int maxPayloadPerWrite,
    int? density,
    int? paperType,
  }) {
    printJobOptions.add((density: density, paperType: paperType));
    return encodeImageFrame(
      specYaml: specYaml,
      width: width,
      height: height,
      rgb: rgb,
      frameIndex: 0,
      maxPayloadPerWrite: maxPayloadPerWrite,
    );
  }

  /// The variant each [rasterPrintForSpec] call asked for, in order.
  final List<String?> rasterPrintVariants = [];

  /// A plain luma threshold — enough for a composer test to see black where
  /// it painted and white elsewhere, without the native library.
  @override
  Future<Uint8List> prepareMonoRaster({
    required Uint8List rgba,
    required int width,
    required int height,
    required PrintDither dither,
    required int threshold,
  }) async {
    final out = Uint8List(width * height * 3);
    for (var i = 0; i < width * height; i++) {
      final a = rgba[i * 4 + 3] / 255;
      final luma =
          (299 * rgba[i * 4] + 587 * rgba[i * 4 + 1] + 114 * rgba[i * 4 + 2]) /
          1000;
      final level = luma * a + 255 * (1 - a);
      final v = level >= threshold ? 255 : 0;
      out[i * 3] = v;
      out[i * 3 + 1] = v;
      out[i * 3 + 2] = v;
    }
    return out;
  }

  /// Returned by [readOnlySurface].
  final ReadOnlySurfaceDto? readOnlySurfaceResult;

  @override
  Future<ReadOnlySurfaceDto?> readOnlySurface({
    required String specYaml,
  }) async => readOnlySurfaceResult;

  /// Returned by [ippStatusSupported].
  final bool ippStatus;

  /// Returned by [decodeIppStatus]; null throws, like a malformed reply.
  final IppPrinterStatusDto? ippStatusResult;

  @override
  Future<bool> ippStatusSupported({required String specYaml}) async =>
      ippStatus;

  @override
  Future<Uint8List> ippStatusRequest({
    required String printerUri,
    required int requestId,
  }) async => Uint8List.fromList(printerUri.codeUnits);

  @override
  Future<IppPrinterStatusDto> decodeIppStatus({
    required List<int> reply,
  }) async =>
      ippStatusResult ?? (throw const FormatException('malformed IPP reply'));

  /// Returned by [brotherQlLabelCanvas].
  final LabelCanvasDto? brotherLabelCanvas;

  @override
  Future<LabelCanvasDto> brotherQlLabelCanvas({
    required String specYaml,
    required BrotherQlJobParamsDto params,
  }) async =>
      brotherLabelCanvas ?? (throw UnimplementedError('brotherQlLabelCanvas'));

  @override
  Future<Uint8List> renderBrotherQlJob({
    required String specYaml,
    required BrotherQlJobParamsDto params,
    required Uint8List rgb,
    required int width,
    required int height,
    int copies = 1,
  }) async {
    brotherJobCopies.add(copies);
    brotherJobParams.add(params);
    return Uint8List.fromList([width & 0xFF, height & 0xFF, ...rgb.take(3)]);
  }

  /// The `copies` each [renderBrotherQlJob] call asked for.
  final List<int> brotherJobCopies = [];

  /// The `params` each [renderBrotherQlJob] call was given.
  final List<BrotherQlJobParamsDto> brotherJobParams = [];

  /// What [rasterPrintVariantForName] answers; null unless a test sets it.
  String? rasterPrintVariant;

  @override
  Future<String?> rasterPrintVariantForName({
    required String specYaml,
    required String deviceName,
  }) async => rasterPrintVariant;

  @override
  Future<Uint8List> brotherPtStatusRequest({
    required String specYaml,
    String? variant,
  }) async => Uint8List.fromList([0x1B, 0x40, 0x1B, 0x69, 0x53]);

  /// What [describePrintRefusal] answers, for any reply.
  String? printRefusal;

  /// Every reply [describePrintRefusal] was asked about.
  final List<List<int>> printRefusalReplies = [];

  @override
  Future<String?> describePrintRefusal({
    required String specYaml,
    required List<int> reply,
  }) async {
    printRefusalReplies.add(List.of(reply));
    return printRefusal;
  }

  /// A P-touch status frame read the way the Rust decoder reads it: tape
  /// width at byte 10, media at 11, status type at 18, phase at 19, error
  /// bits at 8 and 9.
  @override
  Future<BrotherPtStatusDto> decodeBrotherPtStatus({
    required List<int> reply,
  }) async {
    if (reply.length < 32 || reply[0] != 0x80) {
      throw ArgumentError('not a P-touch status frame');
    }
    final errors = [if (reply[8] != 0 || reply[9] != 0) 'printer error'];
    final statusType = reply[18];
    return BrotherPtStatusDto(
      mediaWidthMm: reply[10],
      mediaType: reply[11],
      statusType: statusType,
      phaseType: reply[19],
      errors: errors,
      readyToPrint: errors.isEmpty && reply[19] == 0 && reply[10] > 0,
      endsJob: statusType == 1 || statusType == 2 || statusType == 4,
    );
  }

  @override
  Future<LabelCanvasDto> brotherPtLabelCanvas({
    required String specYaml,
    String? variant,
    required int tapeWidthMm,
  }) async => LabelCanvasDto(
    widthDots: tapeWidthMm == 24 ? 128 : 70,
    dpi: 180,
    mediaName: '$tapeWidthMm mm TZe tape',
  );

  @override
  Future<Uint8List> renderBrotherPtJob({
    required String specYaml,
    String? variant,
    required int tapeWidthMm,
    required Uint8List rgb,
    required int width,
    required int height,
  }) async => Uint8List.fromList([tapeWidthMm, width & 0xFF, height & 0xFF]);
}
