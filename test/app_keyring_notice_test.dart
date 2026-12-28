// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/app.dart';
import 'package:liberated_bread_mobile/providers/settings_store_provider.dart';
import 'package:liberated_bread_mobile/services/keyring_fallback_settings_store.dart';
import 'package:liberated_bread_mobile/services/keyring_probe.dart';
import 'package:liberated_bread_mobile/services/settings_store.dart';

import 'fakes/in_memory_settings_store.dart';

Widget _wrap(SettingsStore store) => ProviderScope(
  overrides: [settingsStoreProvider.overrideWithValue(store)],
  child: MaterialApp(
    builder: (context, child) => SessionOnlySecretsNotice(child: child!),
    home: const Scaffold(body: Text('home')),
  ),
);

void main() {
  testWidgets('a locked keyring is announced once, in one line', (
    tester,
  ) async {
    final store = KeyringFallbackSettingsStore(
      probe: () async => KeyringState.locked,
      openSecure: InMemorySettingsStore.new,
    );
    await tester.pumpWidget(_wrap(store));
    expect(find.text(SessionOnlySecretsNotice.message), findsNothing);

    await store.read('ha_token');
    await tester.pump();
    expect(find.text(SessionOnlySecretsNotice.message), findsOneWidget);

    // Every later call is answered from memory without another notice.
    await store.write('ha_token', 't');
    await store.read('ha_token');
    await tester.pump();
    expect(find.text(SessionOnlySecretsNotice.message), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 9));
    await tester.pumpAndSettle();
    expect(find.text(SessionOnlySecretsNotice.message), findsNothing);
  });

  test('the notice covers every reason, and promises nothing', () {
    // Shown for a locked keyring, a missing one, a failing one and a slow
    // one, so "locked" alone was wrong for most of them. And a keyring write
    // already in flight when the session switched to memory can still land,
    // so it must not say logins only last until the app closes.
    expect(SessionOnlySecretsNotice.message, contains('locked or unavailable'));
    expect(SessionOnlySecretsNotice.message, isNot(contains('last until')));
  });

  testWidgets('an open keyring says nothing', (tester) async {
    final store = KeyringFallbackSettingsStore(
      probe: () async => KeyringState.unlocked,
      openSecure: InMemorySettingsStore.new,
    );
    await tester.pumpWidget(_wrap(store));
    await store.write('ha_token', 't');
    await tester.pumpAndSettle();
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('other stores are left alone', (tester) async {
    await tester.pumpWidget(_wrap(InMemorySettingsStore()));
    await tester.pumpAndSettle();
    expect(find.byType(SnackBar), findsNothing);
  });
}
