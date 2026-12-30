// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/device_category.dart';
import '../core/group_actions.dart';
import '../core/pride_flags.dart' show Rgb;
import '../core/stop_signal.dart';
import '../providers/device_group_provider.dart';
import '../providers/device_spec_match_provider.dart';
import '../providers/scan_match_provider.dart';
import '../services/device_group_store.dart';
import '../services/group_runner.dart';

import '../widgets/confirm_dialog.dart';
import '../widgets/device_list_tile.dart';
import '../widgets/empty_state.dart';
import '../widgets/light_swatches.dart';
import 'group_edit_screen.dart';
import 'groups_screen.dart' show GroupTile;

/// One group, its members, and the operations that act on all of them.
///
/// Opened in one of two modes: an automatic by-kind group ([category] set) or
/// a user group ([groupId] set). Both watch their source, so a device gaining
/// a category or a group being edited updates this screen in place.
class GroupDetailScreen extends ConsumerStatefulWidget {
  final DeviceCategory? category;
  final String? groupId;

  const GroupDetailScreen({super.key, this.category, this.groupId})
    : assert(
        (category == null) != (groupId == null),
        'exactly one of category/groupId identifies the group',
      );

  @override
  ConsumerState<GroupDetailScreen> createState() => _GroupDetailScreenState();
}

class _GroupDetailScreenState extends ConsumerState<GroupDetailScreen> {
  /// Latest runner event per member, cleared when a new run starts. Rows
  /// without an entry show their pre-run summary instead. Keyed by member
  /// id, which is bare for BLE members and `net:`-prefixed for Wi-Fi ones,
  /// so the two runners' events can share one map without colliding.
  final Map<String, GroupRunEvent> _latest = {};
  final List<StreamSubscription<GroupRunEvent>> _runSubs = [];

  /// Streams still emitting for the current run — the buttons re-enable
  /// only when the LAST one finishes, whichever transport that is.
  int _liveStreams = 0;
  StopSignal _stop = StopSignal();
  bool _running = false;

  @override
  void dispose() {
    // Leaving the screen cancels the run: the stop flag skips members not yet
    // started, and cancelling the subscriptions makes the BLE runner's
    // finally disconnect whichever device was mid-flight (network sends
    // in flight just finish — they are single short exchanges).
    _stop.stop();
    for (final sub in _runSubs) {
      unawaited(sub.cancel());
    }
    super.dispose();
  }

  Future<void> _run(
    GroupMembers members,
    GroupOp op, {
    Set<String> confirmed = const {},
    double? brightnessPercent,
    Rgb? color,
  }) async {
    // Rows derive "queued" from `_running` plus the absence of an event —
    // not from pre-seeded entries — so a member list that changes mid-run
    // still renders honestly instead of carrying stale placeholders.
    setState(() {
      _running = true;
      _latest.clear();
    });
    _stop = StopSignal();
    _runSubs.clear();

    void listenTo(Stream<GroupRunEvent> events) {
      _liveStreams++;
      // A stream settles exactly once: an error is followed by done, and
      // decrementing on both drove the count negative and latched
      // `_running` forever after a single stream error.
      var settled = false;
      void settle() {
        if (settled) return;
        settled = true;
        setState(() {
          if (--_liveStreams == 0) _running = false;
        });
      }

      _runSubs.add(
        events.listen(
          (event) => setState(() => _latest[event.deviceId] = event),
          onDone: settle,
          // The runners report per-device failures as events; a stream error
          // would be a bug, but it must still release the buttons.
          onError: (Object _) => settle(),
        ),
      );
    }

    // Both transports run at once: the BLE runner stays strictly
    // sequential behind its radio, the network runner fans out — and
    // neither should wait for the other's stragglers.
    if (members.ble.isNotEmpty) {
      listenTo(
        ref
            .read(groupRunnerProvider)
            .run(
              op,
              members.ble,
              confirmed: confirmed,
              brightnessPercent: brightnessPercent,
              color: color,
              stop: _stop,
            ),
      );
    }
    if (members.network.isNotEmpty) {
      listenTo(
        ref
            .read(networkGroupRunnerProvider)
            .run(
              op,
              members.network,
              confirmed: confirmed,
              brightnessPercent: brightnessPercent,
              color: color,
              firstPosition: members.ble.length,
              stop: _stop,
            ),
      );
    }
    if (_liveStreams == 0) setState(() => _running = false);
  }

  /// [_run], once the user has agreed to whatever [op] would switch besides
  /// lights, screens and speakers. A group of only those is not asked about.
  Future<void> _askAndRun(GroupMembers members, GroupOp op) async {
    final toConfirm = {
      for (final m in members.ble)
        m.id: (m.title, m.toConfirm(op, groupKind: widget.category)),
      for (final m in members.network) m.memberId: (m.title, m.toConfirm(op)),
    }..removeWhere((_, member) => member.$2.isEmpty);
    if (toConfirm.isNotEmpty) {
      final agreed = await confirmAction(
        context,
        title: '${op.label}?',
        message: [
          op == GroupOp.turnOn
              ? 'Make sure each of these is safe to switch on with nobody '
                    'beside it:'
              : 'Make sure none of these has to stay on:',
          [
            for (final (name, what) in toConfirm.values)
              '• ${_displayName(name)}: ${what.join(', ')}',
          ].join('\n'),
        ].join('\n\n'),
        confirmLabel: op.label,
      );
      if (!agreed || !mounted) return;
    }
    await _run(members, op, confirmed: toConfirm.keys.toSet());
  }

  Future<void> _pickBrightness(GroupMembers members) async {
    var percent = 100.0;
    final apply = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Set brightness'),
        content: StatefulBuilder(
          builder: (context, setDialogState) => Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Slider(
                semanticFormatterCallback: (v) =>
                    'Brightness ${v.round()} percent',
                value: percent,
                min: 0,
                max: 100,
                divisions: 20,
                label: '${percent.round()}%',
                onChanged: (value) => setDialogState(() => percent = value),
              ),
              Text(
                '${percent.round()}% — re-scaled to each device\'s own '
                'brightness range',
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Apply'),
          ),
        ],
      ),
    );
    if (apply == true && mounted) {
      await _run(members, GroupOp.setBrightness, brightnessPercent: percent);
    }
  }

  Future<void> _pickColor(GroupMembers members) async {
    final picked = await showDialog<Color>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: const Text('Set colour'),
        // Given a width, because a dialog asks its content how wide it would
        // like to be and the grid fits itself to what it gets.
        content: SizedBox(
          width: double.maxFinite,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              LightSwatchGrid(
                selected: null,
                enabled: true,
                onPick: (color) => Navigator.pop(context, color),
              ),
              CustomColorButton(
                current: null,
                enabled: true,
                onPick: (color) => Navigator.pop(context, color),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
        ],
      ),
    );
    if (picked == null || !mounted) return;
    int channel(double of) => (of * 255).round();
    await _run(
      members,
      GroupOp.setColor,
      color: (r: channel(picked.r), g: channel(picked.g), b: channel(picked.b)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final resolved = _resolveGroup();
    if (resolved == null) {
      // The group was deleted under us (edit screen's delete pops back here).
      return const Scaffold(body: SizedBox.shrink());
    }
    final scheme = Theme.of(context).colorScheme;
    final membersAsync = ref.watch(
      groupMembersProvider(GroupMembersRequest(resolved.deviceIds)),
    );
    final members =
        membersAsync.valueOrNull ?? const GroupMembers(ble: [], network: []);
    // Same loading/error split as _resolveGroup's pending/failed, for the
    // member resolution itself (spec parsing can fail too).
    final membersFailed =
        membersAsync.valueOrNull == null &&
        membersAsync.hasError &&
        !membersAsync.isLoading;

    final group = resolved.group;
    return Scaffold(
      backgroundColor: scheme.surface,
      appBar: AppBar(
        title: Text(resolved.title),
        actions: [
          if (group != null)
            IconButton(
              icon: const Icon(Icons.edit_outlined),
              tooltip: 'Edit group',
              onPressed: _running
                  ? null
                  : () => Navigator.push(
                      context,
                      MaterialPageRoute<void>(
                        builder: (_) => GroupEditScreen(group: group),
                      ),
                    ),
            ),
        ],
      ),
      body: SafeArea(
        // While the auto-group buckets (or the member resolution) are still
        // in flight, an empty list means "still looking", never "your
        // devices may have been forgotten" — and a pass that FAILED says so
        // with a retry, rather than spinning or lying about forgetting.
        child: resolved.failed || membersFailed
            ? _ResolveError(
                onRetry: () {
                  // The sources as well as the aggregates: a guess or spec
                  // entry that settled in error is kept alive by this very
                  // screen's watch, so invalidating the aggregate alone
                  // would only re-read the old error.
                  ref.invalidate(scanGuessProvider);
                  ref.invalidate(specCatalogueProvider);
                  ref.invalidate(autoGroupsProvider);
                  ref.invalidate(groupMembersProvider);
                },
              )
            : members.isEmpty
            ? _EmptyMembers(waiting: membersAsync.isLoading || resolved.pending)
            : ListView(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
                children: [
                  _OpButtons(
                    members: members,
                    running: _running,
                    onRun: (op) => _askAndRun(members, op),
                    onBrightness: () => _pickBrightness(members),
                    onColor: () => _pickColor(members),
                    onCancel: () => _stop.stop(),
                  ),
                  const SizedBox(height: 20),
                  SectionHeader(label: 'Devices', count: members.length),
                  const SizedBox(height: 12),
                  for (final member in members.ble) ...[
                    _MemberRow(
                      member: member,
                      event: _latest[member.id],
                      queued: _running && !_latest.containsKey(member.id),
                    ),
                    const SizedBox(height: 10),
                  ],
                  for (final member in members.network) ...[
                    _NetworkMemberRow(
                      member: member,
                      event: _latest[member.memberId],
                      queued: _running && !_latest.containsKey(member.memberId),
                    ),
                    const SizedBox(height: 10),
                  ],
                ],
              ),
      ),
    );
  }

  /// What this screen is showing: title and member ids, plus the underlying
  /// [DeviceGroup] when in user-group mode (the edit button's target, looked
  /// up once here rather than a second time in its onPressed), and whether
  /// the source is still resolving. Null only when a user group was deleted
  /// under us.
  ({
    String title,
    List<String> deviceIds,
    DeviceGroup? group,
    bool pending,
    bool failed,
  })?
  _resolveGroup() {
    final category = widget.category;
    if (category != null) {
      final auto = ref.watch(autoGroupsProvider);
      final bucket = auto.valueOrNull?.groups
          .where((g) => g.category == category)
          .firstOrNull;
      return (
        title: category.pluralLabel,
        deviceIds: bucket?.memberIds ?? const [],
        group: null,
        // Loading and error are distinct: this provider is not autoDispose,
        // so a settled error would wear a spinner forever — nothing short of
        // an explicit refresh re-runs it. A failed pass gets an honest error
        // state with a retry instead (the isLoading check keeps the retry
        // itself reading as pending, not as a second failure).
        pending: auto.valueOrNull == null && auto.isLoading,
        failed: auto.valueOrNull == null && auto.hasError && !auto.isLoading,
      );
    }
    final group = ref
        .watch(deviceGroupsProvider)
        .where((g) => g.id == widget.groupId)
        .firstOrNull;
    if (group == null) return null;
    return (
      title: group.name,
      deviceIds: group.deviceIds,
      group: group,
      pending: false,
      failed: false,
    );
  }
}

/// The operation buttons, enabled by what the members' specs can actually do.
class _OpButtons extends StatelessWidget {
  final GroupMembers members;
  final bool running;
  final void Function(GroupOp op) onRun;
  final VoidCallback onBrightness;
  final VoidCallback onColor;
  final VoidCallback onCancel;

  const _OpButtons({
    required this.members,
    required this.running,
    required this.onRun,
    required this.onBrightness,
    required this.onColor,
    required this.onCancel,
  });

  int _supportCount(GroupOp op) =>
      members.ble.where((m) => m.specOps.contains(op)).length +
      members.network.where((m) => m.ops.contains(op)).length;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    // Only a BLE member's spec can be unknown-until-connect; a network
    // member's controls either resolved or they did not.
    final anySpecUnknown = members.ble.any((m) => m.spec == null);

    Widget opButton(GroupOp op, {VoidCallback? custom}) {
      // An op that works spec-less (battery, via the SIG service) is always
      // worth attempting — though only BLE members can, so it needs one. The
      // rest need at least one member whose spec resolves the verb — or a
      // member with no spec yet, whose row already promises "will match on
      // connect": the runner resolves it there and reports an honest
      // per-device skip if the match never comes.
      final supported = _supportCount(op);
      final enabled =
          (op.worksWithoutSpec && members.ble.isNotEmpty) ||
          supported > 0 ||
          anySpecUnknown;
      final count = op.worksWithoutSpec
          ? null
          : supported == members.length
          ? null
          : '$supported of ${members.length}';
      return Tooltip(
        message: switch ((enabled, count)) {
          (false, _) => 'No device in this group supports this',
          (true, null) => '',
          (true, final c) => 'Supported by $c devices',
        },
        child: FilledButton.tonalIcon(
          onPressed: !enabled || running ? null : custom ?? () => onRun(op),
          style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
          icon: Icon(op.icon, size: 20),
          label: Text(count == null ? op.label : '${op.label} · $count'),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            opButton(GroupOp.turnOn),
            opButton(GroupOp.turnOff),
            opButton(GroupOp.setBrightness, custom: onBrightness),
            opButton(GroupOp.setColor, custom: onColor),
            opButton(GroupOp.readBattery),
            opButton(GroupOp.readSensors),
            opButton(GroupOp.prideMode),
            if (running)
              OutlinedButton.icon(
                onPressed: onCancel,
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 48),
                  foregroundColor: scheme.error,
                ),
                icon: const Icon(Icons.stop_circle_outlined, size: 20),
                label: const Text('Cancel'),
              ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          'Bluetooth devices are handled one at a time — each connects, '
          'acts, and disconnects before the next. Wi-Fi devices run '
          'alongside, a few at once.',
          style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
        ),
      ],
    );
  }
}

/// A member's name as this screen shows it.
String _displayName(String name) => name.isNotEmpty ? name : 'Unknown device';

/// One member row: what this device can do before a run, live status during
/// one, and the outcome (or readings) after it.
class _MemberRow extends StatelessWidget {
  final GroupMember member;
  final GroupRunEvent? event;

  /// True while a run is underway and this member has no event yet.
  final bool queued;

  const _MemberRow({required this.member, this.event, this.queued = false});

  String _preRunSummary() {
    if (member.spec == null) return 'Kind unknown — will match on connect';
    final ops = member.specOps;
    if (ops.isEmpty) return 'No group operations in its spec';
    return [
      for (final op in GroupOp.values.where(ops.contains)) op.label,
    ].join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final current = event;
    final status =
        current?.status ?? (queued ? GroupDeviceStatus.queued : null);
    final category = DeviceCategory.parse(member.spec?.category);

    // Failure reasons live in the subtitle text and the glyph carries the
    // color, so the row reads calmly in every state.
    final subtitle = switch (status) {
      null || GroupDeviceStatus.queued => _preRunSummary(),
      GroupDeviceStatus.connecting => 'Connecting…',
      GroupDeviceStatus.discovering => 'Looking at its services…',
      GroupDeviceStatus.running => 'Working…',
      GroupDeviceStatus.ok =>
        current!.readings.isEmpty
            ? (current.detail ?? 'Done')
            : [
                for (final r in current.readings) '${r.label}: ${r.value}',
              ].join(' · '),
      GroupDeviceStatus.skipped => 'Skipped — ${current!.detail}',
      GroupDeviceStatus.failed => current!.detail ?? 'Failed',
    };

    return GroupTile(
      icon: category?.icon ?? unknownDeviceIcon,
      title: _displayName(member.title),
      subtitle: subtitle,
      onTap: null,
      trailing: _StatusGlyph(status: status),
    );
  }
}

/// One Wi-Fi member row — [_MemberRow]'s network sibling. Separate because
/// the pre-run story differs: there is no "will match on connect" (network
/// controls resolve before the run or not at all), and the icon comes from
/// the recorded category rather than a spec object.
class _NetworkMemberRow extends StatelessWidget {
  final NetworkGroupMember member;
  final GroupRunEvent? event;
  final bool queued;

  const _NetworkMemberRow({
    required this.member,
    this.event,
    this.queued = false,
  });

  String _preRunSummary() {
    if (member.specYaml == null) return 'No spec matched this device';
    final ops = member.ops;
    if (member.hubBlocked case final why?) return why;
    if (ops.isEmpty) return 'No group operations in its spec';
    return [
      if (member.hub != null) everyLightOnBridge,
      for (final op in GroupOp.values.where(ops.contains)) op.label,
    ].join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final current = event;
    final status =
        current?.status ?? (queued ? GroupDeviceStatus.queued : null);
    final category = DeviceCategory.parse(member.category);

    final subtitle = switch (status) {
      null || GroupDeviceStatus.queued => _preRunSummary(),
      GroupDeviceStatus.connecting ||
      GroupDeviceStatus.discovering ||
      GroupDeviceStatus.running => 'Working…',
      GroupDeviceStatus.ok => current!.detail ?? 'Done',
      GroupDeviceStatus.skipped => 'Skipped — ${current!.detail}',
      GroupDeviceStatus.failed => current!.detail ?? 'Failed',
    };

    return GroupTile(
      icon: category?.icon ?? Icons.router_outlined,
      title: _displayName(member.title),
      subtitle: subtitle,
      onTap: null,
      trailing: _StatusGlyph(status: status),
    );
  }
}

class _StatusGlyph extends StatelessWidget {
  final GroupDeviceStatus? status;

  const _StatusGlyph({required this.status});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return switch (status) {
      null => const SizedBox(width: 24),
      GroupDeviceStatus.queued => Icon(
        Icons.schedule,
        size: 20,
        color: scheme.onSurfaceVariant,
      ),
      GroupDeviceStatus.connecting ||
      GroupDeviceStatus.discovering ||
      GroupDeviceStatus.running => const SizedBox(
        width: 20,
        height: 20,
        child: CircularProgressIndicator(strokeWidth: 2.4),
      ),
      GroupDeviceStatus.ok => Icon(
        Icons.check_circle,
        size: 22,
        color: scheme.secondary,
      ),
      GroupDeviceStatus.skipped => Icon(
        Icons.block,
        size: 20,
        color: scheme.onSurfaceVariant,
      ),
      GroupDeviceStatus.failed => Icon(
        Icons.error_outline,
        size: 22,
        color: scheme.error,
      ),
    };
  }
}

/// The guess or member-resolution pass failed outright. Distinct from
/// [_EmptyMembers] because the two ask different things of the user: waiting
/// asks patience, failure offers a retry — the providers behind this screen
/// only re-run when explicitly refreshed.
class _ResolveError extends StatelessWidget {
  final VoidCallback onRetry;

  const _ResolveError({required this.onRetry});

  @override
  Widget build(BuildContext context) => EmptyState(
    body: 'Could not work out the members of this group.',
    action: OutlinedButton.icon(
      onPressed: onRetry,
      icon: const Icon(Icons.refresh),
      label: const Text('Try again'),
    ),
  );
}

class _EmptyMembers extends StatelessWidget {
  final bool waiting;

  const _EmptyMembers({required this.waiting});

  @override
  Widget build(BuildContext context) {
    if (waiting) return const Center(child: CircularProgressIndicator());
    return const EmptyState(
      body:
          'No devices in this group. Its members may have been forgotten '
          'from the Saved tab.',
    );
  }
}
