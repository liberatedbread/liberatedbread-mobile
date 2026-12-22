// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// Audits the Windows runner as data, the way macos_entitlements_test.dart
// audits the Mac's.
//
// No machine that runs this suite can build windows/ — the unit-test job is
// Linux, and the windows-desktop job only proves the tree compiles. What it
// cannot see is a `flutter create` regeneration quietly putting the template
// back: the window titled `liberated_bread_mobile` at 1280x720, the
// executable's properties naming an organisation id as the company, and the
// stock Flutter icon. Each still builds. README.md tells whoever regenerates
// a platform directory to restore these by hand; this is what notices when
// they did not.
import 'package:flutter_test/flutter_test.dart';

import 'platform_config_reader.dart';

void main() {
  group('the Windows runner is this app, not the template', () {
    test('the window is titled and sized like the other desktops', () {
      final main = readRepoFile(
        'windows/runner/main.cpp',
        consequence: 'It creates the Windows app window.',
      );
      expect(
        main,
        contains('window.Create(L"Liberated Bread"'),
        reason:
            'The window title must be the product name, as it is in '
            'linux/my_application.cc and macos AppInfo.xcconfig. '
            '`flutter create` resets it to the package name.',
      );
      expect(
        main,
        contains('Win32Window::Size size(430, 900)'),
        reason:
            'The Windows window opens phone-shaped, like the Linux one '
            '(linux/my_application.cc says why). `flutter create` resets it '
            'to 1280x720, where every screen stretches.',
      );
    });

    test('the executable is named what the bundle verifier looks for', () {
      final cmake = readRepoFile(
        'windows/CMakeLists.txt',
        consequence: 'It names the Windows executable.',
      );
      final verifier = readRepoFile(
        'scripts/verify_desktop_bundle.sh',
        consequence: 'CI inspects the built Windows runner with it.',
      );
      final name = RegExp(
        r'set\(BINARY_NAME "([^"]+)"\)',
      ).firstMatch(cmake)?.group(1);
      expect(name, isNotNull, reason: 'No BINARY_NAME in windows/CMakeLists.');
      expect(
        verifier,
        contains('BINARY_NAME="$name"'),
        reason:
            'windows/CMakeLists.txt builds $name.exe; '
            'scripts/verify_desktop_bundle.sh must look for the same file.',
      );
    });

    test('the version resource carries the product, not the template', () {
      final rc = readRepoFile(
        'windows/runner/Runner.rc',
        consequence: 'It is the properties Explorer shows for the .exe.',
      );
      expect(rc, contains('VALUE "ProductName", "Liberated Bread"'));
      expect(rc, contains('VALUE "FileDescription", "Liberated Bread"'));
      expect(rc, contains('VALUE "CompanyName", "Pigs Can Fly Labs LLC"'));
      expect(
        rc,
        matches(RegExp(r'IDI_APP_ICON\s+ICON\s+"resources\\\\app_icon\.ico"')),
        reason: 'The icon resource win32_window.cpp loads must be declared.',
      );
    });

    test('the icon is the generated multi-size one', () {
      // tool/branding/generate_icons.mjs writes seven sizes; the stock
      // Flutter icon `flutter create` drops here is a different count, so the
      // directory header alone tells them apart.
      final ico = repoFile(
        'windows/runner/resources/app_icon.ico',
      ).readAsBytesSync();
      expect(ico.sublist(0, 4), [0, 0, 1, 0], reason: 'Not an .ico file.');
      expect(
        ico[4] | (ico[5] << 8),
        7,
        reason:
            'app_icon.ico should hold the seven sizes '
            'tool/branding/generate_icons.mjs renders (WINDOWS). A different '
            'count means the template icon is back: re-run `npm run icons`.',
      );
    });
  });

  test('.metadata still records every committed platform', () {
    // `flutter create --platforms=<one>` REPLACES the platform list rather
    // than adding to it (README, "About platform scaffolds"). Adding windows/
    // did exactly that before it was put back by hand.
    final metadata = readRepoFile(
      '.metadata',
      consequence: '`flutter migrate` reads the platform records from it.',
    );
    for (final platform in ['android', 'ios', 'linux', 'macos', 'windows']) {
      expect(
        metadata,
        contains('- platform: $platform\n'),
        reason:
            '.metadata lost its `$platform` record — a `flutter create` '
            'run for another platform dropped it. Restore the entry.',
      );
    }
  });
}
