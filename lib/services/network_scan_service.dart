// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// Abstract local-network discovery. Implementations:
//   - RealNetworkScanService (mDNS via multicast_dns, SSDP via raw UDP)
//   - MockNetworkScanService (simulated devices for demo mode)

import '../core/error_text.dart';
import '../models/network_device.dart';

/// Raised on the [NetworkScanService.scan] stream when an Apple platform's
/// scan either observed the local-network gate directly or heard nothing at
/// all.
///
/// iOS 14+ gates multicast and local-network traffic behind a permission the
/// system prompts for on first use. Sometimes a denial IS observable: while the
/// permission is off or the first-use prompt is still up, a `sendto()` fails
/// with EHOSTUNREACH (errno 65), which the scan detects and reports here with
/// confidence. But not always — a build signed without the multicast
/// entitlement, or probes that left over cellular/VPN, produce plain silence
/// instead, and so does a genuinely empty network. The scan cannot tell those
/// apart after the fact.
///
/// So the message leads with what was observed ("Nothing answered ...") and
/// offers the likely cause rather than asserting a denial: staying quiet would
/// put a user whose permission really is off in front of an empty list with
/// nothing to act on, and asserting a denial would tell a user on an empty
/// network to change a setting that is already correct. The UI renders this
/// message as guidance, not as a headline claim (see WifiScanScreen).
///
/// A separate type from [NetworkUnavailableException] so the UI can offer the
/// settings path only where that gate exists.
class LocalNetworkDeniedException implements UserFacingException {
  @override
  final String message;
  const LocalNetworkDeniedException([
    this.message =
        'Nothing answered on this network. If Local Network '
        'access is off for Liberated Bread, the replies are blocked before '
        'they reach it — check Settings, then scan again.',
  ]);

  @override
  String toString() => message;
}

/// Raised when there is no usable network to scan — no Wi-Fi, or an interface
/// with no multicast route.
class NetworkUnavailableException implements UserFacingException {
  @override
  final String message;
  const NetworkUnavailableException([
    this.message = 'No Wi-Fi network. Join one, then scan again.',
  ]);

  @override
  String toString() => message;
}

/// Discovery of devices on the local network.
abstract class NetworkScanService {
  /// Discover devices, emitting each as it is found (and again as more is
  /// learned about it, the same way the BLE scan re-emits on change).
  ///
  /// Asks the network, not hosts: it sends queries that any device may answer.
  /// The one connection it opens is to a device that just answered, whose
  /// spec names a document to read its name from (a Roku's
  /// `/query/device-info`), and that is a plain GET.
  ///
  /// [extraSearchTargets] are vendor-specific SSDP search targets to query
  /// alongside the standard `ssdp:all`, deduplicated by the implementation.
  /// They exist because `ssdp:all` is not the whole story: a Roku answers
  /// M-SEARCH for `roku:ecp` and nothing else, so a scan that only asks the
  /// standard question never hears one. The caller supplies them from the
  /// spec catalogue's `ssdp_search_targets` — the scan layer itself knows no
  /// product names.
  ///
  /// [extraMdnsServiceTypes] are the exact DNS-SD service types the catalogue
  /// declares (`_snapmaker._tcp.local.`), queried directly in addition to the
  /// `_services._dns-sd._udp.local` meta-query. The mDNS counterpart of
  /// [extraSearchTargets], and for the same reason: a responder that ignores
  /// the meta-query — a Snapmaker U1's embedded zeroconf is one — is invisible
  /// unless the scan asks for its own `_vendor._tcp` by name. Also supplied
  /// from the spec catalogue (`mdns_service_type`); deduplicated by the
  /// implementation.
  Stream<NetworkDevice> scan({
    Duration timeout,
    List<String> extraSearchTargets,
    List<String> extraMdnsServiceTypes,
  });

  /// Stop an in-progress scan.
  Future<void> stopScan();
}
