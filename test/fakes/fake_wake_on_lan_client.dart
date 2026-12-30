// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:liberated_bread_mobile/services/wake_on_lan_service.dart';

/// Records the wake signals asked for and sends none.
class FakeWakeOnLanClient extends WakeOnLanClient {
  final sent = <(String mac, String lastHost)>[];

  @override
  Future<void> wake(String mac, {required String lastHost}) async =>
      sent.add((mac, lastHost));
}
