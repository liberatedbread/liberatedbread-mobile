// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/log.dart';
import '../models/network_device.dart';
import '../services/android_tv_control_service.dart';
import '../services/device_credential_store.dart';
import '../services/ecp2_control_service.dart';
import '../services/http_control_service.dart';
import '../services/kasa_control_service.dart';
import '../services/lan_session.dart';
import '../services/lifx_control_service.dart';
import '../services/limitlessled_control_service.dart';
import '../services/plain_lan_control_service.dart';
import '../services/popled_udp_control_service.dart';
import '../services/rabbit_air_ble_client.dart';
import '../services/network_command_sender.dart';
import '../services/philips_air_control_service.dart';
import '../services/rabbit_air_control_service.dart';
import '../services/rabbit_air_key_store.dart';
import '../services/rabbit_air_provision_service.dart';
import '../services/soap_control_service.dart';
import '../services/spec_codec.dart';
import '../services/tls_trust.dart';
import '../services/tradfri_control_service.dart';
import '../services/tuya_control_service.dart';
import '../services/yeelight_control_service.dart';
import 'ble_provider.dart';
import 'device_spec_match_provider.dart';
import 'network_scan_provider.dart';
import 'settings_store_provider.dart';
import 'spec_codec_provider.dart';

/// The SOAP transport, as a provider so tests can substitute an http client
/// that answers from canned XML instead of a network.
final soapControlClientProvider = Provider<SoapControlClient>(
  (ref) => SoapControlClient(),
);

/// The plain-HTTP transport — same substitution rule, for tests that answer
/// a keypress with a canned 200 instead of a Roku.
///
/// Given the shared TLS trust so a spec that declares
/// `identification.tls.verification` gets the policy it asked for. Without it
/// the client falls back to trusting any certificate from a host a caller
/// named, which is what every device with no declared policy has always had.
final httpControlClientProvider = Provider<HttpControlClient>(
  (ref) => HttpControlClient(trust: ref.watch(tlsTrustProvider)),
);

/// The certificate pins, and the policy that reads them. One instance, because
/// a pin is about a device rather than about a request, and three transports
/// have to agree about it.
final tlsTrustProvider = Provider<TlsTrust>(
  (ref) => TlsTrust(CertificatePinStore(ref.watch(settingsStoreProvider))),
);

/// The ECP2 signed-session transport — the Roku-only fallback for when plain
/// ECP is refused (the "Limited" control-by-mobile-apps gate). Same
/// substitution rule: tests drive it from a scripted socket, not a network.
final ecp2ControlServiceProvider = Provider<Ecp2ControlService>(
  (ref) => Ecp2ControlService(),
);

/// The LIFX binary-UDP transport — same substitution rule, for tests that
/// answer (or drop) a datagram with a fake socket instead of a real strip.
final lifxControlClientProvider = Provider<LifxControlClient>(
  (ref) => LifxControlClient(),
);

/// The Kasa TCP-JSON transport. Depends on the codec because the XOR cipher
/// and length framing live in Rust; tests substitute a client with a fake
/// socket exchange (and a fake codec) instead of a real plug.
final kasaControlClientProvider = Provider<KasaControlClient>(
  (ref) => KasaControlClient(ref.watch(specCodecProvider)),
);

/// The Yeelight LAN transport. Framing and replies live in Rust, so it depends
/// on the codec the way the Kasa client does.
final yeelightControlClientProvider = Provider<YeelightControlClient>(
  (ref) => YeelightControlClient(ref.watch(specCodecProvider)),
);

/// The handler-less LAN transport: a JSON datagram or a text line, sent as
/// the spec wrote it. Depends on the codec for reading the reply.
final plainLanControlClientProvider = Provider<PlainLanControlClient>(
  (ref) => PlainLanControlClient(ref.watch(specCodecProvider)),
);

/// The Philips encrypted-CoAP purifier transport. Its codec is called
/// directly, as the read-only clients' are.
final philipsAirControlClientProvider = Provider<PhilipsAirControlClient>(
  (ref) => PhilipsAirControlClient(),
);

/// How to open each encrypted LAN session, by its handler's name. A test
/// answers for a device by putting its own opener here.
final lanSessionOpenersProvider = Provider<Map<String, LanSessionOpener>>(
  (ref) => const {
    kAndroidTvTransport: AndroidTvRemote.open,
    kTuyaTransport: TuyaControl.open,
  },
);

/// Pairs with an Android TV.
final androidTvPairingClientProvider = Provider<AndroidTvPairingClient>(
  (ref) => const AndroidTvPairingClient(),
);

/// Builds the client for one TRÅDFRI gateway screen, which closes it.
final tradfriGatewayFactoryProvider = Provider<TradfriGateway Function()>(
  (ref) => TradfriClient.new,
);

/// The legacy LimitlessLED transport, which only moves datagrams.
final limitlessledControlClientProvider = Provider<LimitlessledControlClient>(
  (ref) => LimitlessledControlClient(),
);

/// Makes the Wi-Fi popled panel transport, one per sender: each holds the
/// rising frame sequence of one conversation with one panel, so it is not
/// shared the way the stateless clients above are.
final popledUdpClientFactoryProvider = Provider<PopledUdpClient Function()>((
  ref,
) {
  final codec = ref.watch(specCodecProvider);
  return () => PopledUdpClient(codec);
});

/// The Rabbit Air per-device user keys, on the same secure settings store the
/// Hue bridge credentials use — a long-lived LAN secret, never in plain
/// preferences. Tests override [settingsStoreProvider] with an in-memory fake
/// and get an isolated store for free.
final rabbitAirKeyStoreProvider = Provider<RabbitAirKeyStore>(
  (ref) => RabbitAirKeyStore(ref.watch(settingsStoreProvider)),
);

/// The generic per-device credential store — whatever a spec's own
/// `credential:` parameters name, on the same secure settings store the three
/// device-specific stores above use.
final deviceCredentialStoreProvider = Provider<DeviceCredentialStore>(
  (ref) => DeviceCredentialStore(ref.watch(settingsStoreProvider)),
);

/// What one device's spec says a client must hold before it can be driven.
///
/// Read from the spec, not from the store: this is the QUESTION ("what does
/// this device need?"), and [deviceCredentialStoreProvider] holds the answers
/// so far. Keyed by the spec text because that is what determines it.
final deviceCredentialsProvider = FutureProvider.autoDispose
    .family<List<NetworkCredentialDto>, String>((ref, specYaml) async {
      try {
        return await ref
            .watch(specCodecProvider)
            .credentialsForDevice(specYaml);
      } catch (e) {
        // A spec this cannot read must not break the screen that asked; it means
        // "nothing declared", the same as a spec that names no credential.
        Log.net.debug('credential requirements unreadable: $e');
        return const [];
      }
    });

/// The Rabbit Air encrypted-UDP transport. Depends on the codec because the
/// envelope rendering and the AES-128-CBC datagram crypto live in Rust; tests
/// substitute a client with a fake exchange (and a fake codec) instead of a
/// real purifier.
final rabbitAirControlClientProvider = Provider<RabbitAirControlClient>(
  (ref) => RabbitAirControlClient(ref.watch(specCodecProvider)),
);

/// The Rabbit Air entity surface of a BLE-matched spec, or null when the
/// matched spec is not a Rabbit Air purifier. Decided exactly the way
/// NetworkDeviceScreen does — entities riding the `udp` transport — but from
/// the BLE side's spec match, so the device screen can fork to the shared
/// Rabbit Air panel over the BLE transport instead of the raw GATT browser.
final rabbitAirBleControlsProvider = FutureProvider.autoDispose
    .family<List<NetworkEntityDto>?, String>((ref, specYaml) async {
      final codec = ref.watch(specCodecProvider);
      try {
        final entities = (await codec.networkEntitiesForDevice(
          specYaml: specYaml,
          ssdpTargets: const [],
        )).entities;
        final isRabbitAir = entities.any(
          (e) =>
              e.transport == 'udp' ||
              e.actions.any((a) => a.transport == 'udp'),
        );
        return isRabbitAir ? entities : null;
      } catch (e) {
        Log.spec.warning('rabbit air BLE surface failed to resolve', error: e);
        return null;
      }
    });

/// The catalogue's Rabbit Air spec, or null when it carries none.
///
/// Selected by the protocol handler this app implements — the same join the
/// Rust admission gate trusts — not by a discovery string that could move.
/// LAST match, not first: pack specs load after bundled ones, and a pack's
/// corrected copy must win exactly as it does in [specEntriesByKey]. A
/// first-wins pick kept encoding against the stale bundled YAML.
CatalogueSpec? rabbitAirSpecOf(List<CatalogueSpec> specs) =>
    specs.where((p) => p.protocolHandler == 'rabbit_air_lan').lastOrNull;

/// The Rabbit Air spec's YAML and entity surface, resolved from the
/// catalogue by its mDNS service type rather than by a device match: a
/// setup-mode purifier ("RabbitAirSetup") is met before it can be matched,
/// and it IS this spec. Null when the catalogue carries no Rabbit Air spec.
final rabbitAirSpecSurfaceProvider =
    FutureProvider.autoDispose<
      ({String specYaml, List<NetworkEntityDto> entities})?
    >((ref) async {
      // Watched before the await: a watch after one is unsound.
      final codec = ref.watch(specCodecProvider);
      final catalogue = await ref.watch(specCatalogueProvider.future);
      final spec = rabbitAirSpecOf(catalogue.specs);
      if (spec == null) return null;
      try {
        final entities = (await codec.networkEntitiesForDevice(
          specYaml: spec.yaml,
          ssdpTargets: const [],
        )).entities;
        return (specYaml: spec.yaml, entities: entities);
      } catch (e) {
        Log.spec.warning('rabbit air spec surface failed to resolve', error: e);
        return null;
      }
    });

/// The Rabbit Air BLE provisioning service. The link factory builds a client
/// on the app's [BleService]; the default verifier watches the network scan
/// for the Thing ID's mDNS hostname and proves the freshly pushed key with a
/// clock sync and a state read over the LAN protocol. Tests override the
/// whole provider with a service wired to fakes.
final rabbitAirProvisionServiceProvider = Provider<RabbitAirProvisionService>((
  ref,
) {
  final codec = ref.watch(specCodecProvider);
  return RabbitAirProvisionService(
    codec: codec,
    keyStore: ref.watch(rabbitAirKeyStoreProvider),
    linkFactory: () => RabbitAirBleClient(ref.watch(bleServiceProvider), codec),
    verifier: ({required thingId, required userKey}) async {
      final catalogue = await ref.read(specCatalogueProvider.future);
      final spec = rabbitAirSpecOf(catalogue.specs);
      if (spec == null) return false;
      final scanner = ref.read(networkScanServiceProvider);
      final client = ref.read(rabbitAirControlClientProvider);
      // Scan windows until the purifier announces — bounded here, because
      // the service's outer `.timeout` abandons this future without being
      // able to cancel it: an unbounded loop on a purifier that never joins
      // kept scanning (and holding the multicast lock) until process death.
      // Six 10 s windows outlast the service's verifyTimeout.
      for (var window = 0; window < 6; window++) {
        NetworkDevice? found;
        await for (final device in scanner.scan(
          timeout: const Duration(seconds: 10),
        )) {
          final hostname = device.hostname;
          if (hostname != null && hostname.startsWith(thingId)) {
            found = device;
            break;
          }
        }
        if (found == null) continue;
        final port = found.port ?? RabbitAirControlClient.defaultPort;
        await client.syncClock(
          found.host,
          port,
          specYaml: spec.yaml,
          userKey: userKey,
        );
        final request = await codec.renderNetworkRabbitAirStateRequest(
          specYaml: spec.yaml,
          stateCommand: 'get_state',
          requestId: client.nextRequestId(),
          deviceTs: client.deviceTs(found.host),
        );
        await client.send(found.host, port, request, userKey: userKey);
        return true;
      }
      return false;
    },
  );
});

/// Builds one [NetworkCommandSender] per device, wired to the same transport
/// providers the tests already substitute.
///
/// A factory rather than a family because the sender is stateful (it owns
/// the ECP2 session) and its lifecycle belongs to the caller: the device
/// screen closes its sender in dispose, and a group run closes each member's
/// as the member finishes. A family-cached instance would share one signed
/// session between surfaces that outlive each other, and nobody would know
/// who closes it.
// The factory TYPE lives beside the sender's constructor
// (NetworkCommandSenderFactory in network_command_sender.dart) so this
// provider and the group runner share one declaration that cannot drift.

final networkCommandSenderFactoryProvider =
    Provider<NetworkCommandSenderFactory>((ref) {
      return ({
        required NetworkDevice device,
        required String specYaml,
        NetworkCapabilitiesDto? capabilities,
      }) {
        // What a pairing issues at runtime is persisted HERE, in the factory,
        // because the sender is the only thing that knows the credential's
        // spec-given name and the store is the only thing that survives the
        // screen. Without this wiring every value a television issued was
        // discarded on dispose, and each screen open raised the set's Allow
        // prompt again — the parameters existed and were passed only by tests.
        final store = ref.read(deviceCredentialStoreProvider);
        final identity = device.credentialIdentity;
        return NetworkCommandSender(
          host: device.host,
          // The one handle that survives a DHCP lease, for the certificate pin.
          deviceMac: device.advertisedMac,
          discoveredControlPort: device.controlPort,
          devicePort: device.port,
          ssdpTargets: device.ssdpTargets,
          specYaml: specYaml,
          capabilities: capabilities,
          codec: ref.read(specCodecProvider),
          http: ref.read(httpControlClientProvider),
          soap: ref.read(soapControlClientProvider),
          kasa: ref.read(kasaControlClientProvider),
          rabbitAir: ref.read(rabbitAirControlClientProvider),
          ecp2: ref.read(ecp2ControlServiceProvider),
          yeelight: ref.read(yeelightControlClientProvider),
          plainLan: ref.read(plainLanControlClientProvider),
          limitlessled: ref.read(limitlessledControlClientProvider),
          philipsAir: ref.read(philipsAirControlClientProvider),
          popled: ref.read(popledUdpClientFactoryProvider)(),
          deviceTxt: device.txt,
          lanOpeners: ref.read(lanSessionOpenersProvider),
          // Returned, not fire-and-forgotten: the sender awaits the save before
          // re-reading the store (so the token it just filed is findable) and
          // logs a keystore failure instead of letting it become an unhandled
          // zone error that also silently loses the freshly issued token.
          onCredentialIssued: (name, value) =>
              store.save(identity, name, value),
        );
      };
    });

/// Identity of one network device the control layer is asked about.
///
/// Value-equal so the family caches per device: `specKey` names the matched
/// spec the way stored spec choices already do (`deviceName|manufacturer`),
/// and `ssdpTargets` is what the device answered to — the input that narrows
/// a family spec to the model actually found. `knownVariants` narrows the
/// families no discovery answer can: what a saved device's own replies proved
/// it to be ([SavedNetworkDevice.variants]).
@immutable
class NetworkControlRequest {
  final String deviceName;
  final String manufacturer;
  final List<String> ssdpTargets;
  final List<String> knownVariants;

  const NetworkControlRequest({
    required this.deviceName,
    required this.manufacturer,
    required this.ssdpTargets,
    this.knownVariants = const [],
  });

  @override
  bool operator ==(Object other) =>
      other is NetworkControlRequest &&
      other.deviceName == deviceName &&
      other.manufacturer == manufacturer &&
      listEquals(other.ssdpTargets, ssdpTargets) &&
      listEquals(other.knownVariants, knownVariants);

  @override
  int get hashCode => Object.hash(
    deviceName,
    manufacturer,
    Object.hashAll(ssdpTargets),
    Object.hashAll(knownVariants),
  );
}

/// The matched spec's YAML plus the controls it declares for this device, or
/// null when the matched spec declares none (a printer — much of the network
/// catalogue). Null is what keeps the plain details sheet for those.
@immutable
class NetworkControls {
  final String specYaml;
  final List<NetworkEntityDto> entities;

  /// Declared entities present on this model that resolve nothing — a
  /// transport the app cannot send yet, a prose role binding. The screen
  /// counts these in a "not yet supported" note instead of silently
  /// pretending the spec never declared them.
  final List<String> hiddenNames;

  /// The spec's declared control-path capabilities (signed session, control
  /// port, URL scheme). Null only in fixtures that never send.
  final NetworkCapabilitiesDto? capabilities;

  /// The `protocol_handler` when this device is a raster label printer the app
  /// can drive (`brother_ql_raster`) — non-null routes the tap to the label
  /// printer screen instead of the entity control screen. A printer resolves no
  /// entities, so this is what keeps it from falling through to the details
  /// sheet.
  final String? rasterPrintHandler;

  /// The state commands the spec's variant probes read. The screen polls
  /// these with the entities' own state commands until the surface has
  /// settled on the replies: a probe can read a command no entity polls (the
  /// Elgato family's `get_accessory_info`), and a probe with no reply matches
  /// nothing, so polling only the entities' commands dropped every probe-
  /// scoped light from the screen after the first poll.
  final List<NetworkStateProbeDto> stateProbes;

  /// True when the device is an office/home printer whose status the app
  /// reads over IPP (ink, paper, state) — it routes to the printer status
  /// screen. Printing itself stays with the OS print dialog.
  final bool ippStatus;

  /// True when the device is read through the read-only Modbus TCP handler.
  /// It routes to the inverter status screen and never to the entity control
  /// screen, whose generic poll cannot speak Modbus.
  final bool sunSpecStatus;

  /// True when the device is read through the read-only BiSecur handler. Its
  /// spec binds nothing the entity screen can read, so this is what admits it.
  final bool biSecurStatus;

  /// True when the device is an AirPort base station read through the
  /// read-only ACP handler. Its one entity is a restart button the app does
  /// not send, so this is what admits it.
  final bool acpStatus;

  /// True when the device is a JuiceBox heard through the listen-only
  /// JuiceNet handler. Its spec binds no state, because the charger pushes.
  final bool juiceNetStatus;

  /// True when the device is an HT-W01 thermal camera driven through its
  /// settings screen. Its spec binds no entities.
  final bool htW01Settings;

  const NetworkControls({
    required this.specYaml,
    required this.entities,
    this.hiddenNames = const [],
    this.capabilities,
    this.rasterPrintHandler,
    this.stateProbes = const [],
    this.ippStatus = false,
    this.sunSpecStatus = false,
    this.biSecurStatus = false,
    this.acpStatus = false,
    this.juiceNetStatus = false,
    this.htW01Settings = false,
  });

  /// Whether these controls describe a hub — a device fronting children that
  /// must be paired with and enumerated. This is what routes the tap: Roku is
  /// `http` too but has no instanced children and no pairing, so it keeps the
  /// ordinary control screen; only a hub gets the paired one.
  ///
  /// Instanced-but-not-a-hub is a real case, which is why pairing is part of
  /// the test: a Kasa power strip's outlets are instanced children, but they
  /// are driven directly over `tcp-json` with no pairing step, and they
  /// belong on the ordinary screen where the per-outlet switches live.
  ///
  /// "Must be paired with" is asked of the actions' credentials rather than
  /// of the transport. That is the thing the hub screen actually consumes
  /// (`action.credentials`), and it is the only form of the question that
  /// generalises: blacklisting `tcp-json` answers for Kasa alone, so the next
  /// direct-drive child on udp/mqtt/websocket re-opens this bug. It is also
  /// the only signal left for an entity with no actions at all — a per-outlet
  /// energy reading is instanced, but it is not a hub.
  bool get isHub => entities.any(
    (e) => e.isInstanced && e.actions.any((a) => a.credentials.isNotEmpty),
  );
}

/// The `protocol_handler` of the read-only SolarEdge Modbus TCP reader.
const sunSpecHandler = 'modbus_tcp_sunspec';

/// The `protocol_handler` of the read-only Hörmann BiSecur reader.
const biSecurHandler = 'bisecur_mcp';

/// The `protocol_handler` of the read-only AirPort base station reader.
const acpHandler = 'apple_acp';

/// The `protocol_handler` of the listen-only JuiceBox reader.
const juiceNetHandler = 'juicenet_udp';

/// The `protocol_handler` of the HT-W01 thermal camera's settings channel.
const htW01Handler = 'ht_w01_command';

/// Resolve what the catalogue lets us control on one network device.
///
/// autoDispose for the same reason as the guess provider: hosts come and go
/// with DHCP, and dead identities must not accumulate. Failures resolve to
/// null rather than throwing — a broken control path must degrade to the
/// details sheet, not break the scan list that asked.
final networkControlsProvider = FutureProvider.autoDispose
    .family<NetworkControls?, NetworkControlRequest>((ref, request) async {
      // Watched before the await: a watch after one is unsound.
      final codec = ref.watch(specCodecProvider);
      final catalogue = await ref.watch(specCatalogueProvider.future);
      // Through the ONE shadowing rule (pack wins over bundled). A first-wins
      // scan here handed the Wi-Fi controls, and the group runner's network
      // members, the stale bundled YAML while BLE members got the pack's fix.
      final spec = specEntriesByKey(
        catalogue.specs,
      )[specKeyOf(request.deviceName, request.manufacturer)];
      if (spec == null) return null;

      try {
        final surface = await codec.networkEntitiesForDevice(
          specYaml: spec.yaml,
          ssdpTargets: request.ssdpTargets,
          knownVariants: request.knownVariants,
        );
        // A raster label printer (Brother QL) resolves no entities — its surface is
        // a raster byte stream, not commands — so admit it on its raster-print
        // surface rather than letting the empty-entity check drop it to the
        // details sheet. Only a raw-stream printer is admitted here: that is
        // the transport this network path can carry.
        //
        // An IPP printer binds no entities either: its surface is one
        // Get-Printer-Attributes request the status screen makes itself.
        // Both are asked of every device, so together rather than in turn.
        final (rasterPrint, ippStatus) = await (
          codec.rasterPrintForSpec(specYaml: spec.yaml),
          codec.ippStatusSupported(specYaml: spec.yaml),
        ).wait;
        final rasterPrintHandler = rasterPrint?.transport == 'raw_stream'
            ? rasterPrint!.handler
            : null;
        final sunSpecStatus = spec.protocolHandler == sunSpecHandler;
        final biSecurStatus = spec.protocolHandler == biSecurHandler;
        final acpStatus = spec.protocolHandler == acpHandler;
        final juiceNetStatus = spec.protocolHandler == juiceNetHandler;
        final htW01Settings = spec.protocolHandler == htW01Handler;
        if (surface.entities.isEmpty &&
            rasterPrintHandler == null &&
            !ippStatus &&
            !sunSpecStatus &&
            !biSecurStatus &&
            !acpStatus &&
            !juiceNetStatus &&
            !htW01Settings) {
          return null;
        }
        return NetworkControls(
          specYaml: spec.yaml,
          entities: surface.entities,
          hiddenNames: surface.hiddenNames,
          capabilities: await codec.networkCapabilities(specYaml: spec.yaml),
          rasterPrintHandler: rasterPrintHandler,
          stateProbes: surface.stateProbes,
          ippStatus: ippStatus,
          sunSpecStatus: sunSpecStatus,
          biSecurStatus: biSecurStatus,
          acpStatus: acpStatus,
          juiceNetStatus: juiceNetStatus,
          htW01Settings: htW01Settings,
        );
      } catch (e) {
        Log.spec.warning(
          'network controls failed to resolve for "${request.deviceName}"',
          error: e,
        );
        return null;
      }
    });
