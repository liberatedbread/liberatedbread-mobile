// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import '../core/hex.dart';
import 'package:flutter/foundation.dart';

/// How a network device was found.
///
/// Kept on the device rather than inferred, because the two protocols answer
/// different questions and a device found by both is better evidence than one
/// found by either.
enum NetworkDiscoverySource {
  /// mDNS / DNS-SD (Bonjour). How every modern local-first device announces
  /// itself; the specs' `mdns_service_type` is matched against this.
  mdns,

  /// SSDP / UPnP. Older, and the only way to find some devices at all — Wemo
  /// and the pre-2020 Hue bridges have no mDNS presence worth the name.
  ssdp,

  /// A vendor LAN-protocol probe the device answered — a directed broadcast
  /// that only devices speaking the protocol reply to (TP-Link Kasa's
  /// get_sysinfo on UDP 9999). Neither passive mDNS nor SSDP: the answer is
  /// itself the identification.
  lanProbe,

  /// Not discovered on this network at all: reported by a Home Assistant the
  /// user has connected, out of its own entity list.
  ///
  /// The one source whose devices the phone may be unable to reach. That is
  /// the point — a robot firewalled onto a VLAN the phone cannot route to
  /// still gets a full panel, because the commands travel to Home Assistant
  /// and Home Assistant talks to the robot. Anything keying off "we found it,
  /// so we can dial it" must not assume that here.
  homeAssistant,
}

/// Where a [NetworkDevice.name] came from, weakest first: when two sightings
/// of a host disagree, the later one here wins.
enum NetworkNameSource {
  /// Remembered from an earlier scan.
  cached,

  /// Announced: an mDNS instance name, or a field of a probe's reply. Usually
  /// what the owner typed, but a host has one per service and some are not
  /// for reading (`_raop._tcp` puts the MAC in front).
  advertised,

  /// The device's own answer to the question its spec says to ask.
  answered,
}

/// A device found on the local network.
///
/// The Wi-Fi counterpart of `IoTDevice`. Deliberately not the same class: a
/// network device has no RSSI and no connectable flag, and it has an address
/// that changes with DHCP rather than a hardware identity. Conflating them
/// would mean a pile of fields that are null for one half of the app.
@immutable
class NetworkDevice {
  /// IP address. Not an identity — DHCP reassigns it — but it is what a user
  /// recognises and what a client connects to.
  final String host;

  /// Service instance name (mDNS) or friendly name (SSDP), when advertised.
  final String name;

  /// How far to trust [name] over another sighting's. See [mergedWith].
  final NetworkNameSource nameSource;

  /// Hostname the device claims, e.g. `Lutron-083e013d.local`. Often carries a
  /// serial number, which makes it a far better identity than the address.
  final String? hostname;

  /// TCP port the advertised service listens on. In a merge an mDNS SRV
  /// port wins over one that merely restates the SSDP LOCATION, and within
  /// one transport the first sighting wins — so a device heard on both
  /// transports reads the same regardless of which answered first. Display
  /// material, not a contract; control paths use [controlPort].
  final int? port;

  /// The port from the SSDP `LOCATION` URL specifically, when this device
  /// was sighted over SSDP with one. Kept apart from [port] because the
  /// UPnP control path (setup.xml, SOAP) is only defined against this port:
  /// a device announcing `_http._tcp` on 80 over mDNS and its UPnP surface
  /// on 49153 must not have the merge order decide which one control uses.
  final int? ssdpPort;

  /// The path from the SSDP `LOCATION` URL — where the device says its UPnP
  /// description lives. Wemo's is `/setup.xml`; a Panasonic Viera's is
  /// `/nrc/ddd.xml`. Null for mDNS-only sightings, which have no such claim.
  final String? ssdpDescriptionPath;

  /// mDNS service types this device advertises, e.g. `_hue._tcp.local`.
  final List<String> serviceTypes;

  /// SSDP search targets this device answered to, e.g.
  /// `urn:Belkin:device:controllee:1`.
  final List<String> ssdpTargets;

  /// Vendor LAN protocols this device *answered* during discovery — Kasa's
  /// `tplink-smarthome`, set when a get_sysinfo broadcast probe got a reply.
  /// Unlike a passively-advertised service type, an answer is proof the device
  /// speaks the protocol, so the matcher treats it as a strong identifier.
  final List<String> answeredLanProtocols;

  /// SSDP `SERVER:` header — an OS/product string like
  /// `Unspecified, UPnP/1.0, Unspecified`. Free-form vendor text.
  final String? server;

  /// Key/value pairs from an mDNS TXT record. Devices publish model numbers,
  /// bridge ids and sometimes a MAC address here.
  final Map<String, String> txt;

  /// A finer glyph token this transport worked out from what the device SAID
  /// about itself at discovery — a UniFi camera's `UVC…` platform, a Kasa
  /// bulb's `IOT.SMARTBULB` mic_type — where the matched spec, shared across a
  /// product family, only carries a broad category. Preferred over the spec's
  /// pictogram by the scan tile. Null when the transport learned nothing finer.
  final String? pictogram;

  final Set<NetworkDiscoverySource> sources;
  final DateTime discoveredAt;

  const NetworkDevice({
    required this.host,
    required this.name,
    required this.sources,
    required this.discoveredAt,
    this.nameSource = NetworkNameSource.advertised,
    this.hostname,
    this.port,
    this.ssdpPort,
    this.ssdpDescriptionPath,
    this.serviceTypes = const [],
    this.ssdpTargets = const [],
    this.answeredLanProtocols = const [],
    this.server,
    this.ssdpUdn,
    this.txt = const {},
    this.pictogram,
  });

  /// The UPnP device UUID from an SSDP reply's `USN` header
  /// (`uuid:2f402f80-da50-11e1-9b23-001788102201`), when one was heard.
  ///
  /// Most UPnP stacks write the hardware address into the UUID's last twelve
  /// digits, which on iOS — no ARP table, no neighbour cache — is the only
  /// hardware address a host on the network ever shows this app. The spec
  /// matcher compares it against the address blocks a spec declares; see
  /// [hardwareAddressHint] for when it may be shown to the registry.
  final String? ssdpUdn;

  /// Where to send control traffic: the SSDP `LOCATION` port when this device
  /// answered SSDP, else whatever the one advertised service claimed.
  ///
  /// The contract [port] documents but cannot enforce, in one place, because
  /// reading [port] instead is a silent wrong answer rather than a crash. A
  /// device that answers both transports advertises unrelated mDNS services
  /// with ports of their own — a Roku TV publishes `_airplay._tcp` on 7000,
  /// `_display._tcp` on 7250 and `_hap._tcp` on 44003 while ECP lives on the
  /// LOCATION port 8060 — and [mergedWith] deliberately prefers the SRV port
  /// for display, so which of those [port] ends up holding is decided by
  /// whichever service type resolved first. None of them answer ECP: the
  /// AirPlay port replies 403 to a keypress, which reads exactly like the
  /// device-side "Control by mobile apps" gate, so the wrong port does not
  /// even fail honestly.
  ///
  /// mDNS-only sightings (a Kasa plug's probe reply, a LIFX strip) have no
  /// [ssdpPort] and fall through to [port], which for them IS the control
  /// port.
  int? get controlPort => ssdpPort ?? port;

  /// What to call this in a list: the advertised name, else the hostname with
  /// its `.local` suffix trimmed, else the bare address.
  String get displayName {
    if (name.isNotEmpty) return name;
    final host = hostname;
    if (host != null && host.isNotEmpty) return stripLocalSuffix(host);
    return this.host;
  }

  /// A MAC address the device published in its TXT record, if any.
  ///
  /// Worth looking for: it is the one thing on the network side that can be
  /// run through the IEEE registry, and unlike the IP it does not move.
  String? get advertisedMac {
    // Deliberately NOT 'id': HomeKit accessories publish `id=XX:XX:...` in
    // _hap._tcp TXT records, and that is a randomly generated accessory
    // identifier, not a hardware address. It is MAC-shaped, so the registry
    // happily names whichever company owns the block it lands in — a confident
    // lie about who made the device, from a value that means nothing.
    for (final key in const ['mac', 'macaddr', 'macaddress', 'bridgeid']) {
      final value = txt[key];
      if (value == null) continue;
      final hex = normalizeMacHex(value);
      if (hex == null) continue;
      if (hex.length == 12) return _colonize(hex);
      // A Hue bridge publishes `bridgeid` as an EUI-64: the 48-bit address with
      // FFFE spliced into the middle. Dropping those four digits recovers the
      // real address — truncating to the first twelve, which is the obvious
      // wrong move, yields FF:FE in the middle and resolves to nothing.
      if (hex.length == 16 && hex.substring(6, 10) == 'FFFE') {
        return _colonize(hex.substring(0, 6) + hex.substring(10));
      }
    }
    return null;
  }

  /// The address to ask the IEEE registry about: [advertisedMac], else the
  /// node field of a time-based UPnP UUID.
  ///
  /// Only a version-1 UUID, and only with the multicast bit clear. RFC 4122
  /// defines that node as the generating host's MAC, and requires the bit set
  /// when it is random instead — so those twelve digits are an address by
  /// specification, not by habit. A UUID of any other version may end in
  /// anything, and naming a company from it would be the confident lie
  /// [advertisedMac] refuses to tell about HomeKit's `id`.
  String? get hardwareAddressHint {
    final direct = advertisedMac;
    if (direct != null) return direct;
    final node = upnpTimeBasedNode(ssdpUdn);
    return node == null ? null : _colonize(node);
  }

  static String _colonize(String hex) => [
    for (var i = 0; i < hex.length; i += 2) hex.substring(i, i + 2),
  ].join(':');

  /// This sighting's port when it says more than the SSDP LOCATION did —
  /// i.e. an mDNS SRV port. See [mergedWith].
  int? get _servicePort => port != null && port != ssdpPort ? port : null;

  /// Whether to keep this name over [other]'s: the better source, else the one
  /// heard first, so a row does not change its title mid-scan for nothing.
  bool _namesBetterThan(NetworkDevice other) =>
      name.isNotEmpty &&
      (other.name.isEmpty || nameSource.index >= other.nameSource.index);

  /// Merge another sighting of the same host, so a device answering on both
  /// mDNS and SSDP becomes one row carrying everything both said.
  NetworkDevice mergedWith(NetworkDevice other) => NetworkDevice(
    host: host,
    name: _namesBetterThan(other) ? name : other.name,
    nameSource: _namesBetterThan(other) ? nameSource : other.nameSource,
    hostname: hostname ?? other.hostname,
    // A port that is not just the LOCATION port restated came from an
    // mDNS SRV record — the more specific claim, and preferring it keeps
    // the merged row independent of which transport answered first.
    port: _servicePort ?? other._servicePort ?? port ?? other.port,
    ssdpPort: ssdpPort ?? other.ssdpPort,
    ssdpDescriptionPath: ssdpDescriptionPath ?? other.ssdpDescriptionPath,
    serviceTypes: {...serviceTypes, ...other.serviceTypes}.toList(),
    ssdpTargets: {...ssdpTargets, ...other.ssdpTargets}.toList(),
    answeredLanProtocols: {
      ...answeredLanProtocols,
      ...other.answeredLanProtocols,
    }.toList(),
    server: server ?? other.server,
    ssdpUdn: ssdpUdn ?? other.ssdpUdn,
    txt: {...other.txt, ...txt},
    pictogram: pictogram ?? other.pictogram,
    sources: {...sources, ...other.sources},
    // The first sighting is when this device was discovered.
    discoveredAt: discoveredAt.isBefore(other.discoveredAt)
        ? discoveredAt
        : other.discoveredAt,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is NetworkDevice && host == other.host;

  @override
  int get hashCode => host.hashCode;

  /// Whether two sightings say the same thing about what the device is —
  /// everything matching reads or the row renders, and nothing that merely
  /// changes with time.
  ///
  /// `sources` and `server` are in here because the UI shows them: the
  /// transport label is derived from `sources`, and the details sheet prints
  /// `server`. They were left out on the grounds that neither is *identity*,
  /// which is true and was the wrong test — the coalescer uses this to decide
  /// whether the row needs redrawing, so anything visible belongs. A device
  /// already known over mDNS that then answered SSDP with a `SERVER` header
  /// and no `ST`/`NT` (which the header parser deliberately tolerates) merged
  /// correctly in the map and then reported "nothing changed", leaving the row
  /// labelled "mDNS" for the rest of the scan.
  ///
  /// `discoveredAt` stays out: it is the one field that moves on its own.
  bool hasSameIdentity(NetworkDevice other) =>
      other.host == host &&
      other.name == name &&
      other.hostname == hostname &&
      other.port == port &&
      other.ssdpPort == ssdpPort &&
      other.ssdpDescriptionPath == ssdpDescriptionPath &&
      other.server == server &&
      other.ssdpUdn == ssdpUdn &&
      setEquals(other.sources, sources) &&
      listEquals(other.serviceTypes, serviceTypes) &&
      listEquals(other.ssdpTargets, ssdpTargets) &&
      listEquals(other.answeredLanProtocols, answeredLanProtocols) &&
      other.pictogram == pictogram &&
      mapEquals(other.txt, txt);
}

final RegExp _uuid = RegExp(
  r'^(?:uuid:)?([0-9a-f]{8})-([0-9a-f]{4})-([0-9a-f]{4})-([0-9a-f]{4})-([0-9a-f]{12})$',
  caseSensitive: false,
);

/// The device UUID out of an SSDP `USN` header: `uuid:…` up to the `::` that
/// introduces the search target. Null for a header that carries no UUID
/// (`uuid:Upnp-BasicDevice-1_0-…` is common, and is not one).
String? upnpUdnFromUsn(String? usn) {
  if (usn == null) return null;
  final udn = usn.split('::').first.trim();
  return _uuid.hasMatch(udn) ? udn : null;
}

/// The node field of a version-1 (time-based) UPnP UUID with the multicast
/// bit clear, as twelve upper-case hex digits — the generating host's MAC by
/// RFC 4122. Null for any other UUID.
String? upnpTimeBasedNode(String? udn) {
  if (udn == null) return null;
  final m = _uuid.firstMatch(udn.trim());
  if (m == null) return null;
  if (!m.group(3)!.startsWith('1')) return null;
  final node = m.group(5)!.toUpperCase();
  final firstOctet = int.parse(node.substring(0, 2), radix: 16);
  return firstOctet.isOdd ? null : node;
}

final RegExp _localSuffix = RegExp(r'\.local\.?$');

/// Drop a DNS name's `.local`/`.local.` suffix for display. One rule shared by
/// [NetworkDevice.displayName] and the Wi-Fi screen's service-type labels — the
/// Rust matcher keeps its own `normalize_service_type` as the comparison-side
/// counterpart.
String stripLocalSuffix(String name) => name.replaceAll(_localSuffix, '');
