// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// The name a user gives a saved device, which must outlast every sighting and
// never be taken for the device's own.
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/models/network_device.dart';
import 'package:liberated_bread_mobile/models/radio_target.dart';
import 'package:liberated_bread_mobile/models/saved_record.dart';
import 'package:liberated_bread_mobile/providers/device_group_provider.dart';
import 'package:liberated_bread_mobile/providers/saved_device_provider.dart';
import 'package:liberated_bread_mobile/providers/saved_network_device_provider.dart';
import 'package:liberated_bread_mobile/providers/saved_radio_provider.dart';
import 'package:liberated_bread_mobile/services/device_group_store.dart';
import 'package:liberated_bread_mobile/services/saved_device_store.dart';
import 'package:liberated_bread_mobile/services/saved_network_device_store.dart';
import 'package:liberated_bread_mobile/services/saved_radio_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _then = DateTime(2026, 9, 1);
final _now = DateTime(2026, 9, 2);

void main() {
  late SharedPreferences prefs;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
  });

  test('a label is trimmed, cut to length, and never blank', () {
    expect(deviceLabel('  Kitchen '), 'Kitchen');
    expect(deviceLabel('   '), isNull);
    expect(deviceLabel(7), isNull);
    expect(deviceLabel('x' * 60), 'x' * maxDeviceLabelLength);
  });

  test('a Bluetooth device keeps its label through a connection, a match and '
      'a relaunch', () async {
    final saved = SavedDevicesNotifier(SavedDeviceStore(prefs));
    await saved.touch(id: 'aa', name: 'LED-1', seenAt: _then);
    await saved.touch(id: 'bb', name: 'LED-1', seenAt: _now);
    await saved.rename('aa', 'Kitchen');
    expect(
      saved.state.map((d) => d.id),
      ['bb', 'aa'],
      reason: 'a new name is not a sighting, so the row stays put',
    );

    await saved.touch(id: 'aa', name: 'LED-2', seenAt: _now);
    await saved.recordMatch(id: 'aa', category: 'light', specKey: 'A|B');

    final loaded = SavedDeviceStore(
      prefs,
    ).load().firstWhere((d) => d.id == 'aa');
    expect(loaded.title, 'Kitchen');
    expect(loaded.name, 'LED-2', reason: 'matching goes by what it says');
    expect(loaded.specKey, 'A|B');

    await saved.rename('aa', '');
    expect(saved.byId('aa')!.label, isNull);
    expect(saved.byId('aa')!.title, 'LED-2');
  });

  test('a label moves with a re-linked device', () async {
    final saved = SavedDevicesNotifier(SavedDeviceStore(prefs));
    await saved.touch(id: 'old', name: 'LED-1', seenAt: _then);
    await saved.rename('old', 'Kitchen');
    await relinkDevice(
      savedDevices: saved,
      groups: DeviceGroupsNotifier(DeviceGroupStore(prefs)),
      oldId: 'old',
      newId: 'new',
      newName: 'LED-1',
    );
    expect(saved.state.single.id, 'new');
    expect(saved.state.single.title, 'Kitchen');
  });

  NetworkDevice plug({String? hostname, String host = '10.0.0.5'}) =>
      NetworkDevice(
        host: host,
        name: 'Smart Plug',
        hostname: hostname,
        sources: const {NetworkDiscoverySource.mdns},
        discoveredAt: _then,
      );

  test('a Wi-Fi device keeps its label, and is still found by its own '
      'name', () async {
    final saved = SavedNetworkDevicesNotifier(SavedNetworkDeviceStore(prefs));
    final record = await saved.touch(plug(hostname: 'plug.local'));
    await saved.rename(record.id, 'Hall');
    await saved.recordVariants(record.id, ['HS110']);

    // Seen with no hostname, so only its name at this address places it.
    expect(saved.savedIdOf(plug()), record.id);
    await saved.touch(plug(hostname: 'plug.local', host: '10.0.0.9'));

    final loaded = SavedNetworkDeviceStore(prefs).load().single;
    expect(loaded.title, 'Hall');
    expect(loaded.name, 'Smart Plug');
    expect(loaded.host, '10.0.0.9');
    expect(loaded.variants, ['HS110']);
    expect(loaded.toNetworkDevice().name, 'Smart Plug');
  });

  test('a radio keeps its label', () async {
    const target = RadioTarget(
      transport: RadioTransport.usb,
      id: 'port',
      name: 'CH340',
    );
    final saved = SavedRadiosNotifier(SavedRadioStore(prefs));
    await saved.touch(target: target, seenAt: _then, radioProfileId: 'uv5r');
    expect(saved.state.single.title, 'CH340');
    await saved.rename(target, 'Go bag');
    await saved.touch(target: target, seenAt: _now);

    final loaded = SavedRadioStore(prefs).load().single;
    expect(loaded.title, 'Go bag');
    expect(loaded.target.name, 'CH340');
    expect(loaded.radioProfileId, 'uv5r');
  });

  test('records from before labels read as unnamed', () {
    const old = {'id': 'a', 'name': 'Own', 'host': 'h', 'transport': 'ble'};
    expect(SavedDevice.fromJson(old)!.title, 'Own');
    expect(SavedNetworkDevice.fromJson(old)!.title, 'Own');
    expect(SavedRadio.fromJson(old)!.title, 'Own');
    expect(SavedDevice.fromJson({...old, 'label': 3})!.label, isNull);
  });
}
