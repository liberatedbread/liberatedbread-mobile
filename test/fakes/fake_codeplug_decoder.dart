// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:liberated_bread_mobile/models/radio_profile.dart';
import 'package:liberated_bread_mobile/services/radio_codec.dart';
import 'package:liberated_bread_mobile/services/radio_programmer.dart';

/// Decodes to whatever the test says. The real decoder is native, and a
/// widget test's fake-async zone never completes a native call.
class FakeCodeplugDecoder implements CodeplugDecoder {
  final DecodedChannels result;

  /// Which model's memory each image was taken for.
  final List<String> askedAs = [];

  FakeCodeplugDecoder(this.result);

  @override
  Future<DecodedChannels> decode(
    RadioCodeplug codeplug,
    RadioProfile profile,
  ) async {
    askedAs.add(profile.id);
    return result;
  }
}
