// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/error_text.dart';
import '../providers/casambi_provider.dart';
import '../services/casambi_network_store.dart';
import '../src/rust/api/casambi_api.dart' show casambiAdvertisedNetwork;
import 'confirm_dialog.dart';

/// Handlers whose devices are lights in a Casambi network.
bool isCasambiHandler(String? handler) =>
    handler == 'casambi_classic' || handler == 'casambi_evolution';

/// What stands between a Casambi light and the light card under it: the
/// network's key, once, and then which part of the network the card is for.
class CasambiNetworkPanel extends ConsumerStatefulWidget {
  final String deviceId;

  /// The light's advertisement, which names the network it is in.
  final Map<int, List<int>> manufacturerData;

  /// Reads the network out of one manufacturer record.
  final String? Function(int companyId, List<int> payload) advertisedNetwork;

  const CasambiNetworkPanel({
    super.key,
    required this.deviceId,
    this.manufacturerData = const {},
    this.advertisedNetwork = _advertisedNetwork,
  });

  static String? _advertisedNetwork(int companyId, List<int> payload) =>
      casambiAdvertisedNetwork(companyId: companyId, payload: payload);

  @override
  ConsumerState<CasambiNetworkPanel> createState() =>
      _CasambiNetworkPanelState();
}

class _CasambiNetworkPanelState extends ConsumerState<CasambiNetworkPanel>
    with AutomaticKeepAliveClientMixin {
  final _networkId = TextEditingController();
  final _password = TextEditingController();
  final _key = TextEditingController();
  final _keyId = TextEditingController(text: '0');
  bool _busy = false;
  String? _error;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    for (final record in widget.manufacturerData.entries) {
      final id = widget.advertisedNetwork(record.key, record.value);
      if (id == null) continue;
      _networkId.text = id;
      unawaited(_join(id));
      break;
    }
  }

  @override
  void dispose() {
    _networkId.dispose();
    for (final secret in [_password, _key]) {
      secret
        ..clear()
        ..dispose();
    }
    _keyId.dispose();
    super.dispose();
  }

  /// Another light of the same network may be where the key came from.
  Future<void> _join(String id) async {
    try {
      final joined = await ref
          .read(casambiNetworkStoreProvider)
          .join(widget.deviceId, id);
      if (joined && mounted) _reload();
    } catch (_) {
      // The panel reads the same store and says so.
    }
  }

  /// For every light, not only this one: a network is shared by all of its
  /// lights, and another that was opened before would keep the old key.
  void _reload() => ref.invalidate(casambiNetworkProvider);

  /// Run [work] with the fields locked, showing what goes wrong.
  Future<void> _run(Future<void> Function() work) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await work();
      if (mounted) _reload();
    } catch (e) {
      if (!mounted) return;
      setState(
        () => _error = friendlyErrorText(
          e,
          fallback: 'Could not save the network\'s key on this device.',
        ),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _signIn() => _run(() async {
    final store = ref.read(casambiNetworkStoreProvider);
    if (_password.text.isEmpty) {
      throw const _Missing('Enter the network\'s password.');
    }
    final network = await ref
        .read(casambiCloudServiceProvider)
        .fetchNetwork(networkId: _networkId.text, password: _password.text);
    await store.save(network.withMember(widget.deviceId));
    _password.clear();
  });

  Future<void> _saveKey() => _run(() async {
    final key = _key.text.trim();
    final keyId = int.tryParse(_keyId.text.trim());
    if (!CasambiNetwork.isValidKey(key)) {
      throw const _Missing('A key is 32 letters and digits, 0-9 and a-f.');
    }
    if (keyId == null || keyId < 0 || keyId > 255) {
      throw const _Missing('A key number is between 0 and 255.');
    }
    await ref
        .read(casambiNetworkStoreProvider)
        .save(
          CasambiNetwork(
            id:
                casambiAddress(_networkId.text.trim()) ??
                casambiMember(widget.deviceId),
            key: key,
            keyId: keyId,
          ).withMember(widget.deviceId),
        );
    _key.clear();
  });

  @override
  Widget build(BuildContext context) {
    super.build(context);
    // Watched for its lifetime: the sign-in's client lives as long as this.
    ref.watch(casambiCloudServiceProvider);
    final network = ref.watch(casambiNetworkProvider(widget.deviceId));
    return Card(
      margin: const EdgeInsets.fromLTRB(8, 8, 8, 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: network.when(
          loading: () => const LinearProgressIndicator(),
          error: (_, _) => _problem(),
          data: (network) =>
              network == null ? _signInForm(context) : _chosen(network),
        ),
      ),
    );
  }

  Widget _problem() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const Text(
        'Could not read the saved network keys. Unlock the device and try '
        'again.',
      ),
      TextButton(onPressed: _reload, child: const Text('Try again')),
    ],
  );

  Future<void> _forget(CasambiNetwork network) async {
    final forget = await confirmAction(
      context,
      title: 'Forget this network?',
      message:
          'This removes the key for every light in it. To control them again '
          'you will need the network password and the internet, or the key.',
      confirmLabel: 'Forget',
    );
    if (!forget || !mounted) return;
    await _run(() async {
      await ref.read(casambiNetworkStoreProvider).forget(network);
      ref.invalidate(casambiTargetProvider(widget.deviceId));
    });
  }

  /// Keyed by the network: what is picked in one means nothing in another.
  Widget _chosen(CasambiNetwork network) {
    final target = ref.watch(casambiTargetProvider(widget.deviceId));
    final choices = [CasambiTarget.network, ...network.targets];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          network.name ?? 'Casambi network',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 12),
        if (network.targets.isEmpty)
          const Text('The controls below are for every light in the network.')
        else
          DropdownButtonFormField<CasambiTarget>(
            key: ValueKey(network.id),
            initialValue: choices.contains(target)
                ? target
                : CasambiTarget.network,
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'Control',
              border: OutlineInputBorder(),
            ),
            items: [
              for (final choice in choices)
                DropdownMenuItem(
                  value: choice,
                  child: Text(
                    _labelOf(choice),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
            onChanged: (choice) {
              if (choice == null) return;
              ref.read(casambiTargetProvider(widget.deviceId).notifier).state =
                  choice;
            },
          ),
        if (_error != null) _errorText(context),
        Align(
          alignment: AlignmentDirectional.centerEnd,
          child: TextButton(
            onPressed: _busy ? null : () => unawaited(_forget(network)),
            child: const Text('Forget this network'),
          ),
        ),
      ],
    );
  }

  static String _labelOf(CasambiTarget target) => switch (target.kind) {
    CasambiTargetKind.network => target.name,
    CasambiTargetKind.unit => target.name,
    CasambiTargetKind.group => '${target.name} (group)',
    CasambiTargetKind.scene => '${target.name} (scene)',
  };

  Widget _errorText(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: Text(
      _error!,
      style: TextStyle(color: Theme.of(context).colorScheme.error),
    ),
  );

  Widget _signInForm(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(
        'Sign in to this light\'s network',
        style: Theme.of(context).textTheme.titleMedium,
      ),
      const SizedBox(height: 8),
      const Text(
        'A Casambi light only listens to someone who has its network\'s key. '
        'Casambi hands that out for the password the network was shared '
        'with. It is needed once; after that the lights are controlled over '
        'Bluetooth only.',
      ),
      const SizedBox(height: 12),
      _field(
        _networkId,
        'Network ID',
        helper: 'The 12 characters the network advertises.',
      ),
      const SizedBox(height: 12),
      _field(
        _password,
        'Network password',
        secret: true,
        helper: 'Not stored. Sent to Casambi once.',
        onSubmitted: _signIn,
      ),
      if (_error != null) _errorText(context),
      const SizedBox(height: 12),
      if (_busy)
        const LinearProgressIndicator()
      else
        FilledButton(onPressed: _signIn, child: const Text('Get the key')),
      ExpansionTile(
        title: const Text('I already have the key'),
        tilePadding: EdgeInsets.zero,
        childrenPadding: const EdgeInsets.only(top: 8, bottom: 8),
        shape: const Border(),
        children: [
          _field(
            _key,
            'Key',
            secret: true,
            helper: '32 characters. The visitor key on a Classic network.',
          ),
          const SizedBox(height: 12),
          _field(
            _keyId,
            'Key number',
            number: true,
            helper: 'Its id in an Evolution network. Classic has none.',
          ),
          const SizedBox(height: 12),
          FilledButton.tonal(
            onPressed: _busy ? null : _saveKey,
            child: const Text('Save the key'),
          ),
        ],
      ),
    ],
  );

  Widget _field(
    TextEditingController controller,
    String label, {
    required String helper,
    bool secret = false,
    bool number = false,
    VoidCallback? onSubmitted,
  }) => TextField(
    controller: controller,
    enabled: !_busy,
    obscureText: secret,
    autocorrect: false,
    enableSuggestions: false,
    keyboardType: number ? TextInputType.number : null,
    onSubmitted: onSubmitted == null ? null : (_) => onSubmitted(),
    decoration: InputDecoration(
      labelText: label,
      border: const OutlineInputBorder(),
      helperText: helper,
      helperMaxLines: 2,
    ),
  );
}

/// A field that was left empty, or holds something it cannot.
class _Missing implements UserFacingException {
  @override
  final String message;

  const _Missing(this.message);
}
