// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/error_text.dart';

/// The largest file the app reads whole. What it asks for by name is a few
/// kilobytes: anything past this is the wrong file.
const int maxPickedFileBytes = 1024 * 1024;

typedef PickedFile = ({String name, Uint8List bytes});

class PickedFileTooLarge extends MessageException {
  const PickedFileTooLarge()
    : super('That file is too large to be the right one.');
}

/// Asks for one file of [type]. Null when none was chosen.
typedef FilePick = Future<PickedFile?> Function(XTypeGroup type);

final filePickProvider = Provider<FilePick>(
  (ref) => (type) async {
    final file = await openFile(acceptedTypeGroups: [type]);
    if (file == null) return null;
    if (await file.length() > maxPickedFileBytes) {
      throw const PickedFileTooLarge();
    }
    return (name: file.name, bytes: await file.readAsBytes());
  },
);
