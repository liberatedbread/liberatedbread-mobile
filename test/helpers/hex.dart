// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:typed_data';

import 'package:liberated_bread_mobile/core/hex.dart';

export 'package:liberated_bread_mobile/core/hex.dart' show bytesToHex;

/// A hex literal from a test (`'0a0b'` or `'0a 0b'`) as bytes.
///
/// Throws on a malformed literal rather than returning null the way
/// [tryParseHex] does for user input: a test vector that does not parse is a
/// typo in the test, and should stop it there instead of surfacing later as
/// a null or as a comparison against the wrong bytes.
Uint8List hexBytes(String text) {
  final bytes = tryParseHex(text);
  if (bytes == null) throw FormatException('bad hex literal', text);
  return Uint8List.fromList(bytes);
}
