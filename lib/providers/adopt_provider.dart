// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async' show Timer;

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/log.dart';
import '../services/adopt_service.dart';
import '../services/spec_codec.dart';
import '../services/wifi_network_scanner.dart';
import 'device_spec_match_provider.dart';
import 'network_control_provider.dart' show lifxControlClientProvider;
import 'spec_codec_provider.dart';

/// The service that drives the two adoption conversations. A provider so a test
/// can substitute one whose transports answer from canned bytes.
final adoptServiceProvider = Provider<AdoptService>((ref) {
  return AdoptService(
    codec: ref.watch(specCodecProvider),
    // Reuse the app's shared LIFX UDP client — the same one control uses.
    lifx: ref.watch(lifxControlClientProvider),
  );
});

/// The OS Wi-Fi network reader behind the "a setup network is nearby" hint.
final wifiNetworkScannerProvider = Provider<WifiNetworkScanner>(
  (ref) => WifiNetworkScanner(),
);

/// One adoptable device family, pairing the catalogue's softap profile with the
/// matched-spec YAML the flow needs to render its setup requests.
class AdoptableDevice {
  final SoftApProfileDto profile;
  final String specYaml;

  /// The conversation this family speaks, resolved from the profile's method
  /// type. Only families the app can drive are kept (see
  /// [adoptableDevicesProvider]).
  final AdoptFamily family;

  const AdoptableDevice({
    required this.profile,
    required this.specYaml,
    required this.family,
  });
}

/// Every device family the app can adopt: the catalogue's softap profiles,
/// narrowed to the transports [AdoptService] implements and joined to their
/// spec YAML.
///
/// Data-driven, like the rest of the catalogue: a third adoptable family
/// arrives by adding a `softap_*` spec upstream and an [AdoptFamily] arm.
/// Join parsed specs by DISPLAY name — the only field the profile DTOs
/// carry, so two specs sharing one shadow each other here (the resolver
/// demoted names to fallback for exactly this). Duplicates resolve by
/// insertion order, exactly as [specEntriesByKey] documents for key
/// lookups: remote pack specs load after bundled ones, so on a collision
/// the pack's copy wins — which is the DELIBERATE duplicate, a pack
/// carrying a corrected copy of a bundled device. A first-wins reading
/// here briefly inverted that and silently handed adopt the stale bundled
/// spec. Until the profile DTOs carry a spec key, a same-name collision
/// between unrelated specs still shadows one of them.
///
/// Logged as ONE line per distinct set of collisions, not one per name and
/// not again on every rebuild: installing the default pack put a copy of
/// every device in, and the adopt screen logged 368 warnings each time it
/// opened, burying anything else in the log. A pack copy replacing a
/// bundled one is the expected case and is only debug; any other collision
/// (two bundled specs, or two from one pack) is a real clash and a warning.
@visibleForTesting
Map<String, CatalogueSpec> specsByDeviceName(List<CatalogueSpec> parsed) {
  final byName = <String, CatalogueSpec>{};
  final overridden = <String>{};
  final clashing = <String>{};
  for (final entry in parsed) {
    final name = entry.deviceName;
    final earlier = byName[name];
    if (earlier != null) {
      (isPackSpec(entry) && !isPackSpec(earlier) ? overridden : clashing).add(
        name,
      );
    }
    byName[name] = entry;
  }
  _logCollisions(overridden, clashing);
  return byName;
}

/// The last collision summary logged, so an unchanged catalogue is not
/// reported again each time the adopt screen rebuilds.
String? _lastCollisionSummary;

void _logCollisions(Set<String> overridden, Set<String> clashing) {
  String names(Set<String> set) {
    final sorted = set.toList()..sort();
    const shown = 5;
    return sorted.length <= shown
        ? sorted.join(', ')
        : '${sorted.take(shown).join(', ')} and ${sorted.length - shown} more';
  }

  final summary = '${names(overridden)}|${names(clashing)}';
  if (summary == _lastCollisionSummary) return;
  _lastCollisionSummary = summary;
  if (overridden.isNotEmpty) {
    Log.spec.debug(
      '${overridden.length} installed pack spec(s) replace a bundled spec of '
      'the same device name for adopt: ${names(overridden)}',
    );
  }
  if (clashing.isNotEmpty) {
    Log.spec.warning(
      '${clashing.length} device name(s) shared by unrelated specs; adopt '
      'takes the later copy of each: ${names(clashing)}',
    );
  }
}

/// Forget the last collision summary, so a test sees its own logging.
@visibleForTesting
void resetAdoptCollisionLog() => _lastCollisionSummary = null;

final adoptableDevicesProvider = FutureProvider<List<AdoptableDevice>>((
  ref,
) async {
  final catalogue = await ref.watch(specCatalogueProvider.future);
  final byName = specsByDeviceName(catalogue.specs);
  // Profiles come from the WINNING copies only. Generating them from every
  // parsed copy paired a card's profile (SSID prefix, gateway, ports) with a
  // different copy's YAML: the dedupe below keeps the first profile it sees
  // — the bundled one — while the name join hands back the pack's YAML, so an
  // installed pack override was shown wearing the bundled spec's identity.
  // By catalogue index: the parses are already held, so neither the YAML
  // (megabytes across the whole catalogue) nor a re-parse crosses the FFI.
  final profiles = await catalogue.softApProfiles([
    for (final e in byName.values) e.index,
  ]);

  final devices = <AdoptableDevice>[];
  final seen = <String>{};
  for (final profile in profiles) {
    final spec = byName[profile.specName];
    final family = AdoptFamily.fromMethodType(
      profile.methodType,
      protocolHandler: spec?.protocolHandler,
    );
    final yaml = spec?.yaml;
    // Skip a family the app cannot drive (a future softap_http device) rather
    // than offer a button that dead-ends. Skip a duplicate prefix so the hint
    // and the picker each list a family once.
    if (family == null || yaml == null) continue;
    if (!seen.add(profile.ssidPrefix.toLowerCase())) continue;
    devices.add(
      AdoptableDevice(profile: profile, specYaml: yaml, family: family),
    );
  }
  return devices;
});

/// One device family that is set up over Bluetooth rather than from a setup
/// network of its own: the catalogue's `ble_provisioning` profile joined to the
/// spec that declared it.
///
/// The softap sibling of [AdoptableDevice]. It carries no [AdoptFamily]: that
/// enum names the two conversations [AdoptService] itself speaks over a setup
/// AP, and a BLE provisioning conversation is a spec-named protocol handler
/// with its own service and screen (the sanctioned shape for a handshake too
/// stateful to declare). What the spec decides here is everything the UI shows
/// and scans for — the family's name, its icon, and the advertised name that
/// means "waiting to be set up".
class BleAdoptableDevice {
  final BleProvisioningProfileDto profile;
  final String specYaml;

  /// `protocol_handler` from the spec — which provisioning conversation this
  /// family speaks, and so which screen the card opens.
  final String? protocolHandler;

  const BleAdoptableDevice({
    required this.profile,
    required this.specYaml,
    required this.protocolHandler,
  });
}

/// Every device family the catalogue says is provisioned over BLE.
///
/// Unlike [adoptableDevicesProvider] this does NOT narrow to what the app can
/// drive: a card is only rendered for a family whose handler the adopt screen
/// knows, and that decision belongs to the screen (which owns the routing
/// table), not here.
final bleAdoptableDevicesProvider = FutureProvider<List<BleAdoptableDevice>>((
  ref,
) async {
  final catalogue = await ref.watch(specCatalogueProvider.future);
  // The same join, the same shadowing rule — one definition for both flows.
  final byName = specsByDeviceName(catalogue.specs);
  // Winning copies only, for the reason the softap join above gives: a
  // profile and the YAML beside it must come from the same spec.
  final profiles = await catalogue.bleProvisioningProfiles([
    for (final e in byName.values) e.index,
  ]);

  final devices = <BleAdoptableDevice>[];
  final seen = <String>{};
  for (final profile in profiles) {
    final spec = byName[profile.specName];
    if (spec == null) continue;
    // One card per advertised name: two specs in a product family that share a
    // setup peripheral are one thing to the user.
    if (!seen.add(profile.advertisedName.toLowerCase())) continue;
    devices.add(
      BleAdoptableDevice(
        profile: profile,
        specYaml: spec.yaml,
        protocolHandler: spec.protocolHandler,
      ),
    );
  }
  return devices;
});

/// Whether a BLE peripheral advertising [advertisedName] is some family's
/// setup-mode unit — and if so, which. Null when it is an ordinary device.
///
/// The one place the "is this waiting to be set up" question is answered, so
/// the BLE device screen and the setup screen's own scan agree, and neither
/// spells a product's advertised name in Dart.
///
/// autoDispose WITH a grace hold, which is the shape that gets both halves
/// right. A plain autoDispose entry can be torn down while its future is
/// still in flight — the setup screen asks per scan advertisement with
/// `ref.read(...future)` and no lasting listener, so the answer was never
/// delivered and the peripheral silently never joined the found list. But
/// keeping every entry forever retains one record per DISTINCT advertised
/// name, and a name-rotating advertiser makes that unbounded for the life
/// of the process. The keepAlive link holds each entry long past any
/// in-flight read and a scan's worth of re-asks, then lets it go.
final bleSetupModeMatchProvider = FutureProvider.autoDispose
    .family<BleAdoptableDevice?, String>((ref, advertisedName) async {
      final link = ref.keepAlive();
      final expiry = Timer(const Duration(minutes: 5), link.close);
      ref.onDispose(expiry.cancel);
      // Every watch before the first await, as the scan and catalogue
      // providers do: a watch taken after one throws when the scope was
      // disposed meanwhile (a screen closed, a test ended).
      final codec = ref.watch(specCodecProvider);
      final devices = await ref.watch(bleAdoptableDevicesProvider.future);
      if (devices.isEmpty) return null;
      final index = await codec.matchBleProvisioningName(
        profiles: devices.map((d) => d.profile).toList(),
        advertisedName: advertisedName,
      );
      return index == null ? null : devices[index];
    });

/// How often [nearbySetupNetworkProvider] re-reads the OS Wi-Fi list. A
/// provider so a test can shorten it; production never overrides it.
final nearbySetupPollIntervalProvider = Provider<Duration>(
  (ref) => const Duration(seconds: 5),
);

/// The adoptable family whose setup network the OS can currently see, or null.
///
/// The signal behind the spinning icon: it polls the OS Wi-Fi list on a slow
/// cadence and reports the first adoptable device whose SSID prefix matches
/// something in the air. Emits null immediately and forever on a platform that
/// cannot enumerate Wi-Fi (iOS, desktop), so the icon simply never animates
/// there rather than misleading.
final nearbySetupNetworkProvider = StreamProvider.autoDispose<AdoptableDevice?>((
  ref,
) async* {
  final scanner = ref.watch(wifiNetworkScannerProvider);
  if (!scanner.isSupported) {
    yield null;
    return;
  }
  final codec = ref.watch(specCodecProvider);
  final interval = ref.watch(nearbySetupPollIntervalProvider);
  // Observed by the polling loop below. Cancelling an async* generator only
  // takes effect at its next `yield`, and this one yields only when the match
  // CHANGES — so once the provider was disposed with a stable answer (no setup
  // network in sight is the common one) the loop never reached a yield, the
  // periodic stream underneath it was never cancelled, and the Wi-Fi scan
  // channel was polled every five seconds for the life of the process, once
  // more per visit to the adopt screen. The flag ends the periodic stream at
  // its next tick instead, which cancels its timer.
  var disposed = false;
  ref.onDispose(() => disposed = true);
  final devices = await ref.watch(adoptableDevicesProvider.future);
  if (devices.isEmpty) {
    yield null;
    return;
  }
  final profiles = devices.map((d) => d.profile).toList();

  Future<AdoptableDevice?> poll() async {
    final ssids = await scanner.visibleSsids();
    for (final ssid in ssids) {
      final index = await codec.matchSoftApSsid(profiles: profiles, ssid: ssid);
      if (index != null) return devices[index];
    }
    return null;
  }

  // Emit the first poll now, then re-poll on a slow cadence — a cheap cache
  // read, not a scan — emitting only when the match changes so a listener does
  // not rebuild every interval for a hint that has not moved.
  var match = await poll();
  yield match;
  var lastPrefix = match?.profile.ssidPrefix;
  await for (final _ in Stream<void>.periodic(
    interval,
  ).takeWhile((_) => !disposed)) {
    match = await poll();
    if (disposed) return;
    final prefix = match?.profile.ssidPrefix;
    if (prefix != lastPrefix) {
      lastPrefix = prefix;
      yield match;
    }
  }
});
