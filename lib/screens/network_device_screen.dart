// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';
import '../core/action_confirmation.dart';
import '../core/local_network.dart';
import '../core/unit_display.dart';
import '../core/temperature_display.dart';
import '../core/value_format.dart' show decimalsForStep, decimalsIn, snapToStep;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/entity_icon.dart';
import '../core/device_category.dart';
import '../core/entity_keys.dart';
import '../core/sensor_reading_level.dart';
import '../core/error_text.dart';
import '../core/group_actions.dart' show isPopledPanel;
import '../core/hex.dart';
import '../core/log.dart';
import '../core/tv_app_ids.dart';
import '../core/decimal_input.dart';
import '../models/linked_light.dart';
import '../models/network_device.dart';
import '../models/svc_report.dart';
import '../providers/ha_provider.dart';
import '../providers/network_control_provider.dart';
import '../providers/roomba_provider.dart';
import '../providers/saved_network_device_provider.dart';
import '../providers/spec_codec_provider.dart';
import '../providers/svc_report_provider.dart';
import '../providers/temperature_unit_provider.dart';
import '../services/android_tv_control_service.dart';
import '../services/http_control_service.dart';
import '../services/mqtt_session.dart' show MqttMessage;
import '../services/json_fields.dart';
import '../services/kasa_control_service.dart';
import '../services/lan_session.dart';
import '../services/light_effect_list.dart';
import '../services/network_command_sender.dart';
import '../services/popled_udp_image_link.dart';
import '../services/plain_lan_control_service.dart';
import '../services/query_source_reader.dart';
import '../services/rabbit_air_control_service.dart';
import '../services/rabbit_air_control_transport.dart';
import '../services/soap_control_service.dart';
import '../services/roomba_control_service.dart';
import '../services/roomba_controller.dart';
import '../services/spec_codec.dart';
import '../services/tls_trust.dart';
import '../services/wake_on_lan_service.dart';
import '../services/tuya_control_service.dart';
import '../widgets/announce.dart';
import '../widgets/app_launcher_card.dart';
import '../widgets/saved_record_actions.dart';
import '../widgets/small_spinner.dart';
import '../widgets/snack.dart';
import 'setup_instructions_screen.dart';
import '../widgets/ad_banner_bar.dart';
import '../widgets/binary_sensor_card.dart' show binarySensorWording;
import '../widgets/camera_view_card.dart';
import '../widgets/confirm_dialog.dart';
import '../widgets/android_tv_pairing_card.dart';
import '../widgets/device_credentials_card.dart';
import '../widgets/device_failure.dart';
import '../widgets/led_image_widget.dart';
import '../widgets/entity_cards/sensor_level_chip.dart';
import '../widgets/network_light_card.dart';
import '../widgets/network_pin_pairing_card.dart';
import '../widgets/power_strip_icon.dart';
import '../widgets/rabbit_air_controls_panel.dart';
import '../widgets/safety_advisory_gate.dart';
import '../widgets/hub_child_light_card.dart';
import '../widgets/linked_light_dialog.dart';
import '../widgets/local_access_notice.dart';
import '../widgets/unclaimed_actions.dart';
import '../widgets/wake_mac_dialog.dart';
import '../widgets/unexpected_services_banner.dart';
import 'roomba_identity.dart';

/// Controls for a network device whose matched spec declares entities — the
/// Wi-Fi counterpart of the BLE device screen's typed control panel.
///
/// For a SOAP device, the flow on every load and after every write is the
/// same three steps, each owned by the layer that knows it:
/// 1. fetch the device's own `setup.xml` and resolve control URLs from its
///    service list (transport — [SoapControlClient]);
/// 2. render and send one state request per distinct `state_command`
///    (what to send comes from the spec, via the codec);
/// 3. hand the returned values back to the codec per entity for decoding.
///
/// Writes carrying `read_back` parameters re-read the state they depend on
/// immediately before sending: the Crock-Pot's set-mode action carries the
/// cook time with it, and sending a stale one silently rewinds the timer.
///
/// A plain-HTTP action (a Roku remote key) skips all of that: there is no
/// description to fetch and no state to poll — the rendered method and path
/// are the whole exchange, sent through [HttpControlClient]. Plain HTTP can
/// also BE the state poll (the Envoy's `GET /api/v1/production`): the
/// command's declared transport decides, and the JSON reply is flattened to
/// dotted name→value pairs for the same decoder. Which path a send takes is
/// the action's own `transport`, so one spec may mix both.
class NetworkDeviceScreen extends ConsumerStatefulWidget {
  final NetworkDevice device;
  final NetworkControls controls;

  /// The matched spec's `device.category` and `specKeyFor` identity, when the
  /// opener knew them — used only to pick the device-targeted ad banner (label
  /// supplies for a label printer, filters for a Rabbit Air). Null falls back
  /// to the global promotion.
  final String? category;
  final String? specKey;

  const NetworkDeviceScreen({
    super.key,
    required this.device,
    required this.controls,
    this.category,
    this.specKey,
  });

  @override
  ConsumerState<NetworkDeviceScreen> createState() =>
      _NetworkDeviceScreenState();
}

class _NetworkDeviceScreenState extends ConsumerState<NetworkDeviceScreen> {
  /// The unit the user reads temperatures in.
  TemperatureUnit _temperatureUnit = TemperatureUnit.asReported;

  /// Every state change goes through here, so this is the one place that
  /// sees [_error] appear — and says it aloud. A VoiceOver or TalkBack user
  /// whose focus is on the switch they just flipped hears nothing of a line
  /// that appears below the list. Announcing at each of the dozen places that
  /// set it would be a dozen places to forget.
  @override
  void setState(VoidCallback fn) {
    final before = _error;
    super.setState(fn);
    final after = _error;
    if (after != null && after != before) announce(context, after);
  }

  SoapDeviceDescription? _description;
  final Map<String, Map<String, String>> _stateByCommand = {};
  final Map<String, NetworkReadingDto?> _readings = {};

  /// A light's, cover's or switch's readings by role: a light's `is_on`,
  /// `brightness` and `color_temperature`, a cover's `state` and `position`,
  /// a switch's `is_on`. Such an entity may declare no `value` (every
  /// catalogue light, ratgdo's door, a Denon's Power), leaving its
  /// [_readings] entry null — its state is these, read by
  /// [SpecCodec.readNetworkEntityRoles].
  final Map<String, Map<String, NetworkReadingDto>> _roleReadings = {};

  /// The platforms whose cards draw [_roleReadings].
  static final _roleCards = {'light', 'cover', 'switch', ..._mainRole.keys};

  /// The role that is an entity's one reading where its spec maps no `value`,
  /// for the platforms whose card shows one.
  static const _mainRole = {
    'fan': 'is_on',
    'binary_sensor': 'is_on',
    'climate': 'target_temperature',
  };

  /// Slider positions the user has set but the device has not yet confirmed,
  /// shown until the next state decode supersedes them.
  final Map<String, double> _pendingSetpoints = {};

  /// The power position last SENT to an entity that reports none, by entity
  /// name: true for `turn_on`, false for `turn_off`. Not a reading — the
  /// cards label it "(sent)" — and a reading always wins where one
  /// exists. Cleared by a failed send and by any other command on the
  /// entity that could move the power without saying where to (`toggle`).
  /// Without it a write-only switch showed "State unknown" beside the same
  /// two buttons for ever, with nothing to say the tap had been taken.
  final Map<String, bool> _lastSentOn = {};

  /// The raw (unflattened) reply per state command, kept because an instanced
  /// entity — a Kasa power strip's outlets — enumerates its children straight
  /// from the reply's own structure, which the flattener discards.
  final Map<String, String> _rawStateReply = {};

  /// Children enumerated per instanced entity, and each child's role readings
  /// keyed "entityName/childId". Populated for a Kasa strip; empty for a
  /// single-outlet plug (no `children`), whose plain switch shows instead.
  final Map<String, List<NetworkInstanceDto>> _instances = {};
  final Map<String, Map<String, NetworkReadingDto>> _instanceReadings = {};

  /// The brightness the user is dragging on a Kasa light's slider, held locally
  /// until they let go (then sent). Null when not dragging — the slider shows
  /// the device's reported brightness.

  /// Names of entities a send is in flight for, disabling their controls.
  ///
  /// A set rather than one slot because remote buttons overlap: a volume
  /// press must not wait for a slow PowerOn to settle, and two in-flight
  /// sends clearing one shared flag would re-enable both early.
  final Set<String> _sending = {};

  /// Options fetched from the device for entities that declare an
  /// `options_source` — the installed-channel list — by entity name.
  final Map<String, List<QueryEntry>> _fetchedOptions = {};

  /// Which of those options is current, by entity name. Absent means the
  /// device named none: on Roku's home screen no channel is foreground, and
  /// showing nothing selected is the true answer.
  final Map<String, String?> _currentOption = {};

  /// Whether the device refused a command while its queries kept answering —
  /// the "control by mobile apps" gate. Sticky for the screen's life so the
  /// note stays up after the error text is replaced by the next attempt.
  bool _controlRefused = false;

  /// Credentials this device's spec names, that nothing has supplied yet and
  /// that no declared setup flow can mint — the ones a person has to type.
  ///
  /// Recomputed whenever one is saved, so entering the last of them makes the
  /// card go away rather than leaving a prompt for a value already held.
  List<NetworkCredentialDto> _missingCredentials = const [];

  /// The per-device send pipeline — transport dispatch and the lazily
  /// opened ECP2 signed session both live in it, so a group run can drive
  /// the same device the same way without this widget. The session is the
  /// device's rather than the send path's, which is why the keyboard watch
  /// below reads its `textedit` signal off the very same one.
  late final NetworkCommandSender _sender;

  /// Whether the device has a text field focused, so its on-screen keyboard is
  /// actually usable — and, through that, where the keyboard card sits:
  /// `true` places it high, right under the controls and above the channel
  /// picker; `null` (unknown — no signal yet, or none to be had because it is
  /// not a Roku or ECP2 was refused) parks it at the very foot, below the
  /// channels, shown rather than hide a keyboard the user might need; `false`,
  /// the device saying "nothing is focused", shows it nowhere. Driven by the
  /// ECP2 session's textedit state, the one place this can be known: plain ECP
  /// has no such query. See [_watchKeyboard] and the build's placement.
  bool? _keyboardFocused;
  StreamSubscription<bool>? _keyboardSub;
  Timer? _keyboardPoll;

  /// Background re-poll of device state, so a device toggled physically or from
  /// another app updates here without a manual Refresh. Started after the first
  /// successful load, only for devices that actually expose state. [_polling]
  /// guards against a slow tick stacking on the one before it.
  Timer? _statePoll;

  /// The pushed-state stream of a non-Roomba MQTT device, held so dispose
  /// stops listening when the screen goes.
  StreamSubscription<MqttMessage>? _mqttStateSub;

  /// A pending re-subscribe after the MQTT state stream errored (a broker drop),
  /// and the growing backoff between attempts. Without this a transient drop
  /// froze every pushed reading until the screen was reopened.
  Timer? _mqttRetry;

  bool _waking = false;
  String? _typedMac;
  Duration _mqttBackoff = Duration.zero;
  bool _polling = false;

  /// Bumped when a send begins. A background poll captures it before its
  /// round trip and drops its reply if it changed meanwhile: that reply was
  /// asked for before the command, so it reports the state the command is
  /// changing, and one landing after the send's own read-back redrew the old
  /// state (and dropped the slider the user was holding) until the next
  /// tick. The tick already skips its turn while a send is in flight; this
  /// covers the one that was on the wire when the send began. The same guard
  /// [_keyboardStateGen] gives the keyboard poll.
  int _stateGen = 0;

  /// Bumped on every write to [_keyboardFocused]. A poll captures it before its
  /// round trip and discards its answer if it changed meanwhile — so a stale
  /// poll reply cannot clobber a fresher `textedit` notice that arrived while
  /// the poll was in flight.
  int _keyboardStateGen = 0;

  /// Names of entities whose device-sourced list never arrived — the query
  /// failed outright (timeout, unreachable), as opposed to answered-empty.
  /// The two read very differently on screen, and "listed nothing" is a lie
  /// about a device that said nothing at all.
  final Set<String> _optionsUnavailable = {};

  /// Name of the entity a SOAP send is in flight for, or null.
  ///
  /// HTTP button presses overlap freely — a volume press must not wait for
  /// a slow PowerOn — but SOAP writes serialize: the Crock-Pot's switch,
  /// mode and cook time are three entities writing one SetCrockpotState,
  /// each read-back filling in the values it does not own, so a second SOAP
  /// send racing the first reads back the pre-send state and quietly
  /// reverts what the first just set. One SOAP write in flight per screen
  /// is the read-back design's actual precondition.
  String? _soapSending;

  /// The last of the sends to [_linkedLights], each waiting for the one before.
  Future<void> _lightSends = Future.value();

  bool _loading = true;

  /// The device-sourced option lists (a Roku's channel list) load on their own
  /// slower path — plain ECP refuses them in Limited mode, so the ECP2 session
  /// has to open first. This tracks that second fetch so the control surface
  /// can draw the instant state is in, with the lists filling in under their
  /// own indicator rather than holding the whole screen behind a spinner.
  bool _loadingOptions = false;

  String? _error;

  /// Asked once, the first time a failure wants it.
  Future<SetupInstructionsDto?>? _setupHelp;

  /// A Wi-Fi panel's picture surface, asked of the spec once.
  Future<ImageUploadDto?>? _popledImageUpload;

  /// The spec's `device.safety_advisory`, asked of the spec once. A Wi-Fi
  /// device carries the same hazards as a BLE one (a heater, a charger), so
  /// its controls sit behind the same [SafetyAdvisoryGate] the BLE screen
  /// uses.
  late final Future<SafetyAdvisoryDto?> _safetyAdvisory =
      widget.controls.specYaml.isEmpty
      ? Future.value()
      : ref
            .read(specCodecProvider)
            .loadDeviceSpec(widget.controls.specYaml)
            .then<SafetyAdvisoryDto?>((spec) => spec.safetyAdvisory)
            .catchError((Object e) {
              Log.net.debug('no safety advisory for ${widget.device.host}: $e');
              return null;
            });
  bool _certificateChanged = false;
  bool _resettingCertificate = false;

  /// Per-entity state for `text` entities (the TV keyboard): the field's
  /// controller, the text as the device last saw it, and a chain serializing
  /// keystroke sends — concurrent Lit_ POSTs can arrive out of order and
  /// scramble what the user typed, so each keystroke awaits the one before.
  final Map<String, TextEditingController> _textControllers = {};
  final Map<String, String> _typedText = {};
  final Map<String, Future<void>> _keystrokeChains = {};

  /// The robot's session, when this screen is driving one. Held rather than
  /// re-created per send because the robot serves ONE local client at a time:
  /// a connect-per-command would evict itself, and would spend the whole
  /// screen's life holding the owner out of their own iRobot app.
  RoombaController? _roomba;
  StreamSubscription<Map<String, String>>? _roombaState;

  /// Keeps the direct client's provider alive for as long as this screen is
  /// driving the robot.
  ///
  /// `roombaClientProvider` is `autoDispose`, and a provider with no listeners
  /// is reclaimed a frame later — taking `ref.onDispose(client.dispose)` with
  /// it, which closes the TLS socket. Reading it with `ref.read` registers no
  /// listener, so the session this screen is holding would be torn down under
  /// it moments after connecting. `listenManual` is the listener; closing the
  /// subscription in [dispose] is what lets autoDispose do its job afterwards.
  ///
  /// Only the direct path needs this. `rest980ClientProvider` is a plain
  /// `Provider` and is never reclaimed.
  ProviderSubscription<RoombaMqttClient>? _directClientHandle;

  @override
  void dispose() {
    for (final controller in _textControllers.values) {
      controller.dispose();
    }
    _keyboardPoll?.cancel();
    _statePoll?.cancel();
    _mqttRetry?.cancel();
    unawaited(_keyboardSub?.cancel());
    unawaited(_mqttStateSub?.cancel());
    unawaited(_sender.close());
    // Letting go is part of the Roomba protocol, not tidiness: the slot stays
    // occupied until this happens, and the owner's app stays locked out.
    unawaited(_roombaState?.cancel() ?? Future<void>.value());
    unawaited(_roomba?.close() ?? Future<void>.value());
    _directClientHandle?.close();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _sender = ref.read(networkCommandSenderFactoryProvider)(
      device: widget.device,
      specYaml: widget.controls.specYaml,
      capabilities: widget.controls.capabilities,
    );
    // Credentials BEFORE the first load, not alongside it. Fired together,
    // `_refreshMissingCredentials` was still awaiting its FFI call while
    // `_load` was already rendering the opening state poll — with an empty
    // map, because the handover to the sender had not happened yet. On a
    // device that needs one the render throws, and it throws OUTSIDE the
    // branch `_load` guards, so the screen errored out and never started its
    // poll timer: an error banner on a device whose credential the app was
    // already holding, until the user backed out and came in again.
    unawaited(_refreshMissingCredentials().whenComplete(_load));
    unawaited(_watchKeyboard());
  }

  /// Apply a keyboard-focus reading, unless a fresher one already landed. The
  /// generation guard is what keeps an in-flight poll's stale answer from
  /// clobbering a `textedit` notice that arrived while it was on the wire.
  void _setKeyboardFocused(bool focused) {
    if (!mounted) return;
    setState(() {
      _keyboardFocused = focused;
      _keyboardStateGen++;
    });
  }

  /// Track whether the device's on-screen keyboard is usable, so the text card
  /// is placed by that (above the channels when a field is focused, at the foot
  /// when unknown). The signal lives on the ECP2 session — plain ECP cannot
  /// answer it — so this is a no-op unless the device has a `text` entity and
  /// answered the `roku:ecp` search target.
  ///
  /// The session volunteers a `textedit` notice on focus changes; a 3 s poll
  /// backs that up, since whether a given firmware sends the notice is not
  /// guaranteed. Any failure leaves [_keyboardFocused] null and the card shows
  /// at the foot — the keyboard is never hidden on a device this cannot read.
  Future<void> _watchKeyboard() async {
    final hasKeyboard = _drawableEntities.any((e) => e.platform == 'text');
    // The focus signal lives on the signed session, which the SPEC declares
    // (its ecp2 block, surfaced as a capability) — not a discovery string.
    if (!hasKeyboard || widget.controls.capabilities?.signedSession != 'ecp2') {
      return;
    }
    var session = await _sender.openSignedSession();
    if (session == null || !mounted) return;
    _keyboardSub = session.textEditFocusChanges.listen(_setKeyboardFocused);
    Future<void> poll() async {
      final gen = _keyboardStateGen;
      try {
        // Ask the sender for the session on every poll rather than holding
        // the first handle: when the TV drops the socket the sender opens a
        // fresh session on the next send, and a poll still bound to the dead
        // one would fail forever while the presses next to it worked. A new
        // handle also carries a new focus stream, so the notice subscription
        // moves with it.
        final current = await _sender.openSignedSession();
        if (current == null || !mounted) return;
        if (!identical(current, session)) {
          session = current;
          await _keyboardSub?.cancel();
          _keyboardSub = current.textEditFocusChanges.listen(
            _setKeyboardFocused,
          );
        }
        final focused = await current.queryTextEditFocused();
        // Drop a reply a notice has already superseded (see _keyboardStateGen).
        if (gen == _keyboardStateGen) _setKeyboardFocused(focused);
      } catch (e) {
        Log.net.debug(
          'textedit-state poll failed for ${widget.device.host}: '
          '$e',
        );
      }
    }

    await poll();
    // A disposed widget cancels _keyboardPoll — but only a poll that already
    // exists. This runs after an await, so guard against a dispose that landed
    // during it, or the periodic timer would fire forever on a closed session.
    if (!mounted) return;
    _keyboardPoll = Timer.periodic(const Duration(seconds: 3), (_) => poll());
  }

  /// The surface settled against the device's own state replies — variants
  /// the spec identifies by reply shape (`state_probe`) resolve strictly
  /// once the first poll answers, so a Kasa bulb sheds the plug family's
  /// relay switch and gains its light. Null until then: the optimistic
  /// pre-poll surface the resolver handed over draws meanwhile.
  List<NetworkEntityDto>? _refinedEntities;
  List<String>? _refinedHiddenNames;
  bool _surfaceRefined = false;

  /// Poll rounds [_refineSurface] has let pass because a probe had not
  /// answered yet, and how many it allows before settling on what it has.
  int _refineDeferrals = 0;
  static const _maxRefineDeferrals = 3;

  List<NetworkEntityDto> get _entities =>
      _refinedEntities ?? widget.controls.entities;

  List<String> get _hiddenNames =>
      _refinedHiddenNames ?? widget.controls.hiddenNames;

  /// Settle the surface on the state replies, once: variant identity does
  /// not change while a screen is open, so one resolution after the first
  /// successful poll is the whole job.
  Future<void> _refineSurface() async {
    if (_surfaceRefined || _stateByCommand.isEmpty) return;
    // Not on a round a probe missed: one failed command does not fail the
    // poll, a probe with no reply matches nothing, and settling then would
    // drop every probe-scoped entity for as long as the screen is open —
    // the probe-only commands stop being polled once this latches. A probe
    // the device never answers is given a few rounds and then settled
    // without, so it is not polled forever.
    final unanswered = widget.controls.stateProbes.any(
      (probe) => !_stateByCommand.containsKey(probe.command),
    );
    if (unanswered && _refineDeferrals < _maxRefineDeferrals) {
      _refineDeferrals++;
      return;
    }
    _surfaceRefined = true;
    try {
      final surface = await ref
          .read(specCodecProvider)
          .networkEntitiesForStateKeys(
            specYaml: widget.controls.specYaml,
            ssdpTargets: widget.device.ssdpTargets,
            stateKeys: _stateByCommand,
          );
      if (!mounted) return;
      setState(() {
        _refinedEntities = surface.entities;
        _refinedHiddenNames = surface.hiddenNames;
      });
      // Kept for when nobody has this screen open, which is when a group acts
      // on the device. Not from a round a probe missed: what it would have
      // said is not known.
      if (!unanswered && surface.probeVariants.isNotEmpty) {
        final saved = ref.read(savedNetworkDevicesProvider.notifier);
        await saved.recordVariants(
          saved.savedIdOf(widget.device),
          surface.probeVariants,
        );
      }
    } catch (e) {
      Log.spec.warning(
        'surface refinement failed for ${widget.device.host}',
        error: e,
      );
    }
  }

  /// Every distinct state call the declared entities need — usually one.
  ///
  /// A `button` entity carries an empty state command (a keypress has no
  /// state to poll), and rendering a request from the empty string would ask
  /// the device a malformed question.
  Set<String> get _stateCommands => _entities
      .map((e) => e.stateCommand)
      .where((command) => command.isNotEmpty)
      .toSet();

  /// What one poll round asks: the entities' state commands, plus — until
  /// [_refineSurface] has settled the surface — every command a variant
  /// probe reads. A probe can read a command no entity polls (the Elgato
  /// family tells a Light Strip from a Key Light by `get_accessory_info` and
  /// `get_light_settings`), and a probe with no reply matches nothing, so
  /// refining on the entities' replies alone dropped every probe-scoped
  /// light from the screen. Once settled the variant cannot change while
  /// the screen is open, so later rounds skip the probe-only commands.
  Set<String> get _pollCommands => {
    ..._stateCommands,
    if (!_surfaceRefined)
      for (final probe in widget.controls.stateProbes) probe.command,
  };

  /// Whether this device is driven over the Kasa TCP-JSON transport rather than
  /// SOAP/HTTP. It has no `setup.xml` and no UPnP control URLs; state and sends
  /// go over a raw socket instead, so the load and refresh paths fork on it.
  ///
  /// The transport string is asked of [NetworkCommandSender], which owns the
  /// routing table this screen is agreeing with. It used to be restated here
  /// as a private constant beside a private copy of the 9999 default, so the
  /// screen could — and did — disagree with the sender about what a Kasa
  /// device is and where it lives.
  bool get _isKasa => _entities.any(
    (e) =>
        e.actions.any((a) => a.transport == NetworkCommandSender.kasaTransport),
  );

  /// Whether this device's state is read over the Yeelight LAN socket. Its
  /// sibling of [_isKasa], with the same fork in the load and refresh paths.
  bool get _isYeelight => _entities.any(
    (e) => e.actions.any(
      (a) => a.transport == NetworkCommandSender.yeelightTransport,
    ),
  );

  /// Whether this device's commands go out exactly as its spec's `body`
  /// wrote them — a JSON datagram (WiZ, Sengled) or a text line (TiVo) — with
  /// no handler in between. The same fork as [_isYeelight] in the refresh
  /// path: its state command is a datagram, not an HTTP or SOAP request.
  bool get _isPlainLan => _entities.any(
    (e) => e.actions.any(
      (a) => NetworkCommandSender.isPlainLanTransport(a.transport),
    ),
  );

  /// Whether this is one of the devices a command checks on before it goes
  /// out: a pellet grill, a BGH air conditioner.
  bool get _asksBeforeSending => _entities.any(
    (e) => e.actions.any(
      (a) =>
          a.transport == PlainLanControlClient.udpTextTransport ||
          a.transport == PlainLanControlClient.udpFrameTransport,
    ),
  );

  /// Whether this device is a Philips purifier read and driven over its
  /// enveloped CoAP. Asked of the spec's handler rather than of an action,
  /// because a unit whose controls are all hidden still has readings.
  bool get _isPhilipsAir =>
      widget.controls.capabilities?.protocolHandler ==
      NetworkCommandSender.philipsAirTransport;

  /// The handler of a device spoken to over one encrypted session (an Android
  /// TV, a Tuya device), or null.
  String? get _lanHandler {
    final handler = widget.controls.capabilities?.protocolHandler;
    return NetworkCommandSender.isLanSessionTransport(handler) ? handler : null;
  }

  bool get _isAndroidTv => _lanHandler == kAndroidTvTransport;

  /// A TV this app has not paired with, and has to before it answers.
  bool _tvUnpaired = false;

  /// How to pair by a PIN on the TV's screen, where the spec says how.
  NetworkPinPairingDto? _pinPairing;

  /// The device turned the stored key or pairing away. Asking again with the
  /// same one is pointless, so polling stops and the way to replace it shows.
  bool _lanKeyRefused = false;

  /// What the spec has a person type in, held or not.
  List<NetworkCredentialDto> _askedCredentials = const [];

  /// Whether any of [_askedCredentials] is held, so could be changed.
  bool _codesHeld = false;

  /// Whether the way to replace a saved code is open.
  bool _changingCodes = false;

  bool get _awaitingPin => _pinPairing != null && _tvUnpaired;

  bool get _lanKeyMissing => _tvUnpaired || _missingCredentials.isNotEmpty;

  /// Whether an instanced entity enumerated any children this poll — a power
  /// strip. Drives the render fork: per-outlet switches instead of the single
  /// "Outlet" switch, which on a strip would only ever read "State unknown".
  bool get _hasInstanceChildren => _entities.any(
    (e) => e.isInstanced && (_instances[e.name]?.isNotEmpty ?? false),
  );

  /// The address the Kasa STATE POLL uses — the same rule the sender applies
  /// to a send (`devicePort ?? kasaPort`), stated against the sender's own
  /// constant so the two cannot drift. Sends do not come through here at all:
  /// they go to [NetworkCommandSender.sendAction], which owns the address.
  int get _kasaHostPort => widget.device.port ?? NetworkCommandSender.kasaPort;

  /// The Rabbit Air transport constant — the encrypted-JSON-over-UDP LAN
  /// protocol. Unlike Kasa, a Rabbit Air surface can be ALL readings (the
  /// sensors carry no actions), so the entity transport — which the codec
  /// fills from the state command's own declaration — counts too.
  static const _rabbitAirTransport = 'udp';

  /// Whether this device is driven over the Rabbit Air UDP transport. It has
  /// no `setup.xml`, and every exchange wants the stored user key, so the
  /// load, refresh and send paths all fork on this.
  bool get _isRabbitAir => _entities.any(
    (e) =>
        e.transport == _rabbitAirTransport ||
        e.actions.any((a) => a.transport == _rabbitAirTransport),
  );

  /// The address a Rabbit Air send/poll uses. Real discovery reports the
  /// mDNS SRV port (9009); the constant is the fallback.
  int get _rabbitAirHostPort =>
      widget.device.port ?? RabbitAirControlClient.defaultPort;

  /// The identity the user key is stored under: the Thing ID, which IS the
  /// device's mDNS hostname, falling back to the host when discovery carried
  /// no hostname (a manual entry — DHCP moving then means a re-prompt, not a
  /// key offered to the wrong device).
  String get _rabbitAirKeyScope => widget.device.hostname ?? widget.device.host;

  /// The shared Rabbit Air panel this screen delegates to — key handling,
  /// clock sync, polling and sends all live there now, one implementation
  /// serving this screen and the BLE device screen. The key lets the app
  /// bar's refresh button forward into it.
  final GlobalKey<RabbitAirControlsPanelState> _rabbitAirPanelKey =
      GlobalKey<RabbitAirControlsPanelState>();

  /// The transport a state command rides, taken from an entity bound to it.
  /// The codec sets an entity's transport from the command's own declaration
  /// (`http` for the Envoy's production poll, `tcp-json` for a Kasa read); a
  /// SOAP command declares none, so null here means the SOAP path.
  ///
  /// A pure reading is asked first. An entity with actions reports the
  /// transport its ACTIONS ride, which need not be its reading's: a Bravia's
  /// Power switch sends over IRCC SOAP and reads `get_power_status` over
  /// JSON-RPC HTTP. Taking the switch's answer rendered that HTTP command as
  /// SOAP, the render threw, and the whole screen opened on an error banner
  /// with no state at all. The Power Status sensor bound to the same command
  /// has no actions, so its transport IS the reading's.
  String? _stateTransport(String command) {
    String? fromActions;
    for (final entity in _entities) {
      final transport = entity.transport;
      if (entity.stateCommand != command || transport == null) continue;
      if (entity.actions.isEmpty) return transport;
      fromActions ??= transport;
    }
    // A probe-only command has no entity to borrow a transport from; the
    // surface carries the one it declares.
    return fromActions ??
        widget.controls.stateProbes
            .where((probe) => probe.command == command)
            .map((probe) => probe.transport)
            .firstOrNull;
  }

  /// Whether this device's readings arrive over MQTT — a Roomba, a Hisense
  /// set, a Dyson purifier.
  ///
  /// Like [_isKasa] this forks the load path, but for the opposite reason.
  /// Kasa has no description to fetch and polls instead; an MQTT device has no
  /// description AND nothing to poll, because it pushes. There is no request
  /// whose reply is the battery level.
  bool get _speaksMqtt => _entities.any(
    (e) =>
        e.transport == roombaTransport ||
        e.actions.any((a) => a.transport == roombaTransport),
  );

  /// Whether this device's commands ride the spec-declared WebSocket surface
  /// — a Samsung or LG set. Like [_speaksMqtt]: no description to fetch and
  /// nothing to poll, and nothing to open either — the sender opens and
  /// pairs the session on the first send, so a screen the user only looks at
  /// never raises the television's Allow prompt.
  bool get _speaksWebsocket => _entities.any(
    (e) =>
        e.transport == NetworkCommandSender.websocketTransport ||
        e.actions.any(
          (a) => a.transport == NetworkCommandSender.websocketTransport,
        ),
  );

  /// Whether this device is specifically a Roomba, which has a bespoke load
  /// path — credentials, an HA route, a controller holding the robot's one
  /// client slot — that no other MQTT device wants.
  ///
  /// Keyed on the spec's own `protocol_handler`, not on the transport: the
  /// transport string is `mqtt` for a Hisense set too, and taking the robot's
  /// path for a television would look up a BLID that does not exist.
  bool get _isRoomba => isRoombaControls(widget.controls);

  /// The robot's BLID, from the discovery announcement. Null means this screen
  /// was reached without one, which for a Roomba is not drivable.
  ///
  /// An EMPTY value counts as absent: a TXT record can carry a bare flag with
  /// no value, which the parser stores as `''`, and an empty BLID looks up no
  /// password and addresses no robot.
  String? get _blid => announcedBlid(widget.device.txt);

  /// Entities this transport can actually drive.
  ///
  /// rest980 publishes no locate endpoint, so in server mode the Locate button
  /// is not drawn at all. A button whose every press reports "unsupported" is
  /// worse than an absent one — it reads as a broken robot rather than as a
  /// server that does not offer that call.
  ///
  /// EVERY render path reads this rather than [_entities] — the switches, the
  /// selects, the keyboard, the instanced children, and what is handed to a
  /// child panel. Filtering one path and not its siblings draws exactly the
  /// dead control this exists to remove; it is latent today only because the
  /// robot spec happens to declare buttons and readings alone. [_entities]
  /// stays for the questions that are about the SPEC rather than about what
  /// to draw (does it declare a Kasa transport, does it need a description).
  List<NetworkEntityDto> get _drawableEntities {
    final roomba = _roomba;
    if (roomba == null) return _entities;
    return _entities
        .where(
          (entity) =>
              entity.actions.isEmpty ||
              entity.actions.every((a) => roomba.supports(a.commandName)),
        )
        .toList();
  }

  /// Whether anything on this screen needs the UPnP description document.
  ///
  /// SOAP is what it exists for and the only transport that needs it: a SOAP
  /// send and a SOAP state read both resolve their control URL out of it. A
  /// device whose surface is plain HTTP (a Roku's buttons, an Envoy's poll),
  /// binary UDP (a LIFX strip) or a raw socket (Kasa) has no `setup.xml` to
  /// fetch, and asking for one turns a working device into a permanent error
  /// screen: the request burns its full timeout, `_description` stays null and
  /// `_ready` never becomes true.
  ///
  /// Asked POSITIVELY — "does anything here ride SOAP" — and that is the
  /// point. It used to be the negative "is any state command NOT http",
  /// carved out per transport as each one arrived, which meant every transport
  /// added afterwards was included by default and had to remember to opt out.
  /// Two already had not: once the Kasa renderer was gated on
  /// `protocol_handler: tplink_smarthome`, the Tuya gas sensor and the
  /// Yeelight cube resolved no actions at all, `_isKasa` went false, and their
  /// tcp-json state commands sent both devices off to fetch a UPnP document
  /// from hardware that speaks framed JSON on a raw socket.
  bool get _needsDescription => _entities.any(
    (e) =>
        e.actions.any((action) => action.transport == 'soap') ||
        (e.stateCommand.isNotEmpty && e.transport == 'soap'),
  );

  /// Loaded enough to draw controls: the description is fetched, or nothing
  /// on this screen wants it.
  bool get _ready => _description != null || !_needsDescription;

  Future<void> _load() async {
    // The first call arrives on the far side of the credential lookup — an
    // FFI hop plus a keychain read — so the screen can already be gone: back
    // out of a device while it is opening and this ran on a defunct State,
    // where setState throws and every ref.read below reaches for providers
    // through a disposed ref. Every other entry into _load is a user gesture
    // on a mounted screen, so the guard costs them nothing.
    if (!mounted) return;
    // A Rabbit Air screen has nothing of its own to load: the key, the clock
    // sync and the poll are all the panel's. Taking the screen through
    // `_loading` would swap the panel out for the spinner on the very next
    // frame — destroying the State whose refresh is in flight, and building
    // a fresh one afterwards that starts the whole conversation again. So
    // Refresh forwards to the panel and leaves the tree standing. On first
    // load there is no panel yet and this falls through to the normal path,
    // whose Rabbit Air arm is then a no-op (the panel's own initState loads).
    final rabbitAirPanel = _rabbitAirPanelKey.currentState;
    if (_isRabbitAir && rabbitAirPanel != null) {
      setState(() => _error = null);
      await rabbitAirPanel.refresh();
      return;
    }
    setState(() {
      _loading = true;
      _certificateChanged = false;
      _lanKeyRefused = false;
      _error = null;
    });
    try {
      if (_isRoomba) {
        // Nothing to fetch and nothing to poll: the robot pushes. Opening the
        // session IS the load, and state arrives on a stream from here on.
        await _connectRoomba();
      } else if (_isKasa ||
          _isYeelight ||
          _isPhilipsAir ||
          _lanHandler != null) {
        // No description to fetch and no control URLs to resolve — poll the
        // relay state straight over the socket. The port is the protocol's, not
        // a UPnP LOCATION, so the SOAP port check below does not apply.
        await _refreshState();
      } else if (_speaksMqtt) {
        // Any other device that pushes over MQTT — a Hisense set, a Dyson
        // purifier. Nothing to fetch and nothing to poll — but the pushed
        // readings only exist if someone SUBSCRIBES, so that is what loading
        // means here. Refused quietly when the device is unpaired: the
        // credentials card is the ask, and a screen the user only looks at
        // must not become an error page over a reading. Without this arm the
        // else below demands a UPnP control port these devices never
        // advertise, and a working set loads as an error.
        await _subscribeMqttState();
      } else if (_speaksWebsocket) {
        // A television driven over its WebSocket surface. Nothing to fetch
        // (no UPnP description), nothing to poll, nothing to open here — the
        // sender opens and pairs the session on the first send. Without this
        // arm the else below demands a control port and, when the spec
        // declares one as a fallback, tries to fetch /setup.xml from a set
        // that serves no such document.
      } else if (_isRabbitAir) {
        // No description either — and the whole encrypted exchange (key,
        // clock sync, poll) is the shared panel's job. Forward the refresh;
        // a no-op on first load, when the panel has not mounted yet and its
        // own initState will do the loading.
        await _rabbitAirPanelKey.currentState?.refresh();
      } else {
        // Asked of the sender, which owns the rule: discovery first, then the
        // port the spec declares. Reading `widget.device.controlPort` here
        // meant only the discovered one, so a device added by hand — or found
        // by a transport carrying an address and no port — failed on this line
        // with its own spec naming the port two fields away.
        final port = _sender.controlPort;
        if (port == null) {
          // Nothing advertised a port and no spec declares one — not a device
          // this screen can drive.
          throw const SoapTransportException(
            'the device did not advertise a control port',
          );
        }
        if (_needsDescription) {
          final client = ref.read(soapControlClientProvider);
          _description ??= await client.fetchDescription(
            widget.device.host,
            port,
            // Where the device said its description lives, when it said —
            // /setup.xml is the fallback, not the rule (a Viera's LOCATION
            // names /nrc/ddd.xml).
            path: widget.device.ssdpDescriptionPath ?? '/setup.xml',
          );
        }
        // Outside the description branch: a device that needs no description
        // can still have state to poll (the Envoy's plain-HTTP telemetry). A
        // remote of stateless buttons has none, and the poll is a no-op.
        await _refreshState();
      }
      // Drop the spinner now — the buttons, readings and D-pad are ready. The
      // device-sourced option lists (a Roku's channels) are a slower, gated
      // fetch that must not hold the remote hostage: they load in the
      // background under the select card's own indicator. See [_loadingOptions].
      if (mounted) setState(() => _loading = false);
      _startStatePoll();
      unawaited(_refreshQuerySources());
      unawaited(_fetchEffects());
      unawaited(_refreshVolume());
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _certificateChanged = e is ControlCertificateChangedException;
        _lanKeyRefused = e is LanSessionKeyException;
        _error = friendlyErrorText(
          e,
          context: 'device control',
          fallback:
              'Could not reach the device. It may be offline or have a new '
              'network address — try scanning again.',
        );
      });
    }
  }

  /// The spec's own setup notes, offered beside a failure: for a device with a
  /// step that happens elsewhere, like a Yeelight's LAN Control toggle in its
  /// vendor app, that note is the actual answer to why this could not connect.
  /// Draws nothing for a spec with neither a setup nor a pairing block.
  Widget _setupHelpButton() {
    return FutureBuilder<SetupInstructionsDto?>(
      future: _setupHelp ??= ref
          .read(specCodecProvider)
          .setupInstructions(widget.controls.specYaml)
          .catchError((Object e) {
            Log.net.debug('no setup help for ${widget.device.host}: $e');
            return null;
          }),
      builder: (context, snapshot) {
        final instructions = snapshot.data;
        if (instructions == null) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              icon: const Icon(Icons.menu_book_outlined),
              label: const Text('How to connect'),
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute<void>(
                  builder: (_) => SetupInstructionsScreen(
                    deviceName: widget.device.name,
                    instructions: instructions,
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  /// The image editor for a Wi-Fi popled panel, sending the BLE backpack's
  /// GIF upload over UDP (see [PopledUdpImageLink]). Nothing while the spec is
  /// read, or for a spec whose upload this build cannot encode.
  Widget _popledImageEditor() {
    return FutureBuilder<ImageUploadDto?>(
      future: _popledImageUpload ??= ref
          .read(specCodecProvider)
          .loadDeviceSpec(widget.controls.specYaml)
          .then((spec) => spec.imageUpload)
          .catchError((Object e) {
            Log.net.debug('no picture surface for ${widget.device.host}: $e');
            return null;
          }),
      builder: (context, snapshot) {
        final upload = snapshot.data;
        if (upload == null || !upload.encodable) {
          return const SizedBox.shrink();
        }
        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              LedImageWidget(
                deviceId: widget.device.host,
                imageUpload: upload,
                specYaml: widget.controls.specYaml,
                link: PopledUdpImageLink(
                  ref.read(specCodecProvider),
                  _sender.popledClient,
                  widget.device.host,
                  _sender.popledPort,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Pictures go over Wi-Fi the way the Bluetooth version of this '
                'panel takes them. That has not been tried on a Wi-Fi panel '
                'yet.',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _resetCertificate() async {
    if (_resettingCertificate) return;
    final confirmed = await confirmAction(
      context,
      title: 'Forget the saved certificate?',
      message:
          'Do this only if the device was reset, replaced or had a firmware '
          'update you trust. If the change is unexpected, cancel and check '
          'what is answering at this address. Forgetting lets the app pin the '
          'certificate it sees next.',
      confirmLabel: 'Forget & retry',
    );
    if (!confirmed || !mounted) return;
    setState(() => _resettingCertificate = true);
    try {
      await ref
          .read(tlsTrustProvider)
          .forget(_credentialIdentity, host: widget.device.host);
      if (!mounted) return;
      setState(() => _certificateChanged = false);
      await _load();
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _error = friendlyErrorText(
          e,
          context: 'certificate reset',
          fallback: 'Could not forget the saved certificate. Try again.',
        );
      });
    } finally {
      if (mounted) setState(() => _resettingCertificate = false);
    }
  }

  /// The device's own identity in the credential store — the same handle the
  /// certificate pin is keyed by, for the same reason: a DHCP lease is not a
  /// device, and a value filed under one would be lost on the next renewal.
  String get _credentialIdentity => widget.device.credentialIdentity;

  /// Work out what this device still needs from a person: the credentials its
  /// spec says must be asked for, minus whatever is already stored.
  ///
  /// Failures are swallowed to an empty list. A screen that cannot read its
  /// own credential requirements must not become an error page — the device
  /// may well be one of the many that need none, and the sends themselves
  /// still fail visibly if it is not.
  Future<void> _refreshMissingCredentials() async {
    try {
      final codec = ref.read(specCodecProvider);
      final (declared, pairing) = await (
        codec.credentialsForDevice(widget.controls.specYaml),
        codec.networkPinPairing(widget.controls.specYaml),
      ).wait;
      // A device that names none never opens the credential store. Most of
      // the catalogue is that device, and the store is the platform keychain.
      // A WebSocket TV is no longer a carve-out here: required_credentials
      // reports its pairing token itself now, which is what wires the reader
      // for the group runner too — the screen-only exception this used to
      // carry left group runs re-pairing (Allow prompt and all) a set the
      // screen drove fine.
      if (declared.isEmpty) {
        if (mounted && _missingCredentials.isNotEmpty) {
          setState(() => _missingCredentials = const []);
        }
        return;
      }
      // This spec names some (or pairs at runtime), so the sends need the
      // store. Idempotent, and it is the only route by which this screen's
      // sender ever reads one.
      final store = ref.read(deviceCredentialStoreProvider);
      _sender.useCredentials(() => store.credentials(_credentialIdentity));
      final held = await _sender.currentCredentials();
      final asked = declared.where((c) => c.mustBeAskedFor).toList();
      final missing = asked
          .where((c) => (held[c.name] ?? '').isEmpty)
          .toList(growable: false);
      if (mounted) {
        setState(() {
          _askedCredentials = asked;
          _missingCredentials = missing;
          _codesHeld = missing.length < asked.length;
          _pinPairing = pairing;
          _tvUnpaired = pairing != null
              ? (held[pairing.credential] ?? '').isEmpty
              : _isAndroidTv && !AndroidTvCredentials.paired(held);
        });
      }
    } catch (e) {
      Log.net.debug('credential requirements unreadable: $e');
    }
  }

  /// Store one credential under the name its spec gave it, then reload.
  ///
  /// The reload is the point: the value that was missing is now held, so the
  /// state poll that failed on it can succeed, and the card that asked for it
  /// can leave.
  Future<void> _saveCredential(String name, String value) async {
    // A declared derivation means the person typed the human-readable secret
    // (Dyson's sticker Wi-Fi password) and the wire value is computed from it;
    // storing what was typed would hand the broker the wrong password forever.
    final derivation = _askedCredentials
        .where((c) => c.name == name)
        .map((c) => c.derivation)
        .firstOrNull;
    final stored = derivation == null
        ? value
        : await ref
              .read(specCodecProvider)
              .deriveCredentialValue(derivation: derivation, value: value);
    // A failed write (a locked keystore) propagates: the credentials card
    // catches it and tells the person, which nothing here used to.
    await ref
        .read(deviceCredentialStoreProvider)
        .save(_credentialIdentity, name, stored);
    // The screen can be gone by the time the keychain answers, and the
    // refresh below reads providers through a ref that death disposed.
    if (!mounted) return;
    await _credentialsChanged();
  }

  /// The sender holds what it read; this is the moment that changed.
  Future<void> _credentialsChanged() async {
    if (mounted) {
      setState(() {
        _changingCodes = false;
        _controlRefused = false;
      });
    }
    _sender.refreshCredentials();
    await _sender.resetLanSession();
    await _refreshMissingCredentials();
    if (mounted) await _load();
  }

  Future<void> _savePairing(Map<String, String> credentials) async {
    final store = ref.read(deviceCredentialStoreProvider);
    for (final MapEntry(key: name, :value) in credentials.entries) {
      await store.save(_credentialIdentity, name, value);
    }
    if (mounted) await _credentialsChanged();
  }

  /// Forget what was typed in for this device. Only that: a token its pairing
  /// issued is kept, since typing cannot bring it back.
  Future<void> _forgetCodes() async {
    final confirmed = await confirmAction(
      context,
      title: 'Forget the saved codes?',
      message:
          'This phone forgets them. The device does not change, and you '
          'will need to type them again to control it.',
      confirmLabel: 'Forget',
    );
    if (!confirmed || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      final store = ref.read(deviceCredentialStoreProvider);
      for (final code in _askedCredentials) {
        await store.forgetOne(_credentialIdentity, code.name);
      }
    } catch (e) {
      Log.net.warning('could not forget saved codes', error: e);
      messenger.showSnackBar(
        const SnackBar(content: Text('Could not forget the saved codes.')),
      );
    }
    if (mounted) await _credentialsChanged();
  }

  /// The quiet way to replace or drop a saved code: mistyped, or changed on
  /// the device since. The saved one is never shown.
  Widget _savedCodesRow() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (_changingCodes)
        DeviceCredentialsCard(
          missing: _askedCredentials,
          onSave: _saveCredential,
          title: 'Change saved codes',
          message: 'What you enter replaces the one saved on this phone.',
        ),
      Wrap(
        spacing: 8,
        children: [
          if (!_changingCodes)
            TextButton.icon(
              onPressed: () => setState(() => _changingCodes = true),
              icon: const Icon(Icons.key_outlined),
              label: const Text('Change saved codes'),
            ),
          TextButton.icon(
            onPressed: () => unawaited(_forgetCodes()),
            icon: const Icon(Icons.key_off_outlined),
            label: const Text('Forget saved codes'),
          ),
        ],
      ),
    ],
  );

  /// How to give this device the key it is missing, or another one.
  Widget _keyCard(List<NetworkCredentialDto> asked) => switch (_pinPairing) {
    final pairing? => NetworkPinPairingCard(
      device: widget.device,
      controls: widget.controls,
      pairing: pairing,
      again: !_tvUnpaired,
      onPaired: _savePairing,
    ),
    null when _isAndroidTv => AndroidTvPairingCard(
      host: widget.device.host,
      onPaired: _savePairing,
    ),
    null => DeviceCredentialsCard(missing: asked, onSave: _saveCredential),
  };

  /// Begin (or restart) the background state poll. A device with no state
  /// commands — a Roku's stateless button remote — has nothing to poll and
  /// never starts a timer. Idempotent: cancels any prior timer first, so a
  /// re-load does not leave two running.
  void _startStatePoll() {
    _statePoll?.cancel();
    if (_stateCommands.isEmpty) return;
    // A Rabbit Air device polls on the panel's own timer, under the panel's
    // own key and clock offset. This screen's poll had no way to make that
    // exchange and did not try: it walked the state commands, found no
    // description, logged, and then re-decoded and setState the whole screen
    // — a full rebuild every four seconds that could not change a thing.
    if (_isRabbitAir) return;
    if (_lanHandler != null && _lanKeyMissing) return;
    if (_awaitingPin) return;
    // A purifier read is a sync and a GET on a fresh socket, and the spec
    // says nothing of how many sessions a unit tolerates; it asks less often.
    // A grill holds one conversation at a time and wants 5 to 10 s between
    // them.
    _statePoll = Timer.periodic(
      _isPhilipsAir || _asksBeforeSending
          ? const Duration(seconds: 10)
          : const Duration(seconds: 4),
      (_) => unawaited(_tickStatePoll()),
    );
  }

  /// One background state refresh. Skips its turn — rather than stacking —
  /// while a read is already in flight, the screen is still loading, or the
  /// user is mid-send (don't fight an optimistic toggle). Transient errors are
  /// swallowed so a momentary blip does not blank a working screen; [_load] and
  /// the manual Refresh still surface failures.
  Future<void> _tickStatePoll() async {
    if (!mounted || _polling || _loading || _sending.isNotEmpty) return;
    if (_lanKeyRefused) return;
    _polling = true;
    final gen = _stateGen;
    try {
      await _refreshState(superseded: () => gen != _stateGen);
    } catch (_) {
      // Keep the last-known readings until a poll succeeds.
    } finally {
      _polling = false;
    }
  }

  /// Send every state request and re-decode every entity from the replies.
  ///
  /// [superseded], when given, is asked as each reply lands: true means a
  /// send began after this refresh asked, so its replies describe the state
  /// before that send and are dropped, decode and all (see [_stateGen]).
  Future<void> _refreshState({bool Function()? superseded}) async {
    // Its questions need the key as much as its buttons do, and the card
    // asking for the PIN says why nothing is known yet.
    if (_awaitingPin) return;
    if (_isKasa) {
      await _refreshStateKasa(superseded: superseded);
      return;
    }
    if (_isYeelight) {
      await _refreshStateYeelight(superseded: superseded);
      return;
    }
    if (_isPhilipsAir) {
      await _refreshStatePhilipsAir(superseded: superseded);
      return;
    }
    if (_lanHandler case final handler?) {
      await _refreshStateLanSession(handler, superseded: superseded);
      return;
    }
    if (_isPlainLan) {
      await _refreshStatePlainLan(superseded: superseded);
      return;
    }
    // An MQTT device PUSHES. There is no request whose reply is the battery
    // level, so there is nothing to poll here — [_subscribeMqttState]'s
    // stream fills the cards once the device is paired, and until then the
    // readings are honestly unknown. Without this branch the spec's state
    // topic falls through to the SOAP path below, which dereferences a
    // description this device never had, and every SUCCESSFUL command ends
    // in an error banner.
    if (_speaksMqtt) return;
    // A WebSocket device is push-shaped the same way: state, where a spec
    // declares any, arrives on the session's frames, and there is no request
    // whose reply is a reading.
    if (_speaksWebsocket) return;
    // Rabbit Air is push-shaped from this screen's point of view: the
    // encrypted exchange belongs to RabbitAirControlsPanel, which holds the
    // user key and the clock offset. See [_startStatePoll].
    if (_isRabbitAir) return;
    final codec = ref.read(specCodecProvider);
    final client = ref.read(soapControlClientProvider);

    // One reading that cannot be taken must not cost the others: each poll
    // fails on its own, and only a device where EVERY poll failed reports
    // the failure (as the first one) — that is a device not answering, not
    // one command the app cannot read.
    Object? firstFailure;
    StackTrace? firstTrace;
    var anySucceeded = false;
    for (final command in _pollCommands) {
      try {
        if (await _pollStateCommand(
          command,
          codec,
          client,
          superseded: superseded,
        )) {
          anySucceeded = true;
        }
      } catch (e, st) {
        Log.net.debug(
          'state poll "$command" failed on ${widget.device.host}: $e',
        );
        firstFailure ??= e;
        firstTrace ??= st;
      }
    }
    if (firstFailure != null && !anySucceeded) {
      Error.throwWithStackTrace(firstFailure, firstTrace!);
    }
    if (superseded?.call() ?? false) return;
    await _decodeEntities();
  }

  /// One state command's poll. True when a reading was taken, false when this
  /// command has nothing to poll on this device (no description to address a
  /// SOAP read through). A reply [superseded] disowns is not stored.
  Future<bool> _pollStateCommand(
    String command,
    SpecCodec codec,
    SoapControlClient client, {
    bool Function()? superseded,
  }) async {
    if (_stateTransport(command) == 'http') {
      await _refreshStateHttp(command, superseded: superseded);
      return true;
    }
    // Everything left resolves its address out of the description, so
    // without one there is no poll to make. Skipped rather than asserted
    // on: `_description` is legitimately null now that fetching one is
    // asked positively — a Tuya gas sensor's tcp-json `dp_query` reaches
    // here on a device that serves no UPnP document, and `!` would turn a
    // reading it simply cannot take into a crash.
    final description = _description;
    if (description == null) {
      Log.net.debug(
        'no state poll for "$command" on ${widget.device.host}: '
        'transport ${_stateTransport(command) ?? '<unknown>'} needs a '
        'device description and this device serves none',
      );
      return false;
    }
    final request = await codec.renderNetworkStateRequest(
      specYaml: widget.controls.specYaml,
      stateCommand: command,
    );
    final path = description.controlPathFor(request);
    if (path == null) return false;
    final returned = await client.send(
      description.host,
      description.port,
      path,
      request,
      urlBase: description.urlBase,
    );
    if (!(superseded?.call() ?? false)) _stateByCommand[command] = returned;
    return true;
  }

  /// The plain-HTTP state poll (the Envoy's production summary): render the
  /// request, send it, and flatten the reply into the name→value pairs the
  /// entity decoder reads. The Kasa poll's structural twin over HTTP — fill
  /// `_stateByCommand`, then the shared decode — but through
  /// [HttpControlClient], with the reply flattened here.
  ///
  /// `command` is whatever the entity's state binding resolved to: a command
  /// name on the Envoy, a bare path on a device whose spec declares its
  /// readings as `state_topic` (`/json/state` on a WLED controller). The Rust
  /// renderer owns that distinction; both arrive here as a request to send.
  ///
  /// A refusal (403, or 401 from the Envoy's JWT-gated firmware) is the same
  /// device-side policy a refused write is, so it raises the standing note
  /// and leaves the readings unknown rather than erroring the screen of a
  /// device that is otherwise answering.
  Future<void> _refreshStateHttp(
    String command, {
    bool Function()? superseded,
  }) async {
    final codec = ref.read(specCodecProvider);
    final request = await codec.renderNetworkHttpStateRequest(
      specYaml: widget.controls.specYaml,
      stateCommand: command,
      // A READ needs the credential as much as a write does: the Hue bridge's
      // sensor path embeds the whitelist username, and a poll rendered from an
      // empty map fails on a value the app is holding two lines away.
      // A READ needs the credential as much as a write does: the Hue bridge's
      // sensor path embeds the whitelist username. Empty for the devices that
      // declare none, which never opened the store.
      values: await _sender.currentCredentials(),
    );
    try {
      final body = await _sendNetworkHttp(request);
      if (superseded?.call() ?? false) return;
      _stateByCommand[command] = httpStateFields(body);
    } on ControlRefusedException {
      _controlRefused = true;
    }
  }

  /// The Kasa state poll: render `get_sysinfo`, send it over the socket, and
  /// flatten the reply into the name→value pairs the entity decoder reads.
  ///
  /// The SOAP path's structural twin — fill `_stateByCommand`, then decode —
  /// but over a raw socket with no control URL to resolve, and the reply is
  /// JSON flattened here rather than XML parsed by the transport client.
  /// [kasaStateFields] dispatches per reply shape: sysinfo lifts flat (the
  /// switch's `relay_state`), an emeter reply flattens to the dotted paths
  /// the HS110's sensors name.
  Future<void> _refreshStateKasa({bool Function()? superseded}) async {
    final codec = ref.read(specCodecProvider);
    final client = ref.read(kasaControlClientProvider);

    for (final command in _pollCommands) {
      final request = await codec.renderNetworkKasaStateRequest(
        specYaml: widget.controls.specYaml,
        stateCommand: command,
      );
      final reply = await client.send(
        widget.device.host,
        _kasaHostPort,
        request,
      );
      // Overtaken by a send: this reply and the rest of the round describe
      // the plug before it (see [_stateGen]).
      if (superseded?.call() ?? false) return;
      _stateByCommand[command] = kasaStateFields(reply);
      _rawStateReply[command] = reply;
      // The reply, so an "unknown state" is diagnosable from a log instead of a
      // blank card — a Kasa device that answers a shape we don't decode (a
      // bulb's light_state, a variant's renamed fields) is exactly where this
      // earns its keep.
      Log.net.debug('kasa $command <- ${widget.device.host}: $reply');
    }
    if (superseded?.call() ?? false) return;
    await _decodeInstances();
    await _decodeEntities();
  }

  /// The Yeelight state poll: render `get_prop`, send its line, and take the
  /// reply the codec has zipped onto the names the entity's mapping reads.
  Future<void> _refreshStateYeelight({bool Function()? superseded}) async {
    final codec = ref.read(specCodecProvider);
    final client = ref.read(yeelightControlClientProvider);
    for (final command in _pollCommands) {
      final request = await codec.renderNetworkYeelightStateRequest(
        specYaml: widget.controls.specYaml,
        stateCommand: command,
      );
      final reply = await client.send(
        widget.device.host,
        _sender.yeelightPort,
        request,
      );
      if (superseded?.call() ?? false) return;
      _stateByCommand[command] = reply.fields;
    }
    if (superseded?.call() ?? false) return;
    await _decodeEntities();
  }

  /// The handler-less state poll: send each state command's datagram and
  /// keep the reply, flattened to the dotted paths a `state_mapping` names.
  /// A remote of stateless buttons (a TiVo) has no command to ask and this
  /// is a no-op.
  Future<void> _refreshStatePlainLan({bool Function()? superseded}) async {
    final codec = ref.read(specCodecProvider);
    final client = ref.read(plainLanControlClientProvider);
    for (final command in _pollCommands) {
      final request = await codec.renderNetworkPlainStateRequest(
        specYaml: widget.controls.specYaml,
        stateCommand: command,
      );
      final fields = await client.send(widget.device.host, request);
      if (superseded?.call() ?? false) return;
      _stateByCommand[command] = fields;
    }
    if (superseded?.call() ?? false) return;
    await _decodeEntities();
  }

  /// The Philips purifier poll: one session's status, decrypted and flattened
  /// to the dotted paths the spec's mappings name. Every entity reads the same
  /// `get_status`, so one read fills every command this round asks.
  Future<void> _refreshStatePhilipsAir({bool Function()? superseded}) async {
    final client = ref.read(philipsAirControlClientProvider);
    final fields = await client.readStatus(
      widget.device.host,
      _sender.philipsAirPort,
    );
    if (superseded?.call() ?? false) return;
    for (final command in _pollCommands) {
      _stateByCommand[command] = fields;
    }
    await _decodeEntities();
  }

  /// What an encrypted session knows of its device: a television pushes, a
  /// Tuya device is asked now and then. Nothing without a key, which the card
  /// above the controls asks for.
  Future<void> _refreshStateLanSession(
    String handler, {
    bool Function()? superseded,
  }) async {
    if (_lanKeyMissing) return;
    final Map<String, String> fields;
    try {
      fields = await _sender.readLanSession(handler);
    } on LanSessionKeyException {
      if (mounted) setState(() => _lanKeyRefused = true);
      rethrow;
    }
    if (superseded?.call() ?? false) return;
    for (final command in _pollCommands) {
      _stateByCommand[command] = fields;
    }
    await _decodeEntities();
  }

  /// Enumerate each instanced entity's children from the raw reply and read
  /// each child's roles — a Kasa power strip's per-outlet on/off. A
  /// single-outlet plug reports no `children`, so this finds none and the plain
  /// switch renders instead. Kept beside [_decodeEntities] so a poll refreshes
  /// the outlets the same way it refreshes a plain reading.
  Future<void> _decodeInstances() async {
    final codec = ref.read(specCodecProvider);
    for (final entity in _entities.where((e) => e.isInstanced)) {
      final reply = _rawStateReply[entity.stateCommand];
      if (reply == null) continue;
      final children = await codec.listNetworkInstances(
        specYaml: widget.controls.specYaml,
        entityName: entity.name,
        stateReply: reply,
      );
      _instances[entity.name] = children;
      for (final child in children) {
        final readings = await codec.readNetworkInstance(
          specYaml: widget.controls.specYaml,
          entityName: entity.name,
          stateReply: reply,
          instanceId: child.id,
        );
        _instanceReadings['${entity.name}/${child.id}'] = {
          for (final reading in readings) reading.role: reading.reading,
        };
      }
    }
  }

  /// The Home Assistant entity driving this robot, if any.
  ///
  /// Either the device came FROM Home Assistant's own list — in which case the
  /// entity id is the only identity it has — or a robot found on the network
  /// has since been pointed at HA by the transport chooser.
  String? get _haEntityId => widget.device.txt['ha_entity_id'];

  /// Open the robot's session and start taking its state pushes.
  ///
  /// Which transport this builds — Home Assistant, a rest980 server, or the
  /// robot's own protocol — is decided by the device and its stored
  /// credential. Nothing else on this screen branches on the choice, because
  /// all three hand back state keyed by the same dotted paths.
  Future<void> _connectRoomba() async {
    // Retry re-enters this. Without releasing first, each attempt orphans the
    // previous controller — its 2-second poll timer keeps firing, its state
    // subscription keeps delivering, and the listenManual handle keeps
    // roombaClientProvider alive forever. On the direct path that pins the
    // robot's ONE client slot open, which is precisely the failure the handle
    // exists to prevent.
    await _releaseRoomba();

    // A device that came FROM Home Assistant's list carries its entity id and
    // nothing else — no BLID to look anything up by — so that case is settled
    // before the store is consulted at all.
    //
    // A robot HA drives needs no BLID and no password in THIS app, because HA
    // is holding them. That is a real advantage of the route rather than an
    // implementation detail, and it is the only route that works for a robot
    // this phone cannot reach.
    //
    // The absent BLID is what makes this an HA device, so it is part of the
    // test. A robot with both — seen once through HA and later adopted
    // directly on the LAN, its cached TXT holding the union — is a robot this
    // phone CAN reach, and the store below is what knows which route the user
    // last chose (`credentials.haEntityId`). Taking the HA route on the mere
    // presence of the key made that choice unchangeable: the key survives
    // every later sighting, so a direct adoption could never take effect and
    // the robot hard-failed whenever HA was not connected.
    final blid = _blid;
    final deviceEntityId = _haEntityId;
    if (blid == null && deviceEntityId != null && deviceEntityId.isNotEmpty) {
      await _connectViaHomeAssistant(deviceEntityId);
      return;
    }

    if (blid == null) {
      throw const RoombaConnectionException(
        'This robot did not announce a BLID, so there is no identity to look '
        'a password up by. Scan again.',
      );
    }
    final credentials = await ref
        .read(roombaCredentialStoreProvider)
        .credentials(blid);
    if (credentials == null) {
      // Nothing to drive it directly with. An entity id on the sighting is
      // then the only route left, so a robot known to both this LAN and Home
      // Assistant still opens — it just prefers the direct password when one
      // exists, which is the choice the user made by adopting it.
      if (deviceEntityId != null && deviceEntityId.isNotEmpty) {
        await _connectViaHomeAssistant(deviceEntityId);
        return;
      }
      throw const RoombaConnectionException(
        'No password saved for this robot yet. Go back and adopt it first.',
      );
    }

    // A robot found on the network that the transport chooser has since
    // pointed at Home Assistant.
    final storedEntityId = credentials.haEntityId;
    if (storedEntityId != null && storedEntityId.isNotEmpty) {
      await _connectViaHomeAssistant(storedEntityId);
      return;
    }

    final controller = roombaControllerFor(
      credentials: credentials,
      host: widget.device.host,
      specYaml: widget.controls.specYaml,
      codec: ref.read(specCodecProvider),
      directClient: () {
        // Held, not read: see [_directClientHandle]. The callback only runs on
        // the direct path, so the rest980 path never takes the subscription.
        final handle = ref.listenManual(roombaClientProvider(blid), (_, _) {});
        _directClientHandle = handle;
        return handle.read();
      },
      restClient: () => ref.read(rest980ClientProvider),
    );
    _roomba = controller;
    _startRoombaState(controller);
    await controller.connect();
  }

  Future<void> _connectViaHomeAssistant(String entityId) async {
    // Settle the config first. `haRoombaClientProvider` answers from
    // `haConfigProvider`'s CURRENT value and is deliberately null while that
    // value is still loading — the right answer for a build method, and the
    // wrong one here. The config comes out of the keychain at startup, so a
    // robot adopted onto the Home Assistant route and opened from a cold
    // start raced it and lost: "Home Assistant is not connected in this app.
    // Connect it in Settings." on a robot whose HA connection was already
    // set up, curable only by backing out and coming in again. A config that
    // has already resolved settles on the same microtask, so the wait costs
    // the warm case nothing.
    try {
      await ref.read(haConfigProvider.future);
    } catch (_) {
      // Unreadable is "not connected", which the check below says properly.
    }
    if (!mounted) return;
    final haClient = ref.read(haRoombaClientProvider);
    if (haClient == null) {
      throw const RoombaConnectionException(
        'This robot is driven through Home Assistant, but Home Assistant is '
        'not connected in this app. Connect it in Settings.',
      );
    }
    final controller = HaRoombaController(client: haClient, entityId: entityId);
    _roomba = controller;
    _startRoombaState(controller);
    await controller.connect();
  }

  /// Let go of whatever Roomba session this screen is holding.
  ///
  /// Order matters: stop listening before closing, so a controller that emits
  /// on its way down does not land on a screen that has moved on. Awaited
  /// rather than fire-and-forget, because the caller is usually about to build
  /// a replacement and the robot only serves one client at a time.
  Future<void> _releaseRoomba() async {
    await _roombaState?.cancel();
    _roombaState = null;
    await _roomba?.close();
    _roomba = null;
    _directClientHandle?.close();
    _directClientHandle = null;
  }

  /// Subscribe BEFORE connecting: the robot pushes its whole shadow the moment
  /// a client subscribes, and a listener attached afterwards would miss the one
  /// message that fills the screen.
  void _startRoombaState(RoombaController controller) {
    _roombaState = controller.state.listen(
      _onRoombaState,
      onError: (Object e) {
        if (!mounted) return;
        setState(
          () => _error = friendlyErrorText(
            e,
            context: 'roomba state',
            fallback: 'Lost contact with the robot.',
          ),
        );
      },
    );
  }

  /// One state push, decoded into the readings the cards draw.
  ///
  /// The push is filed under every state topic the entities name, so
  /// [_decodeEntities] — which is the SOAP and Kasa paths' decoder, unchanged —
  /// finds it where it expects to. That shared decode is what makes a battery
  /// percentage mean the same thing whichever transport carried it.
  ///
  /// Through [_scheduleDecode], which is the other push transport's decode
  /// and exists for both of this callback's problems. A robot's shadow
  /// arrives as a burst — one message per changed section, back to back,
  /// and the whole shadow on connect — and each one used to start its own
  /// full-entity decode concurrently, rebuilding the screen per frame. And
  /// an `async` listener has nowhere to throw: one undecodable push became
  /// an uncaught zone error rather than a logged line and a next chance.
  void _onRoombaState(Map<String, String> fields) {
    for (final command in _stateCommands) {
      _stateByCommand[command] = {...?_stateByCommand[command], ...fields};
    }
    _scheduleDecode();
  }

  Future<void> _sendRoomba(NetworkActionDto action) async {
    final controller = _roomba;
    if (controller == null) {
      throw const RoombaConnectionException('Not connected to the robot.');
    }
    await controller.sendCommand(action.commandName);
  }

  /// Decode every entity from whatever `_stateByCommand` currently holds — the
  /// step shared by both transports' state refresh, so a reading means the
  /// same thing whichever socket carried it.
  /// The pushed readings a non-Roomba MQTT device serves, routed into the
  /// shared decode. Subscribes to every distinct state topic the entities
  /// bind — `stateCommand` IS the topic for an MQTT binding — through the
  /// sender's session, so state and sends share one broker connection and
  /// one client identity.
  Future<void> _subscribeMqttState() async {
    // A fresh attempt supersedes any scheduled retry.
    _mqttRetry?.cancel();
    _mqttRetry = null;
    final declaredTopics = <String>{
      for (final entity in _entities)
        if (!entity.isInstanced &&
            entity.stateCommand.isNotEmpty &&
            entity.transport == roombaTransport)
          entity.stateCommand,
    };
    if (declaredTopics.isEmpty) return;
    // An action carries the richest credential mapping when the device has
    // one; a readings-only device (a Dyson: entities, zero commands) has
    // none, and the session then logs in from stored credentials under the
    // literal names. Requiring an action here is what left exactly those
    // devices — the ones this subscription exists for — permanently silent.
    final action = _entities
        .expand((e) => e.actions)
        .where((a) => a.transport == roombaTransport)
        .firstOrNull;
    // Topics are subscribed as the DEVICE speaks them: `{serial}`-style
    // placeholders filled from what the app holds — the discovery TXT facts
    // (a Dyson's serial rides its mDNS record) and the stored credentials.
    // A topic still carrying a placeholder is NOT subscribed: a literal
    // "{serial}" matches nothing on any broker, and subscribing to it is
    // how these cards spent a release looking live while permanently
    // Unknown. Readings decode under the DECLARED topic, so the map back.
    final codec = ref.read(specCodecProvider);
    final values = <String, String>{
      ...widget.device.txt,
      ...await _sender.currentCredentials(),
    };
    final declaredByFilled = <String, String>{};
    for (final declared in declaredTopics) {
      final String filled;
      try {
        filled = await codec.fillMqttStateTopic(
          topic: declared,
          values: values,
        );
      } catch (e) {
        // The fill refuses a value carrying the MQTT topic language (`/`,
        // `+`, `#`): a spoofed or malformed serial would not fill a level, it
        // would widen this subscription to topics the spec never named. One
        // refused topic costs its own reading, never the whole screen.
        Log.net.warning(
          'mqtt state topic "$declared" was refused on ${widget.device.host}'
          ' — not subscribing: $e',
        );
        continue;
      }
      if (filled.contains('{')) {
        Log.net.info(
          'mqtt state topic "$declared" still carries a '
          'placeholder after filling from discovery and stored '
          'credentials — not subscribing; the reading stays unknown '
          'until the missing value is known',
        );
        continue;
      }
      declaredByFilled[filled] = declared;
    }
    if (declaredByFilled.isEmpty || !mounted) return;
    try {
      final stream = await _sender.subscribeMqttState(
        action,
        declaredByFilled.keys.toList(),
      );
      await _mqttStateSub?.cancel();
      _mqttStateSub = stream.listen(
        (message) {
          final declared = declaredByFilled[message.topic];
          if (declared == null || !mounted) return;
          // A delivered message is proof the session actually works, so reset the
          // backoff here — NOT when listen() merely attached, which a flapping
          // connection reaches every 2 s and would pin the backoff at its floor.
          _mqttBackoff = Duration.zero;
          _stateByCommand[declared] = httpStateFields(message.payload);
          _scheduleDecode();
        },
        onError: (Object e) {
          Log.net.debug('mqtt state stream on ${widget.device.host}: $e');
          // A broker drop errors the stream; re-subscribe so pushed readings
          // resume instead of freezing until the screen is reopened.
          _scheduleMqttResubscribe();
        },
      );
    } on Exception catch (e) {
      // subscribeMqttState threw. On FIRST load (backoff still zero) that is
      // "unpaired / unreachable" — the credentials card is the ask, and looping
      // would train people to paste secrets — so leave it. But mid-RECONNECT
      // (backoff already engaged by a drop) this is the retry itself failing
      // because the broker is still down; keep retrying, or the resubscribe
      // chain dies and readings freeze until the screen is reopened.
      Log.net.debug('mqtt state unavailable on ${widget.device.host}: $e');
      if (_mqttBackoff != Duration.zero) _scheduleMqttResubscribe();
    }
  }

  /// Re-subscribe the MQTT state stream after it errored, on a bounded,
  /// growing backoff. Only one retry is ever pending, and none is scheduled
  /// once the screen is disposed.
  void _scheduleMqttResubscribe() {
    if (!mounted || _mqttRetry != null) return;
    _mqttBackoff = _mqttBackoff == Duration.zero
        ? const Duration(seconds: 2)
        : Duration(seconds: (_mqttBackoff.inSeconds * 2).clamp(2, 30));
    _mqttRetry = Timer(_mqttBackoff, () {
      _mqttRetry = null;
      if (mounted) unawaited(_subscribeMqttState());
    });
  }

  /// Whether a WebSocket device's lists are waiting for somebody to ask.
  bool _listsWait = false;

  /// Whether a decode pass is running, and whether pushes arrived during it.
  ///
  /// The poll path coalesces with [_polling]; this is the push path's
  /// equivalent. A broker replaying its retained messages delivers a burst —
  /// one per topic, back to back — and without this each push ran its own
  /// full-entity decode concurrently and rebuilt the whole screen per frame.
  bool _decoding = false;
  bool _decodeQueued = false;

  /// Decode once for however many pushes arrived, and never let a decode
  /// failure escape as an unhandled zone error: the stream outlives any one
  /// bad payload, and the next push gets another chance.
  void _scheduleDecode() {
    if (_decoding) {
      _decodeQueued = true;
      return;
    }
    _decoding = true;
    unawaited(() async {
      try {
        do {
          _decodeQueued = false;
          await _decodeEntities();
        } while (_decodeQueued && mounted);
      } catch (e) {
        Log.net.warning(
          'decode after mqtt push on ${widget.device.host} failed: $e',
        );
      } finally {
        _decoding = false;
      }
    }());
  }

  /// Hand a response the app could not make sense of to the device's
  /// report banner. Recording sends nothing.
  void _recordAnomaly(SvcReportResponse response) {
    // No spec key, no banner to show it in (WifiDeviceReportBanner).
    final specKey = widget.specKey;
    if (!mounted || specKey == null) return;
    ref
        .read(responseAnomaliesProvider.notifier)
        .record(wifiAnomalyKey(widget.device, specKey), response);
  }

  Future<void> _decodeEntities() async {
    await _refineSurface();
    final codec = ref.read(specCodecProvider);
    for (final entity in _entities) {
      // Instanced entities are read per-child in _decodeInstances, not here.
      if (entity.isInstanced) continue;
      final returned = _stateByCommand[entity.stateCommand];
      final reading = returned == null
          ? null
          : await codec.readNetworkEntity(
              specYaml: widget.controls.specYaml,
              entityName: entity.name,
              returned: returned,
            );
      _readings[entity.name] = reading;
      // Only the cards in [_roleCards] draw roles, so only they pay for the
      // read.
      final roles = returned == null || !_roleCards.contains(entity.platform)
          ? const <NetworkRoleReadingDto>[]
          : await codec.readNetworkEntityRoles(
              specYaml: widget.controls.specYaml,
              entityName: entity.name,
              returned: returned,
            );
      _roleReadings[entity.name] = {
        for (final role in roles) role.role: role.reading,
      };
      if (reading == null) {
        _readings[entity.name] =
            _roleReadings[entity.name]![_mainRole[entity.platform]];
      }
      // A fresh decode supersedes a slider position the user was holding —
      // the device has now said where it actually is. A role reading says
      // so as much as the single one: a ratgdo door's position is a role.
      if (reading != null || roles.isNotEmpty) {
        _pendingSetpoints.remove(entity.name);
      }
      // Say WHY a card reads "State unknown": the state command answered, but
      // no field in it mapped to this entity's reading. Without this the app is
      // silent about a real gap (a bulb's light_state, a variant's renamed
      // keys), which is exactly the "nothing's logged" complaint.
      if (reading == null &&
          roles.isEmpty &&
          returned != null &&
          entity.stateCommand.isNotEmpty &&
          // Not a robot's shadow: it arrives a section at a time
          // (_onRoombaState merges them), so until the rest lands most
          // entities have no field yet — and a finding, once recorded,
          // stays on the banner of a robot that is behaving.
          _roomba == null) {
        Log.net.debug(
          'kasa/${entity.name}: state command '
          '"${entity.stateCommand}" answered but no field mapped to a reading '
          '(keys: ${returned.keys.join(", ")})',
        );
        // And offer to tell us: the "unexpected response" banner. Key
        // names only, never the reply's values (SvcReportResponse).
        _recordAnomaly(
          SvcReportResponse.unmappedState(
            command: entity.stateCommand,
            entity: entity.name,
            keys: returned.keys,
          ),
        );
      }
      // A value outside the spec's options (an unrecognised Crock-Pot
      // mode): the card says "Unrecognized state", and the banner offers to
      // report it.
      if (reading != null && reading.kind == NetworkReadingKind.unknownOption) {
        _recordAnomaly(
          SvcReportResponse.unrecognizedValue(
            where: 'command:${entity.stateCommand}',
            entity: entity.name,
            raw: reading.raw,
          ),
        );
      }
    }
    if (mounted) setState(() {});
  }

  /// Fetch the option lists — and current selections — that live on the
  /// device rather than in the spec.
  ///
  /// Separate from [_refreshState] because it is a different transport and a
  /// different failure: these are plain GETs whose answers are XML lists, and
  /// on the devices this exists for they keep answering even when commands
  /// are refused. So a failure here costs the list and nothing else — the
  /// buttons beside it still work, and the screen must not become an error
  /// page over a channel list.
  ///
  /// A list asked for over a WebSocket needs a session, and opening the first
  /// one makes the device ask its owner whether to allow it. That is for a
  /// tap to start ([asked]), not for looking at the screen.
  Future<void> _refreshQuerySources({bool asked = false}) async {
    final sources = _entities.map((e) => e.optionsSource).nonNulls;
    if (sources.isEmpty) return;
    if (sources.any((source) => source.socketUri != null)) {
      final waits = !asked && !await _sender.canAskWebsocket();
      if (!mounted) return;
      setState(() => _listsWait = waits);
      if (waits) return;
    } else if (_sender.controlPort == null) {
      return;
    }

    if (mounted) setState(() => _loadingOptions = true);
    try {
      await _fetchQuerySources();
    } finally {
      if (mounted) setState(() => _loadingOptions = false);
    }
  }

  /// The entries [source] lists, by whichever way it is asked for.
  Future<List<QueryEntry>> _readQuerySource(QuerySourceDto source) async {
    final uri = source.socketUri;
    if (uri != null) {
      return readSocketQuery(await _sender.askWebsocket(uri), source);
    }
    final body = await _sendNetworkHttp(
      HttpRequestDto(method: source.method, path: source.path, body: ''),
    );
    return readQuerySource(body, source);
  }

  /// Read a WebSocket TV's volume, which it answers only when asked. A TV
  /// that would put up its pairing prompt is not asked, and one that does not
  /// answer leaves the card saying Unknown: a reading is not worth an error.
  Future<void> _refreshVolume() async {
    for (final entity in _entities) {
      final source = entity.stateSource;
      final uri = source?.socketUri;
      if (entity.platform != 'number' || source == null || uri == null) {
        continue;
      }
      try {
        if (!await _sender.canAskWebsocket()) return;
        final gen = _stateGen;
        final reply = await _sender.askWebsocket(uri);
        final field = source.valueAttribute;
        // The spec does not say how the reply is laid out. Older sets put the
        // number at the top and newer ones under `volumeStatus`.
        final raw =
            jsonAt(reply, field) ?? jsonAt(reply, 'volumeStatus.$field');
        final number = double.tryParse(raw ?? '');
        if (raw == null || number == null || !mounted || gen != _stateGen) {
          continue;
        }
        setState(() {
          _pendingSetpoints.remove(entity.name);
          _readings[entity.name] = NetworkReadingDto(
            kind: NetworkReadingKind.number,
            number: number,
            raw: raw,
          );
        });
      } catch (e) {
        Log.net.debug('no volume from ${widget.device.host}: $e');
      }
    }
  }

  static bool _movesVolume(NetworkEntityDto entity) =>
      entity.platform == 'number' && entity.stateSource != null ||
      const {'volume_up', 'volume_down', 'mute'}.contains(entity.key);

  Future<void> _fetchQuerySources() async {
    for (final entity in _entities) {
      final options = entity.optionsSource;
      if (options == null) continue;
      try {
        _fetchedOptions[entity.name] = await _readQuerySource(options);
        _optionsUnavailable.remove(entity.name);

        final state = entity.stateSource;
        if (state == null) continue;
        final current = await _readQuerySource(state);
        _currentOption[entity.name] = current.firstOrNull?.value;
      } on ControlRefusedException {
        // A refused list is the same device-side gate as a refused keypress —
        // show the note that names the setting. Without this the user sees an
        // empty channel list on a TV they know has channels, with no hint why.
        _controlRefused = true;
      } catch (e) {
        // Not an error-page failure — the buttons beside the list still work —
        // but not silent either: the card says the list could not be loaded,
        // which is a different thing from the device listing nothing.
        _optionsUnavailable.add(entity.name);
        Log.net.debug('query source failed for ${entity.name}: $e');
      }
    }
    if (mounted) setState(() {});
  }

  /// What the device calls its effects, for a light whose spec can only say
  /// they are numbered. Asked for once a load and not with every poll: these
  /// are small controllers.
  List<({double value, String label})> _effects = const [];

  Future<void> _fetchEffects() async {
    final unnamed = _entities.any(
      (e) =>
          e.platform == 'light' &&
          e.options.isEmpty &&
          e.actions.any(
            (a) => a.role == 'set_effect' && a.max == null && a.choices.isEmpty,
          ),
    );
    if (!unnamed) return;
    final names = await fetchEffectNames(
      codec: ref.read(specCodecProvider),
      specYaml: widget.controls.specYaml,
      sender: _sender,
    );
    if (names != null && mounted) {
      setState(() => _effects = effectChoices(names));
    }
  }

  /// Send one action, with its read-back values fetched fresh first.
  ///
  /// Every failure is caught and reported here, so the answer is the only way a
  /// caller can tell: true when the device took the command (whether or not the
  /// read-back after it worked), false when it did not.
  Future<bool> _send(
    NetworkEntityDto entity,
    NetworkActionDto action, {
    String? value,
    Map<String, String>? values,
  }) async {
    if (action.transport == kTuyaTransport) {
      final warning = tuyaWarning(action.commandName);
      if (warning != null) {
        final sure = await confirmAction(
          context,
          title: '${entity.name}?',
          message: warning,
          confirmLabel: 'Continue',
          dangerous: true,
        );
        if (!mounted) return false;
        if (!sure) {
          setState(() => _pendingSetpoints.remove(entity.name));
          return false;
        }
      }
    }
    // Everything but SOAP is independent — no read-back coupling — so it does
    // not serialize behind the single-SOAP-write gate the Crock-Pot needs.
    // Asked of the sender rather than restated here: this was a third copy of
    // the list and it had already fallen two transports behind, so a
    // television's button and a Bambu's pause both queued behind a SOAP write
    // that was never going to happen.
    final independent = NetworkCommandSender.isIndependentTransport(action);
    // The disabled controls are the visible gate; this is the real one — a
    // tap can race the rebuild that greys the SOAP controls out.
    if (!independent && _soapSending != null) return false;
    final sent = <String, String>{...?values};
    if (value != null && action.userParams.isNotEmpty) {
      sent[action.userParams.first] = value;
    }
    // Asked here, once, for every card that can reach this action.
    final question = confirmationFor(action, sent);
    if (question != null) {
      final label = UnclaimedActions.labelFor(action.role);
      final yes = await confirmAction(
        context,
        title: '${entity.name}: $label?',
        message: question,
        confirmLabel: label,
        warning: Theme.of(context).colorScheme.error,
        dangerous: true,
      );
      if (!yes || !mounted) return false;
    }
    setState(() {
      _sending.add(entity.name);
      if (!independent) _soapSending = entity.name;
      _error = null;
      // A poll already on the wire now answers for the state before this.
      _stateGen++;
    });
    try {
      // The ROBOT's path, not the transport's. `roombaTransport` is literally
      // 'mqtt', so keying the fork on it alone sent every Hisense key press
      // and every Bambu print command into `_sendRoomba`, which answered
      // "Not connected to the robot." — 43 commands across two devices that
      // have no BLID and never wanted one. `_isRoomba` asks the spec's
      // `protocol_handler`, which is the question this fork is really about:
      // the Roomba is the device with a bespoke credential store, an HA route
      // and a controller holding its one client slot. Every other MQTT device
      // takes the generic arm, which renders through the spec.
      if (_isRoomba && action.transport == roombaTransport) {
        await _sendRoomba(action);
      } else {
        await _sender.sendAction(
          action,
          sent,
          description: _description,
          // Null by construction: a Rabbit Air device forks to
          // RabbitAirControlsPanel above, and that panel's transport owns
          // the user key. Nothing that reaches this generic send is on the
          // Rabbit Air transport.
          rabbitAirKey: null,
          confirmed: question != null,
        );
      }
      if (mounted) {
        setState(() {
          switch (action.role) {
            case 'turn_on':
              _lastSentOn[entity.name] = true;
            case 'turn_off':
              _lastSentOn[entity.name] = false;
            case 'toggle':
              // Inverts whatever the device holds, which is not known.
              _lastSentOn.remove(entity.name);
          }
        });
      }
      // The read-back has its own catch, because by here the device HAS
      // accepted the command. Sharing the catch below reported a failed
      // re-read as "The device did not accept that. Try again." — advice that
      // is wrong twice over: it did accept it, and trying again would send the
      // command a second time. What actually went wrong is that the screen no
      // longer knows what the device is showing.
      try {
        // The reply acknowledges the request, it does not report the resulting
        // state — the Crock-Pot doesn't always take a setting. Read back
        // whatever state this screen polls; a remote of stateless buttons has
        // none.
        if (_stateCommands.isNotEmpty) await _refreshState();
        // A launch changes which option is current, and nothing else reports
        // that — re-read the selection the device now names.
        final met = _listsWait;
        if (entity.optionsSource != null && entity.stateSource != null || met) {
          await _refreshQuerySources();
        }
        if (_movesVolume(entity) || met) unawaited(_refreshVolume());
      } catch (e) {
        if (!mounted) return true;
        setState(() {
          if (e is ControlRefusedException) _controlRefused = true;
          _error = silenceExplainedErrorText(
            e,
            context: 'device control read-back',
            fallback:
                'The device took that, but the app could not read back what '
                'it did — the values here may be out of date.',
          );
        });
      }
      return true;
    } catch (e) {
      if (!mounted) return false;
      setState(() {
        // A refused setpoint goes back to what the device last reported.
        // Held, it drew a garage door at 30% while the door had not moved,
        // until some later read happened to land. Only this send's own
        // value (a value-less open or stop failing says nothing about it),
        // and not on a timeout: the device may have taken it after all.
        if (value != null && e is! ControlTimeoutException) {
          _pendingSetpoints.remove(entity.name);
        }
        if (e is LanSessionKeyException) _lanKeyRefused = true;
        // A refusal is a device setting, not a transient failure: remember it
        // so the screen can explain the gate instead of leaving the user to
        // read one error at a time.
        if (e is ControlRefusedException) _controlRefused = true;
        // A power command that failed leaves the position unknown again:
        // the last one sent no longer describes anything, and on a timeout
        // nobody knows which of the two the device is in.
        if (const {'turn_on', 'turn_off', 'toggle'}.contains(action.role)) {
          _lastSentOn.remove(entity.name);
        }
        _error = friendlyErrorText(
          e,
          context: 'device control',
          fallback: action.role == 'launch_app' && e is HttpNotFoundException
              ? 'The TV did not find that app. It may not be installed.'
              : 'The device did not accept that. Try again.',
        );
      });
      return false;
    } finally {
      if (mounted) {
        setState(() {
          _sending.remove(entity.name);
          if (_soapSending == entity.name) _soapSending = null;
        });
      }
    }
  }

  /// One plain-HTTP exchange through the sender, which owns the ECP2
  /// session and the plain-ECP fallback alike.
  Future<String> _sendNetworkHttp(HttpRequestDto request) =>
      _sender.sendHttpRequest(request);

  /// Whether [action]'s control must sit out the current SOAP write. Only a
  /// SOAP action locks out — see [_soapSending]. Same question as the
  /// `independent` gate in [_send], asked of the same place, so the greyed-out
  /// control and the refused tap cannot disagree about which is which.
  bool _lockedFor(NetworkActionDto? action) =>
      action != null &&
      !NetworkCommandSender.isIndependentTransport(action) &&
      _soapSending != null;

  /// Toggle one outlet of a power strip: send the child-scoped command with
  /// the outlet's id threaded into `context.child_ids` (via the action's
  /// instance params), then re-poll so the switch snaps to the strip's true
  /// state. The busy key is "entity/childId", so one outlet's spinner does
  /// not disable its siblings.
  ///
  /// Through [NetworkCommandSender], exactly as [_send] is. This used to
  /// render and write the socket itself — its own codec call, its own client,
  /// its own idea of the port — so a power strip's outlets were the one
  /// control on this screen that did not inherit the sender's stored
  /// credentials, its address rule or anything else it will grow. The only
  /// thing that is this screen's is which values to supply.
  Future<void> _sendKasaChild(
    NetworkEntityDto entity,
    NetworkInstanceDto child,
    bool on,
  ) async {
    final action = _actionFor(entity, on ? 'turn_on' : 'turn_off');
    if (action == null) return;
    final key = '${entity.name}/${child.id}';
    setState(() {
      _sending.add(key);
      _error = null;
      // As in [_send]: an in-flight poll now describes the strip before this.
      _stateGen++;
    });
    try {
      await _sender.sendAction(action, {
        for (final param in action.instanceParams) param.param: child.id,
      }, description: _description);
      // Its own catch, as in [_send]: by here the strip HAS taken the
      // toggle. Sharing the catch below reported a timed-out re-read as
      // "did not accept that. Try again." — wrong, and a retry would send
      // the toggle a second time.
      try {
        await _refreshState();
      } catch (e) {
        if (!mounted) return;
        setState(() {
          if (e is ControlRefusedException) _controlRefused = true;
          _error = silenceExplainedErrorText(
            e,
            context: 'device control read-back',
            fallback:
                'The outlet took that, but the app could not read back what '
                'it did — the values here may be out of date.',
          );
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        // As in [_send]: a refusal is a device setting the screen explains.
        if (e is ControlRefusedException) _controlRefused = true;
        _error = friendlyErrorText(
          e,
          context: 'device control',
          fallback: 'The outlet did not accept that. Try again.',
        );
      });
    } finally {
      if (mounted) setState(() => _sending.remove(key));
    }
  }

  NetworkActionDto? _actionFor(NetworkEntityDto entity, String role) {
    for (final action in entity.actions) {
      if (action.role == role) return action;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    _temperatureUnit = ref.watch(temperatureUnitProvider);
    final scheme = Theme.of(context).colorScheme;
    final description = _description;

    return Scaffold(
      backgroundColor: scheme.surface,
      // The device-targeted promotion: label-roll supplies for a label printer,
      // filter kits for a Rabbit Air, etc., falling back to the global shop
      // banner for a device nothing targets. Zero-height when there is nothing
      // to show.
      bottomNavigationBar: DeviceAdBannerBar(
        category: widget.category,
        specKey: widget.specKey,
      ),
      appBar: AppBar(
        title: SavedTitle(
          savedNetwork(widget.device),
          fallback: description?.friendlyName ?? widget.device.displayName,
        ),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            onPressed: _loading ? null : () => unawaited(_load()),
            icon: const Icon(Icons.refresh),
          ),
          DeviceMenuButton(savedNetwork(widget.device)),
        ],
      ),
      body: SafeArea(
        child: FutureBuilder<SafetyAdvisoryDto?>(
          future: _safetyAdvisory,
          builder: (context, snapshot) {
            final safety = snapshot.data;
            final controls = _controlsList(context, description);
            if (safety == null) return controls;
            return SafetyAdvisoryGate(
              advisory: safety,
              ackKey: widget.device.credentialIdentity,
              child: controls,
            );
          },
        ),
      ),
    );
  }

  /// Everything below the app bar: notices, readings and controls.
  Widget _controlsList(
    BuildContext context,
    SoapDeviceDescription? description,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final error = _error;
    // With nothing to press yet the failure is the page, so it leads it.
    final hasControls = _ready && !_loading;
    final failure = error == null
        ? null
        : DeviceFailure(
            error,
            actions: [
              if (_wakes &&
                  !_controlRefused &&
                  !(hasControls && _wakeKeyInRemote))
                Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: _wakeButton(),
                ),
              _setupHelpButton(),
              if (_lanKeyRefused && !_lanKeyMissing)
                Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: _keyCard(_askedCredentials),
                ),
              if (_certificateChanged)
                Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: FilledButton.tonalIcon(
                    onPressed: _resettingCertificate
                        ? null
                        : () => unawaited(_resetCertificate()),
                    icon: _resettingCertificate
                        ? const SmallSpinner(size: 18)
                        : const Icon(Icons.key_off_outlined),
                    label: Text(
                      _resettingCertificate
                          ? 'Forgetting…'
                          : 'Forget certificate & retry',
                    ),
                  ),
                ),
            ],
          );
    final list = ListView(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 40),
      children: [
        // A spec that says nothing local is known to work says so here,
        // above what would otherwise be a name over an empty list.
        SpecLocalAccessNotice(specYaml: widget.controls.specYaml),
        // mDNS types / SSDP targets the matched spec does not describe,
        // or replies it could not read: the "oh hey" banner offers to
        // tell us. Nothing while the catalogue loads, for an opener that
        // did not know the spec, or when nothing is unexpected.
        WifiDeviceReportBanner(specKey: widget.specKey, device: widget.device),
        // Live camera, for a device whose spec declares one (Snapmaker U1).
        // Renders nothing otherwise.
        CameraViewCard(
          specYaml: widget.controls.specYaml,
          host: widget.device.host,
          identity: widget.device.credentialIdentity,
        ),
        if (failure != null && !hasControls) failure,
        if (_loading) ...[
          const SizedBox(height: 48),
          const Center(child: CircularProgressIndicator()),
          const SizedBox(height: 16),
          Center(
            child: Text(
              'Asking the device...',
              style: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
        ] else if (!_ready) ...[
          // Never reached the device: no cards. A toggle for a device
          // whose description was never fetched has nowhere to send.
          // Controls that need nothing fetched (a remote of plain-HTTP
          // buttons) never take this branch.
          Center(
            child: Padding(
              padding: const EdgeInsets.only(top: 32),
              child: FilledButton.icon(
                onPressed: () => unawaited(_load()),
                icon: const Icon(Icons.refresh),
                label: const Text('Try again'),
              ),
            ),
          ),
        ] else if (_isRabbitAir) ...[
          // The whole Rabbit Air surface — the key-entry card when no key
          // is stored, the entity cards otherwise — is the shared panel's;
          // this screen only supplies the LAN transport and the info rows.
          RabbitAirControlsPanel(
            key: _rabbitAirPanelKey,
            specYaml: widget.controls.specYaml,
            entities: _drawableEntities,
            transport: RabbitAirLanTransport(
              host: widget.device.host,
              port: _rabbitAirHostPort,
              keyScope: _rabbitAirKeyScope,
              client: ref.read(rabbitAirControlClientProvider),
              keyStore: ref.read(rabbitAirKeyStoreProvider),
            ),
          ),
          const SizedBox(height: 16),
          _deviceInfo(description),
        ] else ...[
          // Something the SPEC says this device needs and the app has not
          // been given — a printer's serial, read off its own touchscreen.
          // Above the controls because it is why they do not work: every
          // send below fails on the missing name until it is here.
          if (_tvUnpaired || _missingCredentials.isNotEmpty) ...[
            _keyCard(_missingCredentials),
            const SizedBox(height: 12),
          ],
          // The device answered our questions but refused a command. That
          // is a setting on the device, and saying so beats leaving the
          // user to conclude the app is broken — discovery worked, the
          // lists loaded, only control is gated.
          if (_controlRefused && !_lanKeyMissing) ...[
            if (_pinPairing != null)
              _keyCard(const [])
            else if (_codesHeld)
              DeviceCredentialsCard(
                missing: _askedCredentials,
                onSave: _saveCredential,
                title: 'The device refused the saved code',
                message:
                    'It may be mistyped, or changed on the device since. '
                    'Enter it again.',
              )
            else
              _controlGateNote(),
            const SizedBox(height: 12),
          ],
          // Readings and plain controls first, in the order the spec
          // declares them — but not a select (the channel picker goes below
          // the pad) and not the keyboard (placed by whether it's usable,
          // below), so a Roku's remote keeps a stable position whether the
          // app list is still loading or just came back.
          for (final entity in _drawableEntities.where(
            (entity) =>
                entity.platform != 'button' &&
                entity.platform != 'select' &&
                entity.platform != 'text' &&
                // Instanced entities render per-outlet below, not here.
                // Which family's controls apply (a strip's per-outlet
                // switches, a bulb's light, a plug's relay) is the spec's
                // variant scoping, settled by _refineSurface — not a rule
                // here.
                !entity.isInstanced &&
                !_duplicatedByRemote(entity),
          )) ...[_entityCard(entity), const SizedBox(height: 12)],
          // A Wi-Fi LOY SPACE panel takes pictures as well: the image
          // editor, sending over the panel's UDP link instead of BLE, and
          // the spec's join-the-hotspot notes (the failure path shows
          // them already).
          if (isPopledPanel(widget.controls.capabilities)) ...[
            if (_error == null) _setupHelpButton(),
            _popledImageEditor(),
          ],
          // A power strip's outlets: one switch per child, named by its
          // alias, under a header that names it a strip. Empty (so nothing
          // renders) on a single-outlet plug.
          if (_hasInstanceChildren) ...[
            Row(
              children: [
                PowerStripIcon(
                  size: 22,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: 8),
                Semantics(
                  container: true,
                  header: true,
                  child: Text(
                    'Outlets',
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
          ],
          for (final entity in _drawableEntities.where((e) => e.isInstanced))
            for (final child
                in _instances[entity.name] ?? const <NetworkInstanceDto>[]) ...[
              _instanceSwitchCard(entity, child),
              const SizedBox(height: 12),
            ],
          // The remote's buttons share one card: twenty-seven separate
          // cards would bury the D-pad below the fold, and a remote is
          // one control surface, not a list of readings.
          if (_buttons.isNotEmpty) ...[
            _remoteCard(_buttons),
            const SizedBox(height: 12),
          ],
          // The keyboard when the device says a field is focused: right
          // under the controls, where a hand reaches after steering the
          // D-pad onto a search box — and above the channel picker, which
          // is the once-a-session tap.
          if (_keyboardFocused == true)
            for (final entity in _textEntities) ...[
              _entityCard(entity),
              const SizedBox(height: 12),
            ],
          // The channel picker is the foot of the remote: launching Plex
          // or Prime matters, but it is the tap you reach for once —
          // not the D-pad you steer with — so it waits under the pad
          // rather than pushing the pad down when its options arrive.
          for (final entity in _drawableEntities.where(
            (entity) => entity.platform == 'select',
          )) ...[_entityCard(entity), const SizedBox(height: 12)],
          // The keyboard when we cannot tell whether it's usable (no signed
          // session, or the query failed): parked at the very foot, out of
          // the way but still reachable — hiding a control the user might
          // need is worse than one extra card down here. A positive "no
          // field focused" is the one case it shows nowhere at all.
          if (_keyboardFocused == null)
            for (final entity in _textEntities) ...[
              _entityCard(entity),
              const SizedBox(height: 12),
            ],
          if (widget.controls.addressedLightActions.isNotEmpty)
            ..._linkedLights(),
          if (widget.controls.appLauncher case final launch?) ...[
            _appLauncher(launch),
            const SizedBox(height: 12),
          ],
          if (widget.controls.extraActions.isNotEmpty) ...[
            _moreCommands(),
            const SizedBox(height: 12),
          ],
          if (_hiddenNames.isNotEmpty) ...[
            _hiddenControlsNote(),
            const SizedBox(height: 12),
          ],
          if (_codesHeld && _missingCredentials.isEmpty) _savedCodesRow(),
          const SizedBox(height: 16),
          _deviceInfo(description),
        ],
      ],
    );
    return ControlsWithNotice(
      controls: list,
      notice: hasControls ? failure : null,
    );
  }

  List<NetworkEntityDto> get _buttons =>
      _drawableEntities.where((entity) => entity.platform == 'button').toList();

  /// Whether [entity] is a stateless switch whose every command the remote
  /// card below already offers as a key.
  ///
  /// A TV spec declares Power twice on purpose — a `switch` for a consumer
  /// that wants a direction, and the raw keys for the remote — and on a set
  /// that reports no power state (Roku over ECP; LG and Samsung, whose switch
  /// can only turn off) the switch has nothing to add: no state to show, and
  /// only sends the Power On/Off/Key buttons already make. Drawn anyway it was
  /// a card above the remote reading "State unknown" beside a toggle stuck at
  /// Off. Judged on the commands, not the names, so a switch that CAN do
  /// something the remote cannot — a discrete on where the remote has only a
  /// toggle — keeps its card, and a switch with state always does.
  bool _duplicatedByRemote(NetworkEntityDto entity) {
    if (entity.platform != 'switch' || entity.stateCommand.isNotEmpty) {
      return false;
    }
    if (entity.actions.isEmpty) return false;
    final remoteSends = {
      for (final button in _buttons)
        for (final action in button.actions)
          if (action.role == 'press') action.commandName,
    };
    return entity.actions.every(
      (action) => remoteSends.contains(action.commandName),
    );
  }

  /// The `text` entities (a Roku's on-screen keyboard). Placed by
  /// [_keyboardFocused] rather than in the ordinary entity list — above the
  /// channel picker when a field is focused, below it when the state is
  /// unknown, nowhere when the device says nothing is focused.
  Iterable<NetworkEntityDto> get _textEntities =>
      _drawableEntities.where((entity) => entity.platform == 'text');

  /// The lights behind a hub that cannot say what it is linked to. What they
  /// are doing is never shown: the hub's answer is that it sent the command.
  List<Widget> _linkedLights() {
    ref.watch(savedNetworkDevicesProvider);
    final saved = ref
        .read(savedNetworkDevicesProvider.notifier)
        .savedRecordOf(widget.device);
    // Nowhere to keep one.
    if (saved == null) return const [];
    final lights = saved.linkedLights;
    final text = Theme.of(context).textTheme;
    return [
      _cardTitle('Devices'),
      const SizedBox(height: 4),
      Text(
        'The hub does not list the devices linked to it. Add each one by the '
        'address on its label.',
        style: text.bodySmall,
      ),
      const SizedBox(height: 8),
      for (final light in lights) ...[
        _linkedLightCard(light, () => _editLinkedLight(lights, light)),
        const SizedBox(height: 12),
      ],
      Align(
        alignment: AlignmentDirectional.centerStart,
        child: OutlinedButton.icon(
          onPressed: () => unawaited(_editLinkedLight(lights, null)),
          icon: const Icon(Icons.add),
          label: const Text('Add a device'),
        ),
      ),
      const SizedBox(height: 12),
    ];
  }

  Widget _linkedLightCard(LinkedLight light, VoidCallback onEdit) {
    final actions = widget.controls.addressedLightActions;
    final entity = NetworkEntityDto(
      name: light.name,
      stateCommand: '',
      options: const [],
      isInstanced: false,
      actions: actions,
    );
    void send(String role, [String? value]) {
      final action = _actionFor(entity, role);
      if (action == null) return;
      // One at a time: the hub has a single buffer for what it is doing.
      _lightSends = _lightSends.then((_) async {
        if (!mounted) return;
        await _send(
          entity,
          action,
          value: value,
          values: {
            for (final param in action.instanceParams)
              param.param: light.address,
          },
        );
      });
    }

    return HubChildLightCard(
      key: ValueKey('linked-${light.address}'),
      label: light.name,
      isOn: null,
      brightness: null,
      brightnessMax: 100,
      busy: _sending.contains(light.name),
      onToggle: (on) => send(on ? 'turn_on' : 'turn_off'),
      onBrightness: _actionFor(entity, 'set_brightness') == null
          ? null
          : (percent) => send(
              'set_brightness',
              bytesToHex([(percent * 255 / 100).round()]).toUpperCase(),
            ),
      onEdit: onEdit,
    );
  }

  Future<void> _editLinkedLight(
    List<LinkedLight> lights,
    LinkedLight? editing,
  ) async {
    final saved = ref.read(savedNetworkDevicesProvider.notifier);
    final others = [
      for (final light in lights)
        if (light != editing) light,
    ];
    final answer = await askLinkedLight(
      context,
      editing: editing,
      taken: {for (final light in others) light.address},
    );
    if (answer == null) return;
    final light = answer.light;
    final at = editing == null ? lights.length : lights.indexOf(editing);
    await saved.recordLinkedLights(saved.savedIdOf(widget.device), [
      ...others.take(at),
      ?light,
      ...others.skip(at),
    ]);
  }

  Widget _appLauncher(NetworkActionDto launch) {
    const name = 'Open an app';
    final common = commonTvApps[launch.userParams.first] ?? const [];
    ref.watch(savedNetworkDevicesProvider);
    final saved = ref.read(savedNetworkDevicesProvider.notifier);
    return AppLauncherCard(
      common: common,
      recent: saved.savedRecordOf(widget.device)?.recentApps ?? const [],
      busy: _sending.contains(name),
      onOpen: (app) async {
        final opened = await _send(
          NetworkEntityDto(
            name: name,
            stateCommand: '',
            options: const [],
            isInstanced: false,
            actions: [launch],
          ),
          launch,
          value: app,
        );
        if (opened && mounted && !common.any((known) => known.value == app)) {
          await saved.recordApp(saved.savedIdOf(widget.device), app);
        }
        return opened;
      },
    );
  }

  /// What the device takes that none of its controls send, closed until asked
  /// for: a TV's digits, a charger's Pause. Open where it is all there is.
  Widget _moreCommands() {
    final actions = widget.controls.extraActions;
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        initiallyExpanded: _drawableEntities.isEmpty,
        shape: const Border(),
        collapsedShape: const Border(),
        title: Text('More commands (${actions.length})'),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'The app sends these but cannot show whether the device did them.',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          _unclaimedActions(
            NetworkEntityDto(
              name: widget.device.displayName,
              stateCommand: '',
              options: const [],
              isInstanced: false,
              actions: actions,
            ),
            const {},
          ),
        ],
      ),
    );
  }

  /// The hide rule's honest half: the spec declares controls this app cannot
  /// offer yet (a transport it does not speak, a binding it cannot resolve),
  /// and one muted line says so instead of silently pretending they were
  /// never declared.
  Widget _hiddenControlsNote() {
    final names = _hiddenNames;
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final label = names.length == 1
        ? '1 control in this device’s spec is not supported by this app '
              'yet (${names.single}).'
        : '${names.length} controls in this device’s spec are not '
              'supported by this app yet '
              '(${names.take(4).join(', ')}${names.length > 4 ? ', …' : ''}).';
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(Icons.info_outline, size: 16, color: scheme.onSurfaceVariant),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            label,
            style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
          ),
        ),
      ],
    );
  }

  /// The note shown once a device has refused a command.
  ///
  /// Deliberately says what still worked. A user whose TV ignores every
  /// button is entitled to wonder whether the app found the right device at
  /// all; naming the setting — and pointing out that finding it and reading
  /// from it both succeeded — turns a mystery into one toggle to flip.
  Widget _controlGateNote() {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return Card(
      margin: EdgeInsets.zero,
      color: scheme.secondaryContainer,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.info_outline, color: scheme.onSecondaryContainer),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Semantics(
                    container: true,
                    header: true,
                    child: Text(
                      'The device is refusing commands',
                      style: text.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                        color: scheme.onSecondaryContainer,
                      ),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'It answered discovery and lets this app read from it, so '
                    'the connection is fine — it just will not take commands '
                    'over the network yet. On a Roku that is Settings > '
                    'System > Advanced system settings > "Control by mobile '
                    'apps"; other devices word it as network or external '
                    'control. Enable it there, then try again.',
                    style: text.bodySmall?.copyWith(
                      color: scheme.onSecondaryContainer,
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

  Widget _entityCard(NetworkEntityDto entity) {
    switch (entity.platform) {
      case 'switch':
        return _switchCard(entity);
      case 'select':
        return _selectCard(entity);
      case 'number':
      case 'climate':
        return _numberCard(entity);
      case 'text':
        return _textCard(entity);
      case 'cover':
        return _coverCard(entity);
      case 'fan':
        return _fanCard(entity);
      case 'light':
        // A LIFX light drives itself over UDP — it owns its own sends and
        // live reads. Any other light rides the screen's ordinary send
        // pipeline, routed by each action's declared transport; the card
        // itself only presents.
        // Its state is its roles; the single reading stays the fallback for
        // a light whose spec maps a `value` instead.
        final reading = _readings[entity.name];
        final roles = _roleReadings[entity.name] ?? const {};
        return NetworkLightCard(
          // Keyed because a send changes what is drawn above this card, and an
          // unkeyed one is rebuilt from nothing when it moves: on a write-only
          // light there is no poll to restore what its switch last sent.
          key: ValueKey('network-light:${entity.name}'),
          entity: entity,
          specYaml: widget.controls.specYaml,
          host: widget.device.host,
          targetMac: widget.device.advertisedMac ?? '',
          sendAction: (action, values) => _send(entity, action, values: values),
          initialOn: roles['is_on']?.isOn ?? reading?.isOn,
          initialBrightness: roles['brightness']?.number ?? reading?.number,
          // Both spellings the catalogue writes: Elgato's
          // `color_temperature`, Yeelight's `color_temp`.
          initialColorTemperature:
              (roles['color_temperature'] ?? roles['color_temp'])?.number,
          effects: _effects,
          initialEffect: roles['effect']?.number,
          supportsSegments:
              widget.device.txt['support']?.contains('set_segment_rgb') ??
              false,
        );
      // A platform this switch has no branch for still shows its reading —
      // and, since the resolver may well have found it controls, its actions.
      // Without the second half this default is the same defect the unclaimed
      // rows above exist to close, one level up: a spec declaring a platform
      // the catalogue has not needed yet would draw a value and no way to
      // change it, with nothing saying so. Nothing in the catalogue reaches
      // here today; that is precisely when the branch is cheap to get right.
      default:
        return _sensorCard(entity, tail: _unclaimedActions(entity, const {}));
    }
  }

  /// Text entry into whatever field the device has focused — the on-screen
  /// keyboard's peer. The wire carries one character per send (Roku's Lit_
  /// key form), so typing is relayed a keystroke at a time: each change is
  /// diffed against what the device last saw, and removals send the press
  /// action (backspace) once per removed character. Serialized through a
  /// per-entity chain because two Lit_ POSTs in flight can land reversed.
  Widget _textCard(NetworkEntityDto entity) {
    final submit = _actionFor(entity, 'submit');
    final backspace = _actionFor(entity, 'press');
    final enter = _actionFor(entity, 'enter');
    final controller = _textControllers.putIfAbsent(
      entity.name,
      TextEditingController.new,
    );
    // A TV that takes the whole text at once gets it at once: relayed letter
    // by letter it would have nothing to undo a slip with.
    final whole = submit?.transport == NetworkCommandSender.websocketTransport;
    final busy = _sending.contains(entity.name);
    Future<void> sendWhole() async {
      final typed = controller.text;
      if (submit == null || typed.isEmpty || busy) return;
      final sent = await _send(entity, submit, value: typed);
      if (sent && mounted && controller.text == typed) controller.clear();
    }

    final icon = entityIconFor(icon: entity.icon);
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;

    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (icon != null) ...[
                Icon(icon, size: 20, color: scheme.onSurfaceVariant),
                const SizedBox(width: 8),
              ],
              Flexible(child: _cardTitle(entity.name)),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: controller,
                  enabled: submit != null,
                  decoration: const InputDecoration(
                    isDense: true,
                    border: OutlineInputBorder(),
                    hintText: 'Type to the focused field on the device',
                  ),
                  textInputAction: whole ? TextInputAction.send : null,
                  onSubmitted: whole ? (_) => unawaited(sendWhole()) : null,
                  onChanged: submit == null || whole
                      ? null
                      : (value) => _onTyped(entity, submit, backspace, value),
                ),
              ),
              if (whole)
                IconButton(
                  tooltip: 'Send',
                  icon: busy ? const SmallSpinner() : const Icon(Icons.send),
                  onPressed: busy ? null : () => unawaited(sendWhole()),
                ),
              if (enter != null)
                IconButton(
                  tooltip: 'Enter',
                  icon: const Icon(Icons.keyboard_return),
                  onPressed: busy
                      ? null
                      : () => unawaited(_send(entity, enter)),
                ),
              if (backspace != null)
                IconButton(
                  tooltip: 'Backspace',
                  icon: const Icon(Icons.backspace_outlined),
                  onPressed: submit == null
                      ? null
                      : () => _typeBackspace(entity, controller, backspace),
                ),
            ],
          ),
          // `press` is the deletion key drawn above, claimed whether or not
          // the spec bound one — the field and its backspace are this card's.
          _unclaimedActions(entity, const {'submit', 'press', 'enter'}),
          const SizedBox(height: 4),
          Text(
            whole
                ? 'Select a text field on the TV first.'
                : 'Types into whatever field is focused on the device.',
            style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }

  /// Relay one edit as keystrokes: delete what was removed, type what was
  /// added, leaving a common prefix alone.
  void _onTyped(
    NetworkEntityDto entity,
    NetworkActionDto submit,
    NetworkActionDto? backspace,
    String value,
  ) {
    final last = (_typedText[entity.name] ?? '').characters.toList();
    final next = value.characters.toList();
    var common = 0;
    while (common < last.length &&
        common < next.length &&
        last[common] == next[common]) {
      common++;
    }
    _typedText[entity.name] = value;
    for (var i = common; i < last.length; i++) {
      if (backspace != null) _enqueueKeystroke(entity, backspace);
    }
    for (var i = common; i < next.length; i++) {
      _enqueueKeystroke(entity, submit, value: next[i]);
    }
  }

  /// The card's backspace button: delete on the device, and keep the local
  /// picture of its field in step so the next diff starts from the truth.
  void _typeBackspace(
    NetworkEntityDto entity,
    TextEditingController controller,
    NetworkActionDto backspace,
  ) {
    final current = _typedText[entity.name] ?? '';
    if (current.isNotEmpty) {
      final shortened = current.characters.skipLast(1).toString();
      _typedText[entity.name] = shortened;
      controller.value = TextEditingValue(
        text: shortened,
        selection: TextSelection.collapsed(offset: shortened.length),
      );
    }
    _enqueueKeystroke(entity, backspace);
  }

  void _enqueueKeystroke(
    NetworkEntityDto entity,
    NetworkActionDto action, {
    String? value,
  }) {
    final previous = _keystrokeChains[entity.name] ?? Future<void>.value();
    _keystrokeChains[entity.name] = previous.then(
      (_) => _sendKeystroke(entity, action, value: value),
    );
  }

  /// One keystroke. A refusal is the same device-side gate a button press
  /// hits, so it raises the standing note; anything else just costs the one
  /// character — logged, not surfaced, or every stray packet would steal the
  /// screen mid-word.
  Future<void> _sendKeystroke(
    NetworkEntityDto entity,
    NetworkActionDto action, {
    String? value,
  }) async {
    final values = <String, String>{};
    if (value != null && action.userParams.isNotEmpty) {
      values[action.userParams.first] = value;
    }
    try {
      if (action.transport == 'http') {
        await _sender.sendAction(action, values);
      } else {
        await _sender.sendAction(action, values, description: _description);
      }
    } on ControlRefusedException {
      if (mounted) setState(() => _controlRefused = true);
    } catch (e) {
      Log.net.debug('keystroke failed for ${entity.name}: $e');
    }
  }

  /// The remote's buttons as one remote-shaped card: power up top, a D-pad
  /// with OK in the middle, transport keys beneath it, then volume and
  /// channel rockers — the arrangement a hand expects from the physical
  /// remote, rather than one long wrap. Buttons are placed by the entity
  /// names the spec declares (it names them after the keys they send);
  /// anything this layout does not know by name lands in a wrap at the
  /// bottom, so a spec addition never renders an unreachable control.
  Widget _remoteCard(List<NetworkEntityDto> buttons) {
    // Slots resolve by the spec's semantic `key` first, the historical
    // display-name table second (see EntityKeyIndex) — so a keyed spec lays
    // out correctly whatever it names its buttons, an un-keyed one keeps
    // today's behavior, and either way an unplaced control still renders in
    // the wrap at the foot.
    final index = EntityKeyIndex<NetworkEntityDto>(
      buttons,
      keyOf: (entity) => entity.key,
      nameOf: (entity) => entity.name,
    );
    final power = index.takeAll(EntityKeyIndex.powerSlots);
    final nav = index.takeAll(EntityKeyIndex.navSlots);
    final up = index.take(EntityKeyIndex.upSlot);
    final left = index.take(EntityKeyIndex.leftSlot);
    final ok = index.take(EntityKeyIndex.okSlot);
    final right = index.take(EntityKeyIndex.rightSlot);
    final down = index.take(EntityKeyIndex.downSlot);
    final underPad = index.takeAll(EntityKeyIndex.underPadSlots);
    final transport = index.takeAll(EntityKeyIndex.transportSlots);
    final volume = index.takeAll(EntityKeyIndex.volumeSlots);
    final channel = index.takeAll(EntityKeyIndex.channelSlots);
    final misc = index.takeAll(EntityKeyIndex.miscSlots);
    final inputs = index.takeAll(EntityKeyIndex.inputSlots);
    // The pad is taken slot by slot, not with takeAll: a gap has to stay a
    // gap, or a set without a "0" key would shift every digit one cell.
    final digits = [
      for (final key in EntityKeyIndex.digitSlots) index.take(key),
    ];
    final colors = index.takeAll(EntityKeyIndex.colorSlots);
    final leftover = index.leftovers;

    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;

    // A Wrap, not a Row. These rows hold whatever the spec keyed, and a keyed
    // button is a `FilledButton.tonalIcon` — icon, label and padding — so the
    // width is the spec's to decide, not this layout's. Three of them
    // (back/home/exit, which six TV specs bind) overflow a 360dp phone by
    // 131px inside the Card's padding chain and clip the last key into
    // something untappable; widget tests run at 800x600 and never see it. The
    // input row and the leftover pile already wrap for exactly this reason.
    Widget labeledRow(
      List<NetworkEntityDto> entities, {
      WrapAlignment alignment = WrapAlignment.center,
    }) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Wrap(
        alignment: alignment,
        spacing: 8,
        runSpacing: 8,
        children: [for (final entity in entities) _remoteButton(entity)],
      ),
    );

    Widget keyCell(NetworkEntityDto? entity) => SizedBox(
      width: 72,
      height: 52,
      child: entity == null ? null : Center(child: _remoteKey(entity)),
    );

    // "Remote" is what a TV's or a speaker's buttons are. A 3D printer's
    // Pause/Resume/Stop and a robot's Clean/Dock land in this same card, and
    // calling those a remote describes the layout, not the device. A caller
    // that knows no category keeps the card's historical title.
    final title = switch (DeviceCategory.parse(widget.category)) {
      null || DeviceCategory.tv || DeviceCategory.speaker => 'Remote',
      _ => 'Controls',
    };

    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: text.titleMedium?.copyWith(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 8),
          if (_wakeKeyInRemote)
            Align(
              alignment: Alignment.centerRight,
              child: Padding(
                padding: const EdgeInsets.only(top: 4),
                child: _wakeButton(),
              ),
            ),
          if (power.isNotEmpty) labeledRow(power, alignment: WrapAlignment.end),
          if (nav.isNotEmpty) labeledRow(nav),
          if (up != null ||
              left != null ||
              ok != null ||
              right != null ||
              down != null)
            Center(
              child: Column(
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [keyCell(null), keyCell(up), keyCell(null)],
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [keyCell(left), keyCell(ok), keyCell(right)],
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [keyCell(null), keyCell(down), keyCell(null)],
                  ),
                ],
              ),
            ),
          if (underPad.isNotEmpty) labeledRow(underPad),
          // Transport keys are icons on every physical remote; labels here
          // are what overflowed the old wrap on narrow screens. A Wrap rather
          // than a Row, because a set with discrete Previous/Play/Pause/Stop/
          // Next/Record keys fills nine cells — wider than a phone — and a
          // key without a drawable icon renders as a labelled button.
          if (transport.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Wrap(
                alignment: WrapAlignment.center,
                spacing: 12,
                runSpacing: 8,
                children: [for (final entity in transport) _remoteKey(entity)],
              ),
            ),
          if (volume.isNotEmpty || channel.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  if (volume.isNotEmpty)
                    Column(
                      children: [
                        for (final entity in volume)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: _remoteKey(entity),
                          ),
                      ],
                    ),
                  if (channel.isNotEmpty)
                    Column(
                      children: [
                        for (final entity in channel)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: _remoteKey(entity),
                          ),
                      ],
                    ),
                ],
              ),
            ),
          // The number pad: 1-9 in three rows, 0 centred beneath, the way
          // every remote and phone prints it — not ten full-width buttons in
          // the leftover wrap.
          if (digits.any((entity) => entity != null))
            Center(
              child: Column(
                children: [
                  for (var row = 0; row < 3; row++)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (var col = 0; col < 3; col++)
                          keyCell(digits[row * 3 + col]),
                      ],
                    ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      keyCell(null),
                      keyCell(digits[9]),
                      keyCell(null),
                    ],
                  ),
                ],
              ),
            ),
          if (colors.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Wrap(
                alignment: WrapAlignment.center,
                spacing: 8,
                runSpacing: 8,
                children: [for (final entity in colors) _colorKey(entity)],
              ),
            ),
          if (misc.isNotEmpty) labeledRow(misc),
          if (inputs.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              'Inputs',
              style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 4),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [for (final entity in inputs) _remoteButton(entity)],
            ),
          ],
          if (leftover.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [for (final entity in leftover) _remoteButton(entity)],
            ),
          ],
        ],
      ),
    );
  }

  /// An icon-only remote key for the D-pad and rockers, where a fixed shape
  /// reads as the pad it is. Falls back to the labeled button when the spec
  /// names no drawable icon — for a key like OK the name IS the picture.
  Widget _remoteKey(NetworkEntityDto entity) {
    final action = _actionFor(entity, 'press');
    final busy = _sending.contains(entity.name);
    final icon = entityIconFor(icon: entity.icon);
    if (icon == null && !busy) return _remoteButton(entity);
    return IconButton.filledTonal(
      tooltip: entity.name,
      onPressed: (busy || action == null)
          ? null
          : () => unawaited(_send(entity, action)),
      icon: busy ? const SmallSpinner(size: 16) : Icon(icon),
    );
  }

  /// A colour key, drawn in its own colour so "the red button" the TV's menu
  /// asks for is findable at a glance. The name stays on it: colour alone is
  /// not an accessible label.
  Widget _colorKey(NetworkEntityDto entity) {
    final action = _actionFor(entity, 'press');
    final busy = _sending.contains(entity.name);
    final color = switch (entity.key ?? entity.name.toLowerCase()) {
      'red' => Colors.red.shade600,
      'green' => Colors.green.shade600,
      'yellow' => Colors.amber.shade600,
      'blue' => Colors.blue.shade600,
      _ => null,
    };
    if (color == null) return _remoteButton(entity);
    return FilledButton(
      style: FilledButton.styleFrom(
        backgroundColor: color,
        foregroundColor:
            ThemeData.estimateBrightnessForColor(color) == Brightness.dark
            ? Colors.white
            : Colors.black,
      ),
      onPressed: (busy || action == null)
          ? null
          : () => unawaited(_send(entity, action)),
      child: Text(entity.name),
    );
  }

  late final bool _wakes = wakesOverLan(
    category: widget.category,
    specYaml: widget.controls.specYaml,
  );

  /// Beside the off key, for a TV with no key of its own that only turns on.
  bool get _wakeKeyInRemote =>
      _wakes &&
      _buttons.isNotEmpty &&
      !_entities.any(
        (entity) =>
            entity.key == 'power_on' ||
            // The Power switch's, not a Mute switch's.
            (entity.key ?? 'power') == 'power' &&
                entity.actions.any((action) => action.role == 'turn_on'),
      );

  Widget _wakeButton() => FilledButton.tonalIcon(
    onPressed: _waking ? null : () => unawaited(_wake()),
    icon: _waking
        ? const SmallSpinner(size: 16)
        : const Icon(Icons.power_settings_new),
    label: const Text('Turn on'),
  );

  /// Ask the TV to turn on, by the MAC address saved for it or one typed now.
  /// [ask] to type one whether or not there is one already.
  Future<void> _wake({bool ask = false}) async {
    final messenger = ScaffoldMessenger.of(context);
    final saved = ref.read(savedNetworkDevicesProvider.notifier);
    final device = widget.device;
    var mac =
        _typedMac ??
        saved.savedRecordOf(device)?.macToWake ??
        device.advertisedMac;
    if (ask || mac == null) {
      mac = await askWakeMac(context, current: mac);
      if (mac == null || !mounted) return;
      _typedMac = mac;
      await saved.recordWakeMac(saved.savedIdOf(device), mac);
      if (!mounted) return;
    }
    setState(() => _waking = true);
    try {
      await ref.read(wakeOnLanClientProvider).wake(mac, lastHost: device.host);
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(
          content: const Text('Wake signal sent. $wakeHint'),
          duration: const Duration(seconds: 10),
          persist: false,
          action: SnackBarAction(
            label: 'Change address',
            onPressed: () {
              if (mounted) unawaited(_wake(ask: true));
            },
          ),
        ),
      );
    } catch (e) {
      messenger.sayError(
        e,
        fallback: 'Could not send the wake signal. Check the Wi-Fi.',
        context: 'wake on LAN',
        log: Log.net,
      );
    } finally {
      if (mounted) setState(() => _waking = false);
    }
  }

  Widget _remoteButton(NetworkEntityDto entity) {
    final action = _actionFor(entity, 'press');
    final busy = _sending.contains(entity.name);
    final icon = entityIconFor(icon: entity.icon);
    final label = Text(entity.name);
    final onPressed = (busy || action == null)
        ? null
        : () => unawaited(_send(entity, action));
    // The spec's icon when it names one this app can draw; a plain label
    // otherwise — for a remote key like OK the name IS the picture.
    if (icon == null && !busy) {
      return FilledButton.tonal(onPressed: onPressed, child: label);
    }
    return FilledButton.tonalIcon(
      onPressed: onPressed,
      icon: busy ? const SmallSpinner(size: 16) : Icon(icon),
      label: label,
    );
  }

  Widget _card({required Widget child}) => Card(
    margin: EdgeInsets.zero,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: child,
    ),
  );

  /// A card's title, marked as a heading so a screen reader's headings
  /// rotor can jump from one control to the next on a long device screen.
  Widget _cardTitle(String title) => Semantics(
    container: true,
    header: true,
    child: Text(
      title,
      style: Theme.of(
        context,
      ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
    ),
  );

  /// A Switch that says whose it is. Beside a title it is a separate stop
  /// for a screen reader, which read it as "switch, on" — of what, on a
  /// strip of six outlets, was anybody's guess.
  Widget _namedSwitch(
    String name, {
    required bool value,
    required ValueChanged<bool>? onChanged,
  }) => Semantics(
    container: true,
    label: name,
    child: Switch(value: value, onChanged: onChanged),
  );

  /// On and Off as two buttons, for a switch whose position is not known.
  /// They say what they send and claim nothing about where the device
  /// stands. On first, as everywhere else in the app.
  List<Widget> _onOffButtons(
    String name, {
    required VoidCallback? onOn,
    required VoidCallback? onOff,
  }) => [
    FilledButton.tonal(
      onPressed: onOn,
      child: Text('On', semanticsLabel: 'Turn on $name'),
    ),
    const SizedBox(width: 8),
    OutlinedButton(
      onPressed: onOff,
      child: Text('Off', semanticsLabel: 'Turn off $name'),
    ),
  ];

  /// The tail every curated card below ends with: the actions this entity
  /// resolved that the card itself did not draw.
  ///
  /// A card asks for the handful of roles it knows by name and never learns
  /// what else the resolver produced, so a role can be bound by a spec,
  /// resolved by Rust and still reach nobody — the Hisense set, whose only
  /// power channel is `toggle`, drew a title, a state line and no control at
  /// all. [claimed] is what the card is responsible for, whether or not it is
  /// on screen this build; everything else lands here.
  ///
  /// Nothing renders — the gap included — when the card claimed every
  /// resolved role: a Padding around an empty row still takes its height, and
  /// a card that already draws everything must look exactly as it did before.
  Widget _unclaimedActions(NetworkEntityDto entity, Set<String> claimed) {
    final unclaimed = entity.actions
        .where((action) => !claimed.contains(action.role))
        .toList(growable: false);
    if (unclaimed.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: UnclaimedActions(
        actions: [
          for (final action in entity.actions)
            UnclaimedAction.network(action, options: entity.options),
        ],
        claimed: claimed,
        // This screen's own send path, so an unclaimed action gets the same
        // read-back, the same refusal note and the same busy flag as the
        // control drawn beside it — one sender, not two.
        onSend: (role) async {
          final action = _actionFor(entity, role);
          if (action != null) await _send(entity, action);
        },
        onSendValue: (role, value) async {
          final action = _actionFor(entity, role);
          if (action == null) return false;
          return _send(
            entity,
            action,
            values: {action.userParams.single: '${value.round()}'},
          );
        },
        // `_sending` keys on the entity rather than the role, so there is no
        // per-role wait to show: the row goes inert while this entity is
        // mid-send instead of putting a spinner on the wrong button.
        enabled: !_sending.contains(entity.name) && !unclaimed.any(_lockedFor),
        alwaysEnabled: _asksBeforeSending ? const {'turn_off'} : const {},
      ),
    );
  }

  Widget _switchCard(NetworkEntityDto entity) {
    // A switch that maps its power as the `is_on` role and no `value` — a
    // Denon receiver's Power and Mute, ratgdo's remote lock-out — reads it
    // there; the single reading answers for one that maps a `value`.
    final isOn =
        _roleReadings[entity.name]?['is_on']?.isOn ??
        _readings[entity.name]?.isOn;
    final turnOn = _actionFor(entity, 'turn_on');
    final turnOff = _actionFor(entity, 'turn_off');
    final busy = _sending.contains(entity.name);
    // A single Kasa outlet/switch names itself in get_sysinfo (alias) — a wall
    // switch called "Kitchen Lights", a plug called "Desk Lamp". Prefer that
    // over the generic "Outlet", the same way a strip's per-outlet cards show
    // each child's alias.
    final kasaState = _isKasa ? _stateByCommand[entity.stateCommand] : null;
    final alias = kasaState?['alias'];
    final title = (alias != null && alias.isNotEmpty) ? alias : entity.name;
    // A Switch needs both directions to be honest: one that can only turn off
    // is a control whose on side is broken, which is worse than no Switch.
    final drawsSwitch = turnOn != null && turnOff != null;
    final togglesOverMqtt =
        turnOn == null &&
        turnOff == null &&
        _actionFor(entity, 'toggle')?.transport ==
            NetworkCommandSender.mqttTransport;
    // A switch the spec binds no state to will never learn where it stands
    // (a Roku reports no power state). A Switch there is always drawn Off, so
    // a set that is on shows a toggle saying otherwise, and flipping it
    // "on" is a guess about which way it will go. Two plain buttons say what
    // they send and claim nothing.
    final assumedState = entity.stateCommand.isEmpty;
    // What was last sent, once something has been and no reading says
    // otherwise. It earns the Switch back: the position is this app's own
    // last command, and the line under the title says exactly that.
    final lastSent = isOn == null ? _lastSentOn[entity.name] : null;

    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _cardTitle(title),
                    if (lastSent != null)
                      Text(
                        lastSent ? 'On (sent)' : 'Off (sent)',
                        style: Theme.of(context).textTheme.bodySmall,
                      )
                    else if (assumedState)
                      Text(
                        "Doesn't report its state",
                        style: Theme.of(context).textTheme.bodySmall,
                      )
                    else if (isOn == null)
                      Text(
                        'State unknown',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                  ],
                ),
              ),
              if (busy)
                const SmallSpinner(size: 24)
              // No reading — never bound, or bound and not answered yet —
              // gets the pair of buttons either way: a Switch has to show a
              // position, and the only one it could show is Off, which a
              // plug that is on would then be claiming.
              else if (drawsSwitch &&
                  lastSent == null &&
                  (assumedState || isOn == null))
                ..._onOffButtons(
                  title,
                  onOn: _lockedFor(turnOn)
                      ? null
                      : () => unawaited(_send(entity, turnOn)),
                  onOff: _lockedFor(turnOff)
                      ? null
                      : () => unawaited(_send(entity, turnOff)),
                )
              else if (drawsSwitch)
                _namedSwitch(
                  title,
                  value: lastSent ?? isOn ?? false,
                  onChanged: (_lockedFor(turnOn) || _lockedFor(turnOff))
                      ? null
                      : (wantOn) =>
                            unawaited(_send(entity, wantOn ? turnOn : turnOff)),
                ),
            ],
          ),
          // Claimed = what this build actually DREW, not what the card knows
          // how to draw. A one-way power entity — LG and Samsung both declare
          // `commands: {turn_off: ...}` with a note saying to render it as a
          // one-way off — resolves only `turn_off`, so the Switch above cannot
          // be honest and is not drawn at all. Listing `turn_off` as claimed
          // anyway filtered the entity's ONLY sendable action out of the row
          // below, leaving a title, a state line and a dead toggle: the exact
          // shape UnclaimedActions exists to end.
          //
          // A broker on the device itself is down while the device is off, so
          // a toggle over it can only mean off, and goes out only once the
          // device has said it is on. Unknown is not on.
          if (togglesOverMqtt && isOn != true)
            Text(
              isOn == null
                  ? 'Available once the device says it is on.'
                  : 'On standby. Turn it on with its own remote.',
              style: Theme.of(context).textTheme.bodySmall,
            )
          else
            _unclaimedActions(
              entity,
              drawsSwitch ? const {'turn_on', 'turn_off'} : const {},
            ),
        ],
      ),
    );
  }

  /// One outlet of a power strip, named by its alias — the instanced twin of
  /// [_switchCard]. Its on/off reads from the child's `is_on` role and its
  /// toggle scopes the write to this outlet's id via [_sendKasaChild].
  Widget _instanceSwitchCard(
    NetworkEntityDto entity,
    NetworkInstanceDto child,
  ) {
    final isOn =
        _instanceReadings['${entity.name}/${child.id}']?['is_on']?.isOn;
    final turnOn = _actionFor(entity, 'turn_on');
    final turnOff = _actionFor(entity, 'turn_off');
    final busy = _sending.contains('${entity.name}/${child.id}');
    final locked =
        turnOn == null ||
        turnOff == null ||
        _lockedFor(turnOn) ||
        _lockedFor(turnOff);

    return _card(
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _cardTitle(child.label),
                if (isOn == null)
                  Text(
                    'State unknown',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
              ],
            ),
          ),
          if (busy)
            const SmallSpinner(size: 24)
          else if (isOn == null)
            ..._onOffButtons(
              child.label,
              onOn: locked
                  ? null
                  : () => unawaited(_sendKasaChild(entity, child, true)),
              onOff: locked
                  ? null
                  : () => unawaited(_sendKasaChild(entity, child, false)),
            )
          else
            _namedSwitch(
              child.label,
              value: isOn,
              onChanged: locked
                  ? null
                  : (wantOn) =>
                        unawaited(_sendKasaChild(entity, child, wantOn)),
            ),
        ],
      ),
    );
  }

  Widget _selectCard(NetworkEntityDto entity) {
    final reading = _readings[entity.name];
    final action = _actionFor(entity, 'select_option');
    final busy = _sending.contains(entity.name);
    // Options either come from the spec's own table or from the device, and
    // where they came from decides how "which is current" is answered: a
    // spec-optioned select decodes it from a state reading, a device-optioned
    // one is told directly by the query the options came from.
    final fetched = _fetchedOptions[entity.name];
    final options = fetched != null
        ? [
            for (final entry in fetched)
              if (entry.value != null)
                NetworkOptionDto(
                  raw: entry.value!,
                  label: entry.label.isEmpty ? entry.value! : entry.label,
                ),
          ]
        : entity.options;
    final currentRaw = fetched != null
        ? _currentOption[entity.name]
        : (reading?.kind == NetworkReadingKind.option ? reading?.raw : null);

    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: _cardTitle(entity.name)),
              if (busy) const SmallSpinner(),
            ],
          ),
          if (reading?.kind == NetworkReadingKind.unknownOption)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                // Never renamed to a known option: an unrecognised Crock-Pot
                // mode shown as "off" tells a user their cooker is off while
                // it is heating.
                'Unrecognized state (${reading!.raw})',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          // A device-sourced list that came back empty is worth a word: the
          // chips are simply absent otherwise, which reads as a bug rather
          // than as a device that answered with nothing. A refusal reads
          // differently again — the list exists, the device will not share
          // it until its control setting changes — and a query that never
          // got an answer is different from both.
          if (entity.optionsSource != null && options.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                (_loading || _loadingOptions)
                    ? 'Asking the device...'
                    : _listsWait
                    ? 'The list is on the device, which may ask on its own '
                          'screen whether to allow this app.'
                    : _controlRefused
                    ? 'The device is refusing to share this list. Enable '
                          'control by mobile apps on it, then refresh.'
                    : _optionsUnavailable.contains(entity.name)
                    ? 'The device did not answer. It may be asleep — '
                          'refresh to try again.'
                    : 'The device listed nothing here.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          if (_listsWait && !_loadingOptions && options.isEmpty)
            TextButton(
              onPressed: () => unawaited(_refreshQuerySources(asked: true)),
              child: const Text('Get the list'),
            ),
          if (entity.optionsSource == null && options.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                'This device did not list any choices.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final option in options)
                ChoiceChip(
                  label: Text(option.label),
                  selected: option.raw == currentRaw,
                  onSelected: (busy || action == null || _lockedFor(action))
                      ? null
                      : (_) =>
                            unawaited(_send(entity, action, value: option.raw)),
                ),
            ],
          ),
          _unclaimedActions(entity, const {'select_option'}),
        ],
      ),
    );
  }

  Widget _numberCard(NetworkEntityDto entity) {
    final reading = _readings[entity.name];
    final action = _actionFor(entity, 'set_value');
    final busy = _sending.contains(entity.name);
    final unit = displayUnit(entity.unit);
    final min = entity.setpointMin;
    final max = entity.setpointMax;
    final step = entity.setpointStep;
    // A slider needs a bounded range to be honest, and few enough steps that
    // a thumb can land on one: a channel out of 9999 is typed. Without either
    // the edit dialog (which can validate what it is told after the fact)
    // stays.
    final hasRange =
        action != null &&
        min != null &&
        max != null &&
        max > min &&
        (max - min) / (step == null || step <= 0 ? 1 : step) <= 1000;
    final pending = _pendingSetpoints[entity.name];
    final shown = pending ?? reading?.number;

    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _cardTitle(entity.name),
                    Text(
                      shown == null
                          ? (reading == null
                                ? 'Unknown'
                                // Words, or a number that is not one: no
                                // unit belongs behind either.
                                : reading.raw)
                          : '${_trimNumber(shown)}'
                                '${unit == null ? '' : ' $unit'}'
                                '${_alsoDegrees(entity, shown)}',
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                    if (_climateNow(entity) case final now?)
                      Text(now, style: Theme.of(context).textTheme.bodySmall),
                  ],
                ),
              ),
              if (busy)
                const SmallSpinner(size: 24)
              else if (action != null && !hasRange)
                IconButton(
                  tooltip: 'Set ${entity.name}',
                  icon: const Icon(Icons.edit_outlined),
                  onPressed: _lockedFor(action)
                      ? null
                      : () => unawaited(_editNumber(entity, action)),
                ),
            ],
          ),
          if (hasRange)
            _CoarseSemanticsSlider(
              format: (v) =>
                  '${entity.name} ${_trimNumber(v)}'
                  '${unit == null ? '' : ' $unit'}'
                  '${_alsoDegrees(entity, v)}',
              value: (shown ?? min).clamp(min, max),
              min: min,
              max: max,
              step: step,
              label: shown == null ? null : _trimNumber(shown),
              onChanged: (busy || _lockedFor(action))
                  ? null
                  : (value) => setState(
                      () => _pendingSetpoints[entity.name] = _onStep(
                        value,
                        min,
                        max,
                        step,
                      ),
                    ),
              onChangeEnd: (busy || _lockedFor(action))
                  ? null
                  : (value) => unawaited(
                      _send(
                        entity,
                        action,
                        value: _sliderText(value, min, max, step),
                      ),
                    ),
            ),
          _unclaimedActions(entity, const {'set_value'}),
        ],
      ),
    );
  }

  /// A setpoint in the unit the user reads, to go after the device's own:
  /// ' (135 °F)'. The control stays in the device's, which is what is sent.
  String _alsoDegrees(NetworkEntityDto entity, double value) {
    final converted = convertedTemperature(
      value,
      entity.unit,
      _temperatureUnit,
      decimals: decimalsIn(_trimNumber(value)),
      name: entity.name,
      deviceClass: entity.deviceClass,
    );
    return converted == null ? '' : ' (${converted.text} ${converted.unit})';
  }

  /// What a climate device says it is doing, under the temperature it is set
  /// to: "Now 212 F · Lit". Only what it reports, and null for nothing.
  String? _climateNow(NetworkEntityDto entity) {
    if (entity.platform != 'climate') return null;
    final roles = _roleReadings[entity.name] ?? const {};
    final now = roles['current_temperature']?.number;
    final parts = [
      if (now != null)
        'Now ${temperatureText(_trimNumber(now), entity.unit, _temperatureUnit)}',
      for (final (role, name) in const [
        ('hvac_mode', ''),
        ('fan_mode', 'Fan '),
      ])
        if (roles[role] case final reading?
            when reading.kind == NetworkReadingKind.text)
          '$name${reading.raw}',
    ];
    return parts.isEmpty ? null : parts.join(' · ');
  }

  /// A number for display, and as an unstepped slider sends it: whole when
  /// it is whole, one decimal otherwise (the finest step the specs declare;
  /// a stepped slider sends through [_sliderText] instead). Non-finite
  /// values print as themselves: Rust's f64 parse takes "inf" and "NaN", so
  /// a device can report either, and `round()` threw on Infinity mid-build —
  /// the whole screen became an error page over one odd reading.
  static String _trimNumber(double value) => !value.isFinite
      ? value.toString()
      : _isExactInt(value)
      ? value.round().toString()
      : value.toStringAsFixed(1);

  /// Whether [value] is whole AND inside int64, where `round()` gives it
  /// back exactly. At or past 2^63 the VM's `round()` clamps, so a whole
  /// 1e20 came out as 9223372036854775807 — a different number, sent as if
  /// typed. The bound is 2^63, not 2^53: every whole double below 2^63
  /// rounds exactly, and a tighter cutoff sent a whole 2^60 as decimal text
  /// ('1152921504606847000.0') that an integer parameter may reject.
  static bool _isExactInt(double value) =>
      value == value.roundToDouble() && value.abs() < 9223372036854775808.0;

  /// [value] without loss: whole numbers inside int64 without a ".0",
  /// anything else (a whole number at or past 2^63 included, since
  /// `round()` would clamp it) as Dart's shortest round-trip text. For a
  /// value a person typed or will send unedited — [_trimNumber] is for
  /// slider positions, which are noisy doubles, and pre-filling the entry
  /// dialog with a rounded reading made a no-edit Send move a 21.25
  /// setpoint to 21.3 (or, rounded to whole numbers as it once was, 21.5
  /// to 22).
  ///
  /// Dart's toString is already the SHORTEST text that parses back to the
  /// same double: a reading computed as 0.1 * 213 prints '21.3'. A longer
  /// tail such as '21.299999999999997' means the device's value really is
  /// that double, and anything shorter would send a different number on a
  /// no-edit Send. Non-finite values print as themselves rather than throw
  /// from `round()`; nothing sends one ([_editNumber] refuses them).
  static String _exactNumber(double value) =>
      value.isFinite && _isExactInt(value)
      ? value.round().toString()
      : value.toString();

  /// [value] on the declared [step]'s grid, or as it is when nothing is
  /// declared — where the finger is, as far as the device can follow it.
  static double _onStep(double value, double min, double max, double? step) =>
      step == null ? value : snapToStep(value, min, max, step);

  /// A released slider position as the text that is sent.
  ///
  /// Slider reports stop k of n as `k / n * (max - min) + min`, which binary
  /// floating point does not always land exactly: stop 23 of OpenEVSE's
  /// 6..48 A charge limit is 29.000000000000004, and stop 29 of a
  /// SoundTouch's 0..100 volume 28.999999999999996. [_trimNumber] printed
  /// both as "29.0", and Rust parses an integer parameter as an integer —
  /// "declared integer, and this is not an integer" — so the send failed and
  /// the slider rolled back. Snapped to the declared step and printed to
  /// that step's precision (and the grid's origin's: min 0.5 by whole steps
  /// is 1.5, not "2"), a whole step sends a whole number.
  ///
  /// With no step declared nothing says which grid the device holds, so
  /// [unstepped] stands.
  static String _sliderText(
    double value,
    double min,
    double max,
    double? step, {
    String Function(double) unstepped = _trimNumber,
  }) {
    if (step == null || !step.isFinite || step <= 0) return unstepped(value);
    final snapped = snapToStep(value, min, max, step);
    final stepDecimals = decimalsForStep(step);
    final originDecimals = decimalsForStep(min);
    final decimals = stepDecimals > originDecimals
        ? stepDecimals
        : originDecimals;
    final text = snapped.toStringAsFixed(decimals);
    // A grid point at zero can land a hair below it, and toStringAsFixed
    // keeps the sign: "-0.0" is not what anybody set.
    return double.parse(text) == 0 ? 0.0.toStringAsFixed(decimals) : text;
  }

  /// Slider detents from the declared step, capped so a wide range with a
  /// tiny step does not build thousands of divisions.
  static int? _sliderDivisions(double min, double max, double? step) {
    if (step == null || step <= 0) return null;
    final count = ((max - min) / step).round();
    return (count >= 1 && count <= 400) ? count : null;
  }

  Future<void> _editNumber(
    NetworkEntityDto entity,
    NetworkActionDto action,
  ) async {
    final min = entity.setpointMin;
    final max = entity.setpointMax;
    final entered = await showDialog<String>(
      context: context,
      builder: (context) => _NumberEntryDialog(
        title: 'Set ${entity.name}',
        initial: switch (_readings[entity.name]?.number) {
          // Finite only: an "Infinity" pre-fill is a value the dialog would
          // then refuse, so offer an empty field instead.
          final double n when n.isFinite => _exactNumber(n),
          _ => '',
        },
        unit: displayUnit(entity.unit),
        // Unrounded too: a 0.5-1.5 range read "Between 1 and 2", and the 2
        // it invited was then refused.
        helperText: switch ((min, max)) {
          (final double lo, final double hi) =>
            'Between ${_exactNumber(lo)} and ${_exactNumber(hi)}',
          (final double lo, null) => 'At least ${_exactNumber(lo)}',
          _ => null,
        },
      ),
    );
    if (entered == null || entered.isEmpty || !mounted) return;
    // A decimal comma read as the point: on an iOS decimal pad in many
    // locales it is the only separator there is.
    final value = double.tryParse(normalizeDecimalInput(entered));
    // Not finite is refused too: "Infinity" and "NaN" parse, NaN slips past
    // every bound comparison, and neither is a value any device accepts.
    if (value == null ||
        !value.isFinite ||
        (min != null && value < min) ||
        (max != null && value > max)) {
      final unit = displayUnit(entity.unit);
      final suffix = unit == null ? '' : ' $unit';
      // The range, not just a refusal: the helper text that named it went
      // away with the dialog.
      final allowed = switch ((min, max)) {
        (final double lo, final double hi) =>
          ' Enter a number between ${_exactNumber(lo)} and '
              '${_exactNumber(hi)}$suffix.',
        (final double lo, null) =>
          ' Enter a number of at least ${_exactNumber(lo)}$suffix.',
        (null, final double hi) =>
          ' Enter a number of at most ${_exactNumber(hi)}$suffix.',
        _ => '',
      };
      setState(
        () => _error = 'That is not a value the device accepts.$allowed',
      );
      return;
    }
    // What was typed, unrounded: 21.5 stays 21.5, not '22', and 21.25 stays
    // 21.25 rather than the slider's one-decimal '21.3'.
    await _send(entity, action, value: _exactNumber(value));
  }

  /// A cover — the garage-door shape: three motion buttons that are always
  /// honest (they command travel, not state), a state line when the device
  /// reports one, and a position slider only when there is a live position
  /// to anchor it to.
  Widget _coverCard(NetworkEntityDto entity) {
    // A cover that maps `state` and `position` rather than one `value` — a
    // ratgdo's OPEN/CLOSED and its 0..1 travel — reads them by role; the
    // single reading stays the fallback for one that maps a `value`.
    final roles = _roleReadings[entity.name] ?? const {};
    final status = roles['state'] ?? _readings[entity.name];
    final open = _actionFor(entity, 'open_cover');
    final close = _actionFor(entity, 'close_cover');
    final stop = _actionFor(entity, 'stop_cover');
    final position = _actionFor(entity, 'set_cover_position');
    final busy = _sending.contains(entity.name);
    final icon =
        entityIconFor(icon: entity.icon) ??
        (entity.deviceClass == 'garage'
            ? Icons.garage_outlined
            : Icons.curtains_outlined);
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final positionValue =
        roles['position']?.number ?? _readings[entity.name]?.number;
    // Where the finger is during a drag, as the number and fan sliders keep
    // it. The slider drew only the live reading with a no-op onChanged, so
    // the thumb sat still while dragged and a garage door was sent to a
    // position the user never saw. The next decode clears it.
    final pendingPosition = _pendingSetpoints[entity.name];
    final positionMin = position?.min ?? 0;
    final positionMax = position?.max ?? 1;
    final positionStep = entity.setpointStep;

    // A garage door, gate or door moves something heavy and lets people in:
    // Open and Close ask first, as a lock's Unlock does. Stop never asks —
    // it is the one you need in a hurry.
    final asksFirst = _coverAsksFirst(entity);
    final positionPercent = _percentOf(
      pendingPosition ?? positionValue,
      positionMin,
      positionMax,
    );

    Widget motion(
      NetworkActionDto? action,
      IconData icon,
      String label, {
      String? confirmMessage,
    }) => Expanded(
      child: OutlinedButton.icon(
        onPressed: (action == null || busy || _lockedFor(action))
            ? null
            : () => unawaited(() async {
                if (asksFirst && confirmMessage != null) {
                  final confirmed = await confirmAction(
                    context,
                    title: '$label ${entity.name}?',
                    message: confirmMessage,
                    confirmLabel: label,
                  );
                  if (!confirmed || !mounted) return;
                }
                await _send(entity, action);
              }()),
        icon: Icon(icon, size: 18),
        label: Text(label, semanticsLabel: '$label ${entity.name}'),
      ),
    );

    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 20, color: scheme.onSurfaceVariant),
              const SizedBox(width: 8),
              Expanded(child: _cardTitle(entity.name)),
              if (busy)
                const SmallSpinner()
              else if (status != null)
                Text(status.label ?? status.raw, style: text.bodyMedium),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              motion(
                open,
                Icons.arrow_upward,
                'Open',
                confirmMessage: 'This opens it for anyone outside.',
              ),
              const SizedBox(width: 8),
              motion(stop, Icons.stop, 'Stop'),
              const SizedBox(width: 8),
              motion(
                close,
                Icons.arrow_downward,
                'Close',
                confirmMessage: 'Make sure nothing is in its way.',
              ),
            ],
          ),
          // The slider claims to show where the door is, so it is earned
          // only by a live position reading; the motions above need no such
          // proof.
          if (position != null &&
              positionValue != null &&
              positionMax > positionMin) ...[
            // The number the thumb stands for. A bare track said nothing
            // about where a door was being sent — and ratgdo's runs 0..1.
            if (positionPercent != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  'Position: $positionPercent% open',
                  style: text.bodyMedium,
                ),
              ),
            _CoarseSemanticsSlider(
              // A cover's position slider reads as a bare fraction otherwise,
              // and this one drives a garage door.
              format: (v) =>
                  '${entity.name} position '
                  '${_percentOf(v, positionMin, positionMax)}% open',
              value: (pendingPosition ?? positionValue).clamp(
                positionMin,
                positionMax,
              ),
              min: positionMin,
              max: positionMax,
              step: positionStep,
              label: positionPercent == null ? null : '$positionPercent%',
              onChanged: (busy || _lockedFor(position))
                  ? null
                  : (value) => setState(
                      () => _pendingSetpoints[entity.name] = _onStep(
                        value,
                        positionMin,
                        positionMax,
                        positionStep,
                      ),
                    ),
              // Unstepped, the position goes out exact rather than trimmed:
              // ratgdo's is a 0..1 fraction, where one decimal would be ten
              // stops. Exact still drops a whole number's ".0" — toString()
              // sent a cover at 50 as "50.0", which an integer parameter
              // refuses.
              onChangeEnd: (busy || _lockedFor(position))
                  ? null
                  : (value) => unawaited(() async {
                      if (asksFirst) {
                        final percent = _percentOf(
                          value,
                          positionMin,
                          positionMax,
                        );
                        final confirmed = await confirmAction(
                          context,
                          title: 'Move ${entity.name} to $percent% open?',
                          message:
                              'It starts moving right away. Make sure '
                              'nothing is in its way.',
                          confirmLabel: 'Move',
                        );
                        if (!mounted) return;
                        if (!confirmed) {
                          // Back to where the door is: the thumb must not
                          // keep showing a position nobody sent.
                          setState(() => _pendingSetpoints.remove(entity.name));
                          return;
                        }
                      }
                      await _send(
                        entity,
                        position,
                        value: _sliderText(
                          value,
                          positionMin,
                          positionMax,
                          positionStep,
                          unstepped: _exactNumber,
                        ),
                      );
                    }()),
            ),
          ],
          _unclaimedActions(entity, const {
            'open_cover',
            'close_cover',
            'stop_cover',
            'set_cover_position',
          }),
        ],
      ),
    );
  }

  /// Whether a cover's Open, Close and position ask before they send: the
  /// ones that guard a way in. A blind or an awning moving on a mis-tap is
  /// an annoyance; a garage door is a car, a child or an open house.
  static bool _coverAsksFirst(NetworkEntityDto entity) =>
      const {'garage', 'gate', 'door'}.contains(entity.deviceClass);

  /// [value] as a whole percentage of the way from [min] to [max], or null
  /// when there is nothing to say (no value, no range, not a number).
  static int? _percentOf(double? value, double min, double max) {
    if (value == null || !value.isFinite || !(max > min)) return null;
    return (((value - min) / (max - min)) * 100).round().clamp(0, 100);
  }

  /// A fan: power, a percentage slider, and oscillation — each rendered only
  /// when its role resolved.
  Widget _fanCard(NetworkEntityDto entity) {
    final reading = _readings[entity.name];
    final turnOn = _actionFor(entity, 'turn_on');
    final turnOff = _actionFor(entity, 'turn_off');
    final percentage = _actionFor(entity, 'set_percentage');
    final oscillating = _actionFor(entity, 'set_oscillating');
    final busy = _sending.contains(entity.name);
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final isOn = reading?.isOn;
    // As [_switchCard]: the position last sent, where nothing reports one.
    final lastSent = isOn == null ? _lastSentOn[entity.name] : null;
    final min = percentage?.min ?? 0;
    final max = percentage?.max ?? 100;
    final step = entity.setpointStep;
    final pending = _pendingSetpoints[entity.name];
    final speed =
        pending ??
        _roleReadings[entity.name]?['speed']?.number ??
        reading?.number;
    final hasPower = turnOn != null && turnOff != null;
    // A percentage only where the range is one; a three-speed fan's "2" is
    // not 2%.
    final speedUnit = (min == 0 && max == 100) ? '%' : '';

    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.mode_fan_off_outlined,
                size: 20,
                color: scheme.onSurfaceVariant,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _cardTitle(entity.name),
                    if (hasPower && lastSent != null)
                      Text(
                        lastSent ? 'On (sent)' : 'Off (sent)',
                        style: text.bodySmall,
                      )
                    else if (hasPower && isOn == null)
                      Text('State unknown', style: text.bodySmall),
                  ],
                ),
              ),
              if (busy)
                const SmallSpinner()
              // As [_switchCard]: no reading, no Switch to misreport it.
              else if (turnOn != null &&
                  turnOff != null &&
                  isOn == null &&
                  lastSent == null)
                ..._onOffButtons(
                  entity.name,
                  onOn: _lockedFor(turnOn)
                      ? null
                      : () => unawaited(_send(entity, turnOn)),
                  onOff: _lockedFor(turnOff)
                      ? null
                      : () => unawaited(_send(entity, turnOff)),
                )
              else if (turnOn != null && turnOff != null)
                _namedSwitch(
                  entity.name,
                  value: lastSent ?? isOn ?? false,
                  onChanged: (_lockedFor(turnOn) || _lockedFor(turnOff))
                      ? null
                      : (wantOn) =>
                            unawaited(_send(entity, wantOn ? turnOn : turnOff)),
                ),
            ],
          ),
          if (percentage != null && max > min)
            _CoarseSemanticsSlider(
              format: (v) => '${entity.name} speed ${_trimNumber(v)}$speedUnit',
              value: (speed ?? min).clamp(min, max),
              min: min,
              max: max,
              step: step,
              label: speed == null ? null : '${_trimNumber(speed)}$speedUnit',
              onChanged: (busy || _lockedFor(percentage))
                  ? null
                  : (value) => setState(
                      () => _pendingSetpoints[entity.name] = _onStep(
                        value,
                        min,
                        max,
                        step,
                      ),
                    ),
              onChangeEnd: (busy || _lockedFor(percentage))
                  ? null
                  : (value) => unawaited(
                      _send(
                        entity,
                        percentage,
                        value: _sliderText(value, min, max, step),
                      ),
                    ),
            ),
          if (oscillating != null)
            Row(
              children: [
                Text('Oscillate', style: text.bodyMedium),
                const Spacer(),
                OutlinedButton(
                  onPressed: (busy || _lockedFor(oscillating))
                      ? null
                      : () => unawaited(_send(entity, oscillating, value: '1')),
                  child: const Text('On', semanticsLabel: 'Oscillate on'),
                ),
                const SizedBox(width: 8),
                OutlinedButton(
                  onPressed: (busy || _lockedFor(oscillating))
                      ? null
                      : () => unawaited(_send(entity, oscillating, value: '0')),
                  child: const Text('Off', semanticsLabel: 'Oscillate off'),
                ),
              ],
            ),
          _unclaimedActions(entity, const {
            'turn_on',
            'turn_off',
            'set_percentage',
            'set_oscillating',
          }),
        ],
      ),
    );
  }

  /// A reading, with an optional [tail] beneath it — the unclaimed-actions row
  /// for the `default:` arm of [_entityCard], whose entity may have resolved
  /// controls this screen has no card for. Every named platform passes none.
  Widget _sensorCard(NetworkEntityDto entity, {Widget? tail}) {
    final reading = _readings[entity.name];
    final unit = displayUnit(entity.unit);
    // An on/off sensor is worded by what it senses: a gas sensor's "on" is
    // gas DETECTED and a battery sensor's is LOW, and both read a calm 'On'.
    // The same table the BLE card uses, so one sensor class is not worded
    // two ways. Only a `binary_sensor` — nothing else's on/off is one of
    // these.
    final wording = binarySensorWording(
      entity.platform == 'binary_sensor' ? entity.deviceClass : null,
    );
    final sensedOn = reading?.kind == NetworkReadingKind.onOff
        ? reading?.isOn
        : null;
    final alarm = sensedOn == true && wording.onIsAlarm;
    final value = switch (reading?.kind) {
      null => 'Unknown',
      NetworkReadingKind.option => reading!.label ?? reading.raw,
      // No verdict is not "off": an all-clear nobody gave.
      NetworkReadingKind.onOff =>
        sensedOn == null ? 'Unknown' : wording.label(isOn: sensedOn),
      // "Not plugged in" is not a number of degrees.
      NetworkReadingKind.text => reading!.raw,
      _ => temperatureText(
        reading!.raw,
        entity.unit,
        _temperatureUnit,
        name: entity.name,
        deviceClass: entity.deviceClass,
      ),
    };
    // The BLE readings' presentation, ported: the spec's icon (or what the
    // device_class implies) and — where a healthy band is established
    // (CO₂, radon, humidity, battery…) — a one-word verdict chip, because
    // "934 ppm" answers a question nobody asked.
    final icon = alarm
        ? Icons.warning_amber_rounded
        : entityIconFor(icon: entity.icon, deviceClass: entity.deviceClass);
    final errorColor = Theme.of(context).colorScheme.error;
    final level = sensorReadingLevel(
      deviceClass: entity.deviceClass,
      unit: unit,
      value: reading?.number,
    );
    final showLevel =
        level != null &&
        sensorLevelVisible(deviceClass: entity.deviceClass, level: level);
    final row = Row(
      children: [
        if (icon != null) ...[
          Icon(
            icon,
            size: 20,
            color: alarm
                ? errorColor
                : Theme.of(context).colorScheme.onSurfaceVariant,
            semanticLabel: alarm ? 'Warning' : null,
          ),
          const SizedBox(width: 8),
        ],
        Expanded(
          child: Text(
            entity.name,
            style: Theme.of(
              context,
            ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
          ),
        ),
        if (showLevel) ...[
          SensorLevelChip(level: level),
          const SizedBox(width: 8),
        ],
        Text(
          value,
          style: alarm
              ? Theme.of(context).textTheme.bodyLarge?.copyWith(
                  color: errorColor,
                  fontWeight: FontWeight.w700,
                )
              : Theme.of(context).textTheme.bodyLarge,
        ),
      ],
    );
    return _card(
      child: tail == null
          ? row
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [row, tail],
            ),
    );
  }

  Widget _deviceInfo(SoapDeviceDescription? description) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final rows = <(String, String)>[
      // The control address, not the advertised one: this screen's whole
      // subject is what it sends and where, and a row naming a port nothing
      // here talks to is what makes a wrong-port bug invisible.
      // `_sender.controlPort`, not `widget.device.controlPort`: the sender
      // owns the rule (a spec's port wins on a device whose announcement is
      // unreliable — a Roku advertises 7250 and serves 8060, an Envoy
      // advertises 80 and serves 443 — and it is also the fallback when
      // discovery captured no port at all). Reading the discovered field here
      // printed a port nothing on this screen talks to, on exactly the
      // devices where knowing the difference matters.
      ('Address', '${widget.device.host}:${_sender.controlPort ?? '?'}'),
      if (description?.serialNumber != null)
        ('Serial', description!.serialNumber!),
      if (description?.firmwareVersion != null)
        ('Firmware', description!.firmwareVersion!),
      if (description?.udn != null) ('UDN', description!.udn!),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (label, value) in rows)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 90,
                  child: Text(
                    label,
                    style: text.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                Expanded(child: SelectableText(value, style: text.bodySmall)),
              ],
            ),
          ),
      ],
    );
  }
}

/// The free-text entry for a number entity without a range.
///
/// Owns its [TextEditingController]. It used to be created by the caller
/// and disposed the moment `showDialog` returned — while the dialog's exit
/// animation was still running, so the TextField still in the tree rebuilt
/// against a disposed controller ("A TextEditingController was used after
/// being disposed"). Tying the controller to this State means it outlives
/// the route's teardown, which is the one lifetime that is always right.
class _NumberEntryDialog extends StatefulWidget {
  final String title;
  final String initial;
  final String? unit;
  final String? helperText;

  const _NumberEntryDialog({
    required this.title,
    required this.initial,
    required this.unit,
    required this.helperText,
  });

  @override
  State<_NumberEntryDialog> createState() => _NumberEntryDialogState();
}

class _NumberEntryDialogState extends State<_NumberEntryDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initial,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        controller: _controller,
        // Signed and decimal: this dialog is the only path for a number
        // entity without a range, and its own helper text promises "at
        // least -5". iOS maps a plain TextInputType.number to the digits-
        // only number pad, which has neither a minus nor a decimal key.
        keyboardType: const TextInputType.numberWithOptions(
          signed: true,
          decimal: true,
        ),
        textInputAction: TextInputAction.done,
        autofocus: true,
        decoration: InputDecoration(
          suffixText: widget.unit,
          helperText: widget.helperText,
        ),
        onSubmitted: (value) => Navigator.of(context).pop(value.trim()),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_controller.text.trim()),
          child: const Text('Send'),
        ),
      ],
    );
  }
}

/// A slider that a screen reader moves a tenth of the range per swipe.
///
/// Flutter's own slider semantics step one division at a time, and these
/// sliders commit on release — so a thermostat with a 0.1° step took 400
/// swipes end to end, each one a write to the device (and, on a garage
/// door, each one re-aiming the motor). Here a swipe moves about 10% of
/// the range, never less than one declared step, and lands on the step
/// grid; a finger still gets every stop.
///
/// The Slider's own semantics are replaced rather than added to, because
/// there is no way to change its step: [format] says the value aloud, name
/// and unit included.
class _CoarseSemanticsSlider extends StatelessWidget {
  final double value;
  final double min;
  final double max;
  final double? step;
  final String? label;
  final String Function(double) format;
  final ValueChanged<double>? onChanged;
  final ValueChanged<double>? onChangeEnd;

  const _CoarseSemanticsSlider({
    required this.value,
    required this.min,
    required this.max,
    required this.step,
    required this.label,
    required this.format,
    required this.onChanged,
    required this.onChangeEnd,
  });

  /// Where one swipe in [direction] (+1 or -1) lands.
  double _moved(int direction) {
    final tenth = (max - min) / 10;
    final declared = step;
    final unit = (declared != null && declared.isFinite && declared > tenth)
        ? declared
        : tenth;
    return _NetworkDeviceScreenState._onStep(
      (value + direction * unit).clamp(min, max),
      min,
      max,
      step,
    );
  }

  @override
  Widget build(BuildContext context) {
    final change = onChanged;
    final end = onChangeEnd;
    final enabled = change != null && end != null;
    final up = _moved(1);
    final down = _moved(-1);
    // What a real slider does for one swipe: move, then release.
    void commit(double target) {
      change?.call(target);
      end?.call(target);
    }

    return Semantics(
      container: true,
      slider: true,
      enabled: enabled,
      value: format(value),
      increasedValue: format(up),
      decreasedValue: format(down),
      onIncrease: enabled && up > value ? () => commit(up) : null,
      onDecrease: enabled && down < value ? () => commit(down) : null,
      child: ExcludeSemantics(
        child: Slider(
          semanticFormatterCallback: format,
          value: value,
          min: min,
          max: max,
          divisions: _NetworkDeviceScreenState._sliderDivisions(min, max, step),
          label: label,
          onChanged: onChanged,
          onChangeEnd: onChangeEnd,
        ),
      ),
    );
  }
}
