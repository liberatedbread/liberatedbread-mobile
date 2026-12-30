// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/vendor_names.dart';
import '../models/iot_device.dart';
import '../services/number_registry.dart';
import 'device_spec_match_provider.dart';

/// The vendored number registries, indexed once for the life of the app.
final numberRegistryProvider = FutureProvider<NumberRegistry>(
  (ref) => NumberRegistry.load(rootBundle.loadString),
);

/// Company IDs the Bluetooth SIG registry has no name for, named by the
/// catalogue specs that declare them — see [companyNamesFromSpecs].
///
/// Separate from [numberRegistryProvider] so a row's description does not
/// wait on the whole catalogue parse: until this resolves, descriptions are
/// what the registry alone can say.
final specCompanyNamesProvider = FutureProvider<Map<int, String>>((ref) async {
  final catalogue = await ref.watch(specCatalogueProvider.future);
  return companyNamesFromSpecs([
    for (final spec in catalogue.specs)
      (ids: spec.identity.companyIds, manufacturer: spec.manufacturer),
  ]);
});

/// Each company ID the [specs] declare, named by the manufacturer of the
/// specs that declare it — when they agree.
///
/// Several vendors put an ID the SIG never assigned them in their adverts:
/// Govee's thermometers lead with 0xEC88, which the registry cannot name, so
/// a Govee H5075 was described only by the Apple iBeacon it also broadcasts.
/// The catalogue knows whose 0xEC88 is: the specs that declare it say so.
/// Makers are compared in display form ([displayVendorName]), so "Govee
/// (Shenzhen Intellirocks Tech Co., Ltd.)" and "Govee (Shenzhen Intellirocks
/// Tech / iHoment)" agree; an ID specs attribute to different makers names
/// nobody.
Map<int, String> companyNamesFromSpecs(
  Iterable<({List<int> ids, String manufacturer})> specs,
) {
  final names = <int, Set<String>>{};
  for (final spec in specs) {
    final raw = spec.manufacturer.trim();
    if (raw.isEmpty) continue;
    final maker = displayVendorName(raw);
    for (final id in spec.ids) {
      (names[id] ??= {}).add(maker);
    }
  }
  return {
    for (final MapEntry(:key, :value) in names.entries)
      if (value.length == 1) key: value.single,
  };
}

/// Apple's company ID.
const int _appleCompanyId = 0x004C;

/// Whether the record under [companyId] is an iBeacon frame: Apple's ID
/// followed by type 0x02, length 0x15.
///
/// iBeacon is a beacon FORMAT, carried under Apple's ID whoever made the
/// device — Govee thermometers send one in every scan response. It says
/// nothing about whose device this is, so it must not outrank a record that
/// does.
bool isIBeaconRecord(int companyId, List<int>? data) =>
    companyId == _appleCompanyId &&
    data != null &&
    data.length >= 2 &&
    data[0] == 0x02 &&
    data[1] == 0x15;

/// What can be said about a device that no spec matched.
///
/// Deliberately separate from a spec match: this never claims support, only
/// describes what the device put on air. A spec match says "this is an Ember
/// Mug and here is how to talk to it"; a description says "somebody at
/// Espressif made this, and it offers a battery service".
@immutable
class DeviceDescription {
  /// Who registered the device's address block, when the address is available
  /// and falls in a known one, in display form ([displayVendorName]).
  /// Frequently the chip vendor rather than the product vendor — see
  /// [NumberRegistry.vendorForMac] and [isRadioVendor].
  final String? addressVendor;

  /// Companies behind the advertised manufacturer-data records, in advertised
  /// order and display form. Empty when the device advertises none, or none
  /// are known.
  final List<String> companies;

  /// Human names for advertised standard services, e.g. "Battery Service".
  /// Vendor 128-bit UUIDs are not here — those mean something product-specific
  /// and are the spec matcher's business.
  final List<String> standardServices;

  /// Advertised service UUIDs that are NOT SIG-standard, i.e. a vendor's own.
  /// Counted rather than listed: the count is the useful part ("it offers two
  /// proprietary services"), and a raw 128-bit UUID is noise in a list.
  final int vendorServiceCount;

  const DeviceDescription({
    this.addressVendor,
    this.companies = const [],
    this.standardServices = const [],
    this.vendorServiceCount = 0,
  });

  static const DeviceDescription none = DeviceDescription();

  bool get isEmpty =>
      addressVendor == null &&
      companies.isEmpty &&
      standardServices.isEmpty &&
      vendorServiceCount == 0;

  /// The most specific maker we can name, preferring the advertised company ID
  /// over the address block, and never a radio vendor.
  ///
  /// A company ID is chosen by whoever wrote the firmware; an address block is
  /// bought by whoever assembled the radio. When they disagree the firmware is
  /// the better answer to "whose device is this?" — a Texas Instruments block
  /// under an Ember company ID is an Ember mug, not a TI product. And a chip
  /// or module vendor is not an answer at all: an Espressif block is inside
  /// thousands of brands' plugs, and a Nordic company ID is the SDK default a
  /// firmware never changed. Those are [radioVendor] instead.
  String? get maker {
    for (final name in [...companies, ?addressVendor]) {
      if (!isRadioVendor(name)) return name;
    }
    return null;
  }

  /// Who made the radio inside, when that is all the registries can say:
  /// null whenever there is a [maker], which is the better answer.
  String? get radioVendor {
    if (maker != null) return null;
    for (final name in [...companies, ?addressVendor]) {
      if (isRadioVendor(name)) return name;
    }
    return null;
  }

  /// [maker], or failing that the radio said as the radio's ("Espressif
  /// radio") so it is never read as the device's brand.
  String? get makerPhrase =>
      maker ?? (radioVendor == null ? null : vendorPhrase(radioVendor!));

  /// The services half of [summary] on its own: named standard services, else
  /// a count of proprietary ones, else null. Exists so a caller that already
  /// shows [maker] elsewhere (the title) can use this directly instead of
  /// un-joining the summary string.
  String? get servicesLine {
    if (standardServices.isNotEmpty) return standardServices.take(2).join(', ');
    if (vendorServiceCount > 0) {
      return vendorServiceCount == 1
          ? '1 custom service'
          : '$vendorServiceCount custom services';
    }
    return null;
  }

  /// One line for a device row, or null when there is genuinely nothing to say.
  ///
  /// Reads as observation rather than identification throughout — every phrase
  /// here is something the device broadcast, not a conclusion about what it is.
  String? get summary {
    final parts = [?makerPhrase, ?servicesLine];
    return parts.isEmpty ? null : parts.join(' · ');
  }
}

/// Describe a scanned device from the registries alone.
///
/// Pure so the wording can be tested without an asset bundle.
///
/// [specCompanies] names company IDs the registry cannot
/// ([specCompanyNamesProvider]); a registry name always wins over it. An
/// iBeacon record ([isIBeaconRecord]) is ranked after every other company,
/// so a device's own ID names it ahead of the beacon format it speaks.
DeviceDescription describeDevice(
  IoTDevice device,
  NumberRegistry registry, {
  Map<int, String> specCompanies = const {},
}) {
  bool beacon(int id) => isIBeaconRecord(id, device.manufacturerData[id]);
  final ranked = [
    for (final id in device.companyIds)
      if (!beacon(id)) id,
    for (final id in device.companyIds)
      if (beacon(id)) id,
  ];
  final companies = <String>[];
  for (final id in ranked) {
    final raw = registry.companyName(id) ?? specCompanies[id];
    final name = raw == null ? null : displayVendorName(raw);
    if (name != null && !companies.contains(name)) companies.add(name);
  }

  final standardServices = <String>[];
  var vendorServiceCount = 0;
  for (final uuid in device.serviceUuids) {
    final name = registry.serviceName(uuid);
    if (name == null) {
      vendorServiceCount++;
    } else if (!standardServices.contains(name)) {
      standardServices.add(name);
    }
  }

  final addressVendor = registry.vendorForMac(device.macAddress);
  return DeviceDescription(
    addressVendor: addressVendor == null
        ? null
        : displayVendorName(addressVendor),
    companies: companies,
    standardServices: standardServices,
    vendorServiceCount: vendorServiceCount,
  );
}

/// What to call a device in a list.
///
/// An advertised name always wins — it is what the owner will recognise. Only
/// when there is none does the registry get a say, and then it names the maker
/// rather than inventing a product: "Ember Technologies" tells someone far
/// more than "Unknown (A4:CF:12:…)", without pretending to know what the thing
/// is. A radio vendor is not the maker, so it is said as what it is: "Device
/// with an Espressif radio", not "Espressif", which read as a product of
/// Espressif's for every unnamed smart plug on the network.
String deviceTitle(IoTDevice device, DeviceDescription description) {
  if (device.name.isNotEmpty) return device.name;
  final maker = description.maker;
  if (maker != null) return maker;
  final radio = description.radioVendor;
  if (radio != null) {
    final article = 'AEIOU'.contains(radio[0].toUpperCase()) ? 'an' : 'a';
    return 'Device with $article $radio radio';
  }
  return 'Unknown device';
}

/// The supporting line under a device with no matched spec.
///
/// Carries the address whenever the title came from the registry, because two
/// devices from the same maker would otherwise be indistinguishable in the
/// list. Returns null when there is genuinely nothing to add.
String? deviceSubtitle(IoTDevice device, DeviceDescription description) {
  if (device.name.isEmpty) {
    // The maker (if any) is already the title; don't repeat it.
    final services = description.servicesLine;
    return [device.id, ?services].join(' · ');
  }
  return description.summary;
}

/// What the registries make of one scanned device.
///
/// Keyed on [ScanIdentity]-equivalent data via the device itself; the registry
/// lookup is cheap enough (a few binary searches) that it runs inline on build
/// rather than through a family provider.
DeviceDescription describeWith(
  AsyncValue<NumberRegistry> registry,
  IoTDevice device, {
  AsyncValue<Map<int, String>>? specCompanies,
}) {
  final loaded = registry.valueOrNull;
  return loaded == null
      ? DeviceDescription.none
      : describeDevice(
          device,
          loaded,
          specCompanies: specCompanies?.valueOrNull ?? const {},
        );
}
