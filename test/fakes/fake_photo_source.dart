// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:typed_data';

import 'package:liberated_bread_mobile/services/print/photo_source.dart';

class FakePhotoSource implements PhotoSource {
  /// What is picked; null is backing out.
  Uint8List? photo;

  /// What the file dialog returns; [photo] when unset.
  Uint8List? file;

  /// The longest side each photo was asked for at.
  final List<double?> picks = [];

  FakePhotoSource(this.photo);

  @override
  bool get canUseCamera => false;

  @override
  Future<Uint8List?> pick({
    required bool camera,
    double? maxSide = 2400,
  }) async {
    picks.add(maxSide);
    return photo;
  }

  @override
  Future<Uint8List?> pickFile() async => file ?? photo;
}
