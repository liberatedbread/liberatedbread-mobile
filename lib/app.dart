// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/gestures.dart' show kTouchSlop;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/constants.dart';
import 'core/theme.dart';
import 'providers/ble_provider.dart';
import 'providers/saved_device_provider.dart';
import 'providers/settings_store_provider.dart';
import 'providers/startup_warmup.dart';
import 'screens/home_shell.dart';
import 'screens/print_shared_file_screen.dart';
import 'screens/terms_screen.dart';
import 'services/keyring_fallback_settings_store.dart';
import 'services/share_in_service.dart';
import 'widgets/build_ribbon.dart';
import 'widgets/content_width.dart';

class LiberatedBreadApp extends StatelessWidget {
  const LiberatedBreadApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      // The Android task switcher shows this, so the sideload copy says so
      // there too.
      title: AppConstants.isSideload ? 'LB Sideload' : 'Liberated Bread',
      // Pushed screens keep to a readable column on a tablet — see
      // [CappedWidthPageTransitionsTheme].
      theme: LiberatedBreadTheme.light.copyWith(
        pageTransitionsTheme: const CappedWidthPageTransitionsTheme(),
      ),
      darkTheme: LiberatedBreadTheme.dark.copyWith(
        pageTransitionsTheme: const CappedWidthPageTransitionsTheme(),
      ),
      // Every text field in the app, on every route, gives its keyboard back
      // on a tap elsewhere — see [TapOutsideUnfocus].
      // A demo and a sideloaded build also wear a ribbon — see [BuildRibbon].
      // There is room for one, and that nothing on screen is real matters more
      // than which copy this is. Hidden along with Flutter's DEBUG ribbon,
      // for the store screenshots, which are taken in demo mode.
      builder: (context, child) {
        final app = SessionOnlySecretsNotice(
          child: TapOutsideUnfocus(child: child ?? const SizedBox.shrink()),
        );
        if (isMockMode && WidgetsApp.debugAllowBannerOverride) {
          return BuildRibbon.demo(child: app);
        }
        return AppConstants.isSideload ? BuildRibbon.sideload(child: app) : app;
      },
      // First launch shows the disclaimer gate; once accepted (for the current
      // terms version) the app opens straight onto the home shell.
      home: const _TermsGate(),
    );
  }
}

/// The one line that says secrets may not be saved: shown once, when a
/// [KeyringFallbackSettingsStore] (Linux) finds the system keyring locked,
/// missing, failing or too slow and keeps this session's credentials in
/// memory instead of asking to unlock it.
class SessionOnlySecretsNotice extends ConsumerStatefulWidget {
  final Widget child;

  const SessionOnlySecretsNotice({super.key, required this.child});

  // Not "locked": it is shown for a keyring that is missing, failing or just
  // slow too. And no promise that nothing is saved — a keyring write already
  // in flight when the session switched to memory can still land.
  static const message =
      'System keyring is locked or unavailable: logins you enter now may not '
      'be remembered after the app closes.';

  @override
  ConsumerState<SessionOnlySecretsNotice> createState() =>
      _SessionOnlySecretsNoticeState();
}

class _SessionOnlySecretsNoticeState
    extends ConsumerState<SessionOnlySecretsNotice> {
  ValueListenable<bool>? _sessionOnly;
  bool _shown = false;

  @override
  void initState() {
    super.initState();
    final store = ref.read(settingsStoreProvider);
    if (store is KeyringFallbackSettingsStore) {
      _sessionOnly = store.sessionOnly..addListener(_changed);
      // Already decided before this widget existed.
      WidgetsBinding.instance.addPostFrameCallback((_) => _changed());
    }
  }

  void _changed() {
    if (_shown || !mounted || !(_sessionOnly?.value ?? false)) return;
    _shown = true;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      const SnackBar(
        content: Text(SessionOnlySecretsNotice.message),
        duration: Duration(seconds: 8),
      ),
    );
  }

  @override
  void dispose() {
    _sessionOnly?.removeListener(_changed);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Dismisses the keyboard when someone taps outside the focused text field.
///
/// The iOS number pad has no Return key, so a field that asks for a number —
/// a charging current, a frequency, a frame interval — kept the keyboard up,
/// over the button the number was typed for, until the screen was left.
/// Flutter's default on a phone is to do nothing on an outside tap.
///
/// Done by answering the two intents every [EditableText] raises for a
/// pointer outside it, rather than with a [GestureDetector] around the app:
/// a detector joins the gesture arena, which delays every button's press
/// feedback and can win a tap a child wanted. These intents are raised from a
/// [TapRegion], which only watches pointers go by, so no tap is taken from
/// anything. Another text field counts as inside (focus simply moves, and the
/// keyboard stays up), as do the selection toolbar and autocomplete menus.
///
/// The field is unfocused on the pointer coming UP, and only if it came up
/// where it went down. Up, because unfocusing on the way down starts the
/// keyboard's slide — and the layout change that goes with it — underneath a
/// tap still in progress, which can move the button out from under the
/// finger. Where it went down, so that scrolling a form to read the next
/// field is not a dismissal.
class TapOutsideUnfocus extends StatefulWidget {
  final Widget child;

  const TapOutsideUnfocus({super.key, required this.child});

  @override
  State<TapOutsideUnfocus> createState() => _TapOutsideUnfocusState();
}

class _TapOutsideUnfocusState extends State<TapOutsideUnfocus> {
  PointerDownEvent? _down;

  late final Map<Type, Action<Intent>> _actions = {
    EditableTextTapOutsideIntent: CallbackAction<EditableTextTapOutsideIntent>(
      onInvoke: (intent) {
        _down = intent.pointerDownEvent;
        return null;
      },
    ),
    EditableTextTapUpOutsideIntent:
        CallbackAction<EditableTextTapUpOutsideIntent>(
          onInvoke: (intent) {
            final down = _down;
            _down = null;
            final up = intent.pointerUpEvent;
            if (down == null || down.pointer != up.pointer) return null;
            if ((up.position - down.position).distance > kTouchSlop) {
              return null;
            }
            intent.focusNode.unfocus();
            return null;
          },
        ),
  };

  @override
  Widget build(BuildContext context) =>
      Actions(actions: _actions, child: widget.child);
}

/// Gates the app behind the first-launch disclaimer. Reads the accepted-terms
/// version from SharedPreferences (resolved eagerly before runApp, so the read
/// is synchronous) and shows [TermsScreen] until the user accepts the current
/// [AppConstants.termsVersion], then swaps in [HomeShell].
class _TermsGate extends ConsumerStatefulWidget {
  const _TermsGate();

  @override
  ConsumerState<_TermsGate> createState() => _TermsGateState();
}

class _TermsGateState extends ConsumerState<_TermsGate> {
  late bool _accepted;

  @override
  void initState() {
    super.initState();
    final prefs = ref.read(sharedPreferencesProvider);
    _accepted =
        (prefs.getInt(AppConstants.termsAcceptedKey) ?? 0) >=
        AppConstants.termsVersion;
    // The first screen the app has is the first chance to start the catalogue
    // and registry loads. Without this they began when the first scan result
    // arrived, which is the worst moment for them.
    warmStartupCaches(ref);
    // The share handler goes in now, not when the home shell mounts: a file
    // shared while the terms are up would otherwise reach a channel with no
    // Dart handler and be lost. The service holds it until the listener is
    // there.
    ref.read(shareInServiceProvider);
  }

  Future<void> _accept() async {
    final prefs = ref.read(sharedPreferencesProvider);
    await prefs.setInt(
      AppConstants.termsAcceptedKey,
      AppConstants.termsVersion,
    );
    if (mounted) setState(() => _accepted = true);
  }

  @override
  Widget build(BuildContext context) => _accepted
      ? const ShareInListener(child: HomeShell())
      : TermsScreen(onAccept: _accept);
}
