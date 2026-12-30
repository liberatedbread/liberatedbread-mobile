// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// What a group asks about before it switches the catalogue's own devices.

import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/core/group_actions.dart';
import 'package:liberated_bread_mobile/services/real_spec_codec.dart';

import '../helpers/host_rust_lib.dart';
import '../helpers/vendored_spec.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final codec = RealSpecCodec();
  useHostRustLib();

  test('the slow cooker and the smart plugs are asked about', () async {
    if (skipUnlessRust()) return;
    final wemo = vendoredSpecSync('wemo-devices.yaml');
    final wemoKind = (await codec.loadDeviceSpec(wemo)).category;
    final govee = await codec.loadDeviceSpec(
      vendoredSpecSync('govee-h5080-plug.yaml'),
    );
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
    if (skipUnlessRust()) return;
    for (final name in ['sony-bravia', 'elgato-key-light']) {
      final yaml = vendoredSpecSync('$name.yaml');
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
