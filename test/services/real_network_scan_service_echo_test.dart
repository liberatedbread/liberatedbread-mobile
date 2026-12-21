// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// Our own broadcasts, looped back by the OS, are not "rejected datagrams".
//
// Every broadcast probe is heard by the socket that sent it. It parses as
// nothing, so each transport logged it as a rejected datagram from the
// phone's own address (10.0.2.16 on the emulator), on every attempt of every
// scan. QA read those lines as strangers on the network. The scan now knows
// this host's addresses and keeps the echoes out of the log; a stranger's
// unreadable datagram is still logged, and a responder on this host is still
// heard, because only the log line is skipped.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/core/log.dart';
import 'package:liberated_bread_mobile/services/multicast_lock.dart';
import 'package:liberated_bread_mobile/services/network_interfaces.dart';
import 'package:liberated_bread_mobile/services/real_network_scan_service.dart';

import '../fakes/fake_datagram_socket.dart';

const _own = '192.0.2.99';
const _stranger = '192.0.2.8';

class _Interface implements NetworkInterface {
  @override
  final String name = 'wlan0';
  @override
  final List<InternetAddress> addresses;
  @override
  final int index = 1;

  _Interface(String address) : addresses = [InternetAddress(address)];
}

/// A network where every SSDP M-SEARCH comes back twice as an unreadable
/// datagram: once from this host (the echo) and once from a stranger.
Future<RawDatagramSocket> _bind(
  dynamic host,
  int port, {
  bool reuseAddress = true,
  bool reusePort = false,
  int ttl = 1,
}) async => FakeDatagramSocket(port: port)
  ..onSend = (socket, datagram) {
    if (datagram.port != 1900) return;
    for (final from in [_own, _stranger]) {
      socket.deliver('x'.codeUnits, from: InternetAddress(from));
    }
  };

Future<List<String>> _rejectedSources(InterfaceLister lister) async {
  final records = Log.captureRecords();
  final service = RealNetworkScanService(
    multicastLock: MulticastLock(isSupported: false),
    interfaceLister: lister,
    probeSource: () async => [],
    binder: _bind,
    isApplePlatform: false,
  );
  await service.scan(timeout: const Duration(milliseconds: 300)).drain<void>();
  return [
    for (final r in records)
      if (r.message.startsWith('rejected SSDP datagram from '))
        r.message.split(' ')[4],
  ];
}

void main() {
  setUp(() => Log.minLevel = LogLevel.debug);
  tearDown(Log.reset);

  test(
    'an echo of our own probe is not logged as a rejected datagram',
    () async {
      final sources = await _rejectedSources(
        ({
          bool includeLoopback = false,
          bool includeLinkLocal = false,
          InternetAddressType type = InternetAddressType.any,
        }) async => [_Interface(_own)],
      );

      expect(sources, isNot(contains(_own)));
      expect(
        sources,
        contains(_stranger),
        reason: 'a stranger sending noise is still worth a line',
      );
    },
  );

  test('without our addresses, every rejected datagram is logged', () async {
    // Enumeration failing must not hide anything: the guard only ever skips
    // an address it knows is ours.
    final sources = await _rejectedSources(
      ({
        bool includeLoopback = false,
        bool includeLinkLocal = false,
        InternetAddressType type = InternetAddressType.any,
      }) async => throw const SocketException('no interfaces'),
    );

    expect(sources, containsAll([_own, _stranger]));
  });

  test(
    'localAddresses lists every interface address, loopback included',
    () async {
      final seen =
          <({bool loopback, bool linkLocal, InternetAddressType type})>[];
      final addresses = await localAddresses(
        lister:
            ({
              bool includeLoopback = false,
              bool includeLinkLocal = false,
              InternetAddressType type = InternetAddressType.any,
            }) async {
              seen.add((
                loopback: includeLoopback,
                linkLocal: includeLinkLocal,
                type: type,
              ));
              return [_Interface(_own), _Interface('127.0.0.1')];
            },
      );
      expect(addresses, {_own, '127.0.0.1'});
      expect(seen.single, (
        loopback: true,
        linkLocal: true,
        type: InternetAddressType.any,
      ));
    },
  );
}
