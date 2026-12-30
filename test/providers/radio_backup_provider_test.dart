// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/models/radio_profile.dart';
import 'package:liberated_bread_mobile/providers/radio_backup_provider.dart';
import 'package:liberated_bread_mobile/services/radio_codec.dart';

import '../helpers/container.dart';
import '../helpers/host_rust_lib.dart';

void main() {
  setUpAll(initHostRustLib);

  test('a whole image of each radio is the right size, and a cut one '
      'is not', () async {
    if (skipUnlessRust()) return;
    final rightSize = testContainer([]).read(imageSizeCheckProvider);
    for (final profile in radioProfiles.where((p) => p.isProgrammable)) {
      final image = await const CodeplugEncoder().factoryImage(profile);
      expect(await rightSize(profile, image.length), isTrue);
      expect(await rightSize(profile, image.length - 1), isFalse);
    }
  });
}
