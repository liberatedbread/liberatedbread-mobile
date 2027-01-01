// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show IconData;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/device_category.dart';
import '../core/device_pictogram.dart';
import '../core/find_device.dart' show signalBars;
import '../core/log.dart';
import '../models/iot_device.dart';
import '../services/spec_codec.dart';
import 'device_spec_match_provider.dart';

/// What a scanned device might be, according to the catalogue.
@immutable
class ScanGuess {
  /// The best-matching spec's device name, e.g. "Ember Mug".
  final String deviceName;
  final String manufacturer;

  /// What kind of thing the matched spec says this is, when every equally-good
  /// match agrees on one. Null when they disagree, when the spec states no
  /// category, or when this build has not met the category it states.
  ///
  /// Agreement is required for the same reason [manufacturerAgreed] exists: a
  /// shared OUI can tie four specs, and drawing the first one's icon would be
  /// the same confident guess in picture form. But agreement is a lower bar
  /// than [namesAProduct] — a UUID shared by ten of one vendor's lights cannot
  /// say which light, and can still say "light".
  final DeviceCategory? category;
  final MatchConfidence confidence;

  /// How many other specs also matched. Non-zero means the signals were not
  /// specific enough to pick one product — an OUI shared by a whole vendor's
  /// catalogue is the usual cause.
  final int otherMatches;

  /// Whether every equally-good match came from the same manufacturer.
  ///
  /// Separate from [otherMatches] because a tie between two of one vendor's
  /// products is a different thing from a tie between four vendors: the first
  /// still knows who made it, the second knows nothing but that something
  /// matched. Trivially true when nothing else matched.
  final bool manufacturerAgreed;

  /// A known, cited security problem the matched spec declares — a shared-key
  /// car alarm, a card skimmer's module. Present means this row is a WARNING,
  /// not an ordinary device: the scan badges it, tapping opens a warning page
  /// instead of the controls, and a `malicious` one raises an alert. Surfaced
  /// regardless of confidence — a *possible* skimmer is still worth flagging —
  /// so the warning wording hedges on [confidence] instead.
  final SecurityAdvisoryDto? advisory;

  /// The matched spec's finer glyph token (`nas`, `power-strip`, `phone`, …),
  /// when it declares one — a more specific icon than [category]. Null falls
  /// back to the category glyph.
  final String? pictogram;

  /// URL template to the device's own admin page (`{address}` for the host),
  /// when the matched spec declares one — an "Open admin" deep link for a
  /// recognise-only device this app does not drive.
  final String? adminUrl;

  /// True when the matched spec is `integration: identify_only` — recognised
  /// but not controlled (a SmartThings hub, a NAS, a printer) — or the device
  /// is an [unreachableModel]. The scan says so instead of claiming a
  /// "Supported device" it cannot drive.
  final bool isIdentifyOnly;

  /// True when the matched spec says BlueZ's GATT client cannot drive this
  /// device but a direct ATT channel can (its `device.host_compatibility`),
  /// and every equally good match says the same. Only the Linux direct-ATT
  /// router acts on it (direct_att_hint_provider.dart), routing such a
  /// device off BlueZ from its first connection; nothing is drawn for it.
  final bool bluezRawAtt;

  /// Catalogue index of the spec this guess speaks for — after pack
  /// shadowing, so a pack's corrected copy rather than the bundled one it
  /// replaced. Null on a hand-built guess.
  final int? specIndex;

  /// The device's model, when it is one that answers like the matched spec's
  /// and can't be controlled like them. Null for every other device.
  final SpecModelDto? unreachableModel;

  const ScanGuess({
    required this.deviceName,
    required this.manufacturer,
    required this.confidence,
    required this.otherMatches,
    required this.manufacturerAgreed,
    this.category,
    this.advisory,
    this.pictogram,
    this.adminUrl,
    this.isIdentifyOnly = false,
    this.bluezRawAtt = false,
    this.specIndex,
    this.unreachableModel,
  });

  /// This guess, for a device whose [unreachableModel] is [model]: something
  /// to name, not something to control.
  ScanGuess withUnreachableModel(SpecModelDto model) => ScanGuess(
    deviceName: deviceName,
    manufacturer: manufacturer,
    confidence: confidence,
    otherMatches: otherMatches,
    manufacturerAgreed: manufacturerAgreed,
    category: category,
    advisory: advisory,
    pictogram: pictogram,
    adminUrl: adminUrl,
    isIdentifyOnly: true,
    bluezRawAtt: bluezRawAtt,
    specIndex: specIndex,
    unreachableModel: model,
  );

  /// This row is a security warning rather than a controllable device.
  bool get isSecurityWarning => advisory != null;

  /// A `malicious` advisory — a device that should not be there at all (a
  /// skimmer). The scan alerts on these, rather than only badging them.
  bool get isMalicious => advisory?.severity == 'malicious';

  /// Reduce a matcher result to a guess, or null when nothing matched.
  ///
  /// The one place the "best match plus how contested it was" policy lives —
  /// both the BLE and Wi-Fi guess providers go through it, so `namesAProduct`
  /// can never mean different things on different tabs. Rust returns matches
  /// best-first; `otherMatches` counts only ties at the best confidence,
  /// because a Strong match is not made ambiguous by a trailing Possible one.
  ///
  /// Matches are first collapsed by [collapseShadowed], so a pack's copy of a
  /// bundled spec is one candidate, not a tie with itself; pass the
  /// [identities] the matcher ran against so a shadowed match is re-pointed
  /// at the pack copy even when only the bundled one matched.
  static ScanGuess? fromMatches(
    List<ScanMatch> raw, {
    List<SpecIdentityDto>? identities,
  }) {
    final matches = collapseShadowed(raw, identities: identities);
    if (matches.isEmpty) return null;
    final best = matches.first;
    final tied = matches
        .skip(1)
        .where((m) => m.confidence == best.confidence && !outranks(best, m))
        .toList();
    final category = DeviceCategory.parse(best.category);
    return ScanGuess(
      deviceName: best.deviceName,
      manufacturer: best.manufacturer,
      confidence: best.confidence,
      otherMatches: tied.length,
      manufacturerAgreed: tied.every(
        (m) => m.manufacturer == best.manufacturer,
      ),
      category: tied.every((m) => DeviceCategory.parse(m.category) == category)
          ? category
          : null,
      // From the best match. A warning spec matches on specific names (KARR,
      // HC-05), so it does not tie with a real product; take the top match's
      // advisory rather than require agreement, so a warning is never dropped.
      advisory: best.securityAdvisory,
      // The spec's own token, else one read off its name and category, so
      // a laser distance meter and an LED sign stop wearing their category's
      // generic glyph (see [DevicePictogram.infer]). An inferred token needs
      // the same agreement the category does: a tie between a thermometer and
      // a soil sensor draws neither's picture.
      pictogram: best.pictogram ?? _agreedInference([best, ...tied]),
      adminUrl: best.adminUrl,
      isIdentifyOnly: best.integration == 'identify_only',
      // Agreement, like category: a device that merely might be the one
      // BlueZ cannot drive must not be taken off BlueZ for it.
      bluezRawAtt:
          (best.bluezRawAtt ?? false) &&
          tied.every((m) => m.bluezRawAtt ?? false),
      specIndex: best.specIndex,
    );
  }

  /// Whether [a] is strictly better evidenced than [b]: every signal [b]
  /// matched on, [a] matched on too, and [a] matched at least one more.
  /// "Signal" means [ScanMatch.promotionEvidence], the evidence the Rust
  /// matcher let count towards the confidence tier, and never the
  /// `matched_*` diagnostic lists.
  ///
  /// Confidence is a tier, not a score, so two Strong matches tie even when
  /// one is plainly the better: a Govee H5075 matches its own spec on its
  /// name, its 0xEC88 company id AND its 0xEC88 service UUID, and the RGBIC
  /// light spec on the name and the id alone (that spec's bare "GVH" prefix
  /// is loose on purpose). Counted as a tie, the thermometer's row could not
  /// say "Govee H5075". A rival whose evidence is a strict subset is not an
  /// equally good answer, so it does not count against [namesAProduct].
  ///
  /// Conservative by construction: evidence that differs in kind (two
  /// specs matching different service UUIDs, different manufacturer-data
  /// prefixes) is not a subset either way, and the tie stands. So does a
  /// tie on identical evidence — the same advert without its service UUID
  /// is, honestly, either device.
  ///
  /// Only promotion-eligible evidence counts, for the same reason the matcher
  /// keeps it out of the tier. A low-confidence OUI (the H5075's A4:C1:38 is
  /// a shared Telink block), a SIG service UUID (Battery Service) and a
  /// platform company id are reported and count for nothing there. If they
  /// counted here, they would undo that: the same advert without its 0xEC88
  /// UUID would name the thermometer on the strength of the Telink block,
  /// and of two specs tied on a name, the one that also declares Battery
  /// Service would win.
  @visibleForTesting
  static bool outranks(ScanMatch a, ScanMatch b) {
    final ofA = a.promotionEvidence.toSet();
    final ofB = b.promotionEvidence.toSet();
    return ofA.length > ofB.length && ofA.containsAll(ofB);
  }

  /// [matches] with the pack-wins shadowing rule applied, best-first order
  /// kept: one entry per `deviceName|manufacturer`, at the rank of that key's
  /// best match, carrying the fields of the key's LAST catalogue entry.
  ///
  /// Pack specs load after bundled ones and must win ([specEntriesByKey]),
  /// but the matcher ranks every catalogue entry and breaks ties by lower
  /// index. A pack's corrected copy of a bundled spec therefore tied with
  /// its own original: the row lost its product name ("Ember Mug" became
  /// "Ember device"), setup help went quiet (it needs [namesAProduct]), and
  /// the advisory, pictogram and admin URL came from the stale bundled copy.
  ///
  /// [identities] is the list the matcher ran against (so `specIndex`
  /// indexes it). Without it only matches that both came back can collapse.
  static List<ScanMatch> collapseShadowed(
    List<ScanMatch> matches, {
    List<SpecIdentityDto>? identities,
  }) {
    if (matches.isEmpty) return matches;
    String keyOf(String name, String manufacturer) =>
        specKeyOf(name, manufacturer);
    final winner = <String, int>{};
    if (identities != null) {
      for (var i = 0; i < identities.length; i++) {
        winner[keyOf(identities[i].deviceName, identities[i].manufacturer)] = i;
      }
    }
    final byIndex = <int, ScanMatch>{};
    for (final m in matches) {
      byIndex[m.specIndex] = m;
      final key = keyOf(m.deviceName, m.manufacturer);
      final w = winner[key];
      if (w == null || m.specIndex > w) winner[key] = m.specIndex;
    }
    final seen = <String>{};
    final out = <ScanMatch>[];
    for (final m in matches) {
      final key = keyOf(m.deviceName, m.manufacturer);
      if (!seen.add(key)) continue;
      final w = winner[key]!;
      if (w == m.specIndex) {
        out.add(m);
        continue;
      }
      final other = byIndex[w];
      if (other != null) {
        out.add(_withIdentityOf(m, other));
      } else if (identities != null && w >= 0 && w < identities.length) {
        out.add(_withIdentity(m, w, identities[w]));
      } else {
        out.add(m);
      }
    }
    return out;
  }

  /// [evidence]'s rank and evidence, speaking for [source]'s spec.
  static ScanMatch _withIdentityOf(ScanMatch evidence, ScanMatch source) =>
      ScanMatch(
        specIndex: source.specIndex,
        deviceName: source.deviceName,
        manufacturer: source.manufacturer,
        category: source.category,
        pictogram: source.pictogram,
        adminUrl: source.adminUrl,
        integration: source.integration,
        securityAdvisory: source.securityAdvisory,
        bluezRawAtt: source.bluezRawAtt,
        confidence: evidence.confidence,
        matchedByNamePrefix: evidence.matchedByNamePrefix,
        matchedServiceUuids: evidence.matchedServiceUuids,
        matchedCompanyIds: evidence.matchedCompanyIds,
        matchedManufacturerPrefixes: evidence.matchedManufacturerPrefixes,
        matchedMacPrefix: evidence.matchedMacPrefix,
        matchedServiceTypes: evidence.matchedServiceTypes,
        promotionEvidence: evidence.promotionEvidence,
      );

  static ScanMatch _withIdentity(
    ScanMatch evidence,
    int specIndex,
    SpecIdentityDto source,
  ) => ScanMatch(
    specIndex: specIndex,
    deviceName: source.deviceName,
    manufacturer: source.manufacturer,
    category: source.category,
    pictogram: source.pictogram,
    adminUrl: source.adminUrl,
    integration: source.integration,
    securityAdvisory: source.securityAdvisory,
    bluezRawAtt: source.bluezRawAtt,
    confidence: evidence.confidence,
    matchedByNamePrefix: evidence.matchedByNamePrefix,
    matchedServiceUuids: evidence.matchedServiceUuids,
    matchedCompanyIds: evidence.matchedCompanyIds,
    matchedManufacturerPrefixes: evidence.matchedManufacturerPrefixes,
    matchedMacPrefix: evidence.matchedMacPrefix,
    matchedServiceTypes: evidence.matchedServiceTypes,
    promotionEvidence: evidence.promotionEvidence,
  );

  /// Whether this guess is specific enough to put a product name in front of a
  /// user. A [MatchConfidence.possible] match is one shared OUI: it says the
  /// device is worth a look, not which device it is. Saying "Mi Flora" on the
  /// strength of a Xiaomi OUI would be a confident lie.
  bool get namesAProduct =>
      confidence != MatchConfidence.possible && otherMatches == 0;

  /// The icon to draw for this device: its class where the catalogue agrees on
  /// one, and [fallback] — the tab's own generic glyph — otherwise.
  ///
  /// A category only ever comes from a matched spec, never from a heuristic
  /// over the advertised name, so a row whose icon is not the fallback is one
  /// the catalogue actually placed. Names are suggestive ("LEDBlue-A1B2C3")
  /// and it is tempting to read them, but a guess drawn in the same glyph as a
  /// real match is a claim with its evidence stripped off — and
  /// [DeviceDescription] already says the true version of that, naming who
  /// made the device and what it offers, out of the registries.
  /// The pictogram every one of [matches] infers, or null when they differ
  /// or none infers one.
  static String? _agreedInference(List<ScanMatch> matches) {
    final tokens = {
      for (final m in matches)
        DevicePictogram.infer(deviceName: m.deviceName, category: m.category),
    };
    return tokens.length == 1 ? tokens.single : null;
  }

  IconData iconOr(IconData fallback) =>
      DevicePictogram.iconFor(pictogram) ?? category?.icon ?? fallback;

  /// Short label for the scan list.
  ///
  /// The `possible` branch names the manufacturer only when the tied matches
  /// agree on one. Four specs from four vendors can match a single shared OUI,
  /// and reporting the first of them badged every one of those devices
  /// "Possibly Enphase Energy" — the same confident lie [namesAProduct] exists
  /// to prevent, one rung further down.
  ///
  /// A tie at the top two tiers keeps whatever the tied specs DO agree on
  /// instead of collapsing to "Supported device": three Govee light specs
  /// sharing a service UUID are still a "Govee light", and five vendors'
  /// strips answering one generic protocol are still a "Supported light". The
  /// matcher knew that much, and a badge that says less than it knows makes
  /// every tied row on the list read the same.
  String get label {
    // A recognise-only device is named, never claimed as "supported": we know
    // what it is, we just do not drive it. Fall back to the manufacturer, then
    // the kind, then a bare "Recognized device", when the exact product is
    // contested.
    if (isIdentifyOnly) {
      if (unreachableModel case final model?) return model.name;
      if (namesAProduct) return deviceName;
      if (manufacturerAgreed) return manufacturer;
      final kind = _kind;
      return kind == null ? 'Recognized device' : 'Recognized $kind';
    }
    return switch (confidence) {
      MatchConfidence.strong => namesAProduct ? deviceName : _tiedLabel(),
      MatchConfidence.likely =>
        namesAProduct ? 'Likely $deviceName' : _tiedLabel(likely: true),
      MatchConfidence.possible =>
        manufacturerAgreed ? 'Possibly $manufacturer' : 'Possibly supported',
    };
  }

  /// The label for a Strong or Likely match that could not name one product,
  /// from what the tied specs agree on: the maker, the kind, both, or neither.
  String _tiedLabel({bool likely = false}) {
    final kind = _kind;
    final hedge = likely ? 'Likely ' : '';
    if (manufacturerAgreed) {
      if (kind != null) return '$hedge$manufacturer $kind';
      return likely ? 'Likely $manufacturer' : '$manufacturer device';
    }
    final supported = likely ? 'Likely supported' : 'Supported';
    return kind == null
        ? (likely ? supported : 'Supported device')
        : '$supported $kind';
  }

  /// [category] as a noun for the middle of a label — "light", "TV" — or null
  /// when the tied specs did not agree on one, or when the class says nothing
  /// a person would call the device ("Device", "Protocol reference").
  String? get _kind {
    final c = category;
    if (c == null ||
        c == DeviceCategory.other ||
        c == DeviceCategory.reference ||
        c == DeviceCategory.warning) {
      return null;
    }
    // An initialism stays upper-case: "Supported TV", not "Supported tv".
    final noun = c.label;
    return noun == noun.toUpperCase() ? noun : noun.toLowerCase();
  }
}

/// A payload shape as [ScanIdentity.of] weighs it: a prefix is a pattern with
/// no mask, every bit of it read.
typedef _PayloadShape = ({Uint8List pattern, Uint8List? mask});

/// The identifying half of a scanned device — everything matching reads, and
/// nothing it doesn't.
///
/// A class rather than a record so the provider family key has value equality
/// over the lists: a fresh list instance on every advertisement would otherwise
/// defeat the family cache and re-run matching for each rssi tick.
@immutable
class ScanIdentity {
  final String name;
  final List<String> serviceUuids;
  final List<int> companyIds;

  /// Manufacturer-specific payloads by company id, cut down to the part a
  /// declared shape reads — see [ScanIdentity.of]. Empty unless one fits, so
  /// a device with only a company id keys the same as it always did.
  final Map<int, List<int>> manufacturerData;

  /// Service data under the UUIDs the catalogue declares, cut down the same
  /// way. An empty list says the UUID is there and no declared bytes fit.
  final Map<String, List<int>> serviceData;
  final String? macAddress;

  const ScanIdentity({
    required this.name,
    required this.serviceUuids,
    required this.companyIds,
    required this.macAddress,
    this.manufacturerData = const {},
    this.serviceData = const {},
  });

  /// [device]'s identity, keeping of its manufacturer data only what
  /// [declaredPrefixes] and [declaredMasks] — the payload shapes the
  /// catalogue declares, by company id — say matching reads. Screens build
  /// one through [scanIdentityOfProvider], which has both.
  ///
  /// The whole payload is not identity. A thermometer re-encodes its reading
  /// into every advertisement and an iPhone's Continuity bytes change by the
  /// second, so keying on them would re-run matching on every packet, and
  /// blank the row's badge while it ran — the very cache this class exists
  /// to keep. What matching reads of a record is whether it fits a declared
  /// shape: starts with a prefix, or agrees with a pattern on the bits a mask
  /// picks out. So a record is kept only when it fits one, cut to the longest
  /// it fits and with every bit none of them reads zeroed. A caller with no
  /// catalogue in hand gets an identity blind to payloads, matched on
  /// everything else.
  ScanIdentity.of(
    IoTDevice device, {
    Map<int, List<Uint8List>> declaredPrefixes = const {},
    Map<int, List<ManufacturerMaskDto>> declaredMasks = const {},
    Map<String, List<ServiceDataShapeDto>> declaredServiceData = const {},
  }) : name = device.name,
       serviceUuids = device.serviceUuids,
       companyIds = device.companyIds,
       manufacturerData = {
         for (final record in device.manufacturerData.entries)
           record.key: ?_readPart(record.value, [
             for (final prefix in declaredPrefixes[record.key] ?? const [])
               (pattern: prefix, mask: null),
             for (final shape in declaredMasks[record.key] ?? const [])
               (pattern: shape.pattern, mask: shape.mask),
           ]),
       },
       serviceData = {
         for (final record in device.serviceData.entries)
           if (declaredServiceData[record.key] case final declared?)
             record.key:
                 _readPart(record.value, [
                   for (final shape in declared)
                     (pattern: shape.pattern, mask: shape.mask),
                 ]) ??
                 const [],
       },
       macAddress = device.macAddress;

  /// The part of [data] that the [shapes] it fits read, or null when it fits
  /// none.
  static List<int>? _readPart(List<int> data, List<_PayloadShape> shapes) {
    final fitting = shapes.where((s) => _fits(data, s)).toList();
    if (fitting.isEmpty) return null;
    int longestOf(List<_PayloadShape> of) =>
        of.fold(0, (longest, s) => math.max(longest, s.pattern.length));
    final kept = [
      for (var i = 0; i < longestOf(fitting); i++)
        data[i] & fitting.fold(0, (bits, s) => bits | _bitsRead(s, i)),
    ];
    // Zeroing what nobody reads must not turn the record into one that fits a
    // shape the real one does not. Then the bytes themselves are kept: it
    // may key the row more often, and it is never a wrong answer.
    if (shapes.any((s) => !_fits(data, s) && _fits(kept, s))) {
      return data.sublist(0, math.min(data.length, longestOf(shapes)));
    }
    return kept;
  }

  /// Which bits of byte [i] of a payload [shape] compares.
  static int _bitsRead(_PayloadShape shape, int i) =>
      i >= shape.pattern.length ? 0 : shape.mask?[i] ?? 0xff;

  /// Rust's own two comparisons, `starts_with` and the masked one. An empty
  /// pattern fits nothing: it would be the bare company id again.
  static bool _fits(List<int> data, _PayloadShape shape) {
    final pattern = shape.pattern;
    if (pattern.isEmpty || data.length < pattern.length) return false;
    for (var i = 0; i < pattern.length; i++) {
      if ((data[i] ^ pattern[i]) & _bitsRead(shape, i) != 0) return false;
    }
    return true;
  }

  @override
  bool operator ==(Object other) =>
      other is ScanIdentity &&
      other.name == name &&
      other.macAddress == macAddress &&
      listEquals(other.serviceUuids, serviceUuids) &&
      listEquals(other.companyIds, companyIds) &&
      sameManufacturerData(other.manufacturerData, manufacturerData) &&
      sameAdvertisedData(other.serviceData, serviceData);

  @override
  int get hashCode => Object.hash(
    name,
    macAddress,
    Object.hashAll(serviceUuids),
    Object.hashAll(companyIds),
    _hashOf(manufacturerData),
    _hashOf(serviceData),
  );

  /// Order-independent over the map: two identities that compare equal by
  /// [sameManufacturerData] must hash alike whatever order their records
  /// were inserted in.
  static int _hashOf<K extends Comparable<Object>>(Map<K, List<int>> data) {
    final keys = data.keys.toList()..sort();
    return Object.hashAll([
      for (final key in keys) Object.hash(key, Object.hashAll(data[key]!)),
    ]);
  }
}

/// The catalogue reduced to its identifying fields, derived once.
///
/// The scan path asks about the whole catalogue for every newly seen device.
/// Passing full [DeviceSpecDto]s each time would push every service,
/// characteristic and entity across the FFI boundary per device; the identity
/// projection is a few strings per spec.
final specIdentitiesProvider = FutureProvider<List<SpecIdentityDto>>((
  ref,
) async {
  final catalogue = await ref.watch(specCatalogueProvider.future);
  // The projection is the catalogue's own — built once where the specs were
  // parsed (in Rust, on the production codec), not rebuilt per spec here out
  // of a DTO that no longer crosses. The scan-list badge, the warning screen
  // and the malicious-device alert all read the advisory off the identity the
  // matcher returns, so a field dropped from this projection makes a whole
  // feature inert in production while its widget tests (which build
  // identities by hand) stay green; the golden test compares the projection
  // to the by-value one over the entire vendored catalogue.
  return [for (final entry in catalogue.specs) entry.identity];
});

/// The manufacturer-data payload prefixes the catalogue declares, by company
/// id: with [declaredManufacturerMasksProvider], all a [ScanIdentity] keeps
/// of a record. Empty until the identities have loaded, so a row keyed before
/// then is keyed again — once — when they do.
final declaredManufacturerPrefixesProvider =
    Provider<Map<int, List<Uint8List>>>((ref) {
      final identities = ref.watch(specIdentitiesProvider).valueOrNull;
      if (identities == null) return const {};
      final byCompany = <int, List<Uint8List>>{};
      for (final identity in identities) {
        for (final declared in identity.manufacturerDataPrefixes) {
          (byCompany[declared.companyId] ??= []).add(declared.prefix);
        }
      }
      return byCompany;
    });

/// The masked payload shapes the catalogue declares, by company id. See
/// [declaredManufacturerPrefixesProvider].
final declaredManufacturerMasksProvider =
    Provider<Map<int, List<ManufacturerMaskDto>>>((ref) {
      final identities = ref.watch(specIdentitiesProvider).valueOrNull;
      if (identities == null) return const {};
      final byCompany = <int, List<ManufacturerMaskDto>>{};
      for (final identity in identities) {
        for (final declared in identity.manufacturerDataMasks) {
          (byCompany[declared.companyId] ??= []).add(declared);
        }
      }
      return byCompany;
    });

/// The service data the catalogue declares, by UUID. See
/// [declaredManufacturerPrefixesProvider].
final declaredServiceDataProvider =
    Provider<Map<String, List<ServiceDataShapeDto>>>((ref) {
      final identities = ref.watch(specIdentitiesProvider).valueOrNull;
      if (identities == null) return const {};
      final byUuid = <String, List<ServiceDataShapeDto>>{};
      for (final identity in identities) {
        for (final declared in identity.serviceData) {
          (byUuid[declared.uuid] ??= []).add(declared);
        }
      }
      return byUuid;
    });

/// Reduces a device to its [ScanIdentity] under the loaded catalogue.
///
/// How every screen builds one. Which payload bytes count is the catalogue's
/// call, and a screen that passed on only half of it matched a device on less
/// than its row did: a Braun IPL handset was listed as an Oral-B toothbrush
/// because the byte that tells them apart is a masked shape, and the list was
/// only ever told about prefixes.
final scanIdentityOfProvider = Provider<ScanIdentity Function(IoTDevice)>((
  ref,
) {
  final prefixes = ref.watch(declaredManufacturerPrefixesProvider);
  final masks = ref.watch(declaredManufacturerMasksProvider);
  final serviceData = ref.watch(declaredServiceDataProvider);
  return (device) => ScanIdentity.of(
    device,
    declaredPrefixes: prefixes,
    declaredMasks: masks,
    declaredServiceData: serviceData,
  );
});

/// What the catalogue makes of one scanned device, or `null` when nothing
/// matched (or the native codec is unavailable).
///
/// Keyed on [ScanIdentity], not on the device id, so a device that keeps
/// advertising unchanged is matched once no matter how much its rssi moves.
/// `autoDispose` because the family key is the device's identity, and BLE
/// privacy mode mints a fresh rotating address every few minutes: without it,
/// every identity ever seen stays cached for the life of the app. Visible rows
/// keep their entry alive by watching it.
final scanGuessProvider = FutureProvider.autoDispose
    .family<ScanGuess?, ScanIdentity>((ref, identity) async {
      // Both watched BEFORE the first await: a watch after one runs whenever
      // the catalogue resolves, and if the scope was disposed meanwhile (a
      // device screen closed, a test ended) it throws "Tried to read a
      // provider from a ProviderContainer that was already disposed".
      final catalogueFuture = ref.watch(specCatalogueProvider.future);
      final identitiesFuture = ref.watch(specIdentitiesProvider.future);
      final catalogue = await catalogueFuture;
      final identities = await identitiesFuture;
      if (identities.isEmpty) return null;

      final List<ScanMatch> matches;
      try {
        // Through the catalogue, which holds the identities: only the device
        // crosses the FFI, not ~200 identities per newly seen device.
        matches = await catalogue.matchScanned(
          ScannedDeviceDto(
            name: identity.name,
            serviceUuids: identity.serviceUuids,
            companyIds: Uint16List.fromList(identity.companyIds),
            manufacturerData: manufacturerRecordsOf(identity.manufacturerData),
            serviceData: serviceDataRecordsOf(identity.serviceData),
            macAddress: identity.macAddress,
          ),
        );
      } catch (e) {
        // A scan must not fail because matching did. The device still lists, just
        // without a guess against its name.
        Log.spec.warning(
          'scan matching failed for "${identity.name}"',
          error: e,
        );
        return null;
      }
      return ScanGuess.fromMatches(matches, identities: identities);
    });

/// A device paired with what the catalogue makes of it.
@immutable
class Ranked<T> {
  final T device;

  /// `null` while matching is still in flight, or when nothing matched.
  final ScanGuess? guess;

  const Ranked({required this.device, this.guess});

  /// Whether this belongs above the fold. A [MatchConfidence.possible] match
  /// does not: a shared OUI is not grounds for telling someone their device is
  /// supported, only for keeping it off the bottom of the pile. Nor does an
  /// `identify_only` device (a NAS, a SmartThings hub): it is recognised, not
  /// controlled, so it sits with the detected devices, not the supported ones.
  bool get isLikelySupported =>
      guess != null &&
      guess!.confidence != MatchConfidence.possible &&
      !guess!.isIdentifyOnly;
}

/// The header over [supported] (a [rankDevices] `likelySupported` group),
/// no more hedged than its rows: nothing but strong matches (each badged as
/// the device itself) is simply supported; one "Likely" row and the header
/// says so too. One decision for the BLE and Wi-Fi tabs.
String supportedGroupLabel(Iterable<Ranked<Object?>> supported) =>
    supported.every((e) => e.guess?.confidence == MatchConfidence.strong)
    ? 'Supported'
    : 'Likely supported';

/// A scanned BLE device paired with its guess.
typedef RankedDevice = Ranked<IoTDevice>;

/// Split devices into the ones the catalogue recognises and the rest.
///
/// A pure function of the devices and their guesses so the ordering rules can
/// be tested without a widget tree or a native library. Ordering within each
/// group is by confidence, then by the caller's tie-break — the one thing that
/// legitimately differs between the BLE and Wi-Fi tabs. Everything else (the
/// partition, and "possible never counts as supported") exists once, here.
({List<Ranked<T>> likelySupported, List<Ranked<T>> other}) rankDevices<T>(
  List<T> devices,
  ScanGuess? Function(T device) guessFor,
  int Function(Ranked<T> a, Ranked<T> b) tieBreak,
) {
  final ranked = [
    for (final device in devices)
      Ranked(device: device, guess: guessFor(device)),
  ];

  int byConfidenceThenTieBreak(Ranked<T> a, Ranked<T> b) {
    final aRank = a.guess?.confidence.index ?? -1;
    final bRank = b.guess?.confidence.index ?? -1;
    if (aRank != bRank) return bRank.compareTo(aRank);
    return tieBreak(a, b);
  }

  final likelySupported = ranked.where((r) => r.isLikelySupported).toList()
    ..sort(byConfidenceThenTieBreak);
  final other = ranked.where((r) => !r.isLikelySupported).toList()
    ..sort(byConfidenceThenTieBreak);
  return (likelySupported: likelySupported, other: other);
}

/// Split scanned BLE devices, breaking ties by freshness, then signal band,
/// then by which was found first — a recognised device across the room still
/// outranks an anonymous one on the desk, because knowing what something is
/// matters more here than how close it is.
///
/// Freshness comes first within a group because a stale row's signal reading is
/// a memory, not a measurement: a device that fell silent while showing -40 dBm
/// would otherwise sit at the top of the list, above everything the scan can
/// actually still hear. [isStale] defaults to "nothing is stale", for callers
/// that do not track it.
///
/// Then the signal band, not the raw dBm, and first-seen order inside a band.
/// A continuous scan reports a device several times a second and its rssi
/// wanders a few dB while nothing physically moves, so sorting on the exact
/// number makes neighbouring rows trade places continuously — which is not
/// just ugly: it means the row under a finger can change between deciding to
/// tap and tapping. Both remaining keys are things that do not move, so a row
/// only changes position when the device genuinely does.
///
/// [bandFor] is the band a device is held in. The scan screen passes its
/// manager's, which smooths the reading and keeps a band with hysteresis and
/// a dwell, because [signalBars] of the raw reading is only still inside a
/// band: a device whose reading hovers around -70 flipped between 2 and 3
/// bars on every advertisement and jumped a group each time — the same
/// finger-versus-row failure, one boundary over. It defaults to [signalBars]
/// of the reading for callers that do not track one.
({List<RankedDevice> likelySupported, List<RankedDevice> other})
rankScannedDevices(
  List<IoTDevice> devices,
  ScanGuess? Function(IoTDevice device) guessFor, {
  bool Function(IoTDevice device)? isStale,
  int Function(IoTDevice device)? bandFor,
}) => rankDevices(devices, guessFor, (a, b) {
  final aStale = isStale?.call(a.device) ?? false;
  final bStale = isStale?.call(b.device) ?? false;
  if (aStale != bStale) return aStale ? 1 : -1;
  int bandOf(IoTDevice device) =>
      bandFor?.call(device) ?? signalBars(device.rssi);
  final band = bandOf(b.device).compareTo(bandOf(a.device));
  if (band != 0) return band;
  final found = a.device.discoveredAt.compareTo(b.device.discoveredAt);
  // Same band, same instant (a single scan batch can deliver both):
  // the id is arbitrary but stable, which is the whole requirement.
  return found != 0 ? found : a.device.id.compareTo(b.device.id);
});
