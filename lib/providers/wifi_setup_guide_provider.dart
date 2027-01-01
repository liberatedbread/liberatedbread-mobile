// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:io' show InternetAddress, InternetAddressType;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/spec_codec.dart';
import 'adopt_provider.dart';
import 'device_spec_match_provider.dart';
import 'spec_codec_provider.dart';

/// The Wi-Fi setup mechanisms the app walks someone through rather than
/// performs.
///
/// `softap_soap` (Wemo) and a LIFX `softap_udp` are missing on purpose: the
/// app speaks those conversations itself ([AdoptService]). Everything here is
/// a route whose hand-over the catalogue describes in prose, or not at all —
/// see [wifiSetupGuideProvider] for why none of them is driven.
const guidedWifiSetupTypes = {
  'softap_http',
  'softap_mqtt',
  'softap_udp',
  'smartconfig',
  'wps',
};

/// One way of getting a device onto Wi-Fi, as its spec describes it.
@immutable
class WifiSetupRoute {
  /// `softap_http`, `smartconfig`, … — one of [guidedWifiSetupTypes].
  final String methodType;

  /// What the spec calls the route, when it lists more than one.
  final String? name;

  /// `primary` / `alternative` / `variant` / `historical`.
  final String? role;
  final String? description;
  final List<SetupStepDto> steps;

  /// The setup network's facts (its name, passphrase, the device's address on
  /// it), when the spec states them and they can be tied to THIS route — see
  /// [profilesForRoutes]. Null for a route with no setup network of its own
  /// (SmartConfig, WPS) and for a spec that names none.
  final SoftApProfileDto? profile;

  const WifiSetupRoute({
    required this.methodType,
    this.name,
    this.role,
    this.description,
    this.steps = const [],
    this.profile,
  });

  /// The device's own setup page, when the spec says there is one a browser
  /// can open: a `softap_http` route whose documented address is a literal IP
  /// and whose documented port is a web port (or unstated).
  ///
  /// Deliberately narrow. Several specs file a non-HTTP conversation under
  /// `softap_http` for want of a better type — TP-Link's is its own cipher on
  /// TCP 9999 — and a gateway is sometimes prose ("192.168.5.1 (default;
  /// unverified)"). A button that opens a page which never loads, while the
  /// phone is on a network with no way out, is worse than no button.
  Uri? get setupPage {
    final profile = this.profile;
    if (methodType != 'softap_http' || profile == null) return null;
    // A hand-over under a cipher is an API for the maker's app, not a form:
    // Rachio's Gen 2 answers on 192.168.10.1 with a Curve25519 session and
    // has no page to open.
    final cipher = (profile.credentialEncryption ?? '').trim().toLowerCase();
    if (cipher.isNotEmpty && cipher != 'none') return null;
    final host = (profile.gatewayIp ?? '').trim();
    final address = InternetAddress.tryParse(host);
    if (address == null || address.type != InternetAddressType.IPv4) {
      return null;
    }
    final port = profile.ports.isEmpty ? 80 : profile.ports.first;
    return switch (port) {
      80 => Uri(scheme: 'http', host: host, path: '/'),
      443 => Uri(scheme: 'https', host: host, path: '/'),
      _ => null,
    };
  }

  /// Whether the spec says the home network's passphrase crosses to the
  /// device unprotected (`credential_encryption.algorithm: none`). False when
  /// the spec is silent: silence is not a statement either way.
  bool get handoverIsUnencrypted =>
      (profile?.credentialEncryption ?? '').trim().toLowerCase() == 'none';
}

/// One device in the Wi-Fi setup guide.
@immutable
class WifiSetupGuideEntry {
  final String deviceName;
  final String manufacturer;
  final String? category;
  final String? pictogram;

  /// The guided routes, in the spec's reading order. Never empty.
  final List<WifiSetupRoute> routes;

  /// The spec's whole `device.setup`, for the full instructions page: the
  /// factory reset, the troubleshooting list, and any route that is not a
  /// Wi-Fi one.
  final SetupInstructionsDto instructions;

  const WifiSetupGuideEntry({
    required this.deviceName,
    required this.manufacturer,
    required this.category,
    required this.pictogram,
    required this.routes,
    required this.instructions,
  });

  /// Setup-network name prefixes across the routes, for the "is one in range"
  /// hint.
  Iterable<SoftApProfileDto> get profiles => [
    for (final route in routes) ?route.profile,
  ];
}

/// A plain-words name for a setup mechanism, for a card's subtitle.
String wifiSetupTypeLabel(String methodType) => switch (methodType) {
  'softap_http' => 'Its own setup network, then a setup page',
  'softap_mqtt' => 'Its own setup network',
  'softap_udp' => 'Its own setup network',
  'smartconfig' => 'Set up from the maker’s app',
  'wps' => 'The WPS button on your router',
  _ => 'Wi-Fi setup',
};

/// The guided routes one spec's instructions carry, in reading order, before
/// their setup-network facts are attached.
///
/// A stage is method-shaped (the Rust profile extractor reads it the same
/// way), and a staged route's Wi-Fi phase is the one that matters here: the
/// JuiceBox's three routes each open with the same `softap_http` stage. That
/// repetition is collapsed — the same named phase (or, unnamed, the same
/// mechanism with the same steps) is one thing to do, however many routes
/// begin with it.
@visibleForTesting
List<WifiSetupRoute> guidedRoutesOf(SetupInstructionsDto instructions) {
  final routes = <WifiSetupRoute>[];
  final seen = <String>{};
  // [stageName] is the phase's own name when the route came from a stage: a
  // spec that opens three routes with "Charger onto Wi-Fi" spells the steps
  // out once and abbreviates them after, so the name, not the wording, is
  // what says they are the same phase. The first telling is the full one.
  void add(WifiSetupRoute route, {String? stageName}) {
    final named = (stageName ?? '').trim();
    final key = [
      route.methodType,
      if (named.isNotEmpty) ...[
        'stage',
        named,
      ] else ...[
        for (final s in route.steps) s.action.trim(),
        if (route.steps.isEmpty) (route.description ?? '').trim(),
      ],
    ].join('\u0000');
    if (seen.add(key)) routes.add(route);
  }

  for (final method in instructions.methods) {
    final type = method.methodType;
    if (type != null && guidedWifiSetupTypes.contains(type)) {
      add(
        WifiSetupRoute(
          methodType: type,
          name: method.name,
          role: method.role,
          description: method.description,
          steps: method.steps,
        ),
      );
    }
    for (final stage in method.stages) {
      final stageType = stage.methodType;
      if (stageType == null || !guidedWifiSetupTypes.contains(stageType)) {
        continue;
      }
      add(
        WifiSetupRoute(
          methodType: stageType,
          name: stage.name ?? method.name,
          role: method.role,
          description: stage.description,
          steps: stage.steps,
        ),
        stageName: stage.name,
      );
    }
  }
  return routes;
}

bool _sameNetwork(SoftApProfileDto a, SoftApProfileDto b) =>
    a.ssidPrefix == b.ssidPrefix &&
    a.gatewayIp == b.gatewayIp &&
    listEquals(a.ports, b.ports) &&
    a.openNetwork == b.openNetwork &&
    a.passphraseSource == b.passphraseSource &&
    a.credentialEncryption == b.credentialEncryption;

/// Ties each of [routes] to the setup network the spec declared for it, out
/// of the spec's [profiles].
///
/// The two lists come from different readers — the routes from the
/// instructions (sorted into reading order), the profiles from the soft-AP
/// extractor (document order, and only for a method that names a network) —
/// and neither carries the other's index. So the join is by mechanism, and it
/// only answers when the answer cannot be wrong:
/// - the spec names ONE distinct network for that mechanism (repeated stages
///   collapse to one): every route of that mechanism is on it;
/// - or as many distinct networks as routes: they pair off in order.
/// Anything else leaves the route without facts, and the page falls back to
/// the spec's own steps, which state them in prose anyway. A wrong passphrase
/// beside the wrong route would be worse than none.
@visibleForTesting
List<WifiSetupRoute> profilesForRoutes(
  List<WifiSetupRoute> routes,
  List<SoftApProfileDto> profiles,
) {
  final distinctByType = <String, List<SoftApProfileDto>>{};
  for (final profile in profiles) {
    final list = distinctByType.putIfAbsent(profile.methodType, () => []);
    if (!list.any((p) => _sameNetwork(p, profile))) list.add(profile);
  }
  final taken = <String, int>{};
  return [
    for (final route in routes)
      () {
        final networks = distinctByType[route.methodType] ?? const [];
        final ofType = routes
            .where((r) => r.methodType == route.methodType)
            .length;
        final index = taken.update(
          route.methodType,
          (i) => i + 1,
          ifAbsent: () => 0,
        );
        final SoftApProfileDto? profile;
        if (networks.length == 1) {
          profile = networks.single;
        } else if (networks.length == ofType) {
          profile = networks[index];
        } else {
          profile = null;
        }
        return WifiSetupRoute(
          methodType: route.methodType,
          name: route.name,
          role: route.role,
          description: route.description,
          steps: route.steps,
          profile: profile,
        );
      }(),
  ];
}

/// Every device the catalogue says how to put on Wi-Fi by a route the app
/// does not perform itself, sorted by name — the "Follow a guide" half of the
/// adopt screen.
///
/// WHY NONE OF THESE IS DRIVEN. Sending someone's Wi-Fi password to a device
/// needs the exact request, and over the vendored catalogue no spec states
/// one. Most describe the hand-over in prose ("submit the home Wi-Fi
/// credentials"); several say outright that the payload was never captured
/// (Kasa's `set_stainfo`, the High-Flying form's field names). The one
/// structured request — WLED's `POST /settings/wifi` with `CS` and `PW0` —
/// names two fields of a settings form, and the spec's own note says to
/// treat them as "a convenience … not as a stable API": it does not say
/// which argument is the network name and which the passphrase except in
/// prose, nor what the form does with the fields it is not sent. A request
/// this app completes by inference is a guess made with a secret. So each
/// device gets the facts its spec does state — the setup network's name and
/// passphrase, the device's address on it, a button for its own setup page —
/// and its own steps. The day a spec states a complete hand-over, that
/// family moves to [adoptableDevicesProvider] and drops out of this list by
/// the test below.
///
/// Left out: a family the app adopts itself (it is on the same screen, one
/// section up), and a spec carrying a `malicious` advisory. Shadowing is
/// [specEntriesByKey]'s, as everywhere else.
final wifiSetupGuideProvider =
    FutureProvider.autoDispose<List<WifiSetupGuideEntry>>((ref) async {
      // Both watched before the first await: a watch after one throws if the
      // screen went away meanwhile.
      final catalogueFuture = ref.watch(specCatalogueProvider.future);
      final adoptableFuture = ref.watch(adoptableDevicesProvider.future);
      final catalogue = await catalogueFuture;
      final adoptable = await adoptableFuture;
      final driven = {for (final d in adoptable) d.profile.specName};

      final candidates = [
        for (final spec in specEntriesByKey(catalogue.specs).values)
          if (spec.identity.securityAdvisory?.severity != 'malicious' &&
              !driven.contains(spec.deviceName))
            spec,
      ];
      final indices = [for (final spec in candidates) spec.index];
      final setups = await catalogue.setupInstructions(indices);
      final profiles = await catalogue.softApProfiles(indices);
      final profilesByName = <String, List<SoftApProfileDto>>{};
      for (final profile in profiles) {
        profilesByName.putIfAbsent(profile.specName, () => []).add(profile);
      }

      final entries = <WifiSetupGuideEntry>[];
      for (final (i, spec) in candidates.indexed) {
        final setup = setups[i];
        if (setup == null) continue;
        final routes = guidedRoutesOf(setup);
        if (routes.isEmpty) continue;
        entries.add(
          WifiSetupGuideEntry(
            deviceName: spec.deviceName,
            manufacturer: spec.manufacturer,
            category: spec.identity.category,
            pictogram: spec.identity.pictogram,
            routes: profilesForRoutes(
              routes,
              profilesByName[spec.deviceName] ?? const [],
            ),
            instructions: setup,
          ),
        );
      }
      return entries..sort((a, b) {
        final byName = a.deviceName.toLowerCase().compareTo(
          b.deviceName.toLowerCase(),
        );
        return byName != 0
            ? byName
            : a.manufacturer.toLowerCase().compareTo(
                b.manufacturer.toLowerCase(),
              );
      });
    });

/// The guided device whose setup network the OS can currently see, or null.
///
/// The guided sibling of [nearbySetupNetworkProvider], with the same honesty:
/// null at once and for good where the OS will not list networks (iOS,
/// desktop). One read when the adopt screen opens rather than a poll — the
/// card that spins is the adoptable one; here the answer only moves a row to
/// the top with "in range now".
final nearbyGuidedSetupProvider =
    FutureProvider.autoDispose<WifiSetupGuideEntry?>((ref) async {
      final scanner = ref.watch(wifiNetworkScannerProvider);
      if (!scanner.isSupported) return null;
      final codec = ref.watch(specCodecProvider);
      final entries = await ref.watch(wifiSetupGuideProvider.future);
      final owners = <WifiSetupGuideEntry>[];
      final profiles = <SoftApProfileDto>[];
      for (final entry in entries) {
        for (final profile in entry.profiles) {
          owners.add(entry);
          profiles.add(profile);
        }
      }
      if (profiles.isEmpty) return null;
      for (final ssid in await scanner.visibleSsids()) {
        final index = await codec.matchSoftApSsid(
          profiles: profiles,
          ssid: ssid,
        );
        if (index != null) return owners[index];
      }
      return null;
    });
