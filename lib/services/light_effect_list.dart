// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:convert';

import '../core/log.dart';
import 'network_command_sender.dart';
import 'spec_codec.dart';

/// Where the one catalogue device with an effect list keeps it (WLED). An
/// action declares what it writes and not where its choices are listed.
const _effectListPath = '/json/eff';

/// The device's effects in its own order, which is how they are numbered.
/// Numbered by the build it runs, so never assumed. Null when it will not
/// say, or its spec has no such list.
Future<List<String>?> fetchEffectNames({
  required SpecCodec codec,
  required String specYaml,
  required NetworkCommandSender sender,
}) async {
  try {
    final request = await codec.renderNetworkHttpStateRequest(
      specYaml: specYaml,
      stateCommand: _effectListPath,
      values: await sender.currentCredentials(),
    );
    final names = jsonDecode(await sender.sendHttpRequest(request));
    return names is List ? [for (final n in names) '$n'] : null;
  } catch (e) {
    Log.net.debug('could not list effects: $e');
    return null;
  }
}

/// [names] as a menu's choices. A place a build keeps for an effect it does
/// not have is left out, and the rest keep their numbers.
List<({double value, String label})> effectChoices(List<String> names) => [
  for (final (i, name) in names.indexed)
    if (!const {'', '-', 'RSVD'}.contains(name.trim()))
      (value: i.toDouble(), label: name.trim()),
];
