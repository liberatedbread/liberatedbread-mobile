// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:convert';

import 'hub_credential_store.dart';
import 'hub_http_client.dart';
import 'spec_codec.dart';

/// Everything the app knows about the Hue bridge's own dialect, in one place
/// with one reason to change: for the hub screen and for a group run.
///
/// BELONGS IN RUST. Both of these are protocol statements the spec already
/// carries or could: which field of `/api/config` is the bridge's identity
/// and what shape it has, and which pairing field fills a `credential:<name>`
/// parameter. They were written out in the middle of the widget — a
/// `jsonDecode` in a `State` method and a `switch` on credential names beside
/// a `setState` — which is how "the bridge id is 16 hex characters" ended up
/// being a fact about a Flutter screen. The real fix is
/// `render_network_http_command`'s side resolving `source: credential:<name>`
/// against the pairing record, and the bridge-identity probe answering with
/// the id rather than the document; then this class goes away. Until then it is not a
/// utility anybody should reach for, it is a debt with an address.
class HueBridgeVocabulary {
  const HueBridgeVocabulary._();

  /// The bridge's own id out of an `/api/config` reply, or null when the
  /// document is not one (an unrelated device answering 200, a captive
  /// portal, malformed JSON).
  ///
  /// `bridgeid` is the field, and the 16-character length is the check that
  /// a `bridgeid` of some other shape is not this protocol. Upper-cased
  /// because the certificate CN it is cross-checked against is, and because
  /// it keys the credential store and the pin.
  static String? bridgeIdFrom(String body) {
    try {
      final parsed = jsonDecode(body);
      if (parsed is Map<String, dynamic>) {
        final id = parsed['bridgeid'];
        if (id is String && id.length == 16) return id.toUpperCase();
      }
    } on FormatException {
      // Fall through: not a config document.
    }
    return null;
  }

  /// The pairing field a `credential:<name>` parameter names, or null when
  /// nothing here can fill it — which fails the send visibly, the spec's own
  /// rule for a `source:` nothing can supply.
  static String? credentialValue(String name, HubCredentials credentials) =>
      switch (name) {
        'username' => credentials.username,
        'clientkey' => credentials.clientKey,
        _ => null,
      };

  /// The values [actions] name as credentials, out of a pairing.
  static Map<String, String> credentialValues(
    List<NetworkActionDto> actions,
    HubCredentials credentials,
  ) {
    final values = <String, String>{};
    for (final action in actions) {
      for (final credential in action.credentials) {
        final value = credentialValue(credential.name, credentials);
        if (value != null) values[credential.param] = value;
      }
    }
    return values;
  }

  /// The names a pairing can fill, for what asks before it has the values.
  static Set<String> suppliedBy(HubCredentials credentials) => {
    for (final name in const ['username', 'clientkey'])
      if (credentialValue(name, credentials) != null) name,
  };

  /// Which bridge is at [host], by its own word and its certificate's.
  ///
  /// Throws when what answers is no bridge, or its certificate is another's.
  static Future<String> confirmedBridgeId(
    HubHttpClient client,
    String host,
  ) async {
    final probe = await client.fetchConfig(host);
    final claimed = bridgeIdFrom(probe.body);
    if (claimed == null) {
      throw HubTransportException(
        'the device did not identify itself as a bridge',
      );
    }
    final seenCn = probe.observedCn;
    if (seenCn != null && seenCn.toUpperCase() != claimed) {
      throw HubTlsException(
        'the bridge claims id $claimed but its certificate says $seenCn',
      );
    }
    return claimed;
  }
}
