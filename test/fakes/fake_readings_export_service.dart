// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:io';

import 'package:liberated_bread_mobile/services/plan_export_service.dart'
    show ExportedFile;
import 'package:liberated_bread_mobile/services/readings_export_service.dart';

/// Records what it was asked to write, and touches no disk.
class FakeReadingsExportService extends ReadingsExportService {
  final List<({String name, CsvTable table})> exports = [];

  FakeReadingsExportService()
    : super(dirResolver: () async => throw UnimplementedError());

  @override
  Future<ExportedFile> exportCsv(
    String name,
    CsvTable table, {
    required bool replaceEarlier,
    DateTime? now,
  }) async {
    exports.add((name: name, table: table));
    return ExportedFile(file: File('/exports/$name.csv'), displayName: name);
  }
}
