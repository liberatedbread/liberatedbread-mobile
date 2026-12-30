// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';
import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, listEquals;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../core/apple_classic.dart';
import '../models/ble_discovered_service.dart';
import '../models/ble_advertisement.dart';
import '../models/iot_device.dart';
import '../models/svc_report.dart';
import '../providers/adopt_provider.dart';
import '../providers/ble_advertisement_provider.dart';
import '../providers/ble_provider.dart';
import '../providers/ble_system_devices_provider.dart'
    show isSystemConnectedSighting;
import '../providers/classic_link_provider.dart';
import '../providers/classic_printer_provider.dart';
import '../providers/device_description_provider.dart';
import '../providers/device_setup_help_provider.dart';
import '../providers/device_spec_match_provider.dart';
import '../providers/enphase_provider.dart';
import '../providers/entry_before_connect_provider.dart';
import '../providers/read_only_ble_provider.dart';
import '../providers/ha_provider.dart';
import '../providers/reading_history_provider.dart';
import '../providers/spec_codec_provider.dart';
import '../providers/saved_device_provider.dart';
import '../services/saved_device_store.dart';
import '../services/external_accessory_spp_service.dart'
    show externalAccessoryIdPrefix;
import '../widgets/announce.dart';
import '../widgets/entity_cards/entity_card_chrome.dart';
import 'relink_device_screen.dart';
import '../providers/scan_match_provider.dart';
import '../providers/spec_choice_provider.dart';
import '../providers/svc_report_provider.dart';
import '../services/ble_connect_within.dart';
import '../services/ble_keep_alive.dart';
import '../services/ble_service.dart';
import '../services/reading_recorder.dart';
import '../services/spec_codec.dart'
    show BleAutoReplyDto, BleHandshakeDto, CatalogueSpec, SafetyAdvisoryDto;
import '../widgets/ad_banner_bar.dart';
import '../widgets/classic_device_panel.dart';
import '../widgets/classic_printer_setup_panel.dart';
import '../widgets/device_control_panel.dart';
import '../widgets/enphase_setup_panel.dart';
import '../widgets/read_only_ble_panels.dart';
import '../widgets/safety_advisory_gate.dart';
import '../widgets/saved_record_actions.dart';
import '../widgets/unexpected_services_banner.dart';
import '../widgets/radar_scanner.dart';
import '../core/error_text.dart';
import '../core/log.dart';
import '../core/vendor_names.dart';
import '../widgets/rabbit_air_setup_info_panel.dart';
import 'device_type_picker_screen.dart';
import 'find_device_screen.dart';
import 'setup_instructions_screen.dart';

enum _ScreenState {
  connecting,
  discovering,
  ready,
  error,
  disconnected,
  ownPanel,
}

/// The panel some device types have to themselves in place of the GATT
/// controls. Its client opens its own link, on its own terms, so this screen
/// must not connect to such a device.
@immutable
class _OwnPanel {
  final String specKey;
  final String category;

  /// The app bar's status line while it shows.
  final String status;
  final Widget Function(IoTDevice device) build;

  _OwnPanel.enphase(this.specKey)
    : category = 'energy',
      status = 'XBee Bluetooth',
      build = ((device) => EnphaseSetupPanel(device: device, specKey: specKey));

  _OwnPanel.readOnly(ReadOnlyBleProfile profile)
    : specKey = profile.specKey,
      category = profile.category,
      status = 'Read-only',
      build = ((device) => ReadOnlyBlePanel(device: device, profile: profile));

  _OwnPanel.classicPrinter(ClassicPrinterProfile profile)
    : specKey = profile.specKey,
      category = 'printer',
      status = 'Bluetooth Classic',
      build = ((device) => ClassicPrinterSetupPanel(
        device: device,
        specYaml: profile.specYaml,
        specKey: profile.specKey,
        protocolHandler: profile.protocolHandler,
      ));

  _OwnPanel.classicStream(ClassicStreamProfile profile)
    : specKey = profile.specKey,
      category = profile.category ?? 'other',
      status = 'Bluetooth Classic',
      build = ((device) => ClassicDevicePanel(
        address: device.id,
        name: device.displayName,
        profile: profile,
        save: true,
      ));

  /// The panel of [entry]'s type, or null for the many that have none.
  static _OwnPanel? of(CatalogueSpec entry) {
    if (enphaseKeyOf(entry) case final key?) return _OwnPanel.enphase(key);
    if (readOnlyProfileOf(entry) case final profile?) {
      return _OwnPanel.readOnly(profile);
    }
    if (classicProfileOf(entry) case final profile?) {
      return _OwnPanel.classicPrinter(profile);
    }
    if (classicStreamFoundOverBle(entry) case final profile?) {
      return _OwnPanel.classicStream(profile);
    }
    return null;
  }
}

/// How long the screen keeps retrying a connect the device did not answer.
///
/// One platform attempt is 15 s (see `connectTimeoutAttempt` in
/// real_ble_service.dart, kept short because flutter_blue_plus holds its
/// global mutex for the whole wait), and a single attempt was all the screen
/// made: the Airthings Wave, which took about a minute on the user's phone,
/// needed three or four manual Retry taps, each answered with "Could not
/// connect — move closer". A minute is the shape the Airthings spec's own
/// reference client budgets (`scan_timeout_s: 60`); the spec's `timing`
/// block is not parsed anywhere in the app, so the ceiling lives here.
const deviceConnectBudget = Duration(seconds: 60);

/// The breather between one timed-out connect attempt and the next.
const deviceConnectRetryPause = Duration(seconds: 1);

/// How many times the screen starts the whole connect + discover over by
/// itself after a failure that was not a timeout, before showing the error.
///
/// BLE connects fail transiently far more often than they fail for good:
/// Android's catch-all GATT 133, BlueZ's `le-connection-abort-by-local`, a
/// discovery the stack gives up on halfway, a peripheral still releasing the
/// previous central's link. The identical attempt a second later usually
/// works, so the user was tapping Retry for something the screen could do.
/// Two, with a growing pause between, inside [deviceConnectBudget]: enough
/// to ride out a flaky stack, few enough that a device which really is gone
/// still reaches the error card in seconds.
const deviceConnectAutoRetries = 2;

/// When the connecting screen starts saying that this can take a while.
///
/// Late enough that a quick connect (the GVH5075 answers in 2-3 s) never
/// flashes it, early enough that a slow one is explained before it looks
/// hung.
const slowConnectHintAfter = Duration(seconds: 5);

/// Thrown by [runBleHandshake] when [abort] completed before the handshake
/// did. Not a failure of the device or the spec: the link is gone (or the
/// screen is), and the steps that had not run yet were not run.
class BleHandshakeAborted implements Exception {
  const BleHandshakeAborted();
}

/// Execute a spec's connect-time handshake, step by step, and hand back the
/// notification subscriptions it opened.
///
/// A thin executor ON PURPOSE. Every decision — which steps exist, what order
/// they run in, which service each characteristic lives under, and which of
/// them can be carried out at all — was made in Rust from the spec's
/// `initialization` blocks; this loop holds none of it. What it does own is
/// the two things only a client can: the BLE calls, and the subscriptions'
/// lifetime, which is the connection's (the caller cancels them when the link
/// goes).
///
/// Within one step the order is subscribe, write, read, wait: a step that
/// opens notifications is opening them for what follows, and a step that both
/// writes and reads (SpotLED's `04 14 00 00`) is reading the answer to its
/// own write.
///
/// A step that fails STOPS the handshake — the steps are ordered because they
/// depend on each other, and running the rest against a device that refused
/// step two is how a half-initialized device comes to look initialized. The
/// throw carries no list back, so anything this opened before it is cancelled
/// here rather than left running with no owner.
///
/// [onNotification] gets everything the opened streams carry, for as long as
/// they are open, except the questions answered here.
@visibleForTesting
Future<List<StreamSubscription<List<int>>>> runBleHandshake({
  required BleService ble,
  required String deviceId,
  required BleHandshakeDto handshake,
  Future<void>? abort,
  void Function(String serviceUuid, String charUuid, List<int> value)?
  onNotification,
}) async {
  // Checked between steps and raced against each delay. A write or a read
  // already in flight cannot be recalled, but the step after it is not
  // started: a drop during step one of a SpotLED's three-write handshake
  // used to leave steps two and three writing to a dead link, each waiting
  // out a BLE timeout, before the screen could show what the watcher had
  // known since the drop.
  var aborted = false;
  unawaited(abort?.then((_) => aborted = true));
  // Prose, not instructions: schlage's session resumption is a fresh SPAKE2
  // exchange per connect and no spec can hold its bytes. Said out loud rather
  // than silently skipped, because "the handshake ran" and "the executable
  // part of the handshake ran" are different claims.
  for (final described in handshake.described) {
    Log.ble.warning(
      'the spec asks for a handshake step this app cannot perform on '
      '$deviceId: $described',
    );
  }
  final opened = <StreamSubscription<List<int>>>[];
  final announced = <BleAutoReplyDto>{};
  try {
    for (final step in handshake.steps) {
      if (aborted) throw const BleHandshakeAborted();
      final serviceUuid = step.serviceUuid;
      if (serviceUuid == null) {
        // No service declares the characteristic and the step named no owner,
        // so there is nothing to address the operation to. Skipped rather
        // than guessed: a write to the wrong service is not a handshake.
        Log.ble.warning(
          'skipping a handshake step on $deviceId: no service declares '
          '${step.characteristicUuid}',
        );
        continue;
      }
      if (step.subscribe) {
        opened.add(
          ble
              .subscribeCharacteristic(
                deviceId,
                serviceUuid,
                step.characteristicUuid,
              )
              .listen(
                // What the spec asks for is that notifications be RUNNING;
                // the service's own ring keeps what arrives for whoever wants
                // it later. All that is acted on here is a question the
                // device drops the link over when nobody answers.
                (value) {
                  final answered = _answerDevice(
                    ble,
                    deviceId,
                    handshake.replies,
                    step.characteristicUuid,
                    value,
                    announced,
                  );
                  if (answered) return;
                  onNotification?.call(
                    serviceUuid,
                    step.characteristicUuid,
                    value,
                  );
                },
                onError: (Object e) => Log.ble.debug(
                  'handshake notification on ${step.characteristicUuid}: $e',
                ),
              ),
        );
      }
      final write = step.write;
      if (write != null) {
        await ble.writeCharacteristic(
          deviceId,
          serviceUuid,
          step.characteristicUuid,
          write,
        );
      }
      if (step.read) {
        await ble.readCharacteristic(
          deviceId,
          serviceUuid,
          step.characteristicUuid,
        );
      }
      if (step.delayMs > 0) {
        final delay = Future<void>.delayed(
          Duration(milliseconds: step.delayMs),
        );
        await (abort == null ? delay : Future.any<void>([delay, abort]));
        if (aborted) throw const BleHandshakeAborted();
      }
    }
  } catch (_) {
    for (final sub in opened) {
      unawaited(sub.cancel());
    }
    rethrow;
  }
  return opened;
}

/// Send what [replies] says answers [value], if it is a question at all, and
/// say whether it was one.
///
/// A keep-alive comes every few seconds for as long as the link is up, so only
/// the first of each kind is logged; [announced] holds the ones that were.
///
/// Never throws: a reply that fails is asked for again within seconds, and a
/// link that has gone is the connection watcher's to report.
bool _answerDevice(
  BleService ble,
  String deviceId,
  List<BleAutoReplyDto> replies,
  String characteristicUuid,
  List<int> value,
  Set<BleAutoReplyDto> announced,
) {
  for (final reply in replies) {
    final prefix = reply.prefix;
    if (reply.notifyCharacteristicUuid != characteristicUuid ||
        value.length < prefix.length ||
        !listEquals(value.sublist(0, prefix.length), prefix)) {
      continue;
    }
    if (announced.add(reply)) {
      Log.ble.debug(
        '$deviceId asked ${describeFrame(value)}; answering it, now and '
        'each time it asks again',
      );
    }
    unawaited(
      ble
          .writeCharacteristic(
            deviceId,
            reply.serviceUuid,
            reply.writeCharacteristicUuid,
            reply.write,
          )
          .catchError(
            (Object e) => Log.ble.debug(
              'could not answer $deviceId when it asked '
              '${describeFrame(value)}',
              error: e,
            ),
          ),
    );
    return true;
  }
  return false;
}

class DeviceScreen extends ConsumerStatefulWidget {
  final IoTDevice device;

  const DeviceScreen({super.key, required this.device});

  @override
  ConsumerState<DeviceScreen> createState() => _DeviceScreenState();
}

class _DeviceScreenState extends ConsumerState<DeviceScreen> {
  /// How long the connect path waits for the spec match before opening the
  /// screen without having run the device's handshake. See
  /// [_runSpecHandshake].
  static const _specMatchWait = Duration(seconds: 3);

  /// Set by the first Disconnect tap; see onDisconnect.
  bool _leaving = false;

  _ScreenState _state = _ScreenState.connecting;
  // Set when "Find device" started the current connect attempt: the
  // find screen needs a live link for its RSSI ping, so from the failed and
  // disconnected states finding is connect-first. Cleared on failure — a
  // later manual Retry must not surprise-open the find screen.
  bool _openFindWhenReady = false;
  String? _error;

  /// The connect failed because this phone has never heard the identifier:
  /// a row restored from another phone's backup, or one the OS has since
  /// re-minted. Retry cannot fix that; "Find and re-link" can.
  bool _unheard = false;
  List<BleDiscoveredService> _services = [];
  late final BleService _bleService;
  StreamSubscription<BleConnectionState>? _connSub;

  /// Set in [_ScreenState.ownPanel], and only then.
  _OwnPanel? _ownPanel;

  /// This screen's own link closing to make way for [_ownPanel], which opens
  /// another to the same device as soon as it shows.
  Future<void>? _linkClosing;

  /// The type whose connect-time handshake this link has had, or been spared
  /// for having none.
  String? _handshakeOf;

  /// Notification streams the spec's connect-time handshake asked to be
  /// opened, held for the life of THIS connection. A handshake that says
  /// `subscribe` means "have notifications running before anything else
  /// happens" (SmartDawn opens both of its DDP channels first), so the
  /// subscriptions cannot be dropped the moment the handshake returns — and
  /// they have to go when the link does, or the next connect stacks another
  /// set on top.
  final List<StreamSubscription<List<int>>> _handshakeSubs = [];

  /// What this connection goes on sending so that the device does not hang up.
  List<Timer> _keepAlives = const [];

  /// Completed to stop a handshake in flight: by the connection watcher when
  /// the link drops, and by _cleanupConnection when the screen leaves.
  Completer<void>? _handshakeAbort;

  /// The bounded wait for the spec match, and the deadline that bounds it.
  ///
  /// Owned as fields rather than left inside a `Future.timeout` because both
  /// have to be let go when the screen is: a timer still pending after the
  /// tree is disposed is a leak (and a test failure), and a wait nothing
  /// completes would strand [_connect] mid-flight — with the link it
  /// established never torn down.
  Completer<SpecMatchOutcome>? _matchGate;
  Timer? _matchDeadline;
  // Watches the spec match for the connected device and records the outcome
  // (category + spec key) on the saved-device record, so grouping can
  // classify this device while it is out of range. A listener rather than a
  // one-shot read: the user answering the spec chooser resolves the same
  // family later, and that answer must be captured too.
  ProviderSubscription<AsyncValue<SpecMatchOutcome>>? _matchSub;

  /// The matched spec's category and identity, captured from [_matchSub] so the
  /// device-targeted ad banner (e.g. label-roll supplies for a BLE thermal
  /// label printer) can be shown here — those specs open THIS screen, which had
  /// no ad bar, so their promos never surfaced. Null until a spec matches.
  String? _adCategory;
  String? _adSpecKey;

  /// The in-flight saved-record write from [_connect]'s `touch()`. The spec
  /// match listener awaits it before `recordMatch`, because the two write the
  /// same record and recordMatch treats "not saved yet" as "never saved".
  /// Errors are already swallowed at the source, so awaiting cannot throw.
  Future<void>? _saveInFlight;
  // True once connect() has established a link we still own. Guards teardown so
  // exactly one disconnect() runs per established connection.
  bool _connected = false;

  /// The generation whose `connect()` call is still waiting on the platform,
  /// or null.
  ///
  /// dispose() used to disconnect only once [_connected] was set, which is
  /// after connect() returns: backing out of "Connecting..." cancelled
  /// nothing, the abandoned attempt kept flutter_blue_plus's global mutex
  /// for up to 15 s, and the next device the user tapped sat on
  /// "Connecting..." behind it doing nothing.
  int? _connectInFlight;

  /// Whole seconds since the current [_connect] started, ticked by
  /// [_elapsedTicker] while connecting or discovering. Drives both the
  /// progress screen's "this can take a while" line and the retry budget.
  int _elapsedSeconds = 0;
  Timer? _elapsedTicker;

  /// The pause between timed-out attempts, owned so dispose() can end it: a
  /// bare Future.delayed would outlive the screen as a pending timer.
  Timer? _retryPauseTimer;
  Completer<void>? _retryPause;

  /// Automatic restarts of the current connect after a transient failure;
  /// reset by every connect the user or the watcher starts. See
  /// [deviceConnectAutoRetries].
  int _autoRetries = 0;

  /// Bumped by every [_connect]. Retry, Try-to-find and the reconnect the
  /// connection watcher fires all call it, and nothing stopped a second call
  /// from overlapping the first: the older attempt was left suspended inside
  /// `connect()` or `discoverServices()`, and when it finally resolved it
  /// carried on as though it owned the screen — worst of all in its catch,
  /// where `_cleanupConnection()` tore down the link the NEWER attempt had
  /// just established and then painted the error state over a working
  /// screen. An attempt that is no longer the current one does not setState
  /// and does not touch the newer attempt's state. If its own connect()
  /// SUCCEEDED it releases the one claim that call took, and nothing more:
  /// RealBleService counts one claim per successful connect(), so a stale
  /// success that just returned left two claims behind one `_connected`, and
  /// the screen's single disconnect() on leaving only decremented — the
  /// peripheral stayed connected (and stopped advertising) until the app
  /// died.
  int _connectGeneration = 0;

  /// Whether a newer [_connect] has taken over from the attempt that started
  /// at [generation].
  bool _superseded(int generation) => generation != _connectGeneration;

  @override
  void initState() {
    super.initState();
    _bleService = ref.read(bleServiceProvider);
    // Before anything can ask what this device is. Once it is connected it
    // says none of this again.
    if (_wasHeard) {
      ref
          .read(bleAdvertisementsProvider)
          .note(widget.device.id, BleAdvertisement.of(widget.device));
    }
    _selectTransport();
  }

  /// Whether what came with the device is what it advertised. For one that iOS
  /// lists because another app holds it, the services are out of its GATT
  /// table, and to have heard a service says more than to find it there.
  bool get _wasHeard => !isSystemConnectedSighting(widget.device);

  /// What the special panels are asked about this device: its id, for the type
  /// already tied to it, and what it advertised.
  BeforeConnect get _beforeConnect => BeforeConnect(
    deviceId: widget.device.id,
    identity: ref.read(scanIdentityOfProvider)(widget.device),
  );

  /// What to keep of the advertisement with the saved record, so opening this
  /// device from Saved knows it by the same evidence: the payload bytes that
  /// say what it is, and none of the rest (see [SavedDevice.advertised]).
  BleAdvertisement? get _advertisedToSave {
    if (!_wasHeard) return null;
    final identity = ref.read(scanIdentityOfProvider)(widget.device);
    final kept = BleAdvertisement(
      serviceUuids: identity.serviceUuids,
      companyIds: identity.companyIds,
      manufacturerData: identity.manufacturerData,
    );
    return kept.isEmpty ? null : kept;
  }

  void _selectTransport() {
    final panel = _findOwnPanel();
    if (panel == null) {
      unawaited(_connect());
    } else {
      _showOwnPanel(panel);
    }
  }

  /// The panel this device's type has to itself, by all that is known of it
  /// without connecting.
  _OwnPanel? _findOwnPanel() {
    try {
      final entry = ref.read(entryBeforeConnectProvider(_beforeConnect));
      return entry == null ? null : _OwnPanel.of(entry);
    } on Object catch (e) {
      Log.ble.debug('BLE transport selection failed', error: e);
    }
    return null;
  }

  /// No setState of its own: initState calls this too.
  void _showOwnPanel(_OwnPanel panel) {
    _ownPanel = panel;
    _state = _ScreenState.ownPanel;
    _adCategory = panel.category;
    _adSpecKey = panel.specKey;
  }

  /// Give up this screen's own link, or its attempt at one, for [panel].
  void _switchToOwnPanel(_OwnPanel panel) {
    _connectGeneration++;
    _linkClosing = _cleanupConnection().timeout(
      const Duration(seconds: 5),
      onTimeout: () {},
    );
    // Not left to the panel, which waits for the device to answer it: a group
    // goes by the record.
    unawaited(_recordMatch(panel.specKey, category: panel.category));
    setState(() => _showOwnPanel(panel));
  }

  /// Open the panel [chosen]'s type has to itself, if it has one.
  ///
  /// Usually that was settled before connecting. Not when the device's
  /// services are what gave it away, or the catalogue was still loading when
  /// it was opened: then the generic controls would have taken over a device
  /// only its own handler may talk to.
  bool _openedOwnPanel(MatchedSpec chosen) {
    final specs = ref.read(specCatalogueProvider).valueOrNull?.specs;
    if (specs == null) return false;
    final entry = specEntriesByKey(specs)[specKeyFor(chosen.spec)];
    final panel = entry == null ? null : _OwnPanel.of(entry);
    if (panel == null) return false;
    _switchToOwnPanel(panel);
    return true;
  }

  /// The user has said what this device is, or has taken that back.
  ///
  /// The controls follow by themselves, being drawn from the match. This is
  /// for the types with a panel of their own: to open it, or to leave it.
  void _onTypeAnswered() {
    // Forgetting a device forgets its type too, which is no reason to
    // connect to it again.
    if (_forgetting) return;
    final panel = _findOwnPanel();
    if (panel?.specKey == _ownPanel?.specKey) return;
    if (panel != null) return _switchToOwnPanel(panel);
    setState(() {
      _ownPanel = null;
      _state = _ScreenState.connecting;
      _adCategory = null;
      _adSpecKey = null;
    });
    unawaited(_connect());
  }

  /// Whether this screen was opened for an Apple-certified accessory rather
  /// than a BLE peripheral: its id is not something CoreBluetooth can
  /// connect to, so the GATT path must never be tried for it.
  bool get _isExternalAccessory =>
      widget.device.id.startsWith(externalAccessoryIdPrefix);

  /// Open a certified accessory as the Classic printer it is.
  ///
  /// [_selectTransport] does this synchronously when the catalogue is
  /// already loaded and names the printer. This is the rest: wait for the
  /// catalogue, then take the saved spec, the catalogue's match, or — for an
  /// accessory iOS has already said speaks Brother's protocol — the family
  /// in its name.
  Future<void> _openExternalAccessory() async {
    final generation = ++_connectGeneration;
    // initState reaches here synchronously: no setState before a first await.
    await Future<void>.value();
    if (_superseded(generation) || !mounted) return;
    setState(() {
      _state = _ScreenState.connecting;
      _error = null;
      _unheard = false;
    });
    ClassicPrinterProfile? profile;
    try {
      final catalogue = await ref.read(specCatalogueProvider.future);
      if (_superseded(generation) || !mounted) return;
      final request = _beforeConnect;
      try {
        await ref
            .read(scanGuessProvider(request.identity).future)
            .timeout(_specMatchWait);
      } on Object catch (e) {
        Log.ble.debug('no catalogue match for the accessory: $e');
      }
      if (_superseded(generation) || !mounted) return;
      final entry = ref.read(entryBeforeConnectProvider(request));
      profile =
          (entry == null ? null : classicProfileOf(entry)) ??
          classicProfileForAccessoryName(widget.device.name, catalogue.specs);
    } on Object catch (e) {
      Log.ble.warning('accessory ${widget.device.id}: no catalogue', error: e);
    }
    if (_superseded(generation) || !mounted) return;
    setState(() {
      if (profile != null) {
        _showOwnPanel(_OwnPanel.classicPrinter(profile));
      } else {
        _error =
            'This accessory is connected to the phone, but it is not a '
            'printer this app knows how to drive.';
        _state = _ScreenState.error;
      }
    });
  }

  /// [autoRetry] is the screen restarting its own failed attempt: it keeps
  /// the attempt's clock and retry count rather than starting both afresh.
  Future<void> _connect({bool autoRetry = false}) async {
    if (_isExternalAccessory) return _openExternalAccessory();
    final generation = ++_connectGeneration;
    if (!autoRetry) _autoRetries = 0;
    // Drop any connection this screen still owns + cached services first, so a
    // retry or reconnect doesn't run against an already-connected peripheral
    // with a stale service cache.
    await _cleanupConnection();
    // Even the teardown is an await: a second tap during it supersedes us
    // before we have started.
    if (_superseded(generation) || !mounted) return;

    setState(() {
      _state = _ScreenState.connecting;
      _error = null;
      _unheard = false;
    });
    // The pause before an automatic retry held the state at connecting, so
    // the ticker is still running and the budget still counting.
    if (!autoRetry || _elapsedTicker == null) _startElapsedTicker();

    try {
      if (!await _connectRetryingTimeouts(generation)) return;
      // A newer attempt is driving now. Release the claim THIS call took
      // (see [_connectGeneration]); the newer attempt holds its own. With
      // RealBleService the newer connect is queued behind this one, so this
      // usually tears the link down and the newer attempt connects afresh
      // — one extra reconnect in a rare race, instead of a leaked link.
      if (_superseded(generation)) {
        await _bleService
            .disconnect(widget.device.id)
            .catchError((Object _) {});
        return;
      }
      // We now own a live connection — record it BEFORE the mounted check so an
      // unmount-during-connect still tears it down instead of leaking it.
      _connected = true;

      // If the screen was disposed while connect() was in flight, dispose()
      // couldn't disconnect (the peripheral wasn't connected yet); clean up the
      // now-live connection here instead of leaving it ownerless.
      if (!mounted) {
        await _cleanupConnection();
        return;
      }
      // Give the HA forwarder a friendly name for this device's entities.
      ref
          .read(haForwarderProvider)
          .noteDeviceName(widget.device.id, widget.device.displayName);

      // Persist on a *successful* connect, not on discovery: History should
      // list devices the user actually paired with, not everything that ever
      // appeared in a scan. Fire-and-forget — a preferences write failure must
      // not take down a live connection.
      //
      // The try/catch is what makes that true. `catchError` only covers the
      // returned future, and the first `ref.read` here builds the notifier,
      // which reads the store synchronously — so an unreadable store throws
      // *before* there is a future to attach to, straight out into the connect
      // path's own catch, and the user sees a connection that worked reported
      // as one that failed.
      try {
        // Kept, not just fired: the spec-match listener awaits this before
        // recordMatch, so the two writes can't race (see [_saveInFlight]).
        _saveInFlight = ref
            .read(savedDevicesProvider.notifier)
            .touch(
              id: widget.device.id,
              name: widget.device.displayName,
              seenAt: DateTime.now(),
              advertised: _advertisedToSave,
            )
            .catchError((Object _) {});
      } catch (e) {
        Log.ble.warning(
          'could not record ${widget.device.id} in saved devices',
          error: e,
        );
      }
      _watchConnection();
      setState(() => _state = _ScreenState.discovering);

      final services = await _bleService.discoverServices(widget.device.id);

      if (_superseded(generation)) return;
      // Same hazard as above: discovery can return after unmount.
      if (!mounted) {
        await _cleanupConnection();
        return;
      }
      // The spec's own handshake, BEFORE the controls exist — six vendored
      // specs declare one ("ordered handshake / setup steps executed after
      // connecting and before normal commands", in the schema's words) and
      // until this nothing ran them, so a SpotLED panel's first tap went out
      // without the three writes the device is waiting for. Never fatal: a
      // handshake that fails is a device that may ignore its commands, and a
      // screen that refuses to open is a device that certainly does.
      await _runSpecHandshake(services, generation);
      if (_superseded(generation)) return;
      if (!mounted) {
        await _cleanupConnection();
        return;
      }
      // A drop the watcher recorded DURING the handshake — a spec's delayMs
      // sleeps run for seconds — stays on screen. _watchConnection flips
      // _state to disconnected on the event and nothing after this point would
      // ever flip it back, so painting `ready` over it showed "Connected · N
      // services" and live controls on a dead link, with no way to reconnect
      // and every control failing one by one.
      if (_state == _ScreenState.disconnected || !_connected) return;
      setState(() {
        _services = services;
        _state = _ScreenState.ready;
      });
      if (_linkDropped) {
        _linkDropped = false;
        announce(context, '${widget.device.displayName} reconnected');
      }
      _watchSpecMatch(services);
      if (_openFindWhenReady) {
        _openFindWhenReady = false;
        _openFind();
      }
    } catch (e) {
      // A stale attempt's failure is not the screen's failure. Returning
      // here is the whole point of the generation: `_cleanupConnection()`
      // below would disconnect the peripheral the newer attempt is using,
      // and the setState after it would replace a connected screen with
      // "Could not connect to this device."
      if (_superseded(generation)) return;
      // Drop any half-open link + cached services so the error path / Retry
      // starts from a clean slate (no-op if we never connected).
      await _cleanupConnection();
      if (!mounted) {
        _openFindWhenReady = false;
        return;
      }
      // A link that dropped during discovery is a device that hung up, not a
      // connect that failed: the watcher had already painted "Device
      // disconnected" and this catch used to overwrite it with "Could not
      // connect to this device" — for the GVH5075, which closes an idle
      // link ~12 s after connecting, on a connect that had worked. Checked
      // both ways because either can arrive first: the service's typed drop,
      // or the watcher's state event.
      if (e is BleLinkDroppedException || _state == _ScreenState.disconnected) {
        _openFindWhenReady = false;
        final alreadyShown = _state == _ScreenState.disconnected;
        setState(() {
          _error = null;
          _state = _ScreenState.disconnected;
        });
        // The watcher announces the drops it paints; this is the one it did
        // not see first.
        if (!alreadyShown) {
          _linkDropped = true;
          announce(
            context,
            '${widget.device.displayName} disconnected',
            assertive: true,
          );
        }
        return;
      }
      // A failure that is not an answer gets the identical attempt again
      // before the error card: see [deviceConnectAutoRetries]. A timeout
      // reaching here has already spent the budget, so the budget check
      // also keeps those from being retried twice over.
      if (_autoRetries < deviceConnectAutoRetries &&
          _elapsedSeconds < deviceConnectBudget.inSeconds &&
          isTransientConnectFailure(e)) {
        _autoRetries++;
        Log.ble.info(
          'connect ${widget.device.id} failed after ${_elapsedSeconds}s; '
          'trying again ($_autoRetries of $deviceConnectAutoRetries)',
          error: e,
        );
        setState(() => _state = _ScreenState.connecting);
        await _pauseBeforeRetry(deviceConnectRetryPause * _autoRetries);
        if (_superseded(generation) || !mounted) return;
        unawaited(_connect(autoRetry: true));
        return;
      }
      _openFindWhenReady = false;
      final String message;
      if (e is TimeoutException) {
        Log.ble.warning(
          'connect ${widget.device.id}: no answer in ${_elapsedSeconds}s',
          error: e,
        );
        // Said as what happened. "Move closer" was the only advice a plain
        // timeout got, and for a device that is asleep between
        // advertisements or held by another phone it is the wrong one.
        message =
            'No answer from this device within $_elapsedSeconds s. It may '
            'be asleep, out of range, or connected to another phone. '
            'Try again.';
      } else {
        message = friendlyErrorText(
          e,
          context: 'connect/discover ${widget.device.id}',
          fallback:
              'Could not connect to this device. Move closer, check '
              'it is powered on, then try again.',
        );
      }
      setState(() {
        _error = message;
        _unheard = e is BleDeviceUnheardException;
        _state = _ScreenState.error;
      });
    }
  }

  /// Connect, trying again while the device has not answered and the screen
  /// is still showing the attempt, up to [deviceConnectBudget].
  ///
  /// Only a timeout is retried. A refusal, Bluetooth being off or an
  /// identifier CoreBluetooth has forgotten are answers, and asking again
  /// for a minute would only hide them. Returns false when the attempt
  /// stopped between tries with no link — a newer attempt took over or the
  /// screen left — and throws the last error when it gave up.
  Future<bool> _connectRetryingTimeouts(int generation) async {
    while (true) {
      _connectInFlight = generation;
      try {
        await _bleService.connect(widget.device.id);
        return true;
      } on TimeoutException {
        if (_superseded(generation) || !mounted) rethrow;
        if (_elapsedSeconds >= deviceConnectBudget.inSeconds) rethrow;
        Log.ble.info(
          'no answer from ${widget.device.id} after ${_elapsedSeconds}s; '
          'trying again',
        );
      } finally {
        if (_connectInFlight == generation) _connectInFlight = null;
      }
      await _pauseBeforeRetry();
      if (_superseded(generation) || !mounted) return false;
    }
  }

  Future<void> _pauseBeforeRetry([Duration length = deviceConnectRetryPause]) {
    // Ends an older attempt's pause first (it then sees it was superseded):
    // left running, its timer would cut THIS pause short.
    _endRetryPause();
    final pause = _retryPause = Completer<void>();
    _retryPauseTimer = Timer(length, _endRetryPause);
    return pause.future;
  }

  void _endRetryPause() {
    _retryPauseTimer?.cancel();
    _retryPauseTimer = null;
    final pause = _retryPause;
    _retryPause = null;
    if (pause != null && !pause.isCompleted) pause.complete();
  }

  /// Count the seconds of this attempt, from zero, for as long as the screen
  /// is connecting or discovering. Stops itself on any other state.
  void _startElapsedTicker() {
    _elapsedTicker?.cancel();
    _elapsedSeconds = 0;
    _elapsedTicker = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted ||
          (_state != _ScreenState.connecting &&
              _state != _ScreenState.discovering)) {
        timer.cancel();
        if (identical(_elapsedTicker, timer)) _elapsedTicker = null;
        return;
      }
      setState(() => _elapsedSeconds++);
    });
  }

  /// Push the hot/cold locator for the (connected) device. One method for
  /// both entrances — the connected header's button and the try-to-find path
  /// out of the failed/disconnected states — so they cannot drift.
  void _openFind() {
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => FindDeviceScreen(
          deviceId: widget.device.id,
          deviceName: widget.device.displayName,
          services: _services,
        ),
      ),
    );
  }

  /// Connect, then open the find screen — the find affordance for the states
  /// with no link to measure. "Try", honestly: if the device is genuinely out
  /// of range the connect fails and the error state says so, which is itself
  /// the answer to "is it near me".
  Future<void> _tryToFind() {
    _openFindWhenReady = true;
    return _connect();
  }

  /// The saved row this screen was opened for, when its identifier is one
  /// this phone cannot resolve — the case "Find and re-link" exists for.
  SavedDevice? get _relinkable {
    if (!_unheard) return null;
    return ref
        .read(savedDevicesProvider)
        .where((d) => d.id == widget.device.id)
        .firstOrNull;
  }

  /// Scan for the device under whatever identifier it has on this phone,
  /// move the saved row to it, and open that.
  Future<void> _relink(SavedDevice saved) async {
    final navigator = Navigator.of(context);
    final found = await navigator.push<IoTDevice>(
      MaterialPageRoute<IoTDevice>(
        builder: (_) => RelinkDeviceScreen(saved: saved),
      ),
    );
    if (found == null || !mounted) return;
    // A new screen rather than a new id on this one: every provider and
    // subscription here is keyed by the identifier that just stopped
    // existing.
    await navigator.pushReplacement(
      MaterialPageRoute<void>(builder: (_) => DeviceScreen(device: found)),
    );
  }

  /// Open the matched spec's pairing/troubleshooting instructions. Read-only
  /// prose, so it is safe from an error state with no live link — for many
  /// devices its rejoin note ("a phone is still holding the one connection") is
  /// the actual answer to why the connect just failed.
  void _openSetupHelp(DeviceSetupHelp help) {
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => SetupInstructionsScreen(
          deviceName: help.deviceName,
          instructions: help.instructions,
        ),
      ),
    );
  }

  /// Cut a handshake in flight short; idempotent.
  void _abortHandshake() {
    final abort = _handshakeAbort;
    if (abort != null && !abort.isCompleted) abort.complete();
  }

  /// Tear down the connection this screen owns: cancel the connection-state
  /// subscription and, if we established a link, disconnect it. Idempotent via
  /// the [_connected] guard so the unmount-cleanup and dispose() paths can't
  /// double-disconnect. Shared by the unmounted, discovery-failure, retry, and
  /// dispose paths so they all tear down identically.
  Future<void> _cleanupConnection() async {
    _abortHandshake();
    // Cancel is fire-and-forget: it synchronously stops delivery, and awaiting
    // subscription teardown can stall inside the widget-test fake zone.
    unawaited(_connSub?.cancel());
    _connSub = null;
    _matchSub?.close();
    _matchSub = null;
    _releaseMatchWait();
    _endHandshakeSubs();
    _handshakeOf = null;
    if (_connected) {
      _connected = false;
      await _bleService.disconnect(widget.device.id).catchError((Object _) {});
    }
  }

  /// The device is being forgotten: this screen is only waiting to close.
  bool _forgetting = false;

  /// Leave the device alone, and its record, before the record goes. A panel
  /// of its own and the controls save it too, so they are taken down first.
  Future<void> _letGo() async {
    if (!mounted) return;
    _connectGeneration++;
    setState(() => _forgetting = true);
    await WidgetsBinding.instance.endOfFrame;
    await _cleanupConnection();
    await _saveInFlight;
  }

  void _endKeepAlives() {
    for (final timer in _keepAlives) {
      timer.cancel();
    }
    _keepAlives = const [];
  }

  /// Let go of what the handshake left running: its subscriptions, and the
  /// writes that follow it.
  void _endHandshakeSubs() {
    _endKeepAlives();
    for (final sub in _handshakeSubs) {
      unawaited(sub.cancel());
    }
    _handshakeSubs.clear();
  }

  /// Stop waiting for the spec match: cancel the deadline and let whoever is
  /// awaiting it through with no spec.
  ///
  /// Both halves matter. The timer must not outlive the tree; and the wait
  /// must be COMPLETED rather than abandoned, because [_connect] suspends on
  /// it while owning a live connection it tears down on the way out.
  void _releaseMatchWait() {
    _matchDeadline?.cancel();
    _matchDeadline = null;
    final gate = _matchGate;
    _matchGate = null;
    if (gate != null && !gate.isCompleted) {
      gate.complete(const SpecMatchOutcome.none());
    }
  }

  /// Wait for the match, and run its handshake before the controls open.
  ///
  /// The handshake is the SPEC's, and the match is where the spec comes from
  /// — the same cached family entry the control panel reads, so it costs no
  /// extra FFI.
  Future<void> _runSpecHandshake(
    List<BleDiscoveredService> services,
    int generation,
  ) async {
    if (services.isEmpty) return;
    try {
      // Bounded, and both bounds answer the same way — no spec, no handshake,
      // open the screen. The match is what the control panel is waiting on
      // too, so waiting for it costs the user nothing they were not already
      // waiting for; but a catalogue that never resolves (an asset read that
      // hangs) must not hold a connected device behind a spinner, and a
      // handshake skipped is exactly where this device was yesterday.
      final gate = _matchGate = Completer<SpecMatchOutcome>();
      void settle([SpecMatchOutcome outcome = const SpecMatchOutcome.none()]) {
        if (!gate.isCompleted) gate.complete(outcome);
      }

      _matchDeadline = Timer(_specMatchWait, settle);
      unawaited(
        ref
            .read(
              matchedDeviceSpecProvider(
                SpecMatchRequest.forServices(
                  deviceId: widget.device.id,
                  deviceName: widget.device.displayName,
                  services: services,
                ),
              ).future,
            )
            .then(settle, onError: (Object _) => settle()),
      );
      final outcome = await gate.future;
      _releaseMatchWait();
      final chosen = outcome.chosen;
      if (chosen == null) return;
      if (_superseded(generation) || !mounted || !_connected) return;
      if (_openedOwnPanel(chosen)) return;
      await _runHandshakeOf(chosen, generation, services);
    } catch (e) {
      Log.ble.warning(
        'could not wait for the match of ${widget.device.id}',
        error: e,
      );
    }
  }

  /// Run the handshake of a type settled after the controls opened: the user
  /// answered the chooser or picked another type, or the match took longer
  /// than the connect waits for it.
  ///
  /// Without it only a type known at connect was ever set up, and a device
  /// that needs its handshake ignored every command from the moment its type
  /// was picked until it was next connected.
  Future<void> _runLateHandshake(MatchedSpec chosen) async {
    final generation = _connectGeneration;
    // The last type's: its streams are of no use to this one.
    _abortHandshake();
    _endHandshakeSubs();
    await _runHandshakeOf(
      chosen,
      generation,
      _services,
      // Not over live controls, whose commands would land between its steps.
      // Nor over the news that the link has gone.
      onStart: () {
        if (_state != _ScreenState.ready) return;
        // Or the count is the one the connect left off at.
        _startElapsedTicker();
        setState(() => _state = _ScreenState.discovering);
      },
    );
    if (_superseded(generation) || !mounted || !_connected) return;
    if (_state == _ScreenState.discovering) {
      setState(() => _state = _ScreenState.ready);
    }
  }

  /// Run [chosen]'s `initialization` handshake against this connection, if it
  /// declares one. [onStart] is called only when it does.
  ///
  /// The decision of what to send is entirely the catalogue's, resolved in
  /// Rust: which steps, in which order, against which service.
  Future<void> _runHandshakeOf(
    MatchedSpec chosen,
    int generation,
    List<BleDiscoveredService> services, {
    VoidCallback? onStart,
  }) async {
    _handshakeOf = specKeyFor(chosen.spec);
    try {
      final handshake = await ref
          .read(specCodecProvider)
          .specBleHandshake(specYaml: chosen.yaml);
      if (handshake.steps.isEmpty &&
          handshake.described.isEmpty &&
          handshake.timers.isEmpty) {
        return;
      }
      if (_superseded(generation) || !mounted || !_connected) return;
      if (handshake.steps.isNotEmpty) onStart?.call();
      final abort = _handshakeAbort = Completer<void>();
      final recorder = _recorderFor(chosen)
        ?..restart(ref.read(bleSpecCodecProvider(widget.device.id)));
      final List<StreamSubscription<List<int>>> subs;
      try {
        subs = await runBleHandshake(
          ble: _bleService,
          deviceId: widget.device.id,
          handshake: handshake,
          abort: abort.future,
          onNotification: recorder == null
              ? null
              : (service, char, value) =>
                    unawaited(recorder.add(service, char, value)),
        );
      } on BleHandshakeAborted {
        // The link dropped, or the screen left, mid-handshake: the executor
        // has already released what it opened, and the watcher (or the
        // teardown) already owns what happens next.
        Log.ble.debug(
          'the spec handshake for ${widget.device.id} was cut short',
        );
        return;
      } finally {
        if (identical(_handshakeAbort, abort)) _handshakeAbort = null;
      }
      // Re-checked AFTER the await, not only before it. runBleHandshake awaits
      // writes, reads and the spec's own `delayMs` sleeps (seconds, for
      // SmartDawn), and dispose() has already drained and cleared
      // _handshakeSubs by the time a user who backed out gets here. Adding to
      // the list then is adding to a list nobody will drain again: the notify
      // interest the handshake took out is never released, and the next
      // connect stacks another set on top of it.
      //
      // [_superseded] for the same reason, and `_connected` cannot stand in
      // for it: a Retry or a watcher reconnect during those sleeps drains
      // _handshakeSubs in its own _cleanupConnection and then sets _connected
      // back to true, so this attempt would hand the NEW link a set of
      // subscriptions taken out on the old one.
      if (_superseded(generation) || !mounted || !_connected) {
        for (final sub in subs) {
          unawaited(sub.cancel());
        }
        return;
      }
      _handshakeSubs.addAll(subs);
      _endKeepAlives();
      _keepAlives = startKeepAlives(
        ble: _bleService,
        deviceId: widget.device.id,
        timers: handshake.timers,
        services: services,
      );
    } catch (e) {
      // Logged, not surfaced: the user's question is "do my controls work",
      // and the answer to a half-run handshake is found by trying one.
      Log.ble.warning(
        'the spec handshake for ${widget.device.id} did not complete',
        error: e,
      );
    }
  }

  /// What keeps the readings [chosen] sends, or null for a device whose
  /// readings are not kept.
  ReadingRecorder? _recorderFor(MatchedSpec chosen) {
    if (_recorder?.specYaml == chosen.yaml) return _recorder;
    _recorder?.dispose();
    _recorder = null;
    final entities = recordedEntities(chosen.spec);
    if (entities.isEmpty) return null;
    // The container, not `ref`: a reading still being decoded when the screen
    // is left is worth keeping, and `ref` is gone by then.
    final container = ProviderScope.containerOf(context, listen: false);
    final deviceId = widget.device.id;
    return _recorder = ReadingRecorder(
      deviceName: widget.device.displayName,
      specYaml: chosen.yaml,
      entities: entities,
      codec: ref.read(bleSpecCodecProvider(deviceId)),
      onReading: (reading) => container
          .read(readingHistoryProvider(deviceId).notifier)
          .add(reading),
      latest: (entity) => container
          .read(readingHistoryProvider(deviceId))
          .where((reading) => reading.entity == entity)
          .firstOrNull,
    );
  }

  /// The one [_recorderFor] made, shared by the handshake and the cards.
  ReadingRecorder? _recorder;

  /// Record what spec this device matched on its saved record.
  Future<void> _recordMatch(String specKey, {required String? category}) async {
    // Let _connect()'s touch() land first. recordMatch treats an absent
    // record as "never saved" and skips silently — without this order a
    // match resolving faster than the first preferences write would drop
    // the category until the next connect.
    await _saveInFlight;
    if (!mounted || _forgetting) return;
    // Same shape as the touch() call in _connect(), for the same reason:
    // the first notifier read builds it, which reads the store
    // synchronously — a throw there must not become an unhandled error.
    try {
      await ref
          .read(savedDevicesProvider.notifier)
          .recordMatch(
            id: widget.device.id,
            category: category,
            specKey: specKey,
          );
    } catch (e) {
      Log.ble.warning(
        'could not record the spec match for ${widget.device.id}',
        error: e,
      );
    }
  }

  /// Follow what this device is matched as, for as long as it is connected.
  ///
  /// The request is built exactly the way [DeviceControlPanel] builds its own
  /// (same normalization, same sort), so both hit one cached family entry and
  /// this adds no FFI work. `fireImmediately` catches a match that already
  /// resolved; later firings catch the user answering the spec chooser.
  void _watchSpecMatch(List<BleDiscoveredService> services) {
    _matchSub?.close();
    if (services.isEmpty) return;
    _matchSub = ref.listenManual(
      matchedDeviceSpecProvider(
        SpecMatchRequest.forServices(
          deviceId: widget.device.id,
          deviceName: widget.device.displayName,
          services: services,
        ),
      ),
      fireImmediately: true,
      (previous, next) {
        // While the answer is being worked out again, the last one stands.
        if (next.isLoading || !mounted || _ownPanel != null) return;
        final chosen = next.valueOrNull?.chosen;
        final specKey = chosen == null ? null : specKeyFor(chosen.spec);
        setState(() {
          _adCategory = chosen?.spec.category;
          _adSpecKey = specKey;
        });
        if (chosen == null || specKey == null) return;
        if (_openedOwnPanel(chosen)) return;
        unawaited(_recordMatch(specKey, category: chosen.spec.category));
        if (_handshakeOf != specKey) unawaited(_runLateHandshake(chosen));
      },
    );
  }

  /// Observe the live connection state so an unexpected disconnect flips the
  /// screen to a disconnected state (controls hidden, reconnect offered)
  /// instead of leaving stale controls that fail one-by-one.
  void _watchConnection() {
    _connSub?.cancel();
    _connSub = _bleService.connectionState(widget.device.id).listen((state) {
      if (!mounted) return;
      // A link that is fully down took our claim with it: RealBleService's
      // link-drop watcher expires every claim on `disconnected`. Still
      // holding `_connected` here meant a later Reconnect or pop sent a
      // disconnect() that released the claim of whoever connected after
      // the drop (a group run, a device client) and dropped THEIR link.
      // Only on `disconnected`: while `disconnecting` the claim still
      // stands, and the link may yet be ours to release.
      if (state == BleConnectionState.disconnected) _connected = false;
      final lostConnection =
          state == BleConnectionState.disconnected ||
          state == BleConnectionState.disconnecting;
      if (lostConnection &&
          (_state == _ScreenState.ready ||
              _state == _ScreenState.discovering)) {
        setState(() => _state = _ScreenState.disconnected);
        // Said aloud: the only other sign is the app bar's subtitle and the
        // controls being swapped for a status page, neither of which a
        // screen reader mentions until the user goes looking.
        _linkDropped = true;
        announce(
          context,
          '${widget.device.displayName} disconnected',
          assertive: true,
        );
        // And stop a handshake in flight: what it has not written yet it must
        // not write to a link that is gone.
        _abortHandshake();
        _endKeepAlives();
      }
    });
  }

  /// Whether the link was lost since the screen last reached its controls,
  /// so the next arrival there is announced as a reconnect.
  bool _linkDropped = false;

  @override
  void dispose() {
    // Fire-and-forget teardown (dispose() can't await). Release a link we
    // own, and cancel a connect still in flight: RealBleService's
    // cancelConnect jumps flutter_blue_plus's queue, which cancels the
    // pending platform connect and frees the global mutex the next device's
    // connect needs. Cancel, not disconnect — a pending connect holds no
    // claim, and disconnect() would release the claim of whoever else holds
    // this device (a group run, a device client) and drop their link. If
    // the connect won the race anyway, _connect()'s own !mounted branch
    // releases the link it got, so nothing leaks either way.
    _elapsedTicker?.cancel();
    _elapsedTicker = null;
    _endRetryPause();
    unawaited(_connSub?.cancel());
    _connSub = null;
    _matchSub?.close();
    _matchSub = null;
    _releaseMatchWait();
    _abortHandshake();
    _endHandshakeSubs();
    _recorder?.dispose();
    // unawaited() does not swallow errors, so each gets a catchError to keep
    // a throw during teardown from surfacing as an unhandled async error.
    if (_connected) {
      _connected = false;
      unawaited(
        _bleService.disconnect(widget.device.id).catchError((Object _) {}),
      );
    }
    final ble = _bleService;
    if (_connectInFlight != null && ble is BleConnectCanceller) {
      unawaited(ble.cancelConnect(widget.device.id).catchError((Object _) {}));
    }
    _connectInFlight = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(
      specChoicesProvider.select((choices) => choices[widget.device.id]),
      (_, _) => _onTypeAnswered(),
    );
    final hasBanner = _adCategory != null || _adSpecKey != null;
    final match = _state == _ScreenState.ready
        ? ref.watch(matchedDeviceSpecProvider(_matchRequest)).valueOrNull
        : null;
    // The name its scan row had: an unnamed device goes by its maker there.
    final title = deviceTitle(
      widget.device,
      describeWith(
        ref.watch(numberRegistryProvider),
        widget.device,
        specCompanies: ref.watch(specCompanyNamesProvider),
      ),
    );
    return Scaffold(
      // The device-targeted promo (label-roll supplies for a BLE label printer,
      // a filter kit for a Rabbit Air, …), shown only ONCE a spec has matched —
      // the connecting/failed/unmatched states get no bar, so no shop banner
      // clutters an error screen (and its ~48 px does not squeeze those layouts).
      bottomNavigationBar: hasBanner
          ? DeviceAdBannerBar(category: _adCategory, specKey: _adSpecKey)
          : null,
      appBar: AppBar(
        // The default 56pt toolbar clips a two-line title, which silently hid
        // the status row.
        toolbarHeight: 72,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            SavedTitle(savedBluetooth(widget.device.id), fallback: title),
            // A live status line under the name: connection state was
            // previously only inferable from whichever body state happened to
            // be on screen.
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  key: const ValueKey('connection-status-dot'),
                  width: 7,
                  height: 7,
                  margin: const EdgeInsets.only(right: 6),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: _statusDotColor(Theme.of(context).colorScheme),
                  ),
                ),
                Text(
                  _statusLabel,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: Theme.of(context).appBarTheme.foregroundColor,
                  ),
                ),
              ],
            ),
          ],
        ),
        actions: [
          if (_watchTypeWithNoCard(match) case final type?)
            IconButton(
              tooltip: 'Change device type',
              icon: const Icon(Icons.category_outlined),
              onPressed: () => unawaited(
                chooseDeviceType(
                  context,
                  ref,
                  deviceId: widget.device.id,
                  services: _services,
                  current: type,
                ),
              ),
            ),
          DeviceMenuButton(
            savedBluetooth(widget.device.id),
            beforeForget: _letGo,
          ),
        ],
      ),
      // Landscape is declared for iPhone, so without this the body's 16-24 pt
      // padding sits under the notch / Dynamic Island on one side and the home
      // indicator below, while the app bar above it is inset correctly. When
      // the ad bar is present it owns the bottom inset itself.
      body: SafeArea(
        bottom: !hasBanner,
        child: _forgetting
            ? const Center(child: CircularProgressIndicator())
            : _buildBody(match),
      ),
    );
  }

  /// The type this device is taken for, where the body has no way to change it.
  ///
  /// The controls say it on a card, with "Change" on it. There is no card on a
  /// panel of the type's own, on controls still behind their safety warning,
  /// or with no link — where the wrong type can be why: some devices hang up
  /// on a handshake that is not theirs, and would never get as far as the card.
  /// Null too for an accessory iOS vouched for: a printer or nothing.
  String? _watchTypeWithNoCard(SpecMatchOutcome? match) {
    if (_isExternalAccessory) return null;
    switch (_state) {
      case _ScreenState.connecting || _ScreenState.discovering:
        return null;
      case _ScreenState.ownPanel:
        return _ownPanel?.specKey;
      case _ScreenState.ready:
        final spec = match?.chosen?.spec;
        return spec?.safetyAdvisory == null ? null : specKeyFor(spec!);
      case _ScreenState.error || _ScreenState.disconnected:
        return _watchPickedType() ?? _handshakeOf;
    }
  }

  /// The type the user picked for this device, if they did and it can be read.
  /// A screen that is there to say what went wrong must not fail over that.
  String? _watchPickedType() {
    try {
      return ref.watch(
        specChoicesProvider.select((choices) => choices[widget.device.id]),
      );
    } on Object catch (e) {
      Log.ble.debug('could not read the picked types', error: e);
      return null;
    }
  }

  SpecMatchRequest get _matchRequest => SpecMatchRequest.forServices(
    deviceId: widget.device.id,
    deviceName: widget.device.displayName,
    services: _services,
  );

  String get _statusLabel => switch (_state) {
    _ScreenState.connecting => 'Connecting',
    // Not the step's own name: the step list in the body already says
    // "Reading device features", and the same words twice on one screen
    // read as a stutter.
    _ScreenState.discovering => 'Setting up',
    _ScreenState.ready => 'Connected',
    _ScreenState.error => 'Connection failed',
    _ScreenState.disconnected => 'Disconnected',
    _ScreenState.ownPanel => _ownPanel!.status,
  };

  /// The dot beside [_statusLabel]. It used to be the app bar's foreground
  /// colour in every state, so "Connected" and "Connection failed" looked
  /// identical at a glance — the dot said nothing the words did not. Same
  /// secondary role the connected header's own dot uses for a live link.
  Color _statusDotColor(ColorScheme scheme) => switch (_state) {
    _ScreenState.ready || _ScreenState.ownPanel => scheme.secondary,
    _ScreenState.error => scheme.error,
    _ScreenState.connecting ||
    _ScreenState.discovering ||
    _ScreenState.disconnected => scheme.outline,
  };

  /// The matched product's own connection steps, for the two states with no
  /// link to match over. Null until known, and for an unrecognised device.
  DeviceSetupHelp? _watchSetupHelp() {
    final identity = ref.watch(scanIdentityOfProvider)(widget.device);
    return ref.watch(deviceSetupHelpProvider(identity)).valueOrNull;
  }

  /// [panel] behind the warning its type carries.
  ///
  /// Accepted once per unit, but a type the user picked is asked about for
  /// itself: a unit accepted as one thing must not, on a slip of the finger,
  /// open the controls of a more dangerous one with nothing said.
  Widget _safetyGate(
    SpecMatchOutcome match,
    SafetyAdvisoryDto advisory,
    Widget panel,
  ) {
    final specKey = specKeyFor(match.chosen!.spec);
    final id = widget.device.id;
    return SafetyAdvisoryGate(
      key: ValueKey(specKey),
      advisory: advisory,
      ackKey: match.source == SpecChoiceSource.saved ? '$id|$specKey' : id,
      child: panel,
    );
  }

  Widget _buildBody(SpecMatchOutcome? match) {
    switch (_state) {
      // Pairing is two distinct steps and can take several seconds on real
      // hardware, so it gets a step list rather than an unlabelled spinner:
      // when it stalls, the user can see *which* step stalled.
      case _ScreenState.connecting:
        return _PairingProgress(
          // Said, so the step list going back to "Connecting" after it had
          // reached "Connected" reads as the screen retrying, not stuttering.
          label: _autoRetries > 0 ? 'Trying again...' : 'Connecting...',
          step: 0,
          deviceName: null,
          elapsedSeconds: _elapsedSeconds,
        );

      case _ScreenState.discovering:
        // Not the step's name: the step list below already says "Reading
        // device features", and a second copy as the headline read as the
        // screen stuttering.
        return _PairingProgress(
          label: 'Almost there...',
          step: 1,
          deviceName: null,
          elapsedSeconds: _elapsedSeconds,
        );

      case _ScreenState.ownPanel:
        final panel = _ownPanel!;
        // Keyed by type: one panel following another must not inherit its
        // session.
        return FutureBuilder<void>(
          future: _linkClosing,
          builder: (context, closing) =>
              closing.connectionState == ConnectionState.waiting
              ? const Center(child: CircularProgressIndicator())
              : KeyedSubtree(
                  key: ValueKey(panel.specKey),
                  child: panel.build(widget.device),
                ),
        );

      // Both dead-end states carry the find affordance too: a failed or lost
      // connection usually MEANS out of range or powered off, which makes
      // "where is it?" the natural next question, not a follow-up one.
      case _ScreenState.error:
        final help = _watchSetupHelp();
        final relinkable = _relinkable;
        return _StatusState(
          icon: Icons.error_outline,
          severity: _Severity.error,
          title: 'Connection failed',
          message: _error ?? 'Connection failed',
          // An identifier this phone has never heard is not found by
          // retrying it, nor by "Find device", which pings that same
          // identifier: the one action that helps leads.
          actionLabel: relinkable != null ? 'Find and re-link' : 'Retry',
          onAction: relinkable != null
              ? () => unawaited(_relink(relinkable))
              : _connect,
          secondaryActionLabel: relinkable != null ? 'Retry' : 'Find device',
          secondaryActionIcon: relinkable != null ? Icons.refresh : Icons.radar,
          onSecondaryAction: relinkable != null ? _connect : _tryToFind,
          tertiaryActionLabel: help == null ? null : 'How to connect',
          tertiaryActionIcon: Icons.menu_book_outlined,
          onTertiaryAction: help == null ? null : () => _openSetupHelp(help),
        );

      case _ScreenState.disconnected:
        final help = _watchSetupHelp();
        return _StatusState(
          icon: Icons.bluetooth_disabled,
          severity: _Severity.warning,
          title: 'Device disconnected',
          // Not "move closer": the screen cannot know why the link went, and
          // the commonest reason on real hardware is the device's own idle
          // hang-up (the GVH5075 closes a link ~12 s after connecting, by
          // design). Telling that user to check range and power was advice
          // for a fault that was not there.
          message:
              'The connection ended. Some devices hang up on their own a '
              'few seconds after connecting; others drop when they go out '
              'of range. Reconnect when you need it again.',
          actionLabel: 'Reconnect',
          onAction: _connect,
          secondaryActionLabel: 'Find device',
          secondaryActionIcon: Icons.radar,
          onSecondaryAction: _tryToFind,
          tertiaryActionLabel: help == null ? null : 'How to connect',
          tertiaryActionIcon: Icons.menu_book_outlined,
          onTertiaryAction: help == null ? null : () => _openSetupHelp(help),
        );

      case _ScreenState.ready:
        // The one place the advertised-name decision lives — and it is the
        // catalogue's decision, not this screen's: a peripheral whose name
        // matches some spec's `ble_provisioning` advertised name (under that
        // spec's own exact/prefix rule) is a unit waiting to be set up, and
        // gets the read-only setup-info view — which carries the "Set up
        // Wi-Fi" way into the onboarding flow. Anything else gets the
        // spec-matched control panel (which itself forks to the keyed Rabbit
        // Air BLE controls for a provisioned purifier). Unresolved reads as
        // "not in setup mode", so the ordinary panel renders immediately
        // rather than the screen waiting on the catalogue.
        final isRabbitAirSetup =
            ref
                .watch(bleSetupModeMatchProvider(widget.device.name))
                .valueOrNull !=
            null;
        // The matched spec's physical-safety advisory, if it declares one (an
        // IPL handset). Read from the same cached match the control panel uses,
        // so it costs no extra FFI. Unlike a security advisory it does not
        // suppress the controls — [SafetyAdvisoryGate] shows a banner over them
        // and, when the spec asks, gates them behind a one-time acknowledgement.
        final matched = match?.chosen;
        final safety = matched?.spec.safetyAdvisory;
        // Services the matched spec does not describe, or values it could not
        // decode, if any: the "oh hey" banner offers to tell us. Null (and no
        // banner) for an unmatched device — there is no spec to be surprised
        // against. Nor for a type the user picked that nothing about the
        // device bears out: every service would be a surprise. Only failures
        // recorded under THIS spec count: after the chooser picks another,
        // the last one's stay with it.
        final svcReport = matched == null || !match!.confirmed
            ? null
            : buildBleSvcReport(
                spec: matched.spec,
                services: _services,
                advertisedName: widget.device.name,
                deviceId: widget.device.id,
                // Values from this device the spec's format rejected,
                // recorded by the value widgets below.
                responses: ref.watch(
                  responseAnomaliesProvider.select(
                    (all) =>
                        all[bleAnomalyKey(widget.device.id, matched.yaml)] ??
                        const <SvcReportResponse>[],
                  ),
                ),
              );
        // The header scrolls with the controls rather than sitting pinned
        // above them: pinned, it took over a third of a phone screen and
        // pushed a light's readings below the fold. Pinned stays only where
        // the body is not the control panel's own list — the setup-info view
        // and the safety gate, which until acknowledged shows no panel at all
        // and would otherwise take Find and Disconnect away with it.
        final scrollsWithPanel = !isRabbitAirSetup && safety == null;
        final connectedHeader = _ConnectedHeader(
          scrolling: scrollsWithPanel,
          device: widget.device,
          // The registry is indexed once for the app's lifetime and this
          // returns DeviceDescription.none until it is, so the header
          // renders immediately and gains its identity rows a frame later
          // rather than holding the whole screen on an asset load.
          description: describeWith(
            ref.watch(numberRegistryProvider),
            widget.device,
            specCompanies: ref.watch(specCompanyNamesProvider),
          ),
          onFind: _openFind,
          onDisconnect: () async {
            // A deliberate disconnect means "done with this device", so
            // return to the listing it was opened from. The reconnect
            // state stays reserved for links *lost* (_watchConnection):
            // parking a chosen disconnect there read as an error. The
            // navigator is captured before the await so no BuildContext
            // crosses the async gap, and the mounted guard keeps a
            // pop-during-teardown from popping the listing itself.
            // Once. A second tap while the first is still tearing down
            // popped again after the screen had gone — the HomeShell
            // underneath, leaving an empty Navigator.
            if (_leaving) return;
            _leaving = true;
            final navigator = Navigator.of(context);
            try {
              await _cleanupConnection();
            } catch (_) {
              // _cleanupConnection is best-effort; a teardown that threw
              // must still release the latch below rather than leave the
              // button dead.
            }
            // The latch guards a second tap DURING the teardown. On the
            // paths that return WITHOUT popping — the screen outlived the
            // disconnect, or there is nothing under this route — it was
            // never cleared, so the Disconnect button stayed inert for the
            // life of the screen with nothing to show for it. It stays set
            // once the pop is committed: the screen is still mounted for
            // the length of the transition, and a second tap there is the
            // double-pop this latch exists to stop.
            if (!mounted || !navigator.canPop()) {
              _leaving = false;
              return;
            }
            navigator.pop();
          },
        );
        // Never pinned: in the pinned layouts (the safety gate, the setup
        // view) the body is not a list, and a banner above it took the
        // gate's consent step off a phone screen. It scrolls with the
        // controls instead, so behind a safety gate it appears only once
        // the warning is acknowledged.
        // On an iPhone, a spec that says its device is Bluetooth Classic
        // with no certified way in says so here: the link that just opened
        // is the device's Low Energy side, and the controls the spec
        // describes are not on it.
        final classicVerdict =
            matched != null && defaultTargetPlatform == TargetPlatform.iOS
            ? appleClassicVerdict(matched.yaml)
            : null;
        final reportBanner = UnexpectedServicesBanner(
          report: svcReport,
          // The same inset as _ConnectedHeader's card when it scrolls.
          padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
        );
        final Widget banner = classicVerdict == null
            ? reportBanner
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _ClassicOnAppleNotice(
                    message: appleClassicMessage(classicVerdict),
                  ),
                  reportBanner,
                ],
              );
        final panel = DeviceControlPanel(
          deviceId: widget.device.id,
          deviceName: widget.device.displayName,
          services: _services,
          manufacturerData: widget.device.manufacturerData,
          recorderFor: _recorderFor,
          header: scrollsWithPanel
              ? Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [connectedHeader, banner],
                )
              : banner,
        );
        if (scrollsWithPanel) return panel;
        return Column(
          children: [
            connectedHeader,
            Expanded(
              child: isRabbitAirSetup
                  ? RabbitAirSetupInfoPanel(
                      device: widget.device,
                      services: _services,
                    )
                  : safety == null
                  ? panel
                  : _safetyGate(match!, safety, panel),
            ),
          ],
        );
    }
  }
}

/// Live summary above the controls: what's connected, how much was discovered,
/// and the connection-level actions (find the physical device, disconnect).
///
/// Previously the only cue that a device was connected was the presence of
/// controls; disconnecting meant backing out of the screen. The actions get
/// their own row rather than sharing the identity row: two labeled buttons
/// beside the name left it a few dozen pixels on narrow phones.
class _ConnectedHeader extends StatelessWidget {
  /// Whether this is the first item of the control panel's list rather than
  /// pinned above it. The list already pads its items by 8, so the header
  /// takes the same inset as the cards below it instead of doubling it.
  final bool scrolling;
  final IoTDevice device;
  final DeviceDescription description;
  final VoidCallback onFind;
  final Future<void> Function() onDisconnect;

  const _ConnectedHeader({
    this.scrolling = false,
    required this.device,
    required this.description,
    required this.onFind,
    required this.onDisconnect,
  });

  /// Identity rows, in descending order of how much each is worth.
  ///
  /// Deliberately NOT collapsed into one "manufacturer" line. The two sources
  /// answer different questions and only one of them is about the product: a
  /// company ID is something this device put in its own advertisement, while
  /// an address block names whoever bought the block — frequently the radio
  /// module's vendor rather than the product's, which is why the Caséta
  /// bridge's address resolves to Texas Instruments. Labelling them apart is
  /// the whole reason the registry is safe to show at all.
  ///
  /// Empty when nothing resolved, which is the normal case on Apple platforms:
  /// CoreBluetooth substitutes a per-host UUID for the address, so there is no
  /// block to look up and `macAddress` is null.
  List<({String label, String value})> get _identity => [
    if (device.macAddress != null)
      (label: 'Address', value: device.macAddress!),
    for (final company in description.companies.take(1))
      (label: 'Advertises as', value: company),
    // A chip or module vendor's block says who made the radio, and is
    // labelled so: "Address block: Espressif" read as the device's brand.
    if (description.addressVendor case final vendor?)
      (
        label: isRadioVendor(vendor) ? 'Radio made by' : 'Address block',
        value: vendor,
      ),
  ];

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;

    // The name and "Connected" are not repeated here: the app bar directly
    // above says both, and a matched device's own card says what it is right
    // below. This card is what neither of them carries — the address and
    // maker details, and the two connection actions.
    final identity = _identity;
    // At large text a fixed label column broke "Address" as "Addr / ess"
    // beside a MAC hard-wrapped mid-octet. Past this scale the label sits
    // above its value and each gets the full width.
    final stackRows = MediaQuery.textScalerOf(context).scale(1) > 1.5;
    final labelStyle = text.bodySmall?.copyWith(color: scheme.onSurfaceVariant);
    Widget value(String v) => SelectableText(
      // Selectable: an address is a thing people copy into a bug report or
      // another tool, and the whole point of showing it is that it can be
      // acted on.
      v,
      style: labelStyle,
      maxLines: 2,
    );

    return Container(
      margin: scrolling
          ? const EdgeInsets.fromLTRB(8, 4, 8, 4)
          : const EdgeInsets.fromLTRB(16, 12, 16, 4),
      padding: const EdgeInsets.all(16),
      decoration: entityCardDecoration(scheme),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final row in identity)
            Padding(
              padding: const EdgeInsets.only(bottom: 3),
              child: stackRows
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(row.label, style: labelStyle),
                        value(row.value),
                      ],
                    )
                  : Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          width: 92,
                          child: Text(row.label, style: labelStyle),
                        ),
                        Expanded(child: value(row.value)),
                      ],
                    ),
            ),
          if (identity.isNotEmpty) const SizedBox(height: 9),
          LayoutBuilder(
            builder: (context, constraints) {
              final stack =
                  constraints.maxWidth < 300 ||
                  MediaQuery.textScalerOf(context).scale(14) > 17;
              final find = FilledButton.tonalIcon(
                onPressed: onFind,
                style: FilledButton.styleFrom(
                  minimumSize: const Size(0, 44),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                ),
                icon: const Icon(Icons.radar, size: 18),
                label: const Text('Find device'),
              );
              final disconnect = OutlinedButton(
                onPressed: onDisconnect,
                style: OutlinedButton.styleFrom(minimumSize: const Size(0, 44)),
                child: const Text('Disconnect'),
              );
              if (stack) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [find, const SizedBox(height: 8), disconnect],
                );
              }
              return Row(
                children: [
                  Expanded(child: find),
                  const SizedBox(width: 10),
                  Expanded(child: disconnect),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

/// Two-step pairing progress: connect, then discover services.
class _PairingProgress extends StatelessWidget {
  final String label;
  final int step;
  final String? deviceName;

  /// Seconds since the attempt started. Once past [slowConnectHintAfter] the
  /// screen says that a connect can take up to a minute and shows the count:
  /// a spinner with no timing looked the same at 50 s as at 5 s, and users
  /// backed out of connects that were about to succeed.
  final int elapsedSeconds;

  const _PairingProgress({
    required this.label,
    required this.step,
    required this.deviceName,
    this.elapsedSeconds = 0,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    // A finished step says what it achieved: "Connecting" beside a check
    // read as still in progress. And "services" is GATT vocabulary; what the
    // user is waiting on is the app learning what the device can do.
    final steps = [
      step > 0 ? 'Connected' : 'Connecting',
      'Reading device features',
    ];

    // Scrollable, not a bare Column: in landscape the body is ~320 pt tall
    // and this stack needs more, which pushed the actions off-screen; at a
    // large text size the same happens in portrait. Center keeps it centred
    // whenever it does fit.
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const RadarScanner(scanning: true, size: 168),
            const SizedBox(height: 32),
            Text(
              label,
              style: text.titleMedium?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            Text(
              'Keep the device powered on and nearby.',
              textAlign: TextAlign.center,
              style: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
            ),
            if (elapsedSeconds >= slowConnectHintAfter.inSeconds) ...[
              const SizedBox(height: 6),
              Text(
                'Some devices take up to a minute to answer.',
                textAlign: TextAlign.center,
                style: text.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '$elapsedSeconds s',
                style: text.labelMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
            const SizedBox(height: 28),
            // One left-aligned block, centred as a whole: each step used to be
            // its own centred row, so rows of different lengths put their
            // icons at different x and the list read as scattered.
            IntrinsicWidth(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (var i = 0; i < steps.length; i++)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          // Done steps get a check, the active step a filled dot, and
                          // pending steps a hollow ring — readable without colour.
                          if (i < step)
                            Icon(
                              Icons.check_circle,
                              size: 18,
                              color: scheme.secondary,
                            )
                          else if (i == step)
                            SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.5,
                                color: scheme.secondary,
                              ),
                            )
                          else
                            Icon(
                              Icons.circle_outlined,
                              size: 18,
                              color: scheme.outlineVariant,
                            ),
                          const SizedBox(width: 10),
                          Flexible(
                            child: Text(
                              steps[i],
                              style: text.bodyMedium?.copyWith(
                                color: i <= step
                                    ? scheme.onSurface
                                    : scheme.onSurfaceVariant,
                                fontWeight: i == step
                                    ? FontWeight.w600
                                    : FontWeight.w400,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

enum _Severity { error, warning }

/// Full-screen connection status with a recovery action.
///
/// Mirrors the scan screen's empty-state layout so connect failures, drops and
/// empty scans all read as the same kind of moment instead of three different
/// one-off layouts. Severity picks the semantic colour role, so the states stay
/// legible in dark mode where the previous hardcoded red/orange/grey did not.
class _StatusState extends StatelessWidget {
  final IconData icon;
  final _Severity severity;
  final String title;
  final String message;
  final String actionLabel;
  final VoidCallback onAction;

  /// Optional second, visually quieter action under the primary one — how the
  /// dead-end states offer "Find device" without competing with their
  /// Retry/Reconnect.
  final String? secondaryActionLabel;
  final IconData? secondaryActionIcon;
  final VoidCallback? onSecondaryAction;

  /// Optional third, quietest action — a text button under the outlined one.
  /// The dead-end states offer "How to connect" here (the matched spec's setup
  /// instructions) without competing with Retry or Find.
  final String? tertiaryActionLabel;
  final IconData? tertiaryActionIcon;
  final VoidCallback? onTertiaryAction;

  const _StatusState({
    required this.icon,
    required this.severity,
    required this.title,
    required this.message,
    required this.actionLabel,
    required this.onAction,
    this.secondaryActionLabel,
    this.secondaryActionIcon,
    this.onSecondaryAction,
    this.tertiaryActionLabel,
    this.tertiaryActionIcon,
    this.onTertiaryAction,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final isError = severity == _Severity.error;
    // A warning sits on a neutral disc, not tertiaryContainer: in this theme
    // that role is green, and a green disc under "Device disconnected" read
    // as success.
    final disc = isError
        ? scheme.errorContainer
        : scheme.surfaceContainerHighest;
    final accent = isError ? scheme.onErrorContainer : scheme.onSurfaceVariant;

    // Scrollable, not a bare Column: in landscape the body is ~320 pt tall
    // and this stack needs more, which pushed the actions off-screen; at a
    // large text size the same happens in portrait. Center keeps it centred
    // whenever it does fit.
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 96,
              height: 96,
              decoration: BoxDecoration(color: disc, shape: BoxShape.circle),
              child: Icon(icon, size: 44, color: accent),
            ),
            const SizedBox(height: 24),
            Semantics(
              header: true,
              child: Text(
                title,
                textAlign: TextAlign.center,
                style: text.titleMedium?.copyWith(fontWeight: FontWeight.w600),
              ),
            ),
            const SizedBox(height: 8),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 320),
              child: Text(
                message,
                textAlign: TextAlign.center,
                style: text.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                  height: 1.5,
                ),
              ),
            ),
            const SizedBox(height: 28),
            ElevatedButton.icon(
              onPressed: onAction,
              icon: const Icon(Icons.refresh),
              label: Text(actionLabel),
              style: ElevatedButton.styleFrom(
                minimumSize: const Size(0, 48),
                padding: const EdgeInsets.symmetric(horizontal: 24),
              ),
            ),
            if (secondaryActionLabel != null) ...[
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: onSecondaryAction,
                icon: Icon(secondaryActionIcon ?? Icons.radar, size: 18),
                label: Text(secondaryActionLabel!),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 48),
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                ),
              ),
            ],
            if (tertiaryActionLabel != null) ...[
              const SizedBox(height: 4),
              TextButton.icon(
                onPressed: onTertiaryAction,
                icon: Icon(
                  tertiaryActionIcon ?? Icons.menu_book_outlined,
                  size: 18,
                ),
                label: Text(tertiaryActionLabel!),
                style: TextButton.styleFrom(
                  minimumSize: const Size(0, 44),
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// "This device uses Bluetooth Classic…" — see [appleClassicVerdict].
class _ClassicOnAppleNotice extends StatelessWidget {
  final String message;

  const _ClassicOnAppleNotice({required this.message});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      key: const ValueKey('classic-on-apple-notice'),
      margin: const EdgeInsets.fromLTRB(8, 4, 8, 4),
      color: scheme.tertiaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ExcludeSemantics(
              child: Icon(
                Icons.bluetooth_disabled,
                color: scheme.onTertiaryContainer,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                message,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: scheme.onTertiaryContainer,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
