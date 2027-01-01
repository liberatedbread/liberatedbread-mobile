// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/log.dart';
import '../core/error_text.dart';
import '../models/iot_device.dart';
import '../providers/ble_provider.dart';
import '../providers/device_group_provider.dart';
import '../providers/device_spec_match_provider.dart' show specKeyOf;
import '../providers/health_history_provider.dart';
import '../providers/reading_history_provider.dart';
import '../providers/network_control_provider.dart'
    show deviceCredentialStoreProvider, rabbitAirKeyStoreProvider;
import '../providers/panel_resolution_cache_provider.dart';
import '../providers/saved_designs_provider.dart';
import '../providers/saved_device_provider.dart';
import '../providers/scan_match_provider.dart';
import '../providers/spec_choice_provider.dart';
import '../services/saved_device_store.dart';

/// How long the re-link scan listens before deciding. Long enough for a
/// sensor that advertises every few seconds, and for a second device of the
/// same name to be heard: one match is linked without asking, so the window
/// has to be wide enough that "one" means one.
const relinkScanWindow = Duration(seconds: 8);

/// Which of [scanned] could be the device [saved] was.
///
/// The saved row's identifier means nothing on this phone, so the match is
/// on what the device says about itself: the name it advertises, and the
/// spec that name and its advertisement match. [specKeys] is the matched
/// spec per scanned id where the catalogue could name exactly one; a device
/// it could not place is not ruled out on that ground, only one it placed
/// as something ELSE. A saved row with no name cannot be matched by name, so
/// it needs the spec to agree outright.
///
/// A device already saved under its own row ([savedIds]) is never a
/// candidate: it is that row's device, heard here, and linking to it would
/// fold [saved] into it, deleting one row and moving its groups. Two bulbs
/// of one model share a name; only the unsaved one can be the lost one.
///
/// Strongest signal first: with several, the one in the user's hand leads.
List<IoTDevice> relinkCandidates({
  required SavedDevice saved,
  required Iterable<IoTDevice> scanned,
  Map<String, String> specKeys = const {},
  Set<String> savedIds = const {},
}) {
  final wanted = saved.name.trim();
  final out = <IoTDevice>[];
  for (final device in scanned) {
    if (device.id == saved.id || savedIds.contains(device.id)) continue;
    final key = specKeys[device.id];
    final specAgrees = saved.specKey != null && key == saved.specKey;
    final specDisagrees =
        saved.specKey != null && key != null && key != saved.specKey;
    if (specDisagrees) continue;
    if (wanted.isEmpty) {
      if (specAgrees) out.add(device);
      continue;
    }
    if (device.name.trim() == wanted) out.add(device);
  }
  out.sort((a, b) => b.rssi.compareTo(a.rssi));
  return out;
}

/// Finds a saved device this phone has never heard and gives its row the
/// identifier the device has here.
///
/// Opened from "Find and re-link" on a connect that failed with
/// [BleDeviceUnheardException]: the row came from another phone's backup, or
/// the OS has minted the device a new identifier since. Scans for
/// [relinkScanWindow]; exactly one match is linked at once, several are
/// listed for the user to pick — two bulbs of one model share a name, and
/// nothing here may hand the row to the wrong one — and none says so.
///
/// Pops with the device under its new identifier once [relinkDevice] has
/// moved the row, or with null when the user backs out.
class RelinkDeviceScreen extends ConsumerStatefulWidget {
  final SavedDevice saved;

  const RelinkDeviceScreen({super.key, required this.saved});

  @override
  ConsumerState<RelinkDeviceScreen> createState() => _RelinkDeviceScreenState();
}

class _RelinkDeviceScreenState extends ConsumerState<RelinkDeviceScreen> {
  final Map<String, IoTDevice> _heard = {};
  StreamSubscription<IoTDevice>? _scan;
  Timer? _window;
  bool _scanning = false;
  bool _linking = false;
  String? _error;
  List<IoTDevice> _candidates = const [];

  String get _name =>
      widget.saved.label ??
      (widget.saved.name.trim().isEmpty ? 'this device' : widget.saved.name);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _start());
  }

  @override
  void dispose() {
    _window?.cancel();
    unawaited(_scan?.cancel());
    super.dispose();
  }

  Future<void> _start() async {
    if (!mounted) return;
    final ble = ref.read(bleServiceProvider);
    // Not awaited: a platform stream's cancel can wait on the generator
    // behind it, and nothing below depends on it having finished.
    unawaited(_scan?.cancel());
    _window?.cancel();
    setState(() {
      _heard.clear();
      _candidates = const [];
      _error = null;
      _scanning = true;
    });
    try {
      // A null timeout and a timer this state owns: the service's own
      // window closes the stream on some platforms and not others, and the
      // decision has to come at one moment either way.
      _scan = ble
          .scan(timeout: null)
          .listen(
            (device) {
              _heard[device.id] = device;
              if (mounted) setState(_refreshCandidates);
            },
            onError: (Object e) {
              if (!mounted) return;
              _window?.cancel();
              setState(() {
                _scanning = false;
                _error = friendlyErrorText(
                  e,
                  context: 're-link scan',
                  fallback: 'Could not scan for devices.',
                );
              });
            },
          );
      _window = Timer(relinkScanWindow, () => unawaited(_decide()));
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _scanning = false;
        _error = friendlyErrorText(
          e,
          context: 're-link scan',
          fallback: 'Could not scan for devices.',
        );
      });
    }
  }

  /// Every identifier already saved as a row of its own.
  Set<String> get _savedIds => {
    for (final device in ref.read(savedDevicesProvider)) device.id,
  };

  void _refreshCandidates() {
    _candidates = relinkCandidates(
      saved: widget.saved,
      scanned: _heard.values,
      savedIds: _savedIds,
    );
  }

  /// The matched spec for each of [devices], where the catalogue names one
  /// product. A device it cannot place, or a catalogue that is not loaded,
  /// contributes nothing — which rules nothing out.
  Future<Map<String, String>> _specKeys(List<IoTDevice> devices) async {
    final keys = <String, String>{};
    final identityOf = ref.read(scanIdentityOfProvider);
    for (final device in devices) {
      try {
        final guess = await ref
            .read(scanGuessProvider(identityOf(device)).future)
            .timeout(const Duration(seconds: 2));
        if (guess != null && guess.otherMatches == 0) {
          keys[device.id] = specKeyOf(guess.deviceName, guess.manufacturer);
        }
      } on Object catch (e) {
        Log.spec.debug('re-link: no spec guess for ${device.id}: $e');
      }
    }
    return keys;
  }

  Future<void> _decide() async {
    final ble = ref.read(bleServiceProvider);
    // Not awaited: a platform stream's cancel can wait on the generator
    // behind it, and nothing below depends on it having finished.
    unawaited(_scan?.cancel());
    _scan = null;
    await ble.stopScan().catchError((Object _) {});
    if (!mounted) return;
    // Name first (cheap, and all a nameless spec match needs is the whole
    // list), then the spec check on what is left.
    final named = widget.saved.name.trim().isEmpty
        ? _heard.values.toList()
        : relinkCandidates(
            saved: widget.saved,
            scanned: _heard.values,
            savedIds: _savedIds,
          );
    final keys = await _specKeys(named);
    if (!mounted) return;
    final candidates = relinkCandidates(
      saved: widget.saved,
      scanned: _heard.values,
      specKeys: keys,
      savedIds: _savedIds,
    );
    setState(() {
      _scanning = false;
      _candidates = candidates;
    });
    // One, and it was matched by name: that is the device. A nameless row
    // matched on its spec alone is always confirmed by the user.
    if (candidates.length == 1 && widget.saved.name.trim().isNotEmpty) {
      await _link(candidates.single);
    }
  }

  Future<void> _link(IoTDevice device) async {
    if (_linking) return;
    _window?.cancel();
    final ble = ref.read(bleServiceProvider);
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.maybeOf(context);
    // Everything ref-derived before the first await.
    final savedDevices = ref.read(savedDevicesProvider.notifier);
    final groups = ref.read(deviceGroupsProvider.notifier);
    final specChoices = ref.read(specChoicesProvider.notifier);
    final specChoiceMap = ref.read(specChoicesProvider);
    final savedDesigns = ref.read(savedDesignsStoreProvider);
    final panels = ref.read(panelResolutionCacheProvider);
    final health = ref.read(healthHistoryStoreProvider);
    final readings = ref.read(readingHistoryStoreProvider);
    final rabbitAir = ref.read(rabbitAirKeyStoreProvider);
    final credentials = ref.read(deviceCredentialStoreProvider);
    final directAtt = ref.read(directAttRouterProvider);
    setState(() => _linking = true);
    // Not awaited: a platform stream's cancel can wait on the generator
    // behind it, and nothing below depends on it having finished.
    unawaited(_scan?.cancel());
    _scan = null;
    await ble.stopScan().catchError((Object _) {});
    try {
      await relinkDevice(
        savedDevices: savedDevices,
        groups: groups,
        oldId: widget.saved.id,
        newId: device.id,
        newName: device.name,
        specChoices: specChoices,
        specChoiceMap: specChoiceMap,
        savedDesigns: savedDesigns,
        panelResolutions: panels,
        healthHistory: health,
        readingHistory: readings,
        rabbitAir: rabbitAir,
        credentials: credentials,
        directAtt: directAtt,
      );
    } on Object catch (e) {
      Log.ble.warning('re-link ${widget.saved.id} failed', error: e);
      if (!mounted) return;
      setState(() {
        _linking = false;
        _error = 'Could not move this device\'s saved settings. Try again.';
      });
      return;
    }
    // Backed out while the move was running: the row moved, but this route is
    // gone, and popping the navigator now would close whatever is under it.
    if (!mounted) return;
    messenger?.showSnackBar(
      SnackBar(
        content: Text(
          'Linked $_name to this phone. If it asks to pair, accept: pairing '
          'and saved keys stay on the phone they were made on.',
        ),
      ),
    );
    navigator.pop(device);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final several = _candidates.length > 1;
    final nameless = widget.saved.name.trim().isEmpty;
    final mustChoose =
        !_scanning && _candidates.isNotEmpty && (several || nameless);
    return Scaffold(
      appBar: AppBar(title: const Text('Find and re-link')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
          children: [
            Text(
              'This phone hasn\'t seen $_name yet. Keep it switched on and '
              'close by: once it is found, its saved name, groups and '
              'settings move over to it.',
              style: text.bodyMedium,
            ),
            const SizedBox(height: 20),
            if (_scanning || _linking)
              Semantics(
                liveRegion: true,
                child: Row(
                  children: [
                    const SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(strokeWidth: 2.5),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        _linking ? 'Linking…' : 'Looking for $_name…',
                        style: text.titleSmall,
                      ),
                    ),
                  ],
                ),
              ),
            if (_error != null) ...[
              Text(
                _error!,
                style: text.bodyMedium?.copyWith(color: scheme.error),
              ),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: _start,
                icon: const Icon(Icons.refresh),
                label: const Text('Scan again'),
              ),
            ] else if (!_scanning && !_linking && _candidates.isEmpty) ...[
              Semantics(
                liveRegion: true,
                child: Text(
                  'Couldn\'t find $_name.',
                  key: const ValueKey('relink-none'),
                  style: text.titleMedium,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Check it is powered on, in range, and not connected to '
                'another phone or its own app — a device that is in use '
                'stops advertising.',
                style: text.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: _start,
                icon: const Icon(Icons.refresh),
                label: const Text('Scan again'),
              ),
            ] else if (mustChoose) ...[
              Semantics(
                liveRegion: true,
                header: true,
                child: Text(
                  several
                      ? 'More than one device matches. Which is it?'
                      : 'Is this it?',
                  key: const ValueKey('relink-choose'),
                  style: text.titleMedium,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Strongest signal first — the nearest one is usually at the '
                'top.',
                style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
              ),
              const SizedBox(height: 8),
              for (final device in _candidates)
                Card(
                  margin: const EdgeInsets.only(bottom: 8),
                  child: ListTile(
                    key: ValueKey('relink-candidate-${device.id}'),
                    enabled: !_linking,
                    leading: const Icon(Icons.bluetooth),
                    title: Text(device.displayName),
                    subtitle: Text('Signal ${device.rssi} dBm'),
                    trailing: const Icon(Icons.link),
                    onTap: () => unawaited(_link(device)),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}
