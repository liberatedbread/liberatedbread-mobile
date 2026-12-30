// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_rust_bridge/flutter_rust_bridge.dart'
    show AnyhowException;
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/models/channel_plan.dart';
import 'package:liberated_bread_mobile/models/radio_band_limits.dart';
import 'package:liberated_bread_mobile/models/radio_channel.dart';
import 'package:liberated_bread_mobile/models/radio_profile.dart';
import 'package:liberated_bread_mobile/models/radio_target.dart';
import 'package:liberated_bread_mobile/providers/channel_plan_provider.dart';
import 'package:liberated_bread_mobile/providers/radio_profile_provider.dart';
import 'package:liberated_bread_mobile/providers/radio_backup_provider.dart';
import 'package:liberated_bread_mobile/providers/radio_programmer_provider.dart';
import 'package:liberated_bread_mobile/providers/saved_device_provider.dart';
import 'package:liberated_bread_mobile/providers/saved_radio_provider.dart';
import 'package:liberated_bread_mobile/providers/spec_pack_provider.dart';
import 'package:liberated_bread_mobile/providers/svc_report_provider.dart';
import 'package:liberated_bread_mobile/screens/radio_device_screen.dart';
import 'package:liberated_bread_mobile/services/baofeng_ble_programmer.dart'
    show RadioWritePreflight;
import 'package:liberated_bread_mobile/services/codeplug_backup_store.dart';
import 'package:liberated_bread_mobile/services/radio_codec.dart';
import 'package:liberated_bread_mobile/services/radio_programmer.dart';
import 'package:liberated_bread_mobile/services/saved_radio_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../fakes/fake_codeplug_backup_store.dart';
import '../fakes/fake_radio_programmer.dart';
import '../fakes/in_memory_settings_store.dart';
import '../helpers/surface.dart';
import '../helpers/whole_text.dart';

late SharedPreferences _prefs;

const _ble = RadioTarget(
  transport: RadioTransport.ble,
  id: 'AA:BB:CC:DD:EE:01',
  name: 'Base radio',
);

/// Decodes to whatever the test says. The real decoder is native, and a
/// widget test's fake-async zone never completes a native call.
class _FakeDecoder implements CodeplugDecoder {
  final DecodedChannels result;

  const _FakeDecoder(this.result);

  @override
  Future<DecodedChannels> decode(
    RadioCodeplug codeplug,
    RadioProfile profile,
  ) async => result;
}

/// Sends the first blocks of a write, then loses the radio — the link drop
/// that leaves it holding part new, part old. Or loses it [at] a later stage.
class _CutOffProgrammer extends FakeRadioProgrammer {
  final Object cutOffWith;
  final RadioProgressStage at;

  _CutOffProgrammer(this.cutOffWith, {this.at = RadioProgressStage.writing});

  Stream<RadioProgressEvent> _cutOff() async* {
    yield RadioProgressEvent(stage: at, message: 'Writing…', progress: 0.3);
    throw cutOffWith;
  }

  @override
  Stream<RadioProgressEvent> writeChannels({
    required String deviceId,
    required RadioProfile profile,
    required RadioCodeplug base,
    required List<RadioChannel> channels,
  }) => _cutOff();

  @override
  Stream<RadioProgressEvent> restoreCodeplug({
    required String deviceId,
    required RadioProfile profile,
    required RadioCodeplug codeplug,
  }) => _cutOff();
}

/// A programmer that reads but refuses up front to write, as the Bluetooth
/// one does for a UV-32 (no captured write frame).
class _NoWriteProgrammer extends FakeRadioProgrammer
    implements RadioWritePreflight {
  static const reason =
      'Writing a Baofeng UV-32 over Bluetooth is turned off. Nothing was '
      'written.';

  int preflights = 0;

  @override
  Future<void> checkCanWrite(RadioProfile profile) async {
    preflights++;
    throw const RadioUnsupportedException(reason);
  }
}

/// A radio every byte of whose memory reads as erased.
FakeRadioProgrammer _blankRadio() =>
    FakeRadioProgrammer(image: Uint8List(0x8240)..fillRange(0, 0x8240, 0xFF));

/// Limits that are not numbers in the images [unreadable] picks.
class _UnreadableLimitsProgrammer extends FakeRadioProgrammer {
  final bool Function(RadioCodeplug codeplug) unreadable;

  _UnreadableLimitsProgrammer({required this.unreadable});

  @override
  Future<RadioBandLimits> bandLimitsIn(
    RadioCodeplug codeplug,
    RadioProfile profile,
  ) async => unreadable(codeplug)
      ? throw const RadioProtocolException('unreadable limits')
      : await super.bandLimitsIn(codeplug, profile);
}

/// A device with no room to save the settings under [full].
class _FullSettingsStore extends InMemorySettingsStore {
  final Set<String> full;

  _FullSettingsStore(this.full);

  @override
  Future<void> write(String key, String value) {
    if (full.contains(key)) throw Exception('no space left on device');
    return super.write(key, value);
  }
}

/// A read that waits on [readHold]: a session a test can keep running.
class _HeldReadProgrammer extends FakeRadioProgrammer {
  final Completer<void> readHold = Completer<void>();

  @override
  Stream<RadioProgressEvent> readCodeplug({
    required String deviceId,
    required RadioProfile profile,
    required void Function(RadioCodeplug) onResult,
  }) async* {
    await readHold.future;
    yield* super.readCodeplug(
      deviceId: deviceId,
      profile: profile,
      onResult: onResult,
    );
  }
}

/// A backup list that answers only when [listHold] completes, as a slow
/// disk would.
class _SlowListStore extends FakeCodeplugBackupStore {
  final Completer<void> listHold = Completer<void>();

  _SlowListStore({super.existing});

  @override
  Future<List<CodeplugBackup>> list() async {
    await listHold.future;
    return super.list();
  }
}

/// A radio list whose disk write fails, as a full disk or a platform
/// channel error would.
class _FailingSavedRadioStore extends SavedRadioStore {
  _FailingSavedRadioStore(super.prefs);

  @override
  Future<List<SavedRadio>> save(SavedRadio radio) async =>
      throw StateError('disk full');
}

class _Harness {
  final FakeRadioProgrammer programmer;
  final FakeCodeplugBackupStore backups;
  final ProviderContainer container;

  _Harness(this.programmer, this.backups, this.container);
}

/// Mounts the screen — directly, or behind a launcher page when the test
/// needs somewhere to navigate back to.
Future<_Harness> _pump(
  WidgetTester tester, {
  RadioTarget target = _ble,
  RadioProfile? initialProfile,
  FakeRadioProgrammer? programmer,
  FakeCodeplugBackupStore? backups,
  DecodedChannels decoded = const DecodedChannels(channels: [], hadGaps: false),
  InMemorySettingsStore? settings,
  String? planId,
  bool behindLauncher = false,
  SavedRadioStore Function(SharedPreferences prefs)? savedRadioStore,
  BackupFirmwareCheck? firmwareCheck,
}) async {
  // Tall enough that every action tile is built: the list is lazy.
  useSurface(tester, const Size(1200, 2400));

  final prog = programmer ?? FakeRadioProgrammer();
  final store = backups ?? FakeCodeplugBackupStore();
  final screen = RadioDeviceScreen(
    target: target,
    initialProfile: initialProfile,
    planId: planId,
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(_prefs),
        if (savedRadioStore != null)
          savedRadioStoreProvider.overrideWithValue(savedRadioStore(_prefs)),
        prefsSettingsStoreProvider.overrideWith(
          (ref) async => settings ?? InMemorySettingsStore(),
        ),
        // One fake behind both transports: which one a target reaches is the
        // provider's business, tested with it.
        radioProgrammerProvider.overrideWithValue(prog),
        serialRadioProgrammerProvider.overrideWithValue(prog),
        codeplugBackupStoreProvider.overrideWithValue(store),
        codeplugDecoderProvider.overrideWithValue(_FakeDecoder(decoded)),
        // The real check is native; one that is never expected to run
        // fails the test loudly rather than hanging it. A StateError, not
        // fail(): the screen catches Exceptions (an unreadable backup), and
        // fail()'s TestFailure is one, so it was swallowed and never failed.
        backupFirmwareCheckProvider.overrideWithValue(
          firmwareCheck ??
              (modelId, image) async =>
                  throw StateError('firmware of a $modelId backup was checked'),
        ),
      ],
      child: MaterialApp(
        home: behindLauncher
            ? Builder(
                builder: (context) => Scaffold(
                  body: Center(
                    child: TextButton(
                      onPressed: () => Navigator.of(
                        context,
                      ).push(MaterialPageRoute<void>(builder: (_) => screen)),
                      child: const Text('open'),
                    ),
                  ),
                ),
              )
            : screen,
      ),
    ),
  );
  await tester.pumpAndSettle();
  if (behindLauncher) {
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }
  final container = ProviderScope.containerOf(
    tester.element(find.byType(RadioDeviceScreen)),
  );
  return _Harness(prog, store, container);
}

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    _prefs = await SharedPreferences.getInstance();
  });

  group('what it shows', () {
    testWidgets('which radio, over what, and the model it opens on', (
      tester,
    ) async {
      await _pump(tester, initialProfile: uv5gMiniProfile);

      expect(find.text('Base radio'), findsWidgets);
      expect(find.textContaining('Bluetooth'), findsWidgets);
      expect(find.textContaining(_ble.id), findsOneWidget);
      expect(find.text(uv5gMiniProfile.displayName), findsOneWidget);
      // Honest about what it cannot know.
      expect(find.textContaining('It cannot be asked'), findsOneWidget);
    });

    testWidgets('a suggested model this link cannot program is passed over', (
      tester,
    ) async {
      // The UV-5R is a cable radio; over Bluetooth the screen falls back to
      // the Radio tab's radio, which by default is the UV-5R Mini.
      await _pump(tester, initialProfile: uv5rProfile);
      expect(find.text(uv5rMiniProfile.displayName), findsOneWidget);
      expect(find.text(uv5rProfile.displayName), findsNothing);
    });

    testWidgets('the model saved for this radio outranks a suggested one', (
      tester,
    ) async {
      // Callers suggest a guess from the advert name, or a plan's model.
      // Ranked above the user's own choice, a UV-32 reopened as a Mini
      // and a completed session saved the guess over the choice.
      await SavedRadioStore(_prefs).save(
        SavedRadio(
          transport: _ble.transport,
          id: _ble.id,
          name: _ble.name,
          lastSeen: DateTime(2026, 9, 1),
          radioProfileId: uv32Profile.id,
        ),
      );
      await _pump(tester, initialProfile: uv5gMiniProfile);

      expect(find.text(uv32Profile.displayName), findsOneWidget);
      expect(find.text(uv5gMiniProfile.displayName), findsNothing);
    });

    testWidgets('an unconfirmed model says so', (tester) async {
      await _pump(tester, initialProfile: uv32Profile);
      expect(find.text('Not yet confirmed on this model'), findsOneWidget);
    });

    testWidgets('a cable radio opens on a cable model, and says what the check '
        'will show', (tester) async {
      await _pump(
        tester,
        target: const RadioTarget(
          transport: RadioTransport.usb,
          id: '/dev/ttyUSB0',
          name: '',
        ),
      );
      // The Radio tab's Bluetooth radio is passed over for one a cable
      // programs.
      expect(find.text(uv5rProfile.displayName), findsOneWidget);
      expect(find.textContaining('firmware it reports'), findsOneWidget);
      expect(find.text('Check it answers'), findsOneWidget);
    });

    testWidgets('offers to make this the Radio tab\'s radio when it is not', (
      tester,
    ) async {
      final harness = await _pump(tester, initialProfile: uv5gMiniProfile);

      await tester.tap(find.text('Use for suggestions and new plans'));
      await tester.pumpAndSettle();

      final selected = harness.container.read(selectedRadioProfileProvider);
      expect(selected.valueOrNull, uv5gMiniProfile);
      expect(find.text('Use for suggestions and new plans'), findsNothing);
    });

    testWidgets('picking another model changes what the actions use', (
      tester,
    ) async {
      await _pump(tester);
      await tester.tap(find.text('Radio model'));
      await tester.pumpAndSettle();

      // Only the models this link can program are offered.
      expect(find.text(uv5rProfile.displayName), findsNothing);
      await tester.tap(find.text(uv32Profile.displayName).last);
      await tester.pumpAndSettle();

      expect(find.text(uv32Profile.displayName), findsOneWidget);
      expect(find.text('Not yet confirmed on this model'), findsOneWidget);
    });
  });

  group('check it answers', () {
    testWidgets('asks, reports no more than it learned, and saves the radio', (
      tester,
    ) async {
      final harness = await _pump(tester);

      await tester.tap(find.text('Check it answers'));
      await tester.pumpAndSettle();

      expect(harness.programmer.identifyCalls, 1);
      expect(harness.programmer.deviceIds, [_ble.id]);
      expect(
        find.textContaining('confirms the family rather than'),
        findsOneWidget,
      );
      final saved = harness.container.read(savedRadiosProvider).single;
      expect(saved.target, _ble);
      expect(saved.radioProfileId, uv5rMiniProfile.id);
      // Saved radios get a way to be forgotten.
      expect(find.byTooltip('Device menu'), findsOneWidget);
    });

    testWidgets('a radio that does not answer is not saved', (tester) async {
      final harness = await _pump(
        tester,
        programmer: FakeRadioProgrammer(error: const RadioTimeoutException()),
      );

      await tester.tap(find.text('Check it answers'));
      await tester.pumpAndSettle();

      expect(find.textContaining('stopped responding'), findsWidgets);
      expect(harness.container.read(savedRadiosProvider), isEmpty);
    });

    testWidgets('a timeout offers no report: it is the link, not the radio', (
      tester,
    ) async {
      await _pump(
        tester,
        programmer: FakeRadioProgrammer(error: const RadioTimeoutException()),
      );
      await tester.tap(find.text('Check it answers'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Oh hey'), findsNothing);
    });

    testWidgets('an answer the profile does not expect offers a report', (
      tester,
    ) async {
      final harness = await _pump(
        tester,
        programmer: FakeRadioProgrammer(
          error: RadioUnsupportedException.diagnosed(
            RadioDiagnostics.unrecognizedIdent(const [0xAA, 0x30, 0x76, 0x02]),
            'The radio answered, but not as a model this app programs.',
          ),
        ),
      );
      await tester.tap(find.text('Check it answers'));
      await tester.pumpAndSettle();

      expect(find.text('Oh hey — unexpected response'), findsOneWidget);
      expect(find.textContaining('programming profile'), findsOneWidget);
      final recorded = harness.container.read(responseAnomaliesProvider);
      expect(recorded.values.single.single.problem, 'unrecognized_ident');
      // Never the radio's own id: the key stays on the phone and the report
      // names the profile.
      final report = buildRadioSvcReport(
        profile: uv5rProfile,
        link: _ble.transport,
        responses: recorded.values.single,
      )!;
      expect(report.toJson()['radio'], {
        'profile_id': 'uv5r',
        'family': 'serialUv5r',
        'link': 'ble',
      });
      expect(report.toPrettyJson(), isNot(contains(_ble.id)));
      expect(report.toPrettyJson(), isNot(contains(_ble.name)));
    });

    testWidgets('a programmer that cannot drive the model is not asked', (
      tester,
    ) async {
      final harness = await _pump(
        tester,
        programmer: FakeRadioProgrammer(supported: false),
      );

      await tester.tap(find.text('Check it answers'));
      await tester.pumpAndSettle();

      expect(harness.programmer.identifyCalls, 0);
      expect(find.textContaining('cannot program that radio'), findsOneWidget);
    });
  });

  group('reading into a plan', () {
    const channels = [
      RadioChannel(name: 'ONE', rxFreqHz: 146520000, txFreqHz: 146520000),
      RadioChannel(name: 'TWO', rxFreqHz: 446000000, txFreqHz: 446000000),
    ];

    testWidgets('keeps the read as a backup and makes the plan', (
      tester,
    ) async {
      final harness = await _pump(
        tester,
        decoded: const DecodedChannels(channels: channels, hadGaps: false),
      );

      await tester.tap(find.text('Read its channels into a new plan'));
      await tester.pumpAndSettle();

      expect(harness.backups.saved, hasLength(1));
      final plan = harness.container.read(channelPlansProvider).single;
      expect(plan.name, 'From Base radio');
      expect([for (final c in plan.channels) c.name], ['ONE', 'TWO']);
      expect(plan.radioProfileId, uv5rMiniProfile.id);
      expect(find.textContaining('2 channels read into'), findsOneWidget);
      expect(find.text('Open plan'), findsOneWidget);
      expect(find.textContaining('closed up'), findsNothing);
    });

    testWidgets(
      'from a UV-5G Mini, says its GMRS channels are not the plan\'s',
      (tester) async {
        await _pump(
          tester,
          initialProfile: uv5gMiniProfile,
          decoded: const DecodedChannels(channels: channels, hadGaps: false),
        );

        await tester.tap(find.text('Read its channels into a new plan'));
        await tester.pumpAndSettle();

        expect(
          find.textContaining(
            '2 channels read into "From Base radio". Channels 1-30 are the '
            'radio\'s own fixed channels',
          ),
          findsOneWidget,
        );
      },
    );

    testWidgets('a radio with no channels makes no plan, and says why', (
      tester,
    ) async {
      // "0 channels read into ..." read as a success, and left an empty
      // plan behind on every try.
      final harness = await _pump(tester);
      await tester.tap(find.text('Read its channels into a new plan'));
      await tester.pumpAndSettle();

      expect(harness.container.read(channelPlansProvider), isEmpty);
      expect(
        find.textContaining('This radio has no channels programmed'),
        findsOneWidget,
      );
      expect(harness.backups.saved, hasLength(1), reason: 'settings are kept');
    });

    testWidgets('a radio that sends back blank memory is an error', (
      tester,
    ) async {
      final harness = await _pump(tester, programmer: _blankRadio());
      await tester.tap(find.text('Read its channels into a new plan'));
      await tester.pumpAndSettle();

      expect(find.textContaining('sent back blank memory'), findsOneWidget);
      expect(harness.container.read(channelPlansProvider), isEmpty);
      expect(harness.backups.saved, isEmpty);
    });

    testWidgets('says so when the radio had gaps a plan cannot keep', (
      tester,
    ) async {
      await _pump(
        tester,
        decoded: const DecodedChannels(channels: channels, hadGaps: true),
      );

      await tester.tap(find.text('Read its channels into a new plan'));
      await tester.pumpAndSettle();

      expect(find.textContaining('closed up'), findsOneWidget);
    });
  });

  group('restoring', () {
    RadioCodeplug backup(int fill, DateTime at) => RadioCodeplug(
      modelId: uv5rMiniProfile.id,
      image: Uint8List(0x8240)..fillRange(0, 16, fill),
      readAt: at,
    );
    RadioCodeplug blank(DateTime at) => RadioCodeplug(
      modelId: uv5rMiniProfile.id,
      image: Uint8List(0x8240)..fillRange(0, 0x8240, 0xFF),
      readAt: at,
    );

    testWidgets('reads and saves the radio first, then puts the copy back', (
      tester,
    ) async {
      final chosen = backup(0xAB, DateTime(2026, 9, 1, 9, 30));
      final harness = await _pump(
        tester,
        backups: FakeCodeplugBackupStore(existing: [chosen]),
      );

      await tester.tap(find.text('Restore a backup'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('2026-09-01 09:30'));
      await tester.pumpAndSettle();

      expect(find.text('Restore to Base radio?'), findsOneWidget);
      expect(
        find.textContaining(
          'the copy may lock it again. This app cannot see that setting on '
          'this model',
        ),
        findsOneWidget,
        reason: 'no Bluetooth model stores limits this app can keep',
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Restore'));
      await tester.pumpAndSettle();

      expect(
        harness.programmer.readCalls,
        1,
        reason: 'what is on the radio now is read before it is replaced',
      );
      expect(
        harness.backups.saved,
        hasLength(1),
        reason: '...and saved, so the restore can itself be undone',
      );
      expect(harness.programmer.restored.single.image, chosen.image);
      expect(find.textContaining('restored'), findsOneWidget);
    });

    /// Channels, and 0xFF where every setting should be.
    RadioCodeplug channelsOnly(DateTime at) => RadioCodeplug(
      modelId: uv5rMiniProfile.id,
      image: Uint8List(0x8240)
        ..fillRange(0, 0x8240, 0xFF)
        ..fillRange(0, 64, 0x20),
      readAt: at,
    );

    /// Pick the copy listed under [when] and agree to restore it.
    Future<void> restore(
      WidgetTester tester, {
      String when = '2026-09-01 09:30',
    }) async {
      await tester.tap(find.text('Restore a backup'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(when));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Restore'));
      await tester.pumpAndSettle();
    }

    // Regression: the demo radio's copies were all 0xFF, or channels with
    // 0xFF for every setting, and were listed with real ones. Over Bluetooth
    // nothing else about a copy is checked.
    testWidgets('a copy with no settings is refused before the radio is '
        'touched', (tester) async {
      final at = DateTime(2026, 9, 1, 9, 30);
      for (final copy in [blank(at), channelsOnly(at)]) {
        final harness = await _pump(
          tester,
          backups: FakeCodeplugBackupStore(existing: [copy]),
        );
        await restore(tester);

        expect(harness.programmer.readCalls, 0);
        expect(harness.programmer.restored, isEmpty);
        expect(
          find.textContaining('That copy is blank where the radio\'s settings'),
          findsOneWidget,
        );
        await tester.pumpWidget(const SizedBox());
      }
    });

    // Regression: a read that came back blank was taken for a blank radio,
    // and what was really on it was written over with no copy of it kept.
    testWidgets('a radio that reads blank is asked about first', (
      tester,
    ) async {
      final chosen = backup(0xAB, DateTime(2026, 9, 1, 9, 30));
      final now = DateTime(2026, 10, 1);
      for (final (read, goOn) in [
        (blank(now), true),
        (blank(now), false),
        // Nothing of its settings, which is as much to lose.
        (channelsOnly(now), true),
      ]) {
        final harness = await _pump(
          tester,
          programmer: FakeRadioProgrammer(image: read.image),
          backups: FakeCodeplugBackupStore(existing: [chosen]),
        );
        await restore(tester);

        expect(find.text('Restore without a backup?'), findsOneWidget);
        expect(harness.programmer.restored, isEmpty, reason: 'not told yet');
        await tester.tap(
          goOn
              ? find.widgetWithText(FilledButton, 'Restore anyway')
              : find.widgetWithText(TextButton, 'Cancel'),
        );
        await tester.pumpAndSettle();

        if (goOn) {
          // If it really is blank, it is the radio that needs it most.
          expect(harness.programmer.restored.single.image, chosen.image);
        } else {
          expect(harness.programmer.restored, isEmpty);
          expect(find.textContaining('Nothing was written'), findsOneWidget);
        }
        // What it did send back is kept, when that is anything at all. But
        // it is no way back: a copy like it is refused.
        expect(harness.backups.saved, hasLength(read.isBlank ? 0 : 1));
        expect(
          find.textContaining('was saved as a backup first'),
          findsNothing,
        );
        expect(
          find.textContaining('Its channels were saved first'),
          goOn && !read.isBlank ? findsOneWidget : findsNothing,
        );
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('one cut off with no copy to go back to still says the radio '
        'may be half written', (tester) async {
      final now = DateTime(2026, 10, 1);
      for (final read in [blank(now), channelsOnly(now)]) {
        await _pump(
          tester,
          programmer: _CutOffProgrammer(const RadioTimeoutException())
            ..image = read.image,
          backups: FakeCodeplugBackupStore(
            existing: [backup(0xAB, DateTime(2026, 9, 1, 9, 30))],
          ),
        );
        await restore(tester);
        await tester.tap(find.widgetWithText(FilledButton, 'Restore anyway'));
        await tester.pumpAndSettle();
        expect(
          find.textContaining('what was there before. Try again.'),
          findsOneWidget,
        );
        expect(find.textContaining('or put back'), findsNothing);
        await tester.pumpWidget(const SizedBox());
      }
    });

    // A copy is filed under its model and nothing else, and a Bluetooth
    // restore checks no more than its size.
    testWidgets('says that a copy does not name its radio', (tester) async {
      await _pump(
        tester,
        backups: FakeCodeplugBackupStore(
          existing: [backup(1, DateTime(2026, 9, 1, 9, 30))],
        ),
      );
      await tester.tap(find.text('Restore a backup'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('2026-09-01 09:30'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('cannot tell one Baofeng UV-5R Mini from another'),
        findsOneWidget,
      );
    });

    testWidgets('cancelling the confirmation touches nothing', (tester) async {
      final harness = await _pump(
        tester,
        backups: FakeCodeplugBackupStore(
          existing: [backup(1, DateTime(2026, 9, 1, 9, 30))],
        ),
      );

      await tester.tap(find.text('Restore a backup'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('2026-09-01 09:30'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
      await tester.pumpAndSettle();

      expect(harness.programmer.readCalls, 0);
      expect(harness.programmer.restored, isEmpty);
    });

    testWidgets('a radio this link cannot write is refused before the read', (
      tester,
    ) async {
      // Old code asked no one: it confirmed, connected, read and backed the
      // radio up, and only the write itself then failed.
      final harness = await _pump(
        tester,
        programmer: _NoWriteProgrammer(),
        backups: FakeCodeplugBackupStore(
          existing: [backup(1, DateTime(2026, 9, 1, 9, 30))],
        ),
      );

      await tester.tap(find.text('Restore a backup'));
      await tester.pumpAndSettle();

      expect((harness.programmer as _NoWriteProgrammer).preflights, 1);
      expect(find.text('2026-09-01 09:30'), findsNothing);
      expect(find.text('Restore to Base radio?'), findsNothing);
      expect(find.textContaining('turned off'), findsWidgets);
      expect(harness.programmer.readCalls, 0);
      expect(harness.programmer.deviceIds, isEmpty);
      expect(harness.programmer.restored, isEmpty);
    });

    testWidgets('a second restore started while one runs is not sent', (
      tester,
    ) async {
      // Regression: _session had no re-entry guard, and _restore awaits the
      // backup list before its sheet opens, with every tile still enabled.
      // Two taps in that window stacked two sheets; answering both started
      // two sessions on one link, the first's teardown cutting the second
      // off mid-write.
      final programmer = _HeldReadProgrammer();
      final store = _SlowListStore(
        existing: [backup(1, DateTime(2026, 9, 1, 9, 30))],
      );
      final harness = await _pump(
        tester,
        programmer: programmer,
        backups: store,
      );

      await tester.tap(find.text('Restore a backup'));
      await tester.pump();
      await tester.tap(find.text('Restore a backup'));
      await tester.pump();
      store.listHold.complete();
      await tester.pumpAndSettle();

      // Two sheets, one over the other. Answer the top one...
      await tester.tap(find.text('2026-09-01 09:30').last);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Restore'));
      await tester.pump();
      expect(harness.programmer.readCalls, 0, reason: 'read is held open');
      // ...then, with that session running, the one beneath. (Its progress
      // bar never settles, so the routes are pumped a fixed time.)
      await tester.pump(const Duration(milliseconds: 500));
      await tester.tap(find.text('2026-09-01 09:30').last);
      await tester.pump(const Duration(milliseconds: 500));
      await tester.tap(find.widgetWithText(FilledButton, 'Restore'));
      await tester.pump(const Duration(milliseconds: 500));

      programmer.readHold.complete();
      await tester.pumpAndSettle();

      expect(harness.programmer.readCalls, 1);
      expect(harness.programmer.restored, hasLength(1));
      expect(harness.backups.saved, hasLength(1));
    });

    testWidgets('one cut off part way says the radio may be half written, '
        'and names the copy taken before it', (tester) async {
      final harness = await _pump(
        tester,
        programmer: _CutOffProgrammer(const RadioTimeoutException()),
        backups: FakeCodeplugBackupStore(
          existing: [backup(1, DateTime(2026, 9, 1, 9, 30))],
        ),
      );

      await tester.tap(find.text('Restore a backup'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('2026-09-01 09:30'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Restore'));
      await tester.pumpAndSettle();

      expect(harness.backups.saved, hasLength(1));
      // The fake store names its second backup (index 1) this way.
      expect(
        find.textContaining(
          'may now hold part of the write and part of what was there '
          'before. Try again, or put back uv-5r-mini_1.bin',
        ),
        findsWidgets,
      );
    });

    group('a UV-82HP backed up while it could only be read as a UV-5R', () {
      const cable = RadioTarget(
        transport: RadioTransport.usb,
        id: '/dev/ttyUSB0',
        name: 'Cable radio',
      );
      // Byte 0 stands in for the firmware string: 0x82 says N82-3, anything
      // else a UV-5R's. Only a UV-82HP may be programmed as one, and
      // nothing else as it, as uv5r::check_firmware decides.
      Future<bool> fits(String modelId, Uint8List image) async =>
          (image[0] == 0x82) == (modelId == uv82hpProfile.id);
      RadioCodeplug savedAsUv5r(int firmware) => RadioCodeplug(
        modelId: uv5rProfile.id,
        image: Uint8List(0x1948)..[0] = firmware,
        readAt: DateTime(2026, 9, 1, 9, 30),
      );

      // Regression: the list kept only backups filed under the chosen
      // model. Under the UV-82HP the HP's old 'uv5r' backups were hidden
      // ("No backups of a Baofeng UV-82HP"); under the UV-5R the model
      // check refused the radio before the pre-restore read.
      testWidgets('is offered, and restored, as the UV-82HP', (tester) async {
        final old = savedAsUv5r(0x82);
        final harness = await _pump(
          tester,
          target: cable,
          initialProfile: uv82hpProfile,
          backups: FakeCodeplugBackupStore(existing: [old]),
          firmwareCheck: fits,
        );

        await tester.tap(find.text('Restore a backup'));
        await tester.pumpAndSettle();
        expect(find.textContaining('saved as the Baofeng UV-5R'), findsOne);
        await tester.tap(find.text('2026-09-01 09:30'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(FilledButton, 'Restore'));
        await tester.pumpAndSettle();

        expect(harness.programmer.restored.single.image, old.image);
        expect(
          harness.backups.saved.single.modelId,
          uv82hpProfile.id,
          reason: 'the safety copy is filed under the model it is',
        );
        expect(find.textContaining('restored'), findsOneWidget);
      });

      testWidgets('a UV-5R\'s own backup is not offered for a UV-82HP', (
        tester,
      ) async {
        await _pump(
          tester,
          target: cable,
          initialProfile: uv82hpProfile,
          backups: FakeCodeplugBackupStore(existing: [savedAsUv5r(0x5)]),
          firmwareCheck: fits,
        );

        await tester.tap(find.text('Restore a backup'));
        await tester.pumpAndSettle();

        expect(
          find.textContaining('No backups of a Baofeng UV-82HP'),
          findsOneWidget,
        );
      });
    });

    testWidgets('only offers backups of this model', (tester) async {
      await _pump(
        tester,
        backups: FakeCodeplugBackupStore(
          existing: [
            RadioCodeplug(
              modelId: uv32Profile.id,
              image: Uint8List(8),
              readAt: DateTime(2026, 9, 1),
            ),
          ],
        ),
      );

      await tester.tap(find.text('Restore a backup'));
      await tester.pumpAndSettle();

      expect(
        find.textContaining('No backups of a Baofeng UV-5R Mini'),
        findsOneWidget,
      );
    });
  });

  group('writing a plan', () {
    const channels = [
      RadioChannel(name: 'W1AW', rxFreqHz: 146940000, txFreqHz: 146340000),
      RadioChannel(name: 'SIMPLEX', rxFreqHz: 146520000, txFreqHz: 146520000),
    ];

    /// A saved plan, there before the screen opens.
    Future<void> seedPlan() async {
      final now = DateTime(2026, 9, 1);
      SharedPreferences.setMockInitialValues({
        'radio_channel_plans_v1': jsonEncode([
          ChannelPlan(
            id: 'plan-1',
            name: 'Local repeaters',
            radioProfileId: uv5rMiniProfile.id,
            channels: channels,
            createdAt: now,
            modifiedAt: now,
          ).toJson(),
        ]),
      });
      _prefs = await SharedPreferences.getInstance();
    }

    Future<void> pickAndConfirm(WidgetTester tester) async {
      await tester.tap(find.text('Write a channel plan'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Local repeaters'));
      await tester.pumpAndSettle();
      expect(find.text('Write to Base radio?'), findsOneWidget);
    }

    testWidgets('with no plans, says where plans come from', (tester) async {
      await _pump(tester);
      await tester.tap(find.text('Write a channel plan'));
      await tester.pumpAndSettle();
      expect(find.textContaining('No channel plans yet'), findsOneWidget);
    });

    testWidgets('on a UV-5G Mini, says which channels a write replaces and '
        'that its GMRS channels stay', (tester) async {
      // Its slots 1-30 are its fixed GMRS plan, which a write now leaves
      // as read; the dialog said every channel was replaced.
      await seedPlan();
      await _pump(tester, initialProfile: uv5gMiniProfile);
      await tester.tap(find.text('Write a channel plan'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Local repeaters'));
      await tester.pumpAndSettle();
      // 2 m channels on a GMRS radio: asked about first.
      await tester.tap(find.text('Write anyway'));
      await tester.pumpAndSettle();
      expect(find.text('Write to Base radio?'), findsOneWidget);

      expect(
        find.textContaining(
          'This replaces memory channels 31-999 on the radio with the 2 in '
          '"Local repeaters". Channels 1-30, its own fixed GMRS channels, '
          'and its other settings are left alone.',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('replaces the 969'), findsNothing);
    });

    // Over Bluetooth a channel write sends the whole image back, so one
    // built on a read that came back blank erased every setting.
    testWidgets('is not built on a read that came back blank', (tester) async {
      await seedPlan();
      final harness = await _pump(tester, programmer: _blankRadio());
      await pickAndConfirm(tester);
      await tester.tap(find.widgetWithText(FilledButton, 'Write'));
      await tester.pumpAndSettle();

      expect(harness.programmer.written, isEmpty);
      expect(harness.backups.saved, isEmpty);
      expect(find.textContaining('sent back blank memory'), findsOneWidget);
    });

    testWidgets('asks first, and a cancel touches nothing', (tester) async {
      await seedPlan();
      final harness = await _pump(tester);
      await pickAndConfirm(tester);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      expect(harness.programmer.readCalls, 0);
      expect(harness.programmer.written, isEmpty);
      expect(harness.backups.saved, isEmpty);
    });

    testWidgets('a radio this link cannot write is refused before the read', (
      tester,
    ) async {
      // Old code confirmed, connected, read and backed the radio up; only
      // the write then failed, with Rust's error text.
      await seedPlan();
      final harness = await _pump(tester, programmer: _NoWriteProgrammer());
      await tester.tap(find.text('Write a channel plan'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Local repeaters'));
      await tester.pumpAndSettle();

      expect(find.text('Write to Base radio?'), findsNothing);
      expect(find.textContaining('turned off'), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);
      expect(harness.programmer.readCalls, 0);
      expect(harness.programmer.deviceIds, isEmpty);
      expect(harness.programmer.written, isEmpty);
      expect(harness.backups.saved, isEmpty);
    });

    testWidgets('reads and backs up before it writes, to this radio', (
      tester,
    ) async {
      await seedPlan();
      final harness = await _pump(tester);
      await pickAndConfirm(tester);
      await tester.tap(find.widgetWithText(FilledButton, 'Write'));
      await tester.pumpAndSettle();

      expect(harness.programmer.readCalls, 1);
      expect(harness.backups.saved, hasLength(1));
      expect(harness.programmer.written.single, channels);
      expect(harness.programmer.deviceIds.toSet(), {_ble.id});
      expect(
        find.textContaining(
          'The radio now holds the 2 channels from "Local repeaters"',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('is saved as'), findsOneWidget);
    });

    testWidgets('a radio list that cannot be saved does not undo the write', (
      tester,
    ) async {
      // The list save ran inside the session's try: a failure there, after
      // a verified write, showed "The radio did not finish." and dropped
      // the line naming the backup.
      await seedPlan();
      final harness = await _pump(
        tester,
        savedRadioStore: _FailingSavedRadioStore.new,
      );
      await pickAndConfirm(tester);
      await tester.tap(find.widgetWithText(FilledButton, 'Write'));
      await tester.pumpAndSettle();

      expect(harness.programmer.written.single, channels);
      expect(find.textContaining('is saved as'), findsOneWidget);
      expect(find.textContaining('did not finish'), findsNothing);
    });

    testWidgets('a channel this radio cannot tune is refused before a read', (
      tester,
    ) async {
      // 46.940 is 146.940 with a digit dropped. It used to be written as a
      // channel the radio cannot use; out of the encoder's range, it failed
      // only after the read and backup, as "The radio did not finish."
      final now = DateTime(2026, 9, 1);
      SharedPreferences.setMockInitialValues({
        'radio_channel_plans_v1': jsonEncode([
          ChannelPlan(
            id: 'typo',
            name: 'Typo',
            radioProfileId: uv5rMiniProfile.id,
            channels: const [
              RadioChannel(
                name: 'OK',
                rxFreqHz: 146520000,
                txFreqHz: 146520000,
              ),
              RadioChannel(
                name: 'W1AW',
                rxFreqHz: 46940000,
                txFreqHz: 46340000,
              ),
            ],
            createdAt: now,
            modifiedAt: now,
          ).toJson(),
        ]),
      });
      _prefs = await SharedPreferences.getInstance();
      final harness = await _pump(tester, planId: 'typo');

      await tester.tap(find.widgetWithText(FilledButton, 'Write'));
      await tester.pumpAndSettle();

      expect(find.text('Write to Base radio?'), findsNothing);
      expect(
        find.textContaining('Channel 2 of "Typo" (W1AW): Receive 46.940 MHz'),
        findsOneWidget,
      );
      expect(
        find.textContaining('Nothing was read or written'),
        findsOneWidget,
      );
      expect(harness.programmer.readCalls, 0);
      expect(harness.backups.saved, isEmpty);
    });

    group('a channel transmitting outside the factory range', () {
      // Only the memory ranges were checked, so a plan transmitting on
      // 156.8 MHz (receive coverage, not the 2 m allocation) was written
      // with the usual confirmation and nothing to say what it held.
      Future<_Harness> pumpOffBand(WidgetTester tester) async {
        final now = DateTime(2026, 9, 1);
        SharedPreferences.setMockInitialValues({
          'radio_channel_plans_v1': jsonEncode([
            ChannelPlan(
              id: 'offband',
              name: 'Offband',
              radioProfileId: uv5rMiniProfile.id,
              channels: const [
                RadioChannel(
                  name: 'OK',
                  rxFreqHz: 146520000,
                  txFreqHz: 146520000,
                ),
                RadioChannel(
                  name: 'MARINE',
                  rxFreqHz: 156800000,
                  txFreqHz: 156800000,
                ),
                RadioChannel(
                  name: 'NOAA',
                  rxFreqHz: 162550000,
                  txFreqHz: 162550000,
                  rxOnly: true,
                ),
              ],
              createdAt: now,
              modifiedAt: now,
            ).toJson(),
          ]),
        });
        _prefs = await SharedPreferences.getInstance();
        final harness = await _pump(tester, planId: 'offband');
        await tester.tap(find.widgetWithText(FilledButton, 'Write'));
        await tester.pumpAndSettle();
        return harness;
      }

      testWidgets('is named, and No writes nothing', (tester) async {
        final harness = await pumpOffBand(tester);

        expect(find.text('Transmit outside the factory range?'), findsOne);
        expect(
          find.textContaining('2. MARINE: transmits on 156.800 MHz'),
          findsOneWidget,
        );
        // Receive-only and in-range channels are not named.
        expect(find.textContaining('NOAA:'), findsNothing);
        expect(find.textContaining('OK:'), findsNothing);
        expect(find.text('Write to Base radio?'), findsNothing);

        await tester.tap(find.text('No'));
        await tester.pumpAndSettle();
        expect(find.text('Write to Base radio?'), findsNothing);
        expect(harness.programmer.readCalls, 0);
        expect(harness.programmer.written, isEmpty);
      });

      testWidgets('is written once the owner says so', (tester) async {
        final harness = await pumpOffBand(tester);
        await tester.tap(find.text('Write anyway'));
        await tester.pumpAndSettle();
        expect(find.text('Write to Base radio?'), findsOneWidget);
        await tester.tap(
          find.descendant(
            of: find.byType(AlertDialog),
            matching: find.widgetWithText(FilledButton, 'Write'),
          ),
        );
        await tester.pumpAndSettle();
        expect(harness.programmer.written.single, hasLength(3));
      });
    });

    testWidgets('a frequency finer than 10 Hz is refused before a read', (
      tester,
    ) async {
      // Saved before the editor checked, it reached the codec, which
      // refuses it -- after the read and backup.
      final now = DateTime(2026, 9, 1);
      SharedPreferences.setMockInitialValues({
        'radio_channel_plans_v1': jsonEncode([
          ChannelPlan(
            id: 'fine',
            name: 'Fine',
            radioProfileId: uv5rMiniProfile.id,
            channels: const [
              RadioChannel(
                name: 'ODD',
                rxFreqHz: 146520005,
                txFreqHz: 146520005,
              ),
            ],
            createdAt: now,
            modifiedAt: now,
          ).toJson(),
        ]),
      });
      _prefs = await SharedPreferences.getInstance();
      final harness = await _pump(tester, planId: 'fine');

      await tester.tap(find.widgetWithText(FilledButton, 'Write'));
      await tester.pumpAndSettle();

      expect(find.text('Write to Base radio?'), findsNothing);
      expect(
        find.textContaining('Channel 1 of "Fine" (ODD): Receive 146.520005'),
        findsOneWidget,
      );
      expect(harness.programmer.readCalls, 0);
      expect(harness.backups.saved, isEmpty);
    });

    testWidgets('a failed read writes nothing, and says so', (tester) async {
      await seedPlan();
      final harness = await _pump(
        tester,
        programmer: FakeRadioProgrammer(
          error: const RadioTimeoutException('The radio stopped answering.'),
        ),
      );
      await pickAndConfirm(tester);
      await tester.tap(find.widgetWithText(FilledButton, 'Write'));
      await tester.pumpAndSettle();

      expect(harness.programmer.written, isEmpty);
      expect(harness.backups.saved, isEmpty);
      expect(find.textContaining('stopped answering'), findsWidgets);
    });

    testWidgets('cut off part way, says so and names the backup', (
      tester,
    ) async {
      // Regression: a link lost mid-write showed only "The radio stopped
      // responding… try again", with nothing about the mixed old and new
      // memory it may have left, or the copy saved seconds before.
      await seedPlan();
      final harness = await _pump(
        tester,
        programmer: _CutOffProgrammer(const RadioTimeoutException()),
      );
      await pickAndConfirm(tester);
      await tester.tap(find.widgetWithText(FilledButton, 'Write'));
      await tester.pumpAndSettle();

      expect(harness.backups.saved, hasLength(1));
      final errors = tester
          .widgetList<Text>(find.textContaining('stopped responding'))
          .toList();
      expect(errors, hasLength(1), reason: 'the inline error is not repeated');
      expect(find.byType(SnackBar), findsNothing);
      final error = errors.single.data!;
      expect(error, contains('may now hold part of the write'));
      expect(error, contains('uv-5r-mini_0.bin'));
      expect(error, contains('"Restore a backup"'));
    });

    testWidgets('a cable pulled out mid-write, which the desktop port reports '
        'as an error rather than a timeout, still says the radio may be '
        'half written', (tester) async {
      // rust/src/serial.rs answers a port at end of file (a tty whose cable
      // was pulled) with an error at once, where it used to spin until the
      // step deadline and report a timeout. The bridge raises that error as
      // an AnyhowException, which the cable driver passes on untranslated.
      await seedPlan();
      final harness = await _pump(
        tester,
        programmer: _CutOffProgrammer(
          AnyhowException('the serial port closed after 0 of 1 bytes'),
        ),
      );
      await pickAndConfirm(tester);
      await tester.tap(find.widgetWithText(FilledButton, 'Write'));
      await tester.pumpAndSettle();

      expect(harness.backups.saved, hasLength(1));
      final error = tester
          .widgetList<Text>(find.textContaining('did not finish'))
          .first
          .data!;
      expect(error, contains('may now hold part of the write'));
      expect(error, contains('uv-5r-mini_0.bin'));
    });

    testWidgets('a refused block names the backup without repeating the '
        'warning its own text gives', (tester) async {
      await seedPlan();
      await _pump(
        tester,
        programmer: _CutOffProgrammer(
          const RadioProtocolException('Partly written; restore your backup.'),
        ),
      );
      await pickAndConfirm(tester);
      await tester.tap(find.widgetWithText(FilledButton, 'Write'));
      await tester.pumpAndSettle();

      expect(
        find.textContaining(
          'The copy taken just before the write is uv-5r-mini_0.bin',
        ),
        findsWidgets,
      );
      expect(find.textContaining('may now hold part'), findsNothing);
    });

    // Regression: the Bluetooth programmer's mid-write timeout already said
    // the radio may be partly written and to restore the backup, and the
    // screen appended its own copy of that warning — the user read it twice.
    // Each transport's programmer now throws RadioTimeoutException.midWrite
    // (tested with each programmer); the screen adds only the backup's name.
    for (final (target, profile, backupName) in [
      (_ble, uv5rMiniProfile, '${uv5rMiniProfile.id}_0.bin'),
      (
        const RadioTarget(
          transport: RadioTransport.usb,
          id: '/dev/ttyUSB0',
          name: 'Cable radio',
        ),
        uv5rProfile,
        '${uv5rProfile.id}_0.bin',
      ),
    ]) {
      testWidgets('a ${target.transport.name} radio lost mid-write gives the '
          'warning once, and names the backup', (tester) async {
        final now = DateTime(2026, 9, 1);
        SharedPreferences.setMockInitialValues({
          'radio_channel_plans_v1': jsonEncode([
            ChannelPlan(
              id: 'plan-1',
              name: 'Local repeaters',
              radioProfileId: profile.id,
              channels: channels,
              createdAt: now,
              modifiedAt: now,
            ).toJson(),
          ]),
        });
        _prefs = await SharedPreferences.getInstance();
        final harness = await _pump(
          tester,
          target: target,
          initialProfile: profile,
          planId: 'plan-1',
          programmer: _CutOffProgrammer(RadioTimeoutException.midWrite(0x1000)),
        );
        await tester.tap(find.widgetWithText(FilledButton, 'Write'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(FilledButton, 'Write').last);
        await tester.pumpAndSettle();

        expect(harness.backups.saved, hasLength(1));
        final error = tester
            .widgetList<Text>(find.textContaining('stopped responding'))
            .first
            .data!;
        expect(error, contains('while writing 0x1000'));
        expect('may now hold'.allMatches(error), hasLength(1), reason: error);
        expect('partly written'.allMatches(error), hasLength(1));
        expect(find.textContaining('part of the write'), findsNothing);
        expect(find.textContaining('Try again'), findsNothing);
        expect(
          error,
          contains('The copy taken just before the write is $backupName'),
        );
        expect(error, contains('"Restore a backup"'));
      });
    }

    // Regression: it read as any other lost radio, "try again", saying
    // nothing of a write that had all gone out and may well be there.
    testWidgets('lost while the write is checked, says it had all been sent', (
      tester,
    ) async {
      for (final (lost, says) in <(Object, String)>[
        (const RadioTimeoutException(), 'stopped responding'),
        // Or answered with something else than what was asked for.
        (const RadioProtocolException(), 'did not answer the way'),
      ]) {
        await seedPlan();
        await _pump(
          tester,
          programmer: _CutOffProgrammer(lost, at: RadioProgressStage.verifying),
        );
        await pickAndConfirm(tester);
        await tester.tap(find.widgetWithText(FilledButton, 'Write'));
        await tester.pumpAndSettle();
        final error = tester
            .widgetList<Text>(find.textContaining(says))
            .first
            .data!;
        expect(error, contains('Everything had been sent'), reason: says);
        // Not to read the radio: no read shows its transmit limits.
        expect(error, contains('Do the same again'));
        expect(error, contains('uv-5r-mini_0.bin'));
        expect(error, isNot(contains('part of the write')));
        await tester.pumpWidget(const SizedBox());
      }
    });

    // Its own words say not to use the radio like that. That some of it was
    // not checked would only take the edge off them.
    testWidgets('read back wrong, says so and which copy to restore', (
      tester,
    ) async {
      await seedPlan();
      await _pump(
        tester,
        programmer: _CutOffProgrammer(
          RadioMismatchException(0x1000),
          at: RadioProgressStage.verifying,
        ),
      );
      await pickAndConfirm(tester);
      await tester.tap(find.widgetWithText(FilledButton, 'Write'));
      await tester.pumpAndSettle();
      final error = tester
          .widgetList<Text>(find.textContaining('does not hold what was'))
          .first
          .data!;
      expect(error, contains('Restore your backup before using it.'));
      expect(error, contains('uv-5r-mini_0.bin'));
      expect(error, isNot(contains('Everything had been sent')));
    });

    // The channels go on all the same over a cable, which sends no more than
    // those. But a restore refuses a copy like that, so it is no way back.
    testWidgets('a copy without settings is not called a way back', (
      tester,
    ) async {
      const cable = RadioTarget(
        transport: RadioTransport.usb,
        id: '/dev/ttyUSB0',
        name: 'UV-5R',
      );
      final now = DateTime(2026, 9, 1);
      Future<void> write(FakeRadioProgrammer programmer) async {
        SharedPreferences.setMockInitialValues({
          'radio_channel_plans_v1': jsonEncode([
            ChannelPlan(
              id: 'plan-1',
              name: 'Local repeaters',
              radioProfileId: uv5rProfile.id,
              channels: channels,
              createdAt: now,
              modifiedAt: now,
            ).toJson(),
          ]),
        });
        _prefs = await SharedPreferences.getInstance();
        final harness = await _pump(
          tester,
          target: cable,
          initialProfile: uv5rProfile,
          planId: 'plan-1',
          // Channels, and 0xFF from the last block on.
          programmer: programmer
            ..image = (Uint8List(0x1948)..fillRange(0x1808, 0x1948, 0xFF)),
        );
        await tester.tap(find.widgetWithText(FilledButton, 'Write'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(FilledButton, 'Write').last);
        await tester.pumpAndSettle();
        expect(harness.backups.saved, hasLength(1));
      }

      await write(FakeRadioProgrammer());
      expect(
        find.textContaining(
          'Its channels were saved first. Its settings had read as blank.',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('is saved as'), findsNothing);
      await tester.pumpWidget(const SizedBox());

      await write(_CutOffProgrammer(const RadioTimeoutException()));
      expect(find.textContaining('there before. Try again.'), findsWidgets);
      expect(find.textContaining('or put back'), findsNothing);
    });

    testWidgets('a failed read adds nothing about a partial write', (
      tester,
    ) async {
      await seedPlan();
      await _pump(
        tester,
        programmer: FakeRadioProgrammer(error: const RadioTimeoutException()),
      );
      await pickAndConfirm(tester);
      await tester.tap(find.widgetWithText(FilledButton, 'Write'));
      await tester.pumpAndSettle();

      expect(find.textContaining('stopped responding'), findsWidgets);
      expect(find.textContaining('part of the write'), findsNothing);
    });

    group('a plan too big for the radio', () {
      // A UV-5R Mini plan (999 slots) on a cable UV-5R (128). It used to be
      // read and backed up, and only then refused by the encoder as "The
      // radio did not finish."
      const cable = RadioTarget(
        transport: RadioTransport.usb,
        id: '/dev/ttyUSB0',
        name: 'UV-5R',
      );

      Future<void> seedBigPlan() async {
        final now = DateTime(2026, 9, 1);
        SharedPreferences.setMockInitialValues({
          'radio_channel_plans_v1': jsonEncode([
            ChannelPlan(
              id: 'big',
              name: 'Everything',
              radioProfileId: uv5rMiniProfile.id,
              channels: [
                for (var i = 0; i < 129; i++)
                  RadioChannel(
                    name: 'CH$i',
                    rxFreqHz: 146000000 + i * 12500,
                    txFreqHz: 146000000 + i * 12500,
                  ),
              ],
              createdAt: now,
              modifiedAt: now,
            ).toJson(),
          ]),
        });
        _prefs = await SharedPreferences.getInstance();
      }

      testWidgets('is refused before anything is read, naming both counts', (
        tester,
      ) async {
        await seedBigPlan();
        final harness = await _pump(
          tester,
          target: cable,
          initialProfile: uv5rProfile,
          planId: 'big',
        );
        expect(find.text(uv5rProfile.displayName), findsOneWidget);

        await tester.tap(find.widgetWithText(FilledButton, 'Write'));
        await tester.pumpAndSettle();

        expect(find.text('Write to UV-5R?'), findsNothing);
        expect(
          find.textContaining(
            '"Everything" has 129 channels; a ${uv5rProfile.displayName} '
            'holds 128',
          ),
          findsOneWidget,
        );
        expect(harness.programmer.readCalls, 0);
        expect(harness.backups.saved, isEmpty);
        expect(harness.programmer.written, isEmpty);
      });

      testWidgets('is shown but cannot be picked from the list', (
        tester,
      ) async {
        await seedBigPlan();
        final harness = await _pump(
          tester,
          target: cable,
          initialProfile: uv5rProfile,
        );
        await tester.tap(find.text('Write a channel plan'));
        await tester.pumpAndSettle();

        expect(
          find.textContaining('129 channels · this radio holds 128'),
          findsOneWidget,
        );
        await tester.tap(find.text('Everything'));
        await tester.pumpAndSettle();
        expect(find.text('Write to UV-5R?'), findsNothing);
        expect(harness.programmer.readCalls, 0);
      });
    });

    testWidgets('opened to take a plan, offers it first', (tester) async {
      await seedPlan();
      final harness = await _pump(tester, planId: 'plan-1');
      expect(find.text('Write "Local repeaters"'), findsOneWidget);

      await tester.tap(find.widgetWithText(FilledButton, 'Write'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Write').last);
      await tester.pumpAndSettle();

      expect(harness.programmer.written.single, channels);
    });

    testWidgets('a plan that has gone is simply not offered', (tester) async {
      await _pump(tester, planId: 'plan-deleted');
      expect(find.textContaining('Write "'), findsNothing);
      expect(find.text('Write a channel plan'), findsOneWidget);
    });
  });

  testWidgets('forgetting a saved radio removes it and leaves', (tester) async {
    final harness = await _pump(tester, behindLauncher: true);
    await harness.container
        .read(savedRadiosProvider.notifier)
        .touch(target: _ble, seenAt: DateTime(2026, 9, 1));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Device menu'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Forget'));
    await tester.pumpAndSettle();
    // Asked first, as every other forget in the app is.
    expect(find.text('Forget Base radio?'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Forget'));
    await tester.pumpAndSettle();

    expect(harness.container.read(savedRadiosProvider), isEmpty);
    expect(find.byType(RadioDeviceScreen), findsNothing);
    expect(find.textContaining('Removed Base radio'), findsOneWidget);
  });

  testWidgets('a cancelled forget keeps the radio and the screen', (
    tester,
  ) async {
    final harness = await _pump(tester, behindLauncher: true);
    await harness.container
        .read(savedRadiosProvider.notifier)
        .touch(target: _ble, seenAt: DateTime(2026, 9, 1));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Device menu'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Forget'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
    await tester.pumpAndSettle();

    expect(harness.container.read(savedRadiosProvider), hasLength(1));
    expect(find.byType(RadioDeviceScreen), findsOneWidget);
    expect(find.textContaining('Removed'), findsNothing);
  });

  testWidgets('will not be left while a session is running', (tester) async {
    final hold = Completer<void>();
    final programmer = FakeRadioProgrammer()..hold = hold;
    await _pump(tester, programmer: programmer, behindLauncher: true);

    await tester.tap(find.text('Check it answers'));
    await tester.pump();
    expect(find.text('Asking the radio to answer…'), findsOneWidget);

    await tester.pageBack();
    await tester.pump();

    expect(find.byType(RadioDeviceScreen), findsOneWidget);
    expect(find.textContaining('Wait for the radio to finish'), findsOneWidget);

    expect(
      find.byTooltip('Dismiss ad'),
      findsNothing,
      reason: 'it leads out of the app',
    );
    hold.complete();
    await tester.pumpAndSettle();
    expect(find.byTooltip('Dismiss ad'), findsOneWidget);
    expect(
      find.textContaining('confirms the family rather than'),
      findsOneWidget,
    );
  });

  group('transmit limits', () {
    const cable = RadioTarget(
      transport: RadioTransport.usb,
      id: '/dev/ttyUSB0',
      name: 'UV-5R',
    );
    final widened = RadioBandLimits.widenedFor(uv5rProfile)!;

    /// Tick the acknowledgement and confirm it.
    Future<void> acknowledge(WidgetTester tester) async {
      expect(find.text('Widen the transmit range?'), findsOneWidget);
      await tester.ensureVisible(find.byType(Checkbox));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(Checkbox));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Enable'));
      await tester.pumpAndSettle();
    }

    /// A record as this version keeps one: what a radio held, and what this
    /// app then set it to.
    Map<String, dynamic> record(
      RadioBandLimits limits, {
      RadioBandLimits? setTo,
      int day = 20,
    }) => {
      ...limits.toJson(),
      'readAt': DateTime(2026, 9, day, 14, 2).toUtc().toIso8601String(),
      'setTo': (setTo ?? limits.widenedBy(widened)).toJson(),
    };

    /// A device that has kept [records] of UV-5Rs, and [earlier] from before:
    /// one set of limits for each model, the first radio's.
    InMemorySettingsStore kept(
      List<Map<String, dynamic>> records, {
      Map<String, RadioBandLimits> earlier = const {},
    }) => InMemorySettingsStore({
      if (records.isNotEmpty)
        OriginalBandLimitsNotifier.key: jsonEncode({uv5rProfile.id: records}),
      if (earlier.isNotEmpty)
        OriginalBandLimitsNotifier.keyV1: jsonEncode({
          for (final MapEntry(key: id, value: limits) in earlier.entries)
            id: {
              ...limits.toJson(),
              'readAt': DateTime(2026, 8, 1, 9).toUtc().toIso8601String(),
            },
        }),
      TxUnlockNotifier.key: jsonEncode({uv5rProfile.id: true}),
    });

    /// Go through "Put back", saying the radio had [which] if it asks.
    Future<void> putBack(WidgetTester tester, {RadioBandLimits? which}) async {
      await tester.tap(find.text('Put back its original transmit limits'));
      await tester.pumpAndSettle();
      if (which != null) {
        expect(find.text('Which limits did this radio have?'), findsOneWidget);
        await tester.tap(find.text(which.label));
        await tester.pumpAndSettle();
      }
      expect(find.text('Put back its transmit limits?'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Put back'));
      await tester.pumpAndSettle();
    }

    Future<void> widen(WidgetTester tester) async {
      await tester.tap(find.text('Widen its transmit limits'));
      await tester.pumpAndSettle();
      await acknowledge(tester);
    }

    RadioBandLimits mhz(int vLow, int vHigh, int uLow, int uHigh) =>
        RadioBandLimits(
          vhf: BandLimit(txEnabled: true, lowerMhz: vLow, upperMhz: vHigh),
          uhf: BandLimit(txEnabled: true, lowerMhz: uLow, upperMhz: uHigh),
        );

    /// Wider than this app ever sets: a radio with a MARS/CAP modification.
    final opened = mhz(108, 199, 350, 550);

    testWidgets(
      'a cable radio that stores them offers to widen them, and says it '
      'is unconfirmed',
      (tester) async {
        await _pump(tester, target: cable);
        expect(find.text('Widen its transmit limits'), findsOneWidget);
        expect(
          find.textContaining('To VHF 130–179 MHz and UHF 400–520 MHz'),
          findsOneWidget,
        );
        expect(
          find.textContaining('Not yet confirmed on a real radio'),
          findsOneWidget,
        );
        expect(
          find.text('Put back its original transmit limits'),
          findsNothing,
          reason: 'nothing has been kept to put back',
        );
      },
    );

    testWidgets('a radio with none to set offers nothing', (tester) async {
      await _pump(tester);
      expect(find.text('Widen its transmit limits'), findsNothing);
    });

    testWidgets('widening asks first, and a cancel touches nothing', (
      tester,
    ) async {
      final harness = await _pump(tester, target: cable);
      await tester.tap(find.text('Widen its transmit limits'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      expect(harness.programmer.readCalls, 0);
      expect(harness.programmer.writtenLimits, isEmpty);
    });

    testWidgets(
      'widening backs the radio up, keeps what it had, writes, and turns '
      'the wider suggestions on',
      (tester) async {
        final harness = await _pump(tester, target: cable);
        await tester.tap(find.text('Widen its transmit limits'));
        await tester.pumpAndSettle();
        await acknowledge(tester);

        expect(harness.backups.saved, hasLength(1));
        expect(harness.programmer.writtenLimits, [widened]);
        expect(harness.programmer.deviceIds.toSet(), {cable.id});
        expect(
          find.textContaining('Widened to VHF 130–179 MHz'),
          findsOneWidget,
        );
        expect(find.textContaining('It had VHF 136–174 MHz'), findsOneWidget);

        final kept = await harness.container
            .read(originalBandLimitsProvider.future)
            .then((all) => all[uv5rProfile.id]);
        expect(kept!.single.limits, stockBandLimits);
        final unlocks = await harness.container.read(txUnlockProvider.future);
        expect(unlocks[uv5rProfile.id], isTrue);
        // And the way back is on offer.
        expect(
          find.text('Put back its original transmit limits'),
          findsOneWidget,
        );
      },
    );

    // Regression: all three were at the top of the list, and on a phone the
    // transmit limits are a scroll below it. A radio was being written with
    // nothing on the screen to say so.
    testWidgets('on a phone, widening shows how it goes and how it went', (
      tester,
    ) async {
      final programmer = _HeldReadProgrammer();
      await _pump(tester, target: cable, programmer: programmer);
      tester.view.physicalSize = const Size(400, 800);
      await tester.pumpAndSettle();

      Future<void> widen() async {
        await tester.scrollUntilVisible(
          find.text('Widen its transmit limits'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(find.text('Widen its transmit limits'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.byType(CheckboxListTile));
        await tester.pumpAndSettle();
        await tester.tap(find.byType(CheckboxListTile));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(FilledButton, 'Enable'));
        // Not settled: the bar that shows it is working never is.
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
      }

      await widen();
      expect(
        find.byType(LinearProgressIndicator).hitTestable(),
        findsOneWidget,
        reason: 'the radio is being read, and must not be unplugged',
      );

      programmer.limitWriteError = const RadioProtocolException('Cut off.');
      programmer.readHold.complete();
      await tester.pumpAndSettle();
      expect(find.textContaining('Cut off.').hitTestable(), findsOneWidget);

      programmer.limitWriteError = null;
      await widen();
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Widened to VHF 130–179 MHz').hitTestable(),
        findsOneWidget,
      );
      expect(find.textContaining('Cut off.'), findsNothing);
    });

    testWidgets('a radio already that wide is left as it is', (tester) async {
      final programmer = FakeRadioProgrammer()..bandLimits = widened;
      final harness = await _pump(
        tester,
        target: cable,
        programmer: programmer,
      );
      await tester.tap(find.text('Widen its transmit limits'));
      await tester.pumpAndSettle();
      await acknowledge(tester);

      expect(programmer.writtenLimits, isEmpty);
      expect(find.textContaining('already VHF 130–179 MHz'), findsOneWidget);
      expect(
        await harness.container.read(originalBandLimitsProvider.future),
        isEmpty,
        reason: 'widened limits are not the ones to go back to',
      );
    });

    testWidgets(
      'a write that fails says so, and still keeps what the radio had',
      (tester) async {
        final programmer = FakeRadioProgrammer()
          ..limitWriteError = const RadioProtocolException(
            'The radio does not hold what was written at 0x1fc0. Restore '
            'your backup before using it.',
          );
        final harness = await _pump(
          tester,
          target: cable,
          programmer: programmer,
        );
        await tester.tap(find.text('Widen its transmit limits'));
        await tester.pumpAndSettle();
        await acknowledge(tester);

        expect(find.textContaining('Restore your backup'), findsWidgets);
        expect(harness.backups.saved, hasLength(1));
        final kept = await harness.container
            .read(originalBandLimitsProvider.future)
            .then((all) => all[uv5rProfile.id]);
        expect(kept!.single.limits, stockBandLimits);
        final unlocks = await harness.container.read(txUnlockProvider.future);
        expect(
          unlocks[uv5rProfile.id],
          isNot(isTrue),
          reason: 'suggestions stay narrow until the radio is widened',
        );
      },
    );

    testWidgets(
      'putting them back asks, backs up, writes what was kept, and turns '
      'the wider suggestions off',
      (tester) async {
        final programmer = FakeRadioProgrammer()..bandLimits = widened;
        final harness = await _pump(
          tester,
          target: cable,
          programmer: programmer,
          settings: kept([record(stockBandLimits)]),
        );
        expect(
          find.textContaining('VHF 136–174 MHz and UHF 400–520 MHz: what a'),
          findsOneWidget,
        );
        await putBack(tester);

        expect(harness.backups.saved, hasLength(1));
        expect(programmer.writtenLimits, [stockBandLimits]);
        expect(
          find.textContaining(
            'Put back to ${stockBandLimits.label}, and read back. It had '
            '${widened.label}.',
          ),
          findsOneWidget,
        );
        final unlocks = await harness.container.read(txUnlockProvider.future);
        expect(unlocks[uv5rProfile.id], isFalse);
      },
    );

    testWidgets('a radio that has its own limits back already is left as it '
        'is', (tester) async {
      for (final (original, settings, wide) in [
        (stockBandLimits, kept([record(stockBandLimits)]), false),
        // Open further than this app goes, and suggestions stay so too.
        (opened, kept([], earlier: {uv5rProfile.id: opened}), true),
      ]) {
        final programmer = FakeRadioProgrammer()..bandLimits = original;
        final harness = await _pump(
          tester,
          target: cable,
          programmer: programmer,
          settings: settings,
        );
        await putBack(tester);

        expect(programmer.writtenLimits, isEmpty);
        expect(
          find.textContaining(
            'already ${original.label}. Nothing was written.',
          ),
          findsOneWidget,
        );
        final unlocks = await harness.container.read(txUnlockProvider.future);
        expect(unlocks[uv5rProfile.id], wide);
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('a cancelled put-back touches nothing', (tester) async {
      final harness = await _pump(
        tester,
        target: cable,
        settings: kept([record(stockBandLimits)]),
      );
      await tester.tap(find.text('Put back its original transmit limits'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(harness.programmer.readCalls, 0);
      expect(harness.programmer.writtenLimits, isEmpty);
    });

    // Regression: one record was kept per model, the first, though a cable
    // radio names only its model. The second radio's own limits were never
    // kept, and "Put back" wrote the first one's into it.
    testWidgets('two radios of one model each get their own limits back', (
      tester,
    ) async {
      final settings = InMemorySettingsStore();
      final regional = mhz(144, 148, 420, 450);
      final second = FakeRadioProgrammer()..bandLimits = regional;
      for (final radio in [FakeRadioProgrammer(), second]) {
        await tester.pumpWidget(const SizedBox());
        await _pump(
          tester,
          target: cable,
          programmer: radio,
          settings: settings,
        );
        await widen(tester);
        expect(radio.bandLimits, widened);
      }

      // It cannot say which radio it has, so it asks, showing both.
      await putBack(tester, which: regional);
      expect(second.writtenLimits, [widened, regional]);
      expect(
        find.textContaining('Put back to VHF 144–148 MHz'),
        findsOneWidget,
      );
    });

    testWidgets('dismissing the question of which limits touches nothing', (
      tester,
    ) async {
      final harness = await _pump(
        tester,
        target: cable,
        settings: kept([
          record(stockBandLimits),
          record(mhz(144, 148, 420, 450), day: 21),
        ]),
      );
      await tester.tap(find.text('Put back its original transmit limits'));
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      expect(find.text('Put back its transmit limits?'), findsNothing);
      expect(harness.programmer.readCalls, 0);
      expect(harness.programmer.writtenLimits, isEmpty);
    });

    // Regression: the app's own range was written over whatever the radio
    // held, so widening one already opened up for MARS or CAP use took
    // away what it could reach.
    testWidgets('a radio opened up wider than this app goes is not narrowed '
        'by widening it', (tester) async {
      final programmer = FakeRadioProgrammer()..bandLimits = opened;
      final harness = await _pump(
        tester,
        target: cable,
        programmer: programmer,
      );
      await widen(tester);

      expect(programmer.writtenLimits, isEmpty);
      expect(programmer.bandLimits, opened);
      expect(
        find.textContaining('already VHF 108–199 MHz and UHF 350–550 MHz'),
        findsOneWidget,
      );
      expect(
        await harness.container.read(originalBandLimitsProvider.future),
        isEmpty,
      );
    });

    testWidgets('a radio wider at one edge keeps that edge', (tester) async {
      final programmer = FakeRadioProgrammer()
        ..bandLimits = mhz(108, 174, 400, 520);
      await _pump(tester, target: cable, programmer: programmer);
      await widen(tester);

      expect(programmer.writtenLimits, [mhz(108, 179, 400, 520)]);
      expect(find.textContaining('Widened to VHF 108–179 MHz'), findsOneWidget);

      // And comes back to what it was, open edge included.
      await putBack(tester);
      expect(programmer.bandLimits, mhz(108, 174, 400, 520));
    });

    // Regression: "Put back" wrote a kept record over whatever the radio
    // held, so one radio's factory limits could close another that its
    // owner had opened up for emergency use.
    testWidgets('limits this app did not set are never narrowed', (
      tester,
    ) async {
      final small = mhz(136, 174, 400, 480);
      for (final (original, held) in [
        // A radio that was never widened, with one band as the kept radio
        // had it and the other at this app's range, as most of these come.
        (small, stockBandLimits),
        // Narrower than the kept radio, but for one edge.
        (stockBandLimits, mhz(144, 148, 350, 450)),
        (stockBandLimits, opened),
        // Open at one edge only.
        (stockBandLimits, mhz(130, 179, 350, 520)),
        // Opened up by hand to where a widening would have left another.
        (stockBandLimits, mhz(108, 179, 400, 520)),
      ]) {
        final programmer = FakeRadioProgrammer()..bandLimits = held;
        final harness = await _pump(
          tester,
          target: cable,
          programmer: programmer,
          settings: kept([
            record(original),
            record(mhz(108, 174, 400, 520), day: 21),
          ]),
        );
        await tester.tap(find.text('Put back its original transmit limits'));
        await tester.pumpAndSettle();
        await tester.tap(find.text(original.label));
        await tester.pumpAndSettle();
        expect(
          find.textContaining('MARS or CAP'),
          findsOneWidget,
          reason: 'the question says who should not go on',
        );
        await tester.tap(find.widgetWithText(FilledButton, 'Put back'));
        await tester.pumpAndSettle();

        expect(programmer.writtenLimits, isEmpty, reason: held.label);
        expect(programmer.bandLimits, held);
        expect(
          find.textContaining(
            'Nothing was written. This radio holds ${held.label}, which is '
            'not what this app sets one that had ${original.label} to',
          ),
          findsOneWidget,
        );
        // The first looks like a widening cut off between its bands, which
        // nothing can rule out. No other does.
        expect(
          find.textContaining('cut off part way'),
          held == stockBandLimits ? findsOneWidget : findsNothing,
          reason: held.label,
        );
        // A restore narrows nothing, so it is no way to these either.
        expect(
          find.textContaining('restore a copy of it from then'),
          findsNothing,
          reason: held.label,
        );
        final unlocks = await harness.container.read(txUnlockProvider.future);
        expect(
          unlocks[uv5rProfile.id],
          isTrue,
          reason: 'the radio is as wide as it was, so suggestions are too',
        );
        await tester.pumpWidget(const SizedBox());
      }
    });

    // Regression: the version before this one widened by writing its own
    // range whatever the radio held, closing one opened up further, and
    // "Put back" would not return what it took: the radio held neither what
    // it came with nor what this version would have made of it.
    testWidgets('what an earlier version took from a radio can be put back', (
      tester,
    ) async {
      for (final original in [opened, mhz(108, 174, 400, 520)]) {
        final programmer = FakeRadioProgrammer()..bandLimits = widened;
        await _pump(
          tester,
          target: cable,
          programmer: programmer,
          settings: kept([], earlier: {uv5rProfile.id: original}),
        );
        await tester.tap(find.text('Put back its original transmit limits'));
        await tester.pumpAndSettle();
        // Regression: whoever had a radio open for MARS or CAP use was told
        // to cancel to keep its range, the very one that version had cut.
        expect(
          find.textContaining('gives it back the range it lost'),
          findsOneWidget,
        );
        expect(find.textContaining('MARS or CAP'), findsNothing);
        await tester.tap(find.widgetWithText(FilledButton, 'Put back'));
        await tester.pumpAndSettle();
        expect(programmer.writtenLimits, [original]);
        await tester.pumpWidget(const SizedBox());
      }
    });

    // Regression: refused, for not being what this app sets such a radio to.
    // It is, and a restore had just done so.
    testWidgets('a radio given back what an earlier version took can still '
        'be put back', (tester) async {
      final original = mhz(136, 174, 350, 550);
      final programmer = FakeRadioProgrammer()
        ..bandLimits = original.widenedBy(widened);
      await _pump(
        tester,
        target: cable,
        programmer: programmer,
        settings: kept([], earlier: {uv5rProfile.id: original}),
      );
      await putBack(tester);
      expect(programmer.writtenLimits, [original]);
    });

    // Older firmware keeps the bands in two blocks. Widening cannot finish
    // this one: it reaches as far as that goes already.
    testWidgets('a radio cut off while it was given its range back is told '
        'how to get the rest', (tester) async {
      final programmer = FakeRadioProgrammer()
        ..bandLimits = RadioBandLimits(vhf: opened.vhf, uhf: widened.uhf);
      await _pump(
        tester,
        target: cable,
        programmer: programmer,
        settings: kept([], earlier: {uv5rProfile.id: opened}),
      );
      await putBack(tester);
      expect(programmer.writtenLimits, isEmpty);
      expect(
        find.textContaining('restore a copy of it from then'),
        findsOneWidget,
      );
      expect(find.textContaining('widen it again'), findsNothing);
    });

    testWidgets('a radio put back as wide as ever keeps wide suggestions', (
      tester,
    ) async {
      final harness = await _pump(
        tester,
        target: cable,
        programmer: FakeRadioProgrammer()..bandLimits = widened,
        settings: kept([], earlier: {uv5rProfile.id: opened}),
      );
      await putBack(tester);
      final unlocks = await harness.container.read(txUnlockProvider.future);
      expect(unlocks[uv5rProfile.id], isTrue);
      expect(find.textContaining('factory range'), findsNothing);
    });

    // Regression: it was offered as this radio's own. That version kept one
    // set for each model, so a second radio's are not in it.
    testWidgets('limits an earlier version kept may be another radio\'s, and '
        'it says so', (tester) async {
      await _pump(
        tester,
        target: cable,
        settings: kept([], earlier: {uv5rProfile.id: stockBandLimits}),
      );
      expect(
        find.textContaining('what the first ${uv5rProfile.displayName}'),
        findsOneWidget,
      );
    });

    // Whichever is picked. That version widened radios it kept nothing of,
    // and any of those may be the one on the cable.
    testWidgets('and says so of every set, once it has widened a radio of the '
        'model', (tester) async {
      final small = mhz(136, 174, 400, 480);
      for (final (settings, which, warns) in [
        (kept([], earlier: {uv5rProfile.id: stockBandLimits}), null, true),
        // This version has kept the same since, of who knows which radio.
        (
          kept(
            [record(stockBandLimits)],
            earlier: {uv5rProfile.id: stockBandLimits},
          ),
          null,
          true,
        ),
        (
          kept([record(small)], earlier: {uv5rProfile.id: stockBandLimits}),
          small,
          true,
        ),
        (kept([record(stockBandLimits)]), null, false),
      ]) {
        await _pump(tester, target: cable, settings: settings);
        await tester.tap(find.text('Put back its original transmit limits'));
        await tester.pumpAndSettle();
        if (which != null) {
          await tester.tap(find.text(which.label));
          await tester.pumpAndSettle();
        }
        expect(find.text('Put back its transmit limits?'), findsOneWidget);
        expect(
          find.textContaining('may not be its own'),
          warns ? findsOneWidget : findsNothing,
          reason: 'before anything is written',
        );
        await tester.pumpWidget(const SizedBox());
      }
    });

    // Older firmware keeps the two bands in two blocks, so a write that
    // stops between them leaves one widened and one as it was. So does a
    // radio that came with one band at this app's range and was never
    // touched, so it is not taken for this app's doing.
    testWidgets('a widening cut off between the bands is finished, then '
        'undone', (tester) async {
      final original = mhz(136, 174, 420, 450);
      final programmer = FakeRadioProgrammer()
        ..bandLimits = RadioBandLimits(vhf: widened.vhf, uhf: original.uhf);
      await _pump(
        tester,
        target: cable,
        programmer: programmer,
        settings: kept([record(original)]),
      );
      await putBack(tester);
      expect(programmer.writtenLimits, isEmpty);
      expect(find.textContaining('widen it again first'), findsOneWidget);

      await widen(tester);
      await putBack(tester, which: original);
      expect(programmer.writtenLimits, [widened, original]);
    });

    // Regression: wider limits take nothing away, so they went on whatever
    // the radio held. One this app had never touched was opened up to another
    // owner's, without the acknowledgement that widening asks for.
    testWidgets('a radio this app never widened is not opened up either', (
      tester,
    ) async {
      final programmer = FakeRadioProgrammer();
      await _pump(
        tester,
        target: cable,
        programmer: programmer,
        settings: kept([], earlier: {uv5rProfile.id: opened}),
      );
      await putBack(tester);
      expect(programmer.writtenLimits, isEmpty);
      expect(programmer.bandLimits, stockBandLimits);
      expect(find.textContaining('were left alone'), findsOneWidget);
      // If they were its own after all, that is how it gets them back.
      expect(
        find.textContaining('restore a copy of it from then'),
        findsOneWidget,
      );
    });

    // A radio widened from an open edge keeps that edge, so one at exactly
    // this app's range is not it.
    testWidgets('limits picked for the wrong radio are not put on it', (
      tester,
    ) async {
      final openEdge = mhz(108, 174, 400, 520);
      final programmer = FakeRadioProgrammer()..bandLimits = widened;
      await _pump(
        tester,
        target: cable,
        programmer: programmer,
        settings: kept([record(stockBandLimits), record(openEdge, day: 21)]),
      );
      await putBack(tester, which: openEdge);
      expect(programmer.writtenLimits, isEmpty);
      await putBack(tester, which: stockBandLimits);
      expect(programmer.writtenLimits, [stockBandLimits]);
    });

    // Regression: what a finished, checked write had done was replaced by
    // "The radio did not finish.", over a preference.
    testWidgets('a preference that cannot be saved does not undo a widening', (
      tester,
    ) async {
      final programmer = FakeRadioProgrammer();
      await _pump(
        tester,
        target: cable,
        programmer: programmer,
        settings: _FullSettingsStore({TxUnlockNotifier.key}),
      );
      await widen(tester);
      expect(programmer.writtenLimits, [widened]);
      expect(find.textContaining('Widened to'), findsOneWidget);
      expect(find.textContaining('did not finish'), findsNothing);
    });

    testWidgets('a radio is not widened when what it had cannot be kept', (
      tester,
    ) async {
      final programmer = FakeRadioProgrammer();
      await _pump(
        tester,
        target: cable,
        programmer: programmer,
        settings: _FullSettingsStore({OriginalBandLimitsNotifier.key}),
      );
      await widen(tester);
      expect(programmer.writtenLimits, isEmpty);
      expect(
        find.textContaining('could not save what the radio held'),
        findsOneWidget,
      );
    });

    // The words are all that tells one kept set from another, so they must
    // not claim more than is known.
    test('whose limits they were is said as far as it is known', () {
      String said({required String fromId, required bool firstRadioOnly}) =>
          whoseOriginalLimits(
            KeptBandLimits(
              limits: stockBandLimits,
              readAt: DateTime.utc(2026, 9),
              fromId: fromId,
              firstRadioOnly: firstRadioOnly,
              othersNotKept: firstRadioOnly,
              setTo: const {},
            ),
            uv82hpProfile,
          );
      expect(
        said(fromId: uv82hpProfile.id, firstRadioOnly: false),
        'what a Baofeng UV-82HP held before this app widened it',
      );
      expect(
        said(fromId: uv82hpProfile.id, firstRadioOnly: true),
        'what the first Baofeng UV-82HP this app widened held before that',
      );
      expect(
        said(fromId: uv5rProfile.id, firstRadioOnly: true),
        allOf(
          contains('widened as the Baofeng UV-5R'),
          isNot(
            contains(
              'a '
              'Baofeng UV-82HP held',
            ),
          ),
        ),
      );
    });

    group('restoring a backup', () {
      late RadioCodeplug copy;
      setUp(() {
        copy = RadioCodeplug(
          modelId: uv5rProfile.id,
          image: Uint8List(0x1948)..[100] = 0x5A,
          readAt: DateTime(2026, 9, 1, 9, 30),
        );
      });

      Future<_Harness> restore(
        WidgetTester tester,
        FakeRadioProgrammer programmer, {
        InMemorySettingsStore? settings,
      }) async {
        await tester.pumpWidget(const SizedBox());
        final harness = await _pump(
          tester,
          target: cable,
          programmer: programmer,
          settings: settings,
          backups: FakeCodeplugBackupStore(existing: [copy]),
        );
        await tester.tap(find.text('Restore a backup'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('2026-09-01 09:30'));
        await tester.pumpAndSettle();
        expect(
          find.textContaining('Transmit limits are the one exception'),
          findsOneWidget,
        );
        await tester.tap(find.widgetWithText(FilledButton, 'Restore'));
        await tester.pumpAndSettle();
        return harness;
      }

      /// Answer the question of whose limits the radio should have.
      Future<void> answer(WidgetTester tester, String label) async {
        expect(
          find.text('Which transmit limits should it have?'),
          findsOneWidget,
        );
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
      }

      // Regression: a restore writes the block the limits are in, so a copy
      // from before the radio was opened up closed it again, saying nothing.
      testWidgets('keeps limits wider than the copy\'s, and says so', (
        tester,
      ) async {
        for (final held in [widened, opened]) {
          final programmer = FakeRadioProgrammer()..bandLimits = held;
          programmer.limitsIn[copy.image] = stockBandLimits;
          await restore(tester, programmer);

          expect(
            find.text('Which transmit limits should it have?'),
            findsNothing,
            reason: 'there is only one safe answer',
          );
          expect(programmer.bandLimits, held);
          expect(
            programmer.restored.single.image[100],
            0x5A,
            reason: 'everything else is the copy',
          );
          expect(
            find.textContaining(
              'Its transmit limits are ${held.label}, not the copy\'s',
            ),
            findsOneWidget,
          );
        }
      });

      // Somebody who widened it here may restore the copy from before to be
      // rid of that, and has to be told what does it.
      testWidgets('and says how to undo it where this app widened it', (
        tester,
      ) async {
        for (final (held, settings, said) in [
          (widened, kept([record(stockBandLimits)]), findsOneWidget),
          // Opened up some other way, and with nothing kept to put back.
          (opened, kept([record(stockBandLimits)]), findsNothing),
          (widened, kept([]), findsNothing),
        ]) {
          final programmer = FakeRadioProgrammer()..bandLimits = held;
          programmer.limitsIn[copy.image] = stockBandLimits;
          await restore(tester, programmer, settings: settings);

          expect(programmer.bandLimits, held);
          expect(
            find.textContaining(
              'it still transmits everywhere it did. If this app widened it, '
              '"Put back its original transmit limits" undoes that.',
            ),
            said,
          );
        }
      });

      // To the byte, too: a band is on for any number but 0, and only the
      // radio knows whether it cares which.
      testWidgets('leaves limits that are the same, and says nothing', (
        tester,
      ) async {
        final programmer = FakeRadioProgrammer()
          ..image[FakeRadioProgrammer.limitsAt] = 0x01;
        copy.image[FakeRadioProgrammer.limitsAt] = 0x5A;
        programmer.limitsIn[copy.image] = stockBandLimits;
        await restore(tester, programmer);
        final written = programmer.restored.single.image;
        expect(written[100], 0x5A);
        expect(written[FakeRadioProgrammer.limitsAt], 0x01);
        expect(find.textContaining('Its transmit limits'), findsNothing);
      });

      // Regression: a copy from a radio opened up further opened this one up
      // too, unasked and unsaid. "Undone the same way", the question had
      // promised, but putting back the copy of before keeps the wider ones.
      testWidgets('asks before a copy opens the radio up', (tester) async {
        final programmer = FakeRadioProgrammer();
        programmer.limitsIn[copy.image] = opened;
        final harness = await restore(tester, programmer);
        expect(programmer.restored, isEmpty, reason: 'not told yet');
        expect(find.textContaining(stockBandLimits.label), findsOneWidget);
        expect(find.textContaining(opened.label), findsOneWidget);
        expect(
          find.textContaining('would not narrow them again'),
          findsOneWidget,
          reason: 'the way back it does not have',
        );

        await answer(tester, 'Use the copy\'s');
        expect(programmer.restored.single, same(copy));
        expect(programmer.bandLimits, opened);
        expect(
          find.textContaining(
            'Its transmit limits are now ${opened.label}. They were '
            '${stockBandLimits.label}.',
          ),
          findsOneWidget,
        );
        expect(harness.backups.saved, hasLength(1));
      });

      // Regression: it was kept for "Put back" to undo. That called limits
      // an earlier version had cut down a radio's original ones, and would
      // have taken the wider ones from any radio opened up to the same.
      testWidgets('and never offers to take away what a copy opened up', (
        tester,
      ) async {
        final programmer = FakeRadioProgrammer()..bandLimits = widened;
        programmer.limitsIn[copy.image] = opened;
        final harness = await restore(tester, programmer);
        await answer(tester, 'Use the copy\'s');
        expect(programmer.bandLimits, opened);
        expect(
          await harness.container.read(originalBandLimitsProvider.future),
          isEmpty,
        );
        expect(
          find.text('Put back its original transmit limits'),
          findsNothing,
        );
      });

      // Regression: the port is closed while the question is open, and a
      // write checks the model and the firmware and no more. A radio put on
      // the cable meanwhile was given the limits of the one asked about, and
      // nothing had saved what it held.
      testWidgets('reads the radio again once it has asked', (tester) async {
        const at = FakeRadioProgrammer.limitsAt;
        for (final label in ['Keep the radio\'s', 'Use the copy\'s']) {
          final programmer = FakeRadioProgrammer()..image[at] = 0x11;
          programmer.limitsIn[copy.image] = mhz(136, 174, 400, 550);
          final harness = await restore(tester, programmer);
          // Another takes its place, one its owner opened up.
          programmer
            ..image = (Uint8List.fromList(programmer.image)..[at] = 0x77)
            ..bandLimits = opened;
          await answer(tester, label);

          expect(programmer.restored, isEmpty, reason: label);
          expect(programmer.bandLimits, opened);
          expect(
            find.textContaining('not the transmit limits you were asked about'),
            findsOneWidget,
          );
          expect(
            harness.backups.saved.map((each) => each.image[at]),
            [0x11, 0x77],
            reason: 'what each of the two held',
          );
        }
      });

      testWidgets('and stops if its limits read as blank that time', (
        tester,
      ) async {
        final programmer = FakeRadioProgrammer(image: Uint8List(0x1948));
        programmer.limitsIn[copy.image] = opened;
        final harness = await restore(tester, programmer);
        // All of the last block, which they are in, and nothing else.
        programmer.image = Uint8List(0x1948)..fillRange(0x1808, 0x1948, 0xFF);
        await answer(tester, 'Keep the radio\'s');
        expect(programmer.restored, isEmpty);
        expect(harness.backups.saved, hasLength(1));
        expect(find.textContaining('sent back blank memory'), findsOneWidget);
      });

      testWidgets('and saves what it finds then, if that is something else', (
        tester,
      ) async {
        for (final another in [false, true]) {
          final programmer = FakeRadioProgrammer();
          programmer.limitsIn[copy.image] = opened;
          final harness = await restore(tester, programmer);
          if (another) {
            programmer.image = Uint8List.fromList(programmer.image)
              ..[200] = 0x33;
          }
          await answer(tester, 'Keep the radio\'s');
          expect(programmer.readCalls, 2);
          expect(programmer.restored, hasLength(1));
          expect(harness.backups.saved.map((each) => each.image[200]), [
            0,
            if (another) 0x33,
          ]);
          expect(
            find.textContaining('was saved as a backup first'),
            findsOneWidget,
          );
        }
      });

      testWidgets('or leaves its limits as they are, or does nothing', (
        tester,
      ) async {
        final keeping = FakeRadioProgrammer();
        keeping.limitsIn[copy.image] = opened;
        var harness = await restore(tester, keeping);
        await answer(tester, 'Keep the radio\'s');
        expect(keeping.bandLimits, stockBandLimits);
        expect(keeping.restored.single.image[100], 0x5A);
        expect(
          await harness.container.read(originalBandLimitsProvider.future),
          isEmpty,
          reason: 'nothing to go back to',
        );

        final cancelled = FakeRadioProgrammer();
        cancelled.limitsIn[copy.image] = opened;
        harness = await restore(tester, cancelled);
        await answer(tester, 'Cancel');
        expect(cancelled.restored, isEmpty);
        expect(harness.backups.saved, hasLength(1), reason: 'saved anyway');
        expect(find.textContaining('Nothing was written'), findsOneWidget);
      });

      testWidgets('never takes away an edge the copy does not reach', (
        tester,
      ) async {
        final programmer = FakeRadioProgrammer()
          ..bandLimits = mhz(136, 199, 420, 450);
        programmer.limitsIn[copy.image] = mhz(108, 174, 400, 520);
        await restore(tester, programmer);
        final both = mhz(108, 199, 400, 520);
        expect(find.textContaining(both.label), findsOneWidget);
        await answer(tester, 'Use the copy\'s');
        expect(programmer.bandLimits, both);
      });

      // Regression: they were taken for damage and replaced without a word,
      // and then only after asking, with no way to keep them. They may as
      // well be how somebody opened the radio up.
      testWidgets('can leave limits it cannot read exactly as they are', (
        tester,
      ) async {
        final radio = _UnreadableLimitsProgrammer(
          unreadable: (codeplug) => codeplug != copy,
        )..image[FakeRadioProgrammer.limitsAt] = 0xEE;
        radio.limitsIn[copy.image] = stockBandLimits;
        await restore(tester, radio);
        expect(find.textContaining('cannot be read'), findsOneWidget);
        expect(find.textContaining(stockBandLimits.label), findsOneWidget);
        // The one answer that may close a radio its owner opened up.
        expect(
          find.textContaining('may not reach as far as the radio\'s'),
          findsOneWidget,
        );

        await answer(tester, 'Keep the radio\'s');
        final written = radio.restored.single.image;
        expect(written[FakeRadioProgrammer.limitsAt], 0xEE);
        expect(written[100], 0x5A);
        expect(find.textContaining('left as they were'), findsOneWidget);
      });

      testWidgets('can replace them, which is a repair if they are damaged', (
        tester,
      ) async {
        final radio = _UnreadableLimitsProgrammer(
          unreadable: (codeplug) => codeplug != copy,
        )..image[FakeRadioProgrammer.limitsAt] = 0xEE;
        radio.limitsIn[copy.image] = stockBandLimits;
        await restore(tester, radio);
        await answer(tester, 'Use the copy\'s');
        expect(radio.restored.single, same(copy));
        expect(
          find.textContaining(
            'Its transmit limits are now ${stockBandLimits.label}',
          ),
          findsOneWidget,
        );
      });

      // Regression: replacing them could not be undone. The copy taken just
      // before still held them, and restoring it kept the radio's new ones.
      testWidgets('can put back a copy whose limits it cannot read', (
        tester,
      ) async {
        copy.image[FakeRadioProgrammer.limitsAt] = 0xEE;
        for (final (label, held) in [
          ('Keep the radio\'s', 0),
          ('Use the copy\'s', 0xEE),
        ]) {
          final radio = _UnreadableLimitsProgrammer(
            unreadable: (codeplug) => codeplug == copy,
          )..bandLimits = opened;
          await restore(tester, radio);
          expect(
            find.textContaining('may not reach as far as the radio\'s'),
            findsOneWidget,
          );
          await answer(tester, label);
          expect(
            radio.restored.single.image[FakeRadioProgrammer.limitsAt],
            held,
            reason: label,
          );
        }
      });

      testWidgets('does not ask when neither can be read but they are the '
          'same', (tester) async {
        copy.image[FakeRadioProgrammer.limitsAt] = 0xEE;
        final radio = _UnreadableLimitsProgrammer(unreadable: (_) => true)
          ..image[FakeRadioProgrammer.limitsAt] = 0xEE;
        await restore(tester, radio);
        expect(
          find.text('Which transmit limits should it have?'),
          findsNothing,
        );
        expect(radio.restored.single.image, copy.image);
      });

      // The longest questions the app asks, on the smallest phone it is made
      // for and with text half as large again.
      testWidgets('asks in full on a small phone', (tester) async {
        final programmer = FakeRadioProgrammer()
          ..bandLimits = mhz(136, 199, 420, 450);
        programmer.limitsIn[copy.image] = mhz(108, 174, 400, 520);
        await _pump(
          tester,
          target: cable,
          programmer: programmer,
          backups: FakeCodeplugBackupStore(existing: [copy]),
        );
        tester.view.physicalSize = const Size(320, 568);
        tester.platformDispatcher.textScaleFactorTestValue = 1.5;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await tester.pumpAndSettle();
        Future<void> reach(String tile) async {
          await tester.scrollUntilVisible(
            find.text(tile),
            100,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.ensureVisible(find.text(tile));
          await tester.pumpAndSettle();
        }

        await reach('Restore a backup');
        await tester.tap(find.text('Restore a backup'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('2026-09-01 09:30'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expectWholeText(tester, find.textContaining('undone the same way'));
        await tester.tap(find.widgetWithText(FilledButton, 'Restore'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expectWholeText(tester, find.textContaining('Only use its limits if'));
        await answer(tester, 'Keep the radio\'s');
        expect(programmer.restored, hasLength(1));

        await reach('Widen its transmit limits');
        await widen(tester);
        expect(tester.takeException(), isNull);
        await reach('Put back its original transmit limits');
        await putBack(tester);
        expect(tester.takeException(), isNull);
        expect(programmer.writtenLimits, hasLength(2));
      });

      // Regression: a read that failed quietly was taken for a blank radio.
      // Nothing compared its limits or saved a copy, and over a cable only a
      // radio that is not blank can be written at all.
      testWidgets('stops when a cable radio reads blank', (tester) async {
        final programmer = FakeRadioProgrammer(
          image: Uint8List(0x1948)..fillRange(0, 0x1948, 0xFF),
        )..bandLimits = opened;
        programmer.limitsIn[copy.image] = stockBandLimits;
        await restore(tester, programmer);
        expect(find.text('Restore without a backup?'), findsNothing);
        expect(programmer.restored, isEmpty);
        expect(programmer.bandLimits, opened);
        expect(
          find.textContaining('sent back blank memory where its settings'),
          findsOneWidget,
        );
      });
    });

    // Regression: a UV-82HP shown the record kept under 'uv5r' called it
    // "what a Baofeng UV-82HP held", though it may be a real UV-5R's.
    testWidgets('a UV-82HP says whose record it borrows from the UV-5R', (
      tester,
    ) async {
      await _pump(
        tester,
        target: cable,
        initialProfile: uv82hpProfile,
        settings: kept([], earlier: {uv5rProfile.id: stockBandLimits}),
      );
      expect(
        find.textContaining(
          'what the first radio widened as the Baofeng UV-5R',
        ),
        findsOneWidget,
      );
      expect(
        find.textContaining('before the Baofeng UV-82HP was a model'),
        findsOneWidget,
      );
      expect(find.textContaining('what a Baofeng UV-82HP held'), findsNothing);

      await tester.tap(find.text('Put back its original transmit limits'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining(
          'what the first radio widened as the Baofeng UV-5R',
        ),
        findsNWidgets(2),
        reason: 'the confirmation says whose limits they are too',
      );
    });

    // Regression: once one UV-82HP had a record of its own, another widened
    // while it could only be a UV-5R was offered nothing but that one's.
    testWidgets('a UV-82HP with its own record is still offered the older '
        'one, each saying whose it is', (tester) async {
      final older = mhz(136, 174, 400, 480);
      await _pump(
        tester,
        target: cable,
        initialProfile: uv82hpProfile,
        settings: InMemorySettingsStore({
          OriginalBandLimitsNotifier.keyV1: jsonEncode({
            uv5rProfile.id: {
              ...older.toJson(),
              'readAt': DateTime(2026, 8, 1, 9).toUtc().toIso8601String(),
            },
          }),
          OriginalBandLimitsNotifier.key: jsonEncode({
            uv82hpProfile.id: [record(stockBandLimits)],
          }),
        }),
      );
      expect(find.textContaining('2 different sets are kept'), findsOneWidget);
      await tester.tap(find.text('Put back its original transmit limits'));
      await tester.pumpAndSettle();
      expect(find.text(older.label), findsOneWidget);
      expect(find.text(stockBandLimits.label), findsOneWidget);
      expect(
        find.textContaining(
          'what the first radio widened as the Baofeng UV-5R',
        ),
        findsOneWidget,
      );
      expect(
        find.textContaining('what a Baofeng UV-82HP held'),
        findsOneWidget,
      );
    });

    // What this version keeps for a UV-5R is a UV-5R's: it refuses to
    // program a UV-82HP as one.
    testWidgets('a UV-82HP is not offered what a UV-5R held', (tester) async {
      await _pump(
        tester,
        target: cable,
        initialProfile: uv82hpProfile,
        settings: kept([record(stockBandLimits)]),
      );
      expect(find.text('Put back its original transmit limits'), findsNothing);
    });
  });
}
