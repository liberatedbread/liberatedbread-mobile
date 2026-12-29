// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/error_text.dart';
import '../core/log.dart';
import '../models/network_device.dart';
import '../providers/eufy_provider.dart';
import '../services/eufy_cloud_service.dart';
import '../services/uv/e1_printer.dart';
import 'eufy_account_screen.dart';
import 'uv_printer_screen.dart';

/// The P2P id a eufyMake printer answered the scan with, or null for any
/// other device.
///
/// The id is all such a reply carries: no name, and no key. Only the E1 spec's
/// LAN search reads a field of this name, so having one is what makes a row a
/// eufyMake printer.
String? eufyP2pDidOf(NetworkDevice device) {
  final did = device.txt['p2p_did']?.trim();
  return did == null || did.isEmpty ? null : did;
}

/// The printer of [account] that answers to [did].
///
/// One the cloud sent no P2P id for cannot be told apart by it, so when the
/// account has exactly one printer like that and no other claims the id, it
/// is taken to be the one.
EufyDevice? eufyDeviceFor(EufyAccount? account, String did) {
  if (account == null) return null;
  for (final device in account.devices) {
    if (device.p2pDid == did) return device;
  }
  final unnamed = account.devices
      .where((d) => d.p2pDid == null && d.isUvPrinter)
      .toList();
  return unnamed.length == 1 ? unnamed.single : null;
}

/// Open the printer a scan found at [device], signing in to eufyMake first
/// when no stored sign-in has its keys.
///
/// A found E1 cannot be driven with what its reply holds: its keys come from
/// the account. So the tap goes to the printer when they are here, and to the
/// sign-in when they are not, and on to the printer from there.
Future<void> openEufyPrinter({
  required BuildContext context,
  required WidgetRef ref,
  required NetworkDevice device,
}) async {
  final did = eufyP2pDidOf(device);
  if (did == null) return;

  var found = await _stored(context, ref, did);
  if (found == null || !context.mounted) return;
  if (found.device == null) {
    await Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => const EufyAccountScreen()));
    if (!context.mounted) return;
    found = await _stored(context, ref, did);
    if (found == null || !context.mounted) return;
    // Backed out of the sign-in: nothing to say.
    if (found.account == null) return;
  }

  final owned = found.device;
  if (owned == null) {
    _say(
      context,
      'The eufyMake account signed in to has no printer with the id $did. '
      'Sign in with the account this printer was set up on.',
    );
    return;
  }
  E1Printer? printer;
  for (final candidate in ref.read(e1PrintersProvider)) {
    if (candidate.id == owned.stationSn) printer = candidate;
  }
  if (printer == null) {
    _say(
      context,
      '${owned.name ?? 'This printer'} is one of eufyMake\'s plastic '
      'printers. This app drives the E1 only, for now.',
    );
    return;
  }
  final opened = printer;
  await Navigator.of(context).push(
    MaterialPageRoute<void>(builder: (_) => UvPrinterScreen(printer: opened)),
  );
}

/// The stored sign-in and its printer for [did], or null when the store could
/// not be read, which has been said.
///
/// A store that cannot be read is not a missing sign-in: sending its owner to
/// sign in again would be asking for a password over a fault of the keychain.
Future<({EufyAccount? account, EufyDevice? device})?> _stored(
  BuildContext context,
  WidgetRef ref,
  String did,
) async {
  try {
    final account = await ref.read(eufyAccountProvider.future);
    return (account: account, device: eufyDeviceFor(account, did));
  } catch (e, st) {
    Log.ui.warning(
      'could not read the eufyMake sign-in',
      error: e,
      stackTrace: st,
    );
    if (context.mounted) {
      _say(
        context,
        friendlyErrorText(
          e,
          context: 'keychain',
          fallback:
              'Could not read the saved eufyMake sign-in from the device '
              'keychain.',
        ),
      );
    }
    return null;
  }
}

void _say(BuildContext context, String message) => ScaffoldMessenger.maybeOf(
  context,
)?.showSnackBar(SnackBar(content: Text(message)));
