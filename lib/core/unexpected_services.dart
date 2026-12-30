// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// What a device exposes that its matched spec does not describe.
//
// A spec is written from one unit, one firmware, one region. The next unit off
// the line may carry an OTA service the author never saw, or announce a second
// mDNS type for a feature the spec has no entity for yet. Those are exactly the
// gaps a spec author wants to hear about, and the app is the only thing that
// ever sees them — so it notices, and asks the user whether to tell us.
//
// Pure functions, no I/O: the screens hand in what they discovered and what
// the spec declared, and get back the difference minus the noise.

import 'hex.dart';

/// GATT services that every peripheral carries and no spec needs to declare:
/// Generic Access (0x1800), Generic Attribute (0x1801) and Device Information
/// (0x180A). Reporting them would put a banner on every device in the
/// catalogue. In [normalizeUuid] form.
const Set<String> ubiquitousGattServices = {'1800', '1801', '180a'};

/// mDNS service types that say nothing about what a device IS: a web admin
/// page, an SSH daemon, a whole ecosystem's receiver (AirPlay, HomeKit, Cast,
/// Spotify). Real devices announce these alongside the one that identifies
/// them, and a spec that does not list them is not wrong.
///
/// Holds every mDNS row of upstream's `registries/shared-service-types.tsv`
/// (a test checks that) plus a few the registry does not list.
/// In [normalizeServiceType] form.
const Set<String> genericMdnsTypes = {
  '_airplay._tcp',
  '_amzn-alexa._tcp',
  '_companion-link._tcp',
  '_device-info._tcp',
  '_googlecast._tcp',
  '_hap._tcp',
  '_http._tcp',
  '_https._tcp',
  '_ipp._tcp',
  '_ipps._tcp',
  '_matter._tcp',
  '_matterc._udp',
  '_meshcop._udp',
  '_pdl-datastream._tcp',
  '_printer._tcp',
  '_raop._tcp',
  '_services._dns-sd._udp',
  '_workstation._tcp',
  // Not in the registry.
  '_afpovertcp._tcp',
  '_sftp-ssh._tcp',
  '_smb._tcp',
  '_spotify-connect._tcp',
  '_ssh._tcp',
};

/// SSDP targets that name a protocol or an installed app, not a device. Same
/// registry, same test. In [normalizeSsdpTarget] form.
const Set<String> genericSsdpTargets = {
  'ssdp:all',
  'upnp:rootdevice',
  'urn:dial-multiscreen-org:device:dial:1',
  'urn:dial-multiscreen-org:service:dial:1',
  'urn:schemas-upnp-org:device:basic:1',
  'urn:schemas-upnp-org:device:mediarenderer:1',
  'urn:schemas-upnp-org:device:mediaserver:1',
  // Not in the registry: the Netflix app's second-screen responder on smart
  // TVs, and the target every Roku answers beside `roku:ecp`.
  'roku:rtvaccel-<id>',
  'urn:mdx-netflix-com:service:target:3',
  'urn:schemas-upnp-org:device:mdxdevice:1',
};

bool _isGenericSsdpTarget(String target) =>
    genericSsdpTargets.contains(target) || target.startsWith('uuid:');

/// A MAC, with any separator (Cisco's dotted form too), and a UUID: masked
/// whole before the target is cut into tokens, which would leave most of
/// either behind.
final RegExp _mac = RegExp(
  r'(?<![0-9a-f])(?:(?:[0-9a-f]{2}[:\-_.]){5}[0-9a-f]{2}|'
  r'[0-9a-f]{4}\.[0-9a-f]{4}\.[0-9a-f]{4})(?![0-9a-f])',
  caseSensitive: false,
);
final RegExp _uuid = RegExp(
  r'(?<![0-9a-f])[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}(?![0-9a-f])',
  caseSensitive: false,
);
final RegExp _ipv4 = RegExp(r'(?<![\d.])\d{1,3}(?:\.\d{1,3}){3}(?![\d.])');

/// What sits between the tokens of a target.
final RegExp _tokenBreak = RegExp(r'[-_:.\s]+');

/// Whether [token] (lowercase) numbers one unit, judged as
/// `SvcReportResponse.redactKey` judges a reply key's tokens: six or more
/// hex digits with a digit among them (a MAC's tail, a long number); or a
/// serial, eight or more letters and digits with at least three digits.
/// A model number ("h5075", "energy2") is neither.
bool _isUnitToken(String token) {
  final digits = RegExp(r'\d').allMatches(token).length;
  if (digits == 0) return false;
  if (RegExp(r'^[0-9a-f]{6,}$').hasMatch(token)) return true;
  return digits >= 3 && RegExp(r'^[0-9a-z]{8,}$').hasMatch(token);
}

/// An SSDP target in comparison form: trimmed, lowercase, and with any
/// per-unit number (a serial, MAC, UUID or address) replaced by `<id>`.
///
/// A Roku answers `roku:rtvaccel-1234567890`, and the number is different on
/// every TV. Left in, it identifies the TV in a report that promises not to,
/// and brings a dismissed banner back for each one.
String normalizeSsdpTarget(String target) {
  final t = target.trim().toLowerCase();
  // Dropped whole by every caller, so not worth reshaping.
  if (t.startsWith('uuid:')) return t;
  return t
      .replaceAll(_mac, '<id>')
      .replaceAll(_uuid, '<id>')
      .replaceAll(_ipv4, '<id>')
      .splitMapJoin(
        _tokenBreak,
        onNonMatch: (token) => _isUnitToken(token) ? '<id>' : token,
      );
}

/// An mDNS type in comparison form: lowercase, no trailing dot, no `.local`
/// domain. `_Hue._tcp.local.` and `_hue._tcp` are the same announcement.
String normalizeServiceType(String type) {
  var t = type.trim().toLowerCase();
  if (t.endsWith('.')) t = t.substring(0, t.length - 1);
  if (t.endsWith('.local')) t = t.substring(0, t.length - '.local'.length);
  return t;
}

/// Discovered GATT service UUIDs the spec does not declare, in [normalizeUuid]
/// form, sorted and de-duplicated. Empty when the spec covers everything
/// worth mentioning.
List<String> unexpectedGattServices({
  required Iterable<String> declared,
  required Iterable<String> discovered,
}) {
  final known = {for (final u in declared) normalizeUuid(u)};
  return {
    for (final u in discovered)
      if (!known.contains(normalizeUuid(u)) &&
          !ubiquitousGattServices.contains(normalizeUuid(u)))
        normalizeUuid(u),
  }.toList()..sort();
}

/// Announced mDNS types the spec does not declare, in [normalizeServiceType]
/// form, sorted and de-duplicated.
List<String> unexpectedMdnsTypes({
  required Iterable<String> declared,
  required Iterable<String> announced,
}) {
  final known = {for (final t in declared) normalizeServiceType(t)};
  return {
    for (final t in announced)
      if (!known.contains(normalizeServiceType(t)) &&
          !genericMdnsTypes.contains(normalizeServiceType(t)))
        normalizeServiceType(t),
  }.toList()..sort();
}

/// Answered SSDP search targets the spec does not declare, in
/// [normalizeSsdpTarget] form, sorted and de-duplicated. [genericSsdpTargets]
/// and per-unit `uuid:` targets are never reported: the first name no device,
/// the second is a serial number.
List<String> unexpectedSsdpTargets({
  required Iterable<String> declared,
  required Iterable<String> answered,
}) {
  final known = {for (final t in declared) normalizeSsdpTarget(t)};
  return {
    for (final t in answered.map(normalizeSsdpTarget))
      if (!known.contains(t) && !_isGenericSsdpTarget(t)) t,
  }.toList()..sort();
}
