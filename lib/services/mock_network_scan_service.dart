// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import '../core/stop_signal.dart';
import '../models/network_device.dart';
import 'network_scan_service.dart';

/// Simulated local-network discovery for demo mode.
///
/// Mirrors the BLE mock's approach: the entries advertise different things on
/// purpose, so the Wi-Fi list exercises every rung of the confidence ladder
/// without needing a Hue bridge on the desk.
class MockNetworkScanService implements NetworkScanService {
  /// Completes when [stopScan] is called, so every wait below can wake early.
  ///
  /// A plain `bool` checked between sleeps is what this was, and it made
  /// `stopScan()` a lie in the same way the real service's did before it was
  /// fixed: a stop arriving during a sleep was not noticed until that sleep
  /// ended, so the stream stayed open for a quarter of the scan window after
  /// the scan had been told to stop. The interruptible-wait mechanism itself
  /// is [StopSignal], shared with the real service.
  ///
  /// Demo mode is the only place this class runs, but demo mode is what the
  /// screenshots, the walkthrough and every mock-mode integration test drive.
  StopSignal _stop = StopSignal();

  /// Every device here is simulated, at the address it is found at, by
  /// `demoDevices()` in lib/demo/demo_devices.dart: one that were not would
  /// be a row that fails when it is opened. The addresses are ones no network
  /// uses (RFC 5737), so none can belong to something else.
  ///
  /// And deliberately varied, as a home is: some answer a search for exactly
  /// what they are, one answers its maker's own protocol, and one is only
  /// recognised by what it announces and what it is called.
  static final List<NetworkDevice> _devices = [
    // A switch, over UPnP.
    NetworkDevice(
      host: '192.0.2.41',
      name: '',
      port: 49153,
      ssdpTargets: const ['urn:Belkin:device:controllee:1'],
      server: 'Unspecified, UPnP/1.0, Unspecified',
      sources: const {NetworkDiscoverySource.ssdp},
      discoveredAt: DateTime(2026),
    ),
    // A device whose spec declares a control surface with buttons (the Roku
    // remote), so demo mode can walk into a remote screen. Answers only its
    // own search target, exactly like the hardware.
    NetworkDevice(
      host: '192.0.2.43',
      name: '',
      port: 8060,
      ssdpTargets: const ['roku:ecp'],
      sources: const {NetworkDiscoverySource.ssdp},
      discoveredAt: DateTime(2026),
    ),
    // A LIFX Z light strip: the first device driven over binary UDP. Answers
    // the synthetic `lifx:udp` target a real GetService broadcast confirms
    // (strong, like Wemo's own search target), and carries its MAC so
    // per-device addressing works. Demo mode walks into the LIFX light card.
    NetworkDevice(
      host: '192.0.2.44',
      name: 'LIFX Z',
      port: 56700,
      ssdpTargets: const ['lifx:udp'],
      txt: const {'mac': 'd0:73:d5:aa:bb:cc', 'md': 'LIFX Z'},
      // A LAN probe, as the real scanner reports LIFX.
      sources: const {NetworkDiscoverySource.lanProbe},
      discoveredAt: DateTime(2026),
    ),
    // A bridge the app recognises and leaves to its maker's own app.
    NetworkDevice(
      host: '192.0.2.42',
      name: '',
      hostname: 'Lutron-083e013d.local',
      port: 8081,
      serviceTypes: const ['_leap._tcp.local'],
      txt: const {'macaddr': 'b8:94:d9:aa:bb:cc'},
      sources: const {NetworkDiscoverySource.mdns},
      discoveredAt: DateTime(2026),
    ),
    // A TP-Link Kasa plug: found by answering the tplink-smarthome probe (no
    // mDNS, no SSDP), so demo mode can walk into the switch screen the way the
    // Wemo entry does — but over the third transport. The alias is the display
    // name a user would recognise.
    NetworkDevice(
      host: '192.0.2.45',
      name: 'Desk Lamp',
      port: 9999,
      answeredLanProtocols: const ['tplink-smarthome'],
      txt: const {'model': 'HS100(US)', 'mac': '50:C7:BF:00:12:34'},
      sources: const {NetworkDiscoverySource.lanProbe},
      discoveredAt: DateTime(2026),
    ),
  ];

  @override
  Stream<NetworkDevice> scan({
    Duration timeout = const Duration(seconds: 8),
    // Accepted for interface parity; a simulated network answers every
    // question, so the extra targets change nothing here.
    List<String> extraSearchTargets = const [],
    List<String> extraMdnsServiceTypes = const [],
  }) async* {
    _stop = StopSignal();
    for (final device in _devices) {
      if (await _stop.sleep(const Duration(milliseconds: 350))) return;
      yield device;
    }
    // The tail is what makes the list look like it is still searching after
    // the last device arrives, which is the whole point of a demo scan — but
    // it races the stop like every other wait here.
    await _stop.sleep(timeout ~/ 4);
  }

  @override
  Future<void> stopScan() async {
    _stop.stop();
  }
}
