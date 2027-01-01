@Tags(['e2e'])
library;

// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// Scripted end-to-end walkthrough of the whole app, driven on a real device or
// simulator. Every screen the app can show is visited in order and captured as
// a screenshot, so a build can be reviewed by looking at the images instead of
// by tapping through by hand.
//
// Screenshots are taken by `scripts/e2e_shot_server.py` running on the host:
// the app pauses on a blocking HTTP request while the host grabs the
// framebuffer, so each PNG is the exact frame the surrounding assertions just
// checked. When the server is not running the requests fail fast and the
// walkthrough still runs (and still asserts) — it just produces no images.
//
// Launch via scripts/e2e-walkthrough.sh, or by hand:
//   python3 scripts/e2e_shot_server.py &
//   flutter test integration_test/e2e_walkthrough_test.dart \
//     -d <simulator-udid> --dart-define=LIBERATED_BREAD_MOCK=true
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:liberated_bread_mobile/app.dart';
import 'package:liberated_bread_mobile/core/constants.dart';
import 'package:liberated_bread_mobile/core/theme.dart';
import 'package:liberated_bread_mobile/models/ble_discovered_service.dart';
import 'package:liberated_bread_mobile/models/iot_device.dart';
import 'package:liberated_bread_mobile/providers/ble_provider.dart';
import 'package:liberated_bread_mobile/providers/saved_device_provider.dart';
import 'package:liberated_bread_mobile/screens/device_screen.dart';
import 'package:liberated_bread_mobile/screens/scan_screen.dart';
import 'package:liberated_bread_mobile/services/ble_service.dart';
import 'package:liberated_bread_mobile/src/rust/frb_generated.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Port `scripts/e2e_shot_server.py` listens on. The iOS Simulator shares the
/// host's loopback interface, so 127.0.0.1 reaches the host directly.
const _shotPort = int.fromEnvironment('E2E_SHOT_PORT', defaultValue: 8099);

/// Hide the DEBUG and DEMO corner ribbons, for store-listing screenshots
/// (assets/promo/README.md). Debug builds only can run this test, and only in
/// demo mode, so this is the one way to get a ribbon-free frame out of it.
const _hideDebugBanner = bool.fromEnvironment('E2E_HIDE_DEBUG_BANNER');

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  if (_hideDebugBanner) WidgetsApp.debugAllowBannerOverride = false;
  // Keep frames flowing continuously so what is on screen when a screenshot is
  // taken matches what the test has pumped.
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;

  // Registered before any test so it runs last: a screenshot the host captured
  // but rejected (blank/black frame) must fail the run, not be swallowed.
  tearDownAll(_assertAllShotsCaptured);

  setUpAll(() async {
    // Same initialization main() does: the Rust core backs mock reads/writes
    // and all spec parsing/encoding.
    try {
      await RustLib.init();
    } catch (e) {
      debugPrint('[e2e] RustLib.init failed: $e');
    }
  });

  testWidgets('01 scan: launch, scan, devices appear', (tester) async {
    await _pumpApp(tester);
    await _soak(tester, const Duration(milliseconds: 300));

    // Launching IS starting the scan — nothing is tapped here. The headline
    // is whichever of the two the scan has reached: since the catalogue moved
    // behind a Rust handle the first devices can be on screen inside 300 ms,
    // so pinning "Searching..." here was pinning the app being slow. The stop
    // control below is the unambiguous statement that a scan is running.
    expect(
      find.byIcon(Icons.stop),
      findsOneWidget,
      reason: 'the launch scan is running',
    );
    expect(
      isMockMode,
      isTrue,
      reason: 'run with --dart-define=LIBERATED_BREAD_MOCK=true',
    );
    await _shot(tester, '01_launch_scan_running');

    await _soak(tester, const Duration(milliseconds: 600));
    // A running scan offers a small stop button and no start; the radar is
    // what says "scanning".
    expect(find.byIcon(Icons.stop), findsOneWidget);
    expect(find.text('Scan'), findsNothing);
    await _shot(tester, '02_scan_in_progress');

    await _soak(tester, const Duration(seconds: 2));
    await _expectReachable(tester, find.text('ACME_Bedroom'));
    await _expectReachable(tester, find.text('ACME_Living_Room'));
    await _shot(tester, '03_devices_found');

    // The scan does not stop by itself any more, so this is the FAB doing its
    // job: the button is a stop, and the list it leaves behind is still there.
    await _tap(tester, find.byType(FloatingActionButton));
    await _soak(tester, const Duration(seconds: 1));
    expect(find.text('Scan'), findsOneWidget);
    await _expectReachable(tester, find.text('ACME_Living_Room'));
    await _shot(tester, '04_scan_stopped');
  });

  testWidgets('02 device: connect, typed controls, commands', (tester) async {
    await _pumpApp(tester);
    // The scan is already running by the time the first frame lands; this is
    // just waiting for the mock to get through its devices.
    await _soak(tester, const Duration(seconds: 3));

    await _tap(tester, find.text('ACME_Living_Room'));
    await _soak(tester, const Duration(milliseconds: 300));
    expect(find.textContaining('...'), findsWidgets);
    await _shot(tester, '05_device_connecting');

    // The mock device matches vendor/protocol-specs/device-specs/examples/
    // example-bulb.yaml, so the matched-spec banner and the light card render
    // instead of the raw hex browser. Waited for, not slept for: on a
    // simulator the mock's connect + discovery + the catalogue match take
    // longer than a fixed soak, which failed here on "Discovering services".
    // The screenshot is taken BEFORE the assertions so a failure leaves a
    // picture of what was actually on screen.
    //
    // These are the current widgets. The step used to look for a "Control
    // Service" section with "Power on" buttons and a "Send" button — the raw
    // spec-command view the device screen stopped rendering for a matched
    // light when the entity cards arrived — and failed on every run since,
    // recorded in docs/APP_STORE_SUBMISSION.md as an environment problem.
    await _waitFor(tester, find.text('Example Smart Bulb'));
    await _waitFor(tester, find.text('Controls'));
    // Let the switch finish animating in: the shot caught its thumb grey
    // and half-size.
    await _soak(tester, const Duration(seconds: 1));
    await _shot(tester, '06_device_typed_controls');
    expect(find.text('Example Smart Bulb'), findsOneWidget);
    expect(find.text('Controls'), findsOneWidget);
    await _expectReachable(tester, find.text('Bulb'));
    await _expectReachable(tester, find.byType(Switch));

    // The toggle: one flip writes the spec-encoded on/off command, the device
    // answers, and the control follows the device rather than the finger.
    //
    // Asserted on the switch itself, not on a word in the status line: the
    // line's wording depends on which state the simulator happens to be in,
    // and demo mode no longer resets on every scan (R-018), so a run that had
    // already toggled the bulb read the other sentence and failed.
    final wasOn = tester.widget<Switch>(find.byType(Switch)).value;
    await _tap(tester, find.byType(Switch));
    await _soak(tester, const Duration(seconds: 1));
    expect(
      tester.widget<Switch>(find.byType(Switch)).value,
      !wasOn,
      reason: 'the bulb reports the state the command asked for',
    );
    await _shot(tester, '07_toggle_sent');

    // The brightness slider commits on release.
    await _expectReachable(tester, find.byType(Slider));
    await tester.drag(find.byType(Slider), const Offset(-90, 0));
    await _soak(tester, const Duration(seconds: 1));
    await _shot(tester, '08_brightness_sent');
    final setBrightness = tester.widget<Slider>(find.byType(Slider)).value;
    await _reveal(tester, find.byType(Switch));
    final setPower = tester.widget<Switch>(find.byType(Switch)).value;

    // Readings, then the raw GATT services, live further down the list.
    await tester.drag(find.byType(ListView).first, const Offset(0, -600));
    await _soak(tester, const Duration(seconds: 2));
    await _shot(tester, '09_readings');

    // The light card draws the Control Service, so it sits under the closed
    // Advanced row, itself folded; open both, or this shot is the same
    // screen as the last.
    final advanced = find.byKey(const ValueKey('advanced-services'));
    await _tap(tester, advanced);
    await _soak(tester, const Duration(seconds: 1));
    final controlService = find.text('Control Service');
    await _tap(tester, controlService);
    await _soak(tester, const Duration(seconds: 1));
    await tester.drag(find.byType(ListView).first, const Offset(0, -400));
    await _soak(tester, const Duration(seconds: 2));
    await _shot(tester, '10_raw_services');
    await _reveal(tester, find.text('Power on'));
    expect(find.text('Power on'), findsWidgets);

    // Back up to the light card, which scrolled out of the list's cache on
    // the way down: it must still show what the user set, not reseed.
    await tester.fling(
      find.byType(ListView).first,
      const Offset(0, 3000),
      3000,
    );
    await _soak(tester, const Duration(seconds: 2));
    await _shot(tester, '10b_light_card_after_scroll');
    await _reveal(tester, find.byType(Slider).first);
    expect(
      tester.widget<Slider>(find.byType(Slider).first).value,
      setBrightness,
      reason: 'the light card kept the brightness the user set',
    );
    await _reveal(tester, find.byType(Switch).first);
    expect(tester.widget<Switch>(find.byType(Switch).first).value, setPower);

    // Back out to the scan list.
    await tester.pageBack();
    await _soak(tester, const Duration(seconds: 1));
    await _expectReachable(tester, find.text('ACME_Living_Room'));
    await _shot(tester, '11_back_on_scan_list');
  });

  testWidgets('03 spec packs: list, validation, install', (tester) async {
    await _pumpApp(tester);
    await _soak(tester, const Duration(seconds: 1));

    // Spec Packs lives in the app bar's overflow menu.
    await _tap(tester, find.byTooltip('More'));
    await _soak(tester, const Duration(seconds: 1));
    await _tap(tester, find.text('Device Spec Packs'));
    await _soak(tester, const Duration(seconds: 2));
    expect(find.text('Device Spec Packs'), findsOneWidget);
    await _shot(tester, '12_spec_packs_screen');

    // Client-side URL validation. The screen shows the service's own reason
    // rather than one fixed sentence, because there are two different ones.
    await _type(tester, find.byType(TextField), 'not-a-url');
    await _tap(tester, find.text('Install / Refresh'));
    await _soak(tester, const Duration(seconds: 1));
    await _expectReachable(tester, find.textContaining('full https://'));
    await _shot(tester, '13_spec_pack_invalid_url');

    // …and the other reason: a spec pack decides what requests the app makes
    // of a device and which credentials it sends, so it is fetched over https
    // unless the host is on the user's own network. A plain http:// address
    // out on the internet is refused before anything is downloaded.
    await _type(tester, find.byType(TextField), 'http://example.com/pack.json');
    await _tap(tester, find.text('Install / Refresh'));
    await _soak(tester, const Duration(seconds: 1));
    await _expectReachable(
      tester,
      find.textContaining('installed over https only'),
    );
    await _shot(tester, '13b_spec_pack_insecure_url');

    // A syntactically valid but unreachable host exercises the network error
    // path deterministically, with no dependency on outbound connectivity.
    await _type(tester, find.byType(TextField), 'http://127.0.0.1:9/pack.json');
    await _tap(tester, find.text('Install / Refresh'));
    // Either error is a pass here: a refused connection reports "could not
    // reach", a blackholed one reports a timeout. Both mention the connection.
    await _waitFor(tester, find.textContaining('your connection'));
    await _shot(tester, '14_spec_pack_network_error');
    await _expectReachable(tester, find.textContaining('your connection'));

    // The host-side fixture pack: a real download + parse + cache round trip.
    await _type(
      tester,
      find.byType(TextField),
      'http://127.0.0.1:$_shotPort/pack/pack.json',
    );
    await _tap(tester, find.text('Install / Refresh'));
    await _waitFor(tester, find.textContaining('Installed "E2E Demo Pack"'));
    await _soak(tester, const Duration(seconds: 1));
    await _shot(tester, '15_spec_pack_installed');
    await _expectReachable(
      tester,
      find.textContaining('Installed "E2E Demo Pack"'),
    );
    await _expectReachable(tester, find.text('E2E Demo Pack'));
    await _expectReachable(tester, find.textContaining('v1.0.0 · '));

    // The app's shipped default URL — recorded as-is, success or failure.
    await _tap(tester, find.text('Reset URL'));
    await _soak(tester, const Duration(seconds: 1));
    await _tap(tester, find.text('Install / Refresh'));
    // Wait for the result, not a fixed time: the default pack is ~200
    // files fetched one by one, and a still-running install keeps Clear all
    // disabled, so the next step's dialog never opened.
    await _soak(tester, const Duration(seconds: 1));
    await _waitFor(
      tester,
      find.text('Install / Refresh'),
      const Duration(minutes: 3),
    );
    await _soak(tester, const Duration(seconds: 1));
    await _shot(tester, '16_spec_pack_default_url_result');
    expect(
      find.text('Install / Refresh'),
      findsOneWidget,
      reason: 'the default-URL install was still running after 3 minutes',
    );

    await _tap(tester, find.byTooltip('Pack options'));
    await _soak(tester, const Duration(seconds: 1));
    await _tap(tester, find.text('Clear all packs'));
    await _soak(tester, const Duration(seconds: 1));
    expect(find.text('Clear all packs?'), findsOneWidget);
    await _shot(tester, '17_spec_pack_clear_all_dialog');

    await _tap(tester, find.widgetWithText(FilledButton, 'Clear all'));
    await _soak(tester, const Duration(seconds: 2));
    await _shot(tester, '18_spec_packs_cleared');
  });

  testWidgets('04 home assistant settings', (tester) async {
    await _pumpApp(tester);
    await _soak(tester, const Duration(seconds: 1));

    // Settings live in the labelled menu every tab carries.
    await _tap(tester, find.byTooltip('More'));
    await _soak(tester, const Duration(seconds: 1));
    await _tap(tester, find.text('Home Assistant'));
    await _soak(tester, const Duration(seconds: 2));
    expect(find.text('Home Assistant'), findsWidgets);
    await _expectReachable(tester, find.text('Connect'));
    await _shot(tester, '19_ha_settings_form');

    // Empty form -> inline validation.
    await _tap(tester, find.text('Connect'));
    await _soak(tester, const Duration(seconds: 1));
    await _expectReachable(
      tester,
      find.text('Enter both a URL and an access token.'),
    );
    await _shot(tester, '20_ha_missing_fields');

    // A non-local URL surfaces the Tailscale remote-access hint.
    await _type(tester, find.byType(TextField).first, 'http://192.0.2.10:8123');
    await _shot(tester, '21_ha_url_hint');

    // 192.0.2.0/24 is TEST-NET-1: routable-looking but guaranteed dead, so the
    // connect attempt always ends in the network-error message.
    await _type(tester, find.byType(TextField).last, 'not-a-real-token');
    await _tap(tester, find.text('Connect'));
    await _waitFor(tester, find.textContaining('Could not reach the server'));
    await _shot(tester, '22_ha_connect_failure');
    await _expectReachable(
      tester,
      find.textContaining('Could not reach the server'),
    );
  });

  testWidgets('05 raw GATT browser for an unmatched device', (tester) async {
    final prefs = await _freshPrefs();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          // The device screen records what it connects to in saved devices;
          // without this that write threw UnimplementedError (caught and
          // logged), so the saved-devices path was never walked here.
          sharedPreferencesProvider.overrideWithValue(prefs),
          bleServiceProvider.overrideWithValue(_UnmatchedBleService()),
        ],
        child: MaterialApp(
          theme: LiberatedBreadTheme.light,
          darkTheme: LiberatedBreadTheme.dark,
          home: DeviceScreen(device: _unmatchedDevice),
        ),
      ),
    );
    await _soak(tester, const Duration(seconds: 2));

    // No bundled spec matches, so the raw hex browser renders.
    await _expectReachable(tester, find.text('Write hex'));
    await _expectReachable(tester, find.text('0a 1b 2c'));
    await _shot(tester, '23_raw_gatt_browser');

    // The write row sits at the top of this screen, so the keyboard never
    // covers it and plain enterText is enough.
    // Odd-length hex: the field only takes hex characters, so the typo it
    // can still hold is a half byte.
    await tester.enterText(find.byType(TextField), 'abc');
    await _tap(tester, find.byTooltip('Write'));
    await _waitFor(tester, find.textContaining('Invalid hex'));
    await _shot(tester, '24_raw_write_invalid_hex');
    await _expectReachable(tester, find.textContaining('Invalid hex'));

    await tester.enterText(find.byType(TextField), '01 ff 42');
    await _tap(tester, find.byTooltip('Write'));
    // The first raw write to a characteristic asks before it sends.
    await _waitFor(tester, find.text('Send raw bytes?'));
    await _tap(tester, find.widgetWithText(FilledButton, 'Write'));
    await _waitFor(tester, find.textContaining('Wrote'));
    await _shot(tester, '25_raw_write_ok');
    await _expectReachable(tester, find.text('Wrote 01 ff 42'));
  });

  testWidgets('06 scan empty / error / permission states', (tester) async {
    // Each scenario mounts a fresh ScanScreen, and mounting one starts its
    // scan — so every state below is reached the way a user reaches it, by
    // arriving on the screen.
    //
    // Permission denied.
    await _pumpScan(
      tester,
      _ScriptedBleService(scanError: const BlePermissionDeniedException()),
    );
    await _soak(tester, const Duration(seconds: 2));
    await _expectReachable(tester, find.text('Bluetooth permission needed'));
    await _shot(tester, '26_permission_denied');

    // Scan completed with nothing in range.
    await _pumpScan(tester, _ScriptedBleService());
    await _soak(tester, const Duration(seconds: 2));
    await _expectReachable(tester, find.text('No devices found'));
    await _shot(tester, '27_no_devices_found');

    // Radio off — the typed failure RealBleService raises when the adapter is
    // not on. The user gets guidance; "Bad state:" (Dart's rendering of a
    // StateError) must never reach the screen.
    await _pumpScan(
      tester,
      _ScriptedBleService(scanError: const BleUnavailableException()),
    );
    await _soak(tester, const Duration(seconds: 2));
    await _expectReachable(tester, find.text('Bluetooth is off'));
    await _expectReachable(
      tester,
      find.textContaining('start again by itself'),
    );
    expect(find.textContaining('Bad state'), findsNothing);
    await _shot(tester, '28_scan_error');
  });

  testWidgets('07 device connect failure and disconnect', (tester) async {
    final service = _ScriptedBleService(connectError: StateError('link lost'));
    final prefs = await _freshPrefs();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          bleServiceProvider.overrideWithValue(service),
        ],
        child: MaterialApp(
          theme: LiberatedBreadTheme.light,
          darkTheme: LiberatedBreadTheme.dark,
          home: DeviceScreen(device: _unmatchedDevice),
        ),
      ),
    );
    // Waited for rather than soaked: the screen retries a failure like this
    // by itself (deviceConnectAutoRetries) before the error card appears.
    await _waitFor(tester, find.text('Retry'));
    await _expectReachable(tester, find.text('Retry'));
    // An untyped failure takes the generic path: guidance, never the raw
    // exception text the fake threw.
    expect(
      find.textContaining('Could not connect to this device'),
      findsOneWidget,
    );
    expect(find.textContaining('link lost'), findsNothing);
    expect(find.textContaining('Bad state'), findsNothing);
    await _shot(tester, '29_device_connect_error');

    // Let the retry succeed, then drop the link out from under the screen.
    service.connectError = null;
    await _tap(tester, find.text('Retry'));
    await _soak(tester, const Duration(seconds: 2));
    service.dropConnection();
    await _soak(tester, const Duration(seconds: 2));
    await _expectReachable(tester, find.text('Device disconnected'));
    await _shot(tester, '30_device_disconnected');
  });
}

// ── walkthrough helpers ──────────────────────────────────────────────────────

/// Pump the whole app the way main() does: terms already accepted, and
/// SharedPreferences resolved and injected before the first frame.
///
/// The four walkthrough steps that drive the real app used to pump a bare
/// `ProviderScope(child: LiberatedBreadApp())`, so every one of them threw
/// `UnimplementedError: sharedPreferencesProvider must be overridden` from
/// the terms gate's initState before touching Bluetooth or the network — and
/// docs/APP_STORE_SUBMISSION.md recorded those four as environmental
/// failures for a release cycle. The three steps that build their own scope
/// were the ones that passed. mock_flow_test.dart does exactly this.
Future<void> _pumpApp(WidgetTester tester) async {
  final prefs = await _freshPrefs();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
      child: const LiberatedBreadApp(),
    ),
  );
}

/// An empty preference store with the terms already accepted, for any scope
/// that mounts a screen reading [sharedPreferencesProvider].
Future<SharedPreferences> _freshPrefs() async {
  SharedPreferences.setMockInitialValues({
    AppConstants.termsAcceptedKey: AppConstants.termsVersion,
  });
  return SharedPreferences.getInstance();
}

/// Pump real frames for [total]. Used instead of `pumpAndSettle` because the
/// app legitimately never settles on several screens (progress spinners, the
/// 2-second notify poll), which would make `pumpAndSettle` time out.
Future<void> _soak(WidgetTester tester, Duration total) async {
  const step = Duration(milliseconds: 100);
  for (var elapsed = Duration.zero; elapsed < total; elapsed += step) {
    await tester.pump(step);
  }
}

/// Pump until [finder] matches something, or [timeout] elapses. Used for steps
/// that wait on real network I/O, where a fixed sleep is either flaky or slow.
Future<void> _waitFor(
  WidgetTester tester,
  Finder finder, [
  Duration timeout = const Duration(seconds: 30),
]) async {
  const slice = Duration(milliseconds: 250);
  const lookBelowEvery = Duration(seconds: 2);
  var sinceLook = Duration.zero;
  for (var waited = Duration.zero; waited < timeout; waited += slice) {
    if (finder.evaluate().isNotEmpty) return;
    await tester.pump(slice);
    sinceLook += slice;
    if (sinceLook >= lookBelowEvery) {
      sinceLook = Duration.zero;
      if (await _foundBelowTheFold(tester, finder)) return;
    }
  }
}

/// Whether [finder] matches once the screen's list is paged through — and if
/// it does, the list is left there, with the match built.
///
/// A result line under a button is on screen at the default text size. At the
/// largest it is a screen further down a lazy list and not in the tree, so a
/// wait that only watches the tree would sit out its whole timeout looking at
/// a result that had long since arrived. When nothing is found the list goes
/// back to exactly where it was, so a wait that is merely early does not move
/// what the next screenshot shows.
Future<bool> _foundBelowTheFold(WidgetTester tester, Finder finder) async {
  final lists = find
      .byWidgetPredicate(
        (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
      )
      .hitTestable();
  if (lists.evaluate().isEmpty) return false;
  final position = tester.state<ScrollableState>(lists.first).position;
  final start = position.pixels;
  // The whole list, top to bottom: what is waited for may equally be a
  // button above, scrolled out when an earlier result was read.
  for (
    var to = position.minScrollExtent;
    to < position.maxScrollExtent + 300;
    to += 300
  ) {
    position.jumpTo(
      to.clamp(position.minScrollExtent, position.maxScrollExtent),
    );
    await tester.pump(const Duration(milliseconds: 100));
    if (finder.evaluate().isNotEmpty) return true;
  }
  position.jumpTo(start);
  await tester.pump(const Duration(milliseconds: 100));
  return false;
}

/// Bring [target] to where a finger can reach it, the way a user would: by
/// scrolling.
///
/// Nothing in this walkthrough may assume a control is on the first screen.
/// At the largest Dynamic Type size a row is three times its usual height, so
/// what sits "just under the header" at the default size is a screen and a
/// half down — and in a lazy list is not in the widget tree at all until the
/// list is scrolled near it. So: if [target] is not built yet, the screen's
/// list is paged through until it is; if it is built but covered or off the
/// edge, it is scrolled to a third of the way down its viewport, clear of the
/// app bar above and a floating button or the ad bar below. A target that is
/// already tappable is left exactly where it is, so the default-size
/// screenshots are framed as they always were.
///
/// A target that is never found is left for the caller's `tap` or `expect` to
/// report: that message names the finder.
Future<void> _reveal(WidgetTester tester, Finder target) async {
  if (target.evaluate().isEmpty) {
    final lists = find
        .byWidgetPredicate(
          (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
        )
        .hitTestable();
    for (final delta in const [-300.0, 300.0]) {
      for (var i = 0; i < 40 && target.evaluate().isEmpty; i++) {
        if (lists.evaluate().isEmpty) break;
        await tester.drag(lists.first, Offset(0, delta), warnIfMissed: false);
        await _soak(tester, const Duration(milliseconds: 200));
      }
    }
  }
  if (target.evaluate().isEmpty) return;
  if (target.hitTestable().evaluate().isNotEmpty) return;
  await Scrollable.ensureVisible(tester.element(target.first), alignment: 0.3);
  await _soak(tester, const Duration(milliseconds: 400));
}

/// [_reveal], then tap.
Future<void> _tap(WidgetTester tester, Finder target) async {
  await _reveal(tester, target);
  await tester.tap(target);
}

/// [_reveal], then `expect(target, findsOneWidget)`: for a row that is on the
/// first screen at the default text size and below it at the largest.
Future<void> _expectReachable(
  WidgetTester tester,
  Finder target, {
  String? reason,
}) async {
  await _reveal(tester, target);
  expect(target, findsOneWidget, reason: reason);
}

/// Enter [text] into [field] and dismiss the on-screen keyboard again. The
/// keyboard shrinks the viewport, and the settings screens are lazy [ListView]s,
/// so leaving it up culls the buttons below the fold out of the widget tree.
Future<void> _type(WidgetTester tester, Finder field, String text) async {
  // Tap first: a previous _type dropped focus, and re-focusing explicitly keeps
  // the text-input connection in sync before the value is replaced.
  await _tap(tester, field);
  await _soak(tester, const Duration(milliseconds: 500));
  await tester.enterText(field, text);
  await _soak(tester, const Duration(milliseconds: 500));
  // On a real device the keyboard is the platform's, not TestTextInput, so
  // dropping focus is what dismisses it.
  FocusManager.instance.primaryFocus?.unfocus();
  await _soak(tester, const Duration(seconds: 1));
}

/// Screenshots the server accepted the request for but rejected the *frame* of
/// — e.g. a blank or black capture. Collected rather than thrown at the point
/// of failure so one bad frame doesn't hide the rest of the walkthrough, then
/// reported by [_assertAllShotsCaptured] in tearDownAll.
final _badShots = <String>[];

/// Ask the host to capture the simulator/device screen. Blocking, so the frame
/// captured is the one currently on screen.
///
/// Two failure modes, deliberately treated differently:
///
///  * **No server** (connection refused/timed out) — tolerated. Running the
///    walkthrough without `e2e_shot_server.py` is a supported mode: the steps
///    and their assertions still run, there are simply no images.
///  * **Server rejected the frame** (HTTP 422 — capture failed, or the PNG is
///    too small to be anything but a blank screen) — recorded and failed at the
///    end. A screenshot harness that silently accepts garbage is worse than no
///    harness, because it produces evidence that isn't.
Future<void> _shot(WidgetTester tester, String name) async {
  await tester.runAsync(() async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
    try {
      final request = await client.getUrl(
        Uri.parse('http://127.0.0.1:$_shotPort/shot?name=$name'),
      );
      final response = await request.close();
      final body = await response.transform(const Utf8Decoder()).join();
      if (response.statusCode == 200) {
        debugPrint('[e2e] screenshot $name -> ok');
      } else {
        _badShots.add('$name (HTTP ${response.statusCode}: ${body.trim()})');
        debugPrint('[e2e] screenshot $name -> REJECTED: ${body.trim()}');
      }
    } on SocketException catch (e) {
      // No server listening: supported, no images this run.
      debugPrint(
        '[e2e] screenshot $name skipped, no shot server: ${e.message}',
      );
    } on HttpException catch (e) {
      debugPrint(
        '[e2e] screenshot $name skipped, no shot server: ${e.message}',
      );
    } finally {
      client.close(force: true);
    }
  });
}

/// Fail the run if the shot server reported any capture as bad. Registered as a
/// tearDownAll so it reports every bad frame at once instead of aborting the
/// walkthrough at the first one.
void _assertAllShotsCaptured() {
  if (_badShots.isEmpty) return;
  final list = _badShots.map((s) => '  - $s').join('\n');
  fail(
    '${_badShots.length} screenshot(s) were captured but rejected as not '
    'showing real UI:\n$list',
  );
}

/// Mount a fresh [ScanScreen] over [service]. The key is per-call so pumping a
/// second scenario replaces the State (which caches the BLE service and the
/// last scan outcome) instead of reusing the previous one.
int _scanScreenGeneration = 0;

Future<void> _pumpScan(WidgetTester tester, BleService service) async {
  // A ScanScreen reads saved devices for its History section, so it needs
  // preferences of its own rather than whatever an earlier step left behind
  // (and a run of this step alone has none at all).
  final prefs = await _freshPrefs();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        bleServiceProvider.overrideWithValue(service),
      ],
      child: MaterialApp(
        theme: LiberatedBreadTheme.light,
        darkTheme: LiberatedBreadTheme.dark,
        home: ScanScreen(key: ValueKey('scan-${_scanScreenGeneration++}')),
      ),
    ),
  );
  await _soak(tester, const Duration(seconds: 1));
}

// ── scripted services ────────────────────────────────────────────────────────

final _unmatchedDevice = IoTDevice(
  id: 'AA:BB:CC:DD:EE:99',
  name: 'Generic_Sensor',
  rssi: -55,
  isConnectable: true,
  discoveredAt: DateTime(2026, 6, 24),
);

/// A device whose name and services match no bundled spec, so [DeviceScreen]
/// falls back to the raw hex GATT browser.
class _UnmatchedBleService implements BleService {
  final _values = <String, List<int>>{
    '0000ab01-0000-1000-8000-00805f9b34fb': [0x0a, 0x1b, 0x2c],
  };

  @override
  Future<bool> requestPermissions() async => true;

  @override
  Future<int> mtu(String deviceId) async => 23;

  @override
  Future<int> readRssi(String deviceId) async => -60;

  @override
  Stream<IoTDevice> scan({
    Duration? timeout = const Duration(seconds: 10),
    ScanIntensity intensity = ScanIntensity.active,
  }) => const Stream.empty();

  @override
  Future<void> stopScan() async {}

  // Never emits: the scripted scan states are the point of these doubles, and
  // an adapter event that quietly cleared one mid-screenshot would make the
  // walkthrough assert against a state it no longer shows.
  @override
  Stream<bool> adapterReady() => const Stream.empty();

  @override
  Future<void> connect(String deviceId) async {}

  @override
  Future<void> disconnect(String deviceId) async {}

  @override
  Stream<BleConnectionState> connectionState(String deviceId) =>
      const Stream.empty();

  @override
  Future<List<BleDiscoveredService>> discoverServices(String deviceId) async {
    return const [
      BleDiscoveredService(
        uuid: '0000ab00-0000-1000-8000-00805f9b34fb',
        characteristics: [
          BleDiscoveredCharacteristic(
            uuid: '0000ab01-0000-1000-8000-00805f9b34fb',
            canRead: true,
            canWrite: true,
            canNotify: false,
          ),
        ],
      ),
    ];
  }

  @override
  Future<List<int>> readCharacteristic(String d, String s, String c) async =>
      _values[c] ?? const [0];

  @override
  Future<void> writeCharacteristic(
    String d,
    String s,
    String c,
    List<int> value,
  ) async {
    _values[c] = value;
  }

  @override
  Stream<List<int>> subscribeCharacteristic(String d, String s, String c) =>
      const Stream.empty();

  @override
  List<List<int>> recentNotifications(String d, String s, String c) => const [];
}

/// A BLE service whose scan and connect outcomes are set by the test, used to
/// reach the empty, permission-denied, error and disconnected screens.
class _ScriptedBleService implements BleService {
  _ScriptedBleService({this.scanError, this.connectError});

  Object? scanError;
  Object? connectError;
  final _connection = StreamController<BleConnectionState>.broadcast();

  void dropConnection() => _connection.add(BleConnectionState.disconnected);

  @override
  Future<bool> requestPermissions() async => scanError == null;

  @override
  Future<int> mtu(String deviceId) async => 23;

  @override
  Future<int> readRssi(String deviceId) async => -60;

  @override
  Stream<IoTDevice> scan({
    Duration? timeout = const Duration(seconds: 10),
    ScanIntensity intensity = ScanIntensity.active,
  }) {
    if (scanError case final Object error) {
      return Stream<IoTDevice>.error(error);
    }
    return const Stream<IoTDevice>.empty();
  }

  @override
  Future<void> stopScan() async {}

  // Never emits: the scripted scan states are the point of these doubles, and
  // an adapter event that quietly cleared one mid-screenshot would make the
  // walkthrough assert against a state it no longer shows.
  @override
  Stream<bool> adapterReady() => const Stream.empty();

  @override
  Future<void> connect(String deviceId) async {
    if (connectError case final Object error) throw error;
    _connection.add(BleConnectionState.connected);
  }

  @override
  Future<void> disconnect(String deviceId) async {}

  @override
  Stream<BleConnectionState> connectionState(String deviceId) =>
      _connection.stream;

  @override
  Future<List<BleDiscoveredService>> discoverServices(String deviceId) async =>
      const [];

  @override
  Future<List<int>> readCharacteristic(String d, String s, String c) async =>
      const [];

  @override
  Future<void> writeCharacteristic(
    String d,
    String s,
    String c,
    List<int> v,
  ) async {}

  @override
  Stream<List<int>> subscribeCharacteristic(String d, String s, String c) =>
      const Stream.empty();

  @override
  List<List<int>> recentNotifications(String d, String s, String c) => const [];
}
