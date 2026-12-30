// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// A plan, slot by slot: add, reorder, edit, delete, export.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/decimal_input.dart';
import '../core/frequency.dart';
import '../models/channel_plan.dart';
import '../models/radio_channel.dart';
import '../models/radio_profile.dart';
import '../providers/channel_plan_provider.dart';
import '../providers/file_share_provider.dart';
import '../providers/radio_profile_provider.dart';
import '../providers/saved_radio_provider.dart';
import '../services/plan_export_service.dart';
import '../services/saved_radio_store.dart';
import '../widgets/confirm_dialog.dart';
import '../widgets/snack.dart';
import 'chirp_import.dart';
import 'radio_device_screen.dart';

// Lived here before the radio backup share needed it too.
export '../providers/file_share_provider.dart'
    show fileShareProvider, hasShareSheetProvider;

/// Provides the exporter. Overridden in tests with a temp directory.
final planExportServiceProvider = Provider<PlanExportService>((ref) {
  throw UnimplementedError(
    'planExportServiceProvider must be overridden — see main().',
  );
});

class ChannelPlanScreen extends ConsumerStatefulWidget {
  final String planId;

  const ChannelPlanScreen({super.key, required this.planId});

  @override
  ConsumerState<ChannelPlanScreen> createState() => _ChannelPlanScreenState();
}

class _ChannelPlanScreenState extends ConsumerState<ChannelPlanScreen> {
  /// Slots ticked in multi-select mode. Empty means the mode is off.
  final Set<int> _selected = {};
  bool _selecting = false;

  /// On whichever control offers Export at this width (the button, or the
  /// overflow menu that holds it): the share sheet's anchor.
  final GlobalKey _exportAnchorKey = GlobalKey();

  @override
  Widget build(BuildContext context) {
    final plans = ref.watch(channelPlansProvider);
    final plan = plans.where((p) => p.id == widget.planId).firstOrNull;
    if (plan == null) {
      // Deleted from under us — nothing to show and nothing to say.
      return Scaffold(
        appBar: AppBar(title: const Text('Plan')),
        body: const Center(child: Text('This plan no longer exists.')),
      );
    }

    final profile =
        radioProfileById(plan.radioProfileId) ??
        ref.watch(selectedRadioProfileProvider).value ??
        defaultRadioProfile;

    final compact = MediaQuery.sizeOf(context).width < 480;

    return Scaffold(
      appBar: AppBar(
        title: _selecting
            ? Text(
                '${_selected.length} selected',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              )
            : compact
            ? null
            : Text(plan.name, maxLines: 1, overflow: TextOverflow.ellipsis),
        leading: _selecting
            ? IconButton(
                // The one icon-only action here without a name: a screen
                // reader announced it as a bare "button".
                tooltip: 'Cancel selection',
                icon: const Icon(Icons.close),
                onPressed: () => setState(() {
                  _selecting = false;
                  _selected.clear();
                }),
              )
            : null,
        actions: [
          if (_selecting)
            IconButton(
              tooltip: 'Delete selected',
              icon: const Icon(Icons.delete_outline),
              onPressed: _selected.isEmpty ? null : () => _deleteSelected(plan),
            )
          else ...[
            // Never disabled: on an empty plan it is the only way in, and a
            // full one is refused by the provider and said so below.
            IconButton(
              tooltip: 'Add channel',
              icon: const Icon(Icons.add),
              onPressed: () => _add(plan, profile),
            ),
            IconButton(
              tooltip: 'Select channels',
              icon: const Icon(Icons.checklist),
              onPressed: plan.isEmpty
                  ? null
                  : () => setState(() => _selecting = true),
            ),
            if (compact)
              PopupMenuButton<String>(
                key: _exportAnchorKey,
                tooltip: 'More plan actions',
                icon: const Icon(Icons.more_vert),
                onSelected: (action) {
                  if (action == 'export') _export(plan);
                  if (action == 'program') _programRadio(plan, profile);
                  if (action == 'import') _import(plan, profile);
                },
                itemBuilder: (context) => [
                  const PopupMenuItem(
                    value: 'import',
                    child: ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(Icons.file_open_outlined),
                      title: Text('Import CHIRP CSV'),
                    ),
                  ),
                  PopupMenuItem(
                    value: 'export',
                    enabled: !plan.isEmpty,
                    child: const ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(Icons.ios_share),
                      title: Text('Export as CHIRP CSV'),
                    ),
                  ),
                  if (profile.isProgrammable)
                    PopupMenuItem(
                      value: 'program',
                      enabled: !plan.isEmpty,
                      child: const ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(Icons.settings_input_antenna),
                        title: Text('Program radio'),
                      ),
                    ),
                ],
              )
            else ...[
              IconButton(
                tooltip: 'Import CHIRP CSV',
                icon: const Icon(Icons.file_open_outlined),
                onPressed: () => _import(plan, profile),
              ),
              IconButton(
                key: _exportAnchorKey,
                tooltip: 'Export as CHIRP CSV',
                icon: const Icon(Icons.ios_share),
                onPressed: plan.isEmpty ? null : () => _export(plan),
              ),
              if (profile.isProgrammable)
                IconButton(
                  tooltip: 'Program radio',
                  icon: const Icon(Icons.settings_input_antenna),
                  onPressed: plan.isEmpty
                      ? null
                      : () => _programRadio(plan, profile),
                ),
            ],
          ],
        ],
      ),
      body: Column(
        children: [
          if (compact && !_selecting)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  plan.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
            ),
          if (plan.builtWithTxUnlock) const _UnlockBanner(),
          _CapacityBar(plan: plan, profile: profile),
          Expanded(
            child: plan.isEmpty
                ? const Center(
                    child: Padding(
                      padding: EdgeInsets.all(24),
                      child: Text(
                        'No channels yet. Tap + to add one by hand, or use '
                        '"Suggest channels near me" on the Radio tab.',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  )
                : ReorderableListView.builder(
                    // The default handles let a long-press anywhere on a row
                    // (desktop: a second, SDK-drawn handle) drag it even in
                    // select mode, where ticks are slot indices — so a drag
                    // moved the tick onto another channel and "Delete
                    // selected" removed one nobody chose. The trailing handle
                    // below is the only way to reorder, and select mode
                    // drops it.
                    buildDefaultDragHandles: false,
                    itemCount: plan.channels.length,
                    onReorderItem: (from, to) => ref
                        .read(channelPlansProvider.notifier)
                        .reorder(plan.id, from, to),
                    itemBuilder: (context, index) =>
                        _channelTile(plan, profile, index),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _channelTile(ChannelPlan plan, RadioProfile profile, int index) {
    final channel = plan.channels[index];
    return ListTile(
      key: ValueKey('slot-$index-${channel.name}-${channel.rxFreqHz}'),
      leading: _selecting
          ? Checkbox(
              value: _selected.contains(index),
              onChanged: (value) => setState(() {
                if (value ?? false) {
                  _selected.add(index);
                } else {
                  _selected.remove(index);
                }
              }),
            )
          : CircleAvatar(
              radius: 14,
              // The radio's own number: a UV-5G Mini's plan starts at 31.
              child: Text(
                '${profile.firstPlanSlot + index}',
                style: const TextStyle(fontSize: 12),
              ),
            ),
      title: Text(channel.name.isEmpty ? '(unnamed)' : channel.name),
      subtitle: Text(_summary(channel)),
      trailing: _selecting
          ? null
          : ReorderableDragStartListener(
              index: index,
              child: Semantics(
                label:
                    'Reorder '
                    '${channel.name.isEmpty ? 'channel ${index + 1}' : channel.name}',
                child: const SizedBox(
                  width: 48,
                  height: 48,
                  child: Icon(Icons.drag_handle),
                ),
              ),
            ),
      onTap: _selecting
          ? () => setState(() {
              if (!_selected.remove(index)) _selected.add(index);
            })
          : () => _edit(plan, profile, index),
    );
  }

  static String _summary(RadioChannel channel) {
    final parts = <String>[
      '${formatHzAsMegahertz(channel.rxFreqHz)} MHz',
      if (channel.rxOnly)
        'receive only'
      else if (!channel.isSimplex)
        '${channel.offsetHz > 0 ? '+' : '−'}'
            '${formatHzAsMegahertz(channel.offsetHz.abs())}'
      else
        'simplex',
      if (!channel.txTone.isNone) 'tone ${channel.txTone.label}',
      channel.mode.chirpName,
      // Medium said out loud: it read as "low power" when the codec could
      // only say high or low, while the radio sent 5 W, not 2.
      if (channel.power != PowerLevel.high) '${channel.power.name} power',
    ];
    return parts.join(' · ');
  }

  Future<void> _deleteSelected(ChannelPlan plan) async {
    final indices = {..._selected};
    if (indices.isEmpty) return;
    final count = indices.length;
    final confirmed = await confirmAction(
      context,
      title: 'Delete $count selected channel${count == 1 ? '' : 's'}?',
      message:
          'They are removed from "${plan.name}". This cannot be undone; '
          'the plan and its other channels stay.',
      confirmLabel: 'Delete',
    );
    if (!confirmed || !mounted) return;
    await ref.read(channelPlansProvider.notifier).removeMany(plan.id, indices);
    if (!mounted) return;
    setState(() {
      _selected.clear();
      _selecting = false;
    });
  }

  Future<void> _edit(ChannelPlan plan, RadioProfile profile, int index) async {
    final edited = await showModalBottomSheet<RadioChannel>(
      context: context,
      isScrollControlled: true,
      builder: (context) =>
          _ChannelEditSheet(channel: plan.channels[index], profile: profile),
    );
    if (edited == null || !mounted) return;
    await ref
        .read(channelPlansProvider.notifier)
        .updateChannel(plan.id, index, edited, profile: profile);
  }

  /// A channel with nothing filled in. Zero Hz is what the rest of the app
  /// already treats as "not a frequency" ([RadioChannel.fromJson] refuses it,
  /// the sheet's save does too), so a blank the user never touched cannot be
  /// saved into a plan — and pre-filling a band edge would invite exactly
  /// that.
  static const _blankChannel = RadioChannel(name: '', rxFreqHz: 0, txFreqHz: 0);

  /// Type a channel in by hand and append it — the way into an empty plan.
  Future<void> _add(ChannelPlan plan, RadioProfile profile) async {
    final messenger = ScaffoldMessenger.of(context);
    // Refused before the sheet opens when the plan is already full, so
    // nobody types a channel in only to lose it; the check after the append
    // stays for a plan that fills while the sheet is up.
    if (plan.channels.length >= profile.channelCapacity) {
      _didNotFit(messenger, profile, profile.channelCapacity);
      return;
    }
    final channel = await showModalBottomSheet<RadioChannel>(
      context: context,
      isScrollControlled: true,
      builder: (context) =>
          _ChannelEditSheet(channel: _blankChannel, profile: profile),
    );
    if (channel == null || !mounted) return;
    final outcome = await ref
        .read(channelPlansProvider.notifier)
        .appendChannels(plan.id, [channel], profile: profile);
    if (!mounted || !outcome.hitCapacity) return;
    _didNotFit(messenger, profile, outcome.capacity ?? profile.channelCapacity);
  }

  void _didNotFit(
    ScaffoldMessengerState messenger,
    RadioProfile profile,
    int capacity,
  ) {
    messenger.say('Did not fit — ${profile.displayName} holds $capacity.');
  }

  /// Pick the radio that takes [plan], and open it ready to write.
  ///
  /// A radio is found where every device is — Nearby, or the USB tab for a
  /// cable — and saved once it answers. This offers those, rather than
  /// looking for radios all over again.
  Future<void> _programRadio(ChannelPlan plan, RadioProfile profile) async {
    final radios = [
      for (final radio in ref.read(savedRadiosProvider))
        if (profile.programsOver(radio.transport)) radio,
    ];
    final chosen = await showModalBottomSheet<SavedRadio>(
      context: context,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            if (radios.isEmpty)
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  'No ${profile.displayName} saved yet. Find it in the Nearby '
                  'tab, or plug its cable into the USB tab: a radio is saved '
                  'once it answers.',
                ),
              ),
            for (final radio in radios)
              ListTile(
                leading: const Icon(Icons.settings_input_antenna),
                title: Text(radio.title),
                subtitle: Text(
                  [
                    radio.transport.label,
                    ?radioProfileById(radio.radioProfileId)?.displayName,
                  ].join(' · '),
                ),
                onTap: () => Navigator.of(context).pop(radio),
              ),
          ],
        ),
      ),
    );
    if (chosen == null || !mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => RadioDeviceScreen(
          target: chosen.target,
          initialProfile: profile,
          planId: plan.id,
        ),
      ),
    );
  }

  void _import(ChannelPlan plan, RadioProfile profile) =>
      unawaited(importChirpCsv(context, ref, profile: profile, into: plan));

  Future<void> _export(ChannelPlan plan) async {
    final messenger = ScaffoldMessenger.of(context);
    final exporter = ref.read(planExportServiceProvider);
    final share = ref.read(fileShareProvider);
    // Where the share sheet points. Taken before the first await, while the
    // button is certainly still laid out: an iPad shows the sheet as a
    // popover and refuses to without an anchor.
    final origin = shareOriginOf(_exportAnchorKey.currentContext ?? context);

    try {
      final exported = await exporter.exportChirpCsv(plan);
      // Android and iOS have a share sheet; the desktop does not, so there
      // the path plus a copy action is the whole affordance.
      if (ref.read(hasShareSheetProvider)) {
        await share([exported], origin: origin);
        return;
      }
      await Clipboard.setData(ClipboardData(text: exported.file.path));
      if (!mounted) return;
      messenger.say('Saved to ${exported.file.path} (path copied)');
    } catch (error) {
      if (!mounted) return;
      messenger.sayError(
        error,
        fallback: 'Could not export this plan.',
        context: 'chirp csv export',
      );
    }
  }
}

class _UnlockBanner extends StatelessWidget {
  const _UnlockBanner();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      color: scheme.tertiaryContainer,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Row(
        children: [
          Icon(
            Icons.lock_open_outlined,
            size: 20,
            color: scheme.onTertiaryContainer,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              'Built with the transmit range widened. Some channels here need '
              'that setting on, and your own licence to use.',
              style: TextStyle(color: scheme.onTertiaryContainer),
            ),
          ),
        ],
      ),
    );
  }
}

class _CapacityBar extends StatelessWidget {
  final ChannelPlan plan;
  final RadioProfile profile;

  const _CapacityBar({required this.plan, required this.profile});

  @override
  Widget build(BuildContext context) {
    final fraction = (plan.length / profile.channelCapacity)
        .clamp(0.0, 1.0)
        .toDouble();
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${plan.length} of ${profile.channelCapacity} channels · '
            '${profile.displayName}',
          ),
          if (profile.fixedChannels > 0)
            Text(
              'Channels ${profile.firstPlanSlot}-'
              '${profile.fixedChannels + profile.channelCapacity} on the '
              'radio; 1-${profile.fixedChannels} are its own fixed channels, '
              'which a write leaves as they are.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          const SizedBox(height: 6),
          LinearProgressIndicator(value: fraction),
        ],
      ),
    );
  }
}

/// Edit one channel. Frequencies are typed in MHz and parsed exactly.
class _ChannelEditSheet extends StatefulWidget {
  final RadioChannel channel;
  final RadioProfile profile;

  const _ChannelEditSheet({required this.channel, required this.profile});

  @override
  State<_ChannelEditSheet> createState() => _ChannelEditSheetState();
}

class _ChannelEditSheetState extends State<_ChannelEditSheet> {
  late final TextEditingController _name;
  late final TextEditingController _rx;
  late final TextEditingController _tx;
  late ChannelMode _mode;
  late PowerLevel _power;
  late bool _rxOnly;
  late ToneSetting _txTone;
  late ToneSetting _rxTone;
  late bool _skip;
  String? _error;

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(text: widget.channel.name);
    // A blank channel shows empty fields rather than "0.000", which would
    // look like a value the user is meant to keep.
    _rx = TextEditingController(text: _fieldText(widget.channel.rxFreqHz));
    _tx = TextEditingController(text: _fieldText(widget.channel.txFreqHz));
    _mode = widget.channel.mode;
    _power = widget.channel.power;
    _rxOnly = widget.channel.rxOnly;
    _txTone = widget.channel.txTone;
    _rxTone = widget.channel.rxTone;
    _skip = widget.channel.skip;
  }

  static String _fieldText(int hz) => hz > 0 ? formatHzAsMegahertz(hz) : '';

  @override
  void dispose() {
    _name.dispose();
    _rx.dispose();
    _tx.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(
      left: 16,
      right: 16,
      top: 16,
      bottom: MediaQuery.of(context).viewInsets.bottom + 16,
    ),
    // Cancel and Save stay in view: the fields are taller than a phone.
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Flexible(child: SingleChildScrollView(child: _fields(context))),
        if (_error case final String error)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(
              error,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        const SizedBox(height: 12),
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Cancel'),
            ),
            const SizedBox(width: 8),
            FilledButton(onPressed: _save, child: const Text('Save')),
          ],
        ),
      ],
    ),
  );

  Widget _fields(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      TextField(
        controller: _name,
        maxLength: widget.profile.nameLength,
        decoration: InputDecoration(
          labelText: 'Name',
          border: const OutlineInputBorder(),
          helperText:
              '${widget.profile.displayName} shows '
              '${widget.profile.nameLength} characters',
        ),
      ),
      const SizedBox(height: 8),
      TextField(
        controller: _rx,
        decoration: const InputDecoration(
          labelText: 'Receive (MHz)',
          border: OutlineInputBorder(),
        ),
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
      ),
      const SizedBox(height: 8),
      TextField(
        controller: _tx,
        enabled: !_rxOnly,
        decoration: const InputDecoration(
          labelText: 'Transmit (MHz)',
          border: OutlineInputBorder(),
        ),
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
      ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Receive only'),
        value: _rxOnly,
        onChanged: (value) => setState(() => _rxOnly = value),
      ),
      Row(
        children: [
          const Text('Mode'),
          const SizedBox(width: 12),
          SegmentedButton<ChannelMode>(
            segments: const [
              ButtonSegment(value: ChannelMode.fm, label: Text('FM')),
              ButtonSegment(value: ChannelMode.nfm, label: Text('NFM')),
            ],
            selected: {_mode},
            onSelectionChanged: (values) =>
                setState(() => _mode = values.first),
          ),
        ],
      ),
      const SizedBox(height: 8),
      Wrap(
        spacing: 12,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          const Text('Power'),
          SegmentedButton<PowerLevel>(
            // The radio's own levels, plus the channel's if the radio
            // lacks it (a UV-32 plan retargeted at a Mini) so what it
            // holds is still shown; that one is written as low.
            segments: [
              for (final level in PowerLevel.values)
                if (widget.profile.powerLevels.contains(level) ||
                    level == widget.channel.power)
                  ButtonSegment(
                    value: level,
                    label: Text(switch (level) {
                      PowerLevel.high => 'High',
                      PowerLevel.medium => 'Medium',
                      PowerLevel.low => 'Low',
                    }),
                  ),
            ],
            selected: {_power},
            onSelectionChanged: (values) =>
                setState(() => _power = values.first),
          ),
        ],
      ),
      const SizedBox(height: 12),
      _ToneField(
        label: 'Transmit tone',
        // Nothing to send it on.
        enabled: !_rxOnly,
        value: _rxOnly ? ToneSetting.none : _txTone,
        onChanged: (tone) => setState(() => _txTone = tone),
      ),
      const SizedBox(height: 12),
      _ToneField(
        label: 'Receive tone (squelch)',
        helper: 'Leave at None to hear everything.',
        value: _rxTone,
        onChanged: (tone) => setState(() => _rxTone = tone),
      ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Include in scan'),
        value: !_skip,
        onChanged: (scanned) => setState(() => _skip = !scanned),
      ),
    ],
  );

  void _save() {
    // Typed, so a decimal comma is the point (an iOS decimal pad in several
    // locales has no period key).
    final rx = parseMegahertzToHz(normalizeDecimalInput(_rx.text));
    if (rx == null || rx <= 0) {
      setState(() => _error = 'Receive frequency should look like 146.940.');
      return;
    }
    final tx = _rxOnly
        ? rx
        : parseMegahertzToHz(normalizeDecimalInput(_tx.text));
    if (tx == null || tx <= 0) {
      setState(() => _error = 'Transmit frequency should look like 146.340.');
      return;
    }
    // Only "> 0" used to be checked, so a dropped digit (46.940) was saved
    // and written as a channel the radio cannot tune, and an extra one
    // (1462.550) failed every Write after a full read and backup.
    if (channelRangeProblem(
          widget.profile,
          rxFreqHz: rx,
          txFreqHz: tx,
          rxOnly: _rxOnly,
        )
        case final String problem) {
      setState(() => _error = problem);
      return;
    }
    Navigator.of(context).pop(
      widget.channel.copyWith(
        name: _name.text,
        rxFreqHz: rx,
        txFreqHz: tx,
        rxOnly: _rxOnly,
        mode: _mode,
        power: _power,
        // A receive-only channel carries no transmit tone: there is nothing to
        // send it on.
        txTone: _rxOnly ? ToneSetting.none : _txTone,
        rxTone: _rxTone,
        skip: _skip,
      ),
    );
  }
}

/// Picks the tone for one direction of a channel: none, a CTCSS tone or a DCS
/// code, from the ones every radio here can hold.
class _ToneField extends StatelessWidget {
  final String label;
  final String? helper;
  final ToneSetting value;
  final bool enabled;
  final ValueChanged<ToneSetting> onChanged;

  const _ToneField({
    required this.label,
    this.helper,
    required this.value,
    this.enabled = true,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final (tones, picked) = switch (value.mode) {
      ToneMode.none => (const <int>[], 0),
      ToneMode.ctcss => (ctcssTonesTenthHz, value.ctcssTenthHz),
      ToneMode.dcs => (dcsCodes, value.dcsCode),
    };
    ToneSetting tone(int number) => value.mode == ToneMode.ctcss
        ? ToneSetting.ctcss(number)
        : ToneSetting.dcs(number, inverted: value.dcsInverted);
    String text(int number) => value.mode == ToneMode.ctcss
        ? '${tone(number).label} Hz'
        : number.toString().padLeft(3, '0');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label),
        const SizedBox(height: 4),
        SegmentedButton<ToneMode>(
          segments: const [
            ButtonSegment(value: ToneMode.none, label: Text('None')),
            ButtonSegment(value: ToneMode.ctcss, label: Text('CTCSS')),
            ButtonSegment(value: ToneMode.dcs, label: Text('DCS')),
          ],
          selected: {value.mode},
          onSelectionChanged: enabled
              ? (modes) => onChanged(switch (modes.first) {
                  ToneMode.none => ToneSetting.none,
                  ToneMode.ctcss => const ToneSetting.ctcss(1000),
                  ToneMode.dcs => ToneSetting.dcs(dcsCodes.first),
                })
              : null,
        ),
        if (!value.isNone) ...[
          const SizedBox(height: 8),
          DropdownButtonFormField<int>(
            // One per kind: the numbers of the last kind are not in this list.
            key: ValueKey(value.mode),
            initialValue: picked,
            isExpanded: true,
            menuMaxHeight: 400,
            decoration: InputDecoration(
              labelText: value.mode == ToneMode.ctcss
                  ? '$label: frequency'
                  : '$label: code',
              border: const OutlineInputBorder(),
            ),
            items: [
              // Shown as it is, and kept unless another is picked.
              if (!tones.contains(picked))
                DropdownMenuItem(value: picked, child: Text(text(picked))),
              for (final number in tones)
                DropdownMenuItem(value: number, child: Text(text(number))),
            ],
            onChanged: enabled
                ? (number) => onChanged(tone(number ?? picked))
                : null,
          ),
        ],
        if (value.mode == ToneMode.dcs)
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Inverted'),
            value: value.dcsInverted,
            onChanged: enabled
                ? (inverted) =>
                      onChanged(ToneSetting.dcs(picked, inverted: inverted))
                : null,
          ),
        if (helper case final helper?)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(helper, style: Theme.of(context).textTheme.bodySmall),
          ),
      ],
    );
  }
}

/// Top of the broadcast FM band. Every catalogue radio lists 65-108 MHz in
/// its receive ranges, but on these radios that is a separate FM-broadcast
/// receiver, not a band a memory channel can sit on (CHIRP's uv5r and
/// UV17Pro drivers leave it out of `valid_bands`).
const int _broadcastFmTopHz = 108000000;

/// The finest frequency step a memory channel stores. Every codec here
/// writes a frequency as eight BCD digits of tens of hertz and refuses one
/// finer than that (`encode_bcd` in rust/src/protocol/radio/codeplug.rs,
/// which the UV-5R family uses too); change both together.
const int _channelStepHz = 10;

/// The spans of [profile]'s receive coverage a memory channel can hold: its
/// receive ranges less the broadcast-FM receiver. Without this a channel typed
/// as 101.1 MHz passes the range gate and is written into a slot the radio
/// cannot use.
List<FreqRange> memoryChannelRanges(RadioProfile profile) =>
    profile.memoryRanges ??
    [
      for (final range in profile.rxRanges)
        if (range.lowHz > _broadcastFmTopHz) range,
    ];

/// Why [profile] cannot hold a channel on these frequencies, or null if it
/// can.
///
/// Receive must be in the radio's memory-channel ranges
/// ([memoryChannelRanges]: receive coverage less broadcast FM). Transmit,
/// unless the channel is receive-only, is held to the same ranges rather
/// than to the transmit ones: whether transmit is unlocked is the radio's
/// setting, not the plan's, and a suggested channel the radio may not
/// transmit on is still a channel it listens to. Both must also be whole
/// tens of hertz ([_channelStepHz]), the finest the codeplug stores; a
/// receive-only channel's transmit frequency is never written, so it is
/// not asked. What this catches is a typo: a frequency no memory channel on
/// the radio can hold, or one the codeplug cannot encode -- which the codec
/// otherwise refuses only at write time, after the read and the backup.
String? channelRangeProblem(
  RadioProfile profile, {
  required int rxFreqHz,
  required int txFreqHz,
  required bool rxOnly,
}) {
  final ranges = memoryChannelRanges(profile);
  String outside(String what, int hz) =>
      '$what ${formatHzAsMegahertz(hz)} MHz is outside what a '
      '${profile.displayName} memory channel can hold: ${ranges.join(', ')}.';
  String tooFine(String what, int hz) =>
      '$what ${formatHzAsMegahertz(hz)} MHz is finer than a '
      '${profile.displayName} stores: it holds a frequency to '
      '$_channelStepHz Hz, five decimal places of MHz at most.';
  if (!rangesContain(ranges, rxFreqHz)) return outside('Receive', rxFreqHz);
  if (rxFreqHz % _channelStepHz != 0) return tooFine('Receive', rxFreqHz);
  if (rxOnly) return null;
  if (!rangesContain(ranges, txFreqHz)) return outside('Transmit', txFreqHz);
  if (txFreqHz % _channelStepHz != 0) return tooFine('Transmit', txFreqHz);
  return null;
}

/// The channels of [channels] that transmit where [profile]'s transmitter
/// does not reach as it left the factory, each with its 1-based place in
/// the list.
///
/// [channelRangeProblem] holds transmit only to the memory ranges, on
/// purpose (see there), so this is what a write asks about: a channel that
/// transmits on airband or 6 m from an RT-950 Pro, or on a band whose limits
/// were opened, is written only once the owner has said yes to it by name.
List<(int, RadioChannel)> channelsTransmittingOutsideFactoryRange(
  RadioProfile profile,
  List<RadioChannel> channels,
) => [
  for (final (index, channel) in channels.indexed)
    if (!channel.rxOnly &&
        !rangesContain(profile.factoryTxRanges, channel.txFreqHz))
      (index + 1, channel),
];
