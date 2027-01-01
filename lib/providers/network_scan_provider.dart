// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/localthings.dart';
import '../core/log.dart';
import '../models/network_device.dart';
import '../services/mock_network_scan_service.dart';
import '../services/network_name_cache.dart';
import '../services/network_scan_service.dart';
import '../services/real_network_scan_service.dart';
import '../services/roomba_credential_store.dart';
import '../services/spec_codec.dart';
import 'ble_provider.dart' show isMockMode;
import 'device_spec_match_provider.dart';
import 'roomba_provider.dart' show roombaCredentialStoreProvider;
import 'saved_device_provider.dart' show sharedPreferencesProvider;
import 'scan_match_provider.dart';
import 'spec_codec_provider.dart';

/// Provides the local-network discovery implementation (real or mock).
final networkScanServiceProvider = Provider<NetworkScanService>((ref) {
  if (isMockMode) return MockNetworkScanService();
  // The codec runs the Kasa cipher on the discovery datagram; without it the
  // Kasa broadcast transport simply does not run.
  final service = RealNetworkScanService(
    codec: ref.read(specCodecProvider),
    // The catalogue's own UDP probes, for the devices with no hand-written
    // transport. Read lazily, per scan: the catalogue loads asynchronously
    // while the first screen builds, so a scan that starts before it is
    // ready waits for it here — the other transports run meanwhile, and the
    // scan service races this against its own stop so a stopped scan does
    // not wait on the load. A catalogue that fails to load answers with no
    // probes and the scan is one transport lighter, which is what it was
    // before this existed.
    probeSource: () async {
      try {
        final catalogue = await ref.read(specCatalogueProvider.future);
        return await catalogue.udpBroadcastProbes();
      } catch (e) {
        Log.net.debug('catalogue probes unavailable: $e');
        return const [];
      }
    },
    nameQuerySource: () async =>
        (await ref.read(specCatalogueProvider.future)).ssdpNameQueries(),
    nameCache: _nameCache(ref),
    delimitedFieldReader: (datagram) => ref
        .read(specCodecProvider)
        .parseSensemeDiscoveryReply(datagram: datagram),
    popledFieldReader: (datagram) => ref
        .read(specCodecProvider)
        .popledUdpDiscoveryFields(datagram: datagram),
    binaryFieldReader: (datagram) =>
        ref.read(specCodecProvider).binaryDiscoveryFields(datagram: datagram),
  );
  // Multicast sockets and the mDNS client outlive a widget if nobody closes
  // them, and a leaked bound socket keeps the radio awake.
  ref.onDispose(() => service.stopScan());
  return service;
});

/// The names earlier scans heard, or null where the app has no preferences
/// (a harness that did not supply them): a scan needs none.
NetworkNameCache? _nameCache(Ref ref) {
  try {
    return NetworkNameCache(ref.read(sharedPreferencesProvider));
  } catch (e) {
    Log.net.debug('no store for device names: $e');
    return null;
  }
}

/// The identifying half of a device found on the network.
///
/// Value-equal so the provider family caches per device rather than per
/// sighting — a host re-announcing the same records must not re-run matching.
@immutable
class NetworkIdentity {
  final String name;
  final String? hostname;
  final int? port;
  final List<String> serviceTypes;
  final List<String> ssdpTargets;
  final List<String> answeredLanProtocols;

  /// The device's mDNS TXT records. Part of the identity because they are
  /// part of the match: on a platform service type like `_esphomelib._tcp`
  /// the TXT records are the only thing that says WHICH device this is.
  final Map<String, String> txt;

  /// The hardware address the device published, when it published one.
  ///
  /// Part of the identity for the same reason the TXT records are: it is
  /// evidence the matcher weighs. Unlike everything else here it does not move
  /// — an IP is a lease, a hostname is whatever the owner typed, and the OUI
  /// names the company that built the thing. Read through
  /// [NetworkDevice.advertisedMac], which knows which TXT keys are a real
  /// address and which are HomeKit's random accessory id wearing the shape of
  /// one.
  final String? mac;

  /// The UPnP device UUID an SSDP reply carried, for the matcher to compare
  /// against a spec's declared address blocks. Not a MAC, and never shown to
  /// the registry as one — see [NetworkDevice.ssdpUdn].
  final String? ssdpUdn;

  const NetworkIdentity({
    required this.name,
    required this.hostname,
    required this.port,
    required this.serviceTypes,
    required this.ssdpTargets,
    required this.answeredLanProtocols,
    this.txt = const {},
    this.mac,
    this.ssdpUdn,
  });

  NetworkIdentity.of(NetworkDevice device)
    : name = device.name,
      hostname = device.hostname,
      port = device.port,
      serviceTypes = device.serviceTypes,
      ssdpTargets = device.ssdpTargets,
      answeredLanProtocols = device.answeredLanProtocols,
      txt = device.txt,
      mac = device.advertisedMac,
      ssdpUdn = device.ssdpUdn;

  @override
  bool operator ==(Object other) =>
      other is NetworkIdentity &&
      other.name == name &&
      other.hostname == hostname &&
      other.port == port &&
      other.mac == mac &&
      other.ssdpUdn == ssdpUdn &&
      listEquals(other.serviceTypes, serviceTypes) &&
      listEquals(other.ssdpTargets, ssdpTargets) &&
      listEquals(other.answeredLanProtocols, answeredLanProtocols) &&
      mapEquals(other.txt, txt);

  @override
  int get hashCode => Object.hash(
    name,
    hostname,
    port,
    mac,
    ssdpUdn,
    Object.hashAll(serviceTypes),
    Object.hashAll(ssdpTargets),
    Object.hashAll(answeredLanProtocols),
    // Unordered, to agree with mapEquals above. txt joined == without
    // joining hashCode, which parked every ESPHome node on a LAN in one
    // hash bucket as a Riverpod family key — the exact fan-out the txt
    // comparison exists to disambiguate.
    Object.hashAllUnordered(
      txt.entries.map((e) => Object.hash(e.key, e.value)),
    ),
  );
}

/// What the catalogue makes of one device on the network, or null when nothing
/// matched. The Wi-Fi twin of `scanGuessProvider`, sharing its reduction via
/// [ScanGuess.fromMatches] and its `autoDispose` reasoning — hosts come and go
/// with DHCP, and dead identities must not accumulate for the app's lifetime.
final networkGuessProvider = FutureProvider.autoDispose
    .family<ScanGuess?, NetworkIdentity>((ref, identity) async {
      // All watched before the first await, as in scanGuessProvider: a
      // watch after one throws once the scope has been disposed meanwhile.
      final catalogueFuture = ref.watch(specCatalogueProvider.future);
      final identitiesFuture = ref.watch(specIdentitiesProvider.future);
      final robots = ref.watch(roombaCredentialStoreProvider);
      final catalogue = await catalogueFuture;
      final identities = await identitiesFuture;
      if (identities.isEmpty) return null;

      final List<ScanMatch> matches;
      try {
        // Through the catalogue, which holds the identities — see
        // scanGuessProvider.
        matches = await catalogue.matchNetwork(
          NetworkDeviceDto(
            name: identity.name,
            hostname: identity.hostname,
            serviceTypes: identity.serviceTypes,
            ssdpTargets: identity.ssdpTargets,
            answeredLanProtocols: identity.answeredLanProtocols,
            port: identity.port,
            txt: identity.txt,
            mac: identity.mac,
            ssdpUdn: identity.ssdpUdn,
          ),
        );
      } catch (e) {
        // A scan must not fail because matching did.
        Log.spec.warning(
          'network matching failed for "${identity.hostname ?? identity.name}"',
          error: e,
        );
        return null;
      }
      // With the identities, as scanGuessProvider does: a pack copy that
      // shadows a bundled spec must speak for the row even when only the
      // bundled entry came back from the matcher.
      final guess = ScanGuess.fromMatches(
        withoutEcosystemOnlyMatches(matches, identity.serviceTypes),
        identities: identities,
      );
      // A Roomba that only iRobot's cloud can control may answer a scan just
      // like one that takes commands over the LAN. The number tells them apart.
      final index = guess?.specIndex;
      final number = identity.txt['sku'];
      if (index == null || number == null) return guess;
      final model = await catalogue.findModel(index, number);
      if (model == null || model.specApplies) return guess;
      return await _viaHomeAssistant(robots, identity.txt['blid'])
          ? guess
          : guess!.withUnreachableModel(model);
    });

/// Whether this robot was set up to go through Home Assistant. This app
/// controls such a robot, whatever its model does with a direct connection.
Future<bool> _viaHomeAssistant(
  RoombaCredentialStore robots,
  String? blid,
) async {
  if (blid == null) return false;
  try {
    return (await robots.credentials(blid))?.usesHomeAssistant ?? false;
  } catch (e) {
    // A scan must not fail because the keychain did.
    Log.hub.warning('could not read how a robot is reached', error: e);
    return false;
  }
}

/// Matter's own DNS-SD types. Every Matter node advertises one, whatever it
/// is — a plug, a bulb, or a smart speaker that is also a Matter controller
/// — so, like HomeKit's `_hap._tcp`, they say "speaks Matter" and never
/// which product.
const Set<String> _matterServiceTypes = {'_matter._tcp', '_matterc._udp'};

/// Types nearly everything advertises beside its real service, which say
/// nothing about what a host is.
///
/// `_hap._tcp` is here for the reason the Matter types are: HomeKit says
/// "speaks HomeKit", not which product. A Matter bridge that also advertises
/// HomeKit names nothing of its own, so it must still count as a host whose
/// only evidence is an ecosystem type.
const Set<String> _boilerplateServiceTypes = {
  ..._matterServiceTypes,
  '_hap._tcp',
  '_http._tcp',
  '_https._tcp',
  '_device-info._tcp',
  '_services._dns-sd._udp',
  '_workstation._tcp',
  '_sleep-proxy._udp',
};

String _bareServiceType(String raw) =>
    stripLocalSuffix(raw.trim().toLowerCase().replaceAll(RegExp(r'\.+$'), ''));

/// [matches] without the ones whose only evidence is a Matter service type,
/// when the host also advertises a service of its own.
///
/// The catalogue's generic Matter spec claims `_matter._tcp` outright, so a
/// speaker announcing `_spotify-connect._tcp` and, as a Matter controller,
/// `_matter._tcp` came back labelled a Matter device. A host whose only
/// service is Matter's is still recognised as one, and a spec that matched
/// on anything else (a hub's own type, a name, an address block) keeps its
/// match.
@visibleForTesting
List<ScanMatch> withoutEcosystemOnlyMatches(
  List<ScanMatch> matches,
  List<String> advertised,
) {
  final namesItself = advertised
      .map(_bareServiceType)
      .any((t) => t.isNotEmpty && !_boilerplateServiceTypes.contains(t));
  if (!namesItself) return matches;
  bool matterOnly(ScanMatch m) =>
      m.matchedServiceTypes.isNotEmpty &&
      m.matchedServiceTypes
          .map(_bareServiceType)
          .every(_matterServiceTypes.contains) &&
      !m.matchedByNamePrefix &&
      m.matchedMacPrefix == null;
  return [
    for (final m in matches)
      if (!matterOnly(m)) m,
  ];
}

/// A network device paired with what the catalogue makes of it.
typedef RankedNetworkDevice = Ranked<NetworkDevice>;

/// Split network devices, breaking ties by display name: there is no signal
/// strength here, and a stable order matters more — mDNS and SSDP answer at
/// wildly different speeds, and rows must not shuffle under a finger.
///
/// Three groups rather than the BLE tab's two. A LAN is full of things the
/// catalogue recognises and this app does not drive — office printers, a NAS,
/// the router — and filing them with the anonymous hosts made "a printer this
/// app can print to" and "a printer it can only name" look like the same kind
/// of row, a section apart from nothing. `recognized` is those: an
/// `identify_only` match the catalogue is sure of. (The BLE tab keeps two
/// groups because its identify-only specs are, today, all security warnings,
/// which must not be tucked into a quieter section.)
({
  List<RankedNetworkDevice> likelySupported,
  List<RankedNetworkDevice> recognized,
  List<RankedNetworkDevice> other,
})
rankNetworkDevices(
  List<NetworkDevice> devices,
  ScanGuess? Function(NetworkDevice device) guessFor,
) {
  final ranked = rankDevices(
    devices,
    guessFor,
    (a, b) => a.device.displayName.toLowerCase().compareTo(
      b.device.displayName.toLowerCase(),
    ),
  );
  bool isRecognized(RankedNetworkDevice r) {
    // No spec names it, but the app does: the LocalThings suggestion already
    // says a Home Assistant was found, and the list filed that same server
    // under "Other devices".
    if (r.guess == null && isHomeAssistantServer(r.device)) return true;
    final guess = r.guess;
    return guess != null &&
        guess.isIdentifyOnly &&
        !guess.isSecurityWarning &&
        guess.confidence != MatchConfidence.possible;
  }

  return (
    likelySupported: ranked.likelySupported,
    recognized: ranked.other.where(isRecognized).toList(),
    other: ranked.other.where((r) => !isRecognized(r)).toList(),
  );
}
