// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/core/log.dart';
import 'package:liberated_bread_mobile/providers/saved_device_provider.dart';
import 'package:liberated_bread_mobile/providers/spec_choice_provider.dart';
import 'package:liberated_bread_mobile/services/saved_device_store.dart';
import 'package:liberated_bread_mobile/services/spec_choice_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Storage that takes nothing: a full disk, a platform channel that fails.
class _BrokenStore extends SpecChoiceStore {
  _BrokenStore(super.prefs);

  @override
  Future<Map<String, String>> save(String deviceId, String specKey) async =>
      throw StateError('disk full');

  @override
  Future<Map<String, String>> remove(String deviceId) async =>
      throw StateError('disk full');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late SharedPreferences prefs;
  late SavedDevicesNotifier saved;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    saved = SavedDevicesNotifier(SavedDeviceStore(prefs));
    await saved.save(
      SavedDevice(
        id: 'AA:BB',
        name: 'Lamp',
        lastSeen: DateTime(2026),
        category: 'light',
        specKey: 'Lamp|Acme',
      ),
    );
  });

  Future<void> remember(SpecChoicesNotifier choices, String? specKey) =>
      rememberSpecChoice(
        choices: choices,
        savedDevices: saved,
        deviceId: 'AA:BB',
        specKey: specKey,
      );

  test('a pick is stored, and taking it back removes it', () async {
    final choices = SpecChoicesNotifier(SpecChoiceStore(prefs));
    await remember(choices, 'Fan|Acme');
    expect(choices['AA:BB'], 'Fan|Acme');
    expect(SpecChoiceStore(prefs).load(), {'AA:BB': 'Fan|Acme'});

    await remember(choices, null);
    expect(choices['AA:BB'], isNull);
    expect(SpecChoiceStore(prefs).load(), isEmpty);
  });

  test('a pick that cannot be stored holds for this run', () async {
    // The tap used to do nothing at all: the state was set from what the
    // write returned.
    final logged = Log.captureRecords();
    addTearDown(Log.reset);
    final choices = SpecChoicesNotifier(_BrokenStore(prefs));

    await remember(choices, 'Fan|Acme');
    expect(choices['AA:BB'], 'Fan|Acme');
    await remember(choices, null);
    expect(choices['AA:BB'], isNull);
    expect(logged, hasLength(2), reason: 'said in the log, both times');
  });

  test('taking a pick back takes it off the saved record', () async {
    final choices = SpecChoicesNotifier(SpecChoiceStore(prefs));
    await remember(choices, 'Lamp|Acme');
    await remember(choices, null);
    final record = saved.byId('AA:BB')!;
    expect(record.specKey, isNull);
    expect(record.category, isNull);
    expect(record.name, 'Lamp');
  });

  test('but leaves a match the record made for itself', () async {
    final choices = SpecChoicesNotifier(SpecChoiceStore(prefs));
    await remember(choices, 'Fan|Acme');
    await remember(choices, null);
    expect(saved.byId('AA:BB')!.specKey, 'Lamp|Acme');
    // Nor is there anything to undo for a device nobody picked a type for.
    await remember(choices, null);
    expect(saved.byId('AA:BB')!.specKey, 'Lamp|Acme');
  });
}
