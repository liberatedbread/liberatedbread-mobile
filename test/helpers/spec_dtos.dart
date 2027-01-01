// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:typed_data';

import 'package:liberated_bread_mobile/src/rust/api/device_api.dart';
import 'package:liberated_bread_mobile/src/rust/api/spec_handle.dart'
    show SpecModelDto;

/// A robot that answers a scan and has nothing at home to connect to.
const cloudOnlyRoomba = SpecModelDto(
  name: 'Roomba 405 Combo',
  specApplies: false,
  localAccessStatus: 'none_known',
  localAccessSummary: 'Only its cloud can control this model.',
);

/// A robot with a local way that isn't this app's.
const matterRoomba = SpecModelDto(
  name: 'Roomba 505 Combo',
  specApplies: false,
  localAccessStatus: 'native',
  localAccessSummary: 'Add it to a Matter controller.',
);

/// [unreachableModelWarning]'s titles for the two robots above.
const cloudOnlyTitle = 'No known way to control this without its maker\'s app';
const notDirectlyTitle = 'This app probably can\'t control this model directly';

/// A hand-built [DeviceSpecDto] for a test, naming only what the test is
/// about.
///
/// The generated constructor requires every one of its list fields, so a
/// suite that cares about a device name and one entity used to spell out
/// thirteen empty lists and an empty `Uint16List` beside them. Each of those
/// is empty here unless given, and [protocol] is `'ble'`, which is what
/// nearly every hand-built spec is.
///
/// The three identity strings stay required on purpose: the advisory
/// banners, the device-type choice and the matchers all branch on
/// [manufacturerStatus], and a shared default would let a test pass for a
/// reason it never stated.
///
/// Every parameter carries the constructor's own name and is passed straight
/// through, so a call reads like the literal it replaces. The empty lists are
/// `const`, as they were at the call sites: the DTO's `==` compares its lists
/// by identity, and canonical empties keep two specs built here comparable
/// the way two hand-written ones were. (`companyIds` cannot be `const`, so
/// each call gets its own empty list — also as before.)
DeviceSpecDto testDeviceSpec({
  required String deviceName,
  required String manufacturer,
  required String manufacturerStatus,
  String protocol = 'ble',
  String? category,
  List<String> categoryHierarchy = const [],
  String? pictogram,
  String? adminUrl,
  String? integration,
  SecurityAdvisoryDto? securityAdvisory,
  SafetyAdvisoryDto? safetyAdvisory,
  bool? bluezRawAtt,
  String? notes,
  List<String> localNamePrefixes = const [],
  List<String> localNames = const [],
  List<String> serviceUuids = const [],
  bool requireNameAndService = false,
  bool localNameAdvisory = false,
  List<ServiceDataShapeDto> serviceData = const [],
  Uint16List? companyIds,
  List<ManufacturerPrefixDto> manufacturerDataPrefixes = const [],
  List<ManufacturerMaskDto> manufacturerDataMasks = const [],
  List<MacPrefixDto> macPrefixes = const [],
  List<String> mdnsServiceTypes = const [],
  List<String> ssdpSearchTargets = const [],
  List<String> lanProtocols = const [],
  int? defaultPort,
  List<NameMatchDto> nameMatchers = const [],
  List<TxtMatchGroupDto> txtMatchGroups = const [],
  List<String> platformFallbackTypes = const [],
  List<ServiceDto> services = const [],
  String? localAccessStatus,
  String? localAccessSummary,
  String? protocolHandler,
  List<EntityDto> entities = const [],
  List<String> hiddenEntityNames = const [],
  ImageUploadDto? imageUpload,
  StoredUploadDto? storedUpload,
}) => DeviceSpecDto(
  deviceName: deviceName,
  manufacturer: manufacturer,
  manufacturerStatus: manufacturerStatus,
  protocol: protocol,
  category: category,
  categoryHierarchy: categoryHierarchy,
  pictogram: pictogram,
  adminUrl: adminUrl,
  integration: integration,
  securityAdvisory: securityAdvisory,
  safetyAdvisory: safetyAdvisory,
  bluezRawAtt: bluezRawAtt,
  notes: notes,
  localNamePrefixes: localNamePrefixes,
  localNames: localNames,
  serviceUuids: serviceUuids,
  requireNameAndService: requireNameAndService,
  localNameAdvisory: localNameAdvisory,
  serviceData: serviceData,
  companyIds: companyIds ?? Uint16List(0),
  manufacturerDataPrefixes: manufacturerDataPrefixes,
  manufacturerDataMasks: manufacturerDataMasks,
  macPrefixes: macPrefixes,
  mdnsServiceTypes: mdnsServiceTypes,
  ssdpSearchTargets: ssdpSearchTargets,
  lanProtocols: lanProtocols,
  defaultPort: defaultPort,
  nameMatchers: nameMatchers,
  txtMatchGroups: txtMatchGroups,
  platformFallbackTypes: platformFallbackTypes,
  services: services,
  localAccessStatus: localAccessStatus,
  localAccessSummary: localAccessSummary,
  protocolHandler: protocolHandler,
  entities: entities,
  hiddenEntityNames: hiddenEntityNames,
  imageUpload: imageUpload,
  storedUpload: storedUpload,
);
