// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

/// Where a picture to print comes from. Tests override the provider.
abstract class PhotoSource {
  /// Whether this platform has a camera the picker can open (not Linux).
  bool get canUseCamera;

  /// The chosen photo's encoded bytes, or null when the user backed out.
  ///
  /// Scaled down to [maxSide] pixels on its long side. The default is for a
  /// label printer, at most a couple of thousand dots wide: a full camera
  /// frame is only memory there.
  Future<Uint8List?> pick({
    required bool camera,
    double maxSide = labelPhotoSide,
  });

  static const double labelPhotoSide = 2400;

  /// An image or PDF file from a file dialog, or null when none was chosen.
  /// A PDF comes back as its own bytes; the caller rasterises it.
  Future<Uint8List?> pickFile();
}

class PlatformPhotoSource implements PhotoSource {
  final ImagePicker _picker = ImagePicker();

  @override
  bool get canUseCamera => _picker.supportsImageSource(ImageSource.camera);

  @override
  Future<Uint8List?> pick({
    required bool camera,
    double maxSide = PhotoSource.labelPhotoSide,
  }) async {
    final file = await _picker.pickImage(
      source: camera ? ImageSource.camera : ImageSource.gallery,
      maxWidth: maxSide,
      maxHeight: maxSide,
    );
    return file?.readAsBytes();
  }

  @override
  Future<Uint8List?> pickFile() async {
    final file = await openFile(
      acceptedTypeGroups: const [
        XTypeGroup(
          label: 'Images and PDFs',
          extensions: ['png', 'jpg', 'jpeg', 'gif', 'webp', 'bmp', 'pdf'],
          mimeTypes: ['image/*', 'application/pdf'],
          uniformTypeIdentifiers: ['public.image', 'com.adobe.pdf'],
        ),
      ],
    );
    return file?.readAsBytes();
  }
}

final photoSourceProvider = Provider<PhotoSource>(
  (ref) => PlatformPhotoSource(),
);
