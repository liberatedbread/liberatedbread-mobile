// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';

import '../core/action_confirmation.dart';
import '../core/group_actions.dart'
    show
        kLimitlessledTransport,
        kPhilipsAirTransport,
        kPopledTransport,
        kYeelightTransport;
import '../core/log.dart';
import '../models/network_device.dart';
import 'android_tv_control_service.dart';
import 'ecp2_control_service.dart';
import 'http_control_service.dart';
import 'json_fields.dart';
import 'kasa_control_service.dart';
import 'lan_session.dart';
import 'limitlessled_control_service.dart';
import 'plain_lan_control_service.dart';
import 'popled_udp_control_service.dart';
import 'mqtt_session.dart';
import 'philips_air_control_service.dart';
import 'ws_control_service.dart';
import 'rabbit_air_control_service.dart';
import 'soap_control_service.dart';
import 'spec_codec.dart';
import 'tls_trust.dart';
import 'tuya_control_service.dart';
import 'twinkly_session.dart';
import 'yeelight_control_service.dart';

/// Reads the credentials stored for one device, name → value.
///
/// Asked per send rather than captured once — see
/// [NetworkCommandSender.credentials] for why that matters.
typedef CredentialReader = Future<Map<String, String>> Function();

/// Builds one sender for one device — the shape the device screen's factory
/// provider and the group runner must AGREE on. It lives here, next to the
/// constructor it mirrors, because the group runner used to re-declare it
/// inline and the two copies drifted: dropping an optional argument from a
/// function type is silent, and the group's copy lost `capabilities` for a
/// whole release of consequences (see NetworkGroupRunner's field note).
typedef NetworkCommandSenderFactory =
    NetworkCommandSender Function({
      required NetworkDevice device,
      required String specYaml,
      NetworkCapabilitiesDto? capabilities,
    });

/// Sends spec-resolved actions to one network device, over whichever of the
/// six transports each action declares — the send half of what
/// NetworkDeviceScreen used to do inline, extracted so anything headless (a
/// group run, a voice intent) can drive a device without building a widget.
///
/// One instance per device, for the same reason the screen kept this state
/// per screen: the ECP2 signed session is a per-device socket, opened lazily
/// and reused for the device's life. Callers own the lifecycle — [close]
/// releases the session, and leaving one open would hold a socket on a TV
/// that has moved on. The session is exposed rather than private because it
/// is the device's, not the send path's: the control screen reads the
/// `textedit` focus signal off the same session (see [openSignedSession]).
///
/// Deliberately stateless about *readings*: state polling, decode and
/// re-render stay with the caller, because what "the current state" means
/// differs per surface (the screen re-decodes every entity; a group run
/// reads one power field). What lives here is exactly the exchange: render
/// the command, pick the transport, and send it — over the signed session
/// first where there is one, plain ECP otherwise.
class NetworkCommandSender {
  final String host;

  /// The device's hardware address, when discovery recovered one.
  ///
  /// Used for one thing: keying the certificate pin to something that is not
  /// a DHCP lease. Null for a device that published none, which falls back to
  /// the host and says so in the key.
  final String? deviceMac;

  /// The SOAP/HTTP control port discovery established. Null for a device
  /// that advertised none — Kasa and Rabbit Air sends still work (their
  /// ports are their own), and an HTTP send throws the same transport
  /// error the screen's load path raises.
  final int? discoveredControlPort;

  /// The raw discovery port, feeding the Kasa and Rabbit Air fallbacks.
  final int? devicePort;

  /// What the device answered to at discovery. Kept for callers that route
  /// on it; the ECP2 gate itself moved to [capabilities].
  final List<String> ssdpTargets;

  /// The spec's declared control-path capabilities: whether the device
  /// speaks the signed ECP2 session, and its declared control port. Null
  /// means no declared capability — plain paths only.
  final NetworkCapabilitiesDto? capabilities;

  final String specYaml;

  final SpecCodec _codec;
  final HttpControlClient _http;
  final SoapControlClient _soap;
  final KasaControlClient _kasa;
  final RabbitAirControlClient _rabbitAir;
  final YeelightControlClient _yeelight;
  final PlainLanControlClient _plainLan;
  final LimitlessledControlClient _limitlessled;
  final PhilipsAirControlClient _philipsAir;

  /// One per sender, so its frames carry one rising sequence the way a vendor
  /// session's do.
  final PopledUdpClient _popled;
  final Ecp2ControlService _ecp2Service;

  /// Opens the MQTT session for a device whose commands ride that transport.
  /// Injected so a test answers from canned bytes; null means the default
  /// TLS connector.
  final MqttConnect? _mqttConnect;

  /// The credential a WebSocket device's pairing issued, when one is stored.
  /// Null means unpaired: the session then runs the spec's pairing flow, which
  /// on both televisions raises a prompt the viewer must accept.
  final String? wsCredential;

  /// Called with the NAME and value of a credential the device issued at
  /// runtime — a WebSocket pairing's token today. The name is the spec's own
  /// (`websocket.pairing.credential_name`), the same key the [useCredentials]
  /// map serves it back under on the next connect, so a caller can persist it
  /// in [DeviceCredentialStore] without knowing which transport issued it.
  ///
  /// AWAITED by the sender before its memoized credential read resets, so
  /// the very next read sees the store after the write — fired-and-forgotten,
  /// a re-read racing the save could memoize the pre-save map and the token
  /// would be "stored" but never found. A throw from the callback is logged
  /// and swallowed: the session in hand is authorised either way, and only
  /// the next open pays for the failed save.
  final Future<void> Function(String name, String value)? onCredentialIssued;

  /// Opens the WebSocket. Injected so a test answers from canned frames.
  final WsConnect? _wsConnect;

  /// What the device said of itself at discovery. A Tuya device's id and
  /// protocol version are in it, and a session needs both.
  final Map<String, String> deviceTxt;

  /// How to open an encrypted session, by the handler it belongs to.
  final Map<String, LanSessionOpener> _lanOpeners;

  /// Values for the `credential:`-sourced parameters this spec declares,
  /// name → value, as [DeviceCredentialStore] holds them.
  ///
  /// Spec-named throughout: `serial` on a Bambu printer, `username` on a Hue
  /// bridge, `client_id` on a Hisense set. Empty when the device has not been
  /// paired or told, and the render then fails BY NAME — which is the honest
  /// answer, rather than putting a request with a brace in it on the wire.
  ///
  /// One map for every transport, not a per-transport one. This was
  /// `mqttCredentials` and applied to exactly the MQTT send, so a `credential:`
  /// parameter on any of the four other transports silently had nothing to
  /// fill it — the same one-path-treated-and-not-its-siblings bug this file
  /// has now been bitten by three times.
  ///
  /// The MQTT session's own login rides here too, under the names the broker
  /// wants (`client_id`, `username`, `password`). Those are not `credential:`
  /// parameters of any command, but they are the same kind of thing — a value
  /// a client was given for one device — and giving them a second store would
  /// mean two places to forget when a device is removed.
  ///
  /// A reader rather than a map because the answer CHANGES while this sender
  /// lives: a person types the serial off their printer's touchscreen and the
  /// very next press has to use it. A map captured at construction would make
  /// that press fail on a value the app is already holding, and the screen
  /// would have to rebuild its sender — dropping the signed session and the
  /// broker connection with it — to pick the value up.
  ///
  /// Handed over by [useCredentials] rather than taken at construction,
  /// because whether this device needs any is the SPEC's answer and reading
  /// the spec is asynchronous. Absent — the case for all but a handful of the
  /// catalogue — means the store is never opened at all, which is the point:
  /// a device that names no credential must not touch the platform keychain
  /// on every send.
  CredentialReader? _credentials;

  NetworkCommandSender({
    required this.host,
    this.deviceMac,
    required this.discoveredControlPort,
    required this.devicePort,
    required this.ssdpTargets,
    required this.specYaml,
    this.capabilities,
    required this._codec,
    required this._http,
    required this._soap,
    required this._kasa,
    required this._rabbitAir,
    required Ecp2ControlService ecp2,
    YeelightControlClient? yeelight,
    PlainLanControlClient? plainLan,
    LimitlessledControlClient? limitlessled,
    PhilipsAirControlClient? philipsAir,
    PopledUdpClient? popled,
    this._mqttConnect,
    this.wsCredential,
    this.onCredentialIssued,
    this._wsConnect,
    this.deviceTxt = const {},
    this._lanOpeners = const {},
  }) : _ecp2Service = ecp2,
       _yeelight = yeelight ?? YeelightControlClient(_codec),
       _plainLan = plainLan ?? PlainLanControlClient(_codec),
       _limitlessled = limitlessled ?? LimitlessledControlClient(),
       _philipsAir = philipsAir ?? PhilipsAirControlClient(),
       _popled = popled ?? PopledUdpClient(_codec);

  /// The credentials read from the store, held once read.
  ///
  /// Memoized because the callers are a four-second state poll and every
  /// button press, and the store is the platform keychain — asking it per
  /// poll is a lot of keychain traffic for an answer that changes when a
  /// person types something and at no other time. [refreshCredentials] is
  /// that moment.
  Future<Map<String, String>>? _credentialsRead;

  /// The stored credentials, or an empty map when this sender was built
  /// without a reader (a fixture, a device whose spec names none).
  ///
  /// A store that cannot be read means "nothing stored", not a failed send.
  /// The keychain being briefly unreadable must not break a device that needs
  /// no credential at all — which is most of the catalogue — and one that does
  /// still fails visibly, by name, at the render.
  Future<Map<String, String>> _storedCredentials() {
    final reader = _credentials;
    if (reader == null) return Future.value(const {});
    // NOT latched on failure. `catchError` returns a future that COMPLETES
    // successfully with the empty map, so memoizing it cached the failure: one
    // PlatformException from a locked keystore and every later send from this
    // sender rendered with no credentials, failing forever while the card
    // showed the value as held. The memo is cleared in the handler, the way
    // `_ecp2Opening` clears itself, so the next send asks again.
    return _credentialsRead ??= reader().catchError((Object e) {
      Log.net.debug('credential store unreadable for $host: $e');
      _credentialsRead = null;
      return const <String, String>{};
    });
  }

  /// The values a render would be given, for a caller that has to decide
  /// whether an action is sendable BEFORE trying it — the screen asking what
  /// it still has to ask a person for.
  Future<Map<String, String>> currentCredentials() => _storedCredentials();

  /// The value for one of a command's parameters, resolved the way a renderer
  /// resolves it: the caller's own first, then the stored credential the
  /// action says fills it, then a credential of that literal name.
  ///
  /// Exists because the MQTT session needs two of them (`client_id`, and
  /// whatever login the broker wants) BEFORE it has a rendered request to read
  /// them out of, and the mapping between a parameter and the credential that
  /// fills it lives in the spec — carried here as `action.credentials`, the
  /// `{param, name}` pairs Rust parsed out of `source:`.
  static String? _credentialFor(
    NetworkActionDto? action,
    String param,
    Map<String, String> credentials,
    Map<String, String> values,
  ) {
    final supplied = values[param];
    if (supplied != null && supplied.isNotEmpty) return supplied;
    // A readings-only device has no action to carry a mapping; the literal
    // lookup below is all there is for it.
    if (action != null) {
      for (final declared in action.credentials) {
        if (declared.param != param) continue;
        final stored = credentials[declared.name];
        if (stored != null && stored.isNotEmpty) return stored;
      }
    }
    // A spec that names the credential exactly as the parameter (Hue's
    // `username`) needs no mapping, and a broker login that is not a command
    // parameter at all has none to find.
    return credentials[param];
  }

  /// Forget what was read, so the next send asks the store again. Called when
  /// a person supplies a credential: the value that was missing is now held,
  /// and the very next press has to use it.
  void refreshCredentials() => _credentialsRead = null;

  /// Give this sender the store to read its device's credentials from.
  ///
  /// Called once the caller knows the spec declares any — which it learns
  /// asynchronously, after this sender was built. Idempotent, and calling it
  /// again with a new reader drops what the old one had been read to say.
  void useCredentials(CredentialReader reader) {
    if (identical(_credentials, reader)) return;
    _credentials = reader;
    _credentialsRead = null;
  }

  /// The Kasa transport constant, matched as a bare string exactly as
  /// `'http'` is — one spec's actions are all one transport.
  static const kasaTransport = 'tcp-json';

  /// The TP-Link Smart Home port, the fallback when discovery did not carry
  /// one (a manually added device, a mock). Real discovery reports 9999.
  static const kasaPort = 9999;

  /// The Yeelight LAN transport: CRLF-terminated JSON over TCP. The spec says
  /// `tcp-json`; the resolver replaces that with the handler's own name.
  static const yeelightTransport = kYeelightTransport;

  /// Whether [transport] is one of the handler-less shapes — a JSON datagram,
  /// a terminated text line or a frame of bytes — that [PlainLanControlClient]
  /// sends exactly as the spec's `body` wrote them.
  static bool isPlainLanTransport(String? transport) =>
      transport == PlainLanControlClient.udpJsonTransport ||
      transport == PlainLanControlClient.udpTextTransport ||
      transport == PlainLanControlClient.udpFrameTransport ||
      transport == PlainLanControlClient.tcpTextTransport ||
      transport == PlainLanControlClient.tcpHexTransport ||
      transport == PlainLanControlClient.tcpTaggedTransport ||
      transport == PlainLanControlClient.tcpSlipTransport;

  /// The legacy LimitlessLED transport: write-only 3-byte UDP datagrams. The
  /// spec says `udp`; the resolver replaces that the same way.
  static const limitlessledTransport = kLimitlessledTransport;

  /// The Philips purifier transport: enveloped CoAP over UDP 5683. The spec
  /// says `coap`; the resolver replaces that with the handler's name.
  static const philipsAirTransport = kPhilipsAirTransport;

  /// A Wi-Fi LOY SPACE panel's frames over UDP 9090. The spec says `udp`; the
  /// resolver replaces that with the handler's name, as for LimitlessLED.
  static const popledTransport = kPopledTransport;

  /// The WebSocket transport constant. A persistent socket a television's
  /// whole control surface rides.
  static const websocketTransport = 'websocket';

  /// The MQTT transport constant. A device's own broker, addressed by topic —
  /// a Hisense set's remote, a Dyson purifier's state.
  static const mqttTransport = 'mqtt';

  /// The Rabbit Air transport constant — encrypted JSON over UDP.
  static const rabbitAirTransport = 'udp';

  /// Whether the spec declares the signed ECP2 session for this device —
  /// the spec's own `ecp2:` block, surfaced through [capabilities], not a
  /// discovery-string guess.
  bool get isRoku => capabilities?.signedSession == 'ecp2';

  /// The port a control request goes to.
  ///
  /// Discovery wins, because a device that told us where it is knows better
  /// than a catalogue default — unless the SPEC says its announcement lies.
  /// `identification.advertised_port_unreliable` is that statement, and two
  /// devices make it: a Roku serves /keypress, /query, /launch and
  /// /ecp-session only on 8060 whatever its SSDP LOCATION carried (a field TV
  /// advertised 7250), and the Envoy's mDNS answer still says 80 while
  /// firmware 8.x serves the API only over HTTPS on 443 and refuses 80
  /// outright.
  ///
  /// This used to read `isRoku ? spec : discovered`, which got the Roku right
  /// and left the Envoy connecting to a port that refuses connections — the
  /// one HTTPS device the TLS work above exists for. The difference between
  /// them was never "is this a Roku"; it is a fact about the announcement,
  /// and it belongs to the spec.
  ///
  /// Either way the spec's port is the fallback when discovery captured none:
  /// 67 specs declare one, and a device added by hand used to fail every send
  /// with "did not advertise a control port" while its spec said which.
  int? get controlPort => (capabilities?.advertisedPortUnreliable ?? false)
      ? (capabilities?.defaultPort ?? discoveredControlPort)
      : (discoveredControlPort ?? capabilities?.defaultPort);

  int get _kasaHostPort => devicePort ?? kasaPort;

  /// Where a Yeelight request goes: its discovery row carries no port (the
  /// M-SEARCH reply states it in a URL), so the spec's is what is usually here.
  ///
  /// The spec's port first, for this transport and the bridge's below: a
  /// discovered port is some OTHER service's when the host also answers mDNS
  /// (a Xiaomi-ecosystem bulb advertises miIO on 54321), and every command
  /// sent there was refused and blamed on LAN Control being off.
  int get yeelightPort =>
      capabilities?.defaultPort ??
      controlPort ??
      devicePort ??
      YeelightControlClient.defaultPort;

  int get _limitlessledPort =>
      capabilities?.defaultPort ??
      controlPort ??
      devicePort ??
      LimitlessledControlClient.defaultPort;

  /// Where a Philips purifier session goes. Nothing discovers one (the spec
  /// has no discovery), so this is usually the spec's 5683.
  int get philipsAirPort =>
      controlPort ?? devicePort ?? PhilipsAirControlClient.defaultPort;

  /// Where a Wi-Fi panel's frames go: the spec's 9090, which is also what its
  /// discovery reply came from.
  int get popledPort =>
      controlPort ?? devicePort ?? PopledUdpClient.defaultPort;

  /// The panel client this sender's frames go through, for the image upload
  /// that shares its sequence.
  PopledUdpClient get popledClient => _popled;

  int get _rabbitAirHostPort =>
      devicePort ?? RabbitAirControlClient.defaultPort;

  /// The ECP2 signed session, opened lazily and reused. Null plus
  /// [_ecp2Unavailable] means there is no ECP2 here — not a Roku, or the
  /// session itself was refused — and every request takes the plain path.
  Ecp2Session? _ecp2;
  Future<Ecp2Session?>? _ecp2Opening;
  bool _ecp2Unavailable = false;

  /// The one-time TLS policy handover to the HTTP client, memoized.
  Future<void>? _tlsReady;

  /// The MQTT session, for a device whose control surface rides one, and the
  /// connect in flight that every concurrent send waits on.
  MqttSession? _mqtt;
  Future<MqttSession>? _mqttOpening;

  /// The WebSocket session, and the open in flight every concurrent send
  /// waits on — the same guard, for the same reason.
  WsSession? _ws;
  Future<WsSession>? _wsOpening;

  /// The encrypted session of a device in [_lanOpeners], under the same
  /// guard.
  LanSession? _lan;
  Future<LanSession>? _lanOpening;

  /// Set by [close], so a connect still in flight closes its socket rather
  /// than handing it to nobody.
  bool _closed = false;

  /// Release the signed session, if one was opened. Safe to call twice.
  Future<void> close() async {
    _closed = true;
    // The HTTP client outlives this sender — it is a Provider, shared by every
    // surface — so what this sender taught it about this host has to go back
    // with the sender. Otherwise both its maps grow for the life of the
    // process, and a host stays on the blanket-trust fallback list forever on
    // the strength of one request made once.
    //
    // Only if this sender REGISTERED, which `_tlsReady` is the record of. The
    // client refcounts registrations per host, and forgetting unconditionally
    // decremented a count this sender had never incremented: a second sender
    // on the same host that never made an https send would, on close, drop a
    // live sender's pinned policy to zero and remove it. That sender's own
    // registration is memoized here, so it never re-registered, and its next
    // request fell through to blanket trust — an impostor accepted on a device
    // that was correctly pinned a moment earlier.
    //
    // R-037: awaited first, because `_tlsReady` is set to the future BEFORE
    // the registration it stands for has been made. A close landing in that
    // gap decremented a count nothing had incremented — so the count went
    // negative, the entry was removed, and the registration then landed and
    // put it back at one with nobody left to release it: a policy and a
    // blanket-trusted host kept for the life of the process, which is the
    // leak this release exists to prevent.
    final registering = _tlsReady;
    if (registering != null) {
      await registering.catchError((Object _) {});
      _http.forgetHost(host);
    }
    _tlsReady = null;
    final session = _ecp2;
    _ecp2 = null;
    _ecp2Opening = null;
    final mqtt = _mqtt;
    _mqtt = null;
    _mqttOpening = null;
    final ws = _ws;
    _ws = null;
    _wsOpening = null;
    final lan = _lan;
    _lan = null;
    _lanOpening = null;
    await (lan?.close() ?? Future<void>.value());
    await (session?.close() ?? Future<void>.value());
    // DISCONNECT rather than a dropped socket: a broker that serves one local
    // client leaves the owner's own app locked out until it notices.
    await (mqtt?.dispose() ?? Future<void>.value());
    // And every socket the WebSocket session opened, including the runtime
    // one a television handed out.
    await (ws?.dispose() ?? Future<void>.value());
  }

  /// Whether [transport] is a handler whose device is spoken to over one
  /// encrypted session, read and driven alike.
  static bool isLanSessionTransport(String? transport) =>
      transport == kAndroidTvTransport || transport == kTuyaTransport;

  /// Whether [action] rides a transport with no read-back coupling. HTTP,
  /// Kasa, Yeelight, LimitlessLED, popled and Rabbit Air sends are
  /// independent; SOAP
  /// writes serialize —
  /// the Crock-Pot's read-back design — and the caller owns that gate,
  /// since "one SOAP write in flight" is a per-surface rule.
  static bool isIndependentTransport(NetworkActionDto action) =>
      action.transport == 'http' ||
      action.transport == kasaTransport ||
      action.transport == yeelightTransport ||
      isPlainLanTransport(action.transport) ||
      action.transport == limitlessledTransport ||
      action.transport == philipsAirTransport ||
      action.transport == popledTransport ||
      isLanSessionTransport(action.transport) ||
      action.transport == mqttTransport ||
      action.transport == websocketTransport ||
      action.transport == rabbitAirTransport;

  /// Ask the device's WebSocket for [uri] and return the reply's payload.
  /// Opens the session if there is none, which on a set that has not met this
  /// app raises its prompt: see [canAskWebsocket].
  Future<Object?> askWebsocket(String uri) async =>
      (await _openWs()).request(uri);

  /// Whether [askWebsocket] can be used without anything appearing on the
  /// device: a session is open, or a past pairing left the key to one.
  Future<bool> canAskWebsocket() async {
    if (_ws?.isConnected ?? false) return true;
    final surface = await _codec.websocketSurface(specYaml);
    if (surface == null) return false;
    if (surface.pairingMode == null) return true;
    if (wsCredential != null) return true;
    final name = surface.credentialName;
    if (name == null) return false;
    return (await _storedCredentials())[name]?.isNotEmpty ?? false;
  }

  /// Send one resolved action with [values] as its user-owned parameters,
  /// routed by the action's own declared transport.
  ///
  /// [description] is required for a SOAP action — the envelope POSTs to
  /// the control URL the device's own description names — and unused by
  /// every other transport. [rabbitAirKey] is required for a Rabbit Air
  /// action, whose every exchange is encrypted under the per-device key.
  Future<void> sendAction(
    NetworkActionDto action,
    Map<String, String> rawValues, {
    SoapDeviceDescription? description,
    String? rabbitAirKey,

    /// That a person has just said yes to [confirmationFor] this send.
    bool confirmed = false,
  }) async {
    // Every send there is comes through here, so this is where one nobody
    // was asked about stops: a caller added later that forgets to ask gets an
    // error, not a lit grill.
    if (!confirmed && confirmationFor(action, rawValues) != null) {
      throw const UnconfirmedActionException();
    }
    // Merged once, here, so every transport's renderer sees the same values.
    // The caller's own first: a spec that names a parameter the caller also
    // set means the caller (a read-back value the send just fetched is more
    // current than anything a store holds).
    //
    // Keyed by the CREDENTIAL's name, which is usually not the parameter's:
    // Frigidaire's `applianceId` is sourced from `credential:appliance_id`.
    // The remap is Rust's (`protocol::resolve_parameter`), because the spec
    // states the correspondence and doing it here would mean this side parsing
    // `source:` strings the renderers already understand.
    final values = <String, String>{
      ...await _storedCredentials(),
      // What the spec's binding decides (a white emitter left dark behind a
      // colour), under whatever the caller set.
      for (final fixed in action.fixedParams) fixed.param: fixed.value,
      ...rawValues,
    };
    switch (action.transport) {
      case 'http':
        await _sendHttp(action, values);
      case kasaTransport:
        await _sendKasa(action, values);
      case yeelightTransport:
        await _sendYeelight(action, values);
      case PlainLanControlClient.udpJsonTransport:
      case PlainLanControlClient.udpTextTransport:
      case PlainLanControlClient.udpFrameTransport:
      case PlainLanControlClient.tcpTextTransport:
      case PlainLanControlClient.tcpHexTransport:
      case PlainLanControlClient.tcpTaggedTransport:
      case PlainLanControlClient.tcpSlipTransport:
        await _sendPlainLan(action, values);
      case limitlessledTransport:
        await _sendLimitlessled(action, values);
      case philipsAirTransport:
        await _sendPhilipsAir(action, values);
      case popledTransport:
        await _sendPopled(action, values);
      case kAndroidTvTransport:
      case kTuyaTransport:
        await (await _openLan(
          action.transport,
        )).send(action.commandName, values);
      case mqttTransport:
        await _sendMqtt(action, values);
      case websocketTransport:
        await _sendWebsocket(action, values);
      case rabbitAirTransport:
        await _sendRabbitAir(action, values, rabbitAirKey);
      default:
        await _sendSoap(action, values, description);
    }
  }

  /// The plain-HTTP send: render, POST to the discovered port, done. The
  /// method and path are the whole request, and the address is the one
  /// discovery already established.
  ///
  /// What the command must carry back from a state reply (a Vizio's input
  /// change names the setting's current hash) is read just before.
  Future<void> _sendHttp(
    NetworkActionDto action,
    Map<String, String> values,
  ) async {
    final replies = <String, Object?>{};
    for (final back in action.readBack) {
      if (values.containsKey(back.param)) continue;
      if (!replies.containsKey(back.command)) {
        final reply = await readState(back.command, transport: 'http');
        replies[back.command] = _accepted(reply?.raw ?? '');
      }
      final value = jsonAt(replies[back.command], back.field);
      if (value != null) values[back.param] = value;
    }
    final request = await _codec.renderNetworkHttpCommand(
      specYaml: specYaml,
      commandName: action.commandName,
      values: values,
    );
    _accepted(await sendHttpRequest(request));
  }

  /// [body] as a JSON object, once it is known not to be a refusal.
  static Map<String, dynamic>? _accepted(String body) {
    final reply = tryJsonObject(body);
    switch (smartCastRefusal(reply)) {
      case null:
        return reply;
      // To a token it does not know, or has forgotten.
      case 'REQUIRES_PAIRING':
        throw const ControlRefusedException();
      case final why:
        throw HttpControlException('the device answered $why');
    }
  }

  /// The MQTT send: render the topic and payload from the spec, then publish
  /// them over a session opened once and held.
  ///
  /// The session is the device's, not the request's — a broker that serves one
  /// client at a time is held out by a client that reconnects per keypress,
  /// and the keepalive exists so the session survives between them. Closed
  /// with the sender.
  Future<void> _sendMqtt(
    NetworkActionDto action,
    Map<String, String> values,
  ) async {
    final request = await _codec.renderNetworkMqttCommand(
      specYaml: specYaml,
      commandName: action.commandName,
      // The user's values first, then the stored credentials — a spec that
      // names a parameter the caller also set means the caller.
      values: values,
    );
    final session = await _openMqtt(action, values);
    await session.publish(request.topic, request.payload);
  }

  /// Open (or reuse) the device's MQTT session, subscribe to [topics], and
  /// hand back the session's message stream for the caller to read state
  /// from.
  ///
  /// The other half of admitting `state_topic` entities to the network
  /// surface: the binding resolved, the cards drew — and nothing ever
  /// subscribed, so a Hisense set's power state and a Dyson's sensors
  /// rendered permanently unknown while a comment upstairs claimed a stream
  /// was filling them. [action] can be ANY of the device's MQTT actions: it
  /// carries the credential mapping the session's login rides, exactly as a
  /// send's does. NULL when the device declares no MQTT commands at all — a
  /// readings-only purifier — in which case the login falls back to stored
  /// credentials under the literal names `client_id`/`username`/`password`,
  /// the same names a pairing flow for such a device would store them under.
  Future<Stream<MqttMessage>> subscribeMqttState(
    NetworkActionDto? action,
    List<String> topics,
  ) async {
    // The reading half of the spec's two-spellings rule. On HTTP the device
    // answers 404 and the sender tries the other path; a subscription has no
    // 404 — a topic the firmware never publishes on is indistinguishable from
    // a quiet device — so the honest move is to listen on both and let the
    // device decide which it uses. Messages arriving on the second spelling
    // are handed on under the FIRST, because the caller subscribed to a
    // reading, not to a string.
    final second = await _fallbackTopics(topics);
    final session = await _openMqtt(action, const {});
    for (final topic in topics) {
      await session.subscribe(topic);
    }
    for (final topic in second.keys) {
      await session.subscribe(topic);
    }
    if (second.isEmpty) return session.messages;
    return session.messages.map(
      (message) => second.containsKey(message.topic)
          ? MqttMessage(second[message.topic]!, message.bytes)
          : message,
    );
  }

  /// Second spelling → the topic it stands in for, for the topics the caller
  /// asked about.
  ///
  /// The spec declares its pairs unfilled, so this can only speak for a topic
  /// the spec states literally — which is what a `state_topic_fallback` is:
  /// the same reading spelled the way an older firmware generation named it
  /// (ESPHome's `/cover/door` beside `/cover/Door`), never a template. A
  /// placeholder-carrying topic arrives here already filled and matches
  /// nothing, which is the honest answer rather than a guessed substitution.
  /// Empty — and free — for every spec that declares no fallback.
  Future<Map<String, String>> _fallbackTopics(List<String> topics) async {
    final List<StateTopicFallbackDto> declared;
    try {
      declared = await _codec.specStateTopicFallbacks(specYaml: specYaml);
    } catch (e) {
      // A fallback nobody can resolve must not cost the primary its
      // subscription: the reading a spec spells once is the common case.
      Log.net.debug('could not resolve state-topic fallbacks for $host: $e');
      return const {};
    }
    final wanted = topics.toSet();
    return {
      for (final pair in declared)
        if (wanted.contains(pair.topic) && !wanted.contains(pair.fallback))
          pair.fallback: pair.topic,
    };
  }

  /// The MQTT session, opened once and reused.
  ///
  /// Unlike the ECP2 session there is no fallback path: a device whose control
  /// surface is MQTT has no second way in, so a failure to connect is the
  /// caller's to report rather than something to latch and route around.
  Future<MqttSession> _openMqtt(
    NetworkActionDto? action,
    Map<String, String> values,
  ) {
    final existing = _mqtt;
    if (existing != null && existing.isConnected) return Future.value(existing);
    // One connect in flight, shared by every caller waiting on it. MQTT is an
    // independent transport, so the screen deliberately does not serialize
    // sends: two buttons pressed together would otherwise each open a session,
    // the second overwriting the first's handle so its socket never closes —
    // and on a broker that serves one client at a time, the second CONNECT
    // evicts the first. The ECP2 path guards the same way for the same reason.
    return _mqttOpening ??= _connectMqtt(action, values).whenComplete(() {
      _mqttOpening = null;
    });
  }

  Future<MqttSession> _connectMqtt(
    NetworkActionDto? action,
    Map<String, String> values,
  ) async {
    if (_closed) {
      throw const MqttConnectionException('This device screen has closed.');
    }
    // The spec's declared broker port first. The discovered port is the port
    // of whatever service discovery heard — a Hisense set's SSDP descriptor
    // server (38400/18400) or its _googlecast._tcp (8009), a Bambu printer's
    // _http._tcp — never the broker, so preferring it dialled the wrong
    // service on every press. Every MQTT spec in the catalogue declares its
    // broker as `default_port` (hisense-vidaa 36669, bambu-lab-lan 8883,
    // irobot-roomba 8883, dyson-air-purifier 1883 — where the two agree).
    final port = capabilities?.defaultPort ?? devicePort;
    if (port == null) {
      throw const MqttConnectionException(
        'the device did not advertise a broker port',
      );
    }
    final credentials = await _storedCredentials();
    // The session must connect under the very id its topics are addressed to,
    // so the id is read the way the topic reads it: through the action's own
    // declared `credential:` mapping. Asking the store for `client_id`
    // directly is what this used to do, and on the one set in the catalogue
    // that pairs, the credential is named `mqtt_client_id` — so the lookup
    // always missed and every send reported the device as unpaired moments
    // after the user typed exactly what the card asked for.
    var clientId = _credentialFor(action, 'client_id', credentials, values);
    if (clientId == null || clientId.isEmpty) {
      if (capabilities?.mqttClientIdGenerated ?? false) {
        // A broker that authenticates on username/password and accepts any
        // client id (a Dyson purifier): synthesize a stable one instead of
        // refusing to connect. Stable per host so a reconnect reuses it.
        clientId = 'liberatedbread-$host';
      } else {
        // A set that pairs on a specific client id has no useful session
        // without it — every topic is addressed to it. Named rather than
        // improvised: a generated id would connect and then be silently
        // unauthorised there.
        throw const MqttConnectionException(
          'This device has not been paired yet — there is no client id to '
          'connect with.',
        );
      }
    }
    // A session that died leaves its stream controller open; dropping the
    // handle would leak it as surely as dropping a socket.
    final stale = _mqtt;
    _mqtt = null;
    await (stale?.dispose() ?? Future<void>.value());

    final session = MqttSession(
      codec: _codec,
      // Production injects no connector, so choose one from the spec's own
      // `mqtt.transport_security` declaration, falling back to the port
      // convention (a plaintext 1883 broker — Dyson — must NOT get the TLS
      // handshake the unconditional default used to send). A test-injected
      // connector still wins.
      connect:
          _mqttConnect ??
          selectMqttConnector(
            declared: capabilities?.mqttTransportSecurity,
            port: port,
          ),
      label: 'mqtt $host',
    );
    await session.connect(
      host,
      port,
      clientId: clientId,
      username: _credentialFor(action, 'username', credentials, values),
      password: _credentialFor(action, 'password', credentials, values),
    );
    // Published only once it is authenticated, and only if the screen is still
    // open: close() ran while this was in flight would have seen a null _mqtt
    // and closed nothing.
    if (_closed) {
      await session.dispose();
      throw const MqttConnectionException('This device screen has closed.');
    }
    return _mqtt = session;
  }

  /// The WebSocket send: render the frame from the spec, then write it to
  /// whichever socket the frame's channel names.
  ///
  /// The session is the device's rather than the request's, exactly as the
  /// MQTT one is: a television authorises a client once, per socket, and
  /// re-pairing per keypress would raise its consent prompt every time.
  Future<void> _sendWebsocket(
    NetworkActionDto action,
    Map<String, String> values,
  ) async {
    final session = await _openWs();
    await session.send(action.commandName, values);
  }

  Future<WsSession> _openWs() {
    final existing = _ws;
    if (existing != null && existing.isConnected) return Future.value(existing);
    return _wsOpening ??= _connectWs().whenComplete(() {
      _wsOpening = null;
    });
  }

  Future<WsSession> _connectWs() async {
    if (_closed) {
      throw const WsConnectionException('This device screen has closed.');
    }
    final surface = await _codec.websocketSurface(specYaml);
    if (surface == null) {
      // The resolver admits a websocket command only when the spec declares a
      // surface, so reaching here means the two disagree.
      throw const WsConnectionException(
        'This device declares no WebSocket control surface.',
      );
    }
    final stale = _ws;
    _ws = null;
    await (stale?.dispose() ?? Future<void>.value());

    // The pairing credential rides the same store map every other credential
    // does, under the spec's own name (`samsung_token`, `webos_client_key`).
    // The constructor value wins when a caller pinned one — tests, mostly —
    // and a device with no reader wired simply pairs afresh, exactly as an
    // unpaired one would. Before this lookup the production factory passed
    // nothing at all, so every screen open re-ran pairing and raised the
    // television's Allow prompt again.
    final credentialName = surface.credentialName;
    var given = wsCredential;
    if (given == null && credentialName != null) {
      given = (await _storedCredentials())[credentialName];
    }

    final session = WsSession(
      codec: _codec,
      specYaml: specYaml,
      host: host,
      surface: surface,
      credential: given,
      connect: _wsConnect,
    );
    await session.open();
    // Before the closed check below: a viewer who accepted the prompt and left
    // the screen has still paired, and would otherwise be prompted again.
    //
    // Reported after the session is authorised and only when it CHANGED: a
    // pairing that reissued the same key is not news, and a store write per
    // connect is a write per screen open.
    final issued = session.credential;
    if (issued != null && issued != given && credentialName != null) {
      final persist = onCredentialIssued;
      if (persist != null) {
        try {
          // Awaited so the refresh below cannot memoize a pre-save read;
          // caught so a locked keystore costs the NEXT open its token, not
          // this press its session (or the zone its stability).
          await persist(credentialName, issued);
        } catch (e) {
          Log.net.warning(
            'storing issued "$credentialName" for $host failed: $e',
          );
        }
        // The store just changed (or tried to) under the memoized read.
        refreshCredentials();
      }
    }
    if (_closed) {
      await session.dispose();
      throw const WsConnectionException('This device screen has closed.');
    }
    return _ws = session;
  }

  /// Send one control request. A Roku is driven over the app's
  /// authenticated ECP2 session — the same path the official Roku app uses —
  /// for EVERYTHING, and falls back to plain ECP only when the session is
  /// unavailable (not a Roku, or ECP2 could not be opened) or cannot carry
  /// this particular request (a path with no ECP2 equivalent, or the device
  /// refuses it over the session). Every non-Roku device has only the plain
  /// path: [openSignedSession] returns null and this is a plain send on the
  /// discovered port.
  ///
  /// A Twinkly is logged in to first; see [TwinklySession].
  Future<String> sendHttpRequest(HttpRequestDto request) =>
      _twinkly?.send(request) ?? _sendHttpRequest(request);

  late final TwinklySession? _twinkly =
      capabilities?.signedSession == TwinklySession.signedSession
      ? TwinklySession(_sendHttpRequest)
      : null;

  Future<String> _sendHttpRequest(HttpRequestDto request) async {
    // The gate every other path here has. A send that starts after close()
    // — a poll or a group-run continuation already past its await when the
    // screen disposed — re-registered the host's TLS policy through
    // `_tlsReady ??=` below after close() had done its one forgetHost,
    // leaving a registration nothing releases: the per-host leak the R-037
    // release in close() exists to prevent.
    if (_closed) throw StateError('NetworkCommandSender is closed');
    // Only a GET query is safe to repeat. A keypress, keydown or launch that
    // reached the TV and then timed out or answered oddly has probably
    // already acted: sending it again over plain ECP pressed VolumeUp twice,
    // or toggled Mute and Play/Pause back — the screen reporting success on
    // a set left unchanged (HttpControlClient's rule: a command whose first
    // send was merely slow is never sent twice).
    final idempotent = request.method.toUpperCase() == 'GET';
    Ecp2Exception? afterWrite;
    // At most two tries over the session: the one that finds it dead, and
    // one over its replacement.
    for (var attempt = 0; attempt < 2; attempt++) {
      final session = await openSignedSession();
      if (session == null) break;
      try {
        return await session.send(request);
      } on ControlRefusedException {
        // ECP2 has no equivalent for this path, or the device refused it over
        // the session — nothing was acted on; fall through to plain below.
        afterWrite = null;
        break;
      } on Ecp2NotSentException {
        // The frame never left: the session was already dead. Reopen and
        // retry, or fall back to plain — nothing can land twice.
        afterWrite = null;
        if (!session.isClosed) break;
      } on Ecp2Exception catch (e) {
        // The frame WAS written, then the answer went missing.
        if (idempotent) {
          // A query may be asked again anywhere: reopen a dropped session,
          // or fall back to plain for a still-open one that faltered.
          if (!session.isClosed) break;
          continue;
        }
        afterWrite = e;
        // A socket that died under the write usually never delivered it
        // (the set slept, the Wi-Fi blipped), and a lost press is the
        // commoner harm — so a dropped session is reopened and the press
        // retried ONCE: the one accepted at-most-twice case. A timeout or
        // an unexpected status on a session still up is final.
        if (!session.isClosed) break;
      }
    }
    final failed = afterWrite;
    if (failed != null) {
      if (failed is Ecp2TimeoutException) {
        throw const ControlTimeoutException();
      }
      throw failed;
    }
    // Asked AGAIN, because the session attempt above is an await a close()
    // can land inside. The gate at the top only covers a send that STARTS
    // after close(); one already in flight — the keypress whose ECP2 open
    // the screen's dispose interrupted — resumed here with `_tlsReady` still
    // null, close() had already done its one forgetHost, and the `??=` below
    // registered a policy nothing would ever release.
    if (_closed) throw StateError('NetworkCommandSender is closed');
    // The device's own TLS policy, before the first handshake. Once per
    // sender: the pin has to be in the client's hand synchronously when
    // `badCertificateCallback` fires, and reading the store on every send
    // would be work for an answer that cannot change.
    // Keyed through the shared rule, because the forget-device flow has to
    // compute the same string to erase what this writes. Neither spec that
    // asks to be pinned declares a `protocol_handler`, so the earlier
    // expression resolved to a bare `device@<ip>` for both of them — the
    // DHCP-lease keying its own comment said it was avoiding.
    final identity = identityFor(mac: deviceMac, host: host);
    // Memoized: the registration is once per sender. A pin that could not be
    // read here does not latch — `useTlsPolicy` never throws (the policy is
    // published either way and fails closed), and the client re-reads an
    // unreadable pin before each https handshake, so unlocking the phone and
    // trying again works without leaving the screen.
    _tlsReady ??= _http.useTlsPolicy(
      host: host,
      identity: identity,
      policy: TlsPolicy.parse(capabilities?.tlsVerification),
    );
    await _tlsReady;

    final port = controlPort;
    if (port == null) {
      // The same wording the screen's load path raises for a portless
      // device — by the time a control is tappable there this cannot happen;
      // a headless caller (a group run) can reach it.
      throw const SoapTransportException(
        'the device did not advertise a control port',
      );
    }
    return _http.send(host, port, request);
  }

  /// The signed session, opened once and reused. Only a Roku speaks ECP2 —
  /// the check is the `roku:ecp` search target the device answered to at
  /// discovery, not a name guess. Public because the session is the device's,
  /// not the send path's: the control screen also reads the `textedit` focus
  /// signal off it, which plain ECP cannot answer.
  ///
  /// A failure that means "no ECP2 here" — the client id refused, no
  /// challenge, an [Ecp2Exception] — is latched as unavailable, so later
  /// refusals keep the plain answer instead of waiting out a fresh timeout
  /// each time. A mere transient (a socket drop, a busy TV at load) is NOT
  /// latched: it clears the in-flight handle so the next caller re-attempts,
  /// so a hiccup while the keyboard watch opens the session cannot poison the
  /// control fallback.
  ///
  /// A session the device has since dropped is not "opened once and reused":
  /// it marks itself dead when its socket closes (a reboot, sleep, a Wi-Fi
  /// blip) and fails every request at once, so it is let go and a fresh one
  /// opened. Serving the corpse instead — as this did — sent every later
  /// press down the plain-ECP fallback, which a Limited-mode Roku refuses,
  /// leaving the set uncontrollable until the screen was closed and reopened.
  Future<Ecp2Session?> openSignedSession() {
    final session = _ecp2;
    if (session != null) {
      if (!session.isClosed) return Future.value(session);
      _ecp2 = null;
      // Its socket is already gone; this releases the focus stream and the
      // subscription the dead session still holds.
      unawaited(session.close());
    }
    final port = controlPort;
    if (_closed || _ecp2Unavailable || !isRoku || port == null) {
      return Future.value(null);
    }
    return _ecp2Opening ??= _ecp2Service
        .connect(host, port)
        .then<Ecp2Session?>((opened) {
          _ecp2Opening = null;
          // Closed while the connect was in flight: close() saw a null _ecp2 and
          // closed nothing, so close it here or the socket leaks.
          if (_closed) {
            unawaited(opened.close());
            return null;
          }
          _ecp2Proven = true;
          return _ecp2 = opened;
        })
        .catchError((Object e) {
          _ecp2Opening = null;
          // A device that has authenticated once speaks ECP2; a failure to open
          // a REPLACEMENT session is the TV still rebooting or still asleep, not
          // "no ECP2 here", and latching it would put the set back on the
          // permanent fallback this reopen exists to end. Each attempt is still
          // bounded by the service's timeout and shared by concurrent callers
          // through `_ecp2Opening`.
          if (e is Ecp2Exception && !_ecp2Proven) _ecp2Unavailable = true;
          Log.net.debug('ecp2 session failed for $host: $e');
          return null;
        });
  }

  /// Whether a session on this device has ever authenticated — the
  /// difference between "no ECP2 here" (latched) and "the TV is away for a
  /// moment" (retried) when a later open fails.
  bool _ecp2Proven = false;

  Future<LanSession> _openLan(String transport) async {
    if (_closed) throw StateError('NetworkCommandSender is closed');
    final held = _lan;
    if (held != null) {
      if (held.isOpen) return held;
      _lan = null;
      await held.close();
    }
    return _lanOpening ??= _connectLan(
      transport,
    ).whenComplete(() => _lanOpening = null);
  }

  Future<LanSession> _connectLan(String transport) async {
    final open = _lanOpeners[transport];
    if (open == null) {
      throw StateError('no session opener for "$transport"');
    }
    final session = await open(
      LanSessionTarget(
        host: host,
        txt: deviceTxt,
        specYaml: specYaml,
        credentials: await currentCredentials(),
      ),
    );
    if (_closed) {
      await session.close();
      throw StateError('NetworkCommandSender is closed');
    }
    return _lan = session;
  }

  /// The readings of a device on an encrypted session.
  Future<Map<String, String>> readLanSession(String transport) async =>
      (await _openLan(transport)).state();

  /// Drop the session, for a key that has just changed.
  Future<void> resetLanSession() async {
    final held = _lan;
    _lan = null;
    await held?.close();
  }

  /// Ask the device for one state command's reading: the name→value pairs the
  /// codec decodes and, where the transport has one, the text they came from,
  /// which is what an instanced entity's children are listed out of.
  ///
  /// For a caller with no screen polling for it, which today is a group run
  /// asking a device what it is before sending it anything. Null for a
  /// [transport] this cannot ask over.
  Future<({Map<String, String> fields, String? raw})?> readState(
    String command, {
    required String? transport,
  }) async {
    if (capabilities?.protocolHandler == philipsAirTransport) {
      final fields = await _philipsAir.readStatus(host, philipsAirPort);
      return (fields: fields, raw: null);
    }
    final handler = capabilities?.protocolHandler;
    if (handler != null && isLanSessionTransport(handler)) {
      return (fields: await readLanSession(handler), raw: null);
    }
    switch (transport) {
      case 'http':
        final request = await _codec.renderNetworkHttpStateRequest(
          specYaml: specYaml,
          stateCommand: command,
          // A read needs the credential as much as a write does.
          values: await currentCredentials(),
        );
        final body = await sendHttpRequest(request);
        return (fields: httpStateFields(body), raw: body);
      case kasaTransport
          when capabilities?.protocolHandler != yeelightTransport:
        final request = await _codec.renderNetworkKasaStateRequest(
          specYaml: specYaml,
          stateCommand: command,
        );
        final reply = await _kasa.send(host, _kasaHostPort, request);
        return (fields: kasaStateFields(reply), raw: reply);
      default:
        return null;
    }
  }

  /// The Kasa send: render the JSON command and write it to the plug over
  /// the socket. Like the HTTP send there is no read-back and no
  /// description to resolve. A command the device refuses throws, because
  /// nothing else shows it: the re-poll afterwards reads back the state it
  /// was already in, and a group run never re-polls.
  Future<void> _sendKasa(
    NetworkActionDto action,
    Map<String, String> values,
  ) async {
    final request = await _codec.renderNetworkKasaCommand(
      specYaml: specYaml,
      commandName: action.commandName,
      values: values,
    );
    final refusal = kasaRefusal(await _kasa.send(host, _kasaHostPort, request));
    if (refusal != null) throw KasaRefusedException(refusal);
  }

  /// The Yeelight send: render the JSON and write its line. Unlike the Kasa
  /// send the reply's error is not left for a re-poll to show: a light that
  /// refuses a colour reads back exactly as it did, with nothing saying why.
  Future<void> _sendYeelight(
    NetworkActionDto action,
    Map<String, String> values,
  ) async {
    final request = await _codec.renderNetworkYeelightCommand(
      specYaml: specYaml,
      commandName: action.commandName,
      values: values,
    );
    await _yeelight.send(host, yeelightPort, request);
  }

  /// The handler-less send: the spec's `body` is the wire, so the render is
  /// the whole of the work and the client sends its bytes as given. The port
  /// is the request's own — the spec's, because a discovered port is some
  /// other service's when the host also answers mDNS.
  Future<void> _sendPlainLan(
    NetworkActionDto action,
    Map<String, String> values,
  ) async {
    final request = await _codec.renderNetworkPlainCommand(
      specYaml: specYaml,
      commandName: action.commandName,
      values: values,
    );
    await _plainLan.send(host, request);
  }

  /// The LimitlessLED send: render the timed sequence and play it. Nothing
  /// answers, and there is nothing to re-poll.
  Future<void> _sendLimitlessled(
    NetworkActionDto action,
    Map<String, String> values,
  ) async {
    final frames = await _codec.renderNetworkLimitlessledCommand(
      specYaml: specYaml,
      commandName: action.commandName,
      values: values,
    );
    await _limitlessled.send(host, _limitlessledPort, frames);
  }

  /// The Philips purifier send: a fresh sync, then the enveloped write under
  /// the next counter. A write the purifier does not answer `success` throws
  /// and is not retried.
  Future<void> _sendPhilipsAir(
    NetworkActionDto action,
    Map<String, String> values,
  ) async {
    await _philipsAir.sendCommand(
      host,
      philipsAirPort,
      specYaml: specYaml,
      commandName: action.commandName,
      values: values,
    );
  }

  /// The Wi-Fi popled send: render the frame body and send it in its frame,
  /// waiting for the panel's acknowledgement. A refusal or silence throws.
  Future<void> _sendPopled(
    NetworkActionDto action,
    Map<String, String> values,
  ) async {
    final body = await _codec.renderNetworkPopledCommand(
      specYaml: specYaml,
      commandName: action.commandName,
      values: values,
    );
    await _popled.send(host, popledPort, body);
  }

  /// The Rabbit Air send: sync the clock, render the envelope, encrypt it
  /// under the user key, and send it as one UDP datagram. Like the Kasa
  /// send there is no read-back, and a reply that carries an error throws.
  Future<void> _sendRabbitAir(
    NetworkActionDto action,
    Map<String, String> values,
    String? key,
  ) async {
    if (key == null) {
      throw const RabbitAirControlException(
        'no user key is stored for this purifier',
      );
    }
    await _rabbitAir.syncClock(
      host,
      _rabbitAirHostPort,
      specYaml: specYaml,
      userKey: key,
    );
    final request = await _codec.renderNetworkRabbitAirCommand(
      specYaml: specYaml,
      commandName: action.commandName,
      values: values,
      requestId: _rabbitAir.nextRequestId(),
      deviceTs: _rabbitAir.deviceTs(host),
    );
    final reply = await _rabbitAir.send(
      host,
      _rabbitAirHostPort,
      request,
      userKey: key,
    );
    if (rabbitAirRefused(reply)) {
      throw const RabbitAirRefusedException();
    }
  }

  /// The SOAP send: read back the settings this action carries but is not
  /// changing, render the envelope, and POST it to the control URL the
  /// device's own description names.
  Future<void> _sendSoap(
    NetworkActionDto action,
    Map<String, String> values,
    SoapDeviceDescription? description,
  ) async {
    if (description == null) {
      throw const SoapTransportException(
        'the device description has not been fetched',
      );
    }
    // The spec says which settings this action carries that the user is NOT
    // changing, and where to read them. Fetched fresh, not from the last
    // refresh: the device's own countdown moves between refreshes, and
    // sending a stale cook time rewinds it.
    for (final readBack in action.readBack) {
      final request = await _codec.renderNetworkStateRequest(
        specYaml: specYaml,
        stateCommand: readBack.command,
      );
      final path = description.controlPathFor(request);
      if (path == null) continue;
      final returned = await _soap.send(
        description.host,
        description.port,
        path,
        request,
        // R-039: the description's URLBase resolves its relative controlURLs,
        // and Wemo firmware really does publish LOCATION on one port and
        // URLBase on another. Every other consumer of a SoapDeviceDescription
        // passes it (adopt_service, group_runner, network_device_screen's
        // state poll); without it here the screen READ live state from the
        // URLBase port while every button press POSTed to the LOCATION port
        // and came back 404, reported as the device refusing the command.
        urlBase: description.urlBase,
      );
      final current = returned[readBack.field];
      // An empty element (`<time/>`) is a value the device did not state,
      // not a value of "": forwarding it renders an empty parameter the
      // firmware may read as 0. Leave it absent so the Rust renderer fails
      // the write instead — the same refusal a missing field gets.
      if (current != null && current.trim().isNotEmpty) {
        values.putIfAbsent(readBack.param, () => current);
      }
    }

    final request = await _codec.renderNetworkCommand(
      specYaml: specYaml,
      commandName: action.commandName,
      values: values,
    );
    final path = description.controlPathFor(request);
    if (path == null) {
      throw SoapTransportException(
        'the device does not list ${request.service}',
      );
    }
    await _soap.send(
      description.host,
      description.port,
      path,
      request,
      urlBase: description.urlBase,
    );
  }
}
