// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/upnp_device_class.dart';
import '../core/device_pictogram.dart';
import '../core/error_text.dart';
import '../core/localthings.dart';
import '../core/log.dart';
import '../core/vendor_names.dart';
import '../core/web_link.dart';
import '../models/network_device.dart';
import '../providers/app_settings_provider.dart';
import '../widgets/power_strip_icon.dart';
import '../widgets/three_d_printer_icon.dart';
import '../providers/device_description_provider.dart';
import '../providers/device_spec_match_provider.dart' show specKeyOf;
import '../providers/eufy_provider.dart';
import '../providers/ha_provider.dart';
import '../providers/network_control_provider.dart';
import '../providers/network_scan_provider.dart';
import '../providers/saved_network_device_provider.dart';
import '../providers/scan_match_provider.dart';
import '../services/network_scan_service.dart';
import '../services/number_registry.dart';
import '../services/spec_codec.dart';
import '../widgets/ad_banner_bar.dart';
import '../widgets/announce.dart';
import '../widgets/app_settings_menu.dart';
import '../widgets/adopt_device_card.dart';
import '../widgets/device_list_tile.dart';
import '../widgets/localthings_suggestion_card.dart';
import 'add_network_device_screen.dart';
import 'adopt_device_screen.dart';
import 'eufy_printer_launcher.dart';
import 'network_controls_launcher.dart';

/// Discovery of devices on the local network, alongside the BLE scan.
///
/// Half the catalogue is Wi-Fi hardware — bridges, plugs, printers — that a
/// Bluetooth scan can never see. Both mDNS and SSDP are used because they do
/// not overlap: modern local-first devices announce over mDNS only, while Wemo
/// and older Hue bridges are SSDP-only.
class WifiScanScreen extends ConsumerStatefulWidget {
  /// Whether this tab is the one on screen, so a scan finishing behind
  /// another tab does not talk over it.
  final bool active;

  const WifiScanScreen({super.key, this.active = true});

  @override
  ConsumerState<WifiScanScreen> createState() => _WifiScanScreenState();
}

class _WifiScanScreenState extends ConsumerState<WifiScanScreen>
    with WidgetsBindingObserver {
  final Map<String, NetworkDevice> _found = {};
  bool _isScanning = false;
  bool _hasScanned = false;
  String? _error;

  /// The hedged "nothing answered" guidance from a [LocalNetworkDeniedException]
  /// when a scan came back empty on an Apple platform. Rendered verbatim as the
  /// subhead rather than flattened into an assertion that Local Network access
  /// is off: an empty network, a build with no multicast entitlement, a
  /// VPN/cellular egress and the first-run prompt race all reach this state with
  /// the permission toggle already on (F-015). Null when this scan did not end
  /// that way.
  String? _localNetworkHint;

  /// One silent re-scan is allowed per screen session: the first scan of a
  /// fresh iOS install can end empty because the system Local Network prompt
  /// was up while the probes went out, and nothing retries after the user taps
  /// Allow (F-001). Guards against re-running forever on a genuinely empty or
  /// blocked network.
  bool _autoRetriedThisSession = false;

  StreamSubscription<NetworkDevice>? _scanSub;

  // Captured in initState: `ref` is unusable from dispose(), and the scan has
  // to be torn down there or a bound multicast socket outlives the screen.
  late final NetworkScanService _service;

  @override
  void initState() {
    super.initState();
    _service = ref.read(networkScanServiceProvider);
    WidgetsBinding.instance.addObserver(this);
  }

  /// Scan again when the app comes back and the last scan ended on the
  /// "nothing answered — check Local Network in Settings" hint.
  ///
  /// That hint sends the user out of the app (the Open settings button, or
  /// the system's own Local Network prompt, which also takes the app out of
  /// `resumed` while it is up). Coming back used to land on the same empty
  /// screen with the same advice, as if flipping the switch had done
  /// nothing, until they thought to tap Scan again. One scan per return: a
  /// scan that ends empty again just shows the hint again and waits.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    if (_localNetworkHint == null || _isScanning) return;
    unawaited(_startScan());
  }

  Future<void> _startScan() async {
    unawaited(_scanSub?.cancel());
    _scanSub = null;

    setState(() {
      _isScanning = true;
      _error = null;
      _localNetworkHint = null;
      _found.clear();
    });

    // The catalogue's vendor SSDP targets ride along with the scan: a Roku
    // answers only an M-SEARCH for its own `roku:ecp` and is deaf to the
    // standard `ssdp:all`, so the scan has to ask every question the specs
    // know about. Sourced from the specs rather than spelled here — the scan
    // layer knows no product names. A catalogue that failed to load degrades
    // to the standard question alone.
    final identities = await ref
        .read(specIdentitiesProvider.future)
        .catchError((Object _) => const <SpecIdentityDto>[]);
    final targets = <String>{
      for (final identity in identities) ...identity.ssdpSearchTargets,
    }.toList();
    // The same idea one transport over: a device whose responder ignores the
    // `_services._dns-sd._udp.local` meta-query (a Snapmaker U1's embedded
    // zeroconf is one) is only found if the scan asks for its exact
    // `_vendor._tcp` type by name. Sourced from the catalogue like the SSDP
    // targets — the scan layer knows no product names.
    //
    // Every type each spec names, not just its identification one: a third of
    // the catalogue states its type only inside a discovery method, and those
    // are precisely the ones this list exists for. `_miio._udp` and
    // `_arsdk._udp` were never asked for by name.
    //
    // Plus Home Assistant's own type, which no spec names because it is a
    // server the app integrates with, not a catalogue device: seeing it beside
    // a SmartThings hub is what brings up the LocalThings card.
    final mdnsTypes = <String>{
      for (final identity in identities) ...identity.mdnsServiceTypes,
      homeAssistantServiceType,
    }.toList();
    if (!mounted) return;

    _scanSub = _service
        .scan(extraSearchTargets: targets, extraMdnsServiceTypes: mdnsTypes)
        .listen(
          (device) {
            if (!mounted) return;
            final first = _found.isEmpty;
            setState(() => _found[device.host] = device);
            if (first) _announce('1 device found');
          },
          onError: (Object e) {
            if (!mounted) return;
            // First silent scan on iOS: re-run one window rather than reporting
            // it, in case the system Local Network prompt was up while the
            // probes went out (F-001). One shot per session.
            if (e is LocalNetworkDeniedException &&
                defaultTargetPlatform == TargetPlatform.iOS &&
                !_autoRetriedThisSession) {
              _autoRetriedThisSession = true;
              unawaited(_startScan());
              return;
            }
            setState(() {
              _isScanning = false;
              _hasScanned = true;
              if (e is LocalNetworkDeniedException) {
                // Keep the hedged message ("Nothing answered ... if Local
                // Network access is off ... check Settings") and render it as
                // guidance, not as an assertion that the toggle is off (F-015).
                _localNetworkHint = e.message;
                _error = null;
              } else {
                _error = friendlyErrorText(
                  e,
                  context: 'network scan',
                  fallback:
                      'Scanning failed. Check that you are on a Wi-Fi '
                      'network, then try again.',
                );
              }
            });
            _announceStatus(assertive: true);
          },
          onDone: () {
            if (!mounted) return;
            setState(() {
              _isScanning = false;
              _hasScanned = true;
            });
            _announceStatus();
          },
          cancelOnError: true,
        );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_scanSub?.cancel());
    unawaited(_service.stopScan().catchError((Object _) {}));
    super.dispose();
  }

  String get _headline {
    if (_localNetworkHint != null) return 'Nothing answered';
    if (_error != null) return 'Scan failed';
    if (_isScanning) return 'Looking for devices...';
    if (_found.isNotEmpty) {
      final n = _found.length;
      return '$n device${n == 1 ? '' : 's'} found';
    }
    if (_hasScanned) return 'No devices found';
    return 'Scan your Wi-Fi network';
  }

  String get _subhead {
    if (_localNetworkHint != null) return _localNetworkHint!;
    if (_error != null) return _error!;
    if (_isScanning) {
      return 'Asking over mDNS and SSDP. This takes a few seconds — some '
          'devices answer slowly on purpose.';
    }
    if (_found.isNotEmpty) {
      return 'Tap a device for controls or more information.';
    }
    if (_hasScanned) {
      return 'Nothing answered. Check you are on the same network as your '
          'devices — a guest network usually blocks this.';
    }
    return 'Finds bridges, plugs and other devices that have no Bluetooth at '
        'all.';
  }

  void _announceStatus({bool assertive = false}) =>
      _announce('$_headline. $_subhead', assertive: assertive);

  /// Nothing is said behind another tab, or under a device's screen or sheet.
  void _announce(String message, {bool assertive = false}) {
    if (!mounted || !widget.active) return;
    if (ModalRoute.of(context)?.isCurrent == false) return;
    announce(context, message, assertive: assertive);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final registry = ref.watch(numberRegistryProvider);

    final ranked = rankNetworkDevices(
      _found.values.toList(),
      (device) => ref
          .watch(networkGuessProvider(NetworkIdentity.of(device)))
          .valueOrNull,
    );

    return Scaffold(
      backgroundColor: scheme.surface,
      // No app-bar shortcut to setup: the card below is the one way in. A
      // second entry point with its own icon read as a second feature.
      appBar: AppBar(
        title: const Text('Wi-Fi devices'),
        actions: [
          IconButton(
            key: const ValueKey('add-by-address'),
            icon: const Icon(Icons.add_link),
            tooltip: 'Add by address',
            onPressed: _addByAddress,
          ),
          const AppSettingsMenuButton(),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 24, 20, 120),
          children: [
            Center(
              child: Icon(
                _isScanning ? Icons.wifi_tethering : Icons.wifi_find,
                size: 56,
                color: scheme.secondary,
              ),
            ),
            const SizedBox(height: 24),
            Text(
              _headline,
              textAlign: TextAlign.center,
              style: text.headlineSmall?.copyWith(
                fontWeight: FontWeight.w700,
                letterSpacing: -0.4,
              ),
            ),
            const SizedBox(height: 10),
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 320),
                child: Text(
                  _subhead,
                  textAlign: TextAlign.center,
                  style: text.bodyMedium?.copyWith(
                    color: _error != null
                        ? scheme.error
                        : scheme.onSurfaceVariant,
                    height: 1.5,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 24),
            // The setup entry point lives above the scan results and stays
            // put across every scan state: a user with a just-reset device is
            // here to set it up, not to scan, and that device is invisible to
            // the scan below until they do. Its icon spins when the OS can see a
            // matching setup network.
            AdoptDeviceCard(
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const AdoptDeviceScreen(),
                ),
              ),
            ),
            // A SmartThings hub is recognised, not driven — but the Samsung
            // appliances on its account can run locally through LocalThings,
            // and with a Home Assistant in the house that is the advice worth
            // giving. Mounted only once SmartThings is seen, so a scan with
            // none never asks Home Assistant anything.
            if (_found.values.any(isSmartThingsDevice))
              LocalThingsSuggestionCard(
                discoveredHaUrl: _discoveredHomeAssistantUrl(),
                onOpen: (uri) =>
                    unawaited(_openExternal(context, uri, uri.toString())),
              ),
            if (_hasScanned && !_isScanning && _found.isEmpty) ...[
              const SizedBox(height: 24),
              Center(
                child: ActionPillButton(
                  onPressed: _startScan,
                  icon: Icons.refresh,
                  label: 'Scan again',
                ),
              ),
              // An empty scan on Apple may be a blocked Local Network
              // permission rather than a truly empty network — but it may just
              // as easily be an empty network, so Settings is offered as a
              // secondary hint beside 'Scan again', not asserted as the cause
              // with a prominent pill (F-015).
              if (_localNetworkHint != null) ...[
                const SizedBox(height: 8),
                Center(
                  child: TextButton.icon(
                    onPressed: () =>
                        unawaited(ref.read(appSettingsOpenerProvider)()),
                    icon: const Icon(Icons.settings, size: 18),
                    label: const Text('Open settings'),
                  ),
                ),
              ],
            ],
            if (ranked.likelySupported.isNotEmpty) ...[
              const SizedBox(height: 36),
              SectionHeader(
                label: supportedGroupLabel(ranked.likelySupported),
                count: ranked.likelySupported.length,
              ),
              const SizedBox(height: 12),
              for (final entry in ranked.likelySupported) ...[
                _tile(entry, registry),
                const SizedBox(height: 10),
              ],
            ],
            // Recognised but not driven here: an office printer, a NAS, the
            // router. Its own section so a printer this app can print to (up
            // in the supported one) never looks like the same kind of row as
            // one it can only name — the difference is the whole question
            // someone scanning for a printer is asking.
            if (ranked.recognized.isNotEmpty) ...[
              const SizedBox(height: 36),
              SectionHeader(
                label: 'Recognized, not controlled here',
                count: ranked.recognized.length,
              ),
              const SizedBox(height: 12),
              for (final entry in ranked.recognized) ...[
                _tile(entry, registry),
                const SizedBox(height: 10),
              ],
            ],
            if (ranked.other.isNotEmpty) ...[
              const SizedBox(height: 36),
              SectionHeader(
                label:
                    ranked.likelySupported.isEmpty && ranked.recognized.isEmpty
                    ? 'Found'
                    : 'Other devices',
                count: ranked.other.length,
              ),
              const SizedBox(height: 12),
              for (final entry in ranked.other) ...[
                _tile(entry, registry),
                const SizedBox(height: 10),
              ],
            ],
          ],
        ),
      ),
      // The same house-ad bar the Nearby tab docks. It is the global
      // promotion, not a device-targeted one: this list is many devices at
      // once, and picking one row's banner would be advertising at a guess.
      // Zero height when there is nothing to show, like it is there.
      bottomNavigationBar: const AdBannerBar(),
      floatingActionButton: FloatingActionButton.extended(
        // See the note on ScanScreen's FAB: both live in HomeShell's
        // IndexedStack at the same time, so the tags have to differ.
        heroTag: 'wifi-scan-fab',
        onPressed: _isScanning ? null : _startScan,
        icon: _isScanning
            ? SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Theme.of(
                    context,
                  ).floatingActionButtonTheme.foregroundColor,
                ),
              )
            : const Icon(Icons.wifi_find),
        label: Text(_isScanning ? 'Scanning...' : 'Scan'),
      ),
    );
  }

  Widget _tile(RankedNetworkDevice entry, AsyncValue<NumberRegistry> registry) {
    final device = entry.device;
    // A network device rarely publishes a MAC, but when it does (Hue's
    // bridgeid, Lutron's MACADDR TXT record) it is the one thing here the IEEE
    // registry can name — and unlike the IP, it does not move.
    // In display form, and said as the radio's when a module house holds
    // the block: "Espressif radio", never "Espressif Inc." as though it made
    // the plug.
    final rawVendor = registry.maybeWhen(
      // The UPnP UUID's node stands in where no record carried an address:
      // it is what turns "a router" into "a NETGEAR router" on a phone that
      // can see no MAC any other way.
      data: (r) => r.vendorForMac(device.hardwareAddressHint),
      orElse: () => null,
    );
    final vendor = rawVendor == null
        ? null
        : vendorPhrase(displayVendorName(rawVendor));
    // A matched spec may declare controls for this device (a Wemo plug's
    // toggle, the Crock-Pot's cook mode). Resolved here, per tile, so the tap
    // can go straight to a control screen — and stays on the details sheet
    // for the majority of matches that declare none.
    final guess = entry.guess;
    final controls = guess == null
        ? null
        : ref
              .watch(
                networkControlsProvider(
                  NetworkControlRequest(
                    deviceName: guess.deviceName,
                    manufacturer: guess.manufacturer,
                    ssdpTargets: device.ssdpTargets,
                  ),
                ),
              )
              .valueOrNull;
    // The pictogram a TRANSPORT worked out from the device itself (a UniFi
    // camera's platform, a Kasa bulb's mic_type) wins over the shared spec's
    // category — that is the point of NetworkDevice.pictogram. Then the matched
    // spec's pictogram, then its category glyph.
    // A pictogram Material has no glyph for is drawn by a custom painter. The
    // transport's own token wins over the matched spec's (same precedence as
    // the Material path below), and a name that reads as a power strip is a
    // last resort for a plug that matched nothing.
    final customToken = DevicePictogram.isCustom(device.pictogram)
        ? device.pictogram
        : DevicePictogram.isCustom(guess?.pictogram)
        ? guess!.pictogram
        : device.displayName.toLowerCase().contains('power strip')
        ? 'power-strip'
        : null;
    final scheme = Theme.of(context).colorScheme;
    // Whether the tap goes to the device's own admin page — the same decision
    // onTap makes below, held once so the row's description can say so.
    final opensAdmin =
        controls == null && !_isUnifiCamera(device) && guess?.adminUrl != null;
    // A eufyMake printer answers the scan with its id and nothing to drive it
    // with: the keys are its account's. Watched only for such a row.
    final eufyDid = controls == null ? eufyP2pDidOf(device) : null;
    final eufySignedIn =
        eufyDid != null &&
        eufyDeviceFor(ref.watch(eufyAccountProvider).valueOrNull, eufyDid) !=
            null;
    return DeviceListTile(
      title: device.displayName,
      subtitle: _transportLabel(device),
      detail: switch (_shownPort(device)) {
        null => device.host,
        final port => '${device.host}:$port',
      },
      icon:
          DevicePictogram.iconFor(device.pictogram) ??
          entry.guess?.iconOr(Icons.router_outlined) ??
          // No spec claimed it: draw what it said it is, not a router for
          // every television on the link.
          UpnpDeviceClass.of(device.ssdpTargets)?.icon ??
          Icons.router_outlined,
      iconWidget: switch (customToken) {
        'power-strip' => PowerStripIcon(
          size: 24,
          color: scheme.onSurfaceVariant,
        ),
        '3d-printer' => ThreeDPrinterIcon(
          size: 24,
          color: scheme.onSurfaceVariant,
        ),
        _ => null,
      },
      badge: entry.guess?.label,
      badgeIsClaim: entry.isLikelySupported,
      // Same rule as the BLE tab, and for the same reason: it is naming a
      // product that makes the description redundant, not merely matching
      // something. A badge reading "Supported device" or "Possibly supported"
      // has told the user nothing about which one — the vendor and the service
      // type underneath it are precisely what distinguishes this row.
      //
      // A device this app does not drive says what the tap does instead: the
      // badge already names it, and "opens its web page" is the one thing left
      // for the row to tell someone deciding whether to tap.
      description: eufyDid != null
          ? (eufySignedIn
                ? 'Opens its printer page'
                : 'Sign in to eufyMake to control it')
          : opensAdmin
          ? 'Opens its own web page'
          : guess?.namesAProduct == true
          ? null
          : _describe(device, vendor),
      onTap: controls != null
          ? () {
              // Opening controls is the network counterpart of a BLE
              // connect: the moment the device earns a saved record, so it
              // can join groups and be reached while out of sight. The spec
              // identity and category ride along — they are what the TVs
              // auto-group buckets by.
              final category = guess?.category?.wireName;
              // specKeyOf, not a hand-built key: the readers parse it back
              // with its inverse, and a copy of the format here drifts.
              final specKey = guess == null
                  ? null
                  : specKeyOf(guess.deviceName, guess.manufacturer);
              // then(_, onError:) rather than a bare unawaited: the saved
              // record is a convenience — the controls open either way — but
              // the write is SharedPreferences, which throws on a full or
              // read-only store, and an unawaited future that throws is an
              // unhandled async error, not a silent one. It reaches the zone
              // handler and in a test run it fails the test that opened the
              // controls, naming the preferences write rather than anything
              // the test was about.
              unawaited(
                ref
                    .read(savedNetworkDevicesProvider.notifier)
                    .touch(device, category: category, specKey: specKey)
                    .then<void>(
                      (_) {},
                      onError: (Object e, StackTrace st) => Log.ui.warning(
                        'could not record ${device.host} as a saved Wi-Fi device',
                        error: e,
                        stackTrace: st,
                      ),
                    ),
              );
              unawaited(
                _openControls(
                  device,
                  controls,
                  category: category,
                  specKey: specKey,
                ),
              );
            }
          // A UniFi camera's own admin page is a dead end — cameras are driven
          // through UniFi Protect, not individually — so it opens the details
          // sheet (which points at the Protect controller) rather than
          // click-and-go into nothing.
          : eufyDid != null
          ? () => unawaited(
              openEufyPrinter(context: context, ref: ref, device: device),
            )
          : (_isUnifiCamera(device)
                ? () => _showDetails(device, vendor)
                // A recognize-only device we can't drive but whose spec knows
                // where its admin page lives (a NAS's DSM, a printer's web UI):
                // the tap opens that, the one useful action here.
                : (opensAdmin
                      ? () => _openAdmin(guess!, device)
                      : () => _showDetails(device, vendor))),
    );
  }

  /// Open whatever this device's controls need — the shared path, so a
  /// scanned robot and a saved one get the same adoption pre-flight.
  Future<void> _openControls(
    NetworkDevice device,
    NetworkControls controls, {
    String? category,
    String? specKey,
  }) => openNetworkControls(
    context: context,
    ref: ref,
    device: device,
    controls: controls,
    category: category,
    specKey: specKey,
  );

  /// What this screen knows about Ubiquiti hardware, in one place.
  ///
  /// R-086: BELONGS IN RUST, or rather in the catalogue. These are product
  /// facts — which platform strings name a Protect controller, which
  /// pictograms mean a camera — and a screen is the wrong place to hold them:
  /// a new Ubiquiti model is a spec refresh everywhere else in this app and a
  /// Dart edit here. They are gathered rather than scattered so the move is
  /// one deletion when it happens.
  ///
  /// The full fix: let a spec declare that its devices are driven through a
  /// CONTROLLER rather than individually, and which discovered device is that
  /// controller (a `managed_by:` naming a search target and a platform
  /// pattern). Then Rust answers "is this camera driven elsewhere, and where
  /// is elsewhere" from the catalogue, the same way it answers every other
  /// identification question, and this block goes.
  static const _unifiProtectPlatformPrefixes = [
    'UNVR',
    'UDM',
    'UCKP',
    'UCK-G2',
  ];

  /// Pictograms that mean "a camera, managed in Protect rather than here".
  static const _unifiCameraPictograms = ['ip-camera', 'video-doorbell'];

  /// A UniFi camera or doorbell — recognized by the pictogram its transport
  /// derived from the platform string. Cameras are managed in UniFi Protect,
  /// not individually.
  static bool _isUnifiCamera(NetworkDevice device) =>
      device.answeredLanProtocols.contains('ubiquiti-discovery') &&
      _unifiCameraPictograms.contains(device.pictogram);

  /// The UniFi Protect controller among the devices found this scan, if any —
  /// a UNVR, or a UDM/Cloud Key that runs Protect. Cameras point back to it.
  NetworkDevice? _unifiProtectController() {
    for (final d in _found.values) {
      final platform = (d.txt['platform'] ?? '').toUpperCase();
      if (d.pictogram == 'nvr' ||
          _unifiProtectPlatformPrefixes.any(platform.startsWith)) {
        return d;
      }
    }
    return null;
  }

  /// Where the Home Assistant this scan found says it lives, if it found one.
  String? _discoveredHomeAssistantUrl() {
    for (final d in _found.values) {
      if (isHomeAssistantServer(d)) return homeAssistantUrlOf(d);
    }
    return null;
  }

  /// Open a device's own admin page, filling `{address}` with its host.
  void _openAdmin(ScanGuess guess, NetworkDevice device) {
    final raw = guess.adminUrl!.replaceAll('{address}', device.host);
    // Spec-supplied, so the same allow-list as the advisory links: only a
    // web URL leaves the app.
    unawaited(_openExternal(context, Uri.tryParse(raw), raw));
  }

  /// Hand a vetted URI to the platform, and say so when it does not open.
  ///
  /// R-088: both launches here ignored `launchUrl`'s result and its
  /// exceptions, so a phone with no browser for the scheme, a refusal, or a
  /// spec-supplied address the allow-list rejects all looked identical to a
  /// dead button — one tap, nothing, no reason.
  Future<void> _openExternal(
    BuildContext context,
    Uri? uri,
    String shown,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    var opened = false;
    if (isWebLink(uri)) {
      try {
        opened = await ref.read(urlOpenerProvider)(uri!);
      } catch (e) {
        Log.ui.warning('could not open $shown', error: e);
      }
    }
    if (opened || !context.mounted) return;
    messenger.showSnackBar(SnackBar(content: Text('Could not open $shown')));
  }

  static String _transportLabel(NetworkDevice device) {
    // A set, so a device heard on more than one transport (mDNS + SSDP) reads
    // as both, deduplicated and in a stable order. `sources` carries no
    // non-empty invariant, so an empty set is simply an empty label — naming
    // the transport is the least important thing on the row.
    final labels = <String>{
      for (final source in device.sources)
        switch (source) {
          NetworkDiscoverySource.mdns => 'mDNS',
          NetworkDiscoverySource.ssdp => 'SSDP',
          NetworkDiscoverySource.lanProbe => 'LAN',
          NetworkDiscoverySource.homeAssistant => 'Home Assistant',
        },
    };
    return labels.join(' + ');
  }

  /// [device]'s port, unless it is one nothing listens on. DNS-SD uses a
  /// port of 0 for "no service here" (`_device-info._tcp` does), and a row
  /// read "192.168.1.20:0".
  static int? _shownPort(NetworkDevice device) => switch (device.port) {
    final p? when p > 0 => p,
    _ => null,
  };

  /// What the device said about itself, for one no spec matched.
  static String? _describe(NetworkDevice device, String? vendor) {
    final parts = <String>[
      ?vendor,
      // No spec for it, but the app knows it: the LocalThings card names it.
      if (isHomeAssistantServer(device)) 'Home Assistant',
      // The service type is the most human-legible thing an unmatched device
      // offers: "_ipp._tcp" is a printer, and saying so beats saying nothing.
      ...device.serviceTypes.take(2).map(_prettyServiceType),
      // An SSDP-only host: the standard class it announced, in words. The
      // raw first target was whichever reply landed first — as often a bare
      // `uuid:…` as anything — and for a target outside the UPnP vocabulary
      // (a vendor's own, which no installed spec claims) the target itself
      // is still the best there is.
      if (device.serviceTypes.isEmpty && device.ssdpTargets.isNotEmpty)
        UpnpDeviceClass.of(device.ssdpTargets)?.label ??
            device.ssdpTargets.first,
    ];
    return parts.isEmpty ? null : parts.join(' · ');
  }

  /// `_ipp._tcp.local` -> `_ipp._tcp`. The `.local` is on every one of them and
  /// carries no information.
  static String _prettyServiceType(String type) {
    final trimmed = stripLocalSuffix(type);
    return trimmed.isEmpty ? type : trimmed;
  }

  /// The way in for a device a scan cannot find or cannot name.
  void _addByAddress([String? host]) => Navigator.of(context).push(
    MaterialPageRoute<void>(builder: (_) => AddNetworkDeviceScreen(host: host)),
  );

  void _showDetails(NetworkDevice device, String? vendor) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) {
        final text = Theme.of(sheetContext).textTheme;
        // Scrollable, because the content is whatever the device chose to
        // advertise: a printer's TXT records alone can be taller than the
        // sheet, and a Column would overflow rather than let the user read
        // them.
        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        device.displayName,
                        style: text.titleLarge?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    // The details are the reason to open the sheet — a MAC to
                    // save, a TXT record to paste into a bug report. Copy the
                    // whole lot, since retyping a MAC or a serial off a phone
                    // screen is exactly the friction this removes.
                    IconButton(
                      icon: const Icon(Icons.copy_outlined),
                      tooltip: 'Copy details',
                      onPressed: () async {
                        // The screen's messenger, and the sheet is popped
                        // before the SnackBar shows: a SnackBar raised from
                        // inside a modal sheet renders in the Scaffold
                        // UNDER the barrier, at the bottom edge where the
                        // sheet is docked, and has expired by the time the
                        // sheet is dismissed — the confirmation was never
                        // seen. Copying is the last thing anyone does with
                        // the sheet, so closing it is the natural end.
                        final messenger = ScaffoldMessenger.of(context);
                        final navigator = Navigator.of(sheetContext);
                        // The sheet's own route, not the navigator's mount
                        // state: that navigator is the root one, which
                        // outlives the sheet, so `navigator.mounted` said
                        // nothing about whether the sheet was still open. A
                        // second pop — a double-tap here, or a dismissal
                        // racing the clipboard write — took whatever screen
                        // was under the sheet with it.
                        final sheet = ModalRoute.of(sheetContext);
                        await Clipboard.setData(
                          ClipboardData(text: _detailsText(device, vendor)),
                        );
                        if (sheet != null && sheet.isCurrent) navigator.pop();
                        if (!mounted) return;
                        messenger.showSnackBar(
                          const SnackBar(
                            content: Text('Device details copied'),
                          ),
                        );
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                _detailRow('Address', device.host),
                if (_shownPort(device) case final port?)
                  _detailRow('Port', '$port'),
                if (device.hostname != null)
                  _detailRow('Hostname', device.hostname!),
                // The MAC the block below was looked up from. Shown next to
                // it, not instead of it: `Address` above is the IP, which DHCP
                // reassigns, while this one is the hardware and does not move.
                // Without it the "Address block" row cites a source the sheet
                // never displays.
                if (device.advertisedMac != null)
                  _detailRow('MAC', device.advertisedMac!),
                if (vendor != null) _detailRow('Address block', vendor),
                if (device.serviceTypes.isNotEmpty)
                  _detailRow('mDNS', device.serviceTypes.join('\n')),
                if (device.ssdpTargets.isNotEmpty)
                  _detailRow('SSDP', device.ssdpTargets.join('\n')),
                if (device.server != null) _detailRow('Server', device.server!),
                for (final entry in device.txt.entries)
                  _detailRow(entry.key, entry.value),
                // Additional context for a camera we can recognize but not
                // drive: it is managed in UniFi Protect, and if a controller
                // turned up in this scan, where to find it.
                if (_isUnifiCamera(device)) ...[
                  const SizedBox(height: 16),
                  _controllableViaNote(sheetContext),
                ],
                if (isSmartThingsDevice(device)) ...[
                  const SizedBox(height: 16),
                  _localThingsNote(sheetContext),
                ],
                // This sheet is where a device with no controls lands, and
                // the user may know what it is when its answers do not say.
                const SizedBox(height: 16),
                TextButton.icon(
                  icon: const Icon(Icons.help_outline),
                  label: const Text('I know what this is'),
                  onPressed: () {
                    Navigator.of(sheetContext).pop();
                    _addByAddress(device.host);
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// A footer note for a UniFi camera: it is driven through UniFi Protect, with
  /// a link to the controller when one was found on the same scan.
  Widget _controllableViaNote(BuildContext sheetContext) {
    final scheme = Theme.of(sheetContext).colorScheme;
    final text = Theme.of(sheetContext).textTheme;
    final controller = _unifiProtectController();
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.info_outline,
                size: 18,
                color: scheme.onSurfaceVariant,
              ),
              const SizedBox(width: 8),
              // Flexible + softWrap: at XXL Dynamic Type on a narrow phone the
              // ~285 pt left of the icon is not enough for this title, and an
              // unwrapped Text beside an Icon overflows the row (F-051).
              Flexible(
                child: Text(
                  'Likely controlled via UniFi Protect',
                  softWrap: true,
                  style: text.titleSmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            controller != null
                ? 'This app can recognise the camera but not drive it directly. '
                      'Found a UniFi Protect controller at ${controller.host} '
                      '(${controller.displayName}).'
                : 'This app can recognise the camera but not drive it directly. '
                      'It is managed in the UniFi Protect app/controller.',
            style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
          ),
          if (controller != null) ...[
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                icon: const Icon(Icons.open_in_new, size: 18),
                label: const Text('Open UniFi Protect'),
                onPressed: () {
                  final raw = 'https://${controller.host}/protect/';
                  unawaited(
                    _openExternal(sheetContext, Uri.tryParse(raw), raw),
                  );
                },
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// A footer note for a SmartThings hub: the hub stays on Samsung's cloud,
  /// but the appliances on its account need not. Shown whether or not a Home
  /// Assistant is around — the scan's card is the nudge when one is; this is
  /// where someone who taps the hub reads why it is "not controlled here".
  Widget _localThingsNote(BuildContext sheetContext) {
    final scheme = Theme.of(sheetContext).colorScheme;
    final text = Theme.of(sheetContext).textTheme;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.info_outline,
                size: 18,
                color: scheme.onSurfaceVariant,
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  'Samsung appliances can go local',
                  softWrap: true,
                  style: text.titleSmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'Every local service this hub offers needs a Samsung cloud token, '
            'so this app only recognises it. The Samsung washers, fridges, '
            'ovens and air conditioners on its account are different: '
            'LocalThings, a Home Assistant integration, controls them over '
            'your own network with no Samsung account.',
            style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              icon: const Icon(Icons.open_in_new, size: 18),
              label: const Text('About LocalThings'),
              onPressed: () => unawaited(
                _openExternal(
                  sheetContext,
                  localThingsRepoUrl,
                  localThingsRepoUrl.toString(),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// The details sheet as plain text for the clipboard — the same rows the
  /// sheet shows, one `Label: value` per line.
  static String _detailsText(NetworkDevice device, String? vendor) {
    final b = StringBuffer()..writeln(device.displayName);
    b.writeln('Address: ${device.host}');
    if (_shownPort(device) case final port?) b.writeln('Port: $port');
    if (device.hostname != null) b.writeln('Hostname: ${device.hostname}');
    if (device.advertisedMac != null) b.writeln('MAC: ${device.advertisedMac}');
    if (vendor != null) b.writeln('Address block: $vendor');
    if (device.serviceTypes.isNotEmpty) {
      b.writeln('mDNS: ${device.serviceTypes.join(', ')}');
    }
    if (device.ssdpTargets.isNotEmpty) {
      b.writeln('SSDP: ${device.ssdpTargets.join(', ')}');
    }
    if (device.server != null) b.writeln('Server: ${device.server}');
    for (final entry in device.txt.entries) {
      b.writeln('${entry.key}: ${entry.value}');
    }
    return b.toString().trimRight();
  }

  Widget _detailRow(String label, String value) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 110,
          child: Text(
            label,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        Expanded(
          child: SelectableText(
            value,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
      ],
    ),
  );
}
