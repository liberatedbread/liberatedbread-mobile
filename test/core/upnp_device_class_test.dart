// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/core/upnp_device_class.dart';
import 'package:liberated_bread_mobile/models/network_device.dart';

void main() {
  group('UpnpDeviceClass.of', () {
    test('the most specific class a host announced wins', () {
      expect(
        UpnpDeviceClass.of(const [
          'upnp:rootdevice',
          'urn:schemas-upnp-org:device:MediaServer:1',
          'urn:schemas-upnp-org:device:InternetGatewayDevice:2',
        ]),
        UpnpDeviceClass.router,
      );
      expect(
        UpnpDeviceClass.of(const [
          'urn:schemas-upnp-org:service:WANIPConnection:1',
        ]),
        UpnpDeviceClass.router,
      );
      expect(
        UpnpDeviceClass.of(const [
          'upnp:rootdevice',
          'URN:schemas-upnp-org:device:MediaRenderer:1',
        ]),
        UpnpDeviceClass.mediaRenderer,
      );
      expect(
        UpnpDeviceClass.of(const [
          'urn:schemas-upnp-org:device:MediaRenderer:1',
          'urn:dial-multiscreen-org:device:dial:1',
        ]),
        UpnpDeviceClass.castTarget,
      );
      expect(
        UpnpDeviceClass.of(const ['urn:schemas-upnp-org:device:MediaServer:1']),
        UpnpDeviceClass.mediaServer,
      );
      expect(
        UpnpDeviceClass.of(const ['urn:schemas-upnp-org:device:Printer:1']),
        UpnpDeviceClass.printer,
      );
    });

    test('a bare root device or UUID is a UPnP device and no more', () {
      expect(
        UpnpDeviceClass.of(const ['upnp:rootdevice']),
        UpnpDeviceClass.generic,
      );
      expect(
        UpnpDeviceClass.of(const ['uuid:5f9ec1b3-ed59-1900-4530-0005cdaabbcc']),
        UpnpDeviceClass.generic,
      );
    });

    test('a vendor target outside the UPnP vocabulary is not classified', () {
      expect(UpnpDeviceClass.of(const ['roku:ecp']), isNull);
      expect(UpnpDeviceClass.of(const []), isNull);
    });
  });

  group('the UPnP UUID', () {
    test('comes out of a USN, without the search target', () {
      expect(
        upnpUdnFromUsn(
          'uuid:2f402f80-da50-11e1-9b23-001788102201::upnp:rootdevice',
        ),
        'uuid:2f402f80-da50-11e1-9b23-001788102201',
      );
      expect(upnpUdnFromUsn('uuid:Upnp-BasicDevice-1_0-001788aabbcc'), isNull);
      expect(upnpUdnFromUsn(null), isNull);
    });

    test('only a time-based UUID lends its node to the registry', () {
      NetworkDevice host(String? udn) => NetworkDevice(
        host: '192.168.1.1',
        name: '',
        ssdpUdn: udn,
        sources: const {NetworkDiscoverySource.ssdp},
        discoveredAt: DateTime(2026),
      );
      // Version 1: the node is the generating host's MAC by RFC 4122.
      expect(
        host('uuid:2f402f80-da50-11e1-9b23-001788102201').hardwareAddressHint,
        '00:17:88:10:22:01',
      );
      // Version 4 is random throughout; naming a company from it is a lie.
      expect(
        host('uuid:2f402f80-da50-41e1-9b23-001788102201').hardwareAddressHint,
        isNull,
      );
      // Version 1 with the multicast bit set: a random node, by the same RFC.
      expect(
        host('uuid:2f402f80-da50-11e1-9b23-011788102201').hardwareAddressHint,
        isNull,
      );
      expect(host(null).hardwareAddressHint, isNull);
    });

    test('an address the device published outright still wins', () {
      final device = NetworkDevice(
        host: '192.168.1.1',
        name: '',
        ssdpUdn: 'uuid:2f402f80-da50-11e1-9b23-001788102201',
        txt: const {'mac': 'AA:BB:CC:00:11:22'},
        sources: const {NetworkDiscoverySource.ssdp},
        discoveredAt: DateTime(2026),
      );
      expect(device.hardwareAddressHint, 'AA:BB:CC:00:11:22');
    });
  });
}
