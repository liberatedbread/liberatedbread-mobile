// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:flutter/material.dart';

/// A corner ribbon over the whole app, on every screen of a build that is not
/// the regular one.
///
/// Top-start, so it never sits under Flutter's own DEBUG ribbon (top-end).
/// The ribbon only paints: it is wrapped in [IgnorePointer], so a tap on the
/// corner still reaches the back button or menu beneath it.
class BuildRibbon extends StatelessWidget {
  /// The sideloaded play copy (scripts/sideload.sh), not the regular install.
  const BuildRibbon.sideload({super.key, required this.child})
    : label = 'SIDELOAD',
      color = const Color(0xFF6A1B9A),
      _tuck = 0;

  /// Demo mode, where no device is real and nothing it says is either.
  const BuildRibbon.demo({super.key, required this.child})
    : label = 'DEMO',
      color = const Color(0xFF00695C),
      _tuck = 9;

  final String label;
  final Color color;
  final Widget child;

  /// How much further into the corner it goes in a window. On a phone the
  /// status bar keeps the app clear of it. A window has none, and there it lay
  /// over the title and the back button. A long label would lose its ends.
  final double _tuck;

  @override
  Widget build(BuildContext context) {
    final tuck = MediaQuery.viewPaddingOf(context).top == 0 ? _tuck : 0.0;
    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: label,
      child: Stack(
        textDirection: TextDirection.ltr,
        children: [
          child,
          Positioned.fill(
            child: IgnorePointer(
              child: Transform.translate(
                offset: Offset(-tuck, -tuck),
                child: Banner(
                  message: label,
                  location: BannerLocation.topStart,
                  textDirection: TextDirection.ltr,
                  layoutDirection: TextDirection.ltr,
                  color: color,
                  child: const SizedBox.expand(),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
