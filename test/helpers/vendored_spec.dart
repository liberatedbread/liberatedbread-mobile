// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:io';

/// A device spec as it is vendored, by file name.
Future<String> vendoredSpec(String file) =>
    File('vendor/protocol-specs/device-specs/devices/$file').readAsString();
