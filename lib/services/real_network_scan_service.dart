// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:multicast_dns/multicast_dns.dart';
import 'package:xml/xml.dart';

import '../core/error_text.dart';
import '../core/local_network.dart';
import '../core/ha_url.dart' show isPrivateIpv4;
import '../core/log.dart';
import '../core/stop_signal.dart';
import '../models/network_device.dart';
import 'datagram_bind.dart';
import 'multicast_lock.dart';
import 'network_interfaces.dart';
import 'network_name_cache.dart';
import 'network_scan_service.dart';
import 'spec_codec.dart';

// Where this lived before it grew a mapper every LAN transport shares.
export '../core/local_network.dart' show isLocalNetworkDenied;

/// The DNS-SD meta-query that enumerates every service type on the link.
/// Asking this instead of a fixed list is what lets the scan find a device
/// whose spec we have not written yet.
const _serviceEnumerationQuery = '_services._dns-sd._udp.local';

const _ssdpAddress = '239.255.255.250';
const _ssdpPort = 1900;

/// LIFX LAN-protocol discovery. LIFX devices answer a broadcast `GetService`
/// (message type 2) with a `StateService` (type 3) whose header carries the
/// device MAC. This is the only reliable way to find LIFX hardware — a shared
/// `_hap._tcp` mDNS sighting ranks only "possible", and Matter-firmware units
/// drop `_hap._tcp` entirely — and a LIFX-shaped answer is a strong, non-shared
/// identity. The synthetic search target below is what a matched device is keyed
/// on, mirrored by the spec's `identification.ssdp_search_targets`.
const _lifxPort = 56700;

/// The limited broadcast address. Named for what it is rather than for LIFX:
/// every broadcast transport here sends to it — LIFX, Kasa, Wiz, Ubiquiti,
/// MikroTik, Roomba and the catalogue's own broadcast probes — and the
/// catalogue probe COMPARES against it to decide whether a refused send says
/// anything about the port (a spec may name a multicast group or a
/// subnet-directed broadcast, which is refused on its own account and must not
/// become the whole scan's verdict).
const _limitedBroadcast = '255.255.255.255';
const _lifxSearchTarget = 'lifx:udp';

/// mDNS multicast group and port, for the raw source-capture listener that
/// backstops [MDnsClient] on devices whose SRV/A records do not resolve.
const _mdnsMulticast = '224.0.0.251';
const _mdnsPort = 5353;

/// Ubiquiti device discovery: a broadcast probe to UDP 10001 that every UniFi
/// device (cameras, APs, switches, gateways) answers with a TLV record. The
/// lan-protocol token the emitted device is tagged with, matched by the spec's
/// `identification.lan_protocols`.
const _ubiquitiPort = 10001;
const _ubiquitiProbe = [0x01, 0x00, 0x00, 0x00];
const _ubiquitiLanProtocol = 'ubiquiti-discovery';

/// MikroTik Neighbor Discovery (MNDP): RouterOS devices beacon a TLV record on
/// UDP 5678, and answer a 4-byte-zero solicitation by BROADCASTING it back to
/// :5678 (not unicast) — so the listener must BIND :5678, not send from an
/// ephemeral port. Tagged with the lan-protocol the spec declares.
const _mikrotikPort = 5678;
const _mikrotikProbe = [0x00, 0x00, 0x00, 0x00];
const _mikrotikLanProtocol = 'mikrotik-mndp';

/// Tuya devices (a large share of white-label plugs, bulbs and sensors) beacon
/// a self-describing UDP datagram to the broadcast address on 6666 (protocol
/// 3.1, plaintext) and 6667 (3.2+, fixed-key AES-128-ECB) roughly every ten
/// seconds. There is no solicit — the beacon is unprompted — so the transport
/// listens passively on both ports for the scan window. The 6667 cipher and
/// the gwId identity it wraps are read by the Rust codec. Tagged with the
/// lan-protocol the Tuya spec declares.
const _tuyaPortPlain = 6666;
const _tuyaPortEncrypted = 6667;
const _tuyaLanProtocol = 'tuya-udp';

/// The tagged-broadcast `GetService` probe (sequence 0). Byte-for-byte the
/// packet `crate::protocol::lifx::get_service(0)` builds. Discovery reads only a
/// reply's message type and 6-byte MAC, so it builds the probe and parses those
/// fields here in Dart rather than crossing the FFI for every datagram — exactly
/// as the SSDP and mDNS transports parse their own replies. A unit test pins the
/// bytes so the Dart and Rust builders cannot drift.
Uint8List lifxGetServiceProbe() {
  final packet = Uint8List(36);
  packet[0] = 36; // size (u16 LE): header only, no payload
  packet[2] = 0x00; // protocol | addressable | tagged = 0x3400 (u16 LE)
  packet[3] = 0x34;
  // source = "LBRG" (0x4C425247) little-endian, echoed in replies so a device's
  // answer can be told from another controller's traffic on the segment.
  packet[4] = 0x47;
  packet[5] = 0x52;
  packet[6] = 0x42;
  packet[7] = 0x4C;
  packet[22] = 0x01; // res_required
  packet[32] = 2; // message type: GetService
  return packet;
}

/// The device MAC from a `StateService` (type 3) reply, or null for any other
/// datagram. LIFX packs the 6-byte MAC into the header's target field at
/// offset 8.
String? lifxStateServiceMac(List<int> data) {
  if (data.length < 36) return null;
  final type = data[32] | (data[33] << 8);
  if (type != 3) return null;
  return data
      .sublist(8, 14)
      .map((b) => b.toRadixString(16).padLeft(2, '0'))
      .join(':');
}

/// TP-Link Kasa discovery: a limited broadcast of the XOR-encoded get_sysinfo
/// to UDP 9999, which only devices speaking the tplink-smarthome protocol
/// answer. The protocol token the answer identifies the device by. The
/// destination is [_limitedBroadcast], the one address every broadcast
/// transport here shares.
const _kasaPort = 9999;
const _kasaProbeJson = '{"system":{"get_sysinfo":null}}';
const _kasaProtocol = 'tplink-smarthome';

/// Wiz (Philips) lights answer a JSON `getSystemConfig` broadcast to UDP 38899
/// and unicast the reply back. Active — they do not beacon — so the probe is
/// required. Tagged with the lan-protocol the Wiz spec declares.
const _wizPort = 38899;
const _wizProbe = '{"method":"getSystemConfig","params":{}}';
const _wizLanProtocol = 'wiz-udp';

/// Yeelight lights answer an SSDP-style `wifi_bulb` M-SEARCH on the multicast
/// group 239.255.255.250:1982 (NOT the standard SSDP :1900). Active probe.
const _yeelightMulticast = '239.255.255.250';
const _yeelightPort = 1982;
const _yeelightLanProtocol = 'yeelight-ssdp';
const _yeelightProbe =
    'M-SEARCH * HTTP/1.1\r\n'
    'HOST: 239.255.255.250:1982\r\n'
    'MAN: "ssdp:discover"\r\n'
    'ST: wifi_bulb\r\n\r\n';

/// Govee devices with "LAN Control" enabled answer a multicast `scan` request
/// sent to 239.255.255.250:4001 by unicasting a reply to UDP 4002. Two ports,
/// so the listener binds 4002 and sends from a separate socket.
const _goveeMulticast = '239.255.255.250';
const _goveeSendPort = 4001;
const _goveeRecvPort = 4002;
const _goveeLanProtocol = 'govee-lan';
const _goveeProbe = '{"msg":{"cmd":"scan","data":{"account_topic":"reserve"}}}';

// iRobot Roomba/Braava answer an ASCII probe broadcast to UDP 5678 — the SAME
// port MikroTik MNDP uses — with a JSON blob. Discovery lives in the roomba
// transport (`_runRoomba`), which sends `roomba::DISCOVERY_PROBE` from the Rust
// crate and builds the record carrying the control port; the MNDP socket, bound
// to the same port, recognises those replies only so it does not log them as
// junk. (Those nine bytes are ALSO what the spec declares, and a test pins that
// the two agree — but this transport sends the constant, not the spec. An
// earlier version of this comment claimed otherwise.)

/// KNXnet/IP routers/interfaces answer a SEARCH_REQUEST multicast to
/// 224.0.23.12:3671 with a SEARCH_RESPONSE (device-info DIB). The HPAI in the
/// request is sent as 0.0.0.0:0 so a router replies to the datagram source
/// (the NAT-aware convention), which spares us enumerating the local IP.
const _knxMulticast = '224.0.23.12';
const _knxPort = 3671;
const _knxLanProtocol = 'knxnet-ip';
// SEARCH_REQUEST: 6-byte header (06 10, service 02 01, total length 00 0e) +
// 8-byte HPAI (len 08, UDP 01, IP 0.0.0.0, port 0 — reply to the source).
const _knxProbe = [
  0x06, 0x10, 0x02, 0x01, 0x00, 0x0e, //
  0x08, 0x01, 0, 0, 0, 0, 0, 0,
];

/// iRobot Roomba discovery: a broadcast of the nine ASCII bytes `irobotmcs` to
/// UDP 5678, which every iRobot robot on the segment answers with a JSON
/// datagram carrying its BLID, name, address and firmware. The probe and the
/// reply parse both live in the Rust codec; this half owns the socket.
///
/// koalazak/dorita980's work, like the rest of the Roomba path.
const _roombaDiscoveryPort = 5678;
const _roombaControlPort = 8883;
const _roombaProtocol = 'irobot-mqtt';

/// Build a device from a Roomba announcement, or null when the datagram is
/// not one — which is the common case, since a broadcast probe reaches every
/// host on the segment and printers answer things too.
///
/// Top-level, like [lifxStateServiceMac] and the SSDP parsers, so the
/// announcement-to-device mapping is testable without opening a socket.
Future<NetworkDevice?> roombaDeviceFrom(
  Datagram datagram,
  SpecCodec codec,
) async {
  final RoombaAnnouncementDto? robot;
  try {
    robot = await codec.roombaParseAnnouncement(datagram: datagram.data);
  } catch (_) {
    return null;
  }
  if (robot == null) return null;

  String? nonEmpty(String value) => value.isEmpty ? null : value;
  // The robot's own address is preferred over the datagram's — but only when
  // it is a LAN IP literal we can trust. A robot behind a relay knows where it
  // is; a hostile responder that answered `irobotmcs` with a bogus `ip` would
  // otherwise point the app's MQTT/TLS session (carrying the stored password)
  // at an arbitrary, possibly off-LAN, host (R-024). An unusable value falls
  // back to the datagram source, which is at least reachable.
  final host =
      trustedSelfReportedHost(robot.ip, datagram.address.address) ??
      datagram.address.address;
  return NetworkDevice(
    host: host,
    // The owner's name for it, falling back to the model then the BLID —
    // never to an empty string, because this is what the scan list shows.
    name: nonEmpty(robot.robotname) ?? nonEmpty(robot.sku) ?? robot.blid,
    port: _roombaControlPort,
    answeredLanProtocols: const [_roombaProtocol],
    txt: {
      // The identity every stored credential is keyed on.
      'blid': robot.blid,
      if (nonEmpty(robot.sku) != null) 'sku': robot.sku,
      if (nonEmpty(robot.mac) != null) 'mac': robot.mac,
      if (nonEmpty(robot.sw) != null) 'sw': robot.sw,
    },
    sources: const {NetworkDiscoverySource.lanProbe},
    discoveredAt: DateTime.now(),
  );
}

/// Parse an SSDP response into its headers, lowercased keys.
///
/// Tolerant on purpose: SSDP implementations in shipped hardware are famously
/// sloppy about line endings, header casing and trailing whitespace, and a
/// strict parser here would silently drop real devices.
Map<String, String> parseSsdpHeaders(String payload) {
  final headers = <String, String>{};
  for (final rawLine in payload.split(RegExp(r'\r\n|\n|\r'))) {
    final line = rawLine.trim();
    if (line.isEmpty) continue;
    // The HTTP status line has no colon before its first space.
    final colon = line.indexOf(':');
    if (colon <= 0) {
      continue;
    }
    final key = line.substring(0, colon).trim().toLowerCase();
    final value = line.substring(colon + 1).trim();
    if (key.isNotEmpty && value.isNotEmpty) headers[key] = value;
  }
  return headers;
}

/// Pull the host, port and path out of an SSDP `LOCATION` URL.
///
/// Returns null for anything unparseable — a device that advertises a
/// malformed location is not one we can do anything with. The path matters
/// as much as the address: it is where the UPnP device description lives,
/// and not every device calls it setup.xml (a Panasonic Viera answers with
/// /nrc/ddd.xml).
({String host, int? port, String path})? parseSsdpLocation(String? location) {
  if (location == null || location.isEmpty) return null;
  final uri = Uri.tryParse(location);
  if (uri == null || uri.host.isEmpty) return null;
  // `http://host/desc.xml` with no explicit port advertises the scheme
  // default, and `Uri.port` resolves it (80 for http, 443 for https);
  // it returns 0 only when the scheme has no default. Reporting null for
  // an implicit :80 made the control path refuse a device that stated
  // its port fine.
  return (
    host: uri.host,
    port: uri.port == 0 ? null : uri.port,
    path: uri.path.isEmpty ? '/' : uri.path,
  );
}

/// Turn an mDNS TXT record's entries into a map, lowercasing keys.
///
/// TXT entries are `key=value` strings; a bare key with no `=` is a flag, kept
/// with an empty value rather than dropped, because its presence is the signal.
Map<String, String> parseTxtRecord(Iterable<String> entries) {
  final txt = <String, String>{};
  for (final entry in entries) {
    final equals = entry.indexOf('=');
    if (equals < 0) {
      if (entry.isNotEmpty) txt[entry.toLowerCase()] = '';
      continue;
    }
    final key = entry.substring(0, equals).trim().toLowerCase();
    if (key.isNotEmpty) txt[key] = entry.substring(equals + 1);
  }
  return txt;
}

/// The device's own address as published in its mDNS TXT record, or null if the
/// TXT carries no usable IP literal.
///
/// Some devices advertise a PTR + TXT but never answer the A query for their own
/// hostname, so PTR->SRV->A never yields an address and the normal resolution
/// drops them (the Snapmaker U1 is the known case — its TXT carries `ip=`, and
/// its own docs say to read it and hit the device there). This lets the scan use
/// that self-reported address instead of losing the device.
///
/// It is still the device's own CLAIM, and the scan emits a row at it, so it is
/// held to the rule every other self-reported address is
/// ([trustedSelfReportedHost], R-024): a LAN IPv4 literal or nothing. Taking
/// any IP literal let one TXT record aim a control screen at a public host,
/// and an IPv6 one broke the HTTP sender, which builds `http://$host:$port`. A
/// key merely NAMED like an address (`ipaddr=dhcp`) is no address either, and
/// a refused value lets the next key be tried. [source] says where the claim
/// was read, for the log: the mDNS client does not say which datagram the TXT
/// arrived in.
String? addressFromTxt(
  Map<String, String> txt, {
  String source = 'an mDNS TXT record',
}) {
  for (final key in const ['ip', 'ipv4', 'address', 'ipaddress', 'ipaddr']) {
    final host = trustedSelfReportedHost(txt[key], source, requireLan: true);
    if (host != null) return host;
  }
  return null;
}

/// Strip the DNS-SD instance name off a full service instance, leaving the
/// service type: `Hue Bridge._hue._tcp.local` -> `_hue._tcp.local`.
String serviceTypeOf(String instance) {
  final match = RegExp(r'(_[^.]+\._(?:tcp|udp)\..+)$').firstMatch(instance);
  return match?.group(1) ?? instance;
}

/// The instance's own label: `Hue Bridge._hue._tcp.local` -> `Hue Bridge`.
String instanceNameOf(String instance) {
  final type = serviceTypeOf(instance);
  if (type == instance || !instance.endsWith(type)) return '';
  final name = instance.substring(0, instance.length - type.length);
  return name.endsWith('.') ? name.substring(0, name.length - 1) : name;
}

/// Normalize a spec's declared mDNS service type into the form a direct PTR
/// query wants, or null when it is not a usable DNS-SD service type.
///
/// Specs write the type with a trailing dot (`_snapmaker._tcp.local.`); the
/// meta-query's own records and the `resolving` dedup set carry it without one
/// (`_snapmaker._tcp.local`), so the trailing dot is stripped here to keep a
/// direct query from re-resolving a type the enumeration already found. A value
/// that is not shaped like a service type (`_label._tcp.` / `_label._udp.`) is
/// dropped rather than sent, so a malformed catalogue entry cannot turn into a
/// junk query.
String? normalizeMdnsServiceType(String raw) {
  var value = raw.trim();
  if (value.endsWith('.')) value = value.substring(0, value.length - 1);
  if (!RegExp(r'^_[^.]+\._(?:tcp|udp)\.').hasMatch(value)) return null;
  return value;
}

/// Build a raw mDNS PTR query datagram for a service type (`_snapmaker._tcp
/// .local`), used by the source-capture listener to prompt the responders.
/// Null when [serviceType] cannot be put on the wire as a question.
///
/// R-031: this used to take whatever string the catalogue held and encode it,
/// including the ones [normalizeMdnsServiceType] had already rejected — so a
/// spec with a typo made the app broadcast a malformed question to every
/// device on the network, once per scan. A DNS label is also at most 63
/// bytes and the name at most 255; a longer one produced a datagram no
/// responder could parse, which is a query that can only ever waste the
/// network's time.
List<int>? mdnsPtrQuery(String serviceType) {
  final normalised = normalizeMdnsServiceType(serviceType);
  if (normalised == null) return null;
  final labels = [
    for (final label in normalised.split('.'))
      if (label.isNotEmpty) utf8.encode(label),
  ];
  if (labels.any((l) => l.isEmpty || l.length > 63)) return null;
  // Every label carries a length byte, plus the root label's zero.
  if (labels.fold<int>(1, (n, l) => n + 1 + l.length) > 255) return null;
  final b = BytesBuilder();
  // Header: id 0, flags 0, qdcount 1, an/ns/ar 0.
  b.add(const [0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0]);
  for (final label in labels) {
    b.addByte(label.length);
    b.add(label);
  }
  b.addByte(0); // root label
  b.add(const [0, 12, 0, 1]); // QTYPE PTR, QCLASS IN
  return b.toBytes();
}

/// The first label of a service type as it appears on the wire (`_snapmaker`),
/// for a cheap substring test against a response datagram. Null when it is too
/// short to be a safe discriminator.
List<int>? mdnsFirstLabelBytes(String serviceType) {
  final first = serviceType.split('.').first;
  return first.length >= 3 ? utf8.encode(first) : null;
}

/// A per-device pictogram token worked out from the mDNS service types a device
/// advertises, for a category the shared spec match misses.
///
/// A printer that speaks only the legacy `_printer._tcp` (LPD) and
/// `_pdl-datastream._tcp` (JetDirect) types — an older Brother/HP laser with no
/// AirPrint — never matches the IPP spec, whose identification keys on
/// `_ipp._tcp`, so it would fall back to the router glyph. Keying the printer
/// pictogram off the service type instead draws it correctly regardless of the
/// match, the same way the Kasa/Ubiquiti transports set a device's glyph from
/// what it told us. Compared on the trimmed stem (no trailing dot, no `.local`)
/// so `_printer._tcp.local.` and `_printer._tcp` are the same entry.
///
/// A Dyson says which machine it is in its [instanceName]
/// (`<productType>_<serial>`), where one spec covers every shape they sell:
/// 475 (Pure Cool Link) and 438, with or without a letter suffix (the rest of
/// the TP line), are towers. The desk and Hot+Cool machines are not.
String? mdnsPictogram(
  Iterable<String> serviceTypes, {
  String instanceName = '',
}) {
  const printerTypes = {
    '_ipp._tcp',
    '_ipps._tcp',
    '_printer._tcp',
    '_pdl-datastream._tcp',
  };
  for (final raw in serviceTypes) {
    var t = raw.trim().toLowerCase();
    if (t.endsWith('.')) t = t.substring(0, t.length - 1);
    if (t.endsWith('.local')) t = t.substring(0, t.length - '.local'.length);
    if (printerTypes.contains(t)) return 'printer';
    if (t == '_dyson_mqtt._tcp' && _dysonTower.hasMatch(instanceName)) {
      return 'tower-air-purifier';
    }
  }
  return null;
}

final _dysonTower = RegExp(r'^(475|438)[a-z]?_', caseSensitive: false);

/// Where a scan gets the UDP probes the catalogue declares.
typedef UdpProbeSource = Future<List<UdpProbeDto>> Function();

/// Where a scan gets the catalogue's "ask the device its name" requests.
typedef SsdpNameQuerySource = Future<List<SsdpNameQueryDto>> Function();

/// GETs a small document off a device, or null when it gives none.
typedef DeviceDocumentFetcher = Future<String?> Function(Uri uri);

/// How long a device gets to hand over the document with its name in it.
const _nameFetchTimeout = Duration(seconds: 3);

/// How many devices one scan asks for a name. A bound on what a host spraying
/// SSDP replies can make this app connect to, far above any real network.
const _maxNameQueries = 64;

/// The production [DeviceDocumentFetcher].
///
/// Not the control client: this runs unasked during a scan, so it follows no
/// redirect (which could lead off the device), uses no proxy, and stops
/// reading at a size no identity document comes near.
Future<String?> fetchDeviceDocument(Uri uri) async {
  const maxBytes = 64 * 1024;
  final client = HttpClient()..findProxy = (_) => 'DIRECT';
  try {
    return await () async {
      final request = await client.getUrl(uri);
      request.followRedirects = false;
      final response = await request.close();
      if (response.statusCode != HttpStatus.ok) return null;
      final bytes = BytesBuilder(copy: false);
      await for (final chunk in response) {
        bytes.add(chunk);
        if (bytes.length > maxBytes) return null;
      }
      return utf8.decode(bytes.takeBytes(), allowMalformed: true);
    }().timeout(_nameFetchTimeout);
  } finally {
    client.close(force: true);
  }
}

/// The text at [path] (element names, root first) in an XML [document], or
/// null when it is not there, is blank, or the document is not XML.
@visibleForTesting
String? readDocumentName(String document, List<String> path) {
  if (path.isEmpty) return null;
  final XmlElement root;
  try {
    root = XmlDocument.parse(document).rootElement;
  } on FormatException {
    return null;
  }
  if (root.name.local != path.first) return null;
  XmlElement? node = root;
  for (final segment in path.skip(1)) {
    node = node?.childElements
        .where((e) => e.name.local == segment)
        .firstOrNull;
  }
  final name = node?.innerText.trim().replaceAll(RegExp(r'\s+'), ' ');
  return name == null || name.isEmpty ? null : name;
}

/// Reads a reply's `field:N` columns: the fields, or null when it is not of
/// that shape.
typedef UdpDelimitedFieldReader =
    Future<List<String>?> Function(List<int> datagram);

/// The dialect [readUdpIdentityFields] needs the Rust core's reading for.
const _delimitedDialect = 'field';

/// Reads a Wi-Fi LOY SPACE panel's framed dev_info reply into its identity
/// fields, or null when the datagram names no panel.
typedef UdpPopledFieldReader =
    Future<Map<String, String>?> Function(List<int> datagram);

/// The dialect of a popled panel's binary reply, read by the Rust core.
const _popledDialect = 'popled';

/// Reads a reply that is a struct of bytes into the fields a spec's `binary:`
/// keys name, or null when it is no kind the Rust core knows.
typedef UdpBinaryFieldReader =
    Future<Map<String, String>?> Function(List<int> datagram);

/// The dialect of such a reply, whose offsets a spec gives in prose.
const _binaryDialect = 'binary';

/// The specs whose `udp_broadcast` probe this file already sends by hand.
///
/// Each of these has a transport above that does more than send bytes and read
/// fields: a cipher over the datagram (Kasa), a bind on the vendor's own port
/// because the answer comes back broadcast (MikroTik), a TLV reply format the
/// spec states in prose (Ubiquiti, UniFi Protect), or a JSON reply that is also
/// the adoption handshake (iRobot), or a multicast exchange whose reply this
/// file already turns into a row with its own LAN protocol tag (Govee's scan
/// answered on a second port, Yeelight's `wifi_bulb` M-SEARCH on :1982). The
/// catalogue transport skips them so a device is not probed twice and, more to
/// the point, so a reply that the hand written parser reads fully is not also
/// half-read by the generic one.
///
/// Matched on the catalogue key, which is the spec's filename. A spec that is
/// renamed upstream falls out of this list and gets probed twice — harmless,
/// and a Rust test pins the names so it does not pass unnoticed.
bool _probesWithTheirOwnTransport(String specKey) {
  const handled = {
    'tplink-kasa-smart-plug.yaml',
    'mikrotik-routeros.yaml',
    'ubiquiti-unifi-device.yaml',
    'unifi-protect-camera.yaml',
    'irobot-roomba.yaml',
    'govee-rgbic-light.yaml',
    'yeelight-wifi.yaml',
    'yeelight-cube-lamp.yaml',
  };
  // Keys are asset paths in production (`assets/specs/<file>.yaml`) and bare
  // filenames in the Rust tests, so compare on the last segment.
  return handled.contains(specKey.split('/').last);
}

/// The dialects [readUdpIdentityFields] can read, one per case of its switch.
///
/// A probe whose stable keys are all in some other dialect (`header:`, which
/// belongs to announcements nothing here listens for) is not sent: no reply to
/// it could be identified.
const _readableIdentityDialects = {
  'payload',
  'csv',
  'json',
  'xml',
  'field',
  _popledDialect,
  _binaryDialect,
};

/// Read the identity fields a spec's `udp_broadcast.identity_mapping` names
/// out of one reply datagram.
///
/// The counterpart of the hand-written parsers below, for probes that have no
/// transport of their own: the spec says which dialect its reply speaks and
/// which field carries the MAC or the model, and this executes that rather
/// than another vendor function. Returns only the fields it could actually
/// read, so a caller can tell "this datagram identified nothing" — which is
/// how a stray packet on a vendor port is rejected instead of becoming a row.
///
/// `tlv:<field>` is not read here: a TLV reply needs the vendor's own tag
/// numbering, which the spec states in prose and not as data, so those probes
/// keep their hand-written parser (SPECS_TO_FIX.md S-22).
///
/// `field:N` reads [delimitedFields], which the caller got from the Rust core
/// because the dialect's escaping rule is protocol logic and this function
/// cannot wait for an answer. Null means the reply is not of that shape.
///
/// `popled:<name>` reads [popledFields] the same way: a LOY SPACE panel's
/// reply is a checksummed binary frame, read by the Rust core's frame layer.
/// So does `binary:<name>` read [binaryFields].
@visibleForTesting
Map<String, String> readUdpIdentityFields(
  List<int> payload,
  List<UdpIdentityFieldDto> fields, {
  List<String>? delimitedFields,
  Map<String, String>? popledFields,
  Map<String, String>? binaryFields,
}) {
  if (fields.isEmpty) return const {};
  String? text;
  String? asText() {
    // A reply is decoded at most once, and a binary one decodes to null rather
    // than to replacement characters that would then "parse".
    if (text != null) return text;
    try {
      return text = utf8.decode(payload);
    } on FormatException {
      return null;
    }
  }

  Object? json;
  var jsonTried = false;
  Object? asJson() {
    if (jsonTried) return json;
    jsonTried = true;
    final body = asText();
    if (body == null) return null;
    try {
      return json = jsonDecode(body);
    } on FormatException {
      return null;
    }
  }

  XmlElement? xml;
  var xmlTried = false;
  XmlElement? asXml() {
    if (xmlTried) return xml;
    xmlTried = true;
    final body = asText();
    if (body == null) return null;
    try {
      return xml = XmlDocument.parse(body).rootElement;
    } on FormatException {
      // Not XmlParserException: parse validates nesting and namespaces too,
      // and a mismatched tag (XmlTagException) or an undeclared prefix
      // (XmlNamespaceException) is a sibling of it, not a subclass. All
      // three implement FormatException. One escaping here would end the
      // caller's receive loop, and every later reply of the scan with it.
      return null;
    }
  }

  final out = <String, String>{};
  for (final field in fields) {
    final String? value;
    switch (field.dialect) {
      case 'payload':
        value = asText()?.trim();
      case 'csv':
        final body = asText();
        final column = int.tryParse(field.path);
        if (body == null || column == null) {
          value = null;
        } else {
          final columns = body.trim().split(',');
          value = column >= 0 && column < columns.length
              ? columns[column].trim()
              : null;
        }
      case 'json':
        Object? node = asJson();
        for (final segment in field.path.split('.')) {
          if (node is Map && node.containsKey(segment)) {
            node = node[segment];
          } else {
            node = null;
            break;
          }
        }
        value = switch (node) {
          String s => s,
          num n => '$n',
          bool b => '$b',
          _ => null,
        };
      case 'xml':
        value = asXml()?.getAttribute(field.path);
      case 'field':
        final index = int.tryParse(field.path);
        value =
            index != null &&
                delimitedFields != null &&
                index >= 0 &&
                index < delimitedFields.length
            ? delimitedFields[index].trim()
            : null;
      case 'popled':
        value = popledFields?[field.path]?.trim();
      case _binaryDialect:
        value = binaryFields?[field.path]?.trim();
      default:
        // An unknown or unexecutable dialect (`tlv:`) reads nothing rather
        // than guessing — a wrong MAC is worse than no MAC, because it is
        // what the device is remembered by.
        value = null;
    }
    if (value != null && value.isNotEmpty) out[field.name] = value;
  }
  return out;
}

/// Parse a Ubiquiti discovery reply (UDP 10001) into hostname / MAC / platform.
///
/// Header: version(1) command(1) length(2 BE); then TLVs, each type(1)
/// length(2 BE) value. Known types: 0x01 = MAC (6 bytes), 0x0b = hostname,
/// 0x0c = platform/model string ("UVC G4 Pro", "ES-10X", "UFP-UAP-B…"). Only a
/// v1 (`0x01`) reply is parsed; anything else yields nothing.
({String? hostname, String? mac, String? platform}) parseUbiquitiDiscovery(
  List<int> data,
) {
  String? hostname, mac, platform;
  if (data.length < 4 || data[0] != 0x01) {
    return (hostname: null, mac: null, platform: null);
  }
  var i = 4;
  while (i + 3 <= data.length) {
    final type = data[i];
    final len = (data[i + 1] << 8) | data[i + 2];
    i += 3;
    if (i + len > data.length) break;
    final value = data.sublist(i, i + len);
    switch (type) {
      case 0x01:
        if (len == 6) {
          mac = value.map((b) => b.toRadixString(16).padLeft(2, '0')).join(':');
        }
      case 0x0b:
        final h = String.fromCharCodes(value).trim();
        if (h.isNotEmpty) hostname = h;
      case 0x0c:
        final p = String.fromCharCodes(value).trim();
        if (p.isNotEmpty) platform = p;
    }
    i += len;
  }
  return (hostname: hostname, mac: mac, platform: platform);
}

/// A pictogram token for a Ubiquiti device from its platform string (the 0x0c
/// TLV): a camera, an NVR, a switch, an AP, a gateway, etc. Null for an unknown
/// platform, so the device falls back to the generic UniFi spec's glyph. The
/// spec itself documents this platform->pictogram map; it lives here because
/// the platform is only known at discovery, from the wire.
String? ubiquitiPictogram(String? platform) {
  if (platform == null) return null;
  final p = platform.toUpperCase();
  if (p.startsWith('UVC') || p.contains('CAMERA')) {
    return p.contains('DOORBELL') ? 'video-doorbell' : 'ip-camera';
  }
  if (p.startsWith('UNVR')) return 'nvr';
  if (p.startsWith('UNAS')) return 'nas';
  if (p.startsWith('USW') || p.startsWith('US-') || p.startsWith('ES')) {
    return 'network-switch';
  }
  if (p.startsWith('UXG') || p.startsWith('UGW') || p.startsWith('UDR')) {
    return 'router';
  }
  if (p.startsWith('UDM') || p.startsWith('UCK')) return 'cloud-key';
  if (p.contains('UAP') || p.startsWith('U6') || p.startsWith('U7')) {
    return 'wifi-ap';
  }
  return null;
}

/// Parse a MikroTik MNDP datagram (UDP 5678) into identity / MAC / board /
/// version. A 4-byte header, then TLVs each type(2 BE) length(2 BE) value.
/// Wireshark's dissector: 0x0001 = MAC (6B), 0x0005 = Identity, 0x0007 =
/// Version, 0x000c = Board (model, e.g. CRS328, RB4011).
({String? identity, String? mac, String? board, String? version}) parseMndp(
  List<int> data,
) {
  String? identity, mac, board, version;
  if (data.length < 8) {
    return (identity: null, mac: null, board: null, version: null);
  }
  var i = 4;
  while (i + 4 <= data.length) {
    final type = (data[i] << 8) | data[i + 1];
    final len = (data[i + 2] << 8) | data[i + 3];
    i += 4;
    if (i + len > data.length) break;
    final value = data.sublist(i, i + len);
    switch (type) {
      case 0x0001:
        if (len == 6) {
          mac = value.map((b) => b.toRadixString(16).padLeft(2, '0')).join(':');
        }
      case 0x0005:
        final s = String.fromCharCodes(value).trim();
        if (s.isNotEmpty) identity = s;
      case 0x0007:
        final s = String.fromCharCodes(value).trim();
        if (s.isNotEmpty) version = s;
      case 0x000c:
        final s = String.fromCharCodes(value).trim();
        if (s.isNotEmpty) board = s;
    }
    i += len;
  }
  return (identity: identity, mac: mac, board: board, version: version);
}

/// A pictogram token for a MikroTik device: RouterOS runs on routers and
/// switches alike, so a switch board (CRS/CSS/CSW) or a "switch"-named unit
/// gets `network-switch`; everything else defaults to `router`.
String mikrotikPictogram({String? board, String? identity}) {
  final s = '${board ?? ''} ${identity ?? ''}'.toUpperCase();
  if (s.contains('SWITCH') ||
      s.contains('CRS') ||
      s.contains('CSS') ||
      s.contains('CSW')) {
    return 'network-switch';
  }
  return 'router';
}

/// Parse a Wiz reply (UDP 38899). A Wiz bulb answers a JSON `getSystemConfig`
/// with `{"method":"getSystemConfig","result":{"mac":...,"moduleName":...,
/// "fwVersion":...}}`; a `getPilot` reply carries state but no mac. Returns the
/// identity fields (mac may be null), or null for anything that is not a Wiz
/// JSON reply.
({String? mac, String? moduleName, String? fwVersion})? parseWizReply(
  List<int> data,
) {
  Object? decoded;
  try {
    decoded = jsonDecode(utf8.decode(data));
  } catch (_) {
    return null;
  }
  if (decoded is! Map) return null;
  final method = decoded['method'];
  if (method != 'getSystemConfig' && method != 'getPilot') return null;
  final result = decoded['result'];
  if (result is! Map) return null;
  String? str(Object? v) =>
      v is String && v.trim().isNotEmpty ? v.trim() : null;
  return (
    mac: str(result['mac']),
    moduleName: str(result['moduleName']),
    fwVersion: str(result['fwVersion']),
  );
}

/// Parse a Yeelight discovery reply (multicast 239.255.255.250:1982). A
/// Yeelight bulb answers the `wifi_bulb` M-SEARCH with an HTTP-style response
/// carrying `id`, `model`, `name` and a `Location: yeelight://ip:port` header;
/// the SSDP header parser reads it. Null when the payload is not a Yeelight
/// reply (no `id` and no `yeelight://` location). `support` is the space
/// separated list of methods the unit answers, which is how a matrix-capable
/// cube is told from a bulb.
({String? id, String? model, String? name, String? location, String? support})?
parseYeelight(String payload) {
  final h = parseSsdpHeaders(payload);
  final location = h['location'];
  final id = h['id'];
  final isYeelight =
      (location != null && location.startsWith('yeelight://')) || id != null;
  if (!isYeelight) return null;
  return (
    id: id,
    model: h['model'],
    name: (h['name']?.isNotEmpty ?? false) ? h['name'] : null,
    location: location,
    support: h['support'],
  );
}

/// Parse a Govee LAN reply (received on UDP 4002 after a multicast scan to
/// 239.255.255.250:4001). A Govee device with LAN control enabled answers with
/// `{"msg":{"cmd":"scan","data":{"ip":...,"device":<mac>,"sku":<model>}}}`.
/// Null for anything that is not that shape.
({String? device, String? sku, String? ip})? parseGoveeReply(List<int> data) {
  Object? decoded;
  try {
    decoded = jsonDecode(utf8.decode(data));
  } catch (_) {
    return null;
  }
  if (decoded is! Map) return null;
  final msg = decoded['msg'];
  if (msg is! Map || msg['cmd'] != 'scan') return null;
  final d = msg['data'];
  if (d is! Map) return null;
  String? str(Object? v) =>
      v is String && v.trim().isNotEmpty ? v.trim() : null;
  final device = str(d['device']);
  if (device == null) return null;
  return (device: device, sku: str(d['sku']), ip: str(d['ip']));
}

/// Parse an iRobot Roomba/Braava discovery reply (UDP 5678, the port MNDP also
/// uses). A robot answers the `irobotmcs` probe with a JSON blob:
/// `{"hostname":"Roomba-<blid>","robotname":...,"ip":...,"mac":...,"sku":...}`.
/// The BLID (the MQTT username) is the substring after the first hyphen of
/// hostname. Null for a non-iRobot datagram (a binary MNDP beacon, our own
/// probe echo) — the JSON parse and the `Roomba-`/`iRobot-` hostname prefix are
/// the guard that keeps the two protocols sharing :5678 apart.
({String? hostname, String? robotname, String? blid, String? sku, String? mac})?
parseIrobotReply(List<int> data) {
  Object? decoded;
  try {
    decoded = jsonDecode(utf8.decode(data));
  } catch (_) {
    return null;
  }
  if (decoded is! Map) return null;
  final hostname = decoded['hostname'];
  if (hostname is! String ||
      !(hostname.startsWith('Roomba-') || hostname.startsWith('iRobot-'))) {
    return null;
  }
  String? str(Object? v) =>
      v is String && v.trim().isNotEmpty ? v.trim() : null;
  final hyphen = hostname.indexOf('-');
  return (
    hostname: hostname,
    robotname: str(decoded['robotname']),
    blid: hyphen >= 0 ? hostname.substring(hyphen + 1) : null,
    sku: str(decoded['sku']),
    mac: str(decoded['mac']),
  );
}

/// Parse a KNXnet/IP SEARCH_RESPONSE (multicast 224.0.23.12:3671). A KNX IP
/// router/interface answers a SEARCH_REQUEST with a device-information block
/// (DIB) carrying a friendly name, KNX individual address, serial and MAC.
/// Layout: 6-byte header (`06 10`, service type `02 02`, total length), an
/// 8-byte HPAI, then the 54-byte DIB_DEVICE_INFO. Null for anything that is not
/// a well-formed SEARCH_RESPONSE.
({String? name, String? individualAddress, String? serial, String? mac})?
parseKnxSearchResponse(List<int> d) {
  const dib = 14; // 6-byte header + 8-byte HPAI
  if (d.length < dib + 54 || d[0] != 0x06 || d[1] != 0x10) return null;
  if (d[2] != 0x02 || d[3] != 0x02) return null; // SEARCH_RESPONSE
  if (d[dib] < 54 || d[dib + 1] != 0x01) return null; // DIB_DEVICE_INFO
  // Individual address: area(4b).line(4b).device(8b).
  final ia = d[dib + 4];
  final individual = '${ia >> 4}.${ia & 0x0f}.${d[dib + 5]}';
  String hexJoin(Iterable<int> bytes, String sep) =>
      bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join(sep);
  final serial = hexJoin(d.sublist(dib + 8, dib + 14), '');
  final mac = hexJoin(d.sublist(dib + 18, dib + 24), ':');
  final nameBytes = d.sublist(dib + 24, dib + 54);
  final nul = nameBytes.indexOf(0);
  final name = String.fromCharCodes(
    nul >= 0 ? nameBytes.sublist(0, nul) : nameBytes,
  ).trim();
  return (
    name: name.isEmpty ? null : name,
    individualAddress: individual,
    serial: serial,
    mac: mac,
  );
}

/// Whether [haystack] contains the contiguous byte sequence [needle].
bool containsBytes(List<int> haystack, List<int> needle) {
  if (needle.isEmpty || needle.length > haystack.length) return false;
  outer:
  for (var i = 0; i <= haystack.length - needle.length; i++) {
    for (var j = 0; j < needle.length; j++) {
      if (haystack[i + j] != needle[j]) continue outer;
    }
    return true;
  }
  return false;
}

/// A device-reported address (a Roomba/Tuya/Govee `ip`, an SSDP `LOCATION`
/// host) is not trusted as the control host verbatim (R-024).
///
/// Always rejects anything that is not an IPv4 literal — a hostname in a
/// `LOCATION`, most of all, since a name lets a hostile responder redirect the
/// control path off the segment through DNS. When [requireLan] is set (the
/// active-probe transports, whose reply carries a stored credential to a host
/// this then opens a session to) it additionally rejects a public address, so
/// the value must be RFC1918, link-local or loopback. The SSDP path passes
/// `requireLan: false`: a UPnP `LOCATION` legitimately names any IP literal and
/// the path/port beside it are kept regardless.
///
/// On any rejection the caller falls back to [source], the address the datagram
/// actually came from. A disagreement between the two is logged. Where the
/// transport does not expose the sender — an mDNS TXT read through the package
/// client ([addressFromTxt]) — [source] describes where the claim was read
/// instead, there is nothing to fall back to, and nothing to compare.
///
/// Returns the reported value when it is trustworthy, else null.
String? trustedSelfReportedHost(
  String? reported,
  String source, {
  bool requireLan = true,
}) {
  if (reported == null || reported.isEmpty) return null;
  final addr = InternetAddress.tryParse(reported);
  if (addr == null || addr.type != InternetAddressType.IPv4) {
    Log.net.debug(
      'ignoring non-IPv4 self-reported host "$reported" (source $source)',
    );
    return null;
  }
  if (requireLan &&
      !addr.isLoopback &&
      !addr.isLinkLocal &&
      !isPrivateIpv4(reported)) {
    Log.net.debug(
      'ignoring off-LAN self-reported host "$reported" (source $source)',
    );
    return null;
  }
  if (reported != source && InternetAddress.tryParse(source) != null) {
    Log.net.debug(
      'self-reported host "$reported" differs from datagram source $source',
    );
  }
  return reported;
}

/// What a parse of an mDNS response datagram found, for the source-capture
/// backstop's reflector guard (R-026).
class MdnsResponseSummary {
  /// The owner name of every resource record, lowercased and without the
  /// trailing dot (`hue bridge._hue._tcp.local`).
  final List<String> ownerNames;

  /// Whether any record is an A (type 1) or AAAA (type 28). A responder that
  /// published its own address does not need the source-address rescue, and a
  /// reflector/sleep-proxy re-sending a normal device's response always carries
  /// one — so this is the signal that a source-captured row would be a phantom.
  final bool hasAddressRecord;

  const MdnsResponseSummary({
    required this.ownerNames,
    required this.hasAddressRecord,
  });
}

/// Decode a DNS name at [start] in [data], following compression pointers.
/// Returns the lowercased dotted name and the offset just past the name in the
/// message (past the pointer, when one was followed), or null when malformed.
(String, int)? _readDnsName(List<int> data, int start) {
  final labels = <String>[];
  var offset = start;
  int? afterPointer;
  var hops = 0;
  while (true) {
    if (offset >= data.length) return null;
    final len = data[offset];
    if (len == 0) {
      offset += 1;
      break;
    }
    if (len & 0xc0 == 0xc0) {
      if (offset + 1 >= data.length) return null;
      final pointer = ((len & 0x3f) << 8) | data[offset + 1];
      afterPointer ??= offset + 2;
      offset = pointer;
      if (++hops > 128) return null; // a pointer loop
      continue;
    }
    if (offset + 1 + len > data.length) return null;
    labels.add(
      String.fromCharCodes(data.sublist(offset + 1, offset + 1 + len)),
    );
    offset += 1 + len;
  }
  return (labels.join('.').toLowerCase(), afterPointer ?? offset);
}

/// Parse an mDNS RESPONSE datagram into a [MdnsResponseSummary], or null when
/// it is not a well-formed response (the QR bit is clear, or the message is
/// truncated). Walks the question section to reach the resource records, then
/// records each RR's owner name and notes whether any is an address record.
MdnsResponseSummary? parseMdnsResponse(List<int> data) {
  if (data.length < 12) return null;
  if (data[2] & 0x80 == 0) return null; // not a response
  final qdcount = (data[4] << 8) | data[5];
  final ancount = (data[6] << 8) | data[7];
  final nscount = (data[8] << 8) | data[9];
  final arcount = (data[10] << 8) | data[11];
  var offset = 12;
  for (var i = 0; i < qdcount; i++) {
    final name = _readDnsName(data, offset);
    if (name == null) return null;
    offset = name.$2 + 4; // QTYPE + QCLASS
    if (offset > data.length) return null;
  }
  final owners = <String>[];
  var hasAddress = false;
  final records = ancount + nscount + arcount;
  for (var i = 0; i < records; i++) {
    final name = _readDnsName(data, offset);
    if (name == null) break;
    offset = name.$2;
    if (offset + 10 > data.length) break;
    final type = (data[offset] << 8) | data[offset + 1];
    final rdlength = (data[offset + 8] << 8) | data[offset + 9];
    offset += 10 + rdlength;
    owners.add(name.$1);
    if (type == 1 || type == 28) hasAddress = true;
    if (offset > data.length) break;
  }
  return MdnsResponseSummary(ownerNames: owners, hasAddressRecord: hasAddress);
}

/// What one discovery transport managed to do in a scan window.
///
/// More than a bool because "the socket opened", "anything came back" and "the
/// OS refused to send" are different facts, and only together do they tell a
/// quiet network apart from a blocked one apart from a missing one.
enum TransportOutcome {
  /// Never got off the ground: the client or socket failed to start for a
  /// reason that is not the local-network gate — no interface, no route.
  failed,

  /// Started, but never actually probed and so proves nothing: a passive
  /// listener whose bind was refused, or a transport with no work to do (no
  /// service types to ask for). Excluded from the "is anything wrong" verdict
  /// so a listen-only transport that could not bind cannot make an otherwise
  /// fine scan look unavailable.
  skipped,

  /// A send failed with EHOSTUNREACH on Apple — the fingerprint of a denied or
  /// still-pending Local Network permission. Distinct from [failed] because it
  /// points the user at Settings rather than at their network.
  denied,

  /// Started, and nothing at all arrived — not a device, not a stray packet.
  silent,

  /// Started and heard something, whether or not it became a device. A reply
  /// we could not parse still proves traffic reaches us.
  heard,
}

/// Decide what a finished scan means, or null when it means nothing is wrong.
///
/// Pure, so the rule can be tested without sockets, a network, or a platform.
///
/// The distinction that matters is between a network with nothing on it and a
/// network whose replies are dropped before they reach us. On iOS and macOS a
/// denied (or still-prompting) local-network permission sometimes shows itself
/// directly — a send fails with EHOSTUNREACH and the transport reports
/// [TransportOutcome.denied], which wins outright — but often it is
/// indistinguishable from an empty network, both being plain silence. So a
/// `denied` outcome names the permission with confidence, while silence on
/// Apple only offers it as a possibility and points at Settings. Silence
/// anywhere else is just an empty network and gets the ordinary empty state —
/// Android's multicast filtering is handled by holding a multicast lock, not by
/// guessing after the fact.
///
/// Deliberately not keyed off how many devices were found: a network can carry
/// plenty of mDNS traffic and no device we have a spec for, and calling that a
/// permission problem would be a confident lie in the other direction.
UserFacingException? scanFailureFor({
  required List<TransportOutcome> outcomes,
  required bool isApplePlatform,
}) {
  // A transport that actually observed EHOSTUNREACH is proof, not a guess: the
  // OS refused to send, which on Apple is the local-network gate. It wins over
  // everything else, because it is the one signal that does not have to infer
  // a denial from silence (F-001).
  if (outcomes.contains(TransportOutcome.denied)) {
    return const LocalNetworkDeniedException();
  }
  // Skipped transports never probed, so they cannot vote on what the scan
  // means; reason only over the ones that tried.
  final probed = outcomes.where((o) => o != TransportOutcome.skipped).toList();
  if (probed.isEmpty) return null;
  if (probed.every((o) => o == TransportOutcome.failed)) {
    // Every transport that tried failed to even send: a real, platform-
    // independent failure — no interface, no route, no network.
    return const NetworkUnavailableException();
  }
  if (probed.any((o) => o == TransportOutcome.heard)) return null;
  // All silence (with perhaps a failed transport or two, but not all failed).
  // On Apple that is where a denied permission hides; elsewhere it is just an
  // empty network (Android takes a multicast lock rather than guessing).
  return isApplePlatform ? const LocalNetworkDeniedException() : null;
}

/// Coalesces sightings so a device answering on several service types, or on
/// both mDNS and SSDP, is one row rather than four.
///
/// Mirrors `ScanResultCoalescer` on the BLE side, including its contract:
/// returns the merged device when something about it changed, and null when
/// this sighting added nothing.
class NetworkScanCoalescer {
  final Map<String, NetworkDevice> _seen = {};

  int get deviceCount => _seen.length;

  NetworkDevice? next(NetworkDevice sighting) {
    final previous = _seen[sighting.host];
    final merged = previous == null ? sighting : previous.mergedWith(sighting);
    // Store first, always. `hasSameIdentity` decides whether the ROW needs
    // redrawing; it deliberately ignores `sources` and `server`, which are not
    // identity. Returning early without storing threw those away permanently:
    // a host already known over mDNS that then answered SSDP kept showing
    // "mDNS" forever, because the merge carrying the second source was
    // discarded rather than remembered.
    final unchanged = previous != null && previous.hasSameIdentity(merged);
    _seen[sighting.host] = merged;
    return unchanged ? null : merged;
  }
}

/// Real local-network discovery: DNS-SD over mDNS, plus SSDP.
///
/// Both are run because they do not overlap. Modern local-first hardware
/// announces itself over mDNS and nothing else; Wemo and older Hue bridges are
/// SSDP-only. Running one would silently miss half the catalogue.
class RealNetworkScanService implements NetworkScanService {
  /// Held for the duration of a scan so Android's Wi-Fi driver stops filtering
  /// the multicast replies both transports depend on. Injectable so a test can
  /// assert the scan takes it and gives it back.
  final MulticastLock multicastLock;

  /// The spec codec, used only for the Kasa XOR cipher on the discovery
  /// datagram. Optional: without it the Kasa broadcast transport is skipped
  /// (mDNS and SSDP are unaffected), which is what the socket-level tests that
  /// construct this service directly rely on. Production wires the real codec
  /// through `networkScanServiceProvider`.
  final SpecCodec? codec;

  /// How discovery enumerates network interfaces, to pick the Wi-Fi/LAN one
  /// and to hand [MDnsClient] a filtered list rather than every tunnel and the
  /// cellular interface (F-014, F-049). Injectable so the selection is provable
  /// in host tests with fabricated interfaces; defaults to `NetworkInterface
  /// .list`.
  final InterfaceLister interfaceLister;

  /// Where the scan gets the UDP probes the catalogue declares.
  ///
  /// Injected rather than read from a provider so the socket-level suites can
  /// hand this service a probe list without standing up the native catalogue,
  /// and so a scan with no catalogue loaded yet runs its other transports
  /// unchanged. Null means the catalogue-driven transport is skipped.
  final UdpProbeSource? probeSource;

  /// Where the scan gets the requests that turn an SSDP reply into a name.
  /// Injected for [probeSource]'s reasons. Null asks nobody.
  final SsdpNameQuerySource? nameQuerySource;

  /// Fetches what [nameQuerySource] asks for.
  final DeviceDocumentFetcher documentFetcher;

  /// Names heard on earlier scans. Null remembers nothing.
  final NetworkNameCache? nameCache;

  /// Reads the `field:N` identity dialect. The Rust core's parser in production
  /// (network_scan_provider.dart); injected rather than taken from [codec]
  /// because handing this service a codec also turns on the Kasa broadcast, and
  /// a socket-level suite wanting one has no business wanting the other. Null
  /// means replies in that dialect identify nothing.
  final UdpDelimitedFieldReader? delimitedFieldReader;

  /// Reads the `popled` identity dialect: the Rust core's frame reader in
  /// production, injected for [delimitedFieldReader]'s reason. Null means a
  /// panel's reply identifies nothing.
  final UdpPopledFieldReader? popledFieldReader;

  /// Reads the replies whose identity is in the `binary` dialect.
  final UdpBinaryFieldReader? binaryFieldReader;

  /// Binds every UDP socket this service opens. Injectable so a test can hand
  /// out a socket that behaves like a REFUSED one — a send that returns 0 and
  /// delivers its SocketException on the stream a microtask later, closing the
  /// socket — which is what dart:io does and what five commits on this repo
  /// assumed it did not. The default is the real bind.
  final DatagramBinder binder;

  /// Whether a refused send is read the way Apple's Local Network gate makes
  /// it read. Injectable so the `denied` verdict is testable on the Linux CI
  /// host, not only on a Mac; the default is the platform.
  final bool isApplePlatform;

  RealNetworkScanService({
    MulticastLock? multicastLock,
    this.codec,
    this.probeSource,
    this.nameQuerySource,
    this.documentFetcher = fetchDeviceDocument,
    this.nameCache,
    this.delimitedFieldReader,
    this.popledFieldReader,
    this.binaryFieldReader,
    InterfaceLister? interfaceLister,
    DatagramBinder? binder,
    bool? isApplePlatform,
  }) : multicastLock = multicastLock ?? MulticastLock(),
       interfaceLister = interfaceLister ?? NetworkInterface.list,
       binder = binder ?? bindDatagramSocket,
       isApplePlatform =
           isApplePlatform ?? (Platform.isIOS || Platform.isMacOS);

  /// The scan currently entitled to the lock, or null between scans.
  ///
  /// Only ever compared by identity — a finishing scan checks whether it is
  /// still this one before releasing anything shared.
  _ScanSession? _session;

  /// Every scan still running on this instance, newest last.
  ///
  /// `networkScanServiceProvider` hands out ONE instance and two callers use
  /// it — the Wi-Fi tab and the adoption flow's provisioning verifier — so a
  /// second scan can start while the first is still in its post-enumeration
  /// wait. [_session] tracks only the newest, which is right for the
  /// multicast lock (one platform-wide flag, last taker releases it) but
  /// wrong for stopping: `stopScan()` ended the newest and left the older one
  /// holding its sockets, so the ports it had bound stayed bound — on Android
  /// the exclusive binds that makes the NEXT scan fail outright.
  final Set<_ScanSession> _live = {};

  @override
  Stream<NetworkDevice> scan({
    Duration timeout = const Duration(seconds: 8),
    List<String> extraSearchTargets = const [],
    List<String> extraMdnsServiceTypes = const [],
  }) {
    final controller = StreamController<NetworkDevice>();
    final coalescer = NetworkScanCoalescer();
    // Everything a scan has to be able to stop lives on the session, not on
    // the service. It used to live here, and one instance is shared through
    // `networkScanServiceProvider`: cancel a scan and start another, and the
    // first is still parked in _runMdns's post-enumeration delay (four seconds
    // at the default timeout). When it comes back its `finally` tore down
    // whatever it found on the fields — the *second* scan's mDNS client and
    // SSDP socket, its stopped flag, and the multicast lock it had just taken.
    // That scan then reported silent/silent, which on iOS and macOS is
    // rendered as "Local Network access is off" to a user whose permission was
    // never the problem.
    final session = _ScanSession();
    _session = session;
    _live.add(session);

    void emit(NetworkDevice device) {
      if (controller.isClosed) return;
      final changed = coalescer.next(device);
      if (changed == null) return;
      controller.add(changed);
      _rememberName(session, changed);
    }

    final elapsed = Stopwatch()..start();
    () async {
      try {
        // Before either transport starts, and released in the finally below:
        // without it Android delivers neither mDNS nor SSDP replies, so taking
        // it after the queries go out would be too late for the answers.
        await multicastLock.acquire();
        // Pick the Wi-Fi/LAN interface's address ONCE, so every multicast
        // sender can be pointed at it (IP_MULTICAST_IF) instead of following
        // whatever the OS has made primary — which on an internet-less Wi-Fi
        // iOS makes cellular (F-014). Null when none can be found, in which
        // case the senders leave the choice to the OS, as before.
        session.multicastInterfaceV4 =
            await primaryLanIpv4(lister: interfaceLister).catchError((
              Object e,
            ) {
              Log.net.debug('interface enumeration failed: $e');
              return null;
            });
        session.ownAddresses = await localAddresses(
          lister: interfaceLister,
        ).catchError((Object e) => <String>{});
        // A denial is only real when a transport observed EHOSTUNREACH; any
        // other throw is a plain failure. Shared so every transport maps its
        // error the same way (F-001).
        final apple = isApplePlatform;
        TransportOutcome onError(String name, Object e) {
          if (isLocalNetworkDenied(e, isApplePlatform: apple)) {
            Log.net.warning(
              '$name discovery denied: local network blocked (EHOSTUNREACH)',
              error: e,
            );
            return TransportOutcome.denied;
          }
          Log.net.warning('$name discovery failed', error: e);
          return TransportOutcome.failed;
        }

        // Both halves run concurrently and are allowed to fail independently:
        // a platform that blocks one (iOS multicast entitlements, a network
        // with IGMP snooping) should still return what the other found.
        final codec = this.codec;
        final outcomes = await Future.wait([
          _runMdns(
            session,
            emit,
            timeout,
            extraMdnsServiceTypes,
          ).catchError((Object e) => onError('mDNS', e)),
          // A raw-socket backstop for devices that advertise a catalogue mDNS
          // type but publish no resolvable SRV/A (a Snapmaker U1): emits them at
          // the response's source IP. Best-effort — a bind clash is `skipped`.
          _runMdnsSourceCapture(
            session,
            emit,
            timeout,
            extraMdnsServiceTypes,
          ).catchError((Object e) {
            Log.net.debug('mDNS source-capture failed: $e');
            return TransportOutcome.skipped;
          }),
          _runSsdp(
            session,
            emit,
            timeout,
            extraSearchTargets,
          ).catchError((Object e) => onError('SSDP', e)),
          _runLifx(
            session,
            emit,
            timeout,
          ).catchError((Object e) => onError('LIFX', e)),
          // Ubiquiti/UniFi devices answer only their own UDP 10001 probe — no
          // mDNS, no SSDP — so a whole fleet of cameras/APs/switches is silent
          // without this.
          _runUbiquiti(
            session,
            emit,
            timeout,
          ).catchError((Object e) => onError('Ubiquiti', e)),
          // MikroTik RouterOS answers only MNDP on UDP 5678 (no mDNS/SSDP).
          _runMikrotik(
            session,
            emit,
            timeout,
            codec,
          ).catchError((Object e) => onError('MikroTik', e)),
          // The Kasa transport, when a codec is wired to run the cipher. Its
          // outcome joins the others, so a granted local-network permission
          // heard over broadcast counts the same as one heard over multicast.
          if (codec != null)
            _runKasa(
              session,
              emit,
              timeout,
              codec,
            ).catchError((Object e) => onError('Kasa', e)),
          // Tuya-based devices beacon on UDP 6666/6667 and nothing else on the
          // LAN; the 6667 datagram's cipher runs in the codec, so this joins
          // Kasa behind the codec gate.
          if (codec != null)
            _runTuya(
              session,
              emit,
              timeout,
              codec,
            ).catchError((Object e) => onError('Tuya', e)),
          // Vendor light protocols that answer only their own UDP probe, each
          // deaf to mDNS/SSDP: Wiz (38899), Yeelight (multicast 1982), Govee
          // LAN (4001/4002). iRobot has a transport of its own, below.
          _runWiz(
            session,
            emit,
            timeout,
          ).catchError((Object e) => onError('Wiz', e)),
          _runYeelight(
            session,
            emit,
            timeout,
          ).catchError((Object e) => onError('Yeelight', e)),
          _runGovee(
            session,
            emit,
            timeout,
          ).catchError((Object e) => onError('Govee', e)),
          // KNXnet/IP building-automation gateways (multicast 224.0.23.12:3671).
          _runKnx(
            session,
            emit,
            timeout,
          ).catchError((Object e) => onError('KNX', e)),
          // The Roomba transport, on the same terms as Kasa: a broadcast probe
          // whose answer is itself the identification, so its outcome joins
          // the others.
          if (codec != null)
            _runRoomba(
              session,
              emit,
              timeout,
              codec,
            ).catchError((Object e) => onError('Roomba', e)),
          // Everything else the catalogue declares a broadcast probe for. The
          // transports above are the ones with a reply format this file parses
          // by hand; this one sends what the specs say and reads the replies
          // the way the specs say, so a new device of that shape needs no code
          // here at all.
          _runCatalogueProbes(
            session,
            emit,
            timeout,
          ).catchError((Object e) => onError('catalogue probes', e)),
        ]);

        final failure = scanFailureFor(
          outcomes: outcomes,
          isApplePlatform: isApplePlatform,
        );
        if (failure != null) controller.addError(failure);
        // What a reader needs when a scan comes back empty, which is the only
        // time this line gets read. "0 devices" alone cannot tell an empty
        // network from one whose replies never reach us — the outcome tally
        // is exactly that distinction, and the elapsed time says whether the
        // window ran or something bailed early.
        int count(TransportOutcome o) => outcomes.where((x) => x == o).length;
        final heard = count(TransportOutcome.heard);
        final failed = count(TransportOutcome.failed);
        Log.net.info(
          'network scan finished in ${formatElapsed(elapsed.elapsed)}: '
          '${logFields({'devices': coalescer.deviceCount, 'transports': outcomes.length, 'heard': heard, 'silent': count(TransportOutcome.silent), 'denied': count(TransportOutcome.denied), 'skipped': count(TransportOutcome.skipped), 'failed': failed})}',
        );
      } catch (e, st) {
        if (!controller.isClosed) controller.addError(e, st);
      } finally {
        await _end(session);
        if (!controller.isClosed) await controller.close();
      }
    }();

    controller.onCancel = () => _end(session);
    return controller.stream;
  }

  /// File a name heard this scan under what identifies its device.
  void _rememberName(_ScanSession session, NetworkDevice device) {
    if (device.name.isEmpty || device.nameSource == NetworkNameSource.cached) {
      return;
    }
    for (final key in session.nameKeys[device.host] ?? const <String>{}) {
      unawaited(
        nameCache?.remember(key, device.name).catchError((Object e) {
          Log.net.debug('could not remember a device name: $e');
        }),
      );
    }
  }

  /// Enumerate service types, then resolve each instance.
  ///
  /// Reports [TransportOutcome.heard] as soon as one record arrives, from
  /// either the enumeration or any resolution — the question the caller is
  /// asking is whether multicast reaches this app at all, and one record
  /// answers it. Records that resolve to nothing usable still count.
  Future<TransportOutcome> _runMdns(
    _ScanSession session,
    void Function(NetworkDevice) emit,
    Duration timeout,
    List<String> extraServiceTypes,
  ) async {
    // The default factory is `RawDatagramSocket.bind`, which start() calls with
    // `reusePort: true` — a bind Android's bionic libc rejects with a
    // SocketException, so the whole mDNS half used to throw there and be lost
    // while SSDP/LIFX/Kasa (no reusePort) kept working. bindDatagramSocket tries
    // reusePort and falls back without it, so mDNS binds on Android too; the
    // multicast group join start() does after the bind is unchanged.
    // Sockets the factory below binds, tracked so a throw from start() can
    // close them: the package's own stop() is a no-op before it finished
    // starting, so it leaks whatever it bound before a joinMulticast threw
    // (F-049).
    final boundSockets = <RawDatagramSocket>[];
    // A stream error on the :5353 socket — a send that failed with
    // EHOSTUNREACH on a denied Local Network, most of all — is routed here
    // rather than into the zone (F-013). The transport races it against the
    // enumeration and ends at once on the error instead of timing the whole
    // budget out with a socket dart:io has already closed underneath it.
    final streamError = Completer<Object>();
    void recordStreamError(Object e, [StackTrace? st]) {
      Log.net.warning('mDNS stream error on :$_mdnsPort', error: e);
      if (!streamError.isCompleted) streamError.complete(e);
    }

    final client = MDnsClient(
      rawDatagramSocketFactory:
          (
            dynamic host,
            int port, {
            bool reuseAddress = true,
            bool reusePort = false,
            int ttl = 1,
          }) async {
            final socket = await binder(
              host,
              port,
              reuseAddress: reuseAddress,
              reusePort: reusePort,
              ttl: ttl,
            );
            // F-014, the egress half. `interfacesFactory` below fixes which
            // interfaces the package JOINS on, but package:multicast_dns sets
            // IP_MULTICAST_IF only for IPv6, so an IPv4 query still leaves
            // over whatever the OS calls primary — `pdp_ip0` on an iPhone
            // whose Wi-Fi has no internet. Every other transport here pins
            // the interface the same way; mDNS, the one that finds the most,
            // was the one still sending over cellular.
            if (socket.address.type == InternetAddressType.IPv4) {
              _setMulticastInterface(socket, session);
            }
            boundSockets.add(socket);
            return socket;
          },
    );
    try {
      // Hand start() only the Wi-Fi/LAN interfaces (loopback kept, so a
      // single-host test rig's responder still loops back): joining the mDNS
      // group on a cellular/VPN/link-local interface can be refused by the OS,
      // and the package joins with no per-interface error isolation, so one
      // failing join throws out of start() and takes the whole transport down
      // (F-049). onError installs the stream-error route (F-013).
      await client.start(
        interfacesFactory: (type) =>
            lanInterfaces(type, lister: interfaceLister, includeLoopback: true),
        onError: recordStreamError,
      );
    } catch (e) {
      for (final socket in boundSockets) {
        try {
          socket.close();
        } catch (_) {}
      }
      Log.net.warning('mDNS start failed', error: e);
      return isLocalNetworkDenied(e, isApplePlatform: isApplePlatform)
          ? TransportOutcome.denied
          : TransportOutcome.failed;
    }
    session.mdns = client;
    // R-027 for this transport. A stopScan() that lands while start() is
    // binding and joining finds `session.mdns` still null, so it stops
    // nothing; every UDP transport asks stoppedDuringBind right after its
    // bind, and this was the one that did not — the lookup below then ran
    // out its full phase on a quiet link with :5353 held, which on Android's
    // exclusive binds is the NEXT scan's mDNS failing to bind.
    if (session.stopped) {
      client.stop();
      session.mdns = null;
      return TransportOutcome.skipped;
    }
    var heard = false;
    // A direct-query resolution can be the only thing that hears anything (its
    // service type is deaf to the meta-query), so it has to be able to flip
    // `heard` too — otherwise a scan that found a device only that way would
    // still report `silent`, and on Apple that silence is rendered as a
    // local-network permission denial next to a device that was, in fact,
    // found.
    void markHeard() => heard = true;
    final resolving = <String>{};
    // `timeout` is the budget for the whole mDNS half, split between its two
    // phases: enumerate the link's service types, then resolve the instances
    // behind them. Both used to be given the full `timeout` and run back to
    // back, so an 8-second scan took twelve — the enumeration ran its window
    // out (it only closes early if every responder falls silent), and the
    // grace period for the resolutions was added on top of it.
    final phase = timeout ~/ 2;
    // `Stream.timeout` is an INACTIVITY timeout: every event resets it. On a
    // link where responders keep answering the meta-query inside the window —
    // which is what a busy network looks like — it never fires, the enumeration
    // never closes, `Future.wait` below never completes, and the scan stream
    // stays open forever with the spinner up and the button disabled. The
    // SSDP half has always had an absolute deadline for this reason; this one
    // did not, and the phase comment above claimed a budget it was not
    // keeping. Keep both: inactivity ends a quiet scan early, the deadline
    // bounds a chatty one.
    final deadline = DateTime.now().add(phase);
    try {
      final enumeration = () async {
        // Ask for the catalogue's known service types by name, not only through
        // the `_services._dns-sd._udp.local` meta-query below. The meta-query
        // only surfaces a type whose responder answers that enumeration; a device
        // that answers a direct PTR for its own `_vendor._tcp` but is deaf to the
        // meta-query — or whose meta-query answer is lost, or lands after this
        // half's budget — is otherwise never resolved even though its exact type
        // is in a spec we hold. This is the mDNS twin of the SSDP extra search
        // targets (a Roku is deaf to `ssdp:all` and answers only its own ST); a
        // Snapmaker U1 is the case that motivated it, advertising `_snapmaker._tcp`
        // from an embedded responder the meta-query never drew out. Fired off
        // alongside the enumeration and deduped against it by `resolving`.
        for (final raw in extraServiceTypes) {
          final serviceType = normalizeMdnsServiceType(raw);
          if (serviceType == null || !resolving.add(serviceType)) continue;
          unawaited(
            _resolveServiceType(
              session,
              client,
              serviceType,
              emit,
              phase,
              onHeard: markHeard,
            ).catchError((Object e) {
              Log.net.debug('mDNS direct resolve failed for $serviceType: $e');
            }),
          );
        }
        await for (final PtrResourceRecord type
            in client
                .lookup<PtrResourceRecord>(
                  ResourceRecordQuery.serverPointer(_serviceEnumerationQuery),
                  // lookup() has its own internal 5 s default that closes the
                  // stream regardless of the .timeout below; pass the real
                  // budget or a long scan is silently capped at 5 s.
                  timeout: phase,
                )
                .timeout(phase, onTimeout: (sink) => sink.close())) {
          heard = true;
          if (session.stopped || DateTime.now().isAfter(deadline)) break;
          // Once per type, not once per announcement. The meta-query is answered
          // by every responder on the link, so a common type like _http._tcp
          // arrives once per device; without this each arrival started another
          // full resolution of the same type, and multicast_dns fans every
          // incoming record to every pending lookup — so D duplicates cost D
          // queries and D^2 record deliveries.
          if (!resolving.add(type.domainName)) continue;
          // Fire the per-type resolution off rather than awaiting it: a slow or
          // unanswered service type must not hold up every other one.
          unawaited(
            _resolveServiceType(
              session,
              client,
              type.domainName,
              emit,
              phase,
              onHeard: markHeard,
            ).catchError((Object e) {
              Log.net.debug('mDNS resolve failed for ${type.domainName}: $e');
            }),
          );
        }
        // Give the fired-off resolutions the other half of the window — but wake
        // early if the scan is stopped.
        //
        // Unconditionally sleeping here made `stopScan()` a lie: the transports
        // shut down at once, but this half stayed parked, so `Future.wait` below
        // did not complete and the app-facing stream did not CLOSE for up to half
        // the scan window (thirty seconds at a one-minute timeout). A caller that
        // waits for the stream to end before re-enabling its button — which is
        // what "stop scanning" looks like from the UI — waits that long for a
        // scan that already stopped.
        await session.sleepUnlessStopped(phase);
        // No separate "heard during resolve" state: a resolution only ever
        // starts after the enumeration loop has already received a record, so
        // `heard` is necessarily true by then.
        return heard;
      }();
      // ...and raced against the stop as well: `lookup` checks the flag
      // only per received record, so on a quiet link a stop during the
      // enumeration phase was not seen until the phase timed out.
      final result = await Future.any<Object?>([
        enumeration,
        streamError.future,
        session.whenStopped.then((_) => heard),
      ]);
      if (result is bool) {
        return result ? TransportOutcome.heard : TransportOutcome.silent;
      }
      // A stream error won the race. If records already arrived, traffic
      // reaches us and this is not a denial; otherwise EHOSTUNREACH on Apple
      // is the local-network gate (F-013/F-001).
      if (heard) return TransportOutcome.heard;
      return isLocalNetworkDenied(result!, isApplePlatform: isApplePlatform)
          ? TransportOutcome.denied
          : TransportOutcome.failed;
    } finally {
      client.stop();
      session.mdns = null;
    }
  }

  /// Emit a device at the SOURCE address of any mDNS RESPONSE advertising a
  /// catalogue service type. Backstops [_runMdns]: a device can advertise its
  /// service type yet publish no resolvable SRV/A record — a Snapmaker U1
  /// answers no A query for its own hostname, so PTR->SRV->A never yields an
  /// address, yet the response came FROM the device and that source IS the
  /// address. The coalescer merges by host and [NetworkDevice.mergedWith]
  /// prefers a resolved row's name and SRV port, so this never degrades a
  /// normally-resolved device; it only rescues the ones the normal path drops.
  ///
  /// Binds :5353 with reusePort ONLY (no exclusive fallback): on a host that
  /// lacks reusePort (Android) it skips cleanly rather than stealing the port
  /// from [MDnsClient], whose bind must win. So this is a Linux/desktop/iOS
  /// backstop; where it cannot co-bind, the normal path still runs.
  Future<TransportOutcome> _runMdnsSourceCapture(
    _ScanSession session,
    void Function(NetworkDevice) emit,
    Duration timeout,
    List<String> serviceTypes,
  ) async {
    // The normalized catalogue types this backstop is willing to rescue. The
    // `mdnsFirstLabelBytes` guard drops a type whose first label is too short
    // to be a safe discriminator; the type itself is what we match against a
    // response's owner names (R-026) and tag the emitted device with.
    final types = <String>{};
    for (final raw in serviceTypes) {
      final type = normalizeMdnsServiceType(raw);
      if (type != null && mdnsFirstLabelBytes(type) != null) types.add(type);
    }
    // Nothing to ask for: this transport never probes, so it is `skipped`, not
    // `silent` — it cannot vote on whether the network is empty or blocked
    // (R-023).
    if (types.isEmpty) return TransportOutcome.skipped;

    final RawDatagramSocket socket;
    try {
      socket = await binder(
        InternetAddress.anyIPv4,
        _mdnsPort,
        reuseAddress: true,
        reusePort: true,
      );
    } catch (e) {
      // reusePort unsupported, or :5353 exclusively held — skip; the normal
      // mDNS path still runs. Not a failure the user should hear about, and
      // never having bound, it has nothing to say about the scan (R-023).
      Log.net.debug('mDNS source-capture unavailable: $e');
      return TransportOutcome.skipped;
    }
    if (session.stoppedDuringBind(socket)) return TransportOutcome.skipped;
    session.mdnsCaptureSocket = socket;
    try {
      socket.joinMulticast(InternetAddress(_mdnsMulticast));
    } catch (_) {
      // The group is already joined by another socket on this host; membership
      // is shared, so this is safe to ignore.
    }
    _setMulticastInterface(socket, session);

    var heard = false;
    final seen = <String>{};
    try {
      final target = InternetAddress(_mdnsMulticast);
      for (final raw in serviceTypes) {
        final query = mdnsPtrQuery(raw);
        if (query == null) {
          Log.net.debug('not a service type worth asking about: "$raw"');
          continue;
        }
        socket.send(query, target, _mdnsPort);
      }
      final deadline = DateTime.now().add(timeout);
      await for (final event in socket.timeout(
        timeout,
        onTimeout: (sink) => sink.close(),
      )) {
        if (session.stopped || DateTime.now().isAfter(deadline)) break;
        if (event != RawSocketEvent.read) continue;
        final datagram = socket.receive();
        if (datagram == null) continue;
        // Parse the response rather than substring-search it: minting a device
        // at the SOURCE of any packet that merely CONTAINS a catalogue label
        // turned every mDNS reflector and sleep proxy into a phantom vendor
        // row at the gateway's IP, and let a label match a prefix of another
        // (`_ipp` inside `_ipps`). A query is not a device either (R-026).
        final response = parseMdnsResponse(datagram.data);
        if (response == null) continue;
        // A responder that published its own address does not need the
        // source-address rescue, and a reflected copy of a normal device's
        // response always carries one — so any A/AAAA record means "not ours
        // to mint". This is exactly the Snapmaker-U1 case that motivated the
        // backstop: it answers PTR/TXT/SRV for its type but NO A record.
        heard = true;
        if (response.hasAddressRecord) continue;
        final host = datagram.address.address;
        for (final type in types) {
          // Rescue only when an actual resource-record owner name is the
          // service type or an instance under it — not when the bytes merely
          // appear somewhere in the packet.
          final ownsType = response.ownerNames.any(
            (name) => name == type || name.endsWith('.$type'),
          );
          if (!ownsType) continue;
          // Once per (host, type) per scan — a device answers repeatedly.
          if (!seen.add('$host|$type')) continue;
          emit(
            NetworkDevice(
              host: host,
              name: '',
              serviceTypes: [type],
              pictogram: mdnsPictogram([type]),
              sources: const {NetworkDiscoverySource.mdns},
              discoveredAt: DateTime.now(),
            ),
          );
        }
      }
      return heard ? TransportOutcome.heard : TransportOutcome.silent;
    } finally {
      socket.close();
      session.mdnsCaptureSocket = null;
    }
  }

  /// [send] now and once more 250 ms later — UDP is lossy — unless the scan
  /// has stopped by then. The caller cancels the timer in its `finally`.
  ///
  /// The point is what does NOT happen in between: the receive loop starts
  /// immediately. The old shape sent, slept 250 ms, sent again, slept again,
  /// and only then read the socket — so a destination dart:io refused (the
  /// socket closes a microtask after the first send) sat through half a
  /// second of sends into a closed socket before the refusal, already
  /// buffered on the stream, was read and the transport reported `skipped`.
  Timer _sendTwice(_ScanSession session, void Function() send) {
    send();
    return Timer(const Duration(milliseconds: 250), () {
      if (!session.stopped) send();
    });
  }

  /// Point [socket] at the chosen Wi-Fi/LAN interface for outgoing multicast
  /// (IP_MULTICAST_IF), so its probes leave over that interface rather than
  /// whatever the OS has made primary — cellular, on an internet-less Wi-Fi
  /// (F-014). Best-effort and guarded: when no interface was resolved, or the
  /// option is refused, the OS default stands, exactly as before.
  void _setMulticastInterface(RawDatagramSocket socket, _ScanSession session) {
    final addr = session.multicastInterfaceV4;
    if (addr == null) return;
    try {
      socket.setRawOption(
        RawSocketOption(
          RawSocketOption.levelIPv4,
          RawSocketOption.IPv4MulticastInterface,
          Uint8List.fromList(addr.rawAddress),
        ),
      );
    } catch (e) {
      Log.net.debug('IP_MULTICAST_IF not set on ${addr.address}: $e');
    }
  }

  /// Send every UDP probe the catalogue declares that no transport above
  /// already covers, and emit whatever answers.
  ///
  /// Ten bundled specs declare a `udp_broadcast` method. Four have a
  /// hand-written transport here, and until this existed the other six were
  /// simply not looked for: the payload, the port and the reply's shape were
  /// all in the spec, and the app read none of it (SPECS_TO_FIX.md S-10).
  /// Adding a device that answers its own broadcast now takes a spec.
  ///
  /// Two deliberate limits. Only probes with a payload run: a `passive_ok`
  /// block says a device announces itself, but nothing in the block says how
  /// to recognise its datagram, so binding that port and emitting whatever
  /// arrived would invent devices out of unrelated traffic. And a reply that
  /// identifies nothing is dropped, the same rule the Ubiquiti transport
  /// applies — answering on a vendor port is not by itself a device.
  Future<TransportOutcome> _runCatalogueProbes(
    _ScanSession session,
    void Function(NetworkDevice) emit,
    Duration timeout,
  ) async {
    final source = probeSource;
    if (source == null) return TransportOutcome.skipped;
    // Raced against the stop. The source is the catalogue load when a scan
    // starts before the first screen has finished building it, and nothing
    // in that load looks at this session: without the race a stopScan()
    // during it could not end the scan stream, because Future.wait in
    // startScan waits for this transport and this transport was waiting for
    // the catalogue.
    final loaded = await Future.any<List<UdpProbeDto>?>([
      source(),
      session.whenStopped.then((_) => null),
    ]);
    if (loaded == null) return TransportOutcome.skipped;
    final probes = loaded
        .where(
          (p) =>
              p.probe.isNotEmpty &&
              // A probe whose reply names no stable key can identify nothing
              // (tplink-tapo-klap says its framed reply needs a codec of its
              // own), and a reply that identifies nothing is dropped below:
              // sending it would be a broadcast for no possible result.
              // The same goes for keys in a dialect nothing here reads.
              p.stableKeys.any(
                (key) => _readableIdentityDialects.contains(key.dialect),
              ) &&
              !_probesWithTheirOwnTransport(p.specKey),
        )
        .toList();
    if (probes.isEmpty) return TransportOutcome.skipped;

    // One socket per DESTINATION (address and port), not per probe and not
    // per port. The Milight bridge declares two probes to the same broadcast
    // on 48899 because its firmwares answer different strings, and both
    // belong on one socket so a reply gets every probe's parse. Two probes
    // that share a port but not an address must NOT share one: a send dart:io
    // cannot complete closes the socket it was attempted on, so the one
    // unreachable group in the bundled catalogue (aqara-hub's 230.0.0.1)
    // would take the port's broadcast probes and their replies down with it.
    // A probe with no declared reply port binds an ephemeral one. Probes that
    // share a destination but ask for different reply ports get different
    // sockets; probes that agree share one, including BiSecur's :4002.
    final byDestination =
        <({String address, int port, int listenPort}), List<UdpProbeDto>>{};
    for (final probe in probes) {
      final destination = (
        address: probe.broadcastAddress,
        port: probe.port,
        listenPort: probe.listenPort ?? 0,
      );
      (byDestination[destination] ??= []).add(probe);
    }
    Log.net.debug(
      'catalogue probes: ${probes.length} to '
      '${byDestination.keys.map((d) => '${d.address}:${d.port}').join(', ')}',
    );

    final outcomes = await Future.wait([
      for (final entry in byDestination.entries)
        _runCatalogueProbePort(
          session,
          emit,
          timeout,
          entry.key.address,
          entry.key.port,
          entry.value,
          listenPort: entry.key.listenPort,
        ).catchError((Object e) {
          // One destination failing must not take the others, nor the scan:
          // this whole transport is additive, and everything it finds is
          // something the app could not find at all before.
          Log.net.debug(
            'catalogue probe to ${entry.key.address}:${entry.key.port} '
            'failed: $e',
          );
          // ...but a refusal is not a failure to fold away. On iOS a denied
          // (or still-prompting) Local Network permission surfaces as the
          // EHOSTUNREACH SocketException a send to the broadcast address
          // leaves on the socket's stream, and `skipped` is excluded from the scan's
          // verdict — so this transport could never contribute the proof the
          // "Local Network is off" screen is built on, and the outer onError
          // never saw it either because this handler had consumed it.
          return isLocalNetworkDenied(e, isApplePlatform: isApplePlatform)
              ? TransportOutcome.denied
              : TransportOutcome.skipped;
        }),
    ]);
    // Heard beats denied beats silent: one port that answered proves the
    // local-network permission the whole scan is judged on, and one port that
    // could not bind must not read as a denial when another one worked.
    if (outcomes.contains(TransportOutcome.heard)) {
      return TransportOutcome.heard;
    }
    if (outcomes.contains(TransportOutcome.denied)) {
      return TransportOutcome.denied;
    }
    return outcomes.contains(TransportOutcome.silent)
        ? TransportOutcome.silent
        : TransportOutcome.skipped;
  }

  /// Run the probes that share one destination, on one socket.
  ///
  /// Only a send to the LIMITED BROADCAST address is evidence about the
  /// network. Any other destination a spec can name — a multicast group, a
  /// subnet-directed broadcast, a unicast literal — is refused on its own
  /// account (no entitlement, no route to that group or subnet) while
  /// 255.255.255.255 from another socket still goes out. aqara-hub's
  /// 230.0.0.1 is the only such address in the bundled catalogue, and packs
  /// install from arbitrary URLs. Letting that refusal stand for the scan
  /// would read as `denied` to the caller, and a single `denied` beats every
  /// `heard` in [scanFailureFor] — so a scan that found devices on every
  /// other transport would still tell the user Local Network is off. A real
  /// denial fails the broadcast destinations too, and those still report it.
  ///
  /// The refusal is met on the socket's STREAM, not at send():
  /// `RawDatagramSocket.send` never throws — dart:io returns 0 and, a
  /// microtask later, delivers the SocketException on the stream and closes
  /// the socket. A try/catch around the call catches nothing.
  Future<TransportOutcome> _runCatalogueProbePort(
    _ScanSession session,
    void Function(NetworkDevice) emit,
    Duration timeout,
    String address,
    int port,
    List<UdpProbeDto> probes, {
    int listenPort = 0,
  }) async {
    final InternetAddress target;
    try {
      target = InternetAddress(address);
    } on ArgumentError {
      // A spec naming an address that is not one: this destination never
      // probed and has no vote; the others are unaffected.
      Log.net.debug(
        '${probes.map((p) => p.specKey).join(', ')}: "$address" is not an '
        'address',
      );
      return TransportOutcome.skipped;
    }
    final isEvidence = target.address == _limitedBroadcast;
    // A declared reply port is bound through the session, once per scan:
    // BiSecur's :4002 is also Govee's, and so may be any port a spec names.
    final socket = await _bindCatalogueSocket(session, listenPort, port);
    if (session.stoppedDuringBind(socket)) return TransportOutcome.skipped;
    session.catalogueProbeSockets.add(socket);
    socket.broadcastEnabled = true;
    // F-014, like every other transport here: a spec is free to name a
    // multicast group rather than the broadcast address (aqara-hub declares
    // 230.0.0.1), and a multicast datagram follows IP_MULTICAST_IF — which
    // is cellular on an iPhone whose Wi-Fi has no internet — not the LAN.
    _setMulticastInterface(socket, session);
    var heard = false;
    final seen = <String>{};
    Timer? resend;
    try {
      // Twice, like every other broadcast here: UDP is lossy and a dropped
      // probe means a bridge never heard from.
      resend = _sendTwice(session, () {
        for (final probe in probes) {
          socket.send(probe.probe, target, port);
        }
      });

      // A refusal that is evidence travels: the stream error propagates out
      // of the loop to [_runCatalogueProbes], which classifies it
      // (EHOSTUNREACH to the broadcast address on Apple is `denied`). One
      // that is not is handled here: the socket is already closed under it,
      // so nothing can arrive, and the destination reports `skipped` rather
      // than `silent` — [scanFailureFor] reasons only over the outcomes that
      // are not `skipped`, and one bogus `silent` is enough to stop
      // `probed.every(failed)` holding, which is how a network that is
      // genuinely unavailable stops being reported as one.
      var refused = false;
      final deadline = DateTime.now().add(timeout);
      await for (final event
          in socket
              .timeout(timeout, onTimeout: (sink) => sink.close())
              .handleError((Object e) {
                refused = true;
                Log.net.debug(
                  'catalogue probe to $address:$port refused on its own '
                  'account: $e',
                );
              }, test: (e) => e is SocketException && !isEvidence)) {
        if (session.stopped || DateTime.now().isAfter(deadline)) break;
        if (event != RawSocketEvent.read) continue;
        final datagram = socket.receive();
        if (datagram == null) continue;

        // Asked before the loop below and only of a destination that has the
        // dialect, so no other reply crosses the bridge. A codec that fails
        // reads as a reply of no shape: one datagram must not end the receive
        // loop and every later reply with it.
        List<String>? delimited;
        if (_readsDialect(probes, _delimitedDialect)) {
          delimited = await delimitedFieldReader
              ?.call(datagram.data)
              .catchError((Object e) {
                Log.net.debug('delimited reply unreadable: $e');
                return null;
              });
        }

        Map<String, String>? popled;
        if (_readsDialect(probes, _popledDialect)) {
          popled = await popledFieldReader?.call(datagram.data).catchError((
            Object e,
          ) {
            Log.net.debug('popled reply unreadable: $e');
            return null;
          });
        }

        Map<String, String>? binary;
        if (_readsDialect(probes, _binaryDialect)) {
          binary = await binaryFieldReader?.call(datagram.data).catchError((
            Object e,
          ) {
            Log.net.debug('binary reply unreadable: $e');
            return null;
          });
        }

        // Every probe on this port gets a look at the reply: which one a
        // device answered is not knowable from the datagram, and the fields
        // that read are the ones whose dialect fits.
        Map<String, String> fields = const {};
        UdpProbeDto? answered;
        for (final probe in probes) {
          final read = readUdpIdentityFields(
            datagram.data,
            [...probe.stableKeys, ?probe.displayField],
            delimitedFields: delimited,
            popledFields: popled,
            binaryFields: binary,
          );
          if (read.length > fields.length) {
            fields = read;
            answered = probe;
          }
        }
        if (answered == null || fields.isEmpty) {
          session.logRejected(
            datagram,
            'rejected catalogue :$port datagram from '
            '${datagram.address.address} (${datagram.data.length}B, '
            'no id parsed)',
          );
          continue;
        }

        heard = true;
        final host = datagram.address.address;
        if (!seen.add(host)) continue;
        final display = answered.displayField;
        emit(
          NetworkDevice(
            host: host,
            name: display == null ? '' : fields[display.name] ?? '',
            answeredLanProtocols: answered.lanProtocols,
            txt: fields,
            sources: const {NetworkDiscoverySource.lanProbe},
            discoveredAt: DateTime.now(),
          ),
        );
      }
      if (heard) return TransportOutcome.heard;
      return refused ? TransportOutcome.skipped : TransportOutcome.silent;
    } finally {
      resend?.cancel();
      socket.close();
      session.catalogueProbeSockets.remove(socket);
    }
  }

  /// Bind what one destination's probes go out on and listen on.
  ///
  /// A probe told to listen on its own destination port (SenseME) is asking for
  /// that as a source port too, and a device reported to answer to whatever
  /// source port it heard can still be reached from another: so losing the bind
  /// to whatever else holds the port costs only the broadcast replies, rather
  /// than the whole exchange. A reply port that differs from the destination
  /// (BiSecur's :4002) has no such second chance, and fails as it always has.
  Future<RawDatagramSocket> _bindCatalogueSocket(
    _ScanSession session,
    int listenPort,
    int destinationPort,
  ) async {
    Future<RawDatagramSocket> ephemeral() =>
        binder(InternetAddress.anyIPv4, 0, reuseAddress: true);
    if (listenPort == 0) return ephemeral();
    try {
      return await session.bindListenPort(binder, listenPort);
    } on SocketException catch (e) {
      if (listenPort != destinationPort) rethrow;
      Log.net.debug(':$listenPort bind failed, sending from elsewhere: $e');
      return ephemeral();
    }
  }

  static bool _readsDialect(List<UdpProbeDto> probes, String dialect) =>
      probes.any(
        (probe) => [
          ...probe.stableKeys,
          ?probe.displayField,
        ].any((field) => field.dialect == dialect),
      );

  /// Broadcast the Ubiquiti discovery probe (UDP 10001) and collect the TLV
  /// replies. Every UniFi device — cameras, APs, switches, gateways — answers
  /// it, which is the only signal much of that gear gives on the LAN (no mDNS,
  /// no SSDP). Each reply becomes a device at its source IP, named by its
  /// hostname and tagged with [_ubiquitiLanProtocol] so the Ubiquiti spec (which
  /// declares the matching `lan_protocols`) claims it.
  Future<TransportOutcome> _runUbiquiti(
    _ScanSession session,
    void Function(NetworkDevice) emit,
    Duration timeout,
  ) async {
    final socket = await binder(InternetAddress.anyIPv4, 0, reuseAddress: true);
    if (session.stoppedDuringBind(socket)) return TransportOutcome.skipped;
    session.ubiquitiSocket = socket;
    socket.broadcastEnabled = true;
    var heard = false;
    final seen = <String>{};
    try {
      final target = InternetAddress(_limitedBroadcast);
      // Twice: UDP is lossy and a dropped probe means a camera never heard from.
      for (var attempt = 0; attempt < 2; attempt++) {
        socket.send(_ubiquitiProbe, target, _ubiquitiPort);
        if (await session.sleepUnlessStopped(
          const Duration(milliseconds: 250),
        )) {
          break;
        }
      }
      final deadline = DateTime.now().add(timeout);
      await for (final event in socket.timeout(
        timeout,
        onTimeout: (sink) => sink.close(),
      )) {
        if (session.stopped || DateTime.now().isAfter(deadline)) break;
        if (event != RawSocketEvent.read) continue;
        final datagram = socket.receive();
        if (datagram == null) continue;
        final parsed = parseUbiquitiDiscovery(datagram.data);
        // A datagram that parsed nothing identifying is noise, not a device —
        // the same rule the SSDP transport applies. Logged so a device dropped
        // for an unrecognized reply shape is visible, not silent.
        if (parsed.mac == null && parsed.hostname == null) {
          session.logRejected(
            datagram,
            'rejected Ubiquiti :$_ubiquitiPort datagram from '
            '${datagram.address.address} (${datagram.data.length}B, '
            'no id parsed)',
          );
          continue;
        }
        heard = true;
        final host = datagram.address.address;
        if (!seen.add(host)) continue;
        emit(
          NetworkDevice(
            host: host,
            name: parsed.hostname ?? '',
            answeredLanProtocols: const [_ubiquitiLanProtocol],
            pictogram: ubiquitiPictogram(parsed.platform),
            txt: {
              if (parsed.mac != null) 'mac': parsed.mac!,
              if (parsed.platform != null) 'platform': parsed.platform!,
            },
            sources: const {NetworkDiscoverySource.lanProbe},
            discoveredAt: DateTime.now(),
          ),
        );
      }
      return heard ? TransportOutcome.heard : TransportOutcome.silent;
    } finally {
      socket.close();
      session.ubiquitiSocket = null;
    }
  }

  /// Discover MikroTik RouterOS devices over MNDP, on UDP 5678. Must BIND
  /// :5678: a solicited MNDP device broadcasts its TLV beacon back to :5678
  /// rather than to the sender's port.
  ///
  /// Only the MNDP solicitation goes out from here — robot discovery belongs
  /// to [_runRoomba], which sends the spec's own probe from an ephemeral port
  /// and receives the unicast answers there. But iRobot shares this port, and
  /// a robot that ANNOUNCES itself broadcasts to :5678, which no ephemeral
  /// socket can hear. So replies are still dispatched by shape — a binary TLV
  /// beacon to [parseMndp], a JSON blob to [parseIrobotReply] — and a robot
  /// heard here is built by the SAME [roombaDeviceFrom] the roomba transport
  /// uses. Identical records merge; it was emitting a different, poorer record
  /// from here that once raced two rows for one robot.
  Future<TransportOutcome> _runMikrotik(
    _ScanSession session,
    void Function(NetworkDevice) emit,
    Duration timeout,
    SpecCodec? codec,
  ) async {
    final RawDatagramSocket socket;
    try {
      socket = await binder(
        InternetAddress.anyIPv4,
        _mikrotikPort,
        reuseAddress: true,
        reusePort: true,
      );
    } catch (e) {
      // :5678 exclusively held, or the bind is otherwise refused — skip.
      Log.net.debug('port 5678 (MNDP/iRobot) bind failed: $e');
      // Never bound, so it cannot say the network is empty or blocked (R-023).
      return TransportOutcome.skipped;
    }
    if (session.stoppedDuringBind(socket)) return TransportOutcome.skipped;
    session.mikrotikSocket = socket;
    socket.broadcastEnabled = true;
    var heard = false;
    final seen = <String>{};
    try {
      final target = InternetAddress(_limitedBroadcast);
      // Only the MNDP probe goes out here. iRobot shares this port but has
      // its own transport now (_runRoomba), which sends the spec's probe and
      // builds the richer record; sending it from both put two probes on the
      // wire per scan and raced two NetworkDevices for one robot.
      for (var attempt = 0; attempt < 2; attempt++) {
        socket.send(_mikrotikProbe, target, _mikrotikPort);
        if (await session.sleepUnlessStopped(
          const Duration(milliseconds: 250),
        )) {
          break;
        }
      }
      final deadline = DateTime.now().add(timeout);
      await for (final event in socket.timeout(
        timeout,
        onTimeout: (sink) => sink.close(),
      )) {
        if (session.stopped || DateTime.now().isAfter(deadline)) break;
        if (event != RawSocketEvent.read) continue;
        final datagram = socket.receive();
        if (datagram == null) continue;
        final host = datagram.address.address;
        // A binary MNDP TLV beacon: an identity or MAC decodes out of it.
        final mndp = parseMndp(datagram.data);
        if (mndp.identity != null || mndp.mac != null) {
          heard = true;
          if (!seen.add(host)) continue;
          emit(
            NetworkDevice(
              host: host,
              name: mndp.identity ?? '',
              answeredLanProtocols: const [_mikrotikLanProtocol],
              pictogram: mikrotikPictogram(
                board: mndp.board,
                identity: mndp.identity,
              ),
              txt: {
                if (mndp.mac != null) 'mac': mndp.mac!,
                if (mndp.board != null) 'board': mndp.board!,
                if (mndp.version != null) 'version': mndp.version!,
              },
              sources: const {NetworkDiscoverySource.lanProbe},
              discoveredAt: DateTime.now(),
            ),
          );
          continue;
        }
        // A JSON iRobot blob on the same port: a robot announcing itself by
        // broadcast (which only a socket bound to :5678 hears), a robot whose
        // answer went to the broadcast port rather than to the sender's, or
        // _runRoomba's own probe echoed back to us.
        //
        // Built through [roombaDeviceFrom], so what is emitted here is the
        // same record the roomba transport would emit — same control port,
        // same lan-protocol tag, same identity — and the two merge instead of
        // racing. Dropping it instead left an announce-only robot with no path
        // to a NetworkDevice at all, while the scan still reported "heard", so
        // nothing diagnosed it.
        final robot = parseIrobotReply(datagram.data);
        if (robot != null) {
          heard = true;
          if (codec == null || !seen.add(host)) continue;
          final device = await roombaDeviceFrom(datagram, codec);
          if (device != null) emit(device);
          continue;
        }
        // Neither shape — our own 4-byte MNDP echo, or an unrecognized reply.
        if (datagram.data.length > 4) {
          session.logRejected(
            datagram,
            'rejected :5678 datagram from $host '
            '(${datagram.data.length}B, not MNDP or iRobot)',
          );
        }
      }
      return heard ? TransportOutcome.heard : TransportOutcome.silent;
    } finally {
      socket.close();
      session.mikrotikSocket = null;
    }
  }

  /// Discover Tuya-based devices from the UDP beacons they broadcast — the
  /// identify-only sibling of the Ubiquiti/MikroTik transports for the ecosystem
  /// behind a large share of white-label plugs, bulbs and sensors. Passive: a
  /// Tuya device beacons on 6666 (plaintext) / 6667 (fixed-key AES) roughly
  /// every ten seconds with no way to solicit it, so this binds both ports and
  /// listens for the scan window. The 6667 cipher runs in [codec] (Rust), which
  /// also reads the gwId identity out; the device is emitted at its own
  /// advertised IP and tagged with [_tuyaLanProtocol] so the Tuya spec claims
  /// it. The id and version it carries are what a control session needs beside
  /// the local key its owner supplies.
  Future<TransportOutcome> _runTuya(
    _ScanSession session,
    void Function(NetworkDevice) emit,
    Duration timeout,
    SpecCodec codec,
  ) async {
    RawDatagramSocket? plain, encrypted;
    try {
      plain = await binder(
        InternetAddress.anyIPv4,
        _tuyaPortPlain,
        reuseAddress: true,
        reusePort: true,
      );
      // R-027, and Tuya is the worst case for it: this transport sends no
      // probe, so it has no sleepUnlessStopped to notice a stop with. A stop
      // landing inside the bind above left the socket on a stopped session,
      // so nothing closed it and the listen below parked until the scan's
      // whole budget expired.
      if (session.stoppedDuringBind(plain)) {
        plain = null;
      } else {
        session.tuyaPlainSocket = plain;
      }
    } catch (e) {
      Log.net.debug('Tuya :$_tuyaPortPlain bind failed: $e');
    }
    // A stop the first bind already met is not a reason to take the second
    // port only to close it again.
    if (session.stopped) return TransportOutcome.skipped;
    try {
      encrypted = await binder(
        InternetAddress.anyIPv4,
        _tuyaPortEncrypted,
        reuseAddress: true,
        reusePort: true,
      );
      if (session.stoppedDuringBind(encrypted)) {
        encrypted = null;
      } else {
        session.tuyaEncryptedSocket = encrypted;
      }
    } catch (e) {
      Log.net.debug('Tuya :$_tuyaPortEncrypted bind failed: $e');
    }
    // Both ports held by another listener (or unavailable): nothing to do, and
    // the rest of the scan is unaffected.
    if (plain == null && encrypted == null) return TransportOutcome.skipped;

    var heard = false;
    // Keyed on the stable gwId so a device beaconing repeatedly — or on both
    // ports — is emitted once, and a re-scan after a DHCP move is still one.
    final seen = <String>{};
    final deadline = DateTime.now().add(timeout);

    Future<void> listen(RawDatagramSocket socket, int port) async {
      await for (final event in socket.timeout(
        timeout,
        onTimeout: (sink) => sink.close(),
      )) {
        if (session.stopped || DateTime.now().isAfter(deadline)) break;
        if (event != RawSocketEvent.read) continue;
        final datagram = socket.receive();
        if (datagram == null) continue;
        final parsed = await codec.tuyaParseBroadcast(datagram: datagram.data);
        // Logged so a genuine Tuya beacon we failed to read (a newer framing,
        // an unreadable cipher) is visible rather than silently dropped.
        if (parsed == null) {
          session.logRejected(
            datagram,
            'rejected Tuya :$port datagram from '
            '${datagram.address.address} (${datagram.data.length}B, '
            'not a readable broadcast)',
          );
          continue;
        }
        heard = true;
        // The beacon's self-reported ip only when it is a LAN literal; a
        // bogus or off-LAN value falls back to the datagram source (R-024).
        final host =
            trustedSelfReportedHost(parsed.ip, datagram.address.address) ??
            datagram.address.address;
        final key = (parsed.gwId?.isNotEmpty ?? false) ? parsed.gwId! : host;
        if (!seen.add(key)) continue;
        emit(
          NetworkDevice(
            host: host,
            name: '',
            answeredLanProtocols: const [_tuyaLanProtocol],
            txt: {
              if (parsed.gwId != null) 'gwId': parsed.gwId!,
              if (parsed.version != null) 'version': parsed.version!,
              if (parsed.productKey != null) 'productKey': parsed.productKey!,
            },
            sources: const {NetworkDiscoverySource.lanProbe},
            discoveredAt: DateTime.now(),
          ),
        );
      }
    }

    try {
      await Future.wait([
        if (plain != null) listen(plain, _tuyaPortPlain),
        if (encrypted != null) listen(encrypted, _tuyaPortEncrypted),
      ]);
      return heard ? TransportOutcome.heard : TransportOutcome.silent;
    } finally {
      plain?.close();
      encrypted?.close();
      session.tuyaPlainSocket = null;
      session.tuyaEncryptedSocket = null;
    }
  }

  /// Discover Wiz (Philips) lights: broadcast a JSON `getSystemConfig` to UDP
  /// 38899 and collect the unicast replies. Active — Wiz bulbs do not beacon —
  /// so the probe is required. Each reply becomes a light at its source IP,
  /// keyed on its MAC and tagged with [_wizLanProtocol].
  Future<TransportOutcome> _runWiz(
    _ScanSession session,
    void Function(NetworkDevice) emit,
    Duration timeout,
  ) async {
    final RawDatagramSocket socket;
    try {
      socket = await binder(InternetAddress.anyIPv4, 0, reuseAddress: true);
    } catch (e) {
      Log.net.debug('Wiz bind failed: $e');
      return TransportOutcome.skipped;
    }
    if (session.stoppedDuringBind(socket)) return TransportOutcome.skipped;
    session.wizSocket = socket;
    socket.broadcastEnabled = true;
    var heard = false;
    final seen = <String>{};
    try {
      final target = InternetAddress(_limitedBroadcast);
      for (var attempt = 0; attempt < 2; attempt++) {
        socket.send(utf8.encode(_wizProbe), target, _wizPort);
        if (await session.sleepUnlessStopped(
          const Duration(milliseconds: 250),
        )) {
          break;
        }
      }
      final deadline = DateTime.now().add(timeout);
      await for (final event in socket.timeout(
        timeout,
        onTimeout: (sink) => sink.close(),
      )) {
        if (session.stopped || DateTime.now().isAfter(deadline)) break;
        if (event != RawSocketEvent.read) continue;
        final datagram = socket.receive();
        if (datagram == null) continue;
        final parsed = parseWizReply(datagram.data);
        // Our own probe (method but no result) parses to null; skip it quietly
        // rather than logging it as a rejected device on every echo.
        if (parsed == null) continue;
        heard = true;
        final host = datagram.address.address;
        if (!seen.add(parsed.mac ?? host)) continue;
        emit(
          NetworkDevice(
            host: host,
            name: '',
            answeredLanProtocols: const [_wizLanProtocol],
            pictogram: 'light',
            txt: {
              if (parsed.mac != null) 'mac': parsed.mac!,
              if (parsed.moduleName != null) 'moduleName': parsed.moduleName!,
              if (parsed.fwVersion != null) 'fwVersion': parsed.fwVersion!,
            },
            sources: const {NetworkDiscoverySource.lanProbe},
            discoveredAt: DateTime.now(),
          ),
        );
      }
      return heard ? TransportOutcome.heard : TransportOutcome.silent;
    } finally {
      socket.close();
      session.wizSocket = null;
    }
  }

  /// Discover Yeelight lights: an SSDP-style `wifi_bulb` M-SEARCH to the
  /// Yeelight multicast group 239.255.255.250:1982 (NOT the standard SSDP
  /// :1900). Each reply becomes a light at its source IP, keyed on the `id`
  /// header and tagged with [_yeelightLanProtocol].
  Future<TransportOutcome> _runYeelight(
    _ScanSession session,
    void Function(NetworkDevice) emit,
    Duration timeout,
  ) async {
    final RawDatagramSocket socket;
    try {
      socket = await binder(InternetAddress.anyIPv4, 0, reuseAddress: true);
    } catch (e) {
      Log.net.debug('Yeelight bind failed: $e');
      return TransportOutcome.skipped;
    }
    if (session.stoppedDuringBind(socket)) return TransportOutcome.skipped;
    session.yeelightSocket = socket;
    socket.broadcastEnabled = true;
    _setMulticastInterface(socket, session);
    var heard = false;
    final seen = <String>{};
    Timer? resend;
    try {
      final target = InternetAddress(_yeelightMulticast);
      resend = _sendTwice(session, () {
        socket.send(utf8.encode(_yeelightProbe), target, _yeelightPort);
      });
      // A group this host cannot route is refused on its OWN account, not
      // the network's — the rule the catalogue probe follows. Reaching the
      // transport's onError() would classify it `denied`, and one `denied`
      // beats every `heard` in [scanFailureFor], so a scan that found
      // devices on mDNS and SSDP would still tell the user Local Network is
      // off. The _setMulticastInterface pinning above is what makes this
      // reachable: before it, the send followed the OS default route.
      //
      // The refusal is met HERE, not at send(): dart:io never throws from
      // RawDatagramSocket.send — it returns 0 and, a microtask later,
      // delivers the SocketException on the socket's stream and closes the
      // socket. The stream then ends at once, nothing can arrive on it, and
      // the outcome is `skipped` rather than a `silent` vote the transport
      // never earned.
      var refused = false;
      final deadline = DateTime.now().add(timeout);
      await for (final event
          in socket
              .timeout(timeout, onTimeout: (sink) => sink.close())
              .handleError((Object e) {
                refused = true;
                Log.net.debug('Yeelight probe refused on its own account: $e');
              }, test: (e) => e is SocketException)) {
        if (session.stopped || DateTime.now().isAfter(deadline)) break;
        if (event != RawSocketEvent.read) continue;
        final datagram = socket.receive();
        if (datagram == null) continue;
        final parsed = parseYeelight(
          utf8.decode(datagram.data, allowMalformed: true),
        );
        if (parsed == null) continue; // our own M-SEARCH echoes; ignore
        heard = true;
        final host = datagram.address.address;
        if (!seen.add(parsed.id ?? host)) continue;
        emit(
          NetworkDevice(
            host: host,
            name: parsed.name ?? '',
            answeredLanProtocols: const [_yeelightLanProtocol],
            pictogram: 'light',
            txt: {
              if (parsed.id != null) 'id': parsed.id!,
              if (parsed.model != null) 'model': parsed.model!,
              if (parsed.support != null) 'support': parsed.support!,
            },
            sources: const {NetworkDiscoverySource.lanProbe},
            discoveredAt: DateTime.now(),
          ),
        );
      }
      if (heard) return TransportOutcome.heard;
      return refused ? TransportOutcome.skipped : TransportOutcome.silent;
    } finally {
      resend?.cancel();
      socket.close();
      session.yeelightSocket = null;
    }
  }

  /// Discover Govee devices with LAN Control enabled: a multicast `scan` to
  /// 239.255.255.250:4001, whose replies arrive on a DIFFERENT port (UDP 4002).
  /// So this binds 4002 to listen and sends the probe from a second socket.
  /// Each reply becomes a light keyed on its `device` id and tagged with
  /// [_goveeLanProtocol].
  Future<TransportOutcome> _runGovee(
    _ScanSession session,
    void Function(NetworkDevice) emit,
    Duration timeout,
  ) async {
    final RawDatagramSocket recv;
    try {
      // Through the session, not the binder: BiSecur's catalogue probe is
      // answered on :4002 too, and the two must share one bind of it.
      recv = await session.bindListenPort(binder, _goveeRecvPort);
    } catch (e) {
      Log.net.debug('Govee :$_goveeRecvPort bind failed: $e');
      return TransportOutcome.skipped;
    }
    // R-027: a stop inside the bind above left this socket on a session that
    // had already run stop(), so nothing ever closed :4002.
    if (session.stoppedDuringBind(recv)) return TransportOutcome.skipped;
    session.goveeSocket = recv;
    RawDatagramSocket? sender;
    var heard = false;
    var sent = false;
    var refused = false;
    final seen = <String>{};
    Timer? resend;
    try {
      try {
        sender = await binder(InternetAddress.anyIPv4, 0, reuseAddress: true);
        sender.broadcastEnabled = true;
        _setMulticastInterface(sender, session);
        // The same rule the other multicast senders follow: a group this
        // host cannot route is refused on its OWN account, not the
        // network's, so it must not reach the transport's onError() (which
        // would call it `denied`, and one `denied` beats every `heard` in
        // [scanFailureFor]). dart:io never throws from send(): it returns 0
        // and delivers the SocketException on the SENDER's stream a
        // microtask later — a stream nothing else here reads, since the
        // replies come in on :4002 — so it is listened to for that alone.
        sender.listen(
          null,
          onError: (Object e) {
            refused = true;
            Log.net.debug('Govee probe refused on its own account: $e');
          },
        );
        final target = InternetAddress(_goveeMulticast);
        final probeSender = sender;
        resend = _sendTwice(session, () {
          probeSender.send(utf8.encode(_goveeProbe), target, _goveeSendPort);
        });
        sent = true;
        // The refusal, if any, lands on the sender's stream a microtask
        // after that first send; one turn of the loop is enough to see it.
        await Future<void>.delayed(Duration.zero);
      } catch (e) {
        // The sender socket itself could not be bound or configured.
        Log.net.debug('Govee probe socket unavailable: $e');
      }
      // Nothing went out — no sender socket, or the group refused it — so
      // nothing can come back: :4002 only ever carries a reply to the scan
      // this transport just failed to send. Listening out the scan's whole
      // window would spend the budget on nothing and return a `silent` vote
      // the transport never earned — and [scanFailureFor] reasons over every
      // outcome that is not `skipped`, so one bogus `silent` is enough to
      // stop `probed.every(failed)` holding.
      if (!sent || refused) return TransportOutcome.skipped;
      final deadline = DateTime.now().add(timeout);
      await for (final event in recv.timeout(
        timeout,
        onTimeout: (sink) => sink.close(),
      )) {
        if (session.stopped || DateTime.now().isAfter(deadline)) break;
        if (event != RawSocketEvent.read) continue;
        final datagram = recv.receive();
        if (datagram == null) continue;
        final parsed = parseGoveeReply(datagram.data);
        if (parsed == null) continue;
        heard = true;
        // The reply's self-reported ip only when it is a LAN literal (R-024).
        final host =
            trustedSelfReportedHost(parsed.ip, datagram.address.address) ??
            datagram.address.address;
        if (!seen.add(parsed.device!)) continue;
        emit(
          NetworkDevice(
            host: host,
            name: '',
            answeredLanProtocols: const [_goveeLanProtocol],
            pictogram: 'light',
            txt: {
              'device': parsed.device!,
              if (parsed.sku != null) 'sku': parsed.sku!,
            },
            sources: const {NetworkDiscoverySource.lanProbe},
            discoveredAt: DateTime.now(),
          ),
        );
      }
      return heard ? TransportOutcome.heard : TransportOutcome.silent;
    } finally {
      resend?.cancel();
      sender?.close();
      recv.close();
      session.goveeSocket = null;
    }
  }

  /// Discover KNXnet/IP gateways: a SEARCH_REQUEST multicast to 224.0.23.12:3671
  /// whose HPAI is 0.0.0.0:0, so a router replies to the datagram source. Each
  /// SEARCH_RESPONSE becomes a device carrying the gateway's friendly name, KNX
  /// individual address, serial and MAC, tagged with [_knxLanProtocol].
  Future<TransportOutcome> _runKnx(
    _ScanSession session,
    void Function(NetworkDevice) emit,
    Duration timeout,
  ) async {
    final RawDatagramSocket socket;
    try {
      socket = await binder(InternetAddress.anyIPv4, 0, reuseAddress: true);
    } catch (e) {
      Log.net.debug('KNX bind failed: $e');
      return TransportOutcome.skipped;
    }
    if (session.stoppedDuringBind(socket)) return TransportOutcome.skipped;
    session.knxSocket = socket;
    _setMulticastInterface(socket, session);
    var heard = false;
    final seen = <String>{};
    Timer? resend;
    try {
      final target = InternetAddress(_knxMulticast);
      resend = _sendTwice(session, () {
        socket.send(_knxProbe, target, _knxPort);
      });
      // A group this host cannot route is refused on its OWN account, not
      // the network's — the rule the catalogue probe follows. Reaching the
      // transport's onError() would classify it `denied`, and one `denied`
      // beats every `heard` in [scanFailureFor], so a scan that found
      // devices on mDNS and SSDP would still tell the user Local Network is
      // off. The _setMulticastInterface pinning above is what makes this
      // reachable: before it, the send followed the OS default route.
      //
      // The refusal is met HERE, not at send(): dart:io never throws from
      // RawDatagramSocket.send — it returns 0 and, a microtask later,
      // delivers the SocketException on the socket's stream and closes the
      // socket. The stream then ends at once, nothing can arrive on it, and
      // the outcome is `skipped` rather than a `silent` vote the transport
      // never earned.
      var refused = false;
      final deadline = DateTime.now().add(timeout);
      await for (final event
          in socket
              .timeout(timeout, onTimeout: (sink) => sink.close())
              .handleError((Object e) {
                refused = true;
                Log.net.debug('KNX probe refused on its own account: $e');
              }, test: (e) => e is SocketException)) {
        if (session.stopped || DateTime.now().isAfter(deadline)) break;
        if (event != RawSocketEvent.read) continue;
        final datagram = socket.receive();
        if (datagram == null) continue;
        final parsed = parseKnxSearchResponse(datagram.data);
        if (parsed == null) {
          session.logRejected(
            datagram,
            'rejected KNX :$_knxPort datagram from '
            '${datagram.address.address} (${datagram.data.length}B)',
          );
          continue;
        }
        heard = true;
        final host = datagram.address.address;
        if (!seen.add(parsed.serial ?? parsed.mac ?? host)) continue;
        emit(
          NetworkDevice(
            host: host,
            name: parsed.name ?? '',
            answeredLanProtocols: const [_knxLanProtocol],
            pictogram: 'smart-device',
            txt: {
              if (parsed.individualAddress != null)
                'knxAddress': parsed.individualAddress!,
              if (parsed.serial != null) 'serial': parsed.serial!,
              if (parsed.mac != null) 'mac': parsed.mac!,
            },
            sources: const {NetworkDiscoverySource.lanProbe},
            discoveredAt: DateTime.now(),
          ),
        );
      }
      if (heard) return TransportOutcome.heard;
      return refused ? TransportOutcome.skipped : TransportOutcome.silent;
    } finally {
      resend?.cancel();
      socket.close();
      session.knxSocket = null;
    }
  }

  Future<void> _resolveServiceType(
    _ScanSession session,
    MDnsClient client,
    String serviceType,
    void Function(NetworkDevice) emit,
    Duration timeout, {
    required void Function() onHeard,
  }) async {
    // Whether [client] can still be asked anything. These chains are fired off
    // and not awaited, and each stage carries its own inactivity timeout, so a
    // chain that began near the end of the enumeration phase is routinely
    // still mid-flight when _runMdns's finally stops the client. Asking a
    // stopped MDnsClient throws a StateError; a chain that has outlived its
    // client has nothing left to contribute and should just end.
    bool clientLive() => !session.stopped && identical(session.mdns, client);
    if (!clientLive()) return;
    // Side by side, not one after the other. A lookup the cache cannot answer
    // stays open for its whole window however soon the answer came, so in
    // sequence the first AirPlay device on a network spent the scan and every
    // other one went without its name.
    final instances = <Future<void>>[];
    await for (final PtrResourceRecord instance
        in client
            .lookup<PtrResourceRecord>(
              ResourceRecordQuery.serverPointer(serviceType),
              timeout: timeout,
            )
            .timeout(timeout, onTimeout: (sink) => sink.close())) {
      if (!clientLive()) break;
      // A PTR answer for this type means a device answered — enough to settle
      // the "did anything reach us" question even before it resolves to a row,
      // and the only signal a direct-queried type deaf to the meta-query gives.
      onHeard();
      instances.add(
        _resolveInstance(
          session,
          client,
          instance.domainName,
          emit,
          timeout,
        ).catchError((Object e) {
          Log.net.debug('mDNS resolve failed for ${instance.domainName}: $e');
        }),
      );
    }
    await Future.wait(instances);
  }

  /// Resolve one service instance to the host behind it.
  Future<void> _resolveInstance(
    _ScanSession session,
    MDnsClient client,
    String instanceName,
    void Function(NetworkDevice) emit,
    Duration timeout,
  ) async {
    // As in [_resolveServiceType]: a chain that outlived its client just ends.
    bool clientLive() => !session.stopped && identical(session.mdns, client);
    // TXT and SRV are independent queries; run them together. A device that
    // publishes no TXT record leaves that stream open until its timeout, and
    // awaiting it before even asking for SRV used to spend the whole
    // resolution window on the absent half. Emission still waits for both,
    // so a device is emitted once, with everything it said.
    final txt = <String, String>{};
    final srvRecords = <SrvResourceRecord>[];
    await Future.wait([
      () async {
        if (!clientLive()) return;
        await for (final TxtResourceRecord record
            in client
                .lookup<TxtResourceRecord>(
                  ResourceRecordQuery.text(instanceName),
                  timeout: timeout,
                )
                .timeout(timeout, onTimeout: (sink) => sink.close())) {
          txt.addAll(parseTxtRecord(record.text.split(RegExp(r'[\r\n]+'))));
        }
        // Emit the moment TXT is in, without waiting for the (often absent)
        // SRV/A. A device that never answers the A query for its own hostname
        // (the Snapmaker U1) self-reports its address in TXT (see
        // [addressFromTxt]); waiting for SRV/A to time out first can let
        // _runMdns tear the client down before a post-resolution fallback
        // runs — on Android especially, where the source-capture backstop
        // cannot co-bind :5353 and rescue it. Coalesces by host with any
        // later resolved row (mergedWith prefers that row's name and SRV
        // port) and with the source-capture backstop.
        final txtHost = addressFromTxt(txt, source: 'the TXT of $instanceName');
        if (txtHost != null) {
          emit(
            NetworkDevice(
              host: txtHost,
              name: instanceNameOf(instanceName),
              serviceTypes: [serviceTypeOf(instanceName)],
              pictogram: mdnsPictogram([
                serviceTypeOf(instanceName),
              ], instanceName: instanceNameOf(instanceName)),
              txt: txt,
              sources: const {NetworkDiscoverySource.mdns},
              discoveredAt: DateTime.now(),
            ),
          );
        }
      }(),
      () async {
        if (!clientLive()) return;
        await for (final SrvResourceRecord srv
            in client
                .lookup<SrvResourceRecord>(
                  ResourceRecordQuery.service(instanceName),
                  timeout: timeout,
                )
                .timeout(timeout, onTimeout: (sink) => sink.close())) {
          if (session.stopped) return;
          srvRecords.add(srv);
        }
      }(),
    ]);

    for (final srv in srvRecords) {
      if (!clientLive()) return;
      await for (final IPAddressResourceRecord address
          in client
              .lookup<IPAddressResourceRecord>(
                ResourceRecordQuery.addressIPv4(srv.target),
                timeout: timeout,
              )
              .timeout(timeout, onTimeout: (sink) => sink.close())) {
        emit(
          NetworkDevice(
            host: address.address.address,
            name: instanceNameOf(instanceName),
            hostname: srv.target,
            // RFC 6763 §6.1: port 0 is "no service on this instance"
            // (`_device-info._tcp` is all metadata). Kept as a port it
            // showed as ":0", and won the merge over a real SSDP port.
            port: srv.port == 0 ? null : srv.port,
            serviceTypes: [serviceTypeOf(instanceName)],
            pictogram: mdnsPictogram([
              serviceTypeOf(instanceName),
            ], instanceName: instanceNameOf(instanceName)),
            txt: txt,
            sources: const {NetworkDiscoverySource.mdns},
            discoveredAt: DateTime.now(),
          ),
        );
      }
    }
  }

  /// Multicast an M-SEARCH and collect the unicast replies.
  ///
  /// Any datagram counts as [TransportOutcome.heard], including one whose
  /// headers we cannot use: the caller is asking whether replies reach this app
  /// at all, and an unparseable reply still answers that yes.
  Future<TransportOutcome> _runSsdp(
    _ScanSession session,
    void Function(NetworkDevice) emit,
    Duration timeout,
    List<String> extraSearchTargets,
  ) async {
    final socket = await binder(InternetAddress.anyIPv4, 0, reuseAddress: true);
    if (session.stoppedDuringBind(socket)) return TransportOutcome.skipped;
    session.ssdpSocket = socket;
    socket.broadcastEnabled = true;
    _setMulticastInterface(socket, session);
    var heard = false;
    // Started now and awaited by the first reply that needs it, so a
    // catalogue still loading does not hold up the search.
    final nameQueries = (nameQuerySource?.call() ?? Future.value(const []))
        .catchError((Object e) {
          Log.net.debug('catalogue name queries unavailable: $e');
          return const <SsdpNameQueryDto>[];
        });
    // By host and target, so the reply to the second M-SEARCH asks nothing
    // twice.
    final asked = <String, Future<void>>{};
    try {
      // `ssdp:all` first — the standard question every conforming UPnP stack
      // answers — then each vendor target the catalogue declares. The extras
      // are not redundant politeness: a Roku answers only an M-SEARCH whose
      // ST is exactly `roku:ecp` and is deaf to `ssdp:all`, so without its
      // own question it does not exist. Conforming devices answer both and
      // are coalesced by host, so the duplicates cost packets, not rows.
      final targets = <String>{'ssdp:all', ...extraSearchTargets};
      final target = InternetAddress(_ssdpAddress);
      // Sent more than once: SSDP rides on UDP, and a dropped M-SEARCH means a
      // device that is simply never heard from.
      for (var attempt = 0; attempt < 2; attempt++) {
        for (final searchTarget in targets) {
          // MX is the maximum random delay a device waits before replying; it
          // spreads responses out to avoid a storm, so the listen window has
          // to be at least MX seconds or slow-answering devices are missed.
          final request =
              'M-SEARCH * HTTP/1.1\r\n'
              'HOST: $_ssdpAddress:$_ssdpPort\r\n'
              'MAN: "ssdp:discover"\r\n'
              'MX: 3\r\n'
              'ST: $searchTarget\r\n'
              '\r\n';
          socket.send(request.codeUnits, target, _ssdpPort);
        }
        // Through the session, like every other transport here. A bare
        // Future.delayed cannot notice a stop, so a stopped scan sat out the
        // 250 ms and then sent a SECOND round of M-SEARCHes — R-027's
        // "stopScan() is a lie" in the one transport that was left on a plain
        // timer.
        if (await session.sleepUnlessStopped(
          const Duration(milliseconds: 250),
        )) {
          break;
        }
      }

      final deadline = DateTime.now().add(timeout);
      await for (final event in socket.timeout(
        timeout,
        onTimeout: (sink) => sink.close(),
      )) {
        if (session.stopped || DateTime.now().isAfter(deadline)) break;
        if (event != RawSocketEvent.read) continue;
        final datagram = socket.receive();
        if (datagram == null) continue;
        heard = true;
        final headers = parseSsdpHeaders(String.fromCharCodes(datagram.data));
        final location = parseSsdpLocation(headers['location']);
        final searchTarget = headers['st'] ?? headers['nt'];
        // A datagram none of whose headers parsed still counts as "heard"
        // (the port is live) but is not a device: emitting a row per
        // arbitrary packet lets one hostile responder mint an unbounded
        // device list out of noise.
        if (location == null &&
            searchTarget == null &&
            headers['server'] == null) {
          session.logRejected(
            datagram,
            'rejected SSDP datagram from '
            '${datagram.address.address} (no LOCATION/ST/SERVER)',
          );
          continue;
        }
        // Prefer the LOCATION host, but only when it is an IP literal: a
        // LOCATION naming a hostname must not become the control host, or a
        // hostile responder could redirect the UPnP control path off the
        // segment through DNS. A UPnP LOCATION legitimately names any IP
        // literal (not only RFC1918), so this does not require a LAN range; the
        // port and description path from the LOCATION are kept regardless
        // (R-024).
        final host =
            trustedSelfReportedHost(
              location?.host,
              datagram.address.address,
              requireLan: false,
            ) ??
            datagram.address.address;
        final nameKey = NetworkNameCache.keyForUsn(headers['usn']);
        if (nameKey != null) (session.nameKeys[host] ??= {}).add(nameKey);
        emit(
          NetworkDevice(
            host: host,
            // The reply names nothing; what this device was called last time
            // stands in until something does.
            name: (nameKey == null ? null : nameCache?.nameFor(nameKey)) ?? '',
            nameSource: NetworkNameSource.cached,
            port: location?.port,
            ssdpPort: location?.port,
            ssdpDescriptionPath: location?.path,
            ssdpTargets: [?searchTarget],
            server: headers['server'],
            ssdpUdn: upnpUdnFromUsn(headers['usn']),
            sources: const {NetworkDiscoverySource.ssdp},
            discoveredAt: DateTime.now(),
          ),
        );
        // Only the host that answered, whatever address its LOCATION names:
        // a reply must not be able to send this app to a third party.
        if (searchTarget != null && host == datagram.address.address) {
          asked['$host $searchTarget'] ??= _askName(
            session,
            emit,
            nameQueries,
            host: host,
            searchTarget: searchTarget,
            advertisedPort: location?.port,
          );
        }
      }
      // An ask that began near the end of the window. Each has its own
      // deadline, so this is short.
      await Future.any([
        Future.wait([...asked.values]),
        session.whenStopped,
      ]);
      return heard ? TransportOutcome.heard : TransportOutcome.silent;
    } finally {
      socket.close();
      session.ssdpSocket = null;
    }
  }

  /// Ask the device at [host] what it is called, the way the spec that owns
  /// [searchTarget] says to. Never throws: the row stands without a name.
  Future<void> _askName(
    _ScanSession session,
    void Function(NetworkDevice) emit,
    Future<List<SsdpNameQueryDto>> queries, {
    required String host,
    required String searchTarget,
    required int? advertisedPort,
  }) async {
    final target = searchTarget.toLowerCase();
    for (final query in await queries) {
      if (!query.searchTargets.any((t) => t.toLowerCase() == target)) continue;
      final port = query.advertisedPortUnreliable
          ? query.defaultPort ?? advertisedPort
          : advertisedPort ?? query.defaultPort;
      if (port == null) continue;
      if (session.stopped || session.nameQueries >= _maxNameQueries) return;
      session.nameQueries++;
      final document = await _fetchNameDocument(
        session,
        'http://$host:$port${query.path}',
      );
      final name = document == null
          ? null
          : readDocumentName(document, query.namePath);
      if (name == null) continue;
      emit(
        NetworkDevice(
          host: host,
          name: name,
          nameSource: NetworkNameSource.answered,
          ssdpTargets: [searchTarget],
          sources: const {NetworkDiscoverySource.ssdp},
          discoveredAt: DateTime.now(),
        ),
      );
      return;
    }
  }

  /// [url] from the device, tried twice: one lost packet on a busy Wi-Fi
  /// should not cost a TV its name. A device that let the first try time out
  /// is asleep, and is not made to hold the scan open again.
  Future<String?> _fetchNameDocument(_ScanSession session, String url) async {
    for (var attempt = 0; attempt < 2; attempt++) {
      try {
        return await documentFetcher(Uri.parse(url));
      } catch (e) {
        Log.net.debug('no name from $url: $e');
        if (e is TimeoutException ||
            await session.sleepUnlessStopped(
              const Duration(milliseconds: 250),
            )) {
          return null;
        }
      }
    }
    return null;
  }

  /// Broadcast a LIFX `GetService` and collect the `StateService` replies.
  ///
  /// The third discovery transport, alongside mDNS and SSDP. A LIFX-shaped
  /// answer identifies a device far more confidently than the shared
  /// `_hap._tcp` mDNS type it also advertises, and it is the only signal a
  /// Matter-firmware unit gives at all. Any datagram counts as
  /// [TransportOutcome.heard] — the question is whether replies reach this app —
  /// but only a `StateService` becomes a device row.
  Future<TransportOutcome> _runLifx(
    _ScanSession session,
    void Function(NetworkDevice) emit,
    Duration timeout,
  ) async {
    final socket = await binder(InternetAddress.anyIPv4, 0, reuseAddress: true);
    if (session.stoppedDuringBind(socket)) return TransportOutcome.skipped;
    session.lifxSocket = socket;
    socket.broadcastEnabled = true;
    var heard = false;
    try {
      final probe = lifxGetServiceProbe();
      final target = InternetAddress(_limitedBroadcast);
      // Sent more than once: UDP is lossy, and a dropped probe means a strip
      // that is simply never heard from.
      for (var attempt = 0; attempt < 2; attempt++) {
        socket.send(probe, target, _lifxPort);
        if (await session.sleepUnlessStopped(
          const Duration(milliseconds: 250),
        )) {
          break;
        }
      }

      final deadline = DateTime.now().add(timeout);
      await for (final event in socket.timeout(
        timeout,
        onTimeout: (sink) => sink.close(),
      )) {
        if (session.stopped || DateTime.now().isAfter(deadline)) break;
        if (event != RawSocketEvent.read) continue;
        final datagram = socket.receive();
        if (datagram == null) continue;
        heard = true;
        final mac = lifxStateServiceMac(datagram.data);
        if (mac == null) continue;
        emit(
          NetworkDevice(
            host: datagram.address.address,
            name: '',
            port: _lifxPort,
            ssdpTargets: const [_lifxSearchTarget],
            txt: {'mac': mac},
            // R-030: a vendor UDP probe, like Kasa and the robot — nothing
            // about LIFX is SSDP. The row said SSDP, so the Wi-Fi tab told
            // the user a bulb had been found by a protocol it does not
            // speak, and anything keying off the source to decide how to
            // talk to it was reading a fiction.
            sources: const {NetworkDiscoverySource.lanProbe},
            discoveredAt: DateTime.now(),
          ),
        );
      }
      return heard ? TransportOutcome.heard : TransportOutcome.silent;
    } finally {
      socket.close();
      session.lifxSocket = null;
    }
  }

  /// Find TP-Link Kasa plugs by the protocol they answer.
  ///
  /// A directed broadcast of the XOR-encoded get_sysinfo to 255.255.255.255:9999
  /// — only a tplink-smarthome device replies, and the reply carries its full
  /// sysinfo. Structurally the SSDP half's twin (bind, broadcast, listen with an
  /// absolute deadline), but the cipher and the reply's JSON are the codec's and
  /// dart:convert's rather than SSDP's plaintext headers.
  Future<TransportOutcome> _runKasa(
    _ScanSession session,
    void Function(NetworkDevice) emit,
    Duration timeout,
    SpecCodec codec,
  ) async {
    final probe = await codec.kasaEncryptDatagram(json: _kasaProbeJson);
    final socket = await binder(InternetAddress.anyIPv4, 0, reuseAddress: true);
    if (session.stoppedDuringBind(socket)) return TransportOutcome.skipped;
    session.kasaSocket = socket;
    socket.broadcastEnabled = true;
    var heard = false;
    try {
      final target = InternetAddress(_limitedBroadcast);
      // Sent more than once: UDP, and a dropped probe is a plug never heard.
      for (var attempt = 0; attempt < 2; attempt++) {
        socket.send(probe, target, _kasaPort);
        if (await session.sleepUnlessStopped(
          const Duration(milliseconds: 250),
        )) {
          break;
        }
      }

      final deadline = DateTime.now().add(timeout);
      await for (final event in socket.timeout(
        timeout,
        onTimeout: (sink) => sink.close(),
      )) {
        if (session.stopped || DateTime.now().isAfter(deadline)) break;
        if (event != RawSocketEvent.read) continue;
        final datagram = socket.receive();
        if (datagram == null) continue;
        // A reply on our ephemeral port means the broadcast reached a device
        // that answered — the permission question is settled whether or not
        // this particular datagram decodes.
        heard = true;
        final device = await _kasaDeviceFrom(datagram, codec);
        if (device != null) {
          emit(device);
        } else {
          // A reply reached us but did not decode to a Kasa get_sysinfo — a
          // non-Kasa service on :9999, or a shape we don't read. Logged so it
          // is not a silent drop.
          session.logRejected(
            datagram,
            'rejected Kasa :$_kasaPort datagram from '
            '${datagram.address.address} (${datagram.data.length}B, '
            'not a get_sysinfo reply)',
          );
        }
      }
      return heard ? TransportOutcome.heard : TransportOutcome.silent;
    } finally {
      socket.close();
      session.kasaSocket = null;
    }
  }

  /// Build a device from a Kasa reply datagram, or null when it does not decode
  /// to a get_sysinfo answer (stray UDP noise on the port).
  Future<NetworkDevice?> _kasaDeviceFrom(
    Datagram datagram,
    SpecCodec codec,
  ) async {
    final String json;
    try {
      json = await codec.kasaDecodeDatagram(datagram: datagram.data);
    } catch (_) {
      return null;
    }
    final Object? decoded;
    try {
      decoded = jsonDecode(json);
    } on FormatException {
      return null;
    }
    if (decoded is! Map) return null;
    final system = decoded['system'];
    final sysinfo = system is Map ? system['get_sysinfo'] : null;
    if (sysinfo is! Map) return null;

    String? str(String key) {
      final value = sysinfo[key];
      return value is String && value.isNotEmpty ? value : null;
    }

    final alias = str('alias');
    final model = str('model');
    final mac = str('mac') ?? str('mic_mac');
    final deviceId = str('deviceId');
    // A finer glyph than the shared spec's `switch` category: a Kasa bulb
    // reports mic_type IOT.SMARTBULB, a power strip a `children` array.
    final micType = str('mic_type') ?? str('type');
    final children = sysinfo['children'];
    final String? pictogram;
    if (micType != null && micType.toUpperCase().contains('SMARTBULB')) {
      pictogram = 'light';
    } else if (children is List && children.isNotEmpty) {
      pictogram = 'power-strip';
    } else {
      pictogram = null;
    }
    return NetworkDevice(
      host: datagram.address.address,
      // The user's own name for the plug, falling back to the model.
      name: alias ?? model ?? '',
      port: _kasaPort,
      answeredLanProtocols: const [_kasaProtocol],
      pictogram: pictogram,
      txt: {'model': ?model, 'mac': ?mac, 'deviceId': ?deviceId},
      sources: const {NetworkDiscoverySource.lanProbe},
      discoveredAt: DateTime.now(),
    );
  }

  /// Find iRobot Roombas by the protocol they answer.
  ///
  /// A broadcast of `irobotmcs` to 255.255.255.255:5678; every iRobot robot on
  /// the segment replies to our ephemeral port with a JSON announcement. The
  /// Kasa transport's twin — same shape, same absolute deadline, same "a reply
  /// arrived at all settles the permission question" rule — with the probe
  /// bytes and the reply parse coming from the codec.
  ///
  /// Broadcast is the load-bearing word: this finds nothing across a VLAN
  /// boundary, no matter how much mDNS reflection is enabled, because mDNS
  /// reflection is a different protocol. That is a real limitation of the
  /// discovery path and not of the robot — control by a known address works
  /// fine — so it is documented in the guide rather than worked around here.
  Future<TransportOutcome> _runRoomba(
    _ScanSession session,
    void Function(NetworkDevice) emit,
    Duration timeout,
    SpecCodec codec,
  ) async {
    final probe = await codec.roombaDiscoveryProbe();
    final socket = await binder(InternetAddress.anyIPv4, 0, reuseAddress: true);
    if (session.stoppedDuringBind(socket)) return TransportOutcome.skipped;
    session.roombaSocket = socket;
    socket.broadcastEnabled = true;
    var heard = false;
    try {
      final target = InternetAddress(_limitedBroadcast);
      // Sent more than once: UDP, and a dropped probe is a robot never found.
      for (var attempt = 0; attempt < 2; attempt++) {
        socket.send(probe, target, _roombaDiscoveryPort);
        if (await session.sleepUnlessStopped(
          const Duration(milliseconds: 250),
        )) {
          break;
        }
      }

      final deadline = DateTime.now().add(timeout);
      await for (final event in socket.timeout(
        timeout,
        onTimeout: (sink) => sink.close(),
      )) {
        if (session.stopped || DateTime.now().isAfter(deadline)) break;
        if (event != RawSocketEvent.read) continue;
        final datagram = socket.receive();
        if (datagram == null) continue;
        heard = true;
        final device = await roombaDeviceFrom(datagram, codec);
        if (device != null) emit(device);
      }
      return heard ? TransportOutcome.heard : TransportOutcome.silent;
    } finally {
      socket.close();
      session.roombaSocket = null;
    }
  }

  /// End [session]: stop its transports, and give the multicast lock back if
  /// it is still the session holding it.
  ///
  /// Every path out of a scan runs this — normal finish, cancel, error, and
  /// [stopScan] — which is what keeps the lock from outliving the scan that
  /// took it. Holding it costs battery for the whole device, not just this app.
  ///
  /// The identity check is what stops a late finisher from disarming a live
  /// scan: the lock is a single platform-wide flag with no reference counting,
  /// so releasing one an overlapping scan is relying on silences it outright.
  /// Whichever session is current took the lock last and will release it when
  /// its own turn comes.
  Future<void> _end(_ScanSession session) async {
    session.stop();
    _live.remove(session);
    if (!identical(_session, session)) return;
    _session = null;
    await multicastLock.release();
  }

  /// Stops every scan running on this instance, not just the newest.
  ///
  /// "Stop scanning" means the radio and the sockets are free afterwards.
  /// With two callers sharing one instance, ending only the current session
  /// left an older one alive and its ports bound, which is invisible until
  /// the next scan cannot bind them.
  @override
  Future<void> stopScan() async {
    for (final session in _live.toList()) {
      await _end(session);
    }
  }
}

/// One scan's disposable state.
///
/// Exists so that stopping a scan stops *that* scan. These were fields on the
/// service, and `networkScanServiceProvider` hands out a single shared
/// instance, so an overlapping pair fought over them.
class _ScanSession {
  /// The Wi-Fi/LAN interface address discovery sends multicast from, resolved
  /// once per scan and read by every multicast transport (F-014). Null when
  /// none could be found, in which case senders leave the choice to the OS.
  InternetAddress? multicastInterfaceV4;

  /// What identifies the device at each host, for [NetworkNameCache].
  final Map<String, Set<String>> nameKeys = {};

  /// How many devices have been asked their name, against [_maxNameQueries].
  int nameQueries = 0;

  /// This host's own addresses, or none when they could not be listed.
  Set<String> ownAddresses = const {};

  /// Log a datagram nothing could be read from, unless this host sent it: the
  /// OS hands every broadcast probe back to the socket it came from. Only the
  /// line is skipped, so a responder on this host is still heard.
  void logRejected(Datagram datagram, String message) {
    if (ownAddresses.contains(datagram.address.address)) return;
    Log.net.debug(message);
  }

  MDnsClient? mdns;
  RawDatagramSocket? ssdpSocket;
  RawDatagramSocket? lifxSocket;
  RawDatagramSocket? kasaSocket;
  RawDatagramSocket? mdnsCaptureSocket;
  RawDatagramSocket? ubiquitiSocket;
  RawDatagramSocket? mikrotikSocket;
  RawDatagramSocket? tuyaPlainSocket;
  RawDatagramSocket? tuyaEncryptedSocket;
  RawDatagramSocket? wizSocket;
  RawDatagramSocket? yeelightSocket;
  RawDatagramSocket? goveeSocket;
  RawDatagramSocket? knxSocket;
  RawDatagramSocket? roombaSocket;

  /// One socket per port the catalogue-driven probe transport is using. A list
  /// rather than a field because the ports come from the specs, not from this
  /// file, so how many there are is not known here.
  final List<RawDatagramSocket> catalogueProbeSockets = [];

  /// The reply ports more than one transport may listen on, bound once each.
  ///
  /// Govee and BiSecur are both answered on UDP 4002, and each transport
  /// used to bind it for itself in the same scan. On iOS and macOS the
  /// second bind fails with EADDRINUSE. On Linux and Android it succeeds, and
  /// each unicast reply is then delivered to ONE of the two sockets (the
  /// later bind, on Linux), so one protocol's devices were never heard.
  /// Keyed by port; the in-flight bind is what is stored, so two transports
  /// asking at once share it.
  final Map<int, Future<_SharedListenPort>> _listenPorts = {};
  final Set<_SharedListenPort> _openListenPorts = {};

  /// A socket on [port] for one transport, sharing a single bind of the port
  /// with every other transport of this scan that asks for it.
  ///
  /// What comes back behaves as a socket of the caller's own: it sees every
  /// datagram that reaches the port, and closing it releases the caller's
  /// share — the port itself closes with the last one. Each caller parses
  /// what it is handed and drops what is not its protocol's, which both
  /// transports on :4002 already did with traffic from strangers.
  Future<RawDatagramSocket> bindListenPort(
    DatagramBinder binder,
    int port,
  ) async {
    while (true) {
      final pending = _listenPorts[port] ??= binder(
        InternetAddress.anyIPv4,
        port,
        reuseAddress: true,
        reusePort: true,
      ).then(_SharedListenPort.new);
      // Only this bind's entry: a newer bind of the port may stand there.
      void forget() {
        if (identical(_listenPorts[port], pending)) {
          _listenPorts.remove(port)?.ignore();
        }
      }

      final _SharedListenPort shared;
      try {
        shared = await pending;
      } catch (_) {
        // A failed bind is not remembered: the next caller tries again, and
        // each caller handles the failure as it handled its own bind's.
        forget();
        rethrow;
      }
      // Every earlier holder may have let go between the bind and this
      // caller's turn, and a closed port cannot be joined: bind afresh.
      if (shared.closed) {
        forget();
        continue;
      }
      _openListenPorts.add(shared);
      return shared.attach();
    }
  }

  /// The interruptible-wait mechanism, shared with the mock service: a wait
  /// races [whenStopped] rather than only checking a flag at its ends — a
  /// transport parked in a delay never looks at a flag.
  final StopSignal _stop = StopSignal();

  bool get stopped => _stop.stopped;

  /// Completes when [stop] is called, so a wait can be cut short.
  Future<void> get whenStopped => _stop.whenStopped;

  /// Waits [duration], or until [stop] is called. True when stopped.
  Future<bool> sleepUnlessStopped(Duration duration) => _stop.sleep(duration);

  /// True when this session was stopped while [socket] was being bound.
  ///
  /// R-027: binding is an await, and a stop can land inside it. The transport
  /// then assigned its socket to a session that had already run [stop], so
  /// nothing ever closed it: the port stayed bound and the stream stayed open
  /// for the rest of the scan's budget — on Android, where these binds are
  /// exclusive, long enough to make the NEXT scan fail on a port nothing
  /// appears to be using. Called immediately after every bind; the caller
  /// returns without starting.
  bool stoppedDuringBind(RawDatagramSocket socket) {
    if (!stopped) return false;
    socket.close();
    return true;
  }

  void stop() {
    // Idempotent (StopSignal guards the complete): every path out of a scan
    // calls this, and cancel-then-finish calls it twice.
    _stop.stop();
    mdns?.stop();
    mdns = null;
    ssdpSocket?.close();
    ssdpSocket = null;
    lifxSocket?.close();
    lifxSocket = null;
    kasaSocket?.close();
    kasaSocket = null;
    mdnsCaptureSocket?.close();
    mdnsCaptureSocket = null;
    ubiquitiSocket?.close();
    ubiquitiSocket = null;
    mikrotikSocket?.close();
    mikrotikSocket = null;
    tuyaPlainSocket?.close();
    tuyaPlainSocket = null;
    tuyaEncryptedSocket?.close();
    tuyaEncryptedSocket = null;
    wizSocket?.close();
    wizSocket = null;
    yeelightSocket?.close();
    yeelightSocket = null;
    goveeSocket?.close();
    goveeSocket = null;
    knxSocket?.close();
    knxSocket = null;
    roombaSocket?.close();
    roombaSocket = null;
    for (final socket in catalogueProbeSockets) {
      socket.close();
    }
    catalogueProbeSockets.clear();
    for (final shared in _openListenPorts.toList()) {
      shared.close();
    }
  }
}

/// One bind of a UDP port, fanned out to every transport listening on it.
///
/// Every datagram that arrives is handed to every attached view. A send
/// error — dart:io's refusal, which also closes the socket — goes only to
/// the views that have sent, since the others did not ask for that send and
/// would misread it as their own; the closing goes to all of them.
class _SharedListenPort {
  _SharedListenPort(this.socket) {
    socket.listen(_onEvent, onError: _onError, onDone: close);
  }

  final RawDatagramSocket socket;
  final List<_ListenPortView> _views = [];
  bool closed = false;

  _ListenPortView attach() {
    final view = _ListenPortView(this);
    _views.add(view);
    return view;
  }

  void _onEvent(RawSocketEvent event) {
    if (event != RawSocketEvent.read) return;
    for (Datagram? d = socket.receive(); d != null; d = socket.receive()) {
      for (final view in _views.toList()) {
        view._deliver(d);
      }
    }
  }

  void _onError(Object error, StackTrace stack) {
    for (final view in _views.where((v) => v._sent).toList()) {
      view._events.addError(error, stack);
    }
  }

  void _detach(_ListenPortView view) {
    _views.remove(view);
    if (_views.isEmpty) close();
  }

  /// Closes the port and ends every view still attached.
  void close() {
    if (closed) return;
    closed = true;
    socket.close();
    for (final view in _views.toList()) {
      view._end();
    }
    _views.clear();
  }
}

/// One transport's share of a [_SharedListenPort], as a socket of its own.
///
/// Sends and socket options go to the shared socket — the transports that
/// share a port set the same options on it. Receives come from this view's
/// own inbox, so one transport reading a datagram does not take it from
/// another, and [close] releases this share rather than the port.
class _ListenPortView extends Stream<RawSocketEvent>
    implements RawDatagramSocket {
  _ListenPortView(this._port);

  final _SharedListenPort _port;
  final StreamController<RawSocketEvent> _events = StreamController();
  final Queue<Datagram> _inbox = Queue();
  bool _sent = false;
  bool _closed = false;

  RawDatagramSocket get _socket => _port.socket;

  void _deliver(Datagram datagram) {
    if (_closed) return;
    _inbox.add(datagram);
    _events.add(RawSocketEvent.read);
  }

  void _end() {
    if (_closed) return;
    _closed = true;
    _inbox.clear();
    _events.add(RawSocketEvent.closed);
    unawaited(_events.close());
  }

  @override
  StreamSubscription<RawSocketEvent> listen(
    void Function(RawSocketEvent event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) => _events.stream.listen(
    onData,
    onError: onError,
    onDone: onDone,
    cancelOnError: cancelOnError,
  );

  @override
  int send(List<int> buffer, InternetAddress address, int port) {
    if (_closed) return 0;
    _sent = true;
    return _socket.send(buffer, address, port);
  }

  @override
  Datagram? receive() => _inbox.isEmpty ? null : _inbox.removeFirst();

  @override
  void close() {
    if (_closed) return;
    _end();
    _port._detach(this);
  }

  @override
  int get port => _socket.port;
  @override
  InternetAddress get address => _socket.address;
  @override
  bool get broadcastEnabled => _socket.broadcastEnabled;
  @override
  set broadcastEnabled(bool value) => _socket.broadcastEnabled = value;
  @override
  bool get readEventsEnabled => _socket.readEventsEnabled;
  @override
  set readEventsEnabled(bool value) => _socket.readEventsEnabled = value;
  @override
  bool get writeEventsEnabled => _socket.writeEventsEnabled;
  @override
  set writeEventsEnabled(bool value) => _socket.writeEventsEnabled = value;
  @override
  bool get multicastLoopback => _socket.multicastLoopback;
  @override
  set multicastLoopback(bool value) => _socket.multicastLoopback = value;
  @override
  int get multicastHops => _socket.multicastHops;
  @override
  set multicastHops(int value) => _socket.multicastHops = value;
  @override
  NetworkInterface? multicastInterface;
  @override
  void joinMulticast(InternetAddress group, [NetworkInterface? interface]) =>
      _socket.joinMulticast(group, interface);
  @override
  void leaveMulticast(InternetAddress group, [NetworkInterface? interface]) =>
      _socket.leaveMulticast(group, interface);
  @override
  Uint8List getRawOption(RawSocketOption option) =>
      _socket.getRawOption(option);
  @override
  void setRawOption(RawSocketOption option) => _socket.setRawOption(option);
}
