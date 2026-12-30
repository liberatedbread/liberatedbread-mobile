// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0

import 'dart:io' show InternetAddress, InternetAddressType;

// Classification of Home Assistant base URLs, used by the setup screen to
// decide which remote-access hint to show (e.g. suggest Tailscale for
// LAN-only addresses).

/// Where a Home Assistant URL is reachable from.
enum HaUrlKind {
  /// Not parseable as an http/https URL with a host.
  invalid,

  /// A Tailscale address: `*.ts.net` MagicDNS name or a 100.64.0.0/10
  /// (CGNAT) tailnet IP. Reachable from anywhere on the tailnet.
  tailscale,

  /// A private/loopback/link-local IPv4 address, or a name only a home
  /// network resolves (a bare `homeassistant`, `*.home.arpa`) - only works
  /// on the home LAN.
  privateLan,

  /// An mDNS `.local` name - only works on the home LAN.
  mdnsLocal,

  /// A public name over plain HTTP - works remotely but unencrypted.
  publicHttp,

  /// A public name over HTTPS.
  publicHttps,
}

/// The example every [haUrlProblem] message points at.
const haUrlExample = 'http://homeassistant.local:8123';

/// Why [input] cannot be a Home Assistant base URL, as one sentence the user
/// can act on, or null when it can be.
///
/// Checked before connecting. A malformed address used to reach Uri.parse in
/// the API client, whose FormatException surfaced as "Something went wrong".
/// Several others parsed but could never work: a port of 99999, `user@`, a
/// `?query`, or `http:/ha.local`, which parses as the host "http".
String? haUrlProblem(String input) {
  final trimmed = input.trim();
  if (trimmed.isEmpty) return 'Enter the Home Assistant URL.';
  // Uri.tryParse tolerates embedded whitespace; a real URL never has any.
  if (trimmed.contains(RegExp(r'\s'))) {
    return 'The address cannot contain spaces. Enter it like $haUrlExample.';
  }
  final schemeEnd = trimmed.indexOf('://');
  if (schemeEnd < 0 &&
      RegExp(r'^https?:', caseSensitive: false).hasMatch(trimmed)) {
    return 'Start the address with http:// or https://, like $haUrlExample.';
  }
  if (schemeEnd >= 0) {
    final scheme = trimmed.substring(0, schemeEnd).toLowerCase();
    if (scheme != 'http' && scheme != 'https') {
      return 'Use an http:// or https:// address, like $haUrlExample.';
    }
  }
  final uri = Uri.tryParse(normalizeHaBaseUrl(trimmed));
  if (uri == null) {
    final rest = schemeEnd < 0 ? trimmed : trimmed.substring(schemeEnd + 3);
    final authority = rest.split('/').first;
    final colon = authority.indexOf(':');
    final badPort =
        !authority.contains('[') &&
        colon >= 0 &&
        !RegExp(r'^\d*$').hasMatch(authority.substring(colon + 1));
    return badPort
        ? 'The port must be a number, like :8123 in $haUrlExample.'
        : 'That is not a valid address. Enter it like $haUrlExample.';
  }
  final host = uri.host.toLowerCase();
  if (host.isEmpty || host == 'http' || host == 'https') {
    return 'Start the address with http:// or https://, like $haUrlExample.';
  }
  if (uri.hasPort && (uri.port < 1 || uri.port > 65535)) {
    return 'The port must be between 1 and 65535 (Home Assistant uses 8123).';
  }
  if (uri.userInfo.isNotEmpty || uri.hasQuery || uri.hasFragment) {
    return 'Enter only the server address, like $haUrlExample, without '
        'a user name, "?" or "#" part.';
  }
  if (!host.startsWith('[') && !_isHostName(host)) {
    return 'The server name is not valid. Check it for typos, or enter it '
        'like $haUrlExample.';
  }
  return null;
}

/// Dot-separated labels of letters, digits, `-` and `_`, none empty and none
/// starting or ending with `-`. An IPv4 literal passes as four labels.
bool _isHostName(String host) {
  if (InternetAddress.tryParse(host) != null) return true;
  final labels = host.split('.');
  // One trailing dot is a fully-qualified name.
  if (labels.length > 1 && labels.last.isEmpty) labels.removeLast();
  final label = RegExp(r'^[a-z0-9_](?:[a-z0-9_-]{0,61}[a-z0-9_])?$');
  return labels.every(label.hasMatch);
}

/// Classify a user-entered Home Assistant base URL.
HaUrlKind classifyHaUrl(String input) {
  if (haUrlProblem(input) != null) return HaUrlKind.invalid;
  final uri = Uri.parse(normalizeHaBaseUrl(input));
  final host = uri.host.toLowerCase();
  if (host.endsWith('.ts.net') || _isTailnetIpv4(host)) {
    return HaUrlKind.tailscale;
  }
  if (host.endsWith('.local')) return HaUrlKind.mdnsLocal;
  if (isPrivateIpv4(host) ||
      isPrivateIpv6(host) ||
      host == 'localhost' ||
      _isHomeNetworkName(host)) {
    return HaUrlKind.privateLan;
  }
  return uri.scheme == 'https' ? HaUrlKind.publicHttps : HaUrlKind.publicHttp;
}

/// Trim whitespace, default to `http://` when no scheme is given, and strip
/// any trailing slashes so webhook paths can be appended directly.
String normalizeHaBaseUrl(String input) {
  var url = input.trim();
  if (url.isEmpty) return url;
  if (!url.contains('://')) url = 'http://$url';
  while (url.endsWith('/')) {
    url = url.substring(0, url.length - 1);
  }
  return url;
}

/// True for RFC1918, loopback, and link-local IPv4 literals.
bool isPrivateIpv4(String host) {
  final octets = _ipv4Octets(host);
  if (octets == null) return false;
  final (a, b) = (octets[0], octets[1]);
  if (a == 10 || a == 127) return true;
  if (a == 172 && b >= 16 && b <= 31) return true;
  if (a == 192 && b == 168) return true;
  if (a == 169 && b == 254) return true;
  return false;
}

/// True for IPv6 literals that never leave the home network: loopback
/// (`::1`), link-local (`fe80::/10`) and unique-local (`fc00::/7`). An
/// `fd00::` Home Assistant used to be classed as public: told to check its
/// port forwarding when it failed, and warned about plain HTTP over the
/// internet on its own LAN.
///
/// Shared with the spec pack fetcher, which allows plain HTTP only to such a
/// host: one definition, so the two cannot drift on a security rule.
bool isPrivateIpv6(String host) {
  // Any zone id (`fe80::1%en0`) set aside.
  final address = InternetAddress.tryParse(host.split('%').first);
  if (address == null || address.type != InternetAddressType.IPv6) {
    return false;
  }
  if (address.isLoopback || address.isLinkLocal) return true;
  return (address.rawAddress[0] & 0xfe) == 0xfc;
}

/// A name only the home network's resolver answers: a single label with no
/// dot (`homeassistant`, `ha`: public DNS never resolves one) or the
/// RFC 8375 `home.arpa` zone. Treating these as public told a user on their
/// LAN to check their port forwarding. IPv6 literals (with `:`) are not
/// names.
bool _isHomeNetworkName(String host) =>
    (!host.contains('.') && !host.contains(':')) ||
    host == 'home.arpa' ||
    host.endsWith('.home.arpa');

/// True for the 100.64.0.0/10 CGNAT range Tailscale assigns tailnet IPs from.
bool _isTailnetIpv4(String host) {
  final octets = _ipv4Octets(host);
  if (octets == null) return false;
  return octets[0] == 100 && octets[1] >= 64 && octets[1] <= 127;
}

List<int>? _ipv4Octets(String host) {
  final parts = host.split('.');
  if (parts.length != 4) return null;
  final octets = <int>[];
  for (final part in parts) {
    final value = int.tryParse(part);
    if (value == null || value < 0 || value > 255) return null;
    octets.add(value);
  }
  return octets;
}
