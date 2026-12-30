// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/core/unexpected_services.dart';

void main() {
  group('unexpectedGattServices', () {
    test('reports a vendor service the spec does not declare', () {
      expect(
        unexpectedGattServices(
          declared: ['0000fff0-0000-1000-8000-00805f9b34fb'],
          discovered: [
            '0000FFF0-0000-1000-8000-00805F9B34FB',
            '0000fe59-0000-1000-8000-00805f9b34fb',
          ],
        ),
        ['fe59'],
      );
    });

    test('never reports GAP, GATT or Device Information', () {
      expect(
        unexpectedGattServices(
          declared: const [],
          discovered: [
            '00001800-0000-1000-8000-00805f9b34fb',
            '1801',
            '0000180A-0000-1000-8000-00805f9b34fb',
          ],
        ),
        isEmpty,
      );
    });

    test('compares short and long spellings as one service', () {
      expect(
        unexpectedGattServices(
          declared: ['fff0'],
          discovered: ['0000fff0-0000-1000-8000-00805f9b34fb'],
        ),
        isEmpty,
      );
    });

    test('is sorted and de-duplicated', () {
      const vendor = 'a1b2c3d4-0000-1000-8000-1234567890ab';
      expect(
        unexpectedGattServices(
          declared: const [],
          discovered: [vendor, 'fe59', vendor.toUpperCase(), 'fe59'],
        ),
        [vendor, 'fe59'],
      );
    });
  });

  group('unexpectedMdnsTypes', () {
    test('folds .local and the trailing dot, and drops generic types', () {
      expect(
        unexpectedMdnsTypes(
          declared: ['_hue._tcp'],
          announced: [
            '_hue._tcp.local.',
            '_http._tcp.local',
            '_acme-setup._tcp.local',
          ],
        ),
        ['_acme-setup._tcp'],
      );
    });
  });

  group('unexpectedSsdpTargets', () {
    test('drops rootdevice and per-unit uuid targets', () {
      expect(
        unexpectedSsdpTargets(
          declared: ['urn:Belkin:device:controllee:1'],
          answered: [
            'upnp:rootdevice',
            'uuid:Socket-1_0-221517K0101769',
            'urn:belkin:device:controllee:1',
            'urn:Belkin:service:insight:1',
          ],
        ),
        ['urn:belkin:service:insight:1'],
      );
    });

    test('a unit number is masked, so two TVs give one finding', () {
      expect(
        unexpectedSsdpTargets(
          declared: ['roku:ecp'],
          answered: ['acme:helper-1234567890', 'acme:helper-987654321'],
        ),
        ['acme:helper-<id>'],
      );
    });

    test('masking leaves ordinary targets alone', () {
      for (final target in [
        'urn:schemas-upnp-org:device:mediarenderer:1',
        'urn:belkin:device:controllee:1',
        'roku:ecp',
        'acme:facade-decade',
      ]) {
        expect(normalizeSsdpTarget(target), target);
      }
      expect(normalizeSsdpTarget('acme:hub-00a1b2c3d4e5'), 'acme:hub-<id>');
    });

    test('a serial, MAC or UUID in a target is masked whole', () {
      for (final (target, masked) in [
        ('urn:acme:device:sn12345678:1', 'urn:acme:device:<id>:1'),
        ('urn:acme:device:SN12AB3456:1', 'urn:acme:device:<id>:1'),
        ('aa:bb:cc:dd:ee:ff', '<id>'),
        ('acme:hub:AA-BB-CC-DD-EE-FF', 'acme:hub:<id>'),
        ('acme:hub_aabb.ccdd.eeff', 'acme:hub_<id>'),
        ('acme:plug-a1b2c3', 'acme:plug-<id>'),
        (
          'urn:acme:device:12345678-1234-1234-1234-123456789abc:1',
          'urn:acme:device:<id>:1',
        ),
        ('urn:acme:device:192.168.1.10:1', 'urn:acme:device:<id>:1'),
      ]) {
        expect(normalizeSsdpTarget(target), masked, reason: target);
      }
      // A model number is not a serial.
      for (final target in [
        'urn:acme:device:h5075:1',
        'urn:acme:device:energy2:1',
        'urn:schemas-upnp-org:device:wlandevice:1',
      ]) {
        expect(normalizeSsdpTarget(target), target);
      }
    });

    test(
      'a Roku TV with Netflix, Spotify and HomeKit has nothing to report',
      () {
        expect(
          unexpectedSsdpTargets(
            declared: ['roku:ecp'],
            answered: [
              'roku:ecp',
              'roku:rtvaccel-1234567890',
              'upnp:rootdevice',
              'urn:dial-multiscreen-org:service:dial:1',
              'urn:mdx-netflix-com:service:target:3',
              'urn:schemas-upnp-org:device:mdxdevice:1',
            ],
          ),
          isEmpty,
        );
        expect(
          unexpectedMdnsTypes(
            declared: ['_airplay._tcp'],
            announced: ['_airplay._tcp', '_hap._tcp', '_spotify-connect._tcp'],
          ),
          isEmpty,
        );
      },
    );
  });

  test('covers every row of the shared service type registry', () {
    final rows = File(
      'vendor/protocol-specs/registries/shared-service-types.tsv',
    ).readAsLinesSync().skip(1).where((line) => line.isNotEmpty);
    expect(rows, isNotEmpty);
    for (final row in rows) {
      final [type, kind, ...] = row.split('\t');
      switch (kind) {
        case 'mdns':
          expect(genericMdnsTypes, contains(normalizeServiceType(type)));
        case 'ssdp':
          expect(genericSsdpTargets, contains(normalizeSsdpTarget(type)));
        default:
          fail('unknown registry kind "$kind" for $type');
      }
    }
  });
}
