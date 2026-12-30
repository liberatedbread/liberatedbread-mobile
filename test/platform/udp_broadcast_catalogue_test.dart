// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// Every UDP datagram this app puts on somebody's LAN has a reason on record: a
// spec that declares the exchange, or a line in _undeclared saying why none
// does.
//
// One direction only. A spec declaring a probe the app does not perform is a
// device it cannot find yet, not a mistake, and specs arrive by subtree pull:
// failing on one meant nearly every spec refresh turned main red until someone
// wrote an excuse here. `scripts/spec_coverage.sh` lists those instead, worked
// out from the specs, and docs/BACKLOG.md says what the harder ones would take.
// A probe the scan CAN use needs nothing at all: the catalogue runner sends it
// (the probeSource tests in real_network_scan_service_live_test.dart).

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'platform_config_reader.dart';

const String _devicesDir = 'vendor/protocol-specs/device-specs/devices';

/// The transport that actually sends these datagrams, and the source of truth
/// for which ports it sends them on.
const String _scanService = 'lib/services/real_network_scan_service.dart';

/// Probes with no `udp_broadcast` block behind them, keyed by port, each for a
/// stated reason. These are exchanges this app performs that the catalogue
/// does not describe as one.
const Map<int, String> _undeclared = {
  38899:
      'wiz-wifi-light.yaml declares only `mdns` on this port. WiZ bulbs are '
      'not mDNS-discoverable in practice; the working route is the UDP '
      'getSystemConfig broadcast this app sends. The spec is incomplete, not '
      'this transport.',
  4002:
      'The Govee reply port. govee-rgbic-light.yaml declares it — as the '
      '`listen_port` of its :4001 probe — but nothing is sent TO it, so it '
      'is not a probe port of its own.',
  3671: 'No KNX spec exists in the catalogue at all.',
  56700:
      'lifx-z.yaml describes the binary LAN protocol, but its discovery is '
      'a `lan_protocols` tag rather than a udp_broadcast block — a LIFX probe '
      'is a binary frame, not a datagram this block could describe.',
};

/// The port constants in the scan service that are NOT a probe of this app's
/// own, and why — the only hand-maintained half of [_portsProbed].
///
/// Everything else the service declares is a port it puts a datagram on, so it
/// has to be explained by a spec or by [_undeclared].
const Map<String, String> _notAProbe = {
  '_ssdpPort':
      'The standard SSDP port. An M-SEARCH to 239.255.255.250:1900 is the '
      'ssdp discovery method, declared by specs as `ssdp` — not a '
      'udp_broadcast exchange, and covered by ios_bonjour/ssdp checks '
      'elsewhere.',
  '_mdnsPort':
      'The standard mDNS port. Same argument: `mdns` methods, not '
      'udp_broadcast ones.',
  '_roombaControlPort':
      'The robot MQTT control port, reached AFTER discovery with credentials '
      'in hand. Nothing is broadcast to it.',
};

/// Every port this app broadcasts on, whether or not a spec declares it, read
/// out of the transport that broadcasts on it.
///
/// Derived, not retyped. This was a hand-copied list of eleven integers beside
/// a file that declares them — so a new `_fooPort` and the `_runFoo` that
/// sends to it were a datagram on somebody's LAN that this check would have
/// called explained, because the list it compared against did not know the
/// port existed. Now adding a port constant to the service adds it here, and
/// the test below is what makes the reader's failure loud rather than empty.
Set<int> _portsProbed() {
  final source = File(_scanService).readAsStringSync();
  final constant = RegExp(
    r'''^const\s+(_\w*[Pp]ort\w*)\s*=\s*(\d+)\s*;''',
    multiLine: true,
  );
  final found = <String, int>{};
  for (final match in constant.allMatches(source)) {
    found[match.group(1)!] = int.parse(match.group(2)!);
  }
  expect(
    found,
    hasLength(greaterThanOrEqualTo(12)),
    reason:
        '$_scanService should declare its UDP ports as `const _fooPort = N;` '
        'at the top level. Finding almost none means this reader has stopped '
        'matching and every check below it is vacuous.',
  );
  for (final name in _notAProbe.keys) {
    expect(
      found,
      contains(name),
      reason:
          '$name is excused from the probe list and $_scanService no longer '
          'declares it — delete the _notAProbe entry',
    );
  }
  return {
    for (final entry in found.entries)
      if (!_notAProbe.containsKey(entry.key)) entry.value,
  };
}

/// The port of every `udp_broadcast` method one spec's text declares, in
/// the order it declares them.
List<int> _portsIn(String yaml) {
  // The `device:` block only, for the reason [specDeviceBlock] gives: a port
  // under `evidence:` or `protocol_details:` is a record of what a capture
  // once saw, not an instruction to go looking.
  final device = specDeviceBlock.firstMatch(yaml)?.group(0);
  if (device == null) return const [];
  // The body is the `udp_broadcast:` mapping and nothing after it, so the
  // capture stops at the first line indented no further than the key itself.
  // It used to accept any line indented two-plus spaces, which swallowed the
  // rest of the `device:` block — 312 lines on irobot-roomba — so `allMatches`
  // found at most ONE method per file. Two specs declare two each, and the
  // one that went missing was tuya-generic-device's `6666/json`: precisely the
  // entry that reveals port 6666 carrying two reply formats, a conflict
  // docs/BACKLOG.md records.
  final method = RegExp(
    r'''^(\s*)-?\s*type:\s*["']?udp_broadcast["']?\s*\n'''
    r'''\s*udp_broadcast:\s*\n((?:\1\s+\S.*\n|[ \t]*\n)*)''',
    multiLine: true,
  );
  final port = RegExp(r'''^\s*port:\s*(\d+)''', multiLine: true);

  return [
    for (final match in method.allMatches(device))
      if (port.firstMatch(match.group(2)!)?.group(1) case final declared?)
        int.parse(declared),
  ];
}

/// Every `udp_broadcast` port the vendored catalogue declares.
List<int> _declaredPorts() {
  final directory = Directory(_devicesDir);
  expect(
    directory.existsSync(),
    isTrue,
    reason: '$_devicesDir should be a vendored subtree of protocol-specs',
  );
  return [
    for (final entity in directory.listSync())
      if (entity is File && entity.path.endsWith('.yaml'))
        ..._portsIn(entity.readAsStringSync()),
  ];
}

/// A spec in the catalogue's shape that declares two methods, the case the
/// reader once got wrong. The layout is tuya-generic-device's, where it went
/// wrong: list items under `discovery: methods:`, each with a mapping body
/// that nests deeper than its own `port:`.
const String _twoMethodSpec = '''
device:
  name: "Two Method Device"
  network:
    default_port: 6667

  discovery:
    methods:
      - type: "udp_broadcast"
        udp_broadcast:
          port: 6667
          broadcast_address: "255.255.255.255"
          # No probe: devices beacon unsolicited. Listen only.
          passive_ok: true
          response_format: "json_aes"
          identity_mapping:
            stable_keys:
              - source: "json:gwId"
                key: "gw_id"
            display:
              source: "json:gwId"
      - type: "udp_broadcast"
        udp_broadcast:
          port: 6666
          broadcast_address: "255.255.255.255"
          passive_ok: true
          response_format: "json"
          identity_mapping:
            stable_keys:
              - source: "json:gwId"
                key: "gw_id"
    identity:
      match: "any"

evidence:
  captures:
    - type: "udp_broadcast"
      udp_broadcast:
        port: 9
''';

void main() {
  test('a spec declaring two udp_broadcast methods yields both ports', () {
    // The reader, before anything leans on it. It under-counted to one
    // method per file while a floor on the catalogue's total agreed with the
    // bug, so the regression is pinned on a spec written here rather than on
    // how many methods upstream happens to declare. The capture on port 9
    // sits under `evidence:` and is not a declaration.
    expect(_portsIn(_twoMethodSpec), [6667, 6666]);
    expect(_portsIn('name: "no device block"\n'), isEmpty);
  });

  test('the catalogue still declares udp_broadcast methods to check', () {
    // A regex that silently stops matching would make every assertion below
    // vacuously true — the failure mode a derived allow-list has to be
    // defended against. Which methods, and how many, is upstream's to change.
    expect(_declaredPorts(), isNotEmpty);
  });

  test('the probe ports are still readable out of the scan service', () {
    // The reader, before anything leans on it: a regex that stops matching
    // makes both checks below pass over an empty set.
    final probed = _portsProbed();
    expect(
      probed,
      containsAll(<int>[10001, 5678, 9999, 6666, 6667, 38899, 1982, 56700]),
      reason:
          'these are the ports $_scanService broadcasts on; a reader that '
          'cannot find them is not checking anything',
    );
    expect(
      probed,
      isNot(contains(1900)),
      reason: 'SSDP :1900 is an `ssdp` method, not a udp_broadcast probe',
    );
    expect(
      probed,
      isNot(contains(5353)),
      reason: 'mDNS :5353 is an `mdns` method, not a udp_broadcast probe',
    );
  });

  test('every UDP probe this app sends is declared somewhere', () {
    final declaredPorts = _declaredPorts().toSet();
    final unexplained = <String>[];
    for (final port in _portsProbed()) {
      if (declaredPorts.contains(port)) continue;
      if (_undeclared.containsKey(port)) continue;
      unexplained.add(':$port');
    }
    expect(
      unexplained,
      isEmpty,
      reason:
          'this app broadcasts on these ports and no spec says why. Write '
          'the spec, or record the reason in _undeclared:\n'
          '  ${unexplained.join('\n  ')}',
    );
  });

  test('every _undeclared entry is a port the app still probes', () {
    // A spec arriving for one of these is not checked: the entry is then
    // merely redundant, and a refresh must not need an edit here.
    expect(_portsProbed(), containsAll(_undeclared.keys));
  });
}
