// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:flutter/material.dart';

/// The widest a screen's content is drawn, centred in whatever is left. A
/// list row whose chevron sits a foot from its name is not a wider phone
/// layout, only a harder one to read.
const double kMaxContentWidth = 720;

/// Keeps [child] — a whole pushed screen, app bar included — to a readable
/// column on a wide window, with the page's own colour either side.
///
/// The child is told the column is its window: `MediaQuery.size` is the
/// column's, and the side safe-area insets are dropped, since a centred
/// column is already clear of a notch or a rounded corner. A window no wider
/// than [kMaxContentWidth] gets [child] untouched.
class CappedContentWidth extends StatelessWidget {
  final Widget child;

  const CappedContentWidth({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    if (media.size.width <= kMaxContentWidth) return child;
    final side = (media.size.width - kMaxContentWidth) / 2;
    // What is left of an inset once the column's own margin has covered it.
    EdgeInsets inside(EdgeInsets insets) => insets.copyWith(
      left: (insets.left - side).clamp(0.0, double.infinity),
      right: (insets.right - side).clamp(0.0, double.infinity),
    );
    return ColoredBox(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: Center(
        child: SizedBox(
          width: kMaxContentWidth,
          child: MediaQuery(
            data: media.copyWith(
              size: Size(kMaxContentWidth, media.size.height),
              padding: inside(media.padding),
              viewPadding: inside(media.viewPadding),
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}

/// The platform's page transitions, with every pushed page kept to
/// [kMaxContentWidth].
///
/// This is the one place the cap is applied to pushed screens: every
/// `MaterialPageRoute` in the app draws its page through the theme's
/// transitions, so no screen has to know. The home route is left alone — the
/// shell lays out its own rail and column (see `HomeShell`) — and so are
/// dialogs, menus and bottom sheets, which are popup routes and never come
/// through here.
class CappedWidthPageTransitionsTheme extends PageTransitionsTheme {
  const CappedWidthPageTransitionsTheme();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    return super.buildTransitions(
      route,
      context,
      animation,
      secondaryAnimation,
      route.settings.name == Navigator.defaultRouteName
          ? child
          : CappedContentWidth(child: child),
    );
  }
}
