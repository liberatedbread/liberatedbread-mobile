// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:liberated_bread_mobile/core/log.dart';
import 'package:liberated_bread_mobile/models/ad_banner.dart';
import 'package:liberated_bread_mobile/providers/ad_banner_provider.dart';
import 'package:liberated_bread_mobile/providers/ha_provider.dart';
import 'package:liberated_bread_mobile/providers/saved_device_provider.dart';
import 'package:liberated_bread_mobile/services/ad_banner_service.dart';
import 'package:liberated_bread_mobile/services/saved_device_store.dart';
import 'package:liberated_bread_mobile/widgets/ad_banner_bar.dart';
import 'package:shared_preferences/shared_preferences.dart';

late SharedPreferences _prefs;

/// The bar mounted the way the scan screen mounts it. The service override
/// fails fast, pinning the bundled fallback so widget assertions are stable.
Widget _wrap({required List<Uri> opened, Widget bar = const AdBannerBar()}) =>
    ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(_prefs),
        adBannerServiceProvider.overrideWithValue(
          AdBannerService(
            client: MockClient((_) async => http.Response('', 500)),
          ),
        ),
        urlOpenerProvider.overrideWithValue((url) async {
          opened.add(url);
          return true;
        }),
      ],
      child: MaterialApp(home: Scaffold(bottomNavigationBar: bar)),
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

  group('rotation', () {
    Map<String, Object> ad(String id, {String? category}) => {
      'id': id,
      'message': 'Message $id',
      'cta': 'Go',
      'url': 'https://liberatedbread.com/shop/$id/',
      if (category != null)
        'match': {
          'categories': [category],
        },
    };

    const printerBar = DeviceAdBannerBar(category: 'printer');
    late List<LogRecord> logged;

    setUp(() async {
      SharedPreferences.setMockInitialValues({
        AdBannerNotifier.cacheKey: jsonEncode({
          'version': 1,
          'banner': ad('global'),
          'targets': [
            ad('a', category: 'printer'),
            ad('b', category: 'printer'),
          ],
        }),
      });
      _prefs = await SharedPreferences.getInstance();
      logged = [];
      Log.minLevel = LogLevel.debug;
      Log.sink = logged.add;
    });
    tearDown(Log.reset);

    Matcher shows(String id) => isA<WidgetTester>().having(
      (t) => [
        for (final other in ['global', 'a', 'b'])
          if (t.any(find.text('Message $other'))) other,
      ],
      'ads on screen',
      [id],
    );

    testWidgets('each ad gets a minute, best first, and round again', (
      tester,
    ) async {
      final opened = <Uri>[];
      await tester.pumpWidget(_wrap(opened: opened, bar: printerBar));
      expect(tester, shows('a'));

      await tester.pump(adRotationInterval - const Duration(seconds: 1));
      expect(tester, shows('a'));
      await tester.pump(const Duration(seconds: 1));
      expect(tester, shows('b'));

      // A tap goes to the ad that is up now.
      await tester.tap(find.text('Message b'));
      expect(opened.single.path, '/shop/b/');

      await tester.pump(adRotationInterval);
      expect(tester, shows('global'));
      await tester.pump(adRotationInterval);
      expect(tester, shows('a'));
    });

    testWidgets('the scan bar turns through the ads of a saved device', (
      tester,
    ) async {
      await SavedDeviceStore(_prefs).save(
        SavedDevice(
          id: 'p',
          name: 'P',
          lastSeen: DateTime(2026),
          category: 'printer',
        ),
      );
      await tester.pumpWidget(_wrap(opened: []));
      expect(tester, shows('a'));
      await tester.pump(adRotationInterval * 2);
      expect(tester, shows('global'));
    });

    testWidgets('all the potential ads are logged, at debug', (tester) async {
      await tester.pumpWidget(_wrap(opened: [], bar: printerBar));

      final lines = logged.where((r) => r.message.startsWith('potential ads'));
      expect(lines.single.level, LogLevel.debug);
      expect(lines.single.message, endsWith(': "a", "b", "global"'));
    });

    testWidgets('dismissing moves on, and the rest keep turning', (
      tester,
    ) async {
      await tester.pumpWidget(_wrap(opened: [], bar: printerBar));
      await tester.pump(adRotationInterval);
      expect(tester, shows('b'));

      await tester.tap(find.byTooltip('Dismiss ad'));
      await tester.pump();
      expect(tester, shows('global'));

      await tester.pump(adRotationInterval);
      expect(tester, shows('a'));
      await tester.pump(adRotationInterval);
      expect(tester, shows('global'));

      // Dismissing the last in the list wraps to the first; then none.
      await tester.tap(find.byTooltip('Dismiss ad'));
      await tester.pump();
      expect(tester, shows('a'));
      await tester.tap(find.byTooltip('Dismiss ad'));
      await tester.pump();
      expect(find.text('AD'), findsNothing);
    });

    testWidgets('identifying the device brings its ad up at once', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrap(opened: [], bar: const DeviceAdBannerBar()),
      );
      expect(tester, shows('global'));

      await tester.pumpWidget(_wrap(opened: [], bar: printerBar));
      expect(tester, shows('a'));
    });

    testWidgets('the ads stand still while the screen is covered', (
      tester,
    ) async {
      Widget covered(bool isCovered) => _wrap(
        opened: [],
        bar: TickerMode(enabled: !isCovered, child: printerBar),
      );
      await tester.pumpWidget(covered(true));
      await tester.pump(adRotationInterval * 1.5);
      expect(tester, shows('a'));

      await tester.pumpWidget(covered(false));
      await tester.pump(adRotationInterval);
      expect(tester, shows('b'));
    });
  });
}
