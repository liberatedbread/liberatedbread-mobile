// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// How a device found over SSDP gets its name. The reply carries none, so a
// Roku whose AirPlay announcement went unheard was listed as an IP address;
// its spec says the name is one GET away.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/models/network_device.dart';
import 'package:liberated_bread_mobile/services/multicast_lock.dart';
import 'package:liberated_bread_mobile/services/network_name_cache.dart';
import 'package:liberated_bread_mobile/services/real_network_scan_service.dart';
import 'package:liberated_bread_mobile/services/spec_codec.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../fakes/fake_datagram_socket.dart';

const _host = '192.0.2.7';
const _usn = 'uuid:roku:ecp:X00100000001';
const _info =
    '<?xml version="1.0" encoding="UTF-8" ?>\n<device-info>'
    '<serial-number>X00100000001</serial-number>'
    '<user-device-name>Living Room TV</user-device-name></device-info>';

const _rokuQuery = SsdpNameQueryDto(
  searchTargets: ['roku:ecp'],
  path: '/query/device-info',
  defaultPort: 8060,
  advertisedPortUnreliable: true,
  namePath: ['device-info', 'user-device-name'],
);

/// Scan a network with one Roku on it and return its last row.
Future<NetworkDevice> _scan({
  required DeviceDocumentFetcher fetch,
  String location = 'http://$_host:7250/',
  SsdpNameQueryDto query = _rokuQuery,
  NetworkNameCache? cache,
}) async {
  final service = RealNetworkScanService(
    multicastLock: MulticastLock(isSupported: false),
    interfaceLister:
        ({
          bool includeLoopback = false,
          bool includeLinkLocal = false,
          InternetAddressType type = InternetAddressType.any,
        }) async => [],
    nameQuerySource: () async => [query],
    documentFetcher: fetch,
    nameCache: cache,
    isApplePlatform: false,
    binder:
        (
          dynamic host,
          int port, {
          bool reuseAddress = true,
          bool reusePort = false,
          int ttl = 1,
        }) async => FakeDatagramSocket(port: port)
          ..onSend = (socket, datagram) {
            if (datagram.port != 1900) return;
            if (!utf8.decode(datagram.data).contains('ST: roku:ecp')) return;
            socket.deliver(
              'HTTP/1.1 200 OK\r\nST: roku:ecp\r\nUSN: $_usn\r\n'
                      'LOCATION: $location\r\n\r\n'
                  .codeUnits,
              from: InternetAddress(_host),
            );
          },
  );
  final rows = await service
      .scan(
        timeout: const Duration(milliseconds: 600),
        extraSearchTargets: const ['roku:ecp'],
      )
      .toList();
  return rows.last;
}

Future<NetworkNameCache> _cache() async {
  SharedPreferences.setMockInitialValues({});
  return NetworkNameCache(await SharedPreferences.getInstance());
}

void main() {
  test('a Roku is asked its name, on the port its spec trusts', () async {
    final asked = <Uri>[];
    final roku = await _scan(
      fetch: (uri) async {
        asked.add(uri);
        return _info;
      },
    );
    expect(roku.displayName, 'Living Room TV');
    // Once, though it answered both M-SEARCHes; and not on 7250.
    expect(asked, [Uri.parse('http://$_host:8060/query/device-info')]);
  });

  test('a device whose announced port is good is asked there', () async {
    late Uri asked;
    await _scan(
      query: const SsdpNameQueryDto(
        searchTargets: ['ROKU:ecp'],
        path: '/info',
        defaultPort: 80,
        advertisedPortUnreliable: false,
        namePath: ['device-info', 'user-device-name'],
      ),
      fetch: (uri) async {
        asked = uri;
        return _info;
      },
    );
    expect(asked, Uri.parse('http://$_host:7250/info'));
  });

  test('a dropped connection is tried once more', () async {
    var asks = 0;
    final roku = await _scan(
      fetch: (uri) async =>
          ++asks == 1 ? throw const SocketException('connection reset') : _info,
    );
    expect(asks, 2);
    expect(roku.displayName, 'Living Room TV');
  });

  test('a reply cannot send the ask to another host', () async {
    var asks = 0;
    await _scan(
      location: 'http://203.0.113.9:8060/',
      fetch: (uri) async {
        asks++;
        return _info;
      },
    );
    expect(asks, 0);
  });

  test('a TV that will not say is called what it was last time', () async {
    final cache = await _cache();
    await _scan(cache: cache, fetch: (_) async => _info);

    final roku = await _scan(cache: cache, fetch: (_) async => null);
    expect(roku.displayName, 'Living Room TV');
    expect(roku.nameSource, NetworkNameSource.cached);
  });

  test('a renamed TV replaces the name remembered for it', () async {
    final cache = await _cache();
    await cache.remember(NetworkNameCache.keyForUsn(_usn)!, 'Den TV');

    final roku = await _scan(cache: cache, fetch: (_) async => _info);
    expect(roku.displayName, 'Living Room TV');
    expect(cache.nameFor(NetworkNameCache.keyForUsn(_usn)!), 'Living Room TV');
  });

  test('the best-sourced name wins, whichever came first', () {
    NetworkDevice named(String name, NetworkNameSource source) => NetworkDevice(
      host: _host,
      name: name,
      nameSource: source,
      sources: const {},
      discoveredAt: DateTime(2026),
    );
    final cached = named('Old', NetworkNameSource.cached);
    final raop = named('AABBCC@Den', NetworkNameSource.advertised);
    final airplay = named('Den', NetworkNameSource.advertised);
    final answered = named('Den TV', NetworkNameSource.answered);
    final silent = named('', NetworkNameSource.answered);

    expect(cached.mergedWith(raop).name, 'AABBCC@Den');
    expect(raop.mergedWith(cached).name, 'AABBCC@Den');
    expect(raop.mergedWith(airplay).name, 'AABBCC@Den');
    expect(raop.mergedWith(answered).name, 'Den TV');
    expect(answered.mergedWith(raop).name, 'Den TV');
    expect(silent.mergedWith(cached).name, 'Old');
  });

  test('the name is read by path, root first', () {
    const path = ['device-info', 'user-device-name'];
    expect(readDocumentName(_info, path), 'Living Room TV');
    expect(
      readDocumentName(
        '<r:root xmlns:r="urn:x"><r:device><r:friendlyName> Den\n TV '
        '</r:friendlyName></r:device></r:root>',
        const ['root', 'device', 'friendlyName'],
      ),
      'Den TV',
    );
    for (final document in [
      '<device-info><user-device-name/></device-info>',
      '<other><user-device-name>x</user-device-name></other>',
      '<device-info><oops></device-info>',
      'ECP command not allowed',
    ]) {
      expect(readDocumentName(document, path), isNull, reason: document);
    }
  });

  group('fetchDeviceDocument', () {
    late HttpServer server;
    setUp(() async => server = await HttpServer.bind('127.0.0.1', 0));
    tearDown(() => server.close(force: true));
    Uri uri() => Uri.parse('http://127.0.0.1:${server.port}/query/device-info');

    test('reads a UTF-8 document that states no charset', () async {
      server.listen((request) {
        request.response
          ..add(utf8.encode('<a>Café</a>'))
          ..close();
      });
      expect(await fetchDeviceDocument(uri()), '<a>Café</a>');
    });

    test('follows no redirect and buffers no flood', () async {
      final paths = <String>[];
      server.listen((request) {
        paths.add(request.uri.path);
        final response = request.response;
        if (paths.length == 1) {
          response
            ..statusCode = HttpStatus.found
            ..headers.set('location', '/elsewhere');
        } else {
          response.add(List.filled(100 * 1024, 0x20));
        }
        response.close().ignore();
      });
      expect(await fetchDeviceDocument(uri()), isNull);
      expect(await fetchDeviceDocument(uri()), isNull);
      expect(paths, ['/query/device-info', '/query/device-info']);
    });
  });
}
