// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/error_text.dart';
import '../core/hue_bridge_id.dart';
import '../core/local_network.dart';
import '../models/network_device.dart';
import '../providers/hub_control_provider.dart';
import '../providers/network_control_provider.dart';
import '../providers/spec_codec_provider.dart';
import '../services/hub_credential_store.dart';
import '../services/hub_http_client.dart';
import '../services/spec_codec.dart';
import '../widgets/ad_banner_bar.dart';
import '../widgets/device_failure.dart';
import '../widgets/hub_child_light_card.dart';
import '../widgets/hub_pairing_sheet.dart';
import '../widgets/unexpected_services_banner.dart';

/// Controls for a hub — a device that fronts a population of children the
/// spec cannot enumerate. The Hue Bridge is the first one.
///
/// The flow, each step owned by the layer that knows it:
/// 1. establish the bridge's identity (bridgeid, from the mDNS TXT record or
///    the unauthenticated config probe) and whether we are paired with it;
/// 2. unpaired: one card, one button, the link-button sheet — pairing is the
///    entire setup, no account anywhere;
/// 3. paired: ONE state GET per instanced entity enumerates every child and
///    carries all their state (the spec's `instances:` shape — per-child
///    polling is how a client gets throttled), then a card per light;
/// 4. every write is followed by one re-read, because a v1 write's reply
///    acknowledges the request rather than reporting the resulting state.
///
/// Error type 1 (the stored username no longer exists on the bridge — a
/// factory reset, or a pruned whitelist) flips the screen back to unpaired
/// with its reason stated, and re-pairing overwrites the stale credential.
class HubDeviceScreen extends ConsumerStatefulWidget {
  final NetworkDevice device;
  final NetworkControls controls;

  /// The matched spec's `specKeyFor` identity, when the opener knew it: what
  /// the unexpected-services banner checks the hub against, and what ads for
  /// it are found by. Null shows no unexpected-services banner.
  final String? specKey;

  /// The matched spec's `device.category`, for the ad bar.
  final String? category;

  const HubDeviceScreen({
    super.key,
    required this.device,
    required this.controls,
    this.specKey,
    this.category,
  });

  @override
  ConsumerState<HubDeviceScreen> createState() => _HubDeviceScreenState();
}

class _HubDeviceScreenState extends ConsumerState<HubDeviceScreen> {
  String? _bridgeId;
  HubCredentials? _credentials;

  /// The id the device at this address claims for itself, kept once its
  /// certificate agreed with the claim — even when the saved sighting did
  /// not. That disagreement is the "you replaced the bridge" case, and this
  /// is the identity pairing has to target after the old one is forgotten.
  String? _probedBridgeId;

  /// The id the sighting carried, which is what any stored pairing and pin
  /// for this device are keyed by when the probe never got as far as
  /// confirming one.
  /// Through the shared rule, so this and the Saved screen's Remove cannot
  /// drift into clearing different keys.
  String? get _advertisedBridgeId =>
      advertisedHueBridgeId(widget.device.txt['bridgeid']);

  /// What "Forget this bridge" acts on. The resolved id when there is one;
  /// otherwise the advertised id, because a load that failed its identity
  /// check never resolved anything, and yet the stale credential and pin it
  /// is warning about are sitting in the store under the advertised key.
  /// Deciding this from [_bridgeId] alone made the menu item a silent no-op
  /// in exactly the state whose error text told the user to use it.
  String? get _forgetTarget => _bridgeId ?? _advertisedBridgeId;

  /// Raw state replies per state_command — handed back to the codec, which
  /// is the only layer that parses them.
  final Map<String, String> _stateBodies = {};

  /// Children per instanced entity name, in the hub's own order.
  final Map<String, List<NetworkInstanceDto>> _childrenByEntity = {};

  /// role → reading, keyed by "entity/childId".
  final Map<String, Map<String, NetworkReadingDto>> _readings = {};

  /// Every "entity/childId" a send is in flight for, disabling those cards.
  /// A set, not one slot: tapping a second light overwrote the first's key,
  /// so the first card re-enabled mid-write (and could be sent again), then
  /// its finally nulled the slot and re-enabled the second mid-write too.
  final Set<String> _sending = {};
  bool _loading = true;
  String? _error;

  /// Why the screen is showing the pairing card for a bridge that was paired
  /// a moment ago (error type 1), so the user knows this is not a bug.
  String? _authNote;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  List<NetworkEntityDto> get _instancedEntities =>
      widget.controls.entities.where((e) => e.isInstanced).toList();

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final bridgeId = _bridgeId ??= await _resolveBridgeId();
      _credentials = await ref
          .read(hubCredentialStoreProvider)
          .credentials(bridgeId);
      if (_credentials != null) {
        await _refreshState();
      }
      if (mounted) setState(() => _loading = false);
    } on HubAuthException {
      // The stored username no longer exists on the bridge — a factory reset
      // or a pruned whitelist. This can surface on the very first load (or a
      // refresh), not only mid-session, so it must flip to pairing here too:
      // without this clause the screen would sit paired-but-empty behind a
      // "try scanning again" banner that a re-scan cannot fix.
      if (!mounted) return;
      setState(() {
        _loading = false;
        _credentials = null;
        _authNote =
            'The bridge no longer recognizes this app — its '
            'whitelist entry is gone (a factory reset does that). '
            'Pair again to continue.';
      });
    } catch (e) {
      if (!mounted) return;
      // Only promise the menu action when there is an id to perform it
      // under; a banner that says "forget it below" above a greyed-out item
      // is the dead end this used to be.
      final tlsAdvice = _forgetTarget == null
          ? 'If you replaced the bridge, scan again and pair with the new one.'
          : 'If you replaced the bridge, forget it below and pair again.';
      setState(() {
        _loading = false;
        _error = friendlyErrorText(
          e,
          context: 'hub control',
          fallback: switch (e) {
            HubTlsException() =>
              'The bridge failed its security check: it presented a '
                  'different certificate than the one this app pinned. '
                  '$tlsAdvice',
            PlatformException() =>
              "This device's keychain could not be read, so the app cannot "
                  'tell whether it is paired with this bridge. Tap Refresh to '
                  'try again.',
            HubHungUpException() =>
              'The bridge hung up before it had answered. Tap Refresh to try '
                  'again.',
            _ =>
              'Could not reach the bridge. It may have a new address — '
                  'try scanning again.',
          },
        );
      });
    }
  }

  /// The bridge's stable identity, taken from the bridge itself and
  /// cross-checked against the certificate CN observed while fetching it.
  ///
  /// An advertised id is a CLAIM, never the answer. This id scopes both the
  /// stored pairing credential and the pinned certificate, so a wrong one
  /// does not fail — it succeeds against the wrong device: a cached sighting
  /// whose host has since moved to another device (a new DHCP lease, a
  /// replaced bridge) would fetch the OLD bridge's whitelist username and
  /// send it there, in plaintext wherever the stored scheme is `http` and no
  /// pin was recorded. So the probe runs on every path, and a sighting that
  /// disagrees with what the device says is an error rather than a
  /// preference — the same "forget it and pair again" the pin mismatch gets.
  Future<String> _resolveBridgeId() async {
    final probe = await ref
        .read(hubHttpClientProvider)
        .fetchConfig(widget.device.host);
    final claimed = _bridgeIdFromConfig(probe.body);
    if (claimed == null) {
      throw HubTransportException(
        'the device did not identify itself as a bridge',
      );
    }
    final seenCn = probe.observedCn;
    if (seenCn != null && seenCn.toUpperCase() != claimed) {
      throw HubTlsException(
        'the bridge claims id $claimed but its certificate says $seenCn',
      );
    }
    // Past the certificate check the claim is the device's own, verified
    // identity; remember it before the sighting gets its say, so a forget of
    // the stale sighting has something trustworthy to pair with next.
    _probedBridgeId = claimed;
    final advertised = _advertisedBridgeId;
    if (advertised != null && advertised != claimed) {
      throw HubTlsException(
        'this was saved as bridge $advertised, but the device at '
        '${widget.device.host} says it is $claimed',
      );
    }
    return claimed;
  }

  static String? _bridgeIdFromConfig(String body) =>
      HueBridgeVocabulary.bridgeIdFrom(body);

  /// One GET per instanced entity's state command, then enumerate and read
  /// every child from that single reply.
  Future<void> _refreshState() async {
    final codec = ref.read(specCodecProvider);
    final client = ref.read(hubHttpClientProvider);
    final bridgeId = _bridgeId!;
    final credentials = _credentials!;

    for (final entity in _instancedEntities) {
      final request = await codec.renderNetworkHttpStateRequest(
        specYaml: widget.controls.specYaml,
        stateCommand: entity.stateCommand,
        values: _credentialValues(entity.actions, credentials),
      );
      final body = await client.send(widget.device.host, bridgeId, request);
      _stateBodies[entity.stateCommand] = body;

      final children = await codec.listNetworkInstances(
        specYaml: widget.controls.specYaml,
        entityName: entity.name,
        stateReply: body,
      );
      _childrenByEntity[entity.name] = children;
      for (final child in children) {
        final readings = await codec.readNetworkInstance(
          specYaml: widget.controls.specYaml,
          entityName: entity.name,
          stateReply: body,
          instanceId: child.id,
        );
        _readings['${entity.name}/${child.id}'] = {
          for (final reading in readings) reading.role: reading.reading,
        };
      }
    }
    if (mounted) setState(() {});
  }

  /// The credential values an action's `credentials` list names, resolved
  /// from the pairing store's fields. Only `username` exists today; an
  /// unknown name fails the send visibly, which is the spec's own rule for
  /// a `source` nothing can fill.
  Map<String, String> _credentialValues(
    List<NetworkActionDto> actions,
    HubCredentials credentials,
  ) {
    final values = <String, String>{};
    for (final action in actions) {
      for (final credential in action.credentials) {
        final value = HueBridgeVocabulary.credentialValue(
          credential.name,
          credentials,
        );
        if (value != null) values[credential.param] = value;
      }
    }
    return values;
  }

  Future<void> _send(
    NetworkEntityDto entity,
    NetworkInstanceDto child,
    NetworkActionDto action, {
    String? value,
  }) async {
    final key = '${entity.name}/${child.id}';
    setState(() {
      _sending.add(key);
      _error = null;
    });
    try {
      final codec = ref.read(specCodecProvider);
      final client = ref.read(hubHttpClientProvider);
      final credentials = _credentials!;

      final values = <String, String>{
        ..._credentialValues([action], credentials),
        for (final instanceParam in action.instanceParams)
          instanceParam.param: child.id,
      };
      if (value != null && action.userParams.isNotEmpty) {
        values[action.userParams.first] = value;
      }

      final request = await codec.renderNetworkHttpCommand(
        specYaml: widget.controls.specYaml,
        commandName: action.commandName,
        values: values,
      );
      await client.send(widget.device.host, _bridgeId!, request);
      // The reply acknowledges the request; state comes from re-reading the
      // one enumerating GET. Its own catch, because by here the bridge HAS
      // taken the write: sharing the one below called a failed re-read "did
      // not accept that. Try again." — wrong, and a retry writes twice.
      try {
        await _refreshState();
      } on HubAuthException {
        rethrow;
      } catch (e) {
        if (!mounted) return;
        setState(() {
          _error = silenceExplainedErrorText(
            e,
            context: 'hub control read-back',
            fallback:
                'The bridge took that, but the app could not read back what '
                'it did — the lights here may be out of date.',
          );
        });
      }
    } on HubAuthException {
      if (!mounted) return;
      setState(() {
        _credentials = null;
        _authNote =
            'The bridge no longer recognizes this app — its '
            'whitelist entry is gone (a factory reset does that). '
            'Pair again to continue.';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = friendlyErrorText(
          e,
          context: 'hub control',
          fallback: e is PlatformException
              ? "This device's keychain could not be used. The app needs it "
                    'to make sure it is talking to your bridge. Try again.'
              : 'The bridge did not accept that. Try again.',
        );
      });
    } finally {
      if (mounted) setState(() => _sending.remove(key));
    }
  }

  Future<void> _pair() async {
    final bridgeId = _bridgeId;
    if (bridgeId == null) return;
    final result = await HubPairingSheet.show(
      context,
      specYaml: widget.controls.specYaml,
      host: widget.device.host,
      bridgeId: bridgeId,
    );
    if (result == null || !mounted) return;
    final credentials = HubCredentials(
      username: result.username,
      clientKey: result.clientKey,
    );
    try {
      await ref
          .read(hubCredentialStoreProvider)
          .saveCredentials(bridgeId, credentials);
    } catch (e) {
      _showStorageError(
        e,
        "The bridge paired, but this device's keychain refused to store the "
        'pairing. Pair again.',
      );
      return;
    }
    if (!mounted) return;
    ref.invalidate(hubCredentialsProvider(bridgeId));
    setState(() {
      _credentials = credentials;
      _authNote = null;
      _error = null;
    });
    await _loadSafely();
  }

  void _showStorageError(Object error, String fallback) {
    if (!mounted) return;
    setState(() {
      _error = friendlyErrorText(
        error,
        context: 'hub pairing storage',
        fallback: fallback,
      );
    });
  }

  Future<void> _forget() async {
    final bridgeId = _forgetTarget;
    if (bridgeId == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Forget this bridge?'),
        content: const Text(
          'Removes the stored pairing, certificate pin and settings from '
          'this app. The bridge itself keeps its whitelist entry; pairing '
          'again mints a new one.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Forget'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await ref.read(hubCredentialStoreProvider).forget(bridgeId);
    } catch (e) {
      _showStorageError(
        e,
        "This device's keychain refused to forget the bridge. Try again.",
      );
      return;
    }
    if (!mounted) return;
    ref.invalidate(hubCredentialsProvider(bridgeId));
    setState(() {
      _credentials = null;
      _authNote = null;
      _error = null;
      _childrenByEntity.clear();
      _readings.clear();
    });
    if (_bridgeId != null) return;
    // The load never resolved an identity: the sighting's id and the
    // device's disagreed, or the certificate did. The user has now said the
    // saved bridge is gone, so the device actually at this address is the one
    // to deal with — its own verified id, when the probe got that far,
    // becomes the screen's, which enables Pair with it and keys the new
    // credential and pin correctly. Without one (the certificate itself
    // disagreed with the claim) there is nothing safe to pair with, and the
    // reload reports that again rather than leaving a stale banner.
    _bridgeId = _probedBridgeId;
    await _load();
  }

  Future<void> _loadSafely() async {
    try {
      setState(() => _loading = true);
      await _refreshState();
    } on HubAuthException {
      _credentials = null;
      _authNote = 'The bridge no longer recognizes this app. Pair again.';
    } catch (e) {
      _error = friendlyErrorText(
        e,
        context: 'hub control',
        fallback: 'Could not read the lights. Tap Refresh to try again.',
      );
    } finally {
      if (mounted) setState(() => _loading = false);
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
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final paired = _credentials != null;
    final error = _error;
    final failure = error == null ? null : DeviceFailure(error);
    // With nothing to press yet the failure is the page, so it leads it.
    final hasControls = paired && !_loading;

    return Scaffold(
      backgroundColor: scheme.surface,
      bottomNavigationBar: DeviceAdBannerBar(
        category: widget.category,
        specKey: widget.specKey,
      ),
      appBar: AppBar(
        title: Text(widget.device.displayName),
        actions: [
          // Offered in every settled state, not only when paired: a load that
          // failed on the probe (a transient TLS or transport error) had no
          // way back short of leaving the screen.
          IconButton(
            tooltip: 'Refresh',
            onPressed: _loading ? null : () => unawaited(_load()),
            icon: const Icon(Icons.refresh),
          ),
          PopupMenuButton<String>(
            onSelected: (choice) {
              if (choice == 'forget') unawaited(_forget());
            },
            itemBuilder: (_) => [
              PopupMenuItem(
                value: 'forget',
                // Greyed rather than a silent no-op when nothing is known
                // to forget under.
                enabled: _forgetTarget != null,
                child: const Text('Forget this bridge'),
              ),
            ],
          ),
        ],
      ),
      body: SafeArea(
        child: ControlsWithNotice(
          notice: hasControls ? failure : null,
          controls: ListView(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 40),
            children: [
              // Services the hub's spec does not describe: the "oh hey" banner
              // offers to tell us.
              WifiDeviceReportBanner(
                specKey: widget.specKey,
                device: widget.device,
              ),
              if (failure != null && !hasControls) failure,
              if (_loading) ...[
                const SizedBox(height: 48),
                const Center(child: CircularProgressIndicator()),
                const SizedBox(height: 16),
                Center(
                  child: Text(
                    'Asking the bridge...',
                    style: text.bodyMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ] else if (!paired) ...[
                _pairingCard(),
              ] else ...[
                for (final entity in _instancedEntities) ...[
                  for (final child
                      in _childrenByEntity[entity.name] ??
                          const <NetworkInstanceDto>[]) ...[
                    _childCard(entity, child),
                    const SizedBox(height: 12),
                  ],
                  if ((_childrenByEntity[entity.name] ?? const []).isEmpty)
                    _emptyCard(entity),
                ],
                const SizedBox(height: 16),
                _bridgeInfo(),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _pairingCard() {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.hub_outlined, color: scheme.primary),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'Not paired yet',
                    style: text.titleMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              _authNote ??
                  'This bridge controls its lights locally. Pairing is one '
                      'press of its link button — no account, and it keeps '
                      'working if the vendor cloud goes away.',
              style: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: _bridgeId == null ? null : () => unawaited(_pair()),
              icon: const Icon(Icons.link),
              label: const Text('Pair with bridge'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _childCard(NetworkEntityDto entity, NetworkInstanceDto child) {
    final readings = _readings['${entity.name}/${child.id}'] ?? const {};
    final isOn = readings['is_on']?.isOn;
    final brightness = readings['brightness']?.number;
    final turnOn = _actionFor(entity, 'turn_on');
    final turnOff = _actionFor(entity, 'turn_off');
    final setBrightness = _actionFor(entity, 'set_brightness');
    final busy = _sending.contains('${entity.name}/${child.id}');

    return HubChildLightCard(
      label: child.label,
      isOn: isOn,
      brightness: brightness,
      brightnessMin: setBrightness?.min ?? 1,
      brightnessMax: setBrightness?.max ?? 254,
      busy: busy,
      onToggle: (turnOn == null || turnOff == null)
          ? null
          : (wantOn) =>
                unawaited(_send(entity, child, wantOn ? turnOn : turnOff)),
      onBrightness: setBrightness == null
          ? null
          : (value) => unawaited(
              _send(
                entity,
                child,
                setBrightness,
                value: value.round().toString(),
              ),
            ),
    );
  }

  Widget _emptyCard(NetworkEntityDto entity) {
    final text = Theme.of(context).textTheme;
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Text(
          'The bridge lists no ${entity.name.toLowerCase()}s yet. Lights '
          'joined to it appear here.',
          style: text.bodyMedium,
        ),
      ),
    );
  }

  Widget _bridgeInfo() {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final rows = <(String, String)>[
      ('Address', widget.device.host),
      if (_bridgeId != null) ('Bridge ID', _bridgeId!),
      ('Pairing', 'Stored on this phone, keyed by bridge ID'),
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

/// Everything this screen knows about the Hue bridge's own dialect, in one
/// place with one reason to change.
///
/// BELONGS IN RUST. Both of these are protocol statements the spec already
/// carries or could: which field of `/api/config` is the bridge's identity
/// and what shape it has, and which pairing field fills a `credential:<name>`
/// parameter. They were written out in the middle of the widget — a
/// `jsonDecode` in a `State` method and a `switch` on credential names beside
/// a `setState` — which is how "the bridge id is 16 hex characters" ended up
/// being a fact about a Flutter screen. The real fix is
/// `render_network_http_command`'s side resolving `source: credential:<name>`
/// against the pairing record, and the bridge-identity probe answering with
/// the id rather than the document; then this class goes away and the screen
/// only decides what to show.
///
/// Collected here rather than moved to `lib/core` on purpose: this is not a
/// utility anybody should reach for, it is a debt with an address.
@visibleForTesting
class HueBridgeVocabulary {
  const HueBridgeVocabulary._();

  /// The bridge's own id out of an `/api/config` reply, or null when the
  /// document is not one (an unrelated device answering 200, a captive
  /// portal, malformed JSON).
  ///
  /// `bridgeid` is the field, and the 16-character length is the check that
  /// a `bridgeid` of some other shape is not this protocol. Upper-cased
  /// because the certificate CN it is cross-checked against is, and because
  /// it keys the credential store and the pin.
  static String? bridgeIdFrom(String body) {
    try {
      final parsed = jsonDecode(body);
      if (parsed is Map<String, dynamic>) {
        final id = parsed['bridgeid'];
        if (id is String && id.length == 16) return id.toUpperCase();
      }
    } on FormatException {
      // Fall through: not a config document.
    }
    return null;
  }

  /// The pairing field a `credential:<name>` parameter names, or null when
  /// nothing here can fill it — which fails the send visibly, the spec's own
  /// rule for a `source:` nothing can supply.
  static String? credentialValue(String name, HubCredentials credentials) =>
      switch (name) {
        'username' => credentials.username,
        'clientkey' => credentials.clientKey,
        _ => null,
      };
}
