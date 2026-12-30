// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// Saved readings as a spreadsheet file, for the user to hand to whom they
// like.

import 'dart:io';

import '../core/value_format.dart';
import '../src/rust/api/health_api.dart';
import 'chirp_csv.dart' show csvRow;
import 'plan_export_service.dart' show ExportedFile;
import 'reading_history_store.dart';
import 'spec_pack_service.dart' show CacheDirResolver;

/// A file's header and what goes under it. A null cell is left empty.
typedef CsvTable = ({List<String> header, List<List<String?>> rows});

class ReadingsExportService {
  final CacheDirResolver _resolveDir;

  ReadingsExportService({required CacheDirResolver dirResolver})
    : _resolveDir = dirResolver;

  /// Writes [table] to a file called [name] and the time.
  ///
  /// [replaceEarlier] removes the files written before it: a copy made for the
  /// share sheet has served its purpose, and is health data left lying about.
  Future<ExportedFile> exportCsv(
    String name,
    CsvTable table, {
    required bool replaceEarlier,
    DateTime? now,
  }) async {
    final base = await _resolveDir();
    final dir = Directory('${base.path}/reading_exports');
    if (replaceEarlier && await dir.exists()) await dir.delete(recursive: true);
    await dir.create(recursive: true);

    final at = now ?? DateTime.now();
    final fileName =
        '$name-${isoDate(at)}-${twoDigits(at.hour)}${twoDigits(at.minute)}.csv';
    final file = File('${dir.path}/$fileName');
    await file.writeAsString(encodeTable(table), flush: true);
    return ExportedFile(file: file, displayName: fileName);
  }

  /// With a byte order mark: without one Excel reads °C as Â°C.
  static String encodeTable(CsvTable table) => [
    '\uFEFF${csvRow(table.header)}',
    for (final row in table.rows) csvRow([for (final c in row) _inert(c)]),
    '',
  ].join('\r\n');

  /// A device's or a spec's own words must not be run as a formula by the
  /// spreadsheet that opens them.
  static String _inert(String? cell) {
    if (cell == null || cell.isEmpty) return '';
    return '=+-@'.contains(cell[0]) && double.tryParse(cell) == null
        ? "'$cell"
        : cell;
  }
}

CsvTable savedReadingsTable(List<SavedReading> readings) => (
  header: const ['time', 'reading', 'value', 'unit'],
  rows: [
    for (final r in readings) [_isoTime(r.at), r.entity, r.text, r.unit],
  ],
);

CsvTable bloodPressureTable(List<BloodPressureReadingDto> readings) => (
  header: const [
    'time',
    'systolic',
    'diastolic',
    'mean',
    'unit',
    'pulse',
    'irregular heartbeat',
    'user',
  ],
  rows: [
    for (final r in readings)
      [
        // As the monitor's own clock gave it, which has no time zone.
        r.measuredAt,
        _number(r.systolicMmhg),
        _number(r.diastolicMmhg),
        _number(r.meanArterialMmhg),
        'mmHg',
        _number(r.pulseBpm),
        switch (r.irregularHeartbeat) {
          true => 'yes',
          false => 'no',
          null => null,
        },
        r.userSlot?.toString(),
      ],
  ],
);

CsvTable oximeterTable(List<PulseOxSessionDto> sessions) => (
  header: const [
    'start',
    'end',
    'SpO2 min %',
    'SpO2 average %',
    'SpO2 max %',
    'pulse min bpm',
    'pulse average bpm',
    'pulse max bpm',
  ],
  rows: [
    for (final s in sessions)
      [
        s.startedAt,
        s.endedAt,
        '${s.spo2Min}',
        '${s.spo2Avg}',
        '${s.spo2Max}',
        '${s.pulseMinBpm}',
        '${s.pulseAvgBpm}',
        '${s.pulseMaxBpm}',
      ],
  ],
);

/// At most a tenth, which is as finely as a cuff knows.
String? _number(double? value) =>
    value?.toStringAsFixed(value == value.roundToDouble() ? 0 : 1);

/// [at] to the second with its offset from UTC, which Dart leaves out.
String _isoTime(DateTime at) {
  final offset = at.timeZoneOffset;
  final minutes = offset.inMinutes.abs();
  return '${isoDate(at)}T${clockTime(at)}${offset.isNegative ? '-' : '+'}'
      '${twoDigits(minutes ~/ 60)}:${twoDigits(minutes % 60)}';
}
