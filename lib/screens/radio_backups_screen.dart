// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';

import 'package:file_selector/file_selector.dart' show XTypeGroup;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/value_format.dart';
import '../models/radio_profile.dart';
import '../providers/channel_plan_provider.dart';
import '../providers/radio_backup_provider.dart';
import '../providers/radio_programmer_provider.dart';
import '../services/codeplug_backup_store.dart';
import '../services/file_pick.dart';
import '../services/radio_programmer.dart';
import '../widgets/share_backup_button.dart';
import '../widgets/snack.dart';
import 'channel_plan_screen.dart';

/// The copies read off radios, to look into without the radio: any of them,
/// or one in a file, opens as a channel plan. Putting one back is for the
/// radio's own screen, which knows which radio that is.
class RadioBackupsScreen extends ConsumerStatefulWidget {
  const RadioBackupsScreen({super.key});

  @override
  ConsumerState<RadioBackupsScreen> createState() => _RadioBackupsScreenState();
}

class _RadioBackupsScreenState extends ConsumerState<RadioBackupsScreen> {
  late final Future<List<CodeplugBackup>> _backups = ref
      .read(codeplugBackupStoreProvider)
      .list();

  /// One at a time, so that two taps do not make two plans.
  bool _busy = false;

  Future<void> _run(Future<void> Function() open) async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    try {
      await open();
    } on Object catch (e) {
      messenger.sayError(
        e,
        context: 'open radio backup',
        fallback: 'Could not read that backup.',
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openSaved(CodeplugBackup backup, RadioProfile tagged) async {
    final codeplug = await ref.read(codeplugBackupStoreProvider).load(backup);
    if (!mounted) return;
    final profile = await radioOfImage(
      codeplug.image,
      tagged,
      ref.read(backupFirmwareCheckProvider),
    );
    if (!mounted) return;
    await _makePlan(
      codeplug,
      profile,
      name: '${profile.displayName} ${localDateAndTime(backup.takenAt)}',
    );
  }

  Future<void> _openFile() async {
    final messenger = ScaffoldMessenger.of(context);
    final file = await ref.read(filePickProvider)(
      const XTypeGroup(
        label: 'Radio backups',
        extensions: ['bin'],
        mimeTypes: ['application/octet-stream'],
        uniformTypeIdentifiers: ['public.data'],
      ),
    );
    if (file == null || !mounted) return;
    final known = parseBackupName(file.name);
    final profile = await showDialog<RadioProfile>(
      context: context,
      builder: (_) => _WhichRadio(suggested: radioProfileById(known?.modelId)),
    );
    if (profile == null || !mounted) return;
    if (!await ref.read(imageSizeCheckProvider)(profile, file.bytes.length)) {
      return messenger.say(
        'That file is not the size of a ${profile.displayName} backup, so it '
        'was not opened. Choose the model it was read from.',
      );
    }
    if (!mounted) return;
    if (profile.programmingFamily == ProgrammingFamily.serialUv5r &&
        !await ref.read(backupFirmwareCheckProvider)(profile.id, file.bytes)) {
      return messenger.say(
        'That file does not say it is from a ${profile.displayName}, so it '
        'was not opened. Choose the model it was read from.',
      );
    }
    if (!mounted) return;
    await _makePlan(
      RadioCodeplug(
        modelId: profile.id,
        image: file.bytes,
        readAt: known?.takenAt ?? DateTime.now(),
      ),
      profile,
      name: file.name.replaceFirst(RegExp(r'\.bin$', caseSensitive: false), ''),
    );
  }

  Future<void> _makePlan(
    RadioCodeplug codeplug,
    RadioProfile profile, {
    required String name,
  }) async {
    final messenger = ScaffoldMessenger.of(context);
    final (:plan, :message) = await planFromCodeplug(
      decoder: ref.read(codeplugDecoderProvider),
      plans: ref.read(channelPlansProvider.notifier),
      codeplug: codeplug,
      profile: profile,
      name: name,
      source: 'This backup',
    );
    messenger.say(message);
    if (plan == null || !mounted) return;
    unawaited(
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => ChannelPlanScreen(planId: plan.id),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final canShare = ref.watch(hasShareSheetProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Radio backups')),
      body: SafeArea(
        child: FutureBuilder(
          future: _backups,
          builder: (context, snapshot) => ListView(
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 16, 16, 8),
                child: Text(
                  'One is saved every time the app reads or writes a radio. '
                  "To put one back on a radio, open that radio's own screen.",
                ),
              ),
              ListTile(
                leading: const Icon(Icons.file_open_outlined),
                title: const Text('Open a backup file'),
                subtitle: const Text(
                  'This makes a plan. It is not added to the backups you can '
                  'restore.',
                ),
                enabled: !_busy,
                onTap: () => unawaited(_run(_openFile)),
              ),
              const Divider(),
              if (snapshot.connectionState != ConnectionState.done)
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (snapshot.data?.isEmpty ?? true)
                const Padding(
                  padding: EdgeInsets.all(16),
                  child: Text('No backups on this device yet.'),
                ),
              for (final backup in snapshot.data ?? const <CodeplugBackup>[])
                _row(backup, canShare: canShare),
            ],
          ),
        ),
      ),
    );
  }

  Widget _row(CodeplugBackup backup, {required bool canShare}) {
    final profile = radioProfileById(backup.modelId);
    return ListTile(
      leading: const Icon(Icons.history),
      title: Text(profile?.displayName ?? 'Unknown radio (${backup.modelId})'),
      subtitle: Text(
        canShare
            ? localDateAndTime(backup.takenAt)
            // The way to it where there is nothing to share it with.
            : '${localDateAndTime(backup.takenAt)}\n${backup.file.path}',
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (profile != null)
            IconButton(
              tooltip: 'Open as a new plan',
              icon: const Icon(Icons.playlist_add),
              onPressed: _busy
                  ? null
                  : () => unawaited(_run(() => _openSaved(backup, profile))),
            ),
          if (canShare) ShareBackupButton(backup),
        ],
      ),
    );
  }
}

/// Which radio a backup file was read from: the file does not say so in a way
/// every model can be told by.
class _WhichRadio extends StatefulWidget {
  final RadioProfile? suggested;

  const _WhichRadio({required this.suggested});

  @override
  State<_WhichRadio> createState() => _WhichRadioState();
}

class _WhichRadioState extends State<_WhichRadio> {
  late RadioProfile? _chosen = widget.suggested;

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: const Text('Which radio is it from?'),
    content: DropdownButtonFormField<RadioProfile>(
      initialValue: _chosen,
      isExpanded: true,
      decoration: const InputDecoration(
        labelText: 'Radio',
        border: OutlineInputBorder(),
      ),
      items: [
        for (final profile in radioProfiles)
          if (profile.isProgrammable || profile == widget.suggested)
            DropdownMenuItem(value: profile, child: Text(profile.displayName)),
      ],
      onChanged: (profile) => setState(() => _chosen = profile),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: _chosen == null
            ? null
            : () => Navigator.of(context).pop(_chosen),
        child: const Text('Open'),
      ),
    ],
  );
}
