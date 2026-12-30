// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/providers/file_share_provider.dart';
import 'package:liberated_bread_mobile/services/reading_history_store.dart';
import 'package:liberated_bread_mobile/services/readings_export_service.dart';
import 'package:liberated_bread_mobile/src/rust/api/health_api.dart';
import 'package:liberated_bread_mobile/widgets/share_readings_button.dart';

import '../helpers/container.dart';

void main() {
  List<String> lines(CsvTable table) {
    final text = ReadingsExportService.encodeTable(table);
    expect(text, startsWith('\uFEFF'));
    expect(text, endsWith('\r\n'));
    return text.substring(1).trimRight().split('\r\n');
  }

  test('saved readings: quoted, dated with an offset, native units', () {
    final at = DateTime(2025, 3, 7, 14, 5, 9);
    final rows = lines(
      savedReadingsTable([
        SavedReading(
          text: '-3.5',
          unit: '°C',
          at: at,
          entity: 'Probe "A", top',
        ),
        SavedReading(text: 'error', at: at, entity: '=SUM(A1)'),
      ]),
    );
    expect(rows.first, 'time,reading,value,unit');
    final time = rows[1].split(',').first;
    expect(time, matches(r'^2025-03-07T14:05:09[+-]\d\d:\d\d$'));
    expect(DateTime.parse(time).isAtSameMomentAs(at), isTrue);
    expect(rows[1], '$time,"Probe ""A"", top",-3.5,°C');
    expect(rows[2], "$time,'=SUM(A1),error,", reason: 'not a formula');
  });

  test('blood pressure leaves out what the cuff did not say', () {
    expect(
      lines(
        bloodPressureTable(const [
          BloodPressureReadingDto(
            systolicMmhg: 135,
            diastolicMmhg: 85.25,
            meanArterialMmhg: 101,
            pulseBpm: 72,
            measuredAt: '2026-11-08T14:32:15',
            userSlot: 2,
            irregularHeartbeat: true,
            convertedFromKpa: false,
          ),
          BloodPressureReadingDto(
            systolicMmhg: 120,
            diastolicMmhg: 80,
            convertedFromKpa: false,
          ),
        ]),
      ),
      [
        'time,systolic,diastolic,mean,unit,pulse,irregular heartbeat,user',
        '2026-11-08T14:32:15,135,85.3,101,mmHg,72,yes,2',
        ',120,80,,mmHg,,,',
      ],
    );
  });

  test('an oximeter session is one row', () {
    expect(
      lines(
        oximeterTable(const [
          PulseOxSessionDto(
            recordIndex: 1,
            startedAt: '2026-11-08T14:30:00',
            endedAt: '2026-11-08T14:31:00',
            spo2Min: 94,
            spo2Max: 98,
            spo2Avg: 97,
            pulseMinBpm: 60,
            pulseMaxBpm: 80,
            pulseAvgBpm: 70,
          ),
        ]),
      ).last,
      '2026-11-08T14:30:00,2026-11-08T14:31:00,94,97,98,60,70,80',
    );
  });

  test('a copy for the share sheet goes where no backup looks', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final root = await Directory.systemTemp.createTemp('readings');
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      channel,
      (call) async => '${root.path}/${call.method}',
    );
    addTearDown(() async {
      messenger.setMockMethodCallHandler(channel, null);
      await root.delete(recursive: true);
    });

    for (final (hasSheet, folder) in [
      (true, 'getTemporaryDirectory'),
      (false, 'getApplicationDocumentsDirectory'),
    ]) {
      final container = testContainer([
        hasShareSheetProvider.overrideWithValue(hasSheet),
      ]);
      final file = await container
          .read(readingsExportServiceProvider)
          .exportCsv(
            'saved-readings',
            savedReadingsTable(const []),
            replaceEarlier: hasSheet,
          );
      expect(file.file.path, startsWith('${root.path}/$folder/'));
    }
  });

  test('a shared copy is gone at the next export; a saved one stays', () async {
    final temp = await Directory.systemTemp.createTemp('readings');
    addTearDown(() => temp.delete(recursive: true));
    final service = ReadingsExportService(dirResolver: () async => temp);
    Future<File> export(int second, {required bool replaceEarlier}) async {
      final file = await service.exportCsv(
        'saved-readings',
        savedReadingsTable(const []),
        replaceEarlier: replaceEarlier,
        now: DateTime(2025, 3, 7, 9, 0, second),
      );
      expect(file.displayName, 'saved-readings-2025-03-07-09000$second.csv');
      return file.file;
    }

    final first = await export(1, replaceEarlier: true);
    final second = await export(2, replaceEarlier: false);
    expect(first.existsSync(), isTrue);
    await export(3, replaceEarlier: true);
    expect(second.existsSync(), isFalse);
  });
}
