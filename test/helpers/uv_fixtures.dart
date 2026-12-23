// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:io';

import 'package:liberated_bread_mobile/models/uv_printer.dart';

const testUvProfile = UvPrinterProfile(
  beds: [
    UvBed(id: 'big', name: 'Big', widthMm: 300, heightMm: 200),
    UvBed(id: 'small', name: 'Small', widthMm: 100, heightMm: 50),
  ],
  maxReliefMm: 4,
);

/// A job for [bed]. Its files are not there.
UvPrintJob testUvJob(
  UvBed bed, {
  UvLayers? layers,
  Set<UvOption> options = const {},
}) => UvPrintJob(
  name: 'cat',
  bed: bed,
  xMm: 0,
  yMm: 0,
  widthMm: 10,
  heightMm: 10,
  dpi: 300,
  colours: File('/nowhere/cat-colour.png'),
  layers: layers,
  options: options,
);
