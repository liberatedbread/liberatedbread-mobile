// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// What a group asks about before it switches the catalogue's own devices.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/core/group_actions.dart';
import 'package:liberated_bread_mobile/services/real_spec_codec.dart';

import '../helpers/host_rust_lib.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final codec = RealSpecCodec();
  var rust = false;
  setUpAll(() async => rust = await initHostRustLib());

  String yamlOf(String name) => File(
    'vendor/protocol-specs/device-specs/devices/$name.yaml',
  ).readAsStringSync();

  test('the slow cooker and the smart plugs are asked about', () async {
    if (!rust) return markTestSkipped('Rust lib not loaded');
    final wemo = yamlOf('wemo-devices');
    final wemoKind = (await codec.loadDeviceSpec(wemo)).category;
    final govee = await codec.loadDeviceSpec(yamlOf('govee-h5080-plug'));
    for (final op in [GroupOp.turnOn, GroupOp.turnOff]) {
      for (final model in ['crockpot', 'controllee']) {
        final controls = (await codec.networkEntitiesForDevice(
          specYaml: wemo,
          ssdpTargets: ['urn:Belkin:device:$model:1'],
        )).entities;
        expect(supportedNetworkGroupOps(controls), contains(op), reason: model);
        expect(
          networkSwitchesToConfirm(op, controls, category: wemoKind),
          isNotEmpty,
          reason: '$model ${op.name}',
        );
      }
      expect(supportedGroupOps(govee), contains(op));
      expect(switchesToConfirm(op, govee), isNotEmpty, reason: op.name);
    }
  });

  test('a TV and a light are not', () async {
    if (!rust) return markTestSkipped('Rust lib not loaded');
    for (final name in ['sony-bravia', 'elgato-key-light']) {
      final yaml = yamlOf(name);
      final controls = (await codec.networkEntitiesForDevice(
        specYaml: yaml,
        ssdpTargets: const [],
      )).entities;
      final kind = (await codec.loadDeviceSpec(yaml)).category;
      expect(
        supportedNetworkGroupOps(controls),
        contains(GroupOp.turnOff),
        reason: name,
      );
      expect(
        networkSwitchesToConfirm(GroupOp.turnOff, controls, category: kind),
        isEmpty,
        reason: name,
      );
    }
  });
}
