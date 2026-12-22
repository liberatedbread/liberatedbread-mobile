// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:flutter/material.dart';

/// A corner ribbon over the whole app saying this is the sideloaded play
/// copy (scripts/sideload.sh), not the regular install.
///
/// Top-start, so it never sits under Flutter's own DEBUG ribbon (top-end).
/// The ribbon only paints: it is wrapped in [IgnorePointer], so a tap on the
/// corner still reaches the back button or menu beneath it.
class SideloadBanner extends StatelessWidget {
  const SideloadBanner({super.key, required this.child});

  final Widget child;

  static const String label = 'SIDELOAD';

  @override
  Widget build(BuildContext context) {
    return Stack(
      textDirection: TextDirection.ltr,
      children: [
        child,
        const Positioned.fill(
          child: IgnorePointer(
            child: Banner(
              message: label,
              location: BannerLocation.topStart,
              textDirection: TextDirection.ltr,
              layoutDirection: TextDirection.ltr,
              color: Color(0xFF6A1B9A),
              child: SizedBox.expand(),
            ),
          ),
        ),
      ],
    );
  }
}
