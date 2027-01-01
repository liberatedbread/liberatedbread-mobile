// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// The shared Rabbit Air control surface. Its send discipline is "send, then
// re-poll", and the two halves fail differently: a refused command is "try
// again", a failed re-poll is "it took, but what you see may be stale".
// Telling a user to re-send a command the purifier already accepted is how
// a purifier ends up being told twice.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/core/local_network.dart';
import 'package:liberated_bread_mobile/providers/app_settings_provider.dart';
import 'package:liberated_bread_mobile/providers/spec_codec_provider.dart';
import 'package:liberated_bread_mobile/screens/rabbit_air_setup_screen.dart';
import 'package:liberated_bread_mobile/services/rabbit_air_control_service.dart';
import 'package:liberated_bread_mobile/services/rabbit_air_control_transport.dart';
import 'package:liberated_bread_mobile/services/spec_codec.dart';
import 'package:liberated_bread_mobile/widgets/rabbit_air_controls_panel.dart';

import '../fakes/fake_spec_codec.dart';
import '../helpers/announcements.dart';

/// A scriptable transport: it hands back a key, answers state polls, and can
/// be told to start failing (or to fail only the send) at any point.
class _FakeTransport implements RabbitAirControlTransport {
  String? key = 'abcd';
  String stateReply = '{"data":{"power":1}}';

  /// Thrown by [send] for a COMMAND request (one with a command name).
  Object? sendError;

  /// What the purifier answers a COMMAND with.
  String commandReply = '{"data":{}}';

  /// Thrown by [send] for a STATE request — the re-poll after a send, and
  /// the initial load.
  Object? pollError;

  final List<String> sent = [];
  int _id = 0;

  @override
  Future<String?> userKey() async => key;

  /// Thrown by [saveUserKey] — a keychain that refuses the write.
  Object? saveError;

  /// Every key [syncClock] was called with, in order.
  final List<String> clockKeys = [];

  @override
  Future<void> saveUserKey(String value) async {
    if (saveError != null) throw saveError!;
    key = value;
  }

  @override
  Future<void> syncClock({
    required String specYaml,
    required String userKey,
  }) async => clockKeys.add(userKey);

  @override
  int nextRequestId() => ++_id;

  @override
  int deviceTs() => 0;

  @override
  Future<String> send(
    RabbitAirRequestDto request, {
    required String userKey,
  }) async {
    sent.add(request.json);
    if (request.json.contains('"$_stateCommand"')) {
      if (pollError != null) throw pollError!;
      return stateReply;
    }
    if (sendError != null) throw sendError!;
    return commandReply;
  }
}

const _stateCommand = 'get_state';

const _entity = NetworkEntityDto(
  isInstanced: false,
  name: 'Power',
  platform: 'switch',
  stateCommand: _stateCommand,
  valueField: 'power',
  options: [],
  actions: [
    NetworkActionDto(
      credentials: [],
      instanceParams: [],
      role: 'turn_on',
      transport: 'udp',
      commandName: 'turn_on',
      userParams: [],
      readBack: [],
    ),
    NetworkActionDto(
      credentials: [],
      instanceParams: [],
      role: 'turn_off',
      transport: 'udp',
      commandName: 'turn_off',
      userParams: [],
      readBack: [],
    ),
  ],
);

/// A number entity, which the panel draws with an edit button that opens the
/// Set dialog — the one place a TextEditingController was disposed while the
/// dialog's closing animation was still building its TextField.
const _numberEntity = NetworkEntityDto(
  isInstanced: false,
  name: 'Fan',
  platform: 'number',
  stateCommand: _stateCommand,
  valueField: 'speed',
  options: [],
  actions: [
    NetworkActionDto(
      credentials: [],
      instanceParams: [],
      role: 'set_value',
      transport: 'udp',
      commandName: 'set_value',
      userParams: [],
      readBack: [],
    ),
  ],
);

FakeSpecCodec _codec() => FakeSpecCodec(
  networkReading: (name, returned) => const NetworkReadingDto(
    kind: NetworkReadingKind.onOff,
    isOn: true,
    raw: '1',
  ),
);

Future<void> _pumpPanel(
  WidgetTester tester, {
  required _FakeTransport transport,
  required FakeSpecCodec codec,
  List<NetworkEntityDto> entities = const [_entity],
  Future<bool> Function()? openSettings,
  ValueNotifier<bool>? shown,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        specCodecProvider.overrideWithValue(codec),
        if (openSettings != null)
          appSettingsOpenerProvider.overrideWithValue(openSettings),
      ],
      child: MaterialApp(
        home: Scaffold(
          body: ValueListenableBuilder(
            valueListenable: shown ?? ValueNotifier(true),
            builder: (context, shown, _) => !shown
                ? const SizedBox()
                : SingleChildScrollView(
                    child: RabbitAirControlsPanel(
                      specYaml: 'y',
                      entities: entities,
                      transport: transport,
                    ),
                  ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  final changeKey = find.text('Enter a different user key');

  testWidgets('the Set dialog outlives its own pop animation', (tester) async {
    // _editNumber disposed its TextEditingController the moment showDialog
    // returned, while the dialog's TextField was still in the tree for the
    // exit animation: a focused field schedules a caret frame that touches
    // the disposed controller — a notifyListeners assertion in debug, a
    // use-after-dispose in release. The sibling _promptRabbitAirKey documents
    // exactly why it does NOT dispose; this one did anyway.
    final transport = _FakeTransport();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [specCodecProvider.overrideWithValue(_codec())],
        child: MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: RabbitAirControlsPanel(
                specYaml: 'y',
                entities: const [_numberEntity],
                transport: transport,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Set Fan'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '3');
    await tester.tap(find.text('Send'));
    // Frame by frame through the pop transition: this is where the disposed
    // controller was touched, and pumpAndSettle would skip past the frames
    // that matter.
    for (var i = 0; i < 24; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      expect(
        tester.takeException(),
        isNull,
        reason: 'frame $i of the pop touched the dialog controller',
      );
    }
    await tester.pumpAndSettle();
    expect(transport.sent, isNotEmpty, reason: 'the value was still sent');
  });

  // "NaN" parses, and slips past every bound comparison; it is no setting.
  testWidgets('typing NaN in the Set dialog is refused, not sent', (
    tester,
  ) async {
    final transport = _FakeTransport();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [specCodecProvider.overrideWithValue(_codec())],
        child: MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: RabbitAirControlsPanel(
                specYaml: 'y',
                entities: const [_numberEntity],
                transport: transport,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Set Fan'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'NaN');
    await tester.tap(find.text('Send'));
    await tester.pumpAndSettle();

    // Only the panel's own state polls went out, and the refusal is the
    // dialog's, not a send that failed downstream.
    expect(transport.sent.where((s) => !s.contains('get_state')), isEmpty);
    expect(
      find.text('That is not a value the device accepts.'),
      findsOneWidget,
    );
  });

  testWidgets('a refused command says the purifier did not take it', (
    tester,
  ) async {
    final transport = _FakeTransport()
      ..sendError = const RabbitAirControlException('refused');
    await _pumpPanel(tester, transport: transport, codec: _codec());

    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();

    expect(find.textContaining('did not accept that'), findsOneWidget);
  });

  // The purifier answers every command, and carries `error` in the answer when
  // it did not do it. The reply was thrown away, so the press looked taken.
  testWidgets('a command answered with an error was not taken', (tester) async {
    final transport = _FakeTransport()..commandReply = '{"id":7,"error":true}';
    await _pumpPanel(tester, transport: transport, codec: _codec());

    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();

    expect(find.textContaining('did not accept that'), findsOneWidget);
  });

  // The failure was drawn at the top of the panel only, off the screen from
  // any control below the fold.
  testWidgets('a failed press says so however far down the control is', (
    tester,
  ) async {
    final transport = _FakeTransport()
      ..sendError = const RabbitAirUnreachableException.silent('no answer');
    await _pumpPanel(
      tester,
      transport: transport,
      codec: _codec(),
      entities: [
        for (var i = 1; i <= 20; i++)
          NetworkEntityDto(
            isInstanced: _entity.isInstanced,
            name: 'Switch $i',
            platform: _entity.platform,
            stateCommand: _entity.stateCommand,
            valueField: _entity.valueField,
            options: _entity.options,
            actions: _entity.actions,
          ),
      ],
    );
    await tester.ensureVisible(find.byType(Switch).last);
    await tester.pumpAndSettle();

    await tester.tap(find.byType(Switch).last);
    await tester.pumpAndSettle();

    expect(
      find.textContaining('Could not reach the purifier').hitTestable(),
      findsOneWidget,
    );
    // Silence can also be a wrong key, so the way to change it comes along.
    await tester.tap(find.text('Enter a different user key').hitTestable());
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsOneWidget);
  });

  testWidgets('a purifier that took a command and went quiet still took it', (
    tester,
  ) async {
    final transport = _FakeTransport();
    await _pumpPanel(tester, transport: transport, codec: _codec());

    transport.pollError = const RabbitAirUnreachableException.silent('no');
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();

    expect(find.textContaining('The purifier took that'), findsOneWidget);
    expect(find.textContaining('Could not reach'), findsNothing);
    expect(changeKey, findsNothing, reason: 'it read the command with this');
  });

  testWidgets('a purifier that answers no has the right key', (tester) async {
    final transport = _FakeTransport()..commandReply = '{"id":7,"error":true}';
    await _pumpPanel(tester, transport: transport, codec: _codec());

    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();

    expect(find.textContaining('did not accept that'), findsOneWidget);
    expect(changeKey, findsNothing);
  });

  group('a phone that may not use the network', () {
    testWidgets('is shown the way to Settings when a press fails', (
      tester,
    ) async {
      var opened = 0;
      final transport = _FakeTransport()
        ..sendError = const RabbitAirLocalNetworkDeniedException();
      await _pumpPanel(
        tester,
        transport: transport,
        codec: _codec(),
        openSettings: () async => ++opened > 0,
      );

      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();

      expect(find.text(localNetworkDeniedMessage), findsOneWidget);
      expect(changeKey, findsNothing, reason: 'nothing left the phone');
      await tester.tap(find.text('Open Settings'));
      expect(opened, 1);
    });

    testWidgets('and when a press cannot be read back', (tester) async {
      final transport = _FakeTransport();
      await _pumpPanel(tester, transport: transport, codec: _codec());

      transport.pollError = const RabbitAirLocalNetworkDeniedException();
      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();

      expect(find.text(localNetworkDeniedMessage), findsOneWidget);
      expect(find.text('Open Settings'), findsOneWidget);
      expect(changeKey, findsNothing);
    });

    testWidgets('and when the panel cannot load', (tester) async {
      final transport = _FakeTransport()
        ..pollError = const RabbitAirLocalNetworkDeniedException();
      await _pumpPanel(tester, transport: transport, codec: _codec());

      expect(find.text(localNetworkDeniedMessage), findsOneWidget);
      expect(find.text('Open Settings'), findsOneWidget);
      expect(changeKey, findsNothing);
    });
  });

  // It is on screen for eight seconds, and leaving takes one.
  testWidgets('the key is not asked for once the panel has gone', (
    tester,
  ) async {
    final shown = ValueNotifier(true);
    addTearDown(shown.dispose);
    final transport = _FakeTransport()
      ..sendError = const RabbitAirUnreachableException.silent('no answer');
    await _pumpPanel(
      tester,
      transport: transport,
      codec: _codec(),
      shown: shown,
    );
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    shown.value = false;
    await tester.pumpAndSettle();

    await tester.tap(changeKey);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byType(TextField), findsNothing);
  });

  testWidgets('a failed re-poll is not reported as a refused command', (
    tester,
  ) async {
    // R-127. The send and the re-poll shared one catch, so a purifier that
    // TOOK the command and then went quiet was reported as one that refused
    // it — advice that is wrong twice over: it did accept it, and trying
    // again sends the command a second time.
    final transport = _FakeTransport();
    final codec = _codec();
    await _pumpPanel(tester, transport: transport, codec: codec);

    // The send itself succeeds; only the re-poll afterwards fails.
    transport.pollError = const RabbitAirControlException('no answer');
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();

    expect(
      codec.renderNetworkRabbitAirCommandCalls.single.commandName,
      'turn_off',
      reason: 'the command went out and was accepted',
    );
    expect(find.textContaining('did not accept that'), findsNothing);
    expect(find.textContaining('could not read back'), findsOneWidget);
  });

  const newKey = '0123456789abcdef0123456789abcdef';

  testWidgets('a saved but wrong key can be re-entered from the panel', (
    tester,
  ) async {
    // Old code: the entry card showed only while no key was stored, so a
    // valid-looking wrong key failed every refresh with no way out.
    final transport = _FakeTransport()..pollError = StateError('no reply');
    await _pumpPanel(tester, transport: transport, codec: _codec());
    expect(find.text('Enter a different user key'), findsOneWidget);

    transport.pollError = null;
    await tester.tap(find.text('Enter a different user key'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), newKey);
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(transport.key, newKey);
    expect(transport.clockKeys.last, newKey);
    expect(find.text('Enter a different user key'), findsNothing);
  });

  testWidgets('the key field keeps the keyboard from learning the key', (
    tester,
  ) async {
    final transport = _FakeTransport()..key = null;
    await _pumpPanel(tester, transport: transport, codec: _codec());
    await tester.tap(find.text('Enter user key'));
    await tester.pumpAndSettle();
    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.enableSuggestions, isFalse);
    expect(field.autocorrect, isFalse);
  });

  testWidgets('a malformed user key says why aloud', (tester) async {
    final said = captureAnnouncements(tester);
    final transport = _FakeTransport()..key = null;
    await _pumpPanel(tester, transport: transport, codec: _codec());
    await tester.tap(find.text('Enter user key'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'abc');
    await tester.tap(find.text('Save'));
    await tester.pump();

    const message = 'The user key is exactly 32 hex characters (0-9, a-f).';
    expect(said, [message]);
    expect(find.text(message), findsOneWidget);
  });

  testWidgets('a purifier with no key can be set up here to get one', (
    tester,
  ) async {
    final transport = _FakeTransport()..key = null;
    await _pumpPanel(tester, transport: transport, codec: _codec());
    // Both ways to a key, and what the second one costs.
    expect(find.text('Enter user key'), findsOneWidget);
    expect(find.textContaining('replaces the old one'), findsOneWidget);

    await tester.ensureVisible(find.text('Set up over Bluetooth'));
    await tester.tap(find.text('Set up over Bluetooth'));
    await tester.pumpAndSettle();
    expect(find.byType(RabbitAirSetupScreen), findsOneWidget);
    expect(find.textContaining('makes the key'), findsOneWidget);

    // Setup stored a key; the panel controls the purifier with it on return.
    transport.key = newKey;
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('This purifier needs its user key'), findsNothing);
    expect(transport.clockKeys, [newKey]);
  });

  testWidgets('setting it up again replaces a key that stopped working', (
    tester,
  ) async {
    // The panel holds on to the key it opened with, so coming back has to
    // read the stored one again.
    final transport = _FakeTransport()..pollError = StateError('no reply');
    await _pumpPanel(tester, transport: transport, codec: _codec());
    await tester.ensureVisible(find.text('Set up over Bluetooth'));
    await tester.tap(find.text('Set up over Bluetooth'));
    await tester.pumpAndSettle();

    transport
      ..key = newKey
      ..pollError = null;
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(transport.clockKeys.last, newKey);
    expect(find.textContaining('Could not reach the purifier'), findsNothing);
  });

  testWidgets('a keychain refusal is a snackbar, not an unhandled error', (
    tester,
  ) async {
    // Old code awaited saveUserKey unguarded inside an unawaited() call:
    // the throw escaped as an uncaught error (failing this test).
    final transport = _FakeTransport()
      ..key = null
      ..saveError = StateError('errSecInteractionNotAllowed');
    await _pumpPanel(tester, transport: transport, codec: _codec());
    await tester.tap(find.text('Enter user key'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), newKey);
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(find.byType(SnackBar), findsOneWidget);
    expect(find.textContaining(newKey), findsNothing);
    expect(find.text('This purifier needs its user key'), findsOneWidget);
    expect(transport.clockKeys, isEmpty);
  });

  group('a switch the purifier has not reported', () {
    FakeSpecCodec unknownCodec() => FakeSpecCodec(
      networkReading: (name, returned) =>
          const NetworkReadingDto(kind: NetworkReadingKind.onOff, raw: ''),
    );

    testWidgets('offers On then Off instead of a switch drawn as Off', (
      tester,
    ) async {
      // Old code: `Switch(value: isOn ?? false)`.
      await _pumpPanel(
        tester,
        transport: _FakeTransport(),
        codec: unknownCodec(),
      );

      expect(find.byType(Switch), findsNothing);
      expect(find.text('State unknown'), findsOneWidget);
      final on = find.widgetWithText(OutlinedButton, 'On');
      final off = find.widgetWithText(OutlinedButton, 'Off');
      expect(on, findsOneWidget);
      expect(off, findsOneWidget);
      expect(tester.getCenter(on).dx, lessThan(tester.getCenter(off).dx));
    });

    testWidgets('each button sends its own command', (tester) async {
      final transport = _FakeTransport();
      await _pumpPanel(tester, transport: transport, codec: unknownCodec());
      final before = transport.sent.length;

      await tester.tap(find.widgetWithText(OutlinedButton, 'Off'));
      await tester.pumpAndSettle();

      expect(
        transport.sent.skip(before).where((j) => !j.contains(_stateCommand)),
        hasLength(1),
      );
    });
  });

  testWidgets('a known switch carries its name for a screen reader', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await _pumpPanel(tester, transport: _FakeTransport(), codec: _codec());

    expect(
      tester.getSemantics(find.byType(Switch)),
      isSemantics(label: 'Power', hasToggledState: true, isToggled: true),
    );
    handle.dispose();
  });
}
