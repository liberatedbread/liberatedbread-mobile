// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/device_category.dart';
import '../core/hex.dart';
import '../core/hue_bridge_id.dart';
import '../core/log.dart';
import '../services/saved_designs_store.dart';
import '../services/panel_resolution_cache.dart';
import '../services/device_group_store.dart';
import '../services/group_runner.dart';
import '../services/health_history_store.dart';
import '../services/hub_credential_store.dart';
import '../services/hue_bridge_vocabulary.dart';
import '../services/reading_history_store.dart';
import '../services/saved_device_store.dart';
import '../services/saved_network_device_store.dart';
import '../services/ble_credentials.dart';
import '../services/device_credential_store.dart';
import '../services/direct_att/direct_att_router.dart';
import '../services/rabbit_air_key_store.dart';
import '../services/roomba_credential_store.dart';
import '../services/tls_trust.dart';
import '../services/wake_on_lan_service.dart';
import 'ble_provider.dart';
import 'device_spec_match_provider.dart';
import 'panel_resolution_cache_provider.dart';
import 'ble_session_provider.dart' show bleSessionVariants, mayNeedBleSession;
import 'hub_control_provider.dart';
import 'network_control_provider.dart';
import 'saved_device_provider.dart';
import 'saved_network_device_provider.dart';
import 'scan_match_provider.dart';
import 'spec_choice_provider.dart';
import 'spec_codec_provider.dart';
import 'temperature_unit_provider.dart';

/// Categories that never take part in grouping: `reference` specs document a
/// protocol rather than a device, `vehicle` covers OBD dongles — serial bridges
/// into a car, not endpoints a bulk on/off or battery sweep should ever touch —
/// and `printer` is a per-job action surface (a raster label printer now
/// resolves to a non-null control surface with no commands, so without this it
/// would appear as a group member that does nothing when the group is run).
const Set<DeviceCategory> kNonGroupableCategories = {
  DeviceCategory.reference,
  DeviceCategory.vehicle,
  DeviceCategory.printer,
};

/// Whether a device with this recorded `device.category` value may take part
/// in groups. The one spelling of the rule — the members provider, the group
/// editor's candidate list and save filter, and the tile counts all call
/// this, so they cannot drift on which devices a run would actually touch.
/// Null (kind not known yet) is groupable: battery reads need no spec, and
/// the runner matches one on connect.
bool isGroupable(String? category) =>
    !kNonGroupableCategories.contains(DeviceCategory.parse(category));

final deviceGroupStoreProvider = Provider<DeviceGroupStore>(
  (ref) => DeviceGroupStore(ref.watch(sharedPreferencesProvider)),
);

/// The user's custom groups, in creation order.
class DeviceGroupsNotifier extends StateNotifier<List<DeviceGroup>> {
  final DeviceGroupStore _store;

  /// Tie-break suffix for [create]'s ids. `DateTime.now()` is only
  /// millisecond-precise on some platforms (web), where two quick creations
  /// could mint the same stamp — and identical ids make the second group
  /// silently overwrite the first in the store. Static so notifiers recreated
  /// by provider rebuilds keep counting instead of restarting at zero.
  static int _creationSeq = 0;

  DeviceGroupsNotifier(this._store) : super(_store.load());

  Future<DeviceGroup> create({
    required String name,
    required List<String> deviceIds,
  }) async {
    final group = DeviceGroup(
      // Stamp + sequence over a uuid dependency: ids only need to be unique
      // within one user's handful of groups, and creation is a user gesture.
      id: 'g${DateTime.now().microsecondsSinceEpoch}-${_creationSeq++}',
      name: name,
      deviceIds: deviceIds,
    );
    state = await _store.save(group);
    return group;
  }

  Future<void> update(DeviceGroup group) async {
    state = await _store.save(group);
  }

  Future<void> remove(String id) async {
    state = await _store.remove(id);
  }

  /// Hand [oldId]'s place in every group to [newId] — see
  /// [DeviceGroupStore.replaceDevice].
  Future<void> replaceDevice(String oldId, String newId) async {
    state = await _store.replaceDevice(oldId, newId);
  }

  /// Drop a forgotten device from every group, so its membership cannot
  /// resurrect when the same device is saved again later.
  Future<void> pruneDevice(String deviceId) async {
    state = await _store.removeDevice(deviceId);
  }
}

final deviceGroupsProvider =
    StateNotifierProvider<DeviceGroupsNotifier, List<DeviceGroup>>(
      (ref) => DeviceGroupsNotifier(ref.watch(deviceGroupStoreProvider)),
    );

/// The per-device preferences that are not secrets: the spec the user picked
/// for this device, the LED designs saved against it, and its remembered panel
/// size.
///
/// They live in SharedPreferences keyed by the device id, so nothing above
/// clears them — and because a re-saved device gets the same id, every one of
/// them silently came back. The spec choice is the one that misleads: a device
/// removed because the app had matched it to the wrong spec was re-added
/// already wrong, with no way to see why. Optional for the same reason the
/// credential stores are: the caller resolves them from its ref.
Future<void> _forgetDevicePreferences(
  String deviceId, {
  SpecChoicesNotifier? specChoices,
  SavedDesignsStore? savedDesigns,
  PanelResolutionCache? panelResolutions,
}) async {
  // Through the notifier, not the store: the choice is also held in
  // [specChoicesProvider]'s state, which the matcher reads, so clearing
  // only the stored copy let a device re-added in the same session come
  // back with the very choice it was removed over.
  await specChoices?.clear(deviceId);
  await savedDesigns?.clear(deviceId);
  await panelResolutions?.forget(deviceId);
}

/// Forget a saved device everywhere, in the one crash-safe order.
///
/// Group membership goes first: dying between the two writes then leaves a
/// saved device with no memberships (harmless), never a stored membership
/// without a device — that one silently resurrects if the same id is ever
/// saved again. Takes the notifiers rather than a ref so callers are forced
/// to resolve them before their first await (reading a ref after an async
/// gap throws once the calling widget is disposed), and so every future
/// forget path gets the cascade by construction instead of remembering to
/// copy it.
Future<void> forgetDevice({
  required SavedDevicesNotifier savedDevices,
  required DeviceGroupsNotifier groups,
  required String deviceId,
  RabbitAirKeyStore? rabbitAir,
  DeviceCredentialStore? credentials,
  DirectAttRouter? directAtt,
  SpecChoicesNotifier? specChoices,
  SavedDesignsStore? savedDesigns,
  PanelResolutionCache? panelResolutions,
}) async {
  await groups.pruneDevice(deviceId);
  await savedDevices.remove(deviceId);
  await _forgetDevicePreferences(
    deviceId,
    specChoices: specChoices,
    savedDesigns: savedDesigns,
    panelResolutions: panelResolutions,
  );
  // The secrets a BLE record can own. What its owner entered: a padlock's
  // password, a sprinkler's PIN, a mesh key. And a Rabbit Air's key: one
  // driven over BLE files
  // its AES user key under the BLE identity until a handshake reveals the
  // Thing ID (RabbitAirBleControl.bleScope), and nothing else ever clears
  // that scope. Forgetting the device has to mean forgetting it — see the
  // network sibling below for the longer argument.
  await rabbitAir?.forget('ble-$deviceId');
  await credentials?.forget(bleCredentialIdentity(deviceId));
  // And the Linux direct-ATT routing (null off Linux). A hand-over remembers
  // a device for good, and the heuristic behind it cannot tell a one-off slow
  // drop from the silent-probe stall: without this a misrouted device stayed
  // off BlueZ — no RSSI, no BlueZ pairing — across Remove and re-save, with
  // nothing in the app able to route it back.
  await directAtt?.forget(deviceId);
}

/// Move a saved BLE device to a new identifier, with everything filed under
/// the old one.
///
/// A CoreBluetooth identifier belongs to one phone: a saved row restored from
/// an iCloud backup, or one the OS has since re-minted an identifier for,
/// names a peripheral this phone has never heard. Re-linking finds the device
/// on air and gives the row its new identifier — and a row is more than its
/// line in the list. Everything keyed by a BLE device id is enumerated here,
/// the same set [forgetDevice] clears plus the health history it leaves:
///
/// - the saved record itself (name, category, matched spec);
/// - group memberships, each at its place in the group's order;
/// - the spec the user picked for it;
/// - LED designs saved against it, and its remembered panel size;
/// - health measurements and other readings recorded from it;
/// - a Rabbit Air's BLE-scoped key, when this phone's keychain has one and
///   holds none under [newId] yet;
/// - the values its spec had the user enter, on the same terms.
///
/// The order is the crash-safe one: every write under [newId] lands before
/// anything under [oldId] is removed, so dying half-way leaves the old row
/// whole (and a partial new one), never a device in neither place. Groups go
/// before the saved record for [forgetDevice]'s reason.
///
/// Returns whether a secret was carried over. The keychain does not travel
/// in a backup to another phone, so after a restore there is none to carry:
/// the caller tells the user a device that needs its key must be set up
/// again.
Future<({bool secretMoved})> relinkDevice({
  required SavedDevicesNotifier savedDevices,
  required DeviceGroupsNotifier groups,
  required String oldId,
  required String newId,
  String? newName,
  DateTime? now,
  RabbitAirKeyStore? rabbitAir,
  DeviceCredentialStore? credentials,
  DirectAttRouter? directAtt,
  SpecChoicesNotifier? specChoices,
  Map<String, String> specChoiceMap = const {},
  SavedDesignsStore? savedDesigns,
  PanelResolutionCache? panelResolutions,
  HealthHistoryStore? healthHistory,
  ReadingHistoryStore? readingHistory,
}) async {
  if (oldId == newId) return (secretMoved: false);
  final old = savedDevices.byId(oldId);
  final existing = savedDevices.byId(newId);

  // Preferences first: nothing reads them until the row exists.
  final choice = specChoiceMap[oldId];
  if (choice != null && specChoiceMap[newId] == null) {
    await specChoices?.choose(newId, choice);
  }
  if (savedDesigns != null) {
    final mine = savedDesigns.load(oldId);
    if (mine.isNotEmpty) {
      final theirs = savedDesigns.load(newId);
      final seen = {for (final d in theirs) d.contentHash};
      await savedDesigns.replaceAll(newId, [
        ...theirs,
        for (final d in mine)
          if (seen.add(d.contentHash)) d,
      ]);
    }
  }
  if (panelResolutions != null) {
    final panel = panelResolutions.get(oldId);
    if (panel != null && panelResolutions.get(newId) == null) {
      await panelResolutions.set(newId, panel.width, panel.height);
    }
  }
  if (healthHistory != null) {
    final history = healthHistory.load(oldId);
    if (!history.isEmpty && healthHistory.load(newId).isEmpty) {
      await healthHistory.save(newId, history);
    }
  }
  if (readingHistory != null) {
    final mine = readingHistory.load(oldId);
    if (mine.isNotEmpty) {
      await readingHistory.save(
        newId,
        [...mine, ...readingHistory.load(newId)]
          ..sort((a, b) => b.at.compareTo(a.at)),
      );
    }
  }
  var secretMoved = false;
  if (rabbitAir != null) {
    String? key;
    try {
      key = await rabbitAir.userKey('ble-$oldId');
    } on Object {
      key = null;
    }
    if (key != null && key.isNotEmpty) {
      // A key this phone already holds for the new identifier was made
      // against the device as it is now: the carried one never replaces it.
      String? current;
      try {
        current = await rabbitAir.userKey('ble-$newId');
      } on Object {
        current = null;
      }
      if (current == null || current.isEmpty) {
        await rabbitAir.saveUserKey('ble-$newId', key);
        secretMoved = true;
      }
    }
  }
  // Read before anything is written, and never deleted unread: a locked
  // keystore must not cost a padlock its password.
  final oldScope = bleCredentialIdentity(oldId);
  final newScope = bleCredentialIdentity(newId);
  Map<String, String>? carried;
  if (credentials != null) {
    var theirs = const <String, String>{};
    try {
      theirs = await credentials.credentials(newScope);
      carried = await credentials.credentials(oldScope);
    } on Object catch (e) {
      Log.ble.warning('could not read stored credentials', error: e);
    }
    for (final MapEntry(key: name, :value) in (carried ?? const {}).entries) {
      if (theirs.containsKey(name)) continue;
      await credentials.save(newScope, name, value);
      secretMoved = true;
    }
  }

  // The row: the old record's identity under the new id. A row the new id
  // already has (the user connected afresh) keeps its own match, which was
  // made against the device as it is now.
  await savedDevices.save(
    SavedDevice(
      id: newId,
      name: (newName != null && newName.isNotEmpty)
          ? newName
          : (existing?.name ?? old?.name ?? ''),
      lastSeen: now ?? DateTime.now(),
      label: existing?.label ?? old?.label,
      category: existing?.category ?? old?.category,
      specKey: existing?.specKey ?? old?.specKey,
      advertised: existing?.advertised ?? old?.advertised,
    ),
  );
  await groups.replaceDevice(oldId, newId);

  // Only now does the old identifier lose anything.
  await savedDevices.remove(oldId);
  await specChoices?.clear(oldId);
  await savedDesigns?.clear(oldId);
  await panelResolutions?.forget(oldId);
  await healthHistory?.clear(oldId);
  await readingHistory?.clear(oldId);
  await rabbitAir?.forget('ble-$oldId');
  if (carried?.isNotEmpty ?? false) await credentials?.forget(oldScope);
  await directAtt?.forget(oldId);
  return (secretMoved: secretMoved);
}

/// [forgetDevice]'s network sibling, with the same crash-safe order. The
/// membership pruned is the namespaced form — see [networkMemberId] —
/// because that is how network devices appear in a group's member list.
Future<void> forgetNetworkDevice({
  required SavedNetworkDevicesNotifier savedDevices,
  required DeviceGroupsNotifier groups,
  required String deviceId,
  required TlsTrust trust,
  required DeviceCredentialStore credentials,
  String? deviceMac,
  required String host,
  String? recordedIdentity,
  Set<String> recordedIdentities = const {},
  RoombaCredentialStore? roomba,
  RabbitAirKeyStore? rabbitAir,
  String? blid,
  String? hostname,
  HubCredentialStore? hub,
  String? bridgeId,
  SpecChoicesNotifier? specChoices,
  SavedDesignsStore? savedDesigns,
  PanelResolutionCache? panelResolutions,
}) async {
  await groups.pruneDevice(networkMemberId(deviceId));
  await savedDevices.remove(deviceId);
  await _forgetDevicePreferences(
    deviceId,
    specChoices: specChoices,
    savedDesigns: savedDesigns,
    panelResolutions: panelResolutions,
  );
  // And the certificate pin, which is the half that has no other way out.
  //
  // A pin is deliberately never replaced silently: a changed certificate on a
  // device that already showed us one is either a reset, new firmware, or
  // somebody in the middle, and the app cannot tell which. That rule is right
  // and it made forgetting the device the ONLY recovery — so it has to
  // actually be one. Without this, a user who factory-resets an Envoy has a
  // device that refuses every connection with a generic "did not accept that",
  // no re-pair anywhere, and nothing short of wiping app data to fix it.
  //
  // The stores are REQUIRED, and every identity form is cleared. Required,
  // because an optional store made "forget" quietly forget nothing — the
  // very hole this exists to close. [recordedIdentity] leads: it is the
  // identity the record says its pins and credentials were actually WRITTEN
  // under, captured at write time exactly so this path stops re-deriving it
  // from the saved record's possibly-lagging view of the mac (a record
  // saved from an SSDP-only sighting, controlled from a mac-bearing scan,
  // left a mac-keyed pin nothing could erase). A mac-derived form clears
  // alongside it — a mac names this device and nothing else, so over-
  // forgetting there costs at most the re-pair the user asked for.
  //
  // The HOST-derived form is only for legacy records, which predate the
  // recorded identities and so cannot say what they wrote under. For any
  // other record the cached address is just the last lease: DHCP may have
  // handed it to another device since, and clearing `host:<ip>` then
  // wiped THAT device's pin and credentials — a stranger's television
  // asking to be paired again because this one was removed. A record that
  // really wrote under its host recorded that identity, so the sweep
  // below still reaches it.
  final recorded = <String>{
    if (recordedIdentity != null && recordedIdentity.isNotEmpty)
      recordedIdentity,
    // Every identity the record accumulated over its life — the key it is
    // currently under plus any it was re-keyed away from (a host-only device
    // that changed DHCP host), so material left under an old key is cleared too.
    ...recordedIdentities.where((i) => i.isNotEmpty),
  };
  final identities = <String>{
    ...recorded,
    if (deviceMac != null && deviceMac.isNotEmpty) identityFor(mac: deviceMac),
    if (recorded.isEmpty) identityFor(host: host),
  };
  for (final identity in identities) {
    await trust.forget(identity, host: host);
    // And whatever the device's spec said it needed — a printer's serial, a
    // set's client id, a television's pairing token. Same reasoning, one
    // layer up: forgetting a device has to mean forgetting it, or re-adding
    // one leaves it half-remembered under secrets the person can no longer
    // see to correct.
    await credentials.forget(identity);
  }
  // The three bespoke stores sit OUTSIDE that sweep on purpose — they key by a
  // device-issued id, not by the identity above (device_credential_store.dart
  // says so) — which is exactly how Remove came to leave a Roomba's local
  // password and a Rabbit Air's AES user key in the keychain while the
  // SnackBar said "Removed" (and a Hue bridge's whitelist username and
  // certificate pin, below). All are long-lived LAN secrets with no other
  // way out: re-saving the device silently reused them, and a purifier that
  // was factory-reset (which mints a new key) had no path to drop the stale
  // one. The stores are optional only because the caller resolves them from
  // its ref; every caller in the app is expected to pass them.
  //
  // [blid] is what the robot's announcement carried (`txt['blid']`), the
  // same value its password is filed under. The purifier's key is cleared
  // under every scope it could have been filed — the mDNS hostname (the
  // Thing ID, which the provisioner writes bare and mDNS may carry with a
  // `.local` suffix), the bare host the LAN screen falls back to when
  // discovery carried no hostname, and the RabbitAir-<MAC>.local a
  // cloud-less unit announces. Same idempotence argument as the identity
  // forms above: over-forgetting costs the re-pair the user asked for.
  if (blid != null && blid.isNotEmpty) {
    await roomba?.forget(blid);
    // And the robot's certificate pin, filed under its BLID (the same key
    // the password lives under) rather than under the identity sweep above.
    // A refused pin names Remove as its only recovery, so Remove has to
    // clear it — a factory-reset robot presents a new certificate, and
    // without this its re-adoption would fail closed forever.
    await trust.forget(roombaTlsIdentity(blid), host: host);
  }
  if (rabbitAir != null) {
    final fallbackHostname = rabbitAirFallbackHostname(deviceMac);
    final scopes = <String>{
      if (hostname != null && hostname.isNotEmpty) hostname,
      if (hostname != null && hostname.endsWith('.local'))
        hostname.substring(0, hostname.length - '.local'.length),
      host,
      ?fallbackHostname,
    };
    for (final scope in scopes) {
      await rabbitAir.forget(scope);
    }
  }
  // A Hue bridge's pairing lives in HubCredentialStore under its bridgeid
  // (`txt['bridgeid']`): the whitelist username, the Entertainment client
  // key, the cert pin and the scheme. Left behind, re-adding the bridge
  // silently reused the stale credential, and a pin from before a factory
  // reset kept refusing the bridge — with the hub screen's own menu the
  // only way out while Remove had said "Removed".
  final hueBridgeId = advertisedHueBridgeId(bridgeId);
  if (hueBridgeId != null) await hub?.forget(hueBridgeId);
}

/// How a network device's id is spelled inside [DeviceGroup.deviceIds].
///
/// BLE ids stay bare — every membership stored before Wi-Fi devices could
/// join reads exactly as it always did — and network members carry this
/// prefix, which no BLE id can collide with (a MAC or CoreBluetooth UUID
/// never contains `net:`).
const String kNetworkMemberPrefix = 'net:';

String networkMemberId(String savedNetworkDeviceId) =>
    '$kNetworkMemberPrefix$savedNetworkDeviceId';

bool isNetworkMemberId(String memberId) =>
    memberId.startsWith(kNetworkMemberPrefix);

/// The store id inside a namespaced network member id.
String networkDeviceIdOf(String memberId) =>
    memberId.substring(kNetworkMemberPrefix.length);

/// One automatic by-kind group ("Lights", "TVs"), derived from the saved
/// devices of both transports. The two lists stay separate because their
/// records are different classes with different id namespaces; a consumer
/// wanting "how many" adds the lengths, and one wanting member ids maps
/// each through its own spelling.
@immutable
class AutoGroup {
  final DeviceCategory category;
  final List<SavedDevice> devices;
  final List<SavedNetworkDevice> networkDevices;

  const AutoGroup({
    required this.category,
    required this.devices,
    this.networkDevices = const [],
  });

  int get memberCount => devices.length + networkDevices.length;

  /// Every member in this bucket, in group-member-id spelling: bare BLE
  /// ids, namespaced network ids — exactly what [GroupMembersRequest]
  /// takes.
  List<String> get memberIds => [
    for (final device in devices) device.id,
    for (final device in networkDevices) networkMemberId(device.id),
  ];
}

/// The saved devices bucketed by kind, plus the ones no kind is known for
/// yet — surfaced separately so they read as "connect once to identify"
/// rather than silently missing from every group.
@immutable
class AutoGroups {
  final List<AutoGroup> groups;
  final List<SavedDevice> unidentified;

  const AutoGroups({required this.groups, required this.unidentified});
}

/// Bucket the saved devices by category.
///
/// A device's category is normally the one recorded when a spec match
/// resolved during a connection. Records saved before that existed (or whose
/// match never resolved) get a display-only guess through the same
/// scan-matching the Nearby list uses — name and MAC prefix are usually
/// enough — which is never written back to storage; connecting to the device
/// once records the real answer.
final autoGroupsProvider = FutureProvider<AutoGroups>((ref) async {
  final saved = ref.watch(savedDevicesProvider);
  // Watched here with everything else, before the first await — watching
  // after an await is unsound, as the comment below explains.
  final savedNetwork = ref.watch(savedNetworkDevicesProvider);

  // Two passes on purpose. The first is synchronous and does every ref.watch
  // up front: watching after an await is unsound (this build may already be
  // stale by then), and holding all the futures before awaiting lets the
  // guesses resolve concurrently instead of serializing one FFI match per
  // unclassified device.
  final categories = List<DeviceCategory?>.filled(saved.length, null);
  final guessIndexes = <int>[];
  final guessFutures = <Future<ScanGuess?>>[];
  for (var i = 0; i < saved.length; i++) {
    final device = saved[i];
    categories[i] = DeviceCategory.parse(device.category);
    if (categories[i] == null) {
      guessIndexes.add(i);
      guessFutures.add(
        ref.watch(
          scanGuessProvider(
            ScanIdentity(
              name: device.name,
              serviceUuids: const [],
              companyIds: const [],
              // [SavedDevice.id] is only a MAC on some platforms; Apple substitutes
              // an opaque UUID, which must not be offered as an address.
              macAddress: macAddressOrNull(device.id),
            ),
          ).future,
        ),
      );
    }
  }
  final guesses = await Future.wait(guessFutures);
  for (var g = 0; g < guesses.length; g++) {
    categories[guessIndexes[g]] = guesses[g]?.category;
  }

  final byCategory = <DeviceCategory, List<SavedDevice>>{};
  final unidentified = <SavedDevice>[];
  for (var i = 0; i < saved.length; i++) {
    final category = categories[i];
    if (category == null) {
      unidentified.add(saved[i]);
    } else if (!kNonGroupableCategories.contains(category)) {
      byCategory.putIfAbsent(category, () => []).add(saved[i]);
    }
  }

  // Saved network devices join the same buckets — this is where "TVs"
  // comes from. Their category was recorded from the spec match at save
  // time; a record without one (a spec that states no category) simply
  // stays out of the by-kind lists, still reachable from Saved and from
  // custom groups — there is no scan-guess path to invent one from.
  final networkByCategory = <DeviceCategory, List<SavedNetworkDevice>>{};
  for (final device in savedNetwork) {
    final category = DeviceCategory.parse(device.category);
    if (category == null || kNonGroupableCategories.contains(category)) {
      continue;
    }
    networkByCategory.putIfAbsent(category, () => []).add(device);
  }

  final groups = [
    for (final category in {...byCategory.keys, ...networkByCategory.keys})
      AutoGroup(
        category: category,
        devices: byCategory[category] ?? const [],
        networkDevices: networkByCategory[category] ?? const [],
      ),
  ]..sort((a, b) => a.category.label.compareTo(b.category.label));
  return AutoGroups(groups: groups, unidentified: unidentified);
});

/// Family key for [groupMembersProvider]: value equality over the member ids,
/// for the same reason [SpecMatchRequest] is a class — a fresh list instance
/// per rebuild must not defeat the family cache.
@immutable
class GroupMembersRequest {
  final List<String> deviceIds;

  const GroupMembersRequest(this.deviceIds);

  @override
  bool operator ==(Object other) =>
      other is GroupMembersRequest && listEquals(other.deviceIds, deviceIds);

  @override
  int get hashCode => Object.hashAll(deviceIds);
}

/// A group's resolved members, both transports, in membership order within
/// each transport. Kept as two lists rather than one union type because the
/// two runners take different inputs and run under different disciplines —
/// see [NetworkGroupRunner]'s class doc.
@immutable
class GroupMembers {
  final List<GroupMember> ble;
  final List<NetworkGroupMember> network;

  const GroupMembers({required this.ble, required this.network});

  int get length => ble.length + network.length;
  bool get isEmpty => ble.isEmpty && network.isEmpty;
}

/// Resolve saved devices into runnable members: each member carries its
/// spec when one can be found without a connection. For BLE ids the order
/// is the user's explicit per-device spec choice, then the match recorded
/// at last connect; a member with neither still runs (the runner matches
/// after discovery, and battery reads work spec-less). Network ids resolve
/// their controls through the same family the Wi-Fi tiles watch. Ids no
/// longer in either saved list are dropped — a forgotten device leaves its
/// groups.
final groupMembersProvider = FutureProvider.autoDispose
    .family<GroupMembers, GroupMembersRequest>((ref, request) async {
      final saved = ref.watch(savedDevicesProvider);
      final savedNetwork = ref.watch(savedNetworkDevicesProvider);
      final choices = ref.watch(specChoicesProvider);

      // Everything watched before the first await, futures gathered up front —
      // the same two-pass discipline as autoGroupsProvider, and for the same
      // soundness reason.
      final catalogueFuture = ref.watch(specCatalogueProvider.future);
      final savedNetworkById = {
        for (final device in savedNetwork) device.id: device,
      };
      final networkIds = <String>[];
      final controlsFutures = <Future<NetworkControls?>?>[];
      final pairings = <String, Future<HubCredentials?>>{};
      for (final id in request.deviceIds) {
        if (!isNetworkMemberId(id)) continue;
        final device = savedNetworkById[networkDeviceIdOf(id)];
        if (device == null || !isGroupable(device.category)) continue;
        networkIds.add(id);
        if (advertisedHueBridgeId(device.txt['bridgeid']) case final bridge?) {
          // A keychain that will not answer is no pairing, and no reason to
          // lose the rest of the group.
          pairings[id] = ref
              .watch(hubCredentialsProvider(bridge).future)
              .then<HubCredentials?>((found) => found, onError: (_) => null);
        }
        final parts = parseSpecKey(device.specKey);
        controlsFutures.add(
          parts != null
              ? ref.watch(
                  networkControlsProvider(
                    NetworkControlRequest(
                      deviceName: parts.deviceName,
                      manufacturer: parts.manufacturer,
                      ssdpTargets: device.ssdpTargets,
                      knownVariants: device.variants,
                    ),
                  ).future,
                )
              : null,
        );
      }

      final catalogue = await catalogueFuture;
      final savedById = {for (final device in saved) device.id: device};
      // Built through specEntriesByKey so the pack-shadows-bundled rule for
      // duplicate keys stays defined in exactly one place.
      final entriesByKey = specEntriesByKey(catalogue.specs);

      final ble = <GroupMember>[];
      for (final id in request.deviceIds) {
        if (isNetworkMemberId(id)) continue;
        final device = savedById[id];
        if (device == null) continue;
        // Enforced at run time, not just in the pickers: a member that recorded
        // a non-groupable category AFTER joining a group (an unidentified device
        // that turned out to be an OBD dongle) must not keep taking part through
        // its stale membership.
        if (!isGroupable(device.category)) continue;
        final resolved =
            entriesByKey[choices[id]] ?? entriesByKey[device.specKey];
        // The full DTO is fetched for the members that resolved a spec — a
        // handful per group — rather than held for the whole catalogue.
        ble.add(
          GroupMember(
            id: id,
            name: device.name,
            title: device.title,
            category: device.category,
            spec: resolved == null
                ? null
                : await catalogue.specAt(resolved.index),
            specYaml: resolved?.yaml,
          ),
        );
      }

      final network = <NetworkGroupMember>[];
      for (var i = 0; i < networkIds.length; i++) {
        final id = networkIds[i];
        final device = savedNetworkById[networkDeviceIdOf(id)]!;
        // A controls resolution that failed resolves to null (the family's own
        // contract), leaving a member whose row and runner both report the
        // honest "no spec matched" rather than dropping the device.
        final controls = await controlsFutures[i];
        final paired = await pairings[id];
        network.add(
          NetworkGroupMember(
            memberId: id,
            name: device.name,
            title: device.title,
            category: device.category,
            record: device,
            specYaml: controls?.specYaml,
            capabilities: controls?.capabilities,
            entities: controls?.entities ?? const [],
            stateProbes: controls?.stateProbes ?? const [],
            hub: controls?.isHub ?? false
                ? (
                    bridgeId: advertisedHueBridgeId(device.txt['bridgeid']),
                    supplied: paired == null
                        ? const {}
                        : HueBridgeVocabulary.suppliedBy(paired),
                  )
                : null,
          ),
        );
      }
      return GroupMembers(ble: ble, network: network);
    });

/// The Wi-Fi group executor, wired to the same sender factory and transport
/// clients the device screen uses — so a group send and a screen tap are
/// the same exchange.
final networkGroupRunnerProvider = Provider<NetworkGroupRunner>((ref) {
  return NetworkGroupRunner(
    codec: ref.watch(specCodecProvider),
    soap: ref.watch(soapControlClientProvider),
    senderFor: ref.watch(networkCommandSenderFactoryProvider),
    // Keyed the way the device screen and the certificate pin key it, so one
    // physical device is one set of secrets wherever it is driven from.
    credentialsFor: (device) =>
        () => ref
            .read(deviceCredentialStoreProvider)
            .credentials(device.credentialIdentity),
    hubClient: ref.watch(hubHttpClientProvider),
    hubCredentials: ref.watch(hubCredentialStoreProvider),
    recordVariants: (record, variants) => ref
        .read(savedNetworkDevicesProvider.notifier)
        .recordVariants(record.id, variants),
    wake: ref.watch(wakeOnLanClientProvider),
  );
});

/// The group-operation executor, wired to the live BLE service and codec.
/// The resolver closure gives the runner the same post-discovery matching a
/// device screen would do, for members whose spec is not stored — built
/// through the same factory as every other post-discovery call site, so the
/// family cache is shared with the panel rather than raced.
final groupRunnerProvider = Provider<GroupRunner>((ref) {
  return GroupRunner(
    ble: ref.watch(bleServiceProvider),
    codec: ref.watch(specCodecProvider),
    resolveSpec: (member, services) async {
      final outcome = await ref.read(
        matchedDeviceSpecProvider(
          SpecMatchRequest.forServices(
            deviceId: member.id,
            deviceName: member.name,
            services: services,
          ),
        ).future,
      );
      final chosen = outcome.chosen;
      return chosen == null ? null : (spec: chosen.spec, yaml: chosen.yaml);
    },
    rememberedSize: (deviceId) =>
        ref.read(panelResolutionCacheProvider).get(deviceId),
    temperatureUnit: () => ref.read(temperatureUnitProvider),
    // Only for a device that could have them: a keychain that will not answer
    // must not hold up every other lamp.
    knownVariants: (deviceId, spec) async => mayNeedBleSession(spec)
        ? bleSessionVariants(ref.read(deviceCredentialStoreProvider), deviceId)
        : null,
  );
});
