// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/ha_roomba_client.dart';
import '../services/irobot_cloud_service.dart';
import '../services/rest980_client.dart';
import '../services/roomba_control_service.dart';
import '../services/roomba_credential_store.dart';
import '../services/spec_codec.dart' show SpecModelDto;
import 'device_spec_match_provider.dart' show specCatalogueProvider;
import 'ha_provider.dart';
import 'network_control_provider.dart';
import 'spec_codec_provider.dart';

/// Adopted robots' BLIDs and passwords, on the same secure settings store the
/// hub credentials and the HA token use — so in production they land in the
/// platform keychain/keystore, and a test overriding [settingsStoreProvider]
/// gets an isolated in-memory store for free.
final roombaCredentialStoreProvider = Provider<RoombaCredentialStore>(
  (ref) => RoombaCredentialStore(ref.watch(settingsStoreProvider)),
);

/// The model of the robot with this number, when it is one that this app
/// can't control directly. Null for the others, for a number that nobody has
/// listed, and for a robot that gave none.
///
/// A table of what people have reported, so it is a reason to warn and never
/// one to refuse: a robot that does answer is the better evidence.
final unreachableRoombaProvider = FutureProvider.autoDispose
    .family<SpecModelDto?, String?>((ref, number) async {
      if (number == null) return null;
      final catalogue = await ref.watch(specCatalogueProvider.future);
      // The last one: a pack's corrected copy loads after the bundled spec.
      final spec = catalogue.specs
          .where((s) => s.protocolHandler == roombaProtocolHandler)
          .lastOrNull;
      if (spec == null) return null;
      final model = await catalogue.findModel(spec.index, number);
      return model == null || model.specApplies ? null : model;
    });

/// The Home Assistant transport, or null when HA is not set up in the app.
///
/// Null rather than throwing, because "no Home Assistant here" is an ordinary
/// state the UI has to render — the transport chooser still offers HA, with a
/// pointer to setting it up, rather than hiding a path the user may well want.
///
/// Reads the config synchronously off [haConfigProvider]'s current value: this
/// is consulted while building a controller, and a robot whose config has not
/// finished loading falls back to the direct path rather than stalling the
/// screen.
final haRoombaClientProvider = Provider<HaRoombaClient?>((ref) {
  final config = ref.watch(haConfigProvider).valueOrNull;
  if (config == null || config.token.isEmpty || config.baseUrl.isEmpty) {
    return null;
  }
  return HaRoombaClient(api: ref.watch(haApiClientProvider), config: config);
});

/// The HOME-button password handshake. A provider so the adoption wizard's
/// widget tests drive it from a scripted socket rather than a real robot.
///
/// Given the shared [tlsTrustProvider] so the robot's certificate is pinned
/// on first sight, as its spec asks — the freshly minted password crosses
/// this connection, and the same trust store is what the MQTT session below
/// and the forget path consult, so one pin serves all three.
final roombaPasswordServiceProvider = Provider<RoombaPasswordService>(
  (ref) => RoombaPasswordService(
    codec: ref.watch(specCodecProvider),
    trust: ref.watch(tlsTrustProvider),
  ),
);

/// The account route to the same credentials.
///
/// `autoDispose`, and that is the whole point rather than tidiness: it holds
/// an `http.Client` carrying a Gigya sign-in, and the one thing this service
/// must never do is outlive the sign-in it was created for. As a plain
/// `Provider` the doc said "constructed per use and disposed with the ref"
/// while the instance was in fact minted once into the root scope and kept,
/// with its `close` reached only when the whole app went away. Nothing about
/// steady-state control touches it, so the adoption wizard — which watches it
/// for as long as it is on screen — is the only thing keeping it alive, and
/// closing the wizard closes the client.
final iRobotCloudServiceProvider = Provider.autoDispose<IRobotCloudService>((
  ref,
) {
  final service = IRobotCloudService();
  ref.onDispose(service.close);
  return service;
});

/// A live MQTT session with one robot, keyed by BLID.
///
/// `autoDispose` is not a tidiness preference here, it is the protocol: the
/// robot serves ONE local client at a time and a new connection evicts the
/// old, so a session that outlives the screen watching it keeps the owner
/// locked out of their own iRobot app. When the last watcher goes away the
/// client disconnects and the slot is free again.
final roombaClientProvider = Provider.autoDispose
    .family<RoombaMqttClient, String>((ref, blid) {
      final client = RoombaMqttClient(
        codec: ref.watch(specCodecProvider),
        trust: ref.watch(tlsTrustProvider),
      );
      ref.onDispose(client.dispose);
      return client;
    });

/// The rest980 transport, for robots configured to route through a server.
///
/// A provider like every other transport client here, so tests substitute one
/// that answers from canned JSON instead of a Raspberry Pi. It takes the codec
/// because the state document it fetches is flattened by the same Rust
/// function the direct path uses — which is what lets one control screen drive
/// either transport.
final rest980ClientProvider = Provider<Rest980Client>((ref) {
  final client = Rest980Client(codec: ref.watch(specCodecProvider));
  ref.onDispose(client.close);
  return client;
});
