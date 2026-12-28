// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// Pure parsing and coalescing rules from the network scanner, exercised without
// a socket. The transports themselves need a real network; these are the parts
// that get wrong answers silently, so they are the parts worth testing.

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/models/network_device.dart';
import 'package:liberated_bread_mobile/services/network_scan_service.dart';
import 'package:liberated_bread_mobile/services/spec_codec.dart'
    show UdpIdentityFieldDto;
import 'package:liberated_bread_mobile/services/real_network_scan_service.dart';

import '../fakes/fake_spec_codec.dart';

NetworkDevice _device({
  String host = '192.168.1.10',
  String name = '',
  String? hostname,
  int? port,
  List<String> serviceTypes = const [],
  List<String> ssdpTargets = const [],
  Map<String, String> txt = const {},
  String? server,
  NetworkDiscoverySource source = NetworkDiscoverySource.mdns,
}) => NetworkDevice(
  host: host,
  name: name,
  hostname: hostname,
  port: port,
  serviceTypes: serviceTypes,
  ssdpTargets: ssdpTargets,
  txt: txt,
  server: server,
  sources: {source},
  discoveredAt: DateTime(2026),
);

void main() {
  _catalogueProbeTests();
  group('parseSsdpHeaders', () {
    const response =
        'HTTP/1.1 200 OK\r\n'
        'CACHE-CONTROL: max-age=86400\r\n'
        'LOCATION: http://192.168.1.41:49153/setup.xml\r\n'
        'SERVER: Unspecified, UPnP/1.0, Unspecified\r\n'
        'ST: urn:Belkin:device:controllee:1\r\n'
        '\r\n';

    test('reads the headers a device actually sends', () {
      final headers = parseSsdpHeaders(response);
      expect(headers['location'], 'http://192.168.1.41:49153/setup.xml');
      expect(headers['st'], 'urn:Belkin:device:controllee:1');
      expect(headers['server'], 'Unspecified, UPnP/1.0, Unspecified');
    });

    test('the status line is not mistaken for a header', () {
      expect(
        parseSsdpHeaders(response).containsKey('http/1.1 200 ok'),
        isFalse,
      );
    });

    test('tolerates the casing and line endings shipped hardware uses', () {
      // Real SSDP stacks are famously sloppy here, and a strict parser would
      // silently drop real devices.
      final headers = parseSsdpHeaders(
        'HTTP/1.1 200 OK\nst:   urn:x:1  \r\nLoCaTiOn:http://a/b\r',
      );
      expect(headers['st'], 'urn:x:1');
      expect(headers['location'], 'http://a/b');
    });

    test('a header with an empty value is dropped', () {
      expect(parseSsdpHeaders('HTTP/1.1 200 OK\r\nST:\r\n')['st'], isNull);
    });
  });

  group('parseSsdpLocation', () {
    test('splits a location into host, port and description path', () {
      final parsed = parseSsdpLocation('http://192.168.1.41:49153/setup.xml');
      expect(parsed?.host, '192.168.1.41');
      expect(parsed?.port, 49153);
      expect(parsed?.path, '/setup.xml');
      // A Viera advertises its description under its own spelling.
      expect(
        parseSsdpLocation('http://192.168.1.41:55000/nrc/ddd.xml')?.path,
        '/nrc/ddd.xml',
      );
    });

    test('a location with no explicit port reports the scheme default', () {
      // `http://host/path` states port 80 the way URLs state it — by scheme.
      // Reporting null here made the control screen refuse to talk to a
      // device that advertised its port fine; only a scheme with no default
      // genuinely leaves the port unsaid.
      expect(parseSsdpLocation('http://192.168.1.41/setup.xml')?.port, 80);
      expect(parseSsdpLocation('foo://192.168.1.41/setup.xml')?.port, isNull);
    });

    test('unparseable locations yield nothing', () {
      expect(parseSsdpLocation(null), isNull);
      expect(parseSsdpLocation(''), isNull);
      expect(parseSsdpLocation('not a url'), isNull);
    });
  });

  group('parseTxtRecord', () {
    test('splits key=value entries and lowercases keys', () {
      final txt = parseTxtRecord([
        'bridgeid=001788FFFE1234AB',
        'ModelId=BSB002',
      ]);
      expect(txt['bridgeid'], '001788FFFE1234AB');
      expect(txt['modelid'], 'BSB002');
    });

    test('a value containing = survives intact', () {
      expect(parseTxtRecord(['data=a=b'])['data'], 'a=b');
    });

    test('a bare key is kept as a flag, not dropped', () {
      // Its presence is the signal.
      expect(parseTxtRecord(['secure']), {'secure': ''});
    });
  });

  group('addressFromTxt', () {
    test('reads the Snapmaker case: a self-reported ip= in the TXT', () {
      // The U1 advertises a PTR + TXT but never answers the A query for its own
      // hostname, so this TXT ip is the only address the scan can get.
      final txt = parseTxtRecord([
        'sn=SNAPMAKERSERIAL',
        'device_name=U1',
        'link_mode=lan',
        'ip=10.0.5.7',
      ]);
      expect(addressFromTxt(txt), '10.0.5.7');
    });

    test('accepts the alternate keys, preferring ip', () {
      expect(addressFromTxt({'address': '192.168.1.4'}), '192.168.1.4');
      expect(addressFromTxt({'ipv4': '192.168.1.5'}), '192.168.1.5');
      expect(
        addressFromTxt({'ip': '10.0.0.1', 'address': '10.0.0.2'}),
        '10.0.0.1',
      );
    });

    test('ignores a key that is named like an address but is not one', () {
      // `ipaddr=dhcp` is a mode word, not a literal — must not be used as a host.
      expect(addressFromTxt({'ipaddr': 'dhcp'}), isNull);
      expect(addressFromTxt({'ip': ''}), isNull);
    });

    test('returns null when the TXT carries no address', () {
      expect(addressFromTxt({'sn': 'X', 'device_name': 'U1'}), isNull);
      expect(addressFromTxt(const {}), isNull);
    });

    test('holds the TXT address to the self-reported-host rule (R-024)', () {
      // The TXT is the device's own claim, like a Roomba beacon's `ip` or an
      // SSDP LOCATION, and the scan emits a row AT that address: any IP
      // literal was taken, so one record could point a control screen at a
      // public host — and an IPv6 literal made the HTTP sender's
      // `Uri.parse('http://$host:$port')` throw a bare FormatException.
      expect(addressFromTxt({'ip': '203.0.113.7'}), isNull);
      expect(addressFromTxt({'ip': '8.8.8.8'}), isNull);
      expect(addressFromTxt({'ip': 'fe80::1'}), isNull);
      expect(addressFromTxt({'ipv4': '2001:db8::7'}), isNull);
      // A LAN address still comes through, in each private range.
      expect(addressFromTxt({'ip': '192.168.1.4'}), '192.168.1.4');
      expect(addressFromTxt({'ip': '172.16.0.9'}), '172.16.0.9');
      expect(addressFromTxt({'ip': '10.0.5.7'}), '10.0.5.7');
      // A refused key does not hide a usable one beside it.
      expect(
        addressFromTxt({'ip': '203.0.113.7', 'address': '10.0.0.2'}),
        '10.0.0.2',
      );
    });
  });

  group('service instance names', () {
    test('splits an instance into its name and type', () {
      const instance = 'Philips Hue - AB12CD._hue._tcp.local';
      expect(serviceTypeOf(instance), '_hue._tcp.local');
      expect(instanceNameOf(instance), 'Philips Hue - AB12CD');
    });

    test('a bare service type has no instance name', () {
      expect(serviceTypeOf('_hue._tcp.local'), '_hue._tcp.local');
      expect(instanceNameOf('_hue._tcp.local'), '');
    });

    test('handles udp service types too', () {
      expect(serviceTypeOf('Thing._coap._udp.local'), '_coap._udp.local');
    });
  });

  group('normalizeMdnsServiceType', () {
    test('strips the trailing dot a spec writes so it dedupes with the '
        'meta-query', () {
      // Specs declare `_snapmaker._tcp.local.`; the enumeration and the
      // `resolving` set carry `_snapmaker._tcp.local`. Without stripping the
      // dot a direct query would re-resolve a type the enumeration found.
      expect(
        normalizeMdnsServiceType('_snapmaker._tcp.local.'),
        '_snapmaker._tcp.local',
      );
      expect(normalizeMdnsServiceType('_hue._tcp.local'), '_hue._tcp.local');
      expect(
        normalizeMdnsServiceType('  _coap._udp.local.  '),
        '_coap._udp.local',
      );
    });

    test('drops anything not shaped like a DNS-SD service type', () {
      // A malformed catalogue entry must not become a junk PTR query.
      expect(normalizeMdnsServiceType(''), isNull);
      expect(normalizeMdnsServiceType('snapmaker'), isNull);
      expect(normalizeMdnsServiceType('_snapmaker.local'), isNull);
      expect(normalizeMdnsServiceType('http://x'), isNull);
    });
  });

  group('mDNS source-capture wire helpers', () {
    test(
      'mdnsPtrQuery encodes the name as length-prefixed labels + PTR/IN',
      () {
        final q = mdnsPtrQuery('_snapmaker._tcp.local')!;
        // Header: 12 bytes, qdcount 1.
        expect(q.sublist(0, 12), [0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0]);
        // Labels: <len>_snapmaker <len>_tcp <len>local <root>.
        expect(q[12], 10); // len("_snapmaker")
        expect(String.fromCharCodes(q.sublist(13, 23)), '_snapmaker');
        expect(q[23], 4); // len("_tcp")
        // Ends with the root label then QTYPE PTR (12) + QCLASS IN (1).
        expect(q.sublist(q.length - 5), [0, 0, 12, 0, 1]);
      },
    );

    test('mdnsPtrQuery refuses what it cannot put on the wire (R-031)', () {
      // The source-capture loop used to encode whatever string the catalogue
      // held, including the ones normalizeMdnsServiceType had already
      // rejected — so one typo in a spec broadcast a malformed question to
      // every device on the network, once per scan.
      expect(mdnsPtrQuery('not-a-service-type'), isNull);
      expect(mdnsPtrQuery(''), isNull);
      expect(mdnsPtrQuery('_snapmaker._sctp.local'), isNull);
      // A label past the DNS limit of 63 bytes, and a name past 255.
      expect(mdnsPtrQuery('_${'a' * 64}._tcp.local'), isNull);
      expect(
        mdnsPtrQuery(
          '_${'a' * 60}.${'b' * 60}.${'c' * 60}.${'d' * 60}._tcp.local',
        ),
        isNull,
      );
      // A trailing dot is still the same question.
      expect(mdnsPtrQuery('_snapmaker._tcp.local.'), isNotNull);
    });

    test('mdnsFirstLabelBytes returns the vendor label, or null when tiny', () {
      expect(
        String.fromCharCodes(mdnsFirstLabelBytes('_snapmaker._tcp.local')!),
        '_snapmaker',
      );
      // A 2-char label is too weak a discriminator.
      expect(mdnsFirstLabelBytes('_x._tcp.local'), isNull);
    });

    test('containsBytes finds a contiguous subsequence', () {
      // The wire carries `\x0a_snapmaker`, so the label bytes appear verbatim.
      final packet = [
        1,
        2,
        10,
        ...'_snapmaker'.codeUnits,
        4,
        ...'_tcp'.codeUnits,
      ];
      expect(containsBytes(packet, '_snapmaker'.codeUnits), isTrue);
      expect(containsBytes(packet, '_printer'.codeUnits), isFalse);
      expect(containsBytes(packet, const []), isFalse);
    });
  });

  group('parseUbiquitiDiscovery', () {
    test('reads hostname, platform and MAC from a real TLV reply', () {
      // Shape captured from an EdgeSwitch 10X: v1 header, then 0x0c platform,
      // 0x0b hostname, 0x01 MAC.
      final reply = <int>[
        0x01, 0x00, 0x00, 0x82, // version 1, cmd 0, length
        0x0c, 0x00, 0x06, ...'ES-10X'.codeUnits, // platform
        0x0b, 0x00, 0x11, ...'livingroom-switch'.codeUnits, // hostname (17)
        0x01, 0x00, 0x06, 0x74, 0xac, 0xb9, 0x01, 0x02, 0x03, // MAC
      ];
      final p = parseUbiquitiDiscovery(reply);
      expect(p.hostname, 'livingroom-switch');
      expect(p.platform, 'ES-10X');
      expect(p.mac, '74:ac:b9:01:02:03');
    });

    test('rejects a non-v1 datagram and a truncated one', () {
      expect(
        parseUbiquitiDiscovery(const [0x02, 0x00, 0x00, 0x00]).mac,
        isNull,
      );
      expect(parseUbiquitiDiscovery(const [0x01]).hostname, isNull);
    });

    test('ubiquitiPictogram maps the platform to a glyph token', () {
      expect(ubiquitiPictogram('UVC G4 Pro'), 'ip-camera');
      expect(ubiquitiPictogram('UVC G4 Doorbell'), 'video-doorbell');
      expect(ubiquitiPictogram('UNVR'), 'nvr');
      expect(ubiquitiPictogram('UNASPRO'), 'nas');
      expect(ubiquitiPictogram('ES-10X'), 'network-switch');
      expect(ubiquitiPictogram('UFP-UAP-B'), 'wifi-ap');
      expect(ubiquitiPictogram('U6-LR'), 'wifi-ap');
      expect(ubiquitiPictogram('UDM-Pro'), 'cloud-key');
      // Unknown platform falls back to the generic spec glyph.
      expect(ubiquitiPictogram('SomethingNew'), isNull);
      expect(ubiquitiPictogram(null), isNull);
    });
  });

  group('parseMndp (MikroTik)', () {
    test('reads identity, MAC and version from a real beacon', () {
      // Captured from a MikroTik switch: 4-byte header, then 0x0001 MAC,
      // 0x0005 Identity, 0x0007 Version. Types and lengths are 2 bytes BE.
      final beacon = <int>[
        0x00, 0x02, 0x6e, 0xb6, // header
        0x00, 0x01, 0x00, 0x06, 0x18, 0xfd, 0x74, 0xaa, 0xbb, 0xcc, // MAC
        0x00, 0x05, 0x00, 0x0e, ...'example-switch'.codeUnits, // identity
        0x00, 0x07, 0x00, 0x03, ...'7.9'.codeUnits, // version
      ];
      final p = parseMndp(beacon);
      expect(p.identity, 'example-switch');
      expect(p.mac, '18:fd:74:aa:bb:cc');
      expect(p.version, '7.9');
    });

    test('mikrotikPictogram picks switch vs router', () {
      expect(mikrotikPictogram(identity: 'core-switch'), 'network-switch');
      expect(mikrotikPictogram(board: 'CRS328-24P-4S+'), 'network-switch');
      expect(
        mikrotikPictogram(board: 'RB4011', identity: 'core-router'),
        'router',
      );
    });
  });

  group('mdnsPictogram', () {
    test('a legacy printer type (no _ipp) still resolves to printer', () {
      // A Brother DCP-7065DN advertises only _printer._tcp / _pdl-datastream,
      // never _ipp._tcp, so it fails the IPP spec match — the per-device
      // pictogram is what draws its glyph.
      expect(mdnsPictogram(['_printer._tcp.local']), 'printer');
      expect(mdnsPictogram(['_pdl-datastream._tcp.local.']), 'printer');
      expect(mdnsPictogram(['_ipp._tcp']), 'printer');
      expect(mdnsPictogram(['_ipps._tcp.local']), 'printer');
    });

    test('the trailing dot and .local suffix do not matter', () {
      expect(mdnsPictogram(['_PRINTER._TCP.LOCAL.']), 'printer');
    });

    test('a non-printer type resolves to nothing', () {
      expect(mdnsPictogram(['_http._tcp.local']), isNull);
      expect(mdnsPictogram(['_snapmaker._tcp.local']), isNull);
      expect(mdnsPictogram(const []), isNull);
    });

    test('a Dyson draws a tower only when its product type is one', () {
      String? dyson(String name) =>
          mdnsPictogram(['_dyson_mqtt._tcp.local'], instanceName: name);
      expect(dyson('475_F3H-US-ABC1234A'), 'tower-air-purifier');
      expect(dyson('438_F3H-US-ABC1234A'), 'tower-air-purifier');
      expect(dyson('438E_F3H-US-ABC1234A'), 'tower-air-purifier');
      // A desk fan, a Hot+Cool, and one whose name never arrived.
      expect(dyson('469_F3H-US-ABC1234A'), isNull);
      expect(dyson('455_PE6-US-ABC1234A'), isNull);
      expect(dyson(''), isNull);
      // The number means nothing on another vendor's service.
      expect(
        mdnsPictogram(['_http._tcp.local'], instanceName: '475_x'),
        isNull,
      );
    });

    test('a printer type anywhere in the list wins', () {
      expect(
        mdnsPictogram(['_http._tcp.local', '_pdl-datastream._tcp.local']),
        'printer',
      );
    });
  });

  group('parseWizReply', () {
    test('reads mac / module / firmware from a getSystemConfig reply', () {
      const reply =
          '{"method":"getSystemConfig","id":1,"result":'
          '{"mac":"a8bb50123456","moduleName":"ESP01_SHRGB1C_31",'
          '"fwVersion":"1.25.0"}}';
      final p = parseWizReply(reply.codeUnits)!;
      expect(p.mac, 'a8bb50123456');
      expect(p.moduleName, 'ESP01_SHRGB1C_31');
      expect(p.fwVersion, '1.25.0');
    });

    test('our own probe (method, no result) and non-Wiz JSON are rejected', () {
      expect(
        parseWizReply('{"method":"getSystemConfig","params":{}}'.codeUnits),
        isNull,
      );
      expect(parseWizReply('{"foo":"bar"}'.codeUnits), isNull);
      expect(parseWizReply('not json'.codeUnits), isNull);
    });
  });

  group('parseYeelight', () {
    test('reads id / model / name / location from an M-SEARCH reply', () {
      const reply =
          'HTTP/1.1 200 OK\r\n'
          'Location: yeelight://192.168.1.55:55443\r\n'
          'id: 0x0000000012345678\r\n'
          'model: color\r\n'
          'name: Bedroom\r\n';
      final p = parseYeelight(reply)!;
      expect(p.id, '0x0000000012345678');
      expect(p.model, 'color');
      expect(p.name, 'Bedroom');
      expect(p.location, 'yeelight://192.168.1.55:55443');
      expect(p.support, isNull);
    });

    test('carries the method list a cube is told from a bulb by', () {
      final p = parseYeelight(
        'HTTP/1.1 200 OK\r\n'
        'Location: yeelight://192.168.1.55:55443\r\n'
        'id: 0x01\r\n'
        'support: get_prop set_power set_segment_rgb update_leds\r\n',
      )!;
      expect(p.support, contains('set_segment_rgb'));
    });

    test(
      'a payload with neither id nor a yeelight:// location is rejected',
      () {
        expect(parseYeelight('HTTP/1.1 200 OK\r\nServer: x\r\n'), isNull);
      },
    );
  });

  group('parseGoveeReply', () {
    test('reads device / sku / ip from a scan reply', () {
      const reply =
          '{"msg":{"cmd":"scan","data":{"ip":"192.168.1.66",'
          '"device":"AA:BB:CC:DD:EE:FF","sku":"H6159"}}}';
      final p = parseGoveeReply(reply.codeUnits)!;
      expect(p.device, 'AA:BB:CC:DD:EE:FF');
      expect(p.sku, 'H6159');
      expect(p.ip, '192.168.1.66');
    });

    test('the wrong cmd, or no device, is rejected', () {
      expect(
        parseGoveeReply('{"msg":{"cmd":"turn","data":{}}}'.codeUnits),
        isNull,
      );
      expect(
        parseGoveeReply('{"msg":{"cmd":"scan","data":{}}}'.codeUnits),
        isNull,
      );
    });
  });

  group('parseIrobotReply', () {
    test('reads hostname / robotname / blid from a Roomba reply', () {
      const reply =
          '{"ver":"3","hostname":"Roomba-3117C012345678AB",'
          '"robotname":"Living Room","ip":"192.168.1.77",'
          '"mac":"80:91:33:AA:BB:CC","sku":"R980020"}';
      final p = parseIrobotReply(reply.codeUnits)!;
      expect(p.hostname, 'Roomba-3117C012345678AB');
      expect(p.robotname, 'Living Room');
      expect(p.blid, '3117C012345678AB');
      expect(p.sku, 'R980020');
      expect(p.mac, '80:91:33:AA:BB:CC');
    });

    test('a binary MNDP beacon on the same :5678 socket is not an iRobot', () {
      // The guard that lets MNDP and iRobot share the port: the MikroTik beacon
      // bytes are not JSON, so they parse to null here (and to a device via
      // parseMndp).
      final beacon = <int>[
        0x00, 0x02, 0x6e, 0xb6, //
        0x00, 0x05, 0x00, 0x04, ...'core'.codeUnits,
      ];
      expect(parseIrobotReply(beacon), isNull);
      expect(parseIrobotReply('{"hostname":"NotARobot"}'.codeUnits), isNull);
    });
  });

  group('parseKnxSearchResponse', () {
    test('reads name / individual address / serial / mac from a DIB', () {
      final packet = <int>[
        0x06, 0x10, 0x02, 0x02, 0x00, 0x44, // header (SEARCH_RESPONSE, len 68)
        0x08, 0x01, 0xc0, 0xa8, 0x01, 0x58, 0x0e, 0x57, // HPAI
        0x36, 0x01, 0x02, 0x00, // DIB len 54, device-info, TP1, status
        0x11, 0x0a, // individual address 1.1.10
        0x00, 0x01, // project installation id
        0x00, 0x11, 0x22, 0x33, 0x44, 0x55, // serial
        0xe0, 0x00, 0x17, 0x0c, // multicast address
        0x00, 0x05, 0x26, 0xaa, 0xbb, 0xcc, // MAC
        ...'KNX IP Router'.codeUnits,
        ...List<int>.filled(30 - 'KNX IP Router'.length, 0), // name padding
      ];
      final p = parseKnxSearchResponse(packet)!;
      expect(p.name, 'KNX IP Router');
      expect(p.individualAddress, '1.1.10');
      expect(p.serial, '001122334455');
      expect(p.mac, '00:05:26:aa:bb:cc');
    });

    test('a non-SEARCH_RESPONSE or too-short datagram is rejected', () {
      expect(parseKnxSearchResponse(List<int>.filled(68, 0)), isNull);
      expect(parseKnxSearchResponse([0x06, 0x10, 0x02, 0x06]), isNull);
    });
  });

  group('NetworkScanCoalescer', () {
    test('a first sighting is emitted', () {
      final coalescer = NetworkScanCoalescer();
      expect(coalescer.next(_device()), isNotNull);
      expect(coalescer.deviceCount, 1);
    });

    test('an identical re-announcement is suppressed', () {
      // mDNS devices re-announce constantly; forwarding each would make the
      // list flicker and re-run matching for nothing.
      final coalescer = NetworkScanCoalescer();
      coalescer.next(_device(serviceTypes: const ['_hue._tcp.local']));
      expect(
        coalescer.next(_device(serviceTypes: const ['_hue._tcp.local'])),
        isNull,
      );
    });

    test('the same host on two transports becomes one merged device', () {
      // A bridge answering both mDNS and SSDP is one device, and the union of
      // what both said is better evidence than either alone.
      final coalescer = NetworkScanCoalescer();
      coalescer.next(
        _device(name: 'Hue', serviceTypes: const ['_hue._tcp.local']),
      );
      final merged = coalescer.next(
        _device(
          ssdpTargets: const ['urn:schemas-upnp-org:device:Basic:1'],
          port: 80,
          source: NetworkDiscoverySource.ssdp,
        ),
      );

      expect(coalescer.deviceCount, 1);
      expect(merged, isNotNull);
      expect(merged!.name, 'Hue', reason: 'a known name must not be lost');
      expect(merged.serviceTypes, ['_hue._tcp.local']);
      expect(merged.ssdpTargets, ['urn:schemas-upnp-org:device:Basic:1']);
      expect(merged.port, 80);
      expect(merged.sources, {
        NetworkDiscoverySource.mdns,
        NetworkDiscoverySource.ssdp,
      });
    });

    test('a second transport re-emits even when it adds no identifier', () {
      // The row's transport label comes from `sources`, so a device already
      // known over mDNS that answers SSDP has to redraw — even when the reply
      // carries no ST/NT and therefore adds no search target. The merge was
      // always stored correctly; it was the "nothing changed" verdict that
      // left the row reading "mDNS" for the rest of the scan.
      final coalescer = NetworkScanCoalescer();
      coalescer.next(_device(serviceTypes: const ['_hue._tcp.local']));
      final updated = coalescer.next(
        _device(
          serviceTypes: const ['_hue._tcp.local'],
          server: 'Unspecified, UPnP/1.0, Unspecified',
          source: NetworkDiscoverySource.ssdp,
        ),
      );

      expect(
        updated,
        isNotNull,
        reason: 'gaining a transport is a visible change',
      );
      expect(updated!.sources, {
        NetworkDiscoverySource.mdns,
        NetworkDiscoverySource.ssdp,
      });
      expect(updated.server, 'Unspecified, UPnP/1.0, Unspecified');
    });

    test('a newly-learned service type re-emits', () {
      final coalescer = NetworkScanCoalescer();
      coalescer.next(_device(serviceTypes: const ['_hue._tcp.local']));
      final updated = coalescer.next(
        _device(serviceTypes: const ['_hap._tcp.local']),
      );
      expect(updated!.serviceTypes, hasLength(2));
    });

    test('different hosts are tracked separately', () {
      final coalescer = NetworkScanCoalescer();
      coalescer.next(_device(host: '192.168.1.10'));
      coalescer.next(_device(host: '192.168.1.11'));
      expect(coalescer.deviceCount, 2);
    });
  });

  group('NetworkDevice', () {
    test(
      'displayName prefers the name, then the hostname, then the address',
      () {
        expect(_device(name: 'Hue', hostname: 'a.local').displayName, 'Hue');
        // The .local suffix is on every hostname and carries no information.
        expect(
          _device(hostname: 'Lutron-083e.local').displayName,
          'Lutron-083e',
        );
        expect(
          _device(hostname: 'Lutron-083e.local.').displayName,
          'Lutron-083e',
        );
        expect(_device(host: '192.168.1.10').displayName, '192.168.1.10');
      },
    );

    test('finds a MAC published in a TXT record', () {
      // The one thing on the network side the IEEE registry can name -- and
      // unlike the IP, it does not move.
      expect(
        _device(txt: const {'macaddr': 'b8:94:d9:aa:bb:cc'}).advertisedMac,
        'B8:94:D9:AA:BB:CC',
      );
      // A Hue bridgeid is an EUI-64: the address with FFFE spliced in. Naively
      // truncating to twelve digits would give 00:17:88:FF:FE:12, which is not
      // an address at all and resolves to nothing.
      expect(
        _device(txt: const {'bridgeid': '001788FFFE1234AB'}).advertisedMac,
        '00:17:88:12:34:AB',
      );
    });

    test('reports no MAC when the TXT record holds none', () {
      expect(_device().advertisedMac, isNull);
      expect(_device(txt: const {'mac': 'nonsense'}).advertisedMac, isNull);
      // 16 hex digits without FFFE in the middle is some other identifier.
      expect(
        _device(txt: const {'bridgeid': '0017881234567890'}).advertisedMac,
        isNull,
      );
    });
  });

  group('scanFailureFor', () {
    // The rule that decides what an empty scan means.
    test('a transport that heard something means nothing is wrong', () {
      // Anything but a `denied` alongside `heard` — traffic reached us, so
      // nothing is filtering it.
      for (final other in [
        TransportOutcome.heard,
        TransportOutcome.silent,
        TransportOutcome.failed,
        TransportOutcome.skipped,
      ]) {
        expect(
          scanFailureFor(
            outcomes: [TransportOutcome.heard, other],
            isApplePlatform: true,
          ),
          isNull,
          reason: 'traffic reached us, so nothing is filtering it',
        );
      }
    });

    test('an observed EHOSTUNREACH is a denial, and wins outright', () {
      // A transport that actually saw the OS refuse to send is proof, not a
      // guess: it points at Settings even when another transport failed for a
      // different reason (F-001).
      for (final other in TransportOutcome.values) {
        expect(
          scanFailureFor(
            outcomes: [TransportOutcome.denied, other],
            isApplePlatform: true,
          ),
          isA<LocalNetworkDeniedException>(),
          reason: 'the observed denial is not inferred from silence',
        );
      }
    });

    test('every probing transport failing is unavailable, everywhere', () {
      for (final apple in [true, false]) {
        expect(
          scanFailureFor(
            outcomes: const [TransportOutcome.failed, TransportOutcome.failed],
            isApplePlatform: apple,
          ),
          isA<NetworkUnavailableException>(),
          reason:
              'no interface and no multicast route is not a permission '
              'question, it is a missing network',
        );
        // Skipped transports do not count against the "all failed" test, so a
        // listen-only transport that could not bind cannot hide the fact that
        // every transport that actually tried failed (R-023).
        expect(
          scanFailureFor(
            outcomes: const [TransportOutcome.failed, TransportOutcome.skipped],
            isApplePlatform: apple,
          ),
          isA<NetworkUnavailableException>(),
          reason: 'the only transport that probed failed to send at all',
        );
      }
    });

    test('a scan where nothing probed is not a failure', () {
      // Everything was skipped (no codec, no service types, refused binds):
      // there is no evidence either way, so no error — not "unavailable".
      for (final apple in [true, false]) {
        expect(
          scanFailureFor(
            outcomes: const [
              TransportOutcome.skipped,
              TransportOutcome.skipped,
            ],
            isApplePlatform: apple,
          ),
          isNull,
        );
      }
    });

    test('total silence on Apple offers the local-network permission', () {
      expect(
        scanFailureFor(
          outcomes: const [TransportOutcome.silent, TransportOutcome.silent],
          isApplePlatform: true,
        ),
        isA<LocalNetworkDeniedException>(),
      );
      // One heard nothing, one never started, one had nothing to do: still
      // silence, still the same advice.
      expect(
        scanFailureFor(
          outcomes: const [
            TransportOutcome.silent,
            TransportOutcome.failed,
            TransportOutcome.skipped,
          ],
          isApplePlatform: true,
        ),
        isA<LocalNetworkDeniedException>(),
      );
    });

    test('total silence elsewhere is just an empty network', () {
      // Android reaches this state legitimately -- it takes a multicast lock
      // rather than inferring a permission problem after the fact -- and a
      // desktop on a quiet LAN reaches it honestly. Neither should be told to
      // go change a setting that does not exist.
      expect(
        scanFailureFor(
          outcomes: const [TransportOutcome.silent, TransportOutcome.silent],
          isApplePlatform: false,
        ),
        isNull,
      );
    });
  });

  group('isLocalNetworkDenied', () {
    SocketException withErrno(int code) =>
        SocketException('Send failed', osError: OSError('', code));

    test('EHOSTUNREACH (errno 65) on Apple is the local-network gate', () {
      expect(withErrno(65), predicate<Object>((e) => e is SocketException));
      expect(
        isLocalNetworkDenied(withErrno(65), isApplePlatform: true),
        isTrue,
      );
    });

    test('errno 65 is only the gate on Apple', () {
      // 65 is ENOPKG on Linux, and no other platform has this permission.
      expect(
        isLocalNetworkDenied(withErrno(65), isApplePlatform: false),
        isFalse,
      );
    });

    test('a no-network error (ENETUNREACH, 51) is not a denial', () {
      // Airplane mode is a missing network, not a blocked permission — it must
      // read as unavailable, not as "check Settings" (R-023).
      expect(
        isLocalNetworkDenied(withErrno(51), isApplePlatform: true),
        isFalse,
      );
    });

    test('a non-socket error is never a denial', () {
      expect(
        isLocalNetworkDenied(StateError('boom'), isApplePlatform: true),
        isFalse,
      );
    });
  });

  group('trustedSelfReportedHost', () {
    test('accepts a private LAN IPv4 literal', () {
      expect(
        trustedSelfReportedHost('192.168.1.9', '192.168.1.50'),
        '192.168.1.9',
      );
      expect(trustedSelfReportedHost('10.0.0.9', '10.0.0.1'), '10.0.0.9');
    });

    test('rejects an off-LAN (public) address and a hostname', () {
      // The attack: a beacon claims a control host the app can be steered to.
      expect(trustedSelfReportedHost('8.8.8.8', '192.168.1.50'), isNull);
      expect(
        trustedSelfReportedHost('evil.example.net', '192.168.1.50'),
        isNull,
      );
    });

    test('rejects an empty or null value', () {
      expect(trustedSelfReportedHost('', '192.168.1.50'), isNull);
      expect(trustedSelfReportedHost(null, '192.168.1.50'), isNull);
    });

    test('requireLan: false (SSDP) accepts any IP literal, rejects a name', () {
      // A UPnP LOCATION may legitimately be any IP literal, so the SSDP path
      // does not demand an RFC1918 range — but a hostname is still refused, so
      // it cannot be re-pointed off the segment through DNS (R-024).
      expect(
        trustedSelfReportedHost(
          '203.0.113.7',
          '203.0.113.7',
          requireLan: false,
        ),
        '203.0.113.7',
      );
      expect(
        trustedSelfReportedHost(
          'device.example.net',
          '192.168.1.50',
          requireLan: false,
        ),
        isNull,
      );
    });
  });

  group('parseMdnsResponse (reflector guard, R-026)', () {
    // A minimal DNS message builder: header + one question + the given RRs.
    List<int> message({
      required bool response,
      required List<({String name, int type})> records,
    }) {
      final b = BytesBuilder();
      void name(String n) {
        for (final label in n.split('.')) {
          if (label.isEmpty) continue;
          final bytes = utf8.encode(label);
          b.addByte(bytes.length);
          b.add(bytes);
        }
        b.addByte(0);
      }

      final an = records.length;
      b.add([
        0, 0, // id
        response ? 0x84 : 0x00, 0x00, // flags (QR set for a response)
        0, 0, // qdcount 0
        (an >> 8) & 0xff, an & 0xff, // ancount
        0, 0, 0, 0, // ns/ar
      ]);
      for (final r in records) {
        name(r.name);
        b.add([
          (r.type >> 8) & 0xff, r.type & 0xff, // TYPE
          0x00, 0x01, // CLASS IN
          0, 0, 0, 0, // TTL
          0x00, 0x00, // RDLENGTH 0 (rdata omitted; owner+type is all we read)
        ]);
      }
      return b.toBytes();
    }

    test('a query is never parsed into a summary', () {
      final query = message(
        response: false,
        records: const [(name: '_snapmaker._tcp.local', type: 12)],
      );
      expect(parseMdnsResponse(query), isNull);
    });

    test('reads owner names and flags an A record', () {
      final resp = message(
        response: true,
        records: const [
          (name: 'hue._hue._tcp.local', type: 33), // SRV
          (name: 'hue.local', type: 1), // A
        ],
      );
      final summary = parseMdnsResponse(resp)!;
      expect(summary.hasAddressRecord, isTrue);
      expect(summary.ownerNames, contains('hue._hue._tcp.local'));
    });

    test(
      'a PTR/SRV-only response (no A) is the source-capture rescue case',
      () {
        // Exactly the Snapmaker U1: it answers for its type but publishes no
        // address, so the source-capture backstop is allowed to mint it.
        final resp = message(
          response: true,
          records: const [
            (name: '_snaptxt._tcp.local', type: 12), // PTR
            (name: 'snap._snaptxt._tcp.local', type: 33), // SRV
          ],
        );
        final summary = parseMdnsResponse(resp)!;
        expect(summary.hasAddressRecord, isFalse);
        expect(
          summary.ownerNames.any((n) => n.endsWith('_snaptxt._tcp.local')),
          isTrue,
        );
      },
    );
  });

  group('LIFX discovery', () {
    test('the probe is a tagged-broadcast GetService, byte for byte', () {
      final probe = lifxGetServiceProbe();
      // These exact bytes are what crate::protocol::lifx::get_service(0) builds;
      // a Rust test pins the same values, so the two builders cannot drift.
      expect(probe.length, 36);
      expect(probe.sublist(0, 2), [36, 0], reason: 'size');
      expect(probe.sublist(2, 4), [
        0x00,
        0x34,
      ], reason: 'protocol|addressable|tagged');
      expect(probe.sublist(4, 8), [
        0x47,
        0x52,
        0x42,
        0x4C,
      ], reason: 'source LBRG');
      expect(probe[22], 0x01, reason: 'res_required');
      expect(probe.sublist(32, 34), [2, 0], reason: 'GetService type');
    });

    test('a StateService reply yields the device MAC', () {
      final reply = Uint8List(41);
      // Header target (offset 8) carries the 6-byte MAC.
      reply.setRange(8, 14, const [0xd0, 0x73, 0xd5, 0xaa, 0xbb, 0xcc]);
      reply[32] = 3; // StateService
      expect(lifxStateServiceMac(reply), 'd0:73:d5:aa:bb:cc');
    });

    test('a non-StateService or short datagram yields nothing', () {
      final other = Uint8List(41)
        ..[32] = 107; // a light State, not StateService
      expect(lifxStateServiceMac(other), isNull);
      expect(lifxStateServiceMac(const [1, 2, 3]), isNull);
    });
  });

  group('Roomba announcements', () {
    final codec = FakeSpecCodec();

    Datagram datagram(String json, {String from = '192.168.1.103'}) => Datagram(
      Uint8List.fromList(utf8.encode(json)),
      InternetAddress(from),
      5678,
    );

    test('becomes a device keyed by the BLID it announced', () async {
      final device = await roombaDeviceFrom(
        datagram(
          '{"ver":"3","hostname":"Roomba-3193C60472324700",'
          '"robotname":"Dorita","ip":"192.168.1.103",'
          '"mac":"12:12:12:12:12:12","sw":"v2.4.16-126",'
          '"sku":"R980020","proto":"mqtt"}',
        ),
        codec,
      );

      expect(device, isNotNull);
      expect(device!.name, 'Dorita', reason: "the owner's name for it");
      expect(device.host, '192.168.1.103');
      expect(device.port, 8883);
      expect(device.answeredLanProtocols, ['irobot-mqtt']);
      // The identity everything else keys on. Without it the credential store
      // has nothing to file a password under.
      expect(device.txt['blid'], '3193C60472324700');
      expect(device.txt['sku'], 'R980020');
      expect(device.txt['sw'], 'v2.4.16-126');
      expect(device.sources, {NetworkDiscoverySource.lanProbe});
    });

    /// The probe is a broadcast: it reaches printers, TVs and everything else
    /// on the segment. Reporting those as robots would fill the scan list with
    /// things that cannot be adopted.
    test('ignores everything that is not a robot', () async {
      for (final payload in [
        '{"hostname":"printer-4f2a"}',
        '{"hostname":"Roomba-"}', // the prefix, but no identity to key on
        'not json',
        '[]',
      ]) {
        expect(
          await roombaDeviceFrom(datagram(payload), codec),
          isNull,
          reason: payload,
        );
      }
    });

    /// A scan list row with no label is unusable, so the name falls back
    /// rather than ever being empty.
    test('falls back through model to BLID for a nameless robot', () async {
      final unnamed = await roombaDeviceFrom(
        datagram('{"hostname":"Roomba-ABC123","sku":"R980020"}'),
        codec,
      );
      expect(unnamed!.name, 'R980020');

      final bare = await roombaDeviceFrom(
        datagram('{"hostname":"iRobot-ABC123"}'),
        codec,
      );
      expect(bare!.name, 'ABC123');
    });

    /// The robot knows where it is; the datagram only knows where it came
    /// from. They agree in practice, and when they do not the robot wins.
    test(
      'prefers the announced address, and falls back to the sender',
      () async {
        final relayed = await roombaDeviceFrom(
          datagram(
            '{"hostname":"Roomba-ABC123","ip":"10.0.0.9"}',
            from: '192.168.1.50',
          ),
          codec,
        );
        expect(relayed!.host, '10.0.0.9');

        final silent = await roombaDeviceFrom(
          datagram('{"hostname":"Roomba-ABC123"}', from: '192.168.1.50'),
          codec,
        );
        expect(silent!.host, '192.168.1.50');

        // A hostile or garbage `ip` — off-LAN or not an address — is rejected
        // and the datagram source is used instead, so the app cannot be steered
        // to open its MQTT/TLS session (carrying the stored password) at an
        // arbitrary host (R-024).
        final spoofed = await roombaDeviceFrom(
          datagram(
            '{"hostname":"Roomba-ABC123","ip":"8.8.8.8"}',
            from: '192.168.1.50',
          ),
          codec,
        );
        expect(spoofed!.host, '192.168.1.50');
      },
    );
  });
}

void _catalogueProbeTests() {
  // The reply reader the catalogue-driven transport runs in place of a
  // hand-written parser per vendor. What it must get right is not the happy
  // path — it is refusing to read a field it cannot read, because a value it
  // invents becomes the identity a device is remembered by.
  group('readUdpIdentityFields', () {
    UdpIdentityFieldDto field(String dialect, String path, String name) =>
        UdpIdentityFieldDto(dialect: dialect, path: path, name: name);

    test('reads the CSV columns a Milight bridge answers with', () {
      // Hardware-verified in the spec: `ip,mac,module`, one ASCII line.
      const reply = '192.0.2.194,34EAE7AABBCC,HF-LPB130';
      final read = readUdpIdentityFields(utf8.encode(reply), [
        field('csv', '1', 'mac'),
        field('csv', '2', 'module'),
      ]);

      expect(read, {'mac': '34EAE7AABBCC', 'module': 'HF-LPB130'});
    });

    test('field:N reads what the Rust core split, by index', () {
      final read = readUdpIdentityFields(
        utf8.encode('(Fan;DEVICE;ID;20:F8:5E:AA:BB:CC;FAN,HAIKU,SENSEME)'),
        [field('field', '3', 'mac'), field('field', '0', '0')],
        delimitedFields: const [
          'Fan',
          'DEVICE',
          'ID',
          '20:F8:5E:AA:BB:CC',
          'FAN,HAIKU,SENSEME',
        ],
      );
      expect(read, {'mac': '20:F8:5E:AA:BB:CC', '0': 'Fan'});
    });

    test('popled:<name> reads what the Rust core read from the frame', () {
      // A LOY SPACE panel answers in a binary frame; the core reads it and
      // this only picks the named fields out of that reading.
      final fields = [
        field('popled', 'id_dev', 'id_dev'),
        field('popled', 'name', 'name'),
      ];
      expect(
        readUdpIdentityFields(
          const [0xAA, 0x55],
          fields,
          popledFields: const {'id_dev': '525C110340', 'name': '525C110340'},
        ),
        {'id_dev': '525C110340', 'name': '525C110340'},
      );
      expect(
        readUdpIdentityFields(const [0xAA, 0x55], fields),
        isEmpty,
        reason: 'a reply the core named nothing in is no device',
      );
    });

    test('binary:<name> reads what the Rust core read from the struct', () {
      final fields = [field('binary', 'serial', 'serial')];
      expect(
        readUdpIdentityFields(
          const [0x55, 0x52],
          fields,
          binaryFields: const {'serial': 'GMG10001', 'other': 'x'},
        ),
        {'serial': 'GMG10001'},
      );
      expect(readUdpIdentityFields(const [0x55, 0x52], fields), isEmpty);
    });

    test('field:N reads nothing from a reply of no such shape', () {
      // The rule a stray datagram on a vendor port is dropped by: it identified
      // nothing, so it does not become a row.
      expect(
        readUdpIdentityFields(utf8.encode('<ALL;DEVICE;ID;GET>'), [
          field('field', '3', 'mac'),
        ]),
        isEmpty,
      );
      expect(
        readUdpIdentityFields(
          utf8.encode('(a;b)'),
          [field('field', '3', 'mac'), field('field', 'x', 'y')],
          delimitedFields: const ['a', 'b'],
        ),
        isEmpty,
        reason: 'past the end, and not an index',
      );
    });

    test('a column the reply does not have reads nothing, not empty', () {
      // The v1-v5 bridges answer `ip,mac,` with the name field empty, and a
      // column past the end is a different thing again. Neither may become a
      // key with a blank value: `txt` is what the row is drawn from.
      final read = readUdpIdentityFields(utf8.encode('192.0.2.194,AABBCC,'), [
        field('csv', '2', 'module'),
        field('csv', '7', 'nothing'),
      ]);

      expect(read, isEmpty);
    });

    test('reads a dotted JSON path', () {
      final read = readUdpIdentityFields(
        utf8.encode('{"result":{"mac":"a1b2c3","fw":42,"on":true}}'),
        [
          field('json', 'result.mac', 'mac'),
          field('json', 'result.fw', 'fw'),
          field('json', 'result.on', 'on'),
          field('json', 'result.missing', 'missing'),
          field('json', 'result.mac.deeper', 'deeper'),
        ],
      );

      expect(read, {'mac': 'a1b2c3', 'fw': '42', 'on': 'true'});
    });

    test('reads XML attributes from a BiSecur discovery reply', () {
      const reply =
          '<LogicBox swVersion="2.5.0" hwVersion="1.0.0" '
          'mac="54:10:EC:00:00:01" protocol="MCP V3.0"/>';
      final read = readUdpIdentityFields(utf8.encode(reply), [
        field('xml', 'mac', 'mac'),
        field('xml', 'protocol', 'protocol'),
        field('xml', 'missing', 'missing'),
      ]);

      expect(read, {'mac': '54:10:EC:00:00:01', 'protocol': 'MCP V3.0'});
    });

    test('a JSON reply is not mistaken for an XML identity', () {
      final read = readUdpIdentityFields(
        utf8.encode('{"msg":{"cmd":"scan","data":{"device":"a1b2c3"}}}'),
        [field('xml', 'mac', 'mac')],
      );

      expect(read, isEmpty);
    });

    test('a malformed XML reply reads nothing rather than throwing', () {
      // XmlDocument.parse validates nesting, and a mismatched or unclosed tag
      // throws XmlTagException — a sibling of XmlParserException, not a
      // subclass. One escaping here ends the catalogue receive loop, and
      // every reply after it, for the rest of the scan. Any host on the LAN
      // can send one, and a truncated reply is one by accident.
      for (final reply in const [
        '<a></b>',
        '<LogicBox mac="x">',
        '<LogicBox mac="x"',
        '<LogicBox mac="x"><',
        '',
        '   ',
      ]) {
        expect(
          readUdpIdentityFields(utf8.encode(reply), [
            field('xml', 'mac', 'mac'),
          ]),
          isEmpty,
          reason: reply,
        );
      }
    });

    test('an undeclared namespace prefix does not throw', () {
      // package:xml 7's XmlDocument.parse resolves namespaces without
      // validating them, so this reads as the element it names. Were that
      // to change, XmlNamespaceException is a FormatException too, and the
      // reader must still answer rather than throw.
      expect(
        () => readUdpIdentityFields(utf8.encode('<p:LogicBox mac="x"/>'), [
          field('xml', 'mac', 'mac'),
        ]),
        returnsNormally,
      );
    });

    test(
      'a TLV field reads nothing — the tag numbering is not in the spec',
      () {
        // Deliberate: Synology and the UniFi gear declare `tlv:` sources, and
        // the tag→field mapping is prose. Reading a MAC out of the wrong offset
        // would be worse than not finding the device (SPECS_TO_FIX.md S-22).
        final read = readUdpIdentityFields(
          const [1, 6, 0xAA, 0xBB],
          [field('tlv', 'mac', 'mac')],
        );

        expect(read, isEmpty);
      },
    );

    test('a binary reply does not parse as text', () {
      // 0xFF is not valid UTF-8. The reader must say "nothing here" rather
      // than decode it lossily and hand back replacement characters, which
      // would read as a perfectly good identity.
      final read = readUdpIdentityFields(
        const [0xFF, 0xFE, 0xFF],
        [field('payload', '', 'raw'), field('csv', '0', 'first')],
      );

      expect(read, isEmpty);
    });

    test('no fields declared reads nothing', () {
      expect(readUdpIdentityFields(utf8.encode('anything'), const []), isEmpty);
    });
  });
}
