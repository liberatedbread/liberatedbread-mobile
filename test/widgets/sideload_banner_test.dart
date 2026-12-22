// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/core/constants.dart';
import 'package:liberated_bread_mobile/widgets/sideload_banner.dart';

void main() {
  test('a plain build is not the sideload variant', () {
    expect(AppConstants.isSideload, isFalse);
  });

  testWidgets('shows the ribbon and lets taps through to the corner', (
    tester,
  ) async {
    var taps = 0;
    await tester.pumpWidget(
      MaterialApp(
        // Flutter's own DEBUG ribbon is a Banner too.
        debugShowCheckedModeBanner: false,
        home: SideloadBanner(
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 48,
              height: 48,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => taps++,
              ),
            ),
          ),
        ),
      ),
    );
    final banner = tester.widget<Banner>(find.byType(Banner));
    expect(banner.message, SideloadBanner.label);
    expect(banner.location, BannerLocation.topStart);

    await tester.tapAt(const Offset(20, 20));
    expect(taps, 1);
  });
}
