// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// Bringing a CHIRP CSV in as a channel plan, or into one.
import 'dart:convert';

import 'package:file_selector/file_selector.dart' show XTypeGroup;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/channel_plan.dart';
import '../models/radio_channel.dart';
import '../models/radio_profile.dart';
import '../providers/channel_plan_provider.dart';
import '../services/chirp_csv.dart';
import '../services/file_pick.dart';
import '../widgets/confirm_dialog.dart';
import '../widgets/snack.dart';
import 'channel_plan_screen.dart' show channelRangeProblem;

const _csvFiles = XTypeGroup(
  label: 'CSV files',
  extensions: ['csv'],
  mimeTypes: ['text/csv', 'text/comma-separated-values'],
  uniformTypeIdentifiers: ['public.comma-separated-values-text'],
);

/// Ask for a CHIRP CSV and add its channels to [into], or to a new plan for
/// [profile] named after the file. Says what came of it, and returns the plan
/// it made, if it made one. Nothing goes to a radio.
Future<ChannelPlan?> importChirpCsv(
  BuildContext context,
  WidgetRef ref, {
  required RadioProfile profile,
  ChannelPlan? into,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final plans = ref.read(channelPlansProvider.notifier);
  try {
    final file = await ref.read(filePickProvider)(_csvFiles);
    if (file == null) return null;
    final (:channels, :skipped) = decodeChirpCsv(
      utf8.decode(file.bytes, allowMalformed: true),
    );
    var replace = false;
    if (channels.isNotEmpty && into != null && !into.isEmpty) {
      if (!context.mounted) return null;
      final answer = await _askReplace(context, into);
      if (answer == null) return null;
      replace = answer;
    }

    ChannelPlan? made;
    final had = replace ? 0 : into?.length ?? 0;
    final room = profile.channelCapacity - had;
    final added = channels.take(room < 0 ? 0 : room).toList();
    if (added.isNotEmpty) {
      if (into == null) {
        made = await plans.create(
          name: file.name.replaceFirst(
            RegExp(r'\.csv$', caseSensitive: false),
            '',
          ),
          radioProfileId: profile.id,
          channels: [for (final c in added) clampChannelName(c, profile)],
        );
      } else if (replace) {
        await plans.replaceChannels(into.id, added, profile: profile);
      } else {
        await plans.appendChannels(into.id, added, profile: profile);
      }
    }
    if (!context.mounted) return made;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => _ImportReport(
        profile: profile,
        firstSlot: profile.firstPlanSlot + had,
        added: added,
        leftOver: channels.length - added.length,
        skipped: skipped,
      ),
    );
    return made;
  } on Object catch (e) {
    messenger.sayError(
      e,
      context: 'import CHIRP CSV',
      fallback: 'Could not import this file.',
    );
    return null;
  }
}

/// Whether the file's channels take the place of the ones in [plan]. Null
/// when the import is called off.
Future<bool?> _askReplace(BuildContext context, ChannelPlan plan) async {
  final replace = await showDialog<bool>(
    context: context,
    builder: (context) => SimpleDialog(
      title: Text('Import into "${plan.name}"'),
      children: [
        SimpleDialogOption(
          onPressed: () => Navigator.of(context).pop(false),
          child: const ListTile(title: Text('Add to the end')),
        ),
        SimpleDialogOption(
          onPressed: () => Navigator.of(context).pop(true),
          child: const ListTile(title: Text('Replace the channels')),
        ),
      ],
    ),
  );
  if (replace != true || !context.mounted) return replace;
  final confirmed = await confirmAction(
    context,
    title: 'Replace every channel?',
    message:
        'The channels in "${plan.name}" now are removed. This cannot be '
        'undone. Nothing on a radio changes.',
    confirmLabel: 'Replace',
  );
  return confirmed ? true : null;
}

class _ImportReport extends StatelessWidget {
  final RadioProfile profile;
  final int firstSlot;
  final List<RadioChannel> added;

  /// How many the radio has no room for.
  final int leftOver;
  final List<(int, String)> skipped;

  const _ImportReport({
    required this.profile,
    required this.firstSlot,
    required this.added,
    required this.leftOver,
    required this.skipped,
  });

  static String _channels(int count) =>
      '$count ${count == 1 ? 'channel' : 'channels'}';

  @override
  Widget build(BuildContext context) {
    final heading = Theme.of(context).textTheme.titleMedium;
    final unusable = [
      for (final (i, channel) in added.indexed)
        if (channelRangeProblem(
              profile,
              rxFreqHz: channel.rxFreqHz,
              txFreqHz: channel.txFreqHz,
              rxOnly: channel.rxOnly,
            )
            case final problem?)
          'Channel ${firstSlot + i}'
              '${channel.name.isEmpty ? '' : ' (${channel.name})'}: $problem',
    ];
    return ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
      children: [
        Text(
          added.isEmpty
              ? 'No channels were imported'
              : 'Imported ${_channels(added.length)}',
          style: Theme.of(context).textTheme.titleLarge,
        ),
        if (added.isNotEmpty) ...[
          const SizedBox(height: 8),
          const Text(
            'Power is not read from the file: every channel is set to high.',
          ),
        ],
        if (leftOver > 0) ...[
          const SizedBox(height: 16),
          Text(
            '${_channels(leftOver)} did not fit: ${profile.displayName} holds '
            '${profile.channelCapacity}.',
          ),
        ],
        if (unusable.isNotEmpty) ...[
          const SizedBox(height: 16),
          Text('Change these before writing them', style: heading),
          for (final line in unusable) ...[
            const SizedBox(height: 8),
            Text(line),
          ],
        ],
        if (skipped.isNotEmpty) ...[
          const SizedBox(height: 16),
          Text('Rows left out', style: heading),
          for (final (row, reason) in skipped) ...[
            const SizedBox(height: 8),
            Text('Row $row: $reason.'),
          ],
        ],
        const SizedBox(height: 16),
        Align(
          alignment: Alignment.centerRight,
          child: FilledButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('OK'),
          ),
        ),
      ],
    );
  }
}
