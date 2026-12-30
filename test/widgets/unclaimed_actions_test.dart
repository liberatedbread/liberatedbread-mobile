// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// What a card does with the roles it was never taught: the control the spec
// describes, or an honest note, and never a silent nothing.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/services/spec_codec.dart';
import 'package:liberated_bread_mobile/widgets/filter_menu.dart';
import 'package:liberated_bread_mobile/widgets/unclaimed_actions.dart';

NetworkActionDto _network(
  String role, {
  List<String> params = const [],
  double? min,
  double? max,
  String? unit,
  List<NetworkOptionDto> choices = const [],
}) => NetworkActionDto(
  role: role,
  commandName: role,
  transport: 'http',
  userParams: params,
  readBack: const [],
  credentials: const [],
  instanceParams: const [],
  min: min,
  max: max,
  unit: unit,
  choices: choices,
);

void main() {
  final fixed = <String>[];
  final valued = <(String, double)>[];
  setUp(() {
    fixed.clear();
    valued.clear();
  });

  Future<void> pump(
    WidgetTester tester,
    List<UnclaimedAction> actions, {
    Set<String> claimed = const {},
    bool enabled = true,
  }) => tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: UnclaimedActions(
          actions: actions,
          claimed: claimed,
          enabled: enabled,
          onSend: (role) async => fixed.add(role),
          onSendValue: (role, value) async => valued.add((role, value)),
        ),
      ),
    ),
  );

  testWidgets('a fixed role is a button and a claimed one is not drawn', (
    tester,
  ) async {
    await pump(
      tester,
      [
        UnclaimedAction.network(_network('toggle')),
        UnclaimedAction.network(_network('turn_on')),
      ],
      claimed: {'turn_on'},
    );
    expect(find.byType(OutlinedButton), findsOneWidget);
    await tester.tap(find.text('Toggle'));
    expect(fixed, ['toggle']);
  });

  testWidgets('a bounded value is a slider that starts unset', (tester) async {
    await pump(tester, [
      UnclaimedAction.network(
        _network('set_effect', params: ['mode'], min: 0, max: 100),
      ),
    ]);
    expect(find.text('—'), findsOneWidget);
    await tester.tap(find.byType(Slider));
    await tester.pumpAndSettle();
    expect(valued, [('set_effect', 50.0)]);
    expect(find.text('50'), findsOneWidget);
  });

  testWidgets('listed choices are a menu that sends the raw value', (
    tester,
  ) async {
    await pump(tester, [
      UnclaimedAction.network(
        _network('set_effect', params: ['fx'], min: 0, max: 200),
        options: const [
          NetworkOptionDto(raw: '0', label: 'solid'),
          NetworkOptionDto(raw: '9', label: 'rainbow'),
        ],
      ),
    ]);
    expect(find.byType(Slider), findsNothing);
    await tester.tap(find.byType(FilterMenu));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Rainbow').last);
    await tester.pumpAndSettle();
    expect(valued, [('set_effect', 9.0)]);
  });

  testWidgets('an action\'s own names make any role a menu', (tester) async {
    await pump(tester, [
      UnclaimedAction.network(
        _network(
          'set_scene',
          params: ['scene'],
          min: 1,
          max: 2,
          choices: const [
            NetworkOptionDto(raw: '1', label: 'Ocean'),
            NetworkOptionDto(raw: '2', label: 'Romance'),
          ],
        ),
      ),
    ]);
    expect(find.byType(Slider), findsNothing);
    await tester.tap(find.byType(FilterMenu));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Romance').last);
    await tester.pumpAndSettle();
    expect(valued, [('set_scene', 2.0)]);
  });

  testWidgets('a value the spec does not describe is named, not guessed', (
    tester,
  ) async {
    await pump(tester, [
      UnclaimedAction.network(_network('set_scene', params: ['id'])),
      UnclaimedAction.network(
        _network('set_zone', params: ['a', 'b'], min: 0, max: 1),
      ),
    ]);
    expect(find.byType(Slider), findsNothing);
    expect(
      find.textContaining('Set scene, Set zone are in this device'),
      findsOneWidget,
    );
  });

  testWidgets('nothing sends while the card is inert', (tester) async {
    await pump(tester, enabled: false, [
      UnclaimedAction.network(_network('toggle')),
      UnclaimedAction.network(
        _network('set_effect', params: ['mode'], min: 0, max: 100),
      ),
    ]);
    await tester.tap(find.text('Toggle'));
    await tester.tap(find.byType(Slider));
    await tester.pumpAndSettle();
    expect(fixed, isEmpty);
    expect(valued, isEmpty);
  });
}
