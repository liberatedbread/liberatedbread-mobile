// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:liberated_bread_mobile/models/ad_banner.dart';
import 'package:liberated_bread_mobile/providers/ad_banner_provider.dart';
import 'package:liberated_bread_mobile/providers/ha_provider.dart';
import 'package:liberated_bread_mobile/providers/saved_device_provider.dart';
import 'package:liberated_bread_mobile/services/ad_banner_service.dart';
import 'package:liberated_bread_mobile/widgets/ad_banner_bar.dart';
import 'package:shared_preferences/shared_preferences.dart';

late SharedPreferences _prefs;

/// The bar mounted the way the scan screen mounts it. The service override
/// fails fast, pinning the bundled fallback so widget assertions are stable.
Widget _wrap({required List<Uri> opened}) => ProviderScope(
  overrides: [
    sharedPreferencesProvider.overrideWithValue(_prefs),
    adBannerServiceProvider.overrideWithValue(
      AdBannerService(client: MockClient((_) async => http.Response('', 500))),
    ),
    urlOpenerProvider.overrideWithValue((url) async {
      opened.add(url);
      return true;
    }),
  ],
  child: const MaterialApp(home: Scaffold(bottomNavigationBar: AdBannerBar())),
);

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    _prefs = await SharedPreferences.getInstance();
  });

  testWidgets('renders the banner with an AD tag on the first frame', (
    tester,
  ) async {
    await tester.pumpWidget(_wrap(opened: []));

    // No pumps beyond the first frame: the fallback must already be there.
    expect(find.text('AD'), findsOneWidget);
    expect(find.text(AdBanner.fallback.message), findsOneWidget);
    expect(find.text(AdBanner.fallback.cta), findsOneWidget);
    await tester.pumpAndSettle();
  });

  testWidgets('a tap opens the shop URL externally', (tester) async {
    final opened = <Uri>[];
    await tester.pumpWidget(_wrap(opened: opened));

    await tester.tap(find.text(AdBanner.fallback.message));
    await tester.pumpAndSettle();

    expect(opened, [AdBanner.fallback.url]);
  });

  testWidgets('the close button dismisses without opening anything', (
    tester,
  ) async {
    final opened = <Uri>[];
    await tester.pumpWidget(_wrap(opened: opened));

    await tester.tap(find.byTooltip('Dismiss ad'));
    await tester.pumpAndSettle();

    expect(find.text('AD'), findsNothing);
    expect(find.text(AdBanner.fallback.message), findsNothing);
    expect(opened, isEmpty);
    expect(
      _prefs.getString(AdBannerNotifier.dismissedKey),
      jsonEncode([AdBanner.fallback.id]),
    );
  });

  testWidgets('a maximum-length CTA ellipsizes on a narrow screen', (
    tester,
  ) async {
    // 320dp is the narrowest mainstream phone width; an unbounded CTA next to
    // the fixed icons would overflow the row here and fail the test through
    // the framework's overflow exception.
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({
      AdBannerNotifier.cacheKey: jsonEncode({
        'version': 1,
        'banner': {
          'id': 'long-cta',
          'message': 'Buy dead devices cheap.',
          'cta': 'C' * 40,
          'url': 'https://liberatedbread.com/shop/',
        },
      }),
    });
    _prefs = await SharedPreferences.getInstance();

    await tester.pumpWidget(_wrap(opened: []));

    expect(find.textContaining('CCCC'), findsOneWidget);
    await tester.pumpAndSettle();
  });

  testWidgets('renders nothing when the promotion was already dismissed', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      AdBannerNotifier.dismissedKey: jsonEncode([AdBanner.fallback.id]),
    });
    _prefs = await SharedPreferences.getInstance();

    await tester.pumpWidget(_wrap(opened: []));

    expect(find.text('AD'), findsNothing);
    await tester.pumpAndSettle();
  });

  testWidgets('the bar does not grow all the way with the system text size', (
    tester,
  ) async {
    // At accessibility XXXL it took a seventh of the screen to show
    // "Cloud-de…". It is a promotion over the real content, so it is capped.
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.textScaleFactorTestValue = 3.1;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    await tester.pumpWidget(_wrap(opened: []));
    await tester.pumpAndSettle();

    final message = find.text(AdBanner.fallback.message);
    expect(
      MediaQuery.textScalerOf(tester.element(message)).scale(10),
      closeTo(10 * adBannerMaxTextScale, 0.01),
    );
    expect(
      MediaQuery.textScalerOf(
        tester.element(find.text(AdBanner.fallback.cta)),
      ).scale(10),
      closeTo(10 * adBannerMaxTextScale, 0.01),
    );
    // The whole label still reaches a screen reader.
    expect(
      find.bySemanticsLabel(
        '${AdBanner.fallback.message} — ${AdBanner.fallback.cta}',
      ),
      findsOneWidget,
    );
  });
}
