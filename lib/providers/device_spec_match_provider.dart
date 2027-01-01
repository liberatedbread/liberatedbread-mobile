// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/hex.dart';
import '../core/log.dart';
import '../models/ble_discovered_service.dart';
import '../models/iot_device.dart' show heardNameOf;
import '../services/spec_codec.dart';
import '../services/spec_pack_service.dart' show SpecPackService;
import 'ble_advertisement_provider.dart';
import 'device_spec_provider.dart';
import 'saved_device_provider.dart' show savedDevicesProvider;
import 'spec_choice_provider.dart';
import 'spec_codec_provider.dart';

/// Argument for [matchedDeviceSpecProvider]. A class (not a record) so the
/// family key has value equality over [serviceUuids] — otherwise a fresh list
/// instance on every widget build would defeat the family cache.
@immutable
class SpecMatchRequest {
  /// The BLE device id, used to look up (and store) a per-device user spec
  /// choice. Part of the family key so two devices that happen to share a
  /// name and UUID set still resolve their own saved choices.
  final String deviceId;
  final String deviceName;
  final List<String> serviceUuids;

  /// What those services were found to hold, sorted by service and UUID. Empty
  /// when only the services are known.
  final List<FoundCharacteristic> characteristics;

  const SpecMatchRequest({
    required this.deviceId,
    required this.deviceName,
    required this.serviceUuids,
    this.characteristics = const [],
  });

  /// The canonical request for a device whose services have been discovered.
  ///
  /// Owns the cache key's construction: UUIDs normalized and sorted, so
  /// discovery order and casing cannot mint distinct family keys. Every
  /// post-discovery call site (the control panel, the device screen's match
  /// recorder, the group runner's resolver) builds through this factory —
  /// hand-rolling the key at any of them risks splitting the cache, which
  /// costs a second full-catalogue FFI match per connect and, worse, lets
  /// one site record a different outcome than another renders.
  SpecMatchRequest.forServices({
    required String deviceId,
    required String deviceName,
    required List<BleDiscoveredService> services,
  }) : this(
         deviceId: deviceId,
         deviceName: deviceName,
         serviceUuids: [for (final s in services) normalizeUuid(s.uuid)]
           ..sort(),
         characteristics: foundCharacteristicsOf(services),
       );

  @override
  bool operator ==(Object other) =>
      other is SpecMatchRequest &&
      other.deviceId == deviceId &&
      other.deviceName == deviceName &&
      listEquals(other.serviceUuids, serviceUuids) &&
      listEquals(other.characteristics, characteristics);

  @override
  int get hashCode => Object.hash(
    deviceId,
    deviceName,
    Object.hashAll(serviceUuids),
    Object.hashAll(characteristics),
  );
}

/// A characteristic found on a connected device, its UUIDs normalized.
typedef FoundCharacteristic = ({
  String service,
  String uuid,
  bool read,
  bool write,
  bool notify,
});

/// Everything [services] hold, in an order discovery has no say in.
List<FoundCharacteristic> foundCharacteristicsOf(
  List<BleDiscoveredService> services,
) => [
  for (final s in services)
    for (final c in s.characteristics)
      (
        service: normalizeUuid(s.uuid),
        uuid: normalizeUuid(c.uuid),
        read: c.canRead,
        write: c.canWrite,
        notify: c.canNotify,
      ),
]..sort((a, b) => '$a'.compareTo('$b'));

/// A device spec matched to a connected device. The raw [yaml] is retained
/// because [SpecCodec.encodeCommand]/[SpecCodec.decodeValue] take the YAML, not
/// the parsed DTO.
@immutable
class MatchedSpec {
  final DeviceSpecDto spec;
  final String yaml;

  const MatchedSpec({required this.spec, required this.yaml});
}

/// How the winning spec (if any) was chosen.
enum SpecChoiceSource {
  /// Ranking produced a single best candidate.
  auto,

  /// The user picked this spec earlier; the stored choice was honored.
  saved,

  /// Several specs tie: [SpecMatchOutcome.candidates] carries them and the UI
  /// should ask the user.
  prompt,

  /// Nothing matched.
  none,
}

/// The result of spec matching for one device: either a chosen spec, or the
/// tied [candidates] a user has to pick from, or nothing.
@immutable
class SpecMatchOutcome {
  final MatchedSpec? chosen;

  /// Non-empty only when [source] is [SpecChoiceSource.prompt]: the distinct
  /// specs that matched equally well.
  final List<MatchedSpec> candidates;
  final SpecChoiceSource source;

  /// Whether anything about the device bears [chosen] out. False only for a
  /// type the user picked that its name, its advertisement and its services
  /// all say nothing for: the pick stands, but what the device does then is
  /// no evidence about the spec.
  final bool confirmed;

  const SpecMatchOutcome._(
    this.chosen,
    this.candidates,
    this.source, {
    this.confirmed = true,
  });
  const SpecMatchOutcome.none() : this._(null, const [], SpecChoiceSource.none);
  const SpecMatchOutcome.auto(MatchedSpec spec)
    : this._(spec, const [], SpecChoiceSource.auto);
  const SpecMatchOutcome.saved(MatchedSpec spec, {bool confirmed = true})
    : this._(spec, const [], SpecChoiceSource.saved, confirmed: confirmed);
  const SpecMatchOutcome.needsChoice(List<MatchedSpec> candidates)
    : this._(null, candidates, SpecChoiceSource.prompt);

  bool get needsChoice => source == SpecChoiceSource.prompt;
}

/// Stable identity key for a spec, used to persist a user's choice across
/// launches and spec-pack refreshes. Name + manufacturer rather than a file
/// path or the full identity tuple: it survives the spec's UUID list or
/// name-prefix being refined upstream without orphaning the stored choice.
String specKeyFor(DeviceSpecDto spec) =>
    specKeyOf(spec.deviceName, spec.manufacturer);

/// [specKeyFor] for a caller that has the two fields but not a whole spec —
/// a catalogue entry, or a key being rebuilt from a saved record. One
/// definition of the key, two ways in.
///
/// The format is lossy for a deviceName containing `|`: [parseSpecKey]
/// splits on the first one, so such a name cannot round-trip (a
/// manufacturer containing `|` can).
String specKeyOf(String deviceName, String manufacturer) =>
    '$deviceName|$manufacturer';

/// The inverse of [specKeyOf], or null for a null key or one with no `|`.
///
/// One definition, because the readers each split by hand and demanded
/// exactly two parts: a manufacturer containing `|` was written fine and
/// then silently resolved no controls on every read.
({String deviceName, String manufacturer})? parseSpecKey(String? key) {
  if (key == null) return null;
  final bar = key.indexOf('|');
  if (bar < 0) return null;
  return (
    deviceName: key.substring(0, bar),
    manufacturer: key.substring(bar + 1),
  );
}

/// The parsed catalogue indexed by [specKeyFor], for resolving stored keys
/// back to (spec, yaml) pairs.
///
/// Which of a matched spec's `device.variants[]` THIS device could be.
///
/// A family spec declares one entity per model, and until this existed the BLE
/// path handed every model's over at once — so seeblue and leds2rave4, which
/// each declare two lights with the SAME NAME on DIFFERENT command dialects,
/// were resolved by the panel's name dedupe keeping whichever came first. A
/// LEDGlowV2 was being driven with the Direct dialect's frames.
///
/// Variant names rather than surviving entity names, because those two lights
/// share a name: the entity's own `variants` is the only thing that tells them
/// apart.
///
/// Keyed by the same [SpecMatchRequest] the match itself uses, plus the yaml,
/// so it re-resolves when either changes and shares the family cache rather
/// than re-crossing the FFI on every rebuild. `autoDispose` for the reason the
/// match provider is: a device disconnected is a key nobody should hold.
final bleVariantNamesProvider = FutureProvider.autoDispose
    .family<Set<String>, ({SpecMatchRequest request, String yaml})>((
      ref,
      args,
    ) async {
      final codec = ref.watch(specCodecProvider);
      final names = await codec.bleVariantNamesForDevice(
        yaml: args.yaml,
        deviceName: _heardName(ref, args.request),
        serviceUuids: args.request.serviceUuids,
      );
      return names.toSet();
    });

/// Insertion order makes duplicates resolve the way [matchedDeviceSpecProvider]
/// does: remote pack specs load after bundled ones, so on an identity
/// collision the pack entry wins. Between two packs carrying one identity
/// the same last-wins rule picks the most recently installed or refreshed:
/// `SpecPackService.loadCachedSpecs` emits packs oldest first for exactly
/// that. This is the ONE place that shadowing rule is encoded for key
/// lookups — consumers that need it (the group member resolver) build the
/// map here rather than re-implementing the scan.
Map<String, CatalogueSpec> specEntriesByKey(List<CatalogueSpec> parsed) => {
  for (final entry in parsed)
    specKeyOf(entry.deviceName, entry.manufacturer): entry,
};

/// Whether [entry] came from an installed pack rather than the app bundle.
/// Pack entries are keyed by the spec-pack cache ([SpecPackService.specKey]),
/// always under `pack:`.
bool isPackSpec(CatalogueSpec entry) => entry.key.startsWith('pack:');

/// The built-in specs the installed pack [packName] REPLACES under
/// [specEntriesByKey]'s pack-wins rule, as sorted labels (see
/// [shadowedSpecLabel]).
///
/// The shadowing is deliberate (a pack ships corrected copies), but a
/// replaced spec brings its own commands, TLS policy and credential mapping,
/// and the install screen used to report only "Installed X (N specs)" — the
/// user was never told a built-in definition had been swapped out.
///
/// Pack against bundled, the pack always wins. Pack against pack, the most
/// recently installed or refreshed wins (see [specEntriesByKey]); a built-in
/// is still named here for every pack that carries a copy, because either
/// pack's copy replaces it, and the screen asks right after an install or a
/// refresh — when this pack is the newest, so its copy is the one in force.
///
/// [bundledYamls] is the bundle's own spec texts
/// ([bundledDeviceSpecsProvider]), because [specs] alone no longer lists
/// every built-in: a bundled spec some pack carries byte for byte is loaded
/// once, as the pack's copy ([withoutBundledDuplicates]). Reading built-ins
/// off the surviving non-pack entries lost every one of those. A pack that
/// IS the bundle reported replacing nothing, and so did a later pack whose
/// changed copy of such a spec really overrides it. A pack entry whose text
/// is a bundled spec's stands for that built-in, so the built-in identities
/// are the surviving bundled entries plus those, which is exactly the
/// bundle's own without parsing it a second time.
List<String> builtInSpecsShadowedByPack(
  List<CatalogueSpec> specs,
  String packName, {
  Set<String> bundledYamls = const {},
}) {
  // The pack's slug, not its name: `pack:a/` was also the start of every
  // key of a pack called "a/b", whose copies were credited to "a".
  final prefix = SpecPackService.packKeyPrefix(packName);
  final builtIn = {
    for (final e in specs)
      if (!isPackSpec(e) || bundledYamls.contains(e.yaml))
        specKeyOf(e.deviceName, e.manufacturer),
  };
  final labels = {
    for (final e in specs)
      if (e.key.startsWith(prefix) &&
          builtIn.contains(specKeyOf(e.deviceName, e.manufacturer)))
        shadowedSpecLabel(e.manufacturer, e.deviceName),
  };
  return labels.toList()..sort();
}

/// How a replaced built-in is named: the device name alone when it already
/// leads with the maker, else "Device (Maker)".
///
/// Prefixing the maker unconditionally read "Airthings ASA Airthings Wave
/// Family" and "Belkin Belkin Wemo Smart Devices" — most catalogue device
/// names already carry the brand, and the legal suffix ("ASA") defeats a
/// whole-string prefix check, so only the maker's first word is compared.
String shadowedSpecLabel(String manufacturer, String deviceName) {
  final maker = manufacturer.trim();
  if (maker.isEmpty) return deviceName;
  final brand = maker.split(RegExp(r'\s+')).first.toLowerCase();
  final first = deviceName.trim().split(RegExp(r'\s+')).first.toLowerCase();
  return first == brand ? deviceName : '$deviceName ($maker)';
}

/// [builtInSpecsShadowedByPack] over the live catalogue, for the spec-pack
/// screen to name what an install replaced. Keyed by pack name; not
/// autoDispose because the screen reads it once through a captured container
/// and a handful of pack names is nothing to hold.
final packShadowedBuiltInsProvider =
    FutureProvider.family<List<String>, String>((ref, packName) async {
      // Both watched before the first await (see deviceSpecsProvider).
      final catalogueFuture = ref.watch(specCatalogueProvider.future);
      final bundledFuture = ref.watch(bundledDeviceSpecsProvider.future);
      final catalogue = await catalogueFuture;
      final bundled = await bundledFuture;
      return builtInSpecsShadowedByPack(
        catalogue.specs,
        packName,
        bundledYamls: bundled.values.toSet(),
      );
    });

/// Strength of the evidence behind one [SpecMatch], strongest first.
///
/// The ordering encodes which axis is trustworthy on its own. A matched
/// 128-bit service UUID is a fact read from the connected device's GATT
/// database; an advertised-name prefix is often just two characters (SmartDawn
/// units are "DN*", cat printers "GB*"), which random unrelated devices can
/// collide with. So UUID evidence must never lose to a bare name match — a
/// name prefix only adds rank when it corroborates a UUID match (it then
/// distinguishes brands within a white-label family sharing one platform
/// service). What the device advertised corroborates one just as its name
/// does.
enum MatchEvidence { corroborated, uuidOnly, nameOnly }

/// Classify one match result. Pure so ranking is unit-testable.
MatchEvidence matchEvidenceOf(SpecMatch match) =>
    match.matchedServiceUuids.isNotEmpty
    ? (match.matchedByNamePrefix || match.advertised
          ? MatchEvidence.corroborated
          : MatchEvidence.uuidOnly)
    : MatchEvidence.nameOnly;

/// Whether a name-only match is contradicted by the device's own GATT
/// database and must be dropped.
///
/// The comparison is against the spec's declared GATT **services** — NOT its
/// `identification.service_uuids`. Identification UUIDs are advertisement
/// data, and for several bundled specs (Govee H5075, Mi Flora) they are
/// service-data UUIDs that never appear in a GATT table, so keying on them
/// would reject those devices' perfectly good name matches. The GATT services
/// block is the honest test: if the spec describes services and the connected
/// device (whose discovery is non-empty) carries none of them, the name
/// prefix is a coincidence — the spec's typed controls could not work anyway.
/// This is what keeps a short prefix like "DN" from claiming random devices
/// whose names merely start with those letters.
///
/// A spec that declares no GATT services keeps its name match (the name is
/// its only usable axis here), as does any match when the discovered list is
/// empty (no evidence either way).
bool isContradictedNameOnlyMatch(
  SpecMatch match, {
  required List<String> discoveredUuids,
}) {
  if (match.matchedServiceUuids.isNotEmpty) return false;
  if (discoveredUuids.isEmpty) return false;
  final specGattUuids = {
    for (final uuid in match.entry.gattServiceUuids) normalizeUuid(uuid),
  };
  if (specGattUuids.isEmpty) return false;
  return !discoveredUuids.any(
    (uuid) => specGattUuids.contains(normalizeUuid(uuid)),
  );
}

/// Services nearly every BLE peripheral exposes whatever it is — GAP, GATT,
/// Device Information, Battery — so a spec declaring them says nothing about
/// which device this is, and [gattFingerprintOf] leaves them out.
const Set<String> _infrastructureServices = {'1800', '1801', '180a', '180f'};

/// Whether [uuid] is one of the services nearly every peripheral has.
bool isInfrastructureService(String uuid) =>
    _infrastructureServices.contains(normalizeUuid(uuid));

/// Whether nothing speaks for [match] but services the Bluetooth SIG defined
/// for everyone: no name, no advertisement, no service of the maker's own.
bool restsOnStandardServicesOnly(SpecMatch match) =>
    match.confidence == MatchConfidence.possible &&
    !match.matchedByNamePrefix &&
    !match.advertised &&
    match.matchedServiceUuids.isEmpty &&
    match.serviceDataEvidence == ServiceDataEvidence.none;

/// Whether the core's own profiles ([standard], by service) account for every
/// one of [characteristics], those of the services every peripheral has aside.
bool isStandardDevice(
  List<FoundCharacteristic> characteristics,
  Map<String, ServiceDto> standard,
) {
  final telling = [
    for (final c in characteristics)
      if (!_infrastructureServices.contains(c.service)) c,
  ];
  return telling.isNotEmpty &&
      telling.every((c) {
        final service = standard[c.service];
        return service != null && findCharForUuid(service, c.uuid) != null;
      });
}

/// The GATT services [entry] declares that do say which device it is.
Set<String> tellingServicesOf(CatalogueSpec entry) => {
  for (final uuid in entry.gattServiceUuids) normalizeUuid(uuid),
}.difference(_infrastructureServices);

/// How many of [match]'s declared GATT services the connected device carries
/// (infrastructure aside), when that count is evidence: for a spec the
/// device's NAME also matched, however many are present; for any other, only
/// when ALL of them are and there are at least two. 0 otherwise.
///
/// A multi-service fingerprint that is wholly present is the strongest
/// evidence a post-connect GATT table can give, and the matcher's confidence
/// cannot see it: a real iTag (1802, 1803, ffe0, 180f) came back with eight
/// Strong matches on ffe0 alone — LED strips, a scale, an OBD adapter — all
/// outranking the iTag spec, whose every declared service was present but
/// whose only identification UUID is the SIG 0x1802 (so `possible`). A single
/// declared service is not a fingerprint on its own, but it counts when it
/// corroborates the spec's name match: Anova and Even G1 each declare one
/// service and would otherwise lose to an unrelated UUID-only spec.
///
/// The name is what makes a PARTLY-present table count too. Without a name
/// match a partial fingerprint is nothing — any LED strip shares ffe0 with a
/// dozen specs. With one, each declared service the unit carries is
/// corroboration of a match made on independent evidence, and crediting only
/// a whole table demoted the better spec: a named spec declaring two
/// services, on a unit that omits the optional one, scored 0 and lost
/// outright to a looser named spec declaring just the shared one (1) —
/// whatever their confidences, since this sorts ahead of confidence. Counted
/// by what is present, the two tie and confidence decides, and a unit that
/// does carry both still puts its own spec first.
///
/// A spec that names its products (declares any name axis:
/// `local_name_prefixes`, `local_names` or `name_matchers`, the three Rust
/// ORs into `matchedByNamePrefix`) earns the fingerprint only when
/// [deviceName] fits one of them. Without that
/// gate an IDM-1234 iDotMatrix panel whose table [00fa, ae00, fa02] also
/// covers the iPixel spec's two services went to iPixel alone (its
/// fingerprint 2 against idotmatrix's 0, the latter declaring the dead
/// fee9) and iPixel's commands were sent to it. A device that has not given
/// its name (an empty [deviceName]) earns it no more than one with another
/// name: skipping the gate for those opened an unnamed InMotion wheel and an
/// unnamed Yunmai scale as a motorcycle light, where they are now asked
/// about. A spec declaring no name keeps the credit (the iTag case), as does
/// any spec when [deviceName] is null and only the services are in question.
/// Testing prefixes alone let a spec named only by `local_names` or a matcher
/// keep full credit on a device whose name contradicted it.
int gattFingerprintOf(
  SpecMatch match, {
  required List<String> discoveredUuids,
  String? deviceName,
}) {
  if (!match.characteristicsFit) return 0;
  final vouchedFor = match.matchedByNamePrefix || match.advertised;
  if (deviceName != null &&
      !vouchedFor &&
      // A name its owner can change contradicts nothing by being different.
      !match.entry.identity.localNameAdvisory &&
      _declaresName(match.entry.identity)) {
    return 0;
  }
  final declared = tellingServicesOf(match.entry);
  if (declared.isEmpty) return 0;
  final discovered = {for (final uuid in discoveredUuids) normalizeUuid(uuid)};
  final present = declared.where(discovered.contains).length;
  if (vouchedFor) return present;
  return declared.length >= 2 && present == declared.length ? present : 0;
}

/// [matches] with the scan list's own claims counted in.
///
/// [matches] is what the device's name and GATT table say. [heard] is the scan
/// matcher's answer to its advertisement: the service, company id or payload
/// the list knew it by, most of which a connection never shows again. Matched
/// without it, a device that had not sent its name was called by its right
/// name in the list and opened on an empty screen, or as another product.
///
/// Counted are the claims the list itself makes: the strongest, never one at
/// `possible` (which names no product), none the GATT table contradicts and
/// none that only repeats it ([_onlyRepeats]). A name settles it wherever the
/// table bears the name out, however strong the rest. A claim then ranks as a
/// name match does, every service of its spec that the device carries
/// speaking for it — and two axes agreeing is Strong, as it is to the matcher.
List<SpecMatch> withScanEvidence(
  List<SpecMatch> matches, {
  required List<ScanMatch> heard,
  required List<CatalogueSpec> specs,
  required List<String> discoveredUuids,
}) {
  final discovered = {for (final uuid in discoveredUuids) normalizeUuid(uuid)};
  final claims = <SpecMatch>[];
  for (final claim in heard) {
    if (claim.confidence == MatchConfidence.possible) continue;
    if (_onlyRepeats(claim, discovered)) continue;
    if (claim.specIndex < 0 || claim.specIndex >= specs.length) continue;
    final entry = specs[claim.specIndex];
    final telling = tellingServicesOf(entry);
    final carried = telling.intersection(discovered).toList();
    // Stricter than isContradictedNameOnlyMatch, which counts the services
    // every peripheral has: Device Information agrees with any claim.
    if (discovered.isNotEmpty && telling.isNotEmpty && carried.isEmpty) {
      continue;
    }
    claims.add(
      SpecMatch(
        entry: entry,
        matchedByNamePrefix: claim.matchedByNamePrefix,
        confidence: claim.confidence,
        matchedServiceUuids: carried,
        advertised: true,
      ),
    );
  }
  if (claims.isEmpty) return matches;
  void prefer(bool Function(SpecMatch) better) {
    if (claims.any(better)) claims.retainWhere(better);
  }

  prefer((c) => c.matchedByNamePrefix && c.matchedServiceUuids.isNotEmpty);
  final strongest = claims.map((c) => c.confidence.index).reduce(math.max);
  prefer((c) => c.confidence.index == strongest);
  prefer((c) => c.matchedByNamePrefix);
  final byIndex = {for (final m in matches) m.entry.index: m};
  for (final claim in claims) {
    final known = byIndex[claim.entry.index];
    final carried = known == null || known.matchedServiceUuids.isEmpty
        ? claim.matchedServiceUuids
        : known.matchedServiceUuids;
    byIndex[claim.entry.index] = SpecMatch(
      entry: claim.entry,
      matchedByNamePrefix:
          claim.matchedByNamePrefix || (known?.matchedByNamePrefix ?? false),
      confidence: carried.isNotEmpty
          ? MatchConfidence.strong
          : claim.confidence,
      matchedServiceUuids: carried,
      advertised: true,
    );
  }
  return byIndex.values.toList();
}

/// How much of what [entry] declares is on the device, over the services both
/// have. A characteristic is there when its UUID is, and it can do at least one
/// of the things the spec says it can.
///
/// Null when there is nothing to compare: no such service, a spec that lists
/// none of its characteristics, or a service that came back empty.
({int held, int declared, Set<String> contradicted})? _characteristicsHeld(
  CatalogueSpec entry,
  Map<String, List<FoundCharacteristic>> found,
) {
  final byService = <String, List<GattCharacteristicDto>>{};
  for (final c in entry.gattCharacteristics) {
    final service = normalizeUuid(c.serviceUuid);
    if (_infrastructureServices.contains(service)) continue;
    if (!found.containsKey(service)) continue;
    (byService[service] ??= []).add(c);
  }
  if (byService.isEmpty) return null;
  var held = 0, declared = 0;
  final contradicted = <String>{};
  for (final MapEntry(key: service, value: characteristics)
      in byService.entries) {
    final here = characteristics.where((c) {
      final uuid = normalizeUuid(c.uuid);
      final saysNothing = !c.canRead && !c.canWrite && !c.canNotify;
      return found[service]!.any(
        (f) =>
            f.uuid == uuid &&
            (saysNothing ||
                f.read && c.canRead ||
                f.write && c.canWrite ||
                f.notify && c.canNotify),
      );
    }).length;
    held += here;
    declared += characteristics.length;
    if (here == 0) contradicted.add(service);
  }
  return (held: held, declared: declared, contradicted: contradicted);
}

/// [matches] weighed by what is IN the services they rest on.
///
/// Cheap modules put unrelated products behind one service UUID: some twenty
/// types share `fff0`, and a pill box with `ff00` was opened as a thermometer.
/// What the service holds usually differs. So:
///
/// - A service holding none of what a spec declares in it is not that spec's
///   service. A match that rested on nothing else is dropped, as its controls
///   could not work either.
/// - A match by service alone, some of whose characteristics are missing, gives
///   way to one the name or the advertisement speaks for, and to one that is
///   there in full and accounts for as many.
///
/// Missing some is not held against a match otherwise: firmware differs, and
/// specs list what other variants have. Nor does listing more count for a spec,
/// which says how thorough its author was. Those still tie, and the user is
/// asked.
List<SpecMatch> withCharacteristicEvidence(
  List<SpecMatch> matches,
  List<FoundCharacteristic> characteristics,
) {
  if (characteristics.isEmpty) return matches;
  final found = <String, List<FoundCharacteristic>>{};
  for (final c in characteristics) {
    (found[c.service] ??= []).add(c);
  }
  bool vouchedFor(SpecMatch m) => m.matchedByNamePrefix || m.advertised;

  final kept = <({SpecMatch match, int held, bool whole})>[];
  for (final m in matches) {
    final compared = _characteristicsHeld(m.entry, found);
    if (compared == null) {
      kept.add((match: m, held: 0, whole: false));
      continue;
    }
    if (compared.held == 0 && !vouchedFor(m)) continue;
    final resting = [
      for (final uuid in m.matchedServiceUuids)
        if (!compared.contradicted.contains(normalizeUuid(uuid))) uuid,
    ];
    final lostAll = resting.isEmpty && m.matchedServiceUuids.isNotEmpty;
    kept.add((
      match: m.restingOn(
        resting,
        confidence: lostAll && m.confidence == MatchConfidence.strong
            ? MatchConfidence.likely
            : m.confidence,
        characteristicsFit: compared.held > 0,
      ),
      held: compared.held,
      whole: compared.held == compared.declared,
    ));
  }

  final discovered = found.keys.toList();
  bool givesWay(({SpecMatch match, int held, bool whole}) a) =>
      !vouchedFor(a.match) &&
      a.held > 0 &&
      !a.whole &&
      kept.any(
        (b) =>
            !identical(a, b) &&
            b.match.characteristicsFit &&
            (vouchedFor(b.match)
                ? !isContradictedNameOnlyMatch(
                    b.match,
                    discoveredUuids: discovered,
                  )
                : b.whole &&
                      b.held >= a.held &&
                      b.match.confidence.index >= a.match.confidence.index),
      );
  return [
    for (final k in kept)
      givesWay(k)
          ? k.match.restingOn(
              k.match.matchedServiceUuids,
              confidence: MatchConfidence.possible,
              characteristicsFit: false,
            )
          : k.match,
  ];
}

/// [matches] in order, best first, and those of them that tie for best, once
/// the device's own [characteristics] have had their say.
///
/// Ruling the others out is no proof of the one left. A wheel that sent no name
/// was opened as a motorcycle light, the light being the only type whose few
/// characteristics it had, among many the light does not. So where the services
/// alone would have asked, one that neither the name nor the advertisement
/// speaks for is taken only if it accounts for all the device has, and nothing
/// else in the [catalogue] does: a type known by its name alone is no match
/// until the name is heard, and may be the very same table (a Yunmai scale has
/// that light's).
({List<SpecMatch> ranked, List<SpecMatch> best}) rankConnectedMatches(
  List<SpecMatch> matches, {
  required List<String> discoveredUuids,
  required List<CatalogueSpec> catalogue,
  List<FoundCharacteristic> characteristics = const [],
  String? deviceName,
}) {
  ({List<SpecMatch> ranked, List<SpecMatch> best}) rank(List<SpecMatch> of) {
    final ranked = rankSpecMatches(
      of,
      discoveredUuids: discoveredUuids,
      deviceName: deviceName,
    );
    return (
      ranked: ranked,
      best: topTiedSpecMatches(
        ranked,
        discoveredUuids: discoveredUuids,
        deviceName: deviceName,
      ),
    );
  }

  final weighed = rank(withCharacteristicEvidence(matches, characteristics));
  if (weighed.best.length != 1) return weighed;
  final only = weighed.best.single;
  if (only.matchedByNamePrefix || only.advertised) return weighed;
  final own = specKeyOf(only.entry.deviceName, only.entry.manufacturer);
  final accounting = {
    for (final entry in catalogue)
      if (_accountsFor(entry, characteristics))
        specKeyOf(entry.deviceName, entry.manufacturer),
  };
  if (accounting.length == 1 && accounting.single == own) return weighed;
  final byService = rank(matches);
  return byService.best.length > 1 ? byService : weighed;
}

/// Whether [entry] declares every one of [characteristics], those of the
/// services every peripheral has aside.
bool _accountsFor(
  CatalogueSpec entry,
  List<FoundCharacteristic> characteristics,
) {
  final declared = {
    for (final c in entry.gattCharacteristics)
      (normalizeUuid(c.serviceUuid), normalizeUuid(c.uuid)),
  };
  return characteristics.every(
    (c) =>
        _infrastructureServices.contains(c.service) ||
        declared.contains((c.service, c.uuid)),
  );
}

/// Whether [claim] goes by nothing but services that are in [discovered] too.
///
/// The matcher has weighed those already, as part of the table. To count them
/// again as something heard got them past the check on the device's name: a
/// battery monitor called ANT-BLE… was asked about with six other types to
/// choose from, or a scale opened as a motorcycle light, because those specs
/// say they advertise the serial service that all of them have.
///
/// An address block shared by all of a chip maker's customers adds nothing,
/// as it does not to the matcher.
bool _onlyRepeats(ScanMatch claim, Set<String> discovered) =>
    claim.matchedServiceUuids.isNotEmpty &&
    claim.matchedServiceUuids.every(
      (uuid) => discovered.contains(normalizeUuid(uuid)),
    ) &&
    !claim.matchedByNamePrefix &&
    claim.matchedCompanyIds.isEmpty &&
    claim.matchedManufacturerPrefixes.isEmpty &&
    (claim.matchedMacPrefix?.confidence ?? MacPrefixConfidence.low) ==
        MacPrefixConfidence.low;

/// Whether [identity] names its products on any axis Rust's
/// `matchedByNamePrefix` covers — the gate in [gattFingerprintOf].
bool _declaresName(SpecIdentityDto identity) =>
    identity.localNamePrefixes.isNotEmpty ||
    identity.localNames.isNotEmpty ||
    identity.nameMatchers.isNotEmpty;

/// Filter and rank raw matcher output: contradicted name-only matches are
/// dropped, then candidates sort by [gattFingerprintOf] (a wholly-present
/// multi-service fingerprint first, bigger first), then by
/// [SpecMatch.confidence], then by
/// [MatchEvidence] tier and, within a tier, by service data, by the name, by
/// whether the scan list named it and then by how many service UUIDs matched. Pure so the policy is
/// unit-testable without providers or the FFI codec.
///
/// Confidence leads because it is the one field that tells a match admitted
/// only by a SIG-assigned service (0x1802 Immediate Alert, 0x1826 FTMS — at
/// `possible`) from a name match (`likely`): both carry no vendor UUID, so
/// the tiers alone tied them and every device exposing Immediate Alert got a
/// chooser offering the iTag spec beside its own.
List<SpecMatch> rankSpecMatches(
  List<SpecMatch> matches, {
  required List<String> discoveredUuids,
  String? deviceName,
}) {
  final fingerprints = Map<SpecMatch, int>.identity()
    ..addEntries([
      for (final m in matches)
        MapEntry(
          m,
          gattFingerprintOf(
            m,
            discoveredUuids: discoveredUuids,
            deviceName: deviceName,
          ),
        ),
    ]);
  final kept =
      matches
          .where(
            (m) => !isContradictedNameOnlyMatch(
              m,
              discoveredUuids: discoveredUuids,
            ),
          )
          .toList()
        ..sort((a, b) {
          final fingerprint = fingerprints[b]!.compareTo(fingerprints[a]!);
          if (fingerprint != 0) return fingerprint;
          // A GATT fingerprint the device's name or advertisement also vouches
          // for beats the same fingerprint resting on services alone, and it
          // beats it HERE, ahead of confidence, for the reason the fingerprint
          // itself sorts ahead of confidence: the matcher's confidence is blind
          // to the post-connect GATT table, so a service-only `strong` must not
          // outrank a name-corroborated, equally-whole fingerprint. Two specs
          // of one white-label platform share its vendor services, and only the
          // name tells them apart — NutriBullet Balance, whose two vendor UUIDs
          // live in its `services` block but not its `identification`, so the
          // matcher counts them for the Perfect Company scale that declares them
          // as identification (strong, uuid-only) and not for the name-matched
          // Balance (likely, name-only), though both tables are wholly present.
          // Gated on a non-zero (and, past the check above, equal) fingerprint
          // so the fingerprint-0 majority still orders by confidence first.
          if (fingerprints[a]! > 0) {
            final aVouched = a.matchedByNamePrefix || a.advertised;
            final bVouched = b.matchedByNamePrefix || b.advertised;
            if (aVouched != bVouched) return aVouched ? -1 : 1;
          }
          // Strongest first: the enum is declared weakest to strongest.
          final confidence = b.confidence.index.compareTo(a.confidence.index);
          if (confidence != 0) return confidence;
          final tier = matchEvidenceOf(
            a,
          ).index.compareTo(matchEvidenceOf(b).index);
          if (tier != 0) return tier;
          final serviceData = b.serviceDataEvidence.index.compareTo(
            a.serviceDataEvidence.index,
          );
          if (serviceData != 0) return serviceData;
          if (a.matchedByNamePrefix != b.matchedByNamePrefix) {
            return a.matchedByNamePrefix ? -1 : 1;
          }
          // Level on everything the connection shows, the one the scan list
          // named is what the user tapped.
          if (a.advertised != b.advertised) return a.advertised ? -1 : 1;
          return b.matchedServiceUuids.length.compareTo(
            a.matchedServiceUuids.length,
          );
        });
  return kept;
}

/// The leading run of [ranked] that ties with its first element (same GATT
/// fingerprint, confidence, evidence tier and matched-UUID count, and the scan
/// list naming both or neither). More than
/// one element means ranking cannot separate them and the user should
/// choose. Pure for tests; assumes [ranked] came from [rankSpecMatches] over
/// the same [discoveredUuids] (without them no fingerprint is seen, which is
/// how ranking treats an empty discovery too) and the same [deviceName].
List<SpecMatch> topTiedSpecMatches(
  List<SpecMatch> ranked, {
  List<String> discoveredUuids = const [],
  String? deviceName,
}) {
  if (ranked.isEmpty) return const [];
  final top = ranked.first;
  int fingerprint(SpecMatch m) => gattFingerprintOf(
    m,
    discoveredUuids: discoveredUuids,
    deviceName: deviceName,
  );
  final topFingerprint = fingerprint(top);
  return ranked
      .where(
        (m) =>
            fingerprint(m) == topFingerprint &&
            m.confidence == top.confidence &&
            matchEvidenceOf(m) == matchEvidenceOf(top) &&
            m.serviceDataEvidence == top.serviceDataEvidence &&
            m.matchedByNamePrefix == top.matchedByNamePrefix &&
            m.matchedServiceUuids.length == top.matchedServiceUuids.length &&
            m.advertised == top.advertised,
      )
      .toList();
}

/// The whole catalogue, parsed once and held by the codec.
///
/// Parsing is cached here rather than inside [matchedDeviceSpecProvider]
/// because that provider is a family: it would otherwise re-parse the whole
/// catalogue for every distinct device. With one bundled spec that was
/// invisible; the vendored catalogue is 200+ specs, so it would mean 200+ FFI
/// parses per connect. Specs that fail to parse (bad YAML, or the native
/// library unavailable) are skipped and named, so one bad spec can't take out
/// matching.
///
/// What this provider yields is the catalogue's LIGHT projection — identity
/// fields, the YAML, and the two fields the adopt and network paths select on
/// — not 200+ `DeviceSpecDto`s. It used to be the latter, and decoding them
/// on the UI isolate was a ~70-77 ms stall that landed, on a cold app,
/// exactly as the first scan results appeared. A screen that renders a spec
/// asks for its full DTO by index ([SpecCatalogue.specAt]).
final specCatalogueProvider = FutureProvider<SpecCatalogue>((ref) async {
  final codec = ref.watch(specCodecProvider);
  final specYamls = await ref.watch(deviceSpecsProvider.future);
  // R-081: timed through the shared helper rather than a local Stopwatch.
  // This is the load the whole handle redesign was about — it used to block
  // the calling isolate for the better part of a second — so "how long did it
  // take on this device" is a question worth being able to answer from a
  // diagnostics capture rather than only from a benchmark on a desk.
  final catalogue = await Log.spec.timed(
    'loading ${specYamls.length} spec(s)',
    () => codec.loadCatalogue(specYamls),
    level: LogLevel.info,
  );

  // Counted rather than logged per spec: when the native library is not up
  // (a host test that pumps the app before RustLib.init, or a device build
  // whose framework failed to load — main() carries on without it by
  // design) EVERY parse fails the same way, and 204 identical warnings
  // drowned the one line that mattered, and any genuinely malformed spec
  // with it. One error line for the bridge; per-spec warnings stay for
  // real parse failures.
  final bridgeDown = catalogue.failures
      .where((f) => isBridgeUninitialised(f.message))
      .length;
  if (bridgeDown > 0) {
    Log.spec.error(
      'native codec unavailable: $bridgeDown spec(s) skipped, '
      'so no device will match a spec until the Rust core loads',
    );
  }
  for (final failure in catalogue.failures) {
    if (isBridgeUninitialised(failure.message)) continue;
    // Skip this spec, but say so - a silent drop looks like a matching bug.
    Log.spec.warning('failed to parse spec ${failure.key}: ${failure.message}');
  }
  return catalogue;
});

/// Whether [error] is flutter_rust_bridge refusing a call because
/// `RustLib.init()` has not run (or failed) — the one failure that is the
/// same for every spec and worth reporting once.
// isBridgeUninitialised moved to services/spec_codec.dart: the codec is
// where the bridge is met, and it is what turns the failure into an empty
// catalogue now.

/// The name [req]'s device gave: this time, or on an earlier visit. Empty
/// when it never has.
String _heardName(Ref ref, SpecMatchRequest req) {
  final now = heardNameOf(req.deviceName, id: req.deviceId);
  if (now.isNotEmpty) return now;
  final saved = ref.read(savedDevicesProvider.notifier).byId(req.deviceId);
  return saved == null ? '' : heardNameOf(saved.name, id: saved.id);
}

/// Resolves the device spec(s) matching a connected device. Matching uses its
/// name, the discovered service UUIDs and what it advertised before it was
/// connected ([withScanEvidence]), ranked by [rankSpecMatches]. A stored user
/// choice (see [specChoicesProvider]) always wins: a type is picked by hand
/// exactly when the evidence points nowhere, or somewhere wrong. Otherwise a
/// unique top candidate is chosen automatically, and a tie is returned as
/// [SpecMatchOutcome.needsChoice] for the UI to resolve.
/// R-070: `autoDispose`, which its sibling above already claimed it was. The
/// family key is (device id, name, discovered UUID set), so without it every
/// device ever connected in this run kept its match — and its resolved
/// `MatchedSpec`, which now holds a Rust-side parse — alive for the life of
/// the process. A device that is disconnected is a key nobody should hold.
final matchedDeviceSpecProvider = FutureProvider.autoDispose
    .family<SpecMatchOutcome, SpecMatchRequest>((ref, req) async {
      // A device screen can close while matching is still running; the one
      // watch taken after an await below must not touch a disposed ref.
      var disposed = false;
      ref.onDispose(() => disposed = true);
      // Watched (not read) so saving a choice recomputes this match in place —
      // but select()ed down to THIS device's entry, so answering the chooser for
      // one device doesn't invalidate every other device's cached match (the
      // transient AsyncLoading would blank other panels' typed controls).
      final savedKey = ref.watch(
        specChoicesProvider.select((m) => m[req.deviceId]),
      );
      // Read, not watched: neither changes while the device is connected, and
      // a watch would rematch every open device whenever one is saved.
      final deviceName = _heardName(ref, req);
      final advertised = knownAdvertisement(ref, req.deviceId);
      final catalogue = await ref.watch(specCatalogueProvider.future);
      if (catalogue.specs.isEmpty) {
        Log.spec.info(
          'no parseable specs; ${req.deviceName} gets raw controls '
          '(is the native codec loaded?)',
        );
        return const SpecMatchOutcome.none();
      }

      var matches = const <SpecMatch>[];
      try {
        matches = await catalogue.matchDevice(
          deviceName: deviceName,
          serviceUuids: req.serviceUuids,
        );
        // Asked exactly as the scan list asked, so the two cannot disagree on
        // what the advertisement says.
        final heard = await catalogue.matchScanned(
          ScannedDeviceDto(
            name: deviceName,
            serviceUuids: advertised?.serviceUuids ?? const [],
            companyIds: Uint16List.fromList(advertised?.companyIds ?? const []),
            manufacturerData: manufacturerRecordsOf(
              advertised?.manufacturerData ?? const {},
            ),
            serviceData: serviceDataRecordsOf(
              advertised?.serviceData ?? const {},
            ),
            macAddress: macAddressOrNull(req.deviceId),
          ),
        );
        matches = withScanEvidence(
          matches,
          heard: heard,
          specs: catalogue.specs,
          discoveredUuids: req.serviceUuids,
        );
        final serviceData = {
          for (final m in heard) m.specIndex: m.serviceDataEvidence,
        };
        matches = [
          for (final m in matches)
            m.withServiceData(
              serviceData[m.entry.index] ?? ServiceDataEvidence.none,
            ),
        ];
      } catch (e) {
        // Degrade to what did match, or to raw controls, but log why.
        Log.spec.warning('matching failed for ${req.deviceName}', error: e);
      }

      final (:ranked, :best) = rankConnectedMatches(
        matches,
        discoveredUuids: req.serviceUuids,
        characteristics: req.characteristics,
        catalogue: catalogue.specs,
        deviceName: deviceName,
      );

      final entriesByKey = specEntriesByKey(catalogue.specs);

      // The user asserted what the device is, and nothing the app worked out
      // overrules that on the next connect. Only a type that has left the
      // catalogue (renamed, or its pack removed) falls through to ranking.
      if (savedKey != null) {
        final entry = entriesByKey[savedKey];
        if (entry != null) {
          Log.spec.info(
            'using spec "${entry.deviceName}" for '
            '${req.deviceName}: saved user choice',
          );
          return SpecMatchOutcome.saved(
            MatchedSpec(
              spec: await catalogue.specAt(entry.index),
              yaml: entry.yaml,
            ),
            confirmed: ranked.any(
              (m) =>
                  specKeyOf(m.entry.deviceName, m.entry.manufacturer) ==
                  savedKey,
            ),
          );
        }
        Log.spec.warning(
          'saved spec choice "$savedKey" for ${req.deviceName} is not in the '
          'catalogue; falling back to ranking',
        );
      }

      // A device that is wholly the published standard is what the standard
      // says, not whichever product happens to be specified with the same
      // service: any environmental sensor opened as a Xiaomi thermometer.
      if (best.isNotEmpty && best.every(restsOnStandardServicesOnly)) {
        if (disposed) return const SpecMatchOutcome.none();
        final standard = await ref.watch(
          standardServicesProvider(
            standardServicesKey(req.serviceUuids),
          ).future,
        );
        if (isStandardDevice(req.characteristics, standard)) {
          Log.spec.info(
            '${req.deviceName} has standard Bluetooth services only; '
            'not taking it for "${best.first.entry.deviceName}"',
          );
          return const SpecMatchOutcome.none();
        }
      }

      if (ranked.isEmpty) {
        // Name the inputs, not just their counts: "which UUIDs did matching
        // actually see" is the first question when a device that should match
        // renders as generic raw controls. (A device that never got this far —
        // e.g. service discovery returned nothing — is logged by the BLE layer;
        // matching only runs once there are discovered services.) Dropped
        // matches are called out: a name-prefix collision that was rejected
        // because the device lacks the spec's GATT service looks identical to
        // "no match" otherwise.
        final dropped = matches.length - ranked.length;
        Log.spec.info(
          'no spec matched ${req.deviceName}; raw controls only '
          '(${catalogue.specs.length} spec(s) considered'
          '${dropped > 0 ? '; $dropped match(es) dropped as contradicted by the '
                    'discovered services or characteristics' : ''}'
          '; discovered service uuid(s): '
          '${req.serviceUuids.isEmpty ? 'none' : req.serviceUuids.join(', ')})',
        );
        return const SpecMatchOutcome.none();
      }

      // A match names an INDEX into the catalogue, so the winning spec's DTO
      // and the YAML behind it come from one entry rather than an identity
      // join over parsed specs — and (on the native codec) the parse the
      // catalogue already holds becomes this screen's, so its first
      // decodeValue ships a pointer rather than the spec's text.
      //
      // The one identity lookup that survives is the shadowing rule: an
      // installed pack carrying a corrected copy of a bundled spec loads
      // after it and must win, and only the identity key can say that two
      // entries are the same device. specEntriesByKey is last-wins, which is
      // exactly that rule, defined once.
      Future<MatchedSpec> resolve(SpecMatch match) async {
        final entry =
            entriesByKey[specKeyOf(
              match.entry.deviceName,
              match.entry.manufacturer,
            )] ??
            match.entry;
        return MatchedSpec(
          spec: await catalogue.specAt(entry.index),
          yaml: entry.yaml,
        );
      }

      String evidenceOf(SpecMatch match) => [
        // Plural: a family sold under several rebadged names declares each of
        // them, and a match does not say which one hit, so name them all
        // rather than pick one and imply it was the one that matched.
        if (match.matchedByNamePrefix)
          'name prefix '
              '${match.entry.identity.localNamePrefixes.map((p) => '"$p"').join(' or ')}',
        if (match.advertised) 'what it advertised',
        if (match.matchedServiceUuids.isNotEmpty)
          'service uuid(s) ${match.matchedServiceUuids.join(', ')}',
      ].join(' + ');

      // Ties (by evidence tier and matched-UUID count, over distinct spec
      // identities) go to the user: white-label families share GATT platforms,
      // and guessing the brand silently would pin wrong names/commands to the
      // device with no way to notice.
      final tiedByKey = <String, SpecMatch>{};
      for (final m in best) {
        // First occurrence wins, keeping candidates in rank order; duplicate
        // identities (a bundled spec shadowed by a remote refresh) collapse to
        // one choice.
        tiedByKey.putIfAbsent(
          specKeyOf(m.entry.deviceName, m.entry.manufacturer),
          () => m,
        );
      }
      if (tiedByKey.length > 1) {
        final candidates = <MatchedSpec>[
          for (final m in tiedByKey.values) await resolve(m),
        ];
        Log.spec.info(
          '${candidates.length} specs match ${req.deviceName} '
          'equally well '
          '(${candidates.map((c) => '"${c.spec.deviceName}"').join(', ')}); '
          'asking the user',
        );
        return SpecMatchOutcome.needsChoice(candidates);
      }

      final winner = await resolve(ranked.first);
      // The one place "this device is using spec X" is recorded — typed controls,
      // readings and command encoding all follow from this match. Spell out the
      // evidence (name prefix and/or the concrete UUIDs) so a wrong match is
      // debuggable from the log alone.
      Log.spec.info(
        'using spec "${winner.spec.deviceName}" for '
        '${req.deviceName}: matched by ${evidenceOf(ranked.first)} '
        '(${matches.length} of ${catalogue.specs.length} spec(s) matched)',
      );
      return SpecMatchOutcome.auto(winner);
    });

/// Find the [ServiceDto] in [spec] for a discovered service UUID, or null.
ServiceDto? findServiceForUuid(DeviceSpecDto spec, String uuid) =>
    serviceForUuid(spec.services, uuid);

/// [findServiceForUuid] among [services], wherever they were described.
ServiceDto? serviceForUuid(List<ServiceDto> services, String uuid) {
  final target = normalizeUuid(uuid);
  for (final service in services) {
    if (normalizeUuid(service.uuid) == target) return service;
  }
  return null;
}

/// Find a characteristic declared exactly once, for a protocol whose real
/// containing service UUID is unknown until discovery.
({ServiceDto service, CharacteristicDto characteristic})?
findCharacteristicSpec(DeviceSpecDto spec, String uuid) {
  final target = normalizeUuid(uuid);
  ({ServiceDto service, CharacteristicDto characteristic})? found;
  for (final service in spec.services) {
    for (final characteristic in service.characteristics) {
      if (normalizeUuid(characteristic.uuid) != target) continue;
      if (found != null) return null;
      found = (service: service, characteristic: characteristic);
    }
  }
  return found;
}

/// Find the [CharacteristicDto] in [service] for a discovered characteristic
/// UUID, or null.
CharacteristicDto? findCharForUuid(ServiceDto service, String uuid) {
  final target = normalizeUuid(uuid);
  for (final char in service.characteristics) {
    if (normalizeUuid(char.uuid) == target) return char;
  }
  return null;
}
