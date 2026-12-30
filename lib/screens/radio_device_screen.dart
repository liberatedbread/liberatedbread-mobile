// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// One radio: which one, and everything the app can do with it.

import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/error_text.dart';
import '../core/frequency.dart';
import '../core/log.dart';
import '../models/channel_plan.dart';
import '../models/radio_band_limits.dart';
import '../models/radio_profile.dart';
import '../models/radio_target.dart';
import '../providers/channel_plan_provider.dart';
import '../providers/file_share_provider.dart';
import '../providers/radio_profile_provider.dart';
import '../providers/radio_programmer_provider.dart';
import '../providers/saved_radio_provider.dart';
import '../providers/svc_report_provider.dart';
import '../services/baofeng_ble_programmer.dart' show RadioWritePreflight;
import '../services/codeplug_backup_store.dart';
import '../services/radio_programmer.dart';
import '../src/rust/api/radio_api.dart' as rust;
import '../widgets/ad_banner_bar.dart';
import '../widgets/confirm_dialog.dart';
import '../widgets/device_failure.dart';
import '../widgets/tx_unlock_dialog.dart';
import '../widgets/unexpected_services_banner.dart';
import 'channel_plan_screen.dart';

/// What forgetting a saved radio costs, asked the same way from this
/// screen and from Saved devices so the two cannot drift. A radio is saved
/// again only when a session with it completes, not when it is opened.
const forgetRadioConsequence =
    'It comes off this list, and which model it is goes with it. Reach it '
    'again from Nearby or over its cable and check it answers to bring it '
    'back. Its backups stay.';

/// Whether a live radio reporting the firmware in [image] may be programmed
/// as [modelId]: false when the firmware string names another model.
typedef BackupFirmwareCheck =
    Future<bool> Function(String modelId, Uint8List image);

/// The firmware check [RadioDeviceScreen] uses to find backups saved under
/// a model the image turned out not to be. Overridden in widget tests,
/// whose fake-async zone never completes a native call.
final backupFirmwareCheckProvider = Provider<BackupFirmwareCheck>(
  (ref) => (modelId, image) async {
    try {
      final firmware = await rust.uv5RFirmware(image: image);
      await rust.uv5RCheckFirmware(modelId: modelId, firmware: firmware);
      return true;
    } catch (_) {
      return false;
    }
  },
);

/// A radio, opened from the Nearby list, Saved devices or the USB tab.
///
/// The Radio tab is where plans are made; this is where a particular radio
/// is dealt with: checking it answers, putting a plan on it, reading what is
/// on it, putting a backup back — and, for a radio that stores its own
/// transmit limits, widening them and putting them back.
class RadioDeviceScreen extends ConsumerStatefulWidget {
  final RadioTarget target;

  /// The model to open on — a saved record's, or what the advertised name
  /// suggests. Used only if it programs over [target]'s transport.
  final RadioProfile? initialProfile;

  /// The plan this radio was opened to take, from a plan's "Program radio":
  /// offered at the top, ready to write.
  final String? planId;

  const RadioDeviceScreen({
    super.key,
    required this.target,
    this.initialProfile,
    this.planId,
  });

  @override
  ConsumerState<RadioDeviceScreen> createState() => _RadioDeviceScreenState();
}

/// Whose transmit limits a restored radio is to have.
enum _Whose { radios, copys }

/// A restore with its transmit limits settled.
typedef _RestoredLimits = ({
  /// What to write: the copy, holding the limits decided on.
  RadioCodeplug write,

  /// Whether the owner had to be asked.
  bool asked,

  /// What to say of its limits once written, when there is anything to.
  String? said,
});

class _RadioDeviceScreenState extends ConsumerState<RadioDeviceScreen> {
  RadioProfile? _profile;

  /// Set while a session is running; nothing else may start one.
  RadioProgressEvent? _progress;
  String? _error;
  String? _outcome;

  /// A plan the last read produced, offered as a shortcut.
  String? _readPlanId;

  /// The backup saved just before the write now going out, while it is
  /// going out. A link that drops part way through a write leaves the radio
  /// holding some new blocks and some old; the error alone ("stopped
  /// responding… try again") never said so, nor which copy puts it back.
  CodeplugBackup? _writingOver;

  bool get _busy => _progress != null;

  RadioTarget get _target => widget.target;

  @override
  void initState() {
    super.initState();
    _profile = _pickInitialProfile();
  }

  /// The first of: what this radio was last used as, what the caller
  /// suggested, and the Radio tab's radio — that can actually be programmed
  /// over this link. Falls back to the first model that can.
  ///
  /// The saved model comes first because the callers' suggestions are
  /// weaker: the scan list passes a guess from the advert name, and a
  /// channel plan passes the model the plan was made for. Ranked above the
  /// user's own choice, a UV-32 reopened as a Mini failed identify, and a
  /// session that completed rewrote the saved model with the guess.
  RadioProfile? _pickInitialProfile() {
    final candidates = profilesProgrammableOver(_target.transport);
    final saved = ref.read(savedRadiosProvider.notifier).savedRadioFor(_target);
    final preferences = [
      radioProfileById(saved?.radioProfileId),
      widget.initialProfile,
      ref.read(selectedRadioProfileProvider).valueOrNull,
    ];
    for (final profile in preferences) {
      if (profile != null && candidates.contains(profile)) return profile;
    }
    return candidates.firstOrNull;
  }

  @override
  Widget build(BuildContext context) {
    final saved = ref
        .watch(savedRadiosProvider)
        .any((r) => r.transport == _target.transport && r.id == _target.id);
    final profile = _profile;

    // Leaving mid-session would not stop it — the session finishes behind
    // the popped route — but it would hide a write that is still going, and
    // the one thing worse than a radio cut off mid-write is one somebody
    // unplugs because the screen said nothing was happening.
    return PopScope(
      canPop: !_busy,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Wait for the radio to finish — leaving now would '
              'hide a session that is still running.',
            ),
          ),
        );
      },
      child: Scaffold(
        // Not while a session runs: a tap on it leaves the app mid-write.
        bottomNavigationBar: _busy ? null : const DeviceAdBannerBar(),
        appBar: AppBar(
          title: Text(_target.displayName),
          actions: [
            if (saved)
              IconButton(
                tooltip: 'Forget this radio',
                icon: const Icon(Icons.delete_outline),
                onPressed: _busy ? null : _forget,
              ),
          ],
        ),
        body: SafeArea(
          child: ControlsWithNotice(
            notice: _status(),
            controls: ListView(
              padding: const EdgeInsets.only(bottom: 32),
              children: [
                _Header(target: _target, saved: saved),
                if (profile != null)
                  UnexpectedServicesBanner(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                    report: buildRadioSvcReport(
                      profile: profile,
                      link: _target.transport,
                      responses: ref.watch(
                        responseAnomaliesProvider.select(
                          (all) =>
                              all[radioAnomalyKey(_target, profile)] ??
                              const <RadioDiagnostic>[],
                        ),
                      ),
                    ),
                  ),
                const Divider(height: 24),
                if (profile == null)
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(
                      'This build cannot program a radio '
                      '${_target.transport.overPhrase} yet. Channel '
                      'plans can still be exported for CHIRP from the Radio '
                      'tab.',
                    ),
                  )
                else
                  ..._actions(profile),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// How the session under way is going, or how the last one went.
  Widget? _status() {
    if (_progress case final RadioProgressEvent event) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(event.message),
            const SizedBox(height: 8),
            LinearProgressIndicator(value: event.progress),
          ],
        ),
      );
    }
    if (_error case final String error) {
      return ListTile(
        contentPadding: EdgeInsets.zero,
        leading: Icon(
          Icons.error_outline,
          color: Theme.of(context).colorScheme.error,
        ),
        title: Text(error),
      );
    }
    if (_outcome case final String outcome) {
      return ListTile(
        contentPadding: EdgeInsets.zero,
        leading: const Icon(Icons.check_circle_outline),
        title: Text(outcome),
        trailing: _readPlanId == null
            ? null
            : TextButton(
                onPressed: _openReadPlan,
                child: const Text('Open plan'),
              ),
      );
    }
    return null;
  }

  List<Widget> _actions(RadioProfile profile) {
    final tabProfile = ref.watch(selectedRadioProfileProvider).valueOrNull;
    final pending = ref
        .watch(channelPlansProvider)
        .where((plan) => plan.id == widget.planId)
        .firstOrNull;
    return [
      if (pending != null) ...[
        ListTile(
          leading: const Icon(Icons.upload_outlined),
          title: Text('Write "${pending.name}"'),
          subtitle: Text(
            '${pending.length} '
            '${pending.length == 1 ? 'channel' : 'channels'}. Backs the radio '
            'up first.',
          ),
          trailing: FilledButton(
            onPressed: _busy ? null : () => _write(profile, pending),
            child: const Text('Write'),
          ),
        ),
        const Divider(height: 24),
      ],
      ListTile(
        leading: const Icon(Icons.radio_outlined),
        title: const Text('Radio model'),
        subtitle: Text(profile.displayName),
        trailing: const Icon(Icons.arrow_drop_down),
        enabled: !_busy,
        onTap: _pickModel,
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
        child: Text(
          _target.transport == RadioTransport.usb
              ? 'Pick the model printed on the radio. Checking it answers '
                    'shows the firmware it reports.'
              : 'Pick the model printed on the radio. It cannot be asked: '
                    'these radios answer to one programming request between '
                    'them.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ),
      if (tabProfile != null && tabProfile != profile)
        ListTile(
          leading: const Icon(Icons.push_pin_outlined),
          title: const Text('Use for suggestions and new plans'),
          subtitle: Text('The Radio tab is set to ${tabProfile.displayName}.'),
          enabled: !_busy,
          onTap: () =>
              ref.read(selectedRadioProfileProvider.notifier).select(profile),
        ),
      if (profile.programmerSupport == ProgrammerSupport.unverified)
        const ListTile(
          leading: Icon(Icons.info_outline),
          title: Text('Not yet confirmed on this model'),
          subtitle: Text(
            'Programming this model has not been checked on a '
            'real radio. Every write keeps a backup first — that is the '
            'thing to rely on.',
          ),
        ),
      const Divider(height: 24),
      ListTile(
        leading: const Icon(Icons.wifi_tethering_outlined),
        title: const Text('Check it answers'),
        subtitle: const Text(
          'Connects and asks the radio to start a '
          'programming session. Nothing on it changes.',
        ),
        enabled: !_busy,
        onTap: () => _identify(profile),
      ),
      ListTile(
        leading: const Icon(Icons.upload_outlined),
        title: const Text('Write a channel plan'),
        subtitle: const Text(
          'Backs the radio up first, then replaces its '
          'memory channels with a plan.',
        ),
        enabled: !_busy,
        onTap: () => _writePlan(profile),
      ),
      ListTile(
        leading: const Icon(Icons.download_outlined),
        title: const Text('Read its channels into a new plan'),
        subtitle: const Text(
          'Nothing on the radio changes. The copy it '
          'reads is kept as a backup too.',
        ),
        enabled: !_busy,
        onTap: () => _readIntoPlan(profile),
      ),
      ListTile(
        leading: const Icon(Icons.restore_outlined),
        title: const Text('Restore a backup'),
        subtitle: Text(
          'Puts back a copy saved from a '
          '${profile.displayName}.',
        ),
        enabled: !_busy,
        onTap: () => _restore(profile),
      ),
      ..._transmitLimits(profile),
    ];
  }

  /// What can be done with the transmit limits [profile] stores, where it
  /// stores any and this link can set them.
  List<Widget> _transmitLimits(RadioProfile profile) {
    // The profile first: a radio with no limits to set never needs its
    // programmer built just to be asked.
    final widened = RadioBandLimits.widenedFor(profile);
    if (widened == null) return const [];
    final programmer = ref.watch(
      radioProgrammerForTransportProvider(_target.transport),
    );
    if (_limitsDriver(programmer, profile) == null) return const [];
    final recorded = ref.watch(originalBandLimitsProvider).valueOrNull;
    final kept = OriginalBandLimitsNotifier.lookup(
      recorded ?? const {},
      profile,
    );
    return [
      const Divider(height: 24),
      ListTile(
        leading: const Icon(Icons.lock_open_outlined),
        title: const Text('Widen its transmit limits'),
        subtitle: Text(
          [
            'To ${widened.label}. Backs the radio up first, and never '
                'narrows one that is already wider.',
            if (!profile.txUnlock.verified)
              'Not yet confirmed on a real radio. What it had is kept, to put '
                  'back.',
          ].join(' '),
        ),
        enabled: !_busy,
        onTap: () => _widen(profile, widened),
      ),
      if (kept.isNotEmpty)
        ListTile(
          leading: const Icon(Icons.lock_outline),
          title: const Text('Put back its original transmit limits'),
          subtitle: Text(
            kept.length == 1
                ? '${kept.single.limits.label}: '
                      '${whoseOriginalLimits(kept.single, profile)}, read '
                      '${_when(kept.single.readAt)}.'
                : '${kept.length} different sets are kept. You choose which '
                      'was this radio\'s.',
          ),
          enabled: !_busy,
          onTap: () => _putBack(profile, widened, kept),
        ),
    ];
  }

  /// [programmer] as what sets [profile]'s transmit limits, or null where
  /// the model stores none or this link cannot set them.
  static BandLimitProgrammer? _limitsDriver(
    RadioProgrammer programmer,
    RadioProfile profile,
  ) =>
      programmer is BandLimitProgrammer &&
          profile.txUnlock.supported &&
          programmer.supports(profile)
      ? programmer
      : null;

  // -------------------------------------------------------------------------
  // Actions
  // -------------------------------------------------------------------------

  Future<void> _pickModel() async {
    final savedRadios = ref.read(savedRadiosProvider.notifier);
    final candidates = profilesProgrammableOver(_target.transport);
    final chosen = await showModalBottomSheet<RadioProfile>(
      context: context,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final candidate in candidates)
              ListTile(
                leading: Icon(
                  candidate == _profile
                      ? Icons.radio_button_checked
                      : Icons.radio_button_unchecked,
                ),
                title: Text(candidate.displayName),
                onTap: () => Navigator.of(context).pop(candidate),
              ),
          ],
        ),
      ),
    );
    if (chosen == null || !mounted) return;
    setState(() => _profile = chosen);
    // Remembered only for a radio already saved. Choosing a model is not
    // talking to the radio, and saving is for radios that have answered.
    if (savedRadios.contains(_target)) {
      await _rememberQuietly(
        savedRadios,
        seenAt: savedRadios.savedRadioFor(_target)!.lastSeen,
        radioProfileId: chosen.id,
      );
    }
  }

  Future<void> _identify(RadioProfile profile) => _session(
    profile,
    start: 'Asking the radio to answer…',
    body: (programmer) async {
      final identity = await programmer.identify(
        deviceId: _target.id,
        profile: profile,
      );
      return identity.summary;
    },
  );

  Future<void> _writePlan(RadioProfile profile) async {
    final messenger = ScaffoldMessenger.of(context);
    final plans = ref.read(channelPlansProvider);
    if (plans.isEmpty) {
      messenger.showSnackBar(
        const SnackBar(
          content: Text(
            'No channel plans yet. Make one on the Radio tab, or '
            'read this radio\'s channels into one.',
          ),
        ),
      );
      return;
    }
    final plan = await showModalBottomSheet<ChannelPlan>(
      context: context,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final plan in plans)
              ListTile(
                leading: const Icon(Icons.list_alt_outlined),
                title: Text(plan.name),
                // A plan made for a bigger radio cannot go on this one;
                // _write refuses it too, for the pending-plan button.
                enabled: plan.length <= profile.channelCapacity,
                subtitle: Text(
                  [
                    '${plan.length} '
                        '${plan.length == 1 ? 'channel' : 'channels'}',
                    if (plan.length > profile.channelCapacity)
                      'this radio holds ${profile.channelCapacity}',
                    if (plan.radioProfileId != profile.id)
                      'made for '
                          '${radioProfileById(plan.radioProfileId)?.displayName ?? 'another radio'}',
                  ].join(' · '),
                ),
                onTap: () => Navigator.of(context).pop(plan),
              ),
          ],
        ),
      ),
    );
    if (plan == null || !mounted) return;
    await _write(profile, plan);
  }

  /// Read, back up, then write [plan] — the backup on disk before a single
  /// byte goes back, which is the whole point.
  Future<void> _write(RadioProfile profile, ChannelPlan plan) async {
    // A plan made for a bigger radio used to be read, backed up and only
    // then refused by the encoder, surfacing as "The radio did not finish."
    // Refuse it before anything touches the radio, naming both numbers.
    if (plan.length > profile.channelCapacity) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '"${plan.name}" has ${plan.length} channels; a '
            '${profile.displayName} holds ${profile.channelCapacity}. '
            'Nothing was read or written.',
          ),
        ),
      );
      return;
    }
    // Likewise a channel this radio cannot tune: typed before the editor
    // checked, or made for another model. Out of the encoder's range, or
    // finer than the 10 Hz it stores, it was refused only after the read and
    // backup ("The radio did not finish."); in range but off-band it was
    // written as a channel the radio can't use.
    for (final (index, channel) in plan.channels.indexed) {
      final problem = channelRangeProblem(
        profile,
        rxFreqHz: channel.rxFreqHz,
        txFreqHz: channel.txFreqHz,
        rxOnly: channel.rxOnly,
      );
      if (problem == null) continue;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Channel ${index + 1} of "${plan.name}" (${channel.name}): '
            '$problem Nothing was read or written.',
          ),
        ),
      );
      return;
    }
    if (await _refusesWrite(profile) || !mounted) return;
    if (!await _confirmTransmitOutsideFactory(profile, plan) || !mounted) {
      return;
    }
    final confirmed = await confirmAction(
      context,
      title: 'Write to ${_target.displayName}?',
      message:
          '${_replacesText(profile)} with the ${plan.length} in '
          '"${plan.name}". ${_leftAloneText(profile)}\n\n'
          'A copy of what is on the radio now is saved first; "Restore a '
          'backup" puts it back.',
      confirmLabel: 'Write',
    );
    if (!confirmed || !mounted) return;
    final backups = ref.read(codeplugBackupStoreProvider);
    await _session(
      profile,
      start: 'Starting…',
      body: (programmer) async {
        final (base, backup) = await _readAndSave(programmer, profile, backups);
        await _writeOver(
          base,
          backup,
          programmer.writeChannels(
            deviceId: _target.id,
            profile: profile,
            base: base,
            channels: plan.channels,
          ),
        );
        return [
          // Not "written": a radio that held these already is sent nothing.
          'The radio now holds the '
              '${plan.length == 1 ? 'channel' : '${plan.length} channels'} '
              'from "${plan.name}".',
          if (base.hasNoSettings)
            _savedWithoutSettings
          else
            'What was on it before is saved as ${backup.displayName}.',
        ].join(' ');
      },
    );
  }

  /// Whether [plan] may be written as it is: true when every channel
  /// transmits inside [profile]'s factory ranges, or the owner has said
  /// yes to those that do not, named. No is the default: a tap outside, a
  /// back gesture or "No" writes nothing.
  Future<bool> _confirmTransmitOutsideFactory(
    RadioProfile profile,
    ChannelPlan plan,
  ) async {
    final outside = channelsTransmittingOutsideFactoryRange(
      profile,
      plan.channels,
    );
    if (outside.isEmpty) return true;
    const shown = 10;
    final names = [
      for (final (number, channel) in outside.take(shown))
        '$number. ${channel.name.isEmpty ? '(no name)' : channel.name}: '
            'transmits on ${formatHzAsMegahertz(channel.txFreqHz)} MHz',
      if (outside.length > shown) '…and ${outside.length - shown} more',
    ].join('\n');
    final one = outside.length == 1;
    return confirmAction(
      context,
      title: 'Transmit outside the factory range?',
      message:
          '${one ? 'This channel transmits' : 'These ${outside.length} '
                    'channels transmit'} outside what a '
          '${profile.displayName} transmits on as it left the factory '
          '(${profile.factoryTxRanges.join(', ')}):\n\n$names\n\n'
          'Transmitting there may not be lawful for you, and a radio '
          'whose limits were opened will do it. Make '
          '${one ? 'it' : 'them'} receive-only in the plan, or write anyway.',
      confirmLabel: 'Write anyway',
      cancelLabel: 'No',
      warning: Theme.of(context).colorScheme.error,
      dangerous: true,
    );
  }

  Future<void> _readIntoPlan(RadioProfile profile) {
    final backups = ref.read(codeplugBackupStoreProvider);
    final plans = ref.read(channelPlansProvider.notifier);
    final decoder = ref.read(codeplugDecoderProvider);
    return _session(
      profile,
      start: 'Reading the radio…',
      body: (programmer) async {
        final (codeplug, _) = await _readAndSave(programmer, profile, backups);
        final decoded = await decoder.decode(codeplug, profile);
        final fixed = profile.fixedChannels;
        if (decoded.channels.isEmpty) {
          return [
            'This radio has no channels programmed',
            if (fixed > 0) ' past its own fixed $fixed',
            ', so no plan was made. What it does hold was saved as a backup.',
          ].join();
        }
        final plan = await plans.create(
          name: 'From ${_target.displayName}',
          radioProfileId: profile.id,
        );
        await plans.replaceChannels(
          plan.id,
          decoded.channels,
          profile: profile,
        );
        _readPlanId = plan.id;
        final n = decoded.channels.length;
        return [
          '$n ${n == 1 ? 'channel' : 'channels'} read into "${plan.name}".',
          if (fixed > 0)
            'Channels 1-$fixed are the radio\'s own fixed channels: they are '
                'left out of the plan, and a write leaves them as they are.',
          if (decoded.hadGaps)
            'The radio had empty slots between channels. A plan numbers '
                'its channels from ${profile.firstPlanSlot}, so those gaps '
                'were closed up — writing '
                'this plan back would move the channels after them.',
        ].join(' ');
      },
    );
  }

  /// Which memory channels a plan write replaces on [profile]: all of them,
  /// or those after its fixed ones.
  static String _replacesText(RadioProfile profile) {
    final fixed = profile.fixedChannels;
    if (fixed == 0) {
      return 'This replaces the ${profile.channelCapacity} memory channels on '
          'the radio';
    }
    return 'This replaces memory channels ${profile.firstPlanSlot}-'
        '${fixed + profile.channelCapacity} on the radio';
  }

  /// What a plan write leaves on [profile]'s radio.
  static String _leftAloneText(RadioProfile profile) {
    final fixed = profile.fixedChannels;
    if (fixed == 0) return 'Its other settings are left alone.';
    return 'Channels 1-$fixed, its own fixed '
        '${profile.gmrsLocked ? 'GMRS ' : ''}channels, and its other '
        'settings are left alone.';
  }

  /// Whether this link's programmer will refuse to write [profile], saying
  /// why when it will. Asked before the confirmation, the read and the
  /// backup: a UV-32 over Bluetooth used to be connected to, woken and read
  /// in full, and only then refused by the write it could never do.
  Future<bool> _refusesWrite(RadioProfile profile) async {
    final programmer = ref.read(
      radioProgrammerForTransportProvider(_target.transport),
    );
    if (programmer is! RadioWritePreflight) return false;
    try {
      await (programmer as RadioWritePreflight).checkCanWrite(profile);
      return false;
    } catch (error) {
      final text = friendlyErrorText(
        error,
        fallback: 'This app cannot write that radio. Nothing was changed.',
        context: 'radio write check',
      );
      if (mounted) setState(() => _error = text);
      return true;
    }
  }

  Future<void> _restore(RadioProfile profile) async {
    if (await _refusesWrite(profile) || !mounted) return;
    final backups = ref.read(codeplugBackupStoreProvider);
    final messenger = ScaffoldMessenger.of(context);
    final fitsFirmware = ref.read(backupFirmwareCheckProvider);
    final List<CodeplugBackup> mine;
    try {
      mine = [
        for (final backup in await backups.list())
          if (backup.modelId == profile.id ||
              await _mistaggedFor(backup, profile, backups, fitsFirmware))
            backup,
      ];
      // Exceptions only: an Error here is a bug, not an unreadable backup.
    } on Exception catch (error) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            friendlyErrorText(
              error,
              fallback: 'Could not read the saved backups.',
              context: 'radio backup list',
            ),
          ),
        ),
      );
      return;
    }
    if (!mounted) return;
    if (mine.isEmpty) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            'No backups of a ${profile.displayName} on this device '
            'yet. One is saved every time the app reads or writes a radio.',
          ),
        ),
      );
      return;
    }
    final chosen = await showModalBottomSheet<CodeplugBackup>(
      context: context,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final backup in mine)
              ListTile(
                leading: const Icon(Icons.history),
                title: Text(_when(backup.takenAt)),
                subtitle: Text(
                  backup.modelId == profile.id
                      ? backup.displayName
                      : '${backup.displayName} (saved as the '
                            '${radioProfileById(backup.modelId)?.displayName}'
                            ', before this model was its own)',
                ),
                // The only way a backup leaves the app on iPhone: without it
                // the factory image taken before a write dies with the app.
                trailing: ref.watch(hasShareSheetProvider)
                    ? Builder(
                        builder: (buttonContext) => IconButton(
                          tooltip: 'Share backup',
                          icon: const Icon(Icons.ios_share),
                          onPressed: () async {
                            final messenger = ScaffoldMessenger.of(context);
                            try {
                              await ref.read(shareCodeplugBackupProvider)(
                                backup,
                                origin: shareOriginOf(buttonContext),
                              );
                            } on Object catch (e) {
                              messenger.showSnackBar(
                                SnackBar(
                                  content: Text(
                                    friendlyErrorText(
                                      e,
                                      fallback: 'Could not share that backup.',
                                      context: 'radio backup share',
                                    ),
                                  ),
                                ),
                              );
                            }
                          },
                        ),
                      )
                    : null,
                onTap: () => Navigator.of(context).pop(backup),
              ),
          ],
        ),
      ),
    );
    if (chosen == null || !mounted) return;
    final seesLimits =
        _limitsDriver(
          ref.read(radioProgrammerForTransportProvider(_target.transport)),
          profile,
        ) !=
        null;
    final confirmed = await confirmAction(
      context,
      title: 'Restore to ${_target.displayName}?',
      message: [
        'Everything on the radio is replaced with the copy saved '
            '${_when(chosen.takenAt)}: channels, settings, all of it. Make '
            'sure the copy is this radio\'s: this app cannot tell one '
            '${profile.displayName} from another.',
        if (seesLimits)
          'Transmit limits are the one exception. Where the radio\'s are '
              'wider than the copy\'s, it keeps them, and you are asked '
              'before the copy opens it up any further.'
        else
          'If you unlocked this radio\'s transmit range yourself, the copy '
              'may lock it again. This app cannot see that setting on this '
              'model, so check it afterwards.',
        'What is on the radio now is read and saved first, so this can be '
            'undone the same way.',
      ].join('\n\n'),
      confirmLabel: 'Restore',
    );
    // The dialog can outlive the screen; a session started after that has
    // no State to report into.
    if (!confirmed || !mounted) return;
    final kept = OriginalBandLimitsNotifier.lookup(
      ref.read(originalBandLimitsProvider).valueOrNull ?? const {},
      profile,
    );

    await _session(
      profile,
      start: 'Starting…',
      body: (programmer) async {
        final codeplug = await backups.load(chosen);
        if (codeplug.hasNoSettings) throw const BlankCodeplugException.saved();
        // The radio is read and saved before it is overwritten, exactly as
        // before a plan is written: whatever is on it now may be newer than
        // the backup, and a restore is a write like any other.
        final current = await _read(programmer, profile);
        final driver = _limitsDriver(programmer, profile);
        if (current.hasNoSettings) {
          // Its transmit limits are in what did not come back, so nothing
          // can say whether the copy would close it.
          if (driver != null) throw BlankCodeplugException.fromRadio(current);
          if (!mounted || !await _mayRestoreUnsaved()) {
            return 'Nothing was written.';
          }
        }
        var backup = current.isBlank ? null : await backups.save(current);
        final settled = driver == null
            ? (write: codeplug, asked: false, said: null)
            : await _settleLimits(
                driver,
                profile,
                copy: codeplug,
                current: current,
                kept: kept,
              );
        if (settled == null) {
          return 'Nothing was written. What is on the radio was saved as a '
              'backup.';
        }
        if (driver != null && settled.asked) {
          backup =
              await _saveIfChanged(
                driver,
                profile,
                backups,
                askedAbout: current,
                copy: codeplug,
              ) ??
              backup;
        }
        await _writeOver(
          current,
          backup,
          programmer.restoreCodeplug(
            deviceId: _target.id,
            profile: profile,
            codeplug: settled.write,
          ),
        );
        return [
          'Backup from ${_when(chosen.takenAt)} restored.',
          ?settled.said,
          if (current.isBlank)
            'The radio read as blank, so there was nothing to save first.'
          else if (current.hasNoSettings)
            _savedWithoutSettings
          else
            'What was on the radio before was saved as a backup first.',
        ].join(' ');
      },
    );
  }

  /// Ask before a copy goes over a radio that read as blank. It may be, and
  /// then the copy is what it needs. Or the read went wrong, and there is no
  /// copy of what is really on it.
  Future<bool> _mayRestoreUnsaved() => confirmAction(
    context,
    title: 'Restore without a backup?',
    message:
        'What the radio sent back is blank where its settings should be, so '
        'they cannot be saved first.\n\n'
        'If it has lost its settings, the copy puts them back. If it still '
        'works as it did, the read went wrong: cancel, turn the radio off and '
        'on, and try again.',
    confirmLabel: 'Restore anyway',
  );

  /// Read the radio again after a question about the limits [askedAbout]
  /// holds, and save what it holds now, if that is anything else.
  ///
  /// The port is closed while a question is open, and a write checks no more
  /// than the model and the firmware. So the radio on the cable by now may
  /// be another: the limits in the question are how somebody would notice
  /// that they had the wrong one. Throws unless it holds the very same.
  Future<CodeplugBackup?> _saveIfChanged(
    BandLimitProgrammer driver,
    RadioProfile profile,
    CodeplugBackupStore backups, {
    required RadioCodeplug askedAbout,
    required RadioCodeplug copy,
  }) async {
    final now = await _read(driver, profile);
    if (now.hasNoSettings) throw BlankCodeplugException.fromRadio(now);
    if (listEquals(now.image, askedAbout.image)) return null;
    final backup = await backups.save(now);
    // To the byte, since they may not read as numbers.
    Future<Uint8List> withLimitsOf(RadioCodeplug radio) async =>
        (await driver.withLimitsOf(copy, profile, from: radio)).image;
    if (!listEquals(await withLimitsOf(now), await withLimitsOf(askedAbout))) {
      throw const RadioProtocolException(
        'These are not the transmit limits you were asked about, so this may '
        'be another radio. Nothing was written. Restore again to be asked '
        'about this one.',
      );
    }
    return backup;
  }

  /// What restoring [copy] should write to a radio that holds [current]: the
  /// copy, but for its transmit limits. Null to write nothing after all.
  ///
  /// A radio opened up for emergency use, by this app or with a MARS or CAP
  /// modification, is never closed again by a copy from before: its owner
  /// would find out only when it would not transmit. Everything else about
  /// its limits is the owner's to say, since a copy does not name its radio:
  /// whether this one is opened up further, and which to have when one or
  /// the other cannot be read, and so cannot be compared.
  ///
  /// Nothing is kept for [_putBack] when a copy opens a radio up. The wider
  /// limits may be the owner's, cut down by an earlier version and now back
  /// where they were, or in use on the radio the copy came from. Either way
  /// they would be taken for this app's to undo.
  ///
  /// [kept] is what [_putBack] offers: where it would take this radio, the
  /// owner may have wanted that of the restore, and is told where it is.
  Future<_RestoredLimits?> _settleLimits(
    BandLimitProgrammer driver,
    RadioProfile profile, {
    required RadioCodeplug copy,
    required RadioCodeplug current,
    required List<KeptBandLimits> kept,
  }) async {
    Future<RadioBandLimits?> limitsIn(RadioCodeplug codeplug) async {
      try {
        return await driver.bandLimitsIn(codeplug, profile);
      } on RadioProtocolException {
        return null;
      }
    }

    final held = await limitsIn(current);
    final saved = await limitsIn(copy);
    // The radio's own to the byte, readable or not.
    final keeping = await driver.withLimitsOf(copy, profile, from: current);
    final widest = held == null || saved == null ? null : saved.widenedBy(held);
    final nothingToAdd = widest == null
        ? listEquals(keeping.image, copy.image)
        : widest == held;
    if (nothingToAdd) {
      return (
        write: keeping,
        asked: false,
        said: held == null || held == saved
            ? null
            : [
                'Its transmit limits are ${held.label}, not the copy\'s, so '
                    'it still transmits everywhere it did.',
                if (kept.any((each) => each.leftAt(held)))
                  'If this app widened it, "Put back its original transmit '
                      'limits" undoes that.',
              ].join(' '),
      );
    }
    if (!mounted) return null;
    return switch (await _askWhoseLimits(profile, held, saved, widest)) {
      null => null,
      _Whose.radios => (
        write: keeping,
        asked: true,
        said: 'Its transmit limits were left as they were.',
      ),
      _Whose.copys when widest != null && held != null => (
        write: widest == saved
            ? copy
            : await driver.withBandLimits(copy, profile, widest),
        asked: true,
        said:
            'Its transmit limits are now ${widest.label}. They were '
            '${held.label}.',
      ),
      _Whose.copys => (
        write: copy,
        asked: true,
        said:
            'Its transmit limits are now '
            '${saved?.label ?? 'the copy\'s, which this app cannot read'}.',
      ),
    };
  }

  /// Ask whether a restored radio is to have its own limits, [held], or the
  /// copy's, [saved], either null when it cannot be read. [widest] is what
  /// it would have with both, where they can be compared.
  ///
  /// Null when the answer is neither.
  Future<_Whose?> _askWhoseLimits(
    RadioProfile profile,
    RadioBandLimits? held,
    RadioBandLimits? saved,
    RadioBandLimits? widest,
  ) {
    String are(RadioBandLimits? limits) =>
        limits == null ? 'cannot be read' : 'are ${limits.label}';
    return showDialog<_Whose>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: const Text('Which transmit limits should it have?'),
        content: Text(
          [
            'The radio\'s ${are(held)}.\nThe copy\'s ${are(saved)}.',
            if (widest == null)
              'Limits this app cannot read may be damaged, or opened up in a '
                  'way it does not know, so the copy\'s may not reach as far '
                  'as the radio\'s. Keeping the radio\'s leaves them exactly '
                  'as they are.'
            else if (widest != saved)
              'It would not lose any of its own: with the copy\'s it would '
                  'have ${widest.label}.',
            [
              'A copy does not say which ${profile.displayName} it is from. '
                  'Only use its limits if they are right for this radio.',
              if (widest != null)
                'Restoring another copy would not narrow them again.',
            ].join(' '),
          ].join('\n\n'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(_Whose.copys),
            child: const Text('Use the copy\'s'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(_Whose.radios),
            child: const Text('Keep the radio\'s'),
          ),
        ],
      ),
    );
  }

  /// Whether [backup], saved under another model, is really a [profile]'s.
  ///
  /// A UV-82HP could only be read as the UV-5R before it had a profile of
  /// its own, so every backup taken of one then is filed as 'uv5r'. Listed
  /// only under the UV-5R, it was offered to the one choice whose model
  /// check refuses the radio before the pre-restore read, and hidden from
  /// the one that can put it back: the owner's every older backup was
  /// stranded. A backup is adopted only when its own model's check now
  /// refuses its firmware and [profile]'s accepts it, so a UV-5R's backup
  /// is never offered for an HP, nor a BF-F8HP's for a UV-5R.
  Future<bool> _mistaggedFor(
    CodeplugBackup backup,
    RadioProfile profile,
    CodeplugBackupStore backups,
    BackupFirmwareCheck fitsFirmware,
  ) async {
    final tagged = radioProfileById(backup.modelId);
    if (tagged == null ||
        tagged.programmingFamily != ProgrammingFamily.serialUv5r ||
        profile.programmingFamily != ProgrammingFamily.serialUv5r) {
      return false;
    }
    try {
      final image = (await backups.load(backup)).image;
      return !await fitsFirmware(tagged.id, image) &&
          await fitsFirmware(profile.id, image);
    } on Exception catch (error) {
      // One unreadable file hides that backup, not the whole list. An Error
      // is a bug, not an unreadable file, and is not swallowed.
      Log.radio.warning('backup not checked', error: error);
      return false;
    }
  }

  Future<void> _widen(RadioProfile profile, RadioBandLimits widened) async {
    // Asked every time: the acknowledgement is about this radio and these
    // ranges, not something agreed to once. (The Radio tab's switch has a
    // dialog of its own, since it changes suggestions, not the radio.)
    if (!await showTxUnlockDialog(context, profile) || !mounted) return;
    final backups = ref.read(codeplugBackupStoreProvider);
    final originals = ref.read(originalBandLimitsProvider.notifier);
    final unlock = ref.read(txUnlockProvider.notifier);
    await _session(
      profile,
      start: 'Reading the radio…',
      body: (programmer) async {
        final limits = programmer as BandLimitProgrammer;
        final (base, backup) = await _readAndSave(programmer, profile, backups);
        final before = await limits.bandLimitsIn(base, profile);
        // Only ever outwards: a radio its owner opened up further than this
        // app goes keeps what it has.
        final wider = before.widenedBy(widened);
        if (wider == before) {
          await unlock.setEnabled(profile, true);
          return 'Its transmit limits are already ${before.label}. '
              'Nothing was written.';
        }
        // Kept before the write, so one that fails part way still leaves
        // the way back.
        await originals.record(
          profile,
          OriginalBandLimits(limits: before, readAt: base.readAt, setTo: wider),
        );
        await _writeOver(
          base,
          backup,
          limits.writeBandLimits(
            deviceId: _target.id,
            profile: profile,
            base: base,
            limits: wider,
          ),
        );
        // It transmits there now, so suggestions for it may say so.
        await unlock.setEnabled(profile, true);
        return 'Widened to ${wider.label}, and read back. It had '
            '${before.label}. Suggestions for a ${profile.displayName} now '
            'include the wider range.';
      },
    );
  }

  /// Undo what this app did to a radio's limits: put one of [kept] back on a
  /// radio that is where this app left it.
  Future<void> _putBack(
    RadioProfile profile,
    RadioBandLimits widened,
    List<KeptBandLimits> kept,
  ) async {
    final chosen = kept.length == 1
        ? kept.single
        : await _chooseKept(profile, kept);
    if (chosen == null || !mounted) return;
    final original = chosen.limits;
    final confirmed = await confirmAction(
      context,
      title: 'Put back its transmit limits?',
      message: [
        '${_target.displayName} will be set to ${original.label}: '
            '${whoseOriginalLimits(chosen, profile)}.',
        if (chosen.cutDown)
          'An earlier version of this app set every radio it widened to '
              '${widened.label}, even one that was open further, and kept '
              'the limits of only the first. If this is that radio, this '
              'gives it back the range it lost. If it is another, cancel.'
        else ...[
          if (chosen.othersNotKept)
            'An earlier version of this app kept the limits of only the '
                'first radio it widened. If this is one it widened later, '
                'these may not be its own.',
          'Only do this to a radio this app widened. If this one was opened '
              'up another way, such as for MARS or CAP use, cancel to keep '
              'its range.',
        ],
        'The radio is read and backed up first.',
      ].join('\n\n'),
      confirmLabel: 'Put back',
    );
    if (!confirmed || !mounted) return;
    final backups = ref.read(codeplugBackupStoreProvider);
    final unlock = ref.read(txUnlockProvider.notifier);
    await _session(
      profile,
      start: 'Reading the radio…',
      body: (programmer) async {
        final limits = programmer as BandLimitProgrammer;
        final (base, backup) = await _readAndSave(programmer, profile, backups);
        final before = await limits.bandLimitsIn(base, profile);
        // The radio reaches as far as this app widens one, or it does not.
        final wide = original.widenedBy(widened) == original;
        if (before == original) {
          await unlock.setEnabled(profile, wide);
          return 'Its transmit limits are already ${original.label}. Nothing '
              'was written.';
        }
        // This may narrow a radio, so it undoes only what this app did.
        if (!chosen.leftAt(before)) {
          return [
            'Nothing was written. This radio holds ${before.label}, which is '
                'not what this app sets one that had ${original.label} to, so '
                'its limits were left alone.',
            if (before.partWayFrom(original, widened: widened))
              'If widening it, or putting it back, was cut off part way, '
                  'widen it again first, then put it back.'
            else if (original.widenedBy(before) == original)
              'If it did have those, restore a copy of it from then and use '
                  'the copy\'s limits.',
          ].join(' ');
        }
        await _writeOver(
          base,
          backup,
          limits.writeBandLimits(
            deviceId: _target.id,
            profile: profile,
            base: base,
            limits: original,
          ),
        );
        await unlock.setEnabled(profile, wide);
        return [
          'Put back to ${original.label}, and read back. It had '
              '${before.label}.',
          if (!wide)
            'Suggestions for a ${profile.displayName} keep to its factory '
                'range again.',
        ].join(' ');
      },
    );
  }

  /// Ask which of [kept] this radio held. The radio cannot say: it names its
  /// model, never itself.
  Future<KeptBandLimits?> _chooseKept(
    RadioProfile profile,
    List<KeptBandLimits> kept,
  ) => showModalBottomSheet<KeptBandLimits>(
    context: context,
    builder: (context) => SafeArea(
      child: ListView(
        shrinkWrap: true,
        children: [
          const ListTile(
            title: Text('Which limits did this radio have?'),
            subtitle: Text(
              'This app has widened a radio from each of these. The radio '
              'does not say which one it is.',
            ),
          ),
          for (final each in kept)
            ListTile(
              leading: const Icon(Icons.lock_outline),
              title: Text(each.limits.label),
              subtitle: Text(
                'Read ${_when(each.readAt)}: '
                '${whoseOriginalLimits(each, profile)}.',
              ),
              onTap: () => Navigator.of(context).pop(each),
            ),
        ],
      ),
    ),
  );

  Future<void> _forget() async {
    // A tap on the AppBar's delete icon dropped the record — and the model
    // choice it carries — with no way back but reconnecting; every other
    // forget in the app asks first.
    final confirmed = await confirmAction(
      context,
      title: 'Forget ${_target.displayName}?',
      message: forgetRadioConsequence,
      confirmLabel: 'Forget',
    );
    if (!confirmed || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    await ref.read(savedRadiosProvider.notifier).remove(_target);
    messenger.showSnackBar(
      SnackBar(content: Text('Removed ${_target.displayName}')),
    );
    navigator.pop();
  }

  void _openReadPlan() {
    final id = _readPlanId;
    if (id == null) return;
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => ChannelPlanScreen(planId: id)),
    );
  }

  // -------------------------------------------------------------------------
  // Session plumbing
  // -------------------------------------------------------------------------

  /// Run one session against the radio, owning the busy state, the error
  /// text and the save-on-answer.
  ///
  /// [body] returns the line to show when it succeeds. Any session that
  /// completes counts as the radio having answered, which is what saves it:
  /// the same save-on-connect rule the other device lists use.
  Future<void> _session(
    RadioProfile profile, {
    required String start,
    required Future<String> Function(RadioProgrammer programmer) body,
  }) async {
    // Every caller's tile is disabled while busy, but only from the next
    // frame — and _restore awaits the backup list before its sheet opens.
    // A second session on the same link would cut the first off mid-write
    // when its teardown ran.
    if (_busy) return;
    final programmer = ref.read(
      radioProgrammerForTransportProvider(_target.transport),
    );
    final savedRadios = ref.read(savedRadiosProvider.notifier);

    if (!programmer.supports(profile)) {
      setState(() => _error = const RadioUnsupportedException().message);
      return;
    }
    setState(() {
      _error = null;
      _outcome = null;
      _readPlanId = null;
      _writingOver = null;
      _progress = RadioProgressEvent(
        stage: RadioProgressStage.connecting,
        message: start,
      );
    });
    final String outcome;
    try {
      outcome = await body(programmer);
    } catch (error) {
      if (!mounted) return;
      // The radio said something the profile did not expect: the "unexpected
      // response" banner offers to tell us. Recording sends nothing.
      final diagnostic = switch (error) {
        RadioProtocolException(:final diagnostic) => diagnostic,
        RadioUnsupportedException(:final diagnostic) => diagnostic,
        _ => null,
      };
      if (diagnostic != null) {
        ref
            .read(responseAnomaliesProvider.notifier)
            .record(radioAnomalyKey(_target, profile), diagnostic);
      }
      final text = [
        friendlyErrorText(
          error,
          fallback: 'The radio did not finish.',
          context: 'radio session',
        ),
        ?_partWritten(error),
      ].join(' ');
      setState(() {
        _progress = null;
        _readPlanId = null;
        _writingOver = null;
        _error = text;
      });
      return;
    }
    // Outside the session's try: a preferences failure here used to replace
    // a finished, verified write with "The radio did not finish.", dropping
    // the backup's name and inviting the user to write the radio again.
    await _rememberQuietly(
      savedRadios,
      seenAt: DateTime.now(),
      radioProfileId: profile.id,
    );
    if (!mounted) return;
    setState(() {
      _progress = null;
      _outcome = outcome;
    });
  }

  /// Save [_target] to the radio list, logging rather than throwing: the
  /// list is a convenience, and failing to update it says nothing about
  /// the radio.
  Future<void> _rememberQuietly(
    SavedRadiosNotifier savedRadios, {
    required DateTime seenAt,
    required String radioProfileId,
  }) async {
    try {
      await savedRadios.touch(
        target: _target,
        seenAt: seenAt,
        radioProfileId: radioProfileId,
      );
    } catch (error, stackTrace) {
      Log.radio.warning(
        'could not remember ${_target.id}',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  /// Send [write] to a radio that held [base], remembering [backup], the
  /// copy of that, as the way back while it runs. A copy without settings is
  /// not one: restoring it is refused.
  Future<void> _writeOver(
    RadioCodeplug base,
    CodeplugBackup? backup,
    Stream<RadioProgressEvent> write,
  ) async {
    _writingOver = base.hasNoSettings ? null : backup;
    await write.forEach(_onProgress);
    _writingOver = null;
  }

  /// What to say of a copy without settings, saved before a write.
  static const _savedWithoutSettings =
      'Its channels were saved first. Its settings had read as blank.';

  /// What to add to [error]'s text when it cut a write off part way: that
  /// the radio may be half written, and which backup puts it back.
  ///
  /// Only once blocks were going out (the writing stage). The programmer
  /// owns the warning when it can say what happened on the wire: a refused
  /// block, a read-back that differs ([RadioMismatchException]), or a radio
  /// that stopped answering mid-write
  /// ([RadioTimeoutException.partlyWritten]) already says the radio may be
  /// half written and to restore, so they get only the backup's name — never
  /// the warning a second time. A radio lost while it is being checked had
  /// been sent all of it, which is worth saying: "try again" alone reads as
  /// though nothing had happened.
  String? _partWritten(Object error) {
    final stage = _progress?.stage;
    final writing = stage == RadioProgressStage.writing;
    if (!writing && stage != RadioProgressStage.verifying) return null;
    final backup = _writingOver;
    final which = backup == null
        ? null
        : '${backup.displayName}, saved ${_when(backup.takenAt)}, under '
              '"Restore a backup"';
    final copy = which == null
        ? null
        : 'The copy taken just before the write is $which.';
    final saidAlready = switch (error) {
      RadioMismatchException() => true,
      RadioProtocolException() => writing,
      RadioTimeoutException(:final partlyWritten) => partlyWritten,
      _ => false,
    };
    if (saidAlready) return copy;
    if (writing) {
      return 'The radio may now hold part of the write and part of what was '
          'there before. Try again${which == null ? '' : ', or put back $which'}'
          '.';
    }
    return [
      'Everything had been sent, but not all of it was checked. Do the same '
          'again to make sure.',
      ?copy,
    ].join(' ');
  }

  /// A full read, reporting progress, returning the image.
  Future<RadioCodeplug> _read(
    RadioProgrammer programmer,
    RadioProfile profile,
  ) => programmer.readWhole(
    deviceId: _target.id,
    profile: profile,
    onProgress: _onProgress,
  );

  /// [_read], with the copy saved: how every session starts that will write
  /// on top of what it read.
  ///
  /// A read that comes back blank stops here. It is a fault or a wiped
  /// radio, and either way not something to build a write on; see
  /// [BlankCodeplugException].
  Future<(RadioCodeplug, CodeplugBackup)> _readAndSave(
    RadioProgrammer programmer,
    RadioProfile profile,
    CodeplugBackupStore backups,
  ) async {
    final base = await _read(programmer, profile);
    if (base.isBlank) throw BlankCodeplugException.fromRadio(base);
    return (base, await backups.save(base));
  }

  void _onProgress(RadioProgressEvent event) {
    if (mounted) setState(() => _progress = event);
  }

  static String _when(DateTime at) {
    final local = at.toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${local.year}-${two(local.month)}-${two(local.day)} '
        '${two(local.hour)}:${two(local.minute)}';
  }
}

/// Whose limits [kept] are, in words, for a [profile] radio. Whose they are
/// is decided once, by [OriginalBandLimitsNotifier.lookup].
///
/// Those kept under any other id than [profile]'s own (a UV-5R's, for a
/// UV-82HP) were read from whatever radio was widened under that profile,
/// perhaps a real UV-5R. Naming [profile] for them claimed one of its own
/// had held them.
@visibleForTesting
String whoseOriginalLimits(KeptBandLimits kept, RadioProfile profile) {
  if (kept.fromId != profile.id) {
    final as = radioProfileById(kept.fromId)?.displayName ?? kept.fromId;
    return 'what the first radio widened as the $as held before that, kept '
        'from before the ${profile.displayName} was a model of its own';
  }
  return kept.firstRadioOnly
      ? 'what the first ${profile.displayName} this app widened held before '
            'that'
      : 'what a ${profile.displayName} held before this app widened it';
}

class _Header extends StatelessWidget {
  final RadioTarget target;
  final bool saved;

  const _Header({required this.target, required this.saved});

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return ListTile(
      contentPadding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      leading: const Icon(Icons.settings_input_antenna, size: 32),
      title: Text(target.displayName, style: text.titleMedium),
      subtitle: Text(
        [
          target.transport.label,
          if (target.id != target.displayName) target.id,
          if (saved) 'saved',
        ].join(' · '),
      ),
    );
  }
}
