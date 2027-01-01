// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show immutable;

import '../src/rust/api/classic_api.dart' show ClassicEntryDto;
import '../src/rust/api/device_api.dart';
import '../src/rust/api/readonly_api.dart' show ReadOnlySurfaceDto;
import '../src/rust/api/print_api.dart'
    show
        BrotherPtStatusDto,
        IppPrinterStatusDto,
        LabelCanvasDto,
        PrintDither,
        RasterPrintDto;
import '../src/rust/api/spec_handle.dart'
    show
        CatalogueEntryDto,
        GattCharacteristicDto,
        SpecLoadFailureDto,
        SpecModelDto,
        SsdpNameQueryDto,
        UdpProbeDto;

// Re-export the flutter_rust_bridge DTOs so widgets and tests depend on this
// abstraction instead of importing the generated bindings directly. The DTOs
// have const constructors, so a fake codec can build them by hand in tests
// without the native library. (Their generated `==` compares List fields by
// reference, not deeply — see device_spec_match_provider for where the match
// lookup works around that.)
export '../src/rust/api/classic_api.dart' show ClassicEntryDto;
export '../src/rust/api/readonly_api.dart' show ReadOnlySurfaceDto;
export '../src/rust/protocol/readonly.dart' show ReadOnlyCommandDto;
export '../src/rust/api/device_api.dart'
    show
        DeviceSpecDto,
        EntityDto,
        AskFirstDto,
        EntityActionDto,
        EntityWriteDto,
        ServiceDto,
        CharacteristicDto,
        CommandDto,
        ParameterDto,
        FormatFieldDto,
        DecodedValueDto,
        ImageUploadDto,
        UploadOptionDto,
        PanelProbeDto,
        PanelResolutionDto,
        ImageWriteDto,
        ImageWritePlanDto,
        AnalogFormatDto,
        DigitalStateDto,
        ReplyWaitDto,
        CompletionPollDto,
        StoredUploadDto,
        StoredUploadPlanDto,
        StoredUploadEventDto,
        StoredUploadEventKind,
        StoredPlayDto,
        PlaylistWritesDto,
        EffectEntryDto,
        MatchResult,
        MatchConfidence,
        MacPrefixDto,
        ManufacturerMaskDto,
        ManufacturerPrefixDto,
        ManufacturerRecordDto,
        ServiceDataEvidence,
        ServiceDataRecordDto,
        ServiceDataShapeDto,
        ScanMatch,
        ScannedDeviceDto,
        NetworkDeviceDto,
        SpecIdentityDto,
        NetworkEntityDto,
        NetworkEntitySurfaceDto,
        NetworkStateProbeDto,
        NetworkCapabilitiesDto,
        NetworkCredentialDto,
        NetworkCredentialIssuanceDto,
        NetworkPinPairingDto,
        NetworkActionDto,
        NetworkOptionDto,
        NetworkReadBackDto,
        NetworkReadingDto,
        NetworkReadingKind,
        NetworkSourceParamDto,
        NetworkInstanceDto,
        NetworkRoleReadingDto,
        SoapRequestDto,
        HttpHeaderDto,
        HttpRequestDto,
        KasaRequestDto,
        PlainLanAskDto,
        PlainLanBlankDto,
        PlainLanCheckDto,
        PlainLanFrameDto,
        PlainLanRequestDto,
        PlainLanReplyDto,
        YeelightRequestDto,
        YeelightReplyDto,
        LimitlessledFrameDto,
        PopledUdpSendDto,
        PopledUdpReplyDto,
        TuyaBroadcastDto,
        RabbitAirRequestDto,
        RoombaRequestDto,
        MqttRequestDto,
        WebSocketSurfaceDto,
        WebSocketFrameDto,
        WebSocketChannelDto,
        WebSocketHeaderDto,
        RoombaAnnouncementDto,
        MqttIncomingDto,
        MqttParsedDto,
        QuerySourceDto,
        LifxServiceDto,
        LifxStateDto,
        LifxZoneColorDto,
        LifxZonesDto,
        LifxAccessPointDto,
        SoftApProfileDto,
        BleProvisioningProfileDto,
        SecurityAdvisoryDto,
        SafetyAdvisoryDto,
        SetupInstructionsDto,
        SetupMethodDto,
        SetupStageDto,
        SetupStepDto,
        TroubleshootingDto,
        FactoryResetDto,
        FactoryResetProcedureDto,
        RejoinDto,
        PairingDto,
        PairingPinDto,
        PairingExclusivityDto,
        PairingModeDto,
        UnpairDto,
        WemoAccessPointDto,
        WemoConnectAttemptDto,
        WemoJoinStatus,
        BrotherQlStatusDto,
        BrotherQlJobParamsDto,
        CameraDto,
        CameraStreamDto,
        CameraKeepaliveDto,
        BleAutoReplyDto,
        BleHandshakeDto,
        BleHandshakeStepDto,
        BleKeepAliveDto,
        StateTopicFallbackDto,
        WindowedStreamDto;

// `MacPrefixDto.confidence` is generated into the spec module rather than the
// api one, because the enum is declared where the catalogue is parsed. Callers
// of this abstraction should not have to know that.
export '../src/rust/spec/types.dart' show MacPrefixConfidence;

// `ParameterDto.allowed` crosses the FFI as flutter_rust_bridge's Int64List
// (a List<BigInt>, not dart:typed_data's). Re-export it so tests and widgets
// can build parameter DTOs carrying allowed values while still depending only
// on this abstraction.
export 'package:flutter_rust_bridge/flutter_rust_bridge.dart' show Int64List;

// The catalogue DTOs live in their own generated module because the Rust
// types that produce them do. Re-exported here for the same reason every
// other DTO is: consumers depend on this abstraction, not on where
// flutter_rust_bridge happened to put a file.
export '../src/rust/api/spec_handle.dart'
    show
        CatalogueEntryDto,
        GattCharacteristicDto,
        SpecLoadFailureDto,
        SpecModelDto,
        SsdpNameQueryDto,
        UdpIdentityFieldDto,
        UdpProbeDto;

// The printing DTOs, from their own generated module for the same reason.
export '../src/rust/api/print_api.dart'
    show
        BrotherPtStatusDto,
        IppMarkerDto,
        IppPrinterStatusDto,
        LabelCanvasDto,
        PrintChoiceDto,
        PrintDither,
        PrintMediaDto,
        RasterPrintDto;

/// Abstraction over the Rust device-spec codec (flutter_rust_bridge FFI).
///
/// The production implementation ([RealSpecCodec]) delegates to the generated
/// top-level functions in `src/rust/api/device_api.dart`, which require the
/// native Rust library to be loaded. Wrapping them behind this interface lets
/// the typed-control UI be unit/widget-tested with a fake that returns
/// hand-built specs and canned bytes, with no native library present.
abstract class SpecCodec {
  /// Parse a device-spec YAML string into a [DeviceSpecDto].
  Future<DeviceSpecDto> loadDeviceSpec(String yaml);

  /// Parse the whole catalogue and hold it, returning the handle the match,
  /// scan, adopt and group paths ask through.
  ///
  /// [specs] is key → YAML in catalogue order (bundled assets first, then
  /// installed packs oldest first — the order the pack-shadows-bundled rule,
  /// and the newer-pack-shadows-older one, depend on).
  ///
  /// The catalogue is loaded, not returned: parsing 203 specs into 203
  /// [DeviceSpecDto]s and decoding them on the UI isolate was a ~70-77 ms
  /// stall on the first scan result, for data that only two dozen light
  /// fields per spec were ever read from. What comes back is those fields
  /// ([SpecCatalogue.specs]) plus the ability to ask for one spec's full DTO
  /// by index, for the one or two a screen actually renders.
  ///
  /// [onProgress] is called with the number of specs parsed so far after
  /// each chunk, for a caller that wants to show the warm-up.
  Future<SpecCatalogue> loadCatalogue(
    Map<String, String> specs, {
    void Function(int loaded, int total)? onProgress,
  });

  /// Which of the spec's `device.variants[]` the BLE device in front of us
  /// could be, from what it advertised and what it carries.
  ///
  /// Checked against each entity's own `variants`. Not the surviving entity
  /// NAMES, which was the obvious shape and is wrong: a family spec can
  /// declare two entities with one name on different command dialects, so a
  /// name is not an identity here.
  ///
  /// Separate from [loadDeviceSpec] because that one is cached by spec string
  /// and must stay device-independent — a device-dependent answer there would
  /// serve one unit's narrowing to the next. Empty means DO NOT NARROW:
  /// narrowing a device we cannot identify would blank it.
  Future<List<String>> bleVariantNamesForDevice({
    required String yaml,
    required String deviceName,
    required List<String> serviceUuids,
  });

  /// Find every spec matching a device we are already connected to, with the
  /// reasons it matched. Expects discovered GATT service UUIDs.
  Future<List<MatchResult>> matchDeviceToSpec({
    required List<DeviceSpecDto> specs,
    required String deviceName,
    required List<String> advertisedServiceUuids,
  });

  /// Rank the catalogue against one device seen during a scan, best first.
  ///
  /// Takes identities rather than whole specs: this runs per newly-seen device
  /// while a scan is in flight, and pushing 70-odd parsed specs across the FFI
  /// boundary each time would cost far more than the matching.
  Future<List<ScanMatch>> matchScannedDevice({
    required List<SpecIdentityDto> identities,
    required ScannedDeviceDto device,
  });

  /// Rank the catalogue against one device found on the local network.
  ///
  /// Shares [matchScannedDevice]'s confidence vocabulary, so a badge means the
  /// same thing whichever tab it appears on.
  Future<List<ScanMatch>> matchNetworkDevice({
    required List<SpecIdentityDto> identities,
    required NetworkDeviceDto device,
  });

  /// Encode a named command into bytes for a BLE write.
  Future<Uint8List> encodeCommand({
    String? specYaml,
    String? serviceUuid,
    required String charUuid,
    required String commandName,
    required Map<String, double> params,
  });

  /// Encode a named command into ordered BLE writes. The default preserves
  /// the single-write contract; packetized transports override it.
  Future<List<Uint8List>> encodeCommandWrites({
    String? specYaml,
    String? serviceUuid,
    required String charUuid,
    required String commandName,
    required Map<String, double> params,
  }) async {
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

  /// [encodeCommandWrites] for a command filled from stored [credentials],
  /// by credential name. A missing or wrong-length one fails the encode.
  Future<List<Uint8List>> encodeCommandWritesWithCredentials({
    required String specYaml,
    String? serviceUuid,
    required String charUuid,
    required String commandName,
    required Map<String, double> params,
    required Map<String, List<int>> credentials,
  });

  /// Decode raw bytes from a BLE read/notify into named values.
  Future<List<DecodedValueDto>> decodeValue({
    String? specYaml,
    String? serviceUuid,
    required String charUuid,
    required List<int> bytes,
  });

  /// The services among [serviceUuids] the Bluetooth SIG defines and the core
  /// can read or drive with no spec, shaped like a spec's own.
  Future<List<ServiceDto>> identifyStandardProfiles(List<String> serviceUuids);

  /// Decode a value of a standard service. [recent] is the notifications of
  /// the same characteristic just before [bytes], oldest first: a cadence is
  /// the difference between two of them.
  Future<List<DecodedValueDto>> decodeStandardValue({
    required String serviceUuid,
    required String charUuid,
    List<List<int>> recent = const [],
    required List<int> bytes,
  });

  /// Encode a setpoint for a `number`/`climate` entity into the write that
  /// applies it, and say where to send it.
  ///
  /// [value] is in the entity's DECODED unit — degrees, percent — because
  /// that is what the user picked. Inverting the spec's linear transform to
  /// get raw bytes happens in Rust, so the UI never has to know whether a
  /// device speaks centidegrees or `raw * 0.5 + 85`.
  ///
  /// Pass [entityIndex] ([EntityDto.entityIndex]) whenever the DTO carries
  /// one: a family spec can declare two entities with one name (the
  /// walking pad's WiLink and FTMS "Target Speed"), and by name alone Rust
  /// refuses rather than encoding against the wrong one.
  ///
  /// [current] is what [EntityActionDto.currentFrom] just read, for an action
  /// that names one: the value goes out inside that frame.
  Future<EntityWriteDto> encodeEntityValue({
    required String specYaml,
    required String entityName,
    int? entityIndex,
    required double value,
    List<int>? current,
  });

  /// Encode one RGB888 image frame into the ordered BLE writes that display
  /// it, dispatched on the spec's `protocol_handler`.
  ///
  /// [rgb] is row-major, `width * height * 3` bytes. [frameIndex] sequences
  /// consecutive frames of an animation, and [maxPayloadPerWrite] is the
  /// usable bytes per BLE write (ATT MTU - 3; 20 when the MTU is unknown).
  /// [options] is what was chosen of [ImageUploadDto.uploadOptions].
  Future<ImageWritePlanDto> encodeImageFrame({
    required String specYaml,
    required int width,
    required int height,
    required List<int> rgb,
    required int frameIndex,
    required int maxPayloadPerWrite,
    Map<String, int> options = const {},
  });

  /// A looping animation as one upload the device then plays by itself, for a
  /// spec whose [ImageUploadDto.animatedUpload] says it can.
  Future<ImageWritePlanDto> encodeImageAnimation({
    required String specYaml,
    required int width,
    required int height,
    required List<List<int>> frames,
    required int delayMs,
    required int maxPayloadPerWrite,
  });

  /// The query that makes a panel state its size, for a handler that has one
  /// (see [panelResolutionFromReply]); null otherwise.
  /// [localSecondsOfDay] is the phone's own time of day: one panel's only
  /// size query is also the command that sets its clock.
  Future<PanelProbeDto?> panelProbe({
    required String specYaml,
    required int localSecondsOfDay,
  });

  /// The plan for a command that is a conversation rather than a write, or
  /// null for one [encodeCommandWrites] encodes. That one refuses what this
  /// returns a plan for, so ask here first.
  Future<ImageWritePlanDto?> encodeCommandExchange({
    String? specYaml,
    String? serviceUuid,
    required String charUuid,
    required String commandName,
    required Map<String, double> params,
    required int maxPayloadPerWrite,
  });

  /// The characteristic to read just before a command to [charUuid] of a
  /// standard service, whose value [encodeStandardCommand] then wants. Null
  /// for nearly every one, which [encodeCommandExchange] and
  /// [encodeCommandWrites] encode.
  Future<String?> standardCommandNeeds({
    required String serviceUuid,
    required String charUuid,
  });

  /// The plan for a command of a standard service that is completed with
  /// [state], the value of what [standardCommandNeeds] named.
  Future<ImageWritePlanDto> encodeStandardCommand({
    required String serviceUuid,
    required String charUuid,
    required String commandName,
    required Map<String, double> params,
    required List<int> state,
  });

  /// The signals in an I/O module's Digital value. [count] is its Number of
  /// Digitals descriptor, where it has one.
  Future<List<DigitalStateDto>> decodeDigitals(List<int> bytes, {int? count});

  /// The write that switches signal [index] of [count] and leaves the rest.
  Future<List<int>> encodeDigital({
    required int count,
    required int index,
    required bool on,
  });

  /// What an Analog characteristic's Presentation Format and Valid Range
  /// descriptors say about it.
  Future<AnalogFormatDto> describeAnalog({
    List<int>? presentation,
    List<int>? validRange,
  });

  /// An Analog value in its unit, or null for no number.
  Future<double?> decodeAnalog(List<int> bytes, {List<int>? presentation});

  /// The write that sets an Analog characteristic to [value], in its unit.
  Future<List<int>> encodeAnalog(
    double value, {
    List<int>? presentation,
    List<int>? validRange,
  });

  /// The size stated in the notifications that followed [panelProbe], or null.
  Future<PanelResolutionDto?> panelResolutionFromReply({
    required String specYaml,
    required List<List<int>> notifications,
  });

  /// The device's REAL panel resolution, read from its advertisement per the
  /// spec's `image_upload.resolution_advertisement`. Lets a `device_reported`
  /// panel's editor default the canvas to the true size before connecting.
  /// [manufacturerData] is company id -> value bytes (as the scan captured it).
  /// Null when the spec declares no advertised resolution, no record matches,
  /// or the bytes are out of range.
  Future<PanelResolutionDto?> advertisedResolution({
    required String specYaml,
    required Map<int, List<int>> manufacturerData,
  });

  /// The device's REAL panel resolution decoded from its M_DEVICE_INFO_NOTIFY
  /// push (mt=2103) — the source used on a reconnect that carries no
  /// advertisement. [notifications] are raw notify events collected off the DDP
  /// notify characteristic in a short window; the core reassembles them (the
  /// message spans several notifications at a low MTU) and reads its
  /// width/height fields. Null when none carried a DeviceInfo.
  Future<PanelResolutionDto?> deviceInfoResolution({
    required List<List<int>> notifications,
  });

  /// The control surface a spec declares for one discovered network device —
  /// the SOAP counterpart of a BLE spec's entities, plus the names of
  /// declared entities that resolve nothing (the hide-rule note's count).
  ///
  /// [ssdpTargets] is what the device itself answered to; it narrows a family
  /// spec's variant-scoped entities to the model actually found, so a Wemo
  /// plug never grows the slow cooker's controls. [knownVariants] narrows the
  /// ones no discovery answer can: the models an earlier surface's
  /// `probeVariants` said this device is.
  Future<NetworkEntitySurfaceDto> networkEntitiesForDevice({
    required String specYaml,
    required List<String> ssdpTargets,
    List<String> knownVariants = const [],
  });

  /// [networkEntitiesForDevice] with the device's state replies in hand:
  /// variants the spec identifies by reply shape (`state_probe`) resolve
  /// strictly against the flattened replies instead of optimistically, so
  /// the surface settles on what the device actually is. [stateKeys] maps
  /// each state command's name to the flattened key→value map of its reply.
  Future<NetworkEntitySurfaceDto> networkEntitiesForStateKeys({
    required String specYaml,
    required List<String> ssdpTargets,
    required Map<String, Map<String, String>> stateKeys,
  });

  /// Spec-declared capabilities of a network device's control path — the
  /// signed-session protocol it prefers, its declared control port and URL
  /// scheme — so the transport layer routes on what the spec says instead of
  /// per-device discovery-string checks.
  Future<NetworkCapabilitiesDto> networkCapabilities({
    required String specYaml,
  });

  /// What this spec says a client must HOLD before it can drive the device —
  /// every `credential:<name>` its commands refer to, joined to the setup
  /// method that issues it where the spec declares one.
  ///
  /// Answered for the device rather than per action: "what do I need before
  /// this screen works" is the question, and a per-action answer misses the
  /// credential no action mentions (Hue's `clientkey`, issued at pairing and
  /// obtainable at no other time).
  Future<List<NetworkCredentialDto>> credentialsForDevice(String specYaml);

  /// How to pair with this device by a PIN it shows on its screen, or null
  /// where its spec describes no such thing.
  Future<NetworkPinPairingDto?> networkPinPairing(String specYaml);

  /// Apply a spec-declared credential derivation (`base64_sha512`) to what the
  /// person typed — the sticker password in, the wire value out.
  Future<String> deriveCredentialValue({
    required String derivation,
    required String value,
  });

  /// Render a named command from the spec's `commands` block into a POSTable
  /// SOAP request. [values] carries what the user picked plus any read-back
  /// values fetched from the device; the spec's defaults fill the rest.
  Future<SoapRequestDto> renderNetworkCommand({
    required String specYaml,
    required String commandName,
    required Map<String, String> values,
  });

  /// Render a named `transport: http` command into a sendable plain-HTTP
  /// request — [renderNetworkCommand]'s sibling for the transport with no
  /// envelope (Roku ECP's keypresses). An action's `transport` field says
  /// which of the two to call; each renderer declines the other's commands.
  Future<HttpRequestDto> renderNetworkHttpCommand({
    required String specYaml,
    required String commandName,
    required Map<String, String> values,
  });

  /// Render the HTTP request that reads a state command's values — on an
  /// instanced entity, the one GET that enumerates every child and carries
  /// all their state. [values] fills the path's placeholders (the pairing
  /// credential, on a Hue bridge); a missing one fails the render.
  Future<HttpRequestDto> renderNetworkHttpStateRequest({
    required String specYaml,
    required String stateCommand,
    required Map<String, String> values,
  });

  /// The second spelling of each state topic the spec declares one for, as
  /// declared (placeholders unfilled). Empty for a spec with no
  /// `state_topic_fallback` — all but ratgdo, today.
  ///
  /// A subscription has no 404 to fall back on, so the MQTT sender listens on
  /// both spellings rather than waiting out a topic that may simply never be
  /// published.
  Future<List<StateTopicFallbackDto>> specStateTopicFallbacks({
    required String specYaml,
  });

  /// The ordered handshake the spec wants run on every BLE connect, before
  /// anything else is read or written — the schema's `initialization`, both
  /// the device-wide block and each service's.
  ///
  /// Rust decides what to send and in what order; the caller is a loop.
  /// [BleHandshakeDto.described] carries the steps the spec could only state
  /// in prose, so a client knows when it has run half a handshake.
  Future<BleHandshakeDto> specBleHandshake({required String specYaml});

  /// Enumerate the children an instanced entity's state reply carries, in the
  /// hub's own order.
  Future<List<NetworkInstanceDto>> listNetworkInstances({
    required String specYaml,
    required String entityName,
    required String stateReply,
  });

  /// Read one child's roles out of an instanced entity's state reply. Empty
  /// for a child the reply no longer carries — rendered as unknown, never as
  /// a fabricated "off".
  Future<List<NetworkRoleReadingDto>> readNetworkInstance({
    required String specYaml,
    required String entityName,
    required String stateReply,
    required String instanceId,
  });

  /// Render the argument-less request that reads a state command's values.
  Future<SoapRequestDto> renderNetworkStateRequest({
    required String specYaml,
    required String stateCommand,
  });

  /// Render a named `transport: tcp-json` command into the JSON to send — the
  /// Kasa sibling of [renderNetworkCommand]/[renderNetworkHttpCommand], for
  /// the TP-Link Smart Home protocol (JSON over a raw TCP socket on port 9999).
  /// The action's `transport` field says which renderer to call.
  Future<KasaRequestDto> renderNetworkKasaCommand({
    required String specYaml,
    required String commandName,
    required Map<String, String> values,
  });

  /// Render the JSON that polls a Kasa state command (`get_sysinfo`) — the Kasa
  /// counterpart of [renderNetworkStateRequest].
  Future<KasaRequestDto> renderNetworkKasaStateRequest({
    required String specYaml,
    required String stateCommand,
  });

  /// Encrypt and length-frame a Kasa JSON request for the TCP control socket.
  /// The XOR-autokey cipher lives in Rust; a client just writes these bytes.
  Future<List<int>> kasaEncodeFrame({required String json});

  /// Decode a length-framed Kasa TCP reply back to its JSON text. Throws on a
  /// short/truncated frame rather than returning garbage.
  Future<String> kasaDecodeFrame({required List<int> frame});

  /// Encrypt a Kasa JSON request as a UDP discovery datagram (no length prefix).
  Future<List<int>> kasaEncryptDatagram({required String json});

  /// Decode a Kasa UDP reply datagram (no length prefix) back to its JSON text.
  Future<String> kasaDecodeDatagram({required List<int> datagram});

  /// Render a Yeelight LAN command into the JSON to send. Its own renderer
  /// because `tcp-json` is several vendors' framing: an action's `transport`
  /// says `yeelight_lan` where this applies.
  Future<YeelightRequestDto> renderNetworkYeelightCommand({
    required String specYaml,
    required String commandName,
    required Map<String, String> values,
  });

  /// Render the JSON that polls a Yeelight state command (`get_prop`).
  Future<YeelightRequestDto> renderNetworkYeelightStateRequest({
    required String specYaml,
    required String stateCommand,
  });

  /// One Yeelight message as the bytes that go on the socket.
  Future<List<int>> yeelightEncodeLine({required String json});

  /// What one line off a Yeelight socket means for the request in flight:
  /// whether it answers it (the lamp also pushes notifications), any error,
  /// and a `get_prop` result zipped onto the names it was requested under.
  Future<YeelightReplyDto> yeelightDecodeReply({
    required String requestJson,
    required String line,
  });

  /// Render a command of a spec that needs no handler — one whose `body` IS
  /// the wire: a JSON datagram (WiZ, Sengled), a terminated text line (TiVo),
  /// a frame of bytes (Magic Home) or a bracketed message (Haiku). Refused for
  /// anything whose framing or encryption the spec leaves unstated; an
  /// action's `transport` opens with `plain_` where this applies.
  Future<PlainLanRequestDto> renderNetworkPlainCommand({
    required String specYaml,
    required String commandName,
    required Map<String, String> values,
  });

  /// Render the request that polls a handler-less state command.
  Future<PlainLanRequestDto> renderNetworkPlainStateRequest({
    required String specYaml,
    required String stateCommand,
  });

  /// What one datagram back from a JSON-datagram device means: whether it is
  /// a reply at all, the device's own refusal, and the reply flattened to
  /// the dotted paths a `state_mapping` names.
  Future<PlainLanReplyDto> plainLanDecodeReply({required List<int> payload});

  /// What the status frame that answered a byte-frame state request says.
  /// [request] is the payload that was sent, which is what identifies the
  /// protocol and so how to read the answer.
  Future<PlainLanReplyDto> plainLanDecodeBinaryReply({
    required List<int> request,
    required List<int> payload,
  });

  /// [frame] with its blanks filled from [fields]. Throws for one that has
  /// nothing to fill it.
  Future<Uint8List> plainLanSettle({
    required PlainLanFrameDto frame,
    required Map<String, String> fields,
  });

  /// Why a device that said [fields] of itself must not be sent [payload], or
  /// null when it may be.
  Future<String?> plainLanRefusal({
    required List<int> payload,
    required Map<String, String> fields,
  });

  /// The identity in a discovery reply that is a struct of bytes (the
  /// `binary` identity dialect), or null for one that is no known kind.
  Future<Map<String, String>?> binaryDiscoveryFields({
    required List<int> datagram,
  });

  /// The frame that asks a device's main WebSocket for [uri].
  Future<String> renderNetworkWebsocketQuery({
    required String specYaml,
    required String uri,
    required int requestId,
  });

  /// The message to send, once [answer] (everything heard so far) holds what
  /// [ask] asked the device for; null until it does.
  Future<Uint8List?> plainLanAddress({
    required List<int> payload,
    required PlainLanAskDto ask,
    required List<int> answer,
  });

  /// The settings in what a bracketed-message device sent back.
  Future<PlainLanReplyDto> plainLanDecodeTaggedReply({
    required List<int> payload,
  });

  /// The properties in what a SLIP-framed device sent back, by [names].
  Future<PlainLanReplyDto> plainLanDecodeSlipReply({
    required List<int> payload,
    required Map<int, String> names,
  });

  /// Render a legacy LimitlessLED command to the complete timed sequence one
  /// send puts on the wire. [values] may carry `zone` (1-4) beside the
  /// command's own parameters; absent addresses all zones.
  Future<List<LimitlessledFrameDto>> renderNetworkLimitlessledCommand({
    required String specYaml,
    required String commandName,
    required Map<String, String> values,
  });

  // ── LOY SPACE / popled panel over Wi-Fi (UDP 9090) ─────────────────────
  // The BLE backpack's frame in UDP datagrams, per led-space.yaml. None of
  // it has been run against a panel; see rust/src/protocol/popled_udp.rs.

  /// Render a Wi-Fi popled command to its frame body; [popledUdpFrame] then
  /// frames it with the client's own sequence number.
  Future<Uint8List> renderNetworkPopledCommand({
    required String specYaml,
    required String commandName,
    required Map<String, String> values,
  });

  /// Frame [body] with [seq] and split it into the panel's datagrams.
  Future<PopledUdpSendDto> popledUdpFrame({
    required int seq,
    required List<int> body,
  });

  /// Every complete frame in what a panel sent back, in order; anything that
  /// is not one reads as nothing.
  Future<List<PopledUdpReplyDto>> popledUdpReadReplies({
    required List<Uint8List> datagrams,
  });

  /// The identity a datagram answering the panel's discovery probe carries
  /// (the `popled` identity dialect), or null for one that names no panel.
  Future<Map<String, String>?> popledUdpDiscoveryFields({
    required List<int> datagram,
  });

  /// The body of the query that makes a panel state its size.
  Future<Uint8List> popledUdpPanelQuery();

  /// The frame bodies that store and show [frames] on a Wi-Fi panel, each to
  /// be sent in its own acknowledged frame: the BLE backpack's GIF upload,
  /// not the spec's zlib-bmp program, and untested over Wi-Fi.
  Future<List<Uint8List>> popledUdpUploadBodies({
    required String specYaml,
    required int width,
    required int height,
    required List<Uint8List> frames,
    required int delayMs,
  });

  /// The fields of a SenseME discovery reply, the `field:N` identity dialect,
  /// or null for a datagram that is not one.
  Future<List<String>?> parseSensemeDiscoveryReply({
    required List<int> datagram,
  });

  /// Parse a Tuya discovery datagram (UDP 6666 plaintext / 6667 fixed-key
  /// AES-128-ECB) into the identity it advertises, or null when the bytes are
  /// not a Tuya broadcast. Identify-only: the decrypt unwraps the device's own
  /// beacon, never a control channel.
  Future<TuyaBroadcastDto?> tuyaParseBroadcast({required List<int> datagram});

  // ── Rabbit Air (encrypted JSON over UDP) ──────────────────────────────────
  // Like Kasa the invocation is JSON, but the wire crypto is real:
  // AES-128-CBC under the per-device user key, the random IV appended as the
  // datagram's last 16 bytes. Byte-in/byte-out, same as Kasa — Dart owns the
  // socket, the retries, and the request-id matching.

  /// Render a named `transport: udp` command into the Rabbit Air envelope
  /// JSON to send — the sibling of [renderNetworkKasaCommand]. [requestId] is
  /// the caller's fresh nonce (the reply echoes it); [deviceTs] is the
  /// device-clock timestamp, extrapolated from the learned offset.
  Future<RabbitAirRequestDto> renderNetworkRabbitAirCommand({
    required String specYaml,
    required String commandName,
    required Map<String, String> values,
    required int requestId,
    required int deviceTs,
  });

  /// Render the envelope that polls a Rabbit Air state command (`get_state`),
  /// or the `time_sync` handshake command — the counterpart of
  /// [renderNetworkKasaStateRequest].
  Future<RabbitAirRequestDto> renderNetworkRabbitAirStateRequest({
    required String specYaml,
    required String stateCommand,
    required int requestId,
    required int deviceTs,
  });

  /// The UDP port every Rabbit Air purifier listens on (9009).
  Future<int> rabbitAirPort();

  /// Encrypt an envelope for the wire under the 16-byte user key (its
  /// 32-hex-character spelling); the returned datagram is ciphertext with the
  /// random IV appended as the last 16 bytes. Throws on a malformed key.
  Future<List<int>> rabbitAirEncryptDatagram({
    required String userKey,
    required String plaintext,
  });

  /// Decrypt a reply datagram back to its JSON text. Throws on a wrong key or
  /// a short/mis-sized datagram rather than returning garbage.
  Future<String> rabbitAirDecryptDatagram({
    required String userKey,
    required List<int> datagram,
  });

  /// The clock offset a `time_sync` reply teaches: the reply's `data.ts`
  /// minus [localNowSecs]. Throws on a reply carrying `error` or no `data.ts`.
  Future<int> rabbitAirTimeSyncOffset({
    required String replyJson,
    required int localNowSecs,
  });

  // ── Rabbit Air BLE provisioning transport ─────────────────────────────────
  // The same payload a UDP datagram would carry, framed for the GATT command
  // characteristic: a 2-byte little-endian payload-length prefix, then
  // consecutive chunks. Dart owns the connection, MTU negotiation,
  // notification accumulation, and the response timeout.

  /// Frame [payload] for the BLE command characteristic: the length prefix,
  /// then chunks of [chunkSize] bytes, in write order. Throws when
  /// [chunkSize] cannot carry the prefix plus one payload byte.
  Future<List<List<int>>> rabbitAirBleFrame({
    required List<int> payload,
    required int chunkSize,
  });

  /// The total payload length the first notification of a BLE reply
  /// announces, or null when the chunk is shorter than the 2-byte prefix and
  /// must be ignored.
  Future<int?> rabbitAirBleExpectedPayloadLen({required List<int> firstChunk});

  /// Render a setup-phase envelope: minified cleartext `{"id":id,"cmd":cmd}`
  /// with `,"data":<object>` when [dataJson] is supplied — no `ts`, no
  /// encryption. [id] is the caller's per-client counter starting at 0.
  /// Throws when [dataJson] is not a JSON object.
  Future<String> renderRabbitAirSetupEnvelope({
    required int id,
    required int cmd,
    String? dataJson,
  });

  /// Generate a user key the way the vendor app does: 32 random uppercase
  /// hex characters, pushed during setup (cmd 5, type 4).
  Future<String> rabbitAirGenerateUserKey();

  /// The GATT service UUID the Rabbit Air BLE protocol lives on.
  Future<String> rabbitAirBleServiceUuid();

  /// The command characteristic UUID: write-with-response for requests,
  /// notifications for responses.
  Future<String> rabbitAirBleCommandCharacteristicUuid();

  /// The ATT MTU the client requests (515); the negotiated chunk size is
  /// MTU - 5, and the pre-negotiation default is 512.
  Future<int> rabbitAirBleMtu();
  // ── Roomba (MQTT over TLS, on the robot) ─────────────────────────────────
  //
  // The whole protocol is koalazak/dorita980's work (MIT). Dart owns the TLS
  // socket because Rust does no I/O here; every byte that goes through it is
  // built and read on the Rust side, so the framing exists in one tested place.

  /// The nine ASCII bytes broadcast to `255.255.255.255:5678` to find robots.
  Future<List<int>> roombaDiscoveryProbe();

  /// Parse one discovery datagram. Null — not an error — for a datagram that
  /// is not from a robot: the probe is a broadcast and reaches every host on
  /// the segment, so a scan must not fail because a printer answered.
  Future<RoombaAnnouncementDto?> roombaParseAnnouncement({
    required List<int> datagram,
  });

  /// The 7-byte password-disclosure probe, written on a TLS connection to
  /// `<robot>:8883` while the robot is in disclosure mode.
  Future<List<int>> roombaPasswordProbe();

  /// Extract the password from a disclosure reply. The whole returned string
  /// is the credential — Roomba passwords begin with `:` and contain `:`
  /// separators, so a caller must never split it. Throws with text meant to be
  /// shown: "not in disclosure mode" (hold the button again) and "this model
  /// cannot disclose locally" (use the account route) are different answers.
  Future<String> roombaParsePasswordReply({required List<int> reply});

  /// Render a named `transport: mqtt` command. [epochSeconds] is the caller's
  /// clock and is required — the codec has none, and a silently defaulted
  /// timestamp is a plausible-but-wrong request.
  Future<RoombaRequestDto> renderNetworkRoombaCommand({
    required String specYaml,
    required String commandName,
    required int epochSeconds,
  });

  /// Flatten a state payload into the dotted paths entities bind to
  /// (`state.reported.batPct`). Booleans arrive as `1`/`0` so an entity's
  /// `on_when: nonzero` reads them. An unparseable payload yields an empty map
  /// rather than throwing: a dropped connection delivers half a message, and
  /// that must not take the control screen down.
  Future<Map<String, String>> roombaStateFields({required String payload});

  /// MQTT CONNECT, with the BLID as both client id and username.
  Future<List<int>> roombaConnectPacket({
    required String blid,
    required String password,
  });

  /// A spec's WebSocket control surface — where the socket is, how a client
  /// is authorised on it, and which frame shapes it speaks — or null when the
  /// spec declares none.
  Future<WebSocketSurfaceDto?> websocketSurface(String specYaml);

  /// Render one of a spec's `transport: websocket` commands into the frame to
  /// send and the channel to send it on. [requestId] is the client's
  /// correlation integer: a frame rendered with a fixed one would match every
  /// reply to the same request.
  Future<WebSocketFrameDto> renderNetworkWebsocketCommand({
    required String specYaml,
    required String commandName,
    required Map<String, String> values,
    required int requestId,
  });

  /// MQTT CONNECT for a spec-declared broker. Username and password are each
  /// sent only when given: a broker expecting neither refuses a CONNECT
  /// carrying two empty strings, and one expecting a token takes a username
  /// with no password.
  Future<List<int>> mqttConnectPacket({
    required String clientId,
    String? username,
    String? password,
  });

  /// Render one of a spec's `transport: mqtt` commands into the topic to
  /// publish on and the payload to publish. A placeholder with no value, or
  /// one the command never declared, is an error rather than a blank: a
  /// publish to a half-rendered topic succeeds at the socket and does nothing
  /// at the device.
  Future<MqttRequestDto> renderNetworkMqttCommand({
    required String specYaml,
    required String commandName,
    required Map<String, String> values,
  });

  /// Fill an MQTT state topic's `{name}` placeholders from what the app
  /// holds — stored credentials and discovery facts, keyed by exactly the
  /// names the topic uses. Single-pass: a value is data, never re-scanned as
  /// template. What nothing fills survives verbatim, which is the caller's
  /// signal that the topic is not subscribable yet.
  Future<String> fillMqttStateTopic({
    required String topic,
    required Map<String, String> values,
  });

  /// MQTT SUBSCRIBE at QoS 0.
  Future<List<int>> mqttSubscribePacket({
    required String topic,
    required int packetId,
  });

  /// MQTT PUBLISH at QoS 0 — no device broker in the catalogue acknowledges
  /// commands, and a higher QoS needs bookkeeping the codec does not hold.
  Future<List<int>> mqttPublishPacket({
    required String topic,
    required List<int> payload,
  });

  /// MQTT PINGREQ, to hold the session open inside the keepalive window.
  Future<List<int>> mqttPingreqPacket();

  /// MQTT DISCONNECT. Always sent on the way out: a device that serves one
  /// local client at a time (the Roomba does) leaves the owner locked out of
  /// their own app until it notices a client that merely dropped the socket.
  Future<List<int>> mqttDisconnectPacket();

  /// Parse whole MQTT packets out of whatever has arrived so far, and say how
  /// many bytes they consumed. The remainder is a partial packet and must be
  /// kept — a TLS stream splits and coalesces wherever it likes.
  Future<MqttParsedDto> mqttParseIncoming({required List<int> buffer});

  /// Decode one entity's state from the name→value pairs a state call
  /// returned. Null when the reply did not carry the entity's value — which
  /// renders as unknown, never as a fabricated zero.
  Future<NetworkReadingDto?> readNetworkEntity({
    required String specYaml,
    required String entityName,
    required Map<String, String> returned,
  });

  /// Decode every role an entity's `state_mapping` names besides its one
  /// `value` — a light's `is_on`, `brightness` and `color_temperature` —
  /// from the same name→value pairs [readNetworkEntity] reads. A light
  /// declares no `value`, so that read is null for it. Empty when the reply
  /// carried none of the roles, rendered as unknown.
  Future<List<NetworkRoleReadingDto>> readNetworkEntityRoles({
    required String specYaml,
    required String entityName,
    required Map<String, String> returned,
  });

  /// Encode the BLE writes that PERSIST a picture on the device so it plays
  /// standalone after disconnect, dispatched on the spec's `stored_upload`
  /// feature.
  ///
  /// [rgb] is the canvas, row-major `width * height * 3`, already reduced to at
  /// most 16 distinct colours (the editor quantises before calling). [name] is
  /// the stored label, [cid] the id it is stored under, [timeSecs] the
  /// run/scroll duration, [scroll] one of `none`/`left`/`right`/`up`/`down`,
  /// and [speed] the scroll-speed byte. The returned plan carries the ordered
  /// uploader writes and, when the spec declares one, a play-by-id command.
  Future<StoredUploadPlanDto> encodeStoredImage({
    required String specYaml,
    // Usable bytes per BLE write on the live link (MTU - 3): DATA packets
    // are sized to fit it. Null sizes them from the spec alone.
    int? maxWrite,
    required int width,
    required int height,
    required List<int> rgb,
    required String name,
    required int cid,
    required int timeSecs,
    required String scroll,
    required int speed,

    /// Per-connection rolling counter driving the play write's fragment serial
    /// and DNX `sn`, so repeated plays are distinct on the wire (see
    /// [commandSequenceProvider]). One-shot callers may pass 0.
    required int sequence,
  });

  /// Encode the BLE writes that persist a scrolling-text marquee on the device.
  ///
  /// [bits] is the rendered text bitmap — one byte per pixel (`0` off, non-zero
  /// lit), row-major, `textWidth * textHeight` bytes. The width is usually wider
  /// than the panel so the text scrolls.
  Future<StoredUploadPlanDto> encodeStoredText({
    required String specYaml,
    // Usable bytes per BLE write on the live link (MTU - 3): DATA packets
    // are sized to fit it. Null sizes them from the spec alone.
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
  });

  /// Encode the BLE writes that persist a multi-frame animation as one `.eff`
  /// container.
  ///
  /// **DORMANT — do not wire an "animate" button to this.** On the JY25CUT
  /// curtain, the only Daniao hardware anyone here has tested, a `.eff`
  /// container COMMITS and then never registers as a playable effect: the
  /// upload succeeds, the effect list comes back without it, and nothing
  /// plays. That is hardware-confirmed, and it is invisible from this side —
  /// every call here returns a valid-looking plan.
  ///
  /// The curtain's real animation path is the cycling-stills loop the LED
  /// editor already implements: [encodeStoredImage] once per frame, then
  /// [encodeSetPlaylist] and `play_next`. If you are here because animations
  /// do not persist, that loop is what to fix — not this.
  ///
  /// Kept because the vendor's matrix panels are a different renderer and may
  /// well play a `.eff`; nobody has captured one. Reaching for it means doing
  /// that capture first.
  ///
  /// [frames] are the screens in play order, each row-major RGB888
  /// `width * height * 3` bytes, ≤16 colours each. [frameMs] is the editor's
  /// preview interval; the container stores the matching frame rate so the
  /// device plays at the speed the user tuned on screen (0 falls back to the
  /// vendor's 20 fps).
  Future<StoredUploadPlanDto> encodeStoredAnimation({
    required String specYaml,
    // Usable bytes per BLE write on the live link (MTU - 3): DATA packets
    // are sized to fit it. Null sizes them from the spec alone.
    int? maxWrite,
    required int width,
    required int height,
    required List<List<int>> frames,
    required String name,
    required int cid,
    required int frameMs,
    required int sequence,
  });

  /// Decode one notification from the stored-upload response characteristic
  /// (the plan's `responseCharacteristicUuid`) into an upload event, or null
  /// when the notification is some other push sharing the channel.
  Future<StoredUploadEventDto?> decodeStoredUploadEvent({
    required String specYaml,
    required List<int> bytes,
  });

  /// The same over a WINDOW of recent notifications: fragments are
  /// reassembled by serial before anything is read, so a packet a 23-byte
  /// MTU splits in two is decoded once both halves are in. Events come back
  /// in packet order; [StoredUploadEventReader] is the caller that keeps the
  /// window.
  Future<List<StoredUploadEventDto>> decodeStoredUploadEvents({
    required String specYaml,
    required List<List<int>> notifications,
  });

  /// The play-by-cid write that RE-triggers an already stored design — the
  /// replay list's whole wire footprint.
  Future<StoredPlayDto> encodeStoredPlay({
    required String specYaml,
    required int cid,
    required int sequence,
  });

  // ── LIFX (binary UDP) ─────────────────────────────────────────────────────
  // LIFX speaks a binary LAN protocol over UDP, so — unlike SOAP/HTTP — these
  // return the datagram *bytes* the UDP client sends, and take reply bytes back
  // to decode. The byte-in/byte-out shape of the BLE codec, one transport over.

  /// The UDP port every LIFX device listens on (56700). Sourced from Rust so
  /// the client never hardcodes a second copy that could drift.
  Future<int> lifxPort();

  /// Render one LIFX control action into the datagram bytes to send.
  ///
  /// [action] is a LIFX entity action's `commandName` (`turn_on`, `set_color`,
  /// `set_zone_color`, …); [params] carries the UI-owned values
  /// (`red`/`green`/`blue`/`brightness` on 0–255, `kelvin` 1500–9000, `zone` a
  /// zone index). [targetMac] is `d0:73:d5:…` or empty for a device not yet
  /// identified; [sequence] is the caller's counter, echoed in any reply.
  Future<Uint8List> renderLifxCommand({
    required String action,
    required Map<String, double> params,
    required String targetMac,
    required int sequence,
  });

  /// The tagged-broadcast `GetService` probe every LIFX device answers with a
  /// `StateService`.
  Future<Uint8List> buildLifxDiscoveryProbe({required int sequence});

  /// The `LightGet` datagram that asks a device for its colour and power.
  Future<Uint8List> buildLifxStateRequest({
    required String targetMac,
    required int sequence,
  });

  /// The `GetColorZones` datagram asking for the colours of zones [start]–[end].
  Future<Uint8List> buildLifxZonesRequest({
    required String targetMac,
    required int start,
    required int end,
    required int sequence,
  });

  /// Decode a `StateService` discovery reply (MAC, service, port).
  Future<LifxServiceDto> parseLifxStateService({required List<int> bytes});

  /// Decode a light `State` reply into a UI-facing reading (RGB, brightness,
  /// power, label).
  Future<LifxStateDto> decodeLifxState({required List<int> bytes});

  /// Decode a `StateMultiZone`/`StateZone` reply into per-zone colours.
  Future<LifxZonesDto> decodeLifxZones({required List<int> bytes});

  // ── LIFX SoftAP provisioning ──────────────────────────────────────────────
  // The legacy access-point family that onboards an unprovisioned strip onto
  // WiFi over its own setup AP. Unauthenticated, plaintext passphrase — send it
  // once, never persist it.

  /// The default security byte (WPA2-AES) to try for a manually-typed SSID that
  /// never appeared in a scan.
  Future<int> lifxDefaultSecurity();

  /// The `GetAccessPoints` datagram asking an unprovisioned device to scan.
  Future<Uint8List> buildLifxGetAccessPoints({required int sequence});

  /// The `SetAccessPoint` datagram handing the device its home-network
  /// credentials. [password] is sent in plaintext — do not persist it.
  Future<Uint8List> renderLifxSetAccessPoint({
    required String ssid,
    required String password,
    required int security,
    required int sequence,
  });

  /// Decode a `StateAccessPoint` scan-result reply.
  Future<LifxAccessPointDto> decodeLifxAccessPoint({required List<int> bytes});

  // ── Wemo SoftAP setup, and the shared softap-profile catalogue ─────────────
  // The Wemo half of adoption (SOAP): the passphrase encryption and the ApList
  // parse. `softApProfiles`/`matchSoftApSsid` are family-agnostic — they back
  // the "a setup network is nearby" hint that spins the adopt icon.

  /// Every softap setup method the catalogue declares (Wemo, LIFX, …), from the
  /// given spec YAMLs — the families the adopt flow can offer, and the SSID
  /// prefixes the nearby-network hint watches for.
  Future<List<SoftApProfileDto>> softApProfiles(List<String> specYamls);

  /// One spec's renderable `device.setup` instructions — how to pair, why a
  /// connect might fail, how to factory reset, how to rejoin — or null when the
  /// spec carries no such prose. Shown when a connect fails, from the single
  /// YAML the caller resolved for the device.
  Future<SetupInstructionsDto?> setupInstructions(String specYaml);

  /// Every BLE-provisioning setup method the catalogue declares — the
  /// families that take their Wi-Fi credentials over Bluetooth instead of from
  /// a setup network of their own, so the adopt screen lists them from the
  /// specs rather than from a hand-written card.
  Future<List<BleProvisioningProfileDto>> bleProvisioningProfiles(
    List<String> specYamls,
  );

  /// The index of the first profile whose setup-mode advertised name matches
  /// [advertisedName] under that spec's exact/prefix rule, or null. Decides
  /// both "is this peripheral waiting to be set up" and which family it is.
  Future<int?> matchBleProvisioningName({
    required List<BleProvisioningProfileDto> profiles,
    required String advertisedName,
  });

  /// The index of the first profile whose setup-AP prefix matches [ssid]
  /// (case-insensitive, anchored), or null. Drives the spinning hint.
  Future<int?> matchSoftApSsid({
    required List<SoftApProfileDto> profiles,
    required String ssid,
  });

  /// Every `ConnectHomeNetwork` request worth sending to join [ssid], rendered
  /// and ready to POST — the Wemo counterpart of [renderLifxSetAccessPoint].
  /// The passphrase is encrypted (each variant of the spec's sweep) and each
  /// attempt rendered into a SOAP request; the caller POSTs them in turn until
  /// one joins. [metaInfo] is the raw `GetMetaInfo` reply (unused for an open
  /// network). Throws when the passphrase is too short — terminal, worth saying
  /// before any network I/O.
  ///
  /// Each attempt carries the variant that built it, because the device never
  /// says which one it accepted — it just joins or does not — so naming the
  /// one that worked in a log is only possible if the renderer labels them.
  Future<List<WemoConnectAttemptDto>> renderWemoConnectRequests({
    required String specYaml,
    required String metaInfo,
    required String ssid,
    required String auth,
    required String encrypt,
    required String channel,
    required String passphrase,
    // From the device's setup.xml: rtos=1 without iot=1 puts the method-2
    // password layout first. Null (older firmware) keeps the default order.
    int? rtos,
    int? iot,
  });

  /// Interpret a Wemo `GetNetworkStatus` reply's `NetworkStatus` value.
  Future<WemoJoinStatus> wemoNetworkStatus({required String code});

  /// Parse a Wemo `GetApList` reply into pickable networks.
  Future<List<WemoAccessPointDto>> parseWemoApList({required String apList});

  /// Encode the writes that loop stored frames as an animation: the
  /// set-playlist command then loop mode. [cids] are the stored frames in play
  /// order; [slots] are their device slots (0 when unknown). [sequence] seeds
  /// the two writes' rolling serials.
  Future<PlaylistWritesDto> encodeSetPlaylist({
    required String specYaml,
    required List<int> cids,
    required List<int> slots,
    required int sequence,
  });

  /// Decode one M_EFFECT_LIST notification into `{cid, slot}` entries. The
  /// device answers a list request with several notifications; merge them to
  /// map a stored frame's cid to the device slot a playlist must address.
  Future<List<EffectEntryDto>> decodeEffectList({
    required String specYaml,
    required List<int> bytes,
  });

  /// Encode the global play-speed command — how fast the device advances the
  /// playlist. [speed] is the device's slider value (default 100).
  Future<StoredPlayDto> encodePlaySpeed({
    required String specYaml,
    required int speed,
    required int sequence,
  });

  /// Encode the play/loop-mode command (M_SET_AUTORUN_MODE). [mode] is
  /// `0=fixed | 1=repeat | 2=random`. Sending fixed after playing a design
  /// pins the device to it across disconnect (instead of randomly cycling all
  /// stored effects).
  Future<StoredPlayDto> encodeAutorunMode({
    required String specYaml,
    required int mode,
    required int sequence,
  });

  /// Encode M_BOOKMARK_ENABLE — activate bookmark/playlist [listId] so the
  /// device plays ONLY its items. Without it, playback stays over the whole
  /// stored set (`play_next` cycles every effect). Sent as part of the loop
  /// setup: clear → enable → set_playlist → play_next.
  Future<StoredPlayDto> encodeBookmarkEnable({
    required String specYaml,
    required int listId,
    required int sequence,
  });

  /// Encode M_BOOKMARK_CLEAR — empty bookmark/playlist [listId] before a
  /// re-save, so the loop replaces the old list instead of accumulating.
  Future<StoredPlayDto> encodeBookmarkClear({
    required String specYaml,
    required int listId,
    required int sequence,
  });

  /// Encode the delete-one-stored-design command by cid (M_REMOVE_APP).
  Future<StoredPlayDto> encodeRemoveApp({
    required String specYaml,
    required int cid,
    required int sequence,
  });

  /// Encode the clear-all-stored-designs command (M_REMOVE_ALL_APPS).
  Future<StoredPlayDto> encodeRemoveAllApps({
    required String specYaml,
    required int sequence,
  });

  // ── Brother QL raster label printers (raw byte stream, TCP 9100/LPR/SPP) ──

  /// The `ESC i S` bytes that ask a Brother QL printer for its 32-byte status
  /// reply. Written to the same raw stream a job goes to.
  Future<Uint8List> brotherQlStatusRequest();

  /// Decode a Brother QL 32-byte status reply into loaded-media and error
  /// information (throws on a wrong-length or wrong-header buffer).
  Future<BrotherQlStatusDto> decodeBrotherQlStatus({required List<int> reply});

  /// Render a self-contained test label sized to the loaded media, encoded as a
  /// complete raster job ready to write to the printer.
  Future<Uint8List> renderBrotherQlTestLabel({
    required String specYaml,
    required BrotherQlJobParamsDto params,
  });

  /// The device's `camera:` feed(s) and optional keepalive, or null when the
  /// spec declares no camera.
  Future<CameraDto?> cameraForDevice({required String specYaml});

  /// The spec's raster-print surface — transport, head geometry, rolls — or
  /// null when the spec is not a raster printer. A family spec answers for
  /// [variant] when given, and with its first head otherwise.
  Future<RasterPrintDto?> rasterPrintForSpec({
    required String specYaml,
    String? variant,
  });

  /// Encode one RGB888 label for a BLE printer. [density] and [paperType] are
  /// values from its [RasterPrintDto]; left out, the printer's own defaults.
  Future<ImageWritePlanDto> encodePrintJob({
    required String specYaml,
    required int width,
    required int height,
    required List<int> rgb,
    required int maxPayloadPerWrite,
    int? density,
    int? paperType,
  });

  /// Reduce a composed RGBA canvas (straight alpha) to the black-and-white
  /// RGB888 a raster printer takes — what the preview shows is what prints.
  Future<Uint8List> prepareMonoRaster({
    required Uint8List rgba,
    required int width,
    required int height,
    required PrintDither dither,
    required int threshold,
  });

  /// The canvas to compose a Brother QL label on for the given media.
  Future<LabelCanvasDto> brotherQlLabelCanvas({
    required String specYaml,
    required BrotherQlJobParamsDto params,
  });

  /// The spec's read-only surface, or null when its handler is not read-only.
  Future<ReadOnlySurfaceDto?> readOnlySurface({required String specYaml});

  /// Whether the spec reads its status over IPP Get-Printer-Attributes.
  Future<bool> ippStatusSupported({required String specYaml});

  /// The body of an IPP Get-Printer-Attributes POST for [printerUri].
  Future<Uint8List> ippStatusRequest({
    required String printerUri,
    required int requestId,
  });

  /// Decode a Get-Printer-Attributes reply body (throws when malformed).
  Future<IppPrinterStatusDto> decodeIppStatus({required List<int> reply});

  /// Encode a composed black-and-white RGB888 label as a whole Brother QL
  /// raster job, placed on the head for the given media. [copies] are pages
  /// of that one job, so a run of labels is one connection to the printer.
  Future<Uint8List> renderBrotherQlJob({
    required String specYaml,
    required BrotherQlJobParamsDto params,
    required Uint8List rgb,
    required int width,
    required int height,
    int copies = 1,
  });

  /// Which of a raster-printer family's variants a device is, from the name
  /// it answers to; null when none fits (use the spec's first surface).
  Future<String?> rasterPrintVariantForName({
    required String specYaml,
    required String deviceName,
  });

  /// The bytes that make a P-touch Cube answer with its 32-byte status.
  Future<Uint8List> brotherPtStatusRequest({
    required String specYaml,
    String? variant,
  });

  /// Decode one 32-byte P-touch status frame (throws when malformed).
  Future<BrotherPtStatusDto> decodeBrotherPtStatus({required List<int> reply});

  /// Why a BLE printer will not print, in words ("out of paper"), read from
  /// the status [reply] its job ended on; null when the spec's handler has
  /// nothing to say about it.
  Future<String?> describePrintRefusal({
    required String specYaml,
    required List<int> reply,
  });

  /// The canvas to compose a P-touch label on for [tapeWidthMm] tape.
  Future<LabelCanvasDto> brotherPtLabelCanvas({
    required String specYaml,
    String? variant,
    required int tapeWidthMm,
  });

  /// Encode a composed black-and-white RGB888 label as a whole P-touch job.
  Future<Uint8List> renderBrotherPtJob({
    required String specYaml,
    String? variant,
    required int tapeWidthMm,
    required Uint8List rgb,
    required int width,
    required int height,
  });
}

/// Play/loop-mode values for [SpecCodec.encodeAutorunMode].
class AutorunMode {
  static const int fixed = 0;
  static const int repeat = 1;
  static const int random = 2;
}

/// The spec catalogue, parsed and held by the codec.
///
/// Exists because the catalogue is asked about far more often than it is
/// rendered. Matching a connected device, ranking a scan result, joining a
/// saved spec key and selecting by protocol handler all read a handful of
/// identifying fields; only the screen that actually draws a device needs the
/// spec itself. So the parse stays where it happened ([RealSpecCodec] keeps
/// it in Rust) and this is the window onto it: light entries by value, full
/// DTOs one index at a time.
abstract class SpecCatalogue {
  /// Every spec that parsed, in catalogue order. The index of an entry is
  /// what [matchDevice] reports and what [specAt] takes.
  List<CatalogueSpec> get specs;

  /// Every spec that did NOT parse, with the parser's reason. Named rather
  /// than dropped: a catalogue that quietly shrank is how a bundled device
  /// stops matching with nothing in the log.
  List<SpecLoadFailureDto> get failures;

  /// Match every spec against a device we are already connected to.
  ///
  /// Returns one entry per spec that matched, in catalogue order, with the
  /// axes that hit. Ranking them is `rankSpecMatches`' job, not this one's.
  Future<List<SpecMatch>> matchDevice({
    required String deviceName,
    required List<String> serviceUuids,
  });

  /// The full DTO of the spec at [index] — everything a device screen draws.
  ///
  /// Also the point at which a codec that holds parses may hand its parse to
  /// the per-spec call path, so the screen's first `decodeValue` does not
  /// re-send the YAML. [index] must be a [specs] index.
  Future<DeviceSpecDto> specAt(int index);

  /// Every UDP discovery probe the catalogue declares, bytes already decoded.
  ///
  /// The scan service sends these rather than holding a payload constant and a
  /// transport per vendor — adding a device that answers its own broadcast
  /// then takes a spec and nothing else (SPECS_TO_FIX.md S-10).
  Future<List<UdpProbeDto>> udpBroadcastProbes();

  /// Every request the catalogue declares for reading a device's name after
  /// it answers SSDP, whose reply carries none.
  Future<List<SsdpNameQueryDto>> ssdpNameQueries();

  /// Rank the catalogue against one device seen during a BLE scan, best
  /// first; `specIndex` is a [specs] index.
  ///
  /// On the catalogue rather than the codec because the catalogue already
  /// holds the identities: the codec's by-value [SpecCodec.matchScannedDevice]
  /// SSE-encoded ~200 of them on the UI isolate for every newly seen device,
  /// and BLE privacy mode mints a new one every few minutes per device.
  Future<List<ScanMatch>> matchScanned(ScannedDeviceDto device);

  /// [matchScanned]'s Wi-Fi twin.
  Future<List<ScanMatch>> matchNetwork(NetworkDeviceDto device);

  /// Look up the model number of a device that matched the spec at [index].
  ///
  /// A match says how the device answers, and models that answer alike need
  /// not be controlled alike: see [SpecModelDto.specApplies]. Null for a
  /// number that no spec lists.
  Future<SpecModelDto?> findModel(int index, String number);

  /// The soft-AP setup methods of the specs at [indices] ([specs] indices),
  /// in that order — without re-sending and re-parsing their YAML.
  Future<List<SoftApProfileDto>> softApProfiles(List<int> indices);

  /// The BLE-provisioning setup methods of the specs at [indices].
  Future<List<BleProvisioningProfileDto>> bleProvisioningProfiles(
    List<int> indices,
  );

  /// The renderable `device.setup` instructions of the specs at [indices],
  /// in that order, null where a spec carries none — what
  /// [SpecCodec.setupInstructions] answers for one YAML, for many specs at
  /// once without re-sending and re-parsing them.
  Future<List<SetupInstructionsDto?>> setupInstructions(List<int> indices);
}

/// One catalogue member as the non-rendering paths see it: the YAML it was
/// loaded from, the identity projection the scan matchers take, and the two
/// fields the adopt/network paths select on.
@immutable
class CatalogueSpec {
  /// Position in [SpecCatalogue.specs] — the index [SpecCatalogue.specAt]
  /// takes and [SpecMatch] reports.
  final int index;

  /// The key the catalogue was loaded under: a bundled asset path, or
  /// `pack:<slug>/<file>` for an installed pack (`SpecPackService.specKey`).
  final String key;

  /// The spec's text. Still here because most entry points still take it;
  /// the ones that are asked repeatedly take a held parse instead.
  final String yaml;

  /// The identifying projection — what both scan matchers rank against.
  final SpecIdentityDto identity;

  /// `device.protocol_handler`, which the adopt and Rabbit Air paths select
  /// specs by.
  final String? protocolHandler;

  /// UUIDs of the GATT services this spec declares, as declared. The
  /// post-connect ranking drops a name-only match no declared service
  /// corroborates, and asks it here rather than pulling the whole spec.
  final List<String> gattServiceUuids;

  /// Every characteristic those services declare. See
  /// `withCharacteristicEvidence`.
  final List<GattCharacteristicDto> gattCharacteristics;

  /// Its Bluetooth Classic side, for a spec that has one.
  final ClassicEntryDto? classic;

  const CatalogueSpec({
    required this.index,
    required this.key,
    required this.yaml,
    required this.identity,
    required this.protocolHandler,
    required this.gattServiceUuids,
    this.gattCharacteristics = const [],
    this.classic,
  });

  /// From the projection Rust hands back, joined to the text Dart already
  /// holds.
  CatalogueSpec.fromDto(CatalogueEntryDto dto, String yaml)
    : this(
        index: dto.index,
        key: dto.key,
        yaml: yaml,
        identity: dto.identity,
        protocolHandler: dto.protocolHandler,
        gattServiceUuids: dto.gattServiceUuids,
        gattCharacteristics: dto.gattCharacteristics,
        classic: dto.classic,
      );

  String get deviceName => identity.deviceName;
  String get manufacturer => identity.manufacturer;
}

/// One catalogue entry's match against a connected device: which spec, and
/// on which evidence.
///
/// Carries the entry rather than a [DeviceSpecDto]: the whole point of the
/// index is that a match no longer ships 203 specs in and the winners back
/// out. `rankSpecMatches` reads only what is here.
@immutable
class SpecMatch {
  final CatalogueSpec entry;

  /// The device's advertised name starts with one of the spec's declared
  /// prefixes (or matches one of its exact names).
  final bool matchedByNamePrefix;

  /// How strong the evidence is, on the scan badge's own scale.
  final MatchConfidence confidence;

  /// The spec's declared service UUIDs the device actually carries.
  final List<String> matchedServiceUuids;

  /// The scan list names this spec, on what the device advertised. Nothing
  /// the codec's own match can say: see `withScanEvidence`.
  final bool advertised;

  /// How far the device's service data bears this spec out. Only ever breaks
  /// a tie.
  final ServiceDataEvidence serviceDataEvidence;

  /// False when the device's characteristics speak for another spec over this
  /// one: see `withCharacteristicEvidence`.
  final bool characteristicsFit;

  const SpecMatch({
    required this.entry,
    required this.matchedByNamePrefix,
    required this.confidence,
    required this.matchedServiceUuids,
    this.advertised = false,
    this.serviceDataEvidence = ServiceDataEvidence.none,
    this.characteristicsFit = true,
  });

  SpecMatch withServiceData(ServiceDataEvidence evidence) => SpecMatch(
    entry: entry,
    matchedByNamePrefix: matchedByNamePrefix,
    confidence: confidence,
    matchedServiceUuids: matchedServiceUuids,
    advertised: advertised,
    serviceDataEvidence: evidence,
    characteristicsFit: characteristicsFit,
  );

  /// This, resting on [serviceUuids] alone of the services it matched.
  SpecMatch restingOn(
    List<String> serviceUuids, {
    required MatchConfidence confidence,
    required bool characteristicsFit,
  }) => SpecMatch(
    entry: entry,
    matchedByNamePrefix: matchedByNamePrefix,
    confidence: confidence,
    matchedServiceUuids: serviceUuids,
    advertised: advertised,
    serviceDataEvidence: serviceDataEvidence,
    characteristicsFit: characteristicsFit,
  );
}

/// A [SpecCatalogue] built out of a codec's per-spec calls: one
/// [SpecCodec.loadDeviceSpec] per spec, and [SpecCodec.matchDeviceToSpec]
/// over the resulting DTOs.
///
/// This is what the catalogue was before Rust held it, kept as the path for
/// any codec without native handles — the fakes the widget suite runs on. It
/// composes the codec's own public calls rather than re-implementing
/// anything, and `test/services/spec_catalogue_golden_test.dart` pins it
/// against the real one over the whole vendored catalogue.
/// The native core is not loaded: the whole catalogue answers "no spec", and
/// says why once per spec.
///
/// What main() chose for a core that fails to load is to carry on without
/// it — every scan and connect still works, no device matches a spec, the
/// raw controls are what the user gets. An AsyncError from the catalogue
/// provider took that away from every screen that watches it (the adopt
/// screen showed "Could not read the device catalogue", BLE group members
/// "Could not reach this device"). This is the same choice, at the
/// catalogue: empty, with the reason attached to every key so the provider's
/// one "native codec unavailable" line still has its count.
class EmptySpecCatalogue implements SpecCatalogue {
  @override
  final List<CatalogueSpec> specs = const [];

  @override
  final List<SpecLoadFailureDto> failures;

  EmptySpecCatalogue(this.failures);

  @override
  Future<List<SpecMatch>> matchDevice({
    required String deviceName,
    required List<String> serviceUuids,
  }) async => const [];

  @override
  Future<DeviceSpecDto> specAt(int index) async =>
      throw RangeError.index(index, specs, 'index', 'the catalogue is empty');

  @override
  Future<List<UdpProbeDto>> udpBroadcastProbes() async => const [];

  @override
  Future<List<SsdpNameQueryDto>> ssdpNameQueries() async => const [];

  @override
  Future<List<ScanMatch>> matchScanned(ScannedDeviceDto device) async =>
      const [];

  @override
  Future<List<ScanMatch>> matchNetwork(NetworkDeviceDto device) async =>
      const [];

  @override
  Future<SpecModelDto?> findModel(int index, String number) async => null;

  @override
  Future<List<SoftApProfileDto>> softApProfiles(List<int> indices) async =>
      const [];

  @override
  Future<List<BleProvisioningProfileDto>> bleProvisioningProfiles(
    List<int> indices,
  ) async => const [];

  @override
  Future<List<SetupInstructionsDto?>> setupInstructions(
    List<int> indices,
  ) async => const [];
}

/// Whether [error] is flutter_rust_bridge saying the native core was never
/// initialised — the one failure that is not about any spec.
bool isBridgeUninitialised(Object error) =>
    error.toString().contains('has not been initialized');

class FallbackSpecCatalogue implements SpecCatalogue {
  final SpecCodec _codec;

  @override
  final List<CatalogueSpec> specs;

  @override
  final List<SpecLoadFailureDto> failures;

  /// The DTOs behind [specs], by index — this catalogue parses eagerly
  /// because that is all its codec can do.
  final List<DeviceSpecDto> _dtos;

  FallbackSpecCatalogue._(this._codec, this.specs, this._dtos, this.failures);

  /// Parse every spec in [yamls] through [codec], skipping the ones that
  /// fail. Chunked for the same reason the real catalogue is: a 203-spec
  /// parse that never yields is a frame the UI dropped.
  static Future<FallbackSpecCatalogue> load(
    SpecCodec codec,
    Map<String, String> yamls, {
    void Function(int loaded, int total)? onProgress,
    int chunkSize = catalogueChunkSize,
  }) async {
    final entries = yamls.entries.toList();
    final specs = <CatalogueSpec>[];
    final dtos = <DeviceSpecDto>[];
    final failures = <SpecLoadFailureDto>[];
    for (var start = 0; start < entries.length; start += chunkSize) {
      final chunk = entries.skip(start).take(chunkSize).toList();
      final parsed = await Future.wait(
        chunk.map((e) async {
          try {
            return await codec.loadDeviceSpec(e.value);
          } catch (error) {
            failures.add(
              SpecLoadFailureDto(key: e.key, message: error.toString()),
            );
            return null;
          }
        }),
      );
      for (var i = 0; i < chunk.length; i++) {
        final dto = parsed[i];
        if (dto == null) continue;
        specs.add(
          CatalogueSpec(
            index: specs.length,
            key: chunk[i].key,
            yaml: chunk[i].value,
            identity: specIdentityOf(dto),
            protocolHandler: dto.protocolHandler,
            gattServiceUuids: [for (final s in dto.services) s.uuid],
            gattCharacteristics: gattCharacteristicsOf(dto),
          ),
        );
        dtos.add(dto);
      }
      onProgress?.call(specs.length + failures.length, entries.length);
    }
    return FallbackSpecCatalogue._(codec, specs, dtos, failures);
  }

  /// A catalogue over specs that are ALREADY parsed.
  ///
  /// For a caller holding the DTOs and their text — the group screen's
  /// invalidation path, and the suites that stand a catalogue up without a
  /// codec that can parse. [keys] defaults to the spec's own identity key, so
  /// entries stay distinguishable without inventing asset paths.
  factory FallbackSpecCatalogue.fromParsed(
    SpecCodec codec,
    List<({DeviceSpecDto spec, String yaml})> parsed, {
    List<String>? keys,
  }) {
    final specs = <CatalogueSpec>[];
    for (var i = 0; i < parsed.length; i++) {
      final dto = parsed[i].spec;
      specs.add(
        CatalogueSpec(
          index: i,
          key: keys?[i] ?? '${dto.deviceName}|${dto.manufacturer}',
          yaml: parsed[i].yaml,
          identity: specIdentityOf(dto),
          protocolHandler: dto.protocolHandler,
          gattServiceUuids: [for (final s in dto.services) s.uuid],
          gattCharacteristics: gattCharacteristicsOf(dto),
        ),
      );
    }
    return FallbackSpecCatalogue._(codec, specs, [
      for (final entry in parsed) entry.spec,
    ], const []);
  }

  /// No probes from the fallback catalogue.
  ///
  /// The probe blocks are read by the Rust spec model, which is exactly what
  /// this catalogue exists to do without. A build that has fallen back to it
  /// has bigger problems than a Milight bridge it cannot find, and answering
  /// "none" costs only the probes the dedicated transports send anyway.
  @override
  Future<List<UdpProbeDto>> udpBroadcastProbes() async => const [];

  @override
  Future<List<SsdpNameQueryDto>> ssdpNameQueries() async => const [];

  // The by-value codec doors, over this catalogue's own entries: this
  // catalogue has no Rust-side parse to match against.
  List<SpecIdentityDto> get _identities => [
    for (final entry in specs) entry.identity,
  ];

  @override
  Future<List<ScanMatch>> matchScanned(ScannedDeviceDto device) =>
      _codec.matchScannedDevice(identities: _identities, device: device);

  @override
  Future<List<ScanMatch>> matchNetwork(NetworkDeviceDto device) =>
      _codec.matchNetworkDevice(identities: _identities, device: device);

  /// No models from the fallback catalogue, for [udpBroadcastProbes]' reason.
  @override
  Future<SpecModelDto?> findModel(int index, String number) async => null;

  @override
  Future<List<SoftApProfileDto>> softApProfiles(List<int> indices) =>
      _codec.softApProfiles([for (final i in indices) specs[i].yaml]);

  @override
  Future<List<BleProvisioningProfileDto>> bleProvisioningProfiles(
    List<int> indices,
  ) => _codec.bleProvisioningProfiles([for (final i in indices) specs[i].yaml]);

  @override
  Future<List<SetupInstructionsDto?>> setupInstructions(List<int> indices) =>
      Future.wait([
        for (final i in indices) _codec.setupInstructions(specs[i].yaml),
      ]);

  @override
  Future<List<SpecMatch>> matchDevice({
    required String deviceName,
    required List<String> serviceUuids,
  }) async {
    final matches = await _codec.matchDeviceToSpec(
      specs: _dtos,
      deviceName: deviceName,
      advertisedServiceUuids: serviceUuids,
    );
    // The matcher hands back the specs it was given, so an identity join
    // recovers each one's index. A plain `==` is not an option: the generated
    // `DeviceSpecDto ==` compares List fields by reference, which an FFI
    // round trip does not preserve.
    final byIdentity = <String, int>{};
    for (var i = 0; i < _dtos.length; i++) {
      byIdentity.putIfAbsent(_identityKey(_dtos[i]), () => i);
    }
    return [
      for (final match in matches)
        if (byIdentity[_identityKey(match.spec)] case final index?)
          SpecMatch(
            entry: specs[index],
            matchedByNamePrefix: match.matchedByNamePrefix,
            confidence: match.confidence,
            matchedServiceUuids: match.matchedServiceUuids,
          ),
    ];
  }

  static String _identityKey(DeviceSpecDto spec) => [
    spec.deviceName,
    spec.manufacturer,
    spec.localNamePrefixes.join(','),
    spec.serviceUuids.join(','),
  ].join('|');

  @override
  Future<DeviceSpecDto> specAt(int index) async => _dtos[index];
}

/// How many specs a catalogue load parses per event-loop turn.
///
/// The load is chunked rather than issued as one 200-wide `Future.wait`
/// because both ends of it run on the calling isolate: the YAML is encoded
/// going out and the entries decoded coming back, and as one burst that was
/// a frame-eating stall landing exactly as the first scan results appear.
///
/// Forty is where the two pressures meet. Smaller chunks cost round trips
/// and leave the Rust side too little to spread across its cores; larger
/// ones grow the per-turn share. At forty the whole 204-spec load holds the
/// isolate for about 2 ms in total on an Apple Silicon host — measured, with
/// the by-value load it replaced, by
/// `test/services/spec_codec_ffi_budget_test.dart`.
const catalogueChunkSize = 40;

/// Manufacturer-specific advertisement data by company id, in the shape the
/// matcher takes.
List<ManufacturerRecordDto> manufacturerRecordsOf(Map<int, List<int>> data) => [
  for (final record in data.entries)
    ManufacturerRecordDto(
      companyId: record.key,
      data: Uint8List.fromList(record.value),
    ),
];

/// The characteristics [spec] declares, as the native catalogue lists them.
List<GattCharacteristicDto> gattCharacteristicsOf(DeviceSpecDto spec) => [
  for (final service in spec.services)
    for (final c in service.characteristics)
      GattCharacteristicDto(
        serviceUuid: service.uuid,
        uuid: c.uuid,
        canRead: c.canRead,
        canWrite: c.canWrite,
        canNotify: c.canNotify,
      ),
];

/// [manufacturerRecordsOf] for service data.
List<ServiceDataRecordDto> serviceDataRecordsOf(Map<String, List<int>> data) =>
    [
      for (final record in data.entries)
        ServiceDataRecordDto(
          uuid: record.key,
          data: Uint8List.fromList(record.value),
        ),
    ];

/// The identifying projection of a parsed spec — the fields both scan
/// matchers rank against.
///
/// Mirrors Rust's `SpecIdentityDto::from(&DeviceSpecDto)`, for the codecs
/// that build a catalogue out of DTOs (see [FallbackSpecCatalogue]). The
/// golden test compares the two projections over the whole vendored
/// catalogue, so a field added on one side and forgotten on the other fails
/// there rather than in a scan that quietly stops matching.
SpecIdentityDto specIdentityOf(DeviceSpecDto spec) => SpecIdentityDto(
  deviceName: spec.deviceName,
  manufacturer: spec.manufacturer,
  category: spec.category,
  pictogram: spec.pictogram,
  adminUrl: spec.adminUrl,
  integration: spec.integration,
  securityAdvisory: spec.securityAdvisory,
  bluezRawAtt: spec.bluezRawAtt,
  localNamePrefixes: spec.localNamePrefixes,
  localNames: spec.localNames,
  serviceUuids: spec.serviceUuids,
  requireNameAndService: spec.requireNameAndService,
  localNameAdvisory: spec.localNameAdvisory,
  serviceData: spec.serviceData,
  companyIds: spec.companyIds,
  manufacturerDataPrefixes: spec.manufacturerDataPrefixes,
  manufacturerDataMasks: spec.manufacturerDataMasks,
  macPrefixes: spec.macPrefixes,
  mdnsServiceTypes: spec.mdnsServiceTypes,
  ssdpSearchTargets: spec.ssdpSearchTargets,
  lanProtocols: spec.lanProtocols,
  defaultPort: spec.defaultPort,
  nameMatchers: spec.nameMatchers,
  txtMatchGroups: spec.txtMatchGroups,
  platformFallbackTypes: spec.platformFallbackTypes,
);
