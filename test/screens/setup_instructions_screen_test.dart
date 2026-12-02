// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/screens/setup_instructions_screen.dart';
import 'package:liberated_bread_mobile/services/print/os_print_service.dart';
import 'package:liberated_bread_mobile/services/spec_codec.dart';

import '../fakes/fake_os_print_service.dart';

const _full = SetupInstructionsDto(
  notes: 'Enable Bluetooth on the mug, then connect.',
  methods: [
    SetupMethodDto(
      methodType: 'ble_direct',
      description: 'Pair directly over BLE.',
      stages: [],
      steps: [
        SetupStepDto(
          action: 'Hold the base button until the LED turns blue.',
          actor: 'user',
          expect: 'The LED blinks blue.',
        ),
        SetupStepDto(action: 'Connect and read state.', actor: 'client'),
      ],
      troubleshooting: [
        TroubleshootingDto(
          symptom: 'The mug will not connect.',
          causes: [
            'A phone is still holding the single allowed connection.',
            'The mug is asleep off the coaster.',
          ],
        ),
      ],
    ),
  ],
  factoryReset: FactoryResetDto(
    effect: 'Clears the claim; identity survives.',
    procedures: [
      FactoryResetProcedureDto(
        name: 'Factory reset',
        holdSeconds: 15,
        indicator: 'LED blue, then yellow, then red.',
        steps: [
          SetupStepDto(
            action: 'Hold through blue and yellow, release at red.',
            actor: 'user',
          ),
        ],
      ),
    ],
  ),
  rejoin: RejoinDto(
    inPlaceSupported: true,
    requiresFactoryReset: false,
    notes: 'Close the other client, or power-cycle on the coaster.',
  ),
);

Future<void> _pump(
  WidgetTester tester,
  SetupInstructionsDto instructions, {
  bool afterFailedConnect = true,
  OsPrintService? printer,
}) {
  // The screen is a scrolling ListView; a tall surface lets every section
  // build so the assertions do not have to scroll each one into view.
  tester.view.physicalSize = const Size(1000, 3000);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  return tester.pumpWidget(
    ProviderScope(
      overrides: [
        if (printer != null) osPrintServiceProvider.overrideWithValue(printer),
      ],
      child: MaterialApp(
        home: SetupInstructionsScreen(
          deviceName: 'Ember Mug',
          instructions: instructions,
          afterFailedConnect: afterFailedConnect,
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('renders every labelled section from the instructions', (
    tester,
  ) async {
    await _pump(tester, _full);

    // The matched product name and the app-bar title.
    expect(find.text('Ember Mug'), findsOneWidget);
    expect(find.text('Setup & troubleshooting'), findsOneWidget);

    // Rejoin note leads as "Try this first" — the real answer to "why won't it
    // connect" for a single-connection device.
    expect(find.text('Try this first'), findsOneWidget);
    expect(find.textContaining('Close the other client'), findsOneWidget);

    // Troubleshooting, pairing steps, and the reset section each render with
    // their heading.
    expect(find.text('If it won’t connect'), findsOneWidget);
    expect(find.textContaining('will not connect'), findsOneWidget);
    expect(find.textContaining('single allowed connection'), findsOneWidget);
    expect(find.text('How to pair'), findsOneWidget);
    expect(
      find.textContaining('Hold the base button until the LED turns blue'),
      findsOneWidget,
    );
    // Both the section heading and the single procedure are named "Factory
    // reset" for Ember, so it appears twice.
    expect(find.text('Factory reset'), findsWidgets);
    expect(find.textContaining('Hold through blue and yellow'), findsOneWidget);
    expect(
      find.textContaining('LED blue, then yellow, then red'),
      findsOneWidget,
    );
  });

  testWidgets('omitted sections render no empty headings', (tester) async {
    // Only a rejoin note: none of the other section headings should appear.
    await _pump(
      tester,
      const SetupInstructionsDto(
        notes: null,
        methods: [],
        factoryReset: null,
        rejoin: RejoinDto(
          inPlaceSupported: true,
          requiresFactoryReset: false,
          notes: 'Just move it back onto the coaster.',
        ),
      ),
    );

    expect(find.text('Try this first'), findsOneWidget);
    expect(
      find.textContaining('move it back onto the coaster'),
      findsOneWidget,
    );
    expect(find.text('If it won’t connect'), findsNothing);
    expect(find.text('How to pair'), findsNothing);
    expect(find.text('Factory reset'), findsNothing);
    expect(find.text('Overview'), findsNothing);
  });

  // Before the fix the method filter admitted any non-null description and
  // the reset section any non-null block, while the widgets hid blank text,
  // so both headings rendered over nothing.
  testWidgets('blank descriptions and effects render no empty headings', (
    tester,
  ) async {
    await _pump(
      tester,
      const SetupInstructionsDto(
        notes: 'Some overview.',
        methods: [
          SetupMethodDto(
            methodType: 'ble_direct',
            description: '   ',
            stages: [],
            steps: [],
            troubleshooting: [],
          ),
        ],
        factoryReset: FactoryResetDto(effect: '  ', procedures: []),
      ),
    );

    expect(find.text('Overview'), findsOneWidget);
    expect(find.text('How to pair'), findsNothing);
    expect(find.text('Factory reset'), findsNothing);
  });

  testWidgets('a not-applicable reset with no procedures is not drawn', (
    tester,
  ) async {
    await _pump(
      tester,
      const SetupInstructionsDto(
        notes: 'Some overview.',
        methods: [],
        factoryReset: FactoryResetDto(effect: 'n/a', procedures: []),
      ),
    );

    expect(find.text('Factory reset'), findsNothing);
  });

  testWidgets('an "n/a" effect beside a procedure is not drawn as text', (
    tester,
  ) async {
    // The section filter dropped "n/a" but the widget did not, so this
    // drew a literal "n/a" paragraph above the procedure (old code: found).
    await _pump(
      tester,
      const SetupInstructionsDto(
        notes: 'Some overview.',
        methods: [],
        factoryReset: FactoryResetDto(
          effect: 'n/a',
          procedures: [
            FactoryResetProcedureDto(
              name: 'Pinhole reset',
              steps: [SetupStepDto(action: 'Hold the pinhole.', actor: 'user')],
            ),
          ],
        ),
      ),
    );

    expect(find.text('Factory reset'), findsOneWidget);
    expect(find.text('Pinhole reset'), findsOneWidget);
    expect(find.text('n/a'), findsNothing);
  });

  testWidgets('a staged route renders every phase with its own steps', (
    tester,
  ) async {
    // The hue-bridge shape after the catalogue's setup restructure: one named
    // primary route whose steps live entirely on its two stages. Losing the
    // stages loses the whole procedure — the exact break this guards.
    await _pump(
      tester,
      const SetupInstructionsDto(
        notes: null,
        methods: [
          SetupMethodDto(
            methodType: 'wired',
            name: 'Ethernet, then the link button',
            role: 'primary',
            description: 'Two things have to happen and neither is a choice.',
            steps: [],
            stages: [
              SetupStageDto(
                name: 'Get the bridge onto the LAN',
                methodType: 'wired',
                description: null,
                steps: [
                  SetupStepDto(
                    action: 'Plug the bridge into the router.',
                    actor: 'user',
                  ),
                ],
                troubleshooting: [],
              ),
              SetupStageDto(
                name: 'Authorize this client at the link button',
                methodType: 'button_pairing',
                description: null,
                steps: [
                  SetupStepDto(action: 'Press the link button.', actor: 'user'),
                  SetupStepDto(
                    action: 'Create a user.',
                    actor: 'client',
                    expect: 'A username in the reply.',
                  ),
                ],
                troubleshooting: [],
              ),
            ],
            troubleshooting: [],
          ),
        ],
        factoryReset: null,
        rejoin: null,
      ),
    );

    // The route's own name is the section title — not a generic heading.
    expect(find.text('Ethernet, then the link button'), findsOneWidget);
    expect(find.text('How to pair'), findsNothing);
    // Both phases render, in order, with their steps.
    expect(
      find.textContaining('1 of 2 — Get the bridge onto the LAN'),
      findsOneWidget,
    );
    expect(
      find.textContaining('2 of 2 — Authorize this client at the link button'),
      findsOneWidget,
    );
    expect(
      find.textContaining('Plug the bridge into the router'),
      findsOneWidget,
    );
    expect(find.textContaining('Press the link button'), findsOneWidget);
    expect(find.textContaining('A username in the reply'), findsOneWidget);
    // Primary needs no qualifier label.
    expect(find.text('Also works'), findsNothing);
  });

  testWidgets('non-primary roles are labelled and named routes are choosable', (
    tester,
  ) async {
    await _pump(
      tester,
      const SetupInstructionsDto(
        notes: null,
        methods: [
          SetupMethodDto(
            methodType: 'hub_pairing',
            name: 'HomeKit pairing',
            role: 'primary',
            description: 'The account-free route.',
            steps: [],
            stages: [],
            troubleshooting: [],
          ),
          SetupMethodDto(
            methodType: 'softap_http',
            name: 'Gen 3 setup AP',
            role: 'variant',
            description: 'Gen 3 units only.',
            steps: [],
            stages: [],
            troubleshooting: [],
          ),
        ],
        factoryReset: null,
        rejoin: null,
      ),
    );

    expect(find.text('HomeKit pairing'), findsOneWidget);
    expect(find.text('Gen 3 setup AP'), findsOneWidget);
    expect(find.text('Depends on the hardware'), findsOneWidget);
  });

  testWidgets('from the pairing guide, the steps lead and rejoin trails', (
    tester,
  ) async {
    // Someone setting up a new device has not failed to connect yet: the
    // pairing steps come first, troubleshooting after, and the rejoin note
    // is "for later" rather than "try this first".
    await _pump(tester, _full, afterFailedConnect: false);

    expect(find.text('Pairing instructions'), findsOneWidget);
    expect(find.text('Setup & troubleshooting'), findsNothing);
    expect(find.text('Try this first'), findsNothing);
    expect(find.text('If it disconnects later'), findsOneWidget);
    expect(find.textContaining('Close the other client'), findsOneWidget);

    double top(String label) => tester.getTopLeft(find.text(label)).dy;
    expect(top('Overview'), lessThan(top('How to pair')));
    expect(top('How to pair'), lessThan(top('If it won’t connect')));
    expect(
      top('If it won’t connect'),
      lessThan(top('If it disconnects later')),
    );
    expect(
      top('If it disconnects later'),
      lessThan(tester.getTopLeft(find.text('Factory reset').first).dy),
    );
  });

  testWidgets('after a failed connect, troubleshooting leads the steps', (
    tester,
  ) async {
    await _pump(tester, _full);

    double top(String label) => tester.getTopLeft(find.text(label)).dy;
    expect(top('Try this first'), lessThan(top('If it won’t connect')));
    expect(top('If it won’t connect'), lessThan(top('How to pair')));
    expect(find.text('If it disconnects later'), findsNothing);
  });

  testWidgets('Print from the pairing guide hands the dialog the notes', (
    tester,
  ) async {
    // The printout's section order is pinned in pdf_documents_test; this is
    // the button reaching the print dialog with a document for this device.
    final printer = FakeOsPrintService();
    await _pump(tester, _full, afterFailedConnect: false, printer: printer);

    await tester.tap(find.byTooltip('Print'));
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pumpAndSettle();

    expect(printer.jobs.map((j) => j.name), ['Ember Mug setup']);
    expect(String.fromCharCodes(printer.jobs.single.pdf.take(5)), '%PDF-');
  });

  group('device.pairing', () {
    const pairingOnly = SetupInstructionsDto(
      methods: [],
      pairing: PairingDto(
        required_: false,
        securityMode: 'just_works',
        bonding: 'optional',
        exclusivity: PairingExclusivityDto(
          singleConnection: true,
          recovery: 'Close the Ember app and wait before retrying.',
        ),
        enterPairingMode: PairingModeDto(
          required_: true,
          procedures: [
            FactoryResetProcedureDto(
              name: 'Hold the button on the base',
              verified: false,
              steps: [SetupStepDto(action: 'Hold the button.', actor: 'user')],
            ),
          ],
        ),
        notes: 'Reading the DSK starts SMP on its own.',
      ),
    );

    testWidgets('a pairing block alone renders its section', (tester) async {
      await _pump(tester, pairingOnly);
      expect(find.text('Pairing'), findsOneWidget);
      expect(find.text('No pairing needed.'), findsOneWidget);
      expect(
        find.text('Pairs automatically, with no code to enter.'),
        findsOneWidget,
      );
      expect(find.text('If another phone or app has it'), findsOneWidget);
      expect(find.textContaining('Close the Ember app'), findsOneWidget);
      expect(find.text('Pairing mode'), findsOneWidget);
      expect(find.text('Hold the button on the base'), findsOneWidget);
      expect(find.text('Not yet confirmed on real hardware'), findsOneWidget);
      // Implementer prose is tucked away until asked for.
      expect(find.text('Technical notes'), findsOneWidget);
      expect(find.textContaining('Reading the DSK'), findsNothing);
      await tester.tap(find.text('Technical notes'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Reading the DSK'), findsOneWidget);
      // Nothing else the block lacks gets a heading.
      expect(find.text('Forgetting a paired phone'), findsNothing);
      expect(find.text('Factory reset'), findsNothing);
    });

    SetupInstructionsDto withRoute(PairingDto pairing) => SetupInstructionsDto(
      methods: const [
        SetupMethodDto(
          name: 'Pair from the app',
          steps: [SetupStepDto(action: 'Open the app.')],
          stages: [],
          troubleshooting: [
            TroubleshootingDto(symptom: 'Will not connect', causes: []),
          ],
        ),
      ],
      pairing: pairing,
    );

    testWidgets('pairing leads a new device, follows troubleshooting after a '
        'failure', (tester) async {
      final instructions = withRoute(pairingOnly.pairing!);
      double top(String text) => tester.getTopLeft(find.text(text)).dy;

      await _pump(tester, instructions, afterFailedConnect: false);
      expect(top('Pairing'), lessThan(top('Pair from the app')));
      expect(top('Pair from the app'), lessThan(top('If it won’t connect')));

      await _pump(tester, instructions);
      expect(top('If it won’t connect'), lessThan(top('Pairing')));
      expect(top('Pairing'), lessThan(top('Pair from the app')));
    });

    testWidgets('an all-unknown block draws no section', (tester) async {
      await _pump(tester, withRoute(const PairingDto(securityMode: 'unknown')));
      expect(find.text('Pairing'), findsNothing);
      expect(find.text('Pair from the app'), findsOneWidget);
    });
  });

  testWidgets('section titles are headings for a screen reader', (
    tester,
  ) async {
    // Without them the rotor's Headings mode has nothing to step through on
    // what is one of the longest screens in the app.
    final handle = tester.ensureSemantics();
    await _pump(tester, _full);

    expect(
      tester.getSemantics(find.text('Overview')),
      isSemantics(isHeader: true, label: 'Overview'),
    );
    expect(
      tester.getSemantics(find.text('If it won’t connect')),
      isSemantics(isHeader: true),
    );
    handle.dispose();
  });
}
