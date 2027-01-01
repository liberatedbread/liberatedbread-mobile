// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// Does a real eufyMake E1 answer on its own network, with no cloud asked?
//
// P2P is the way to the printer that needs no cloud. This searches for one by
// its P2P id, opens a session, and prints how far it got. It sends no command,
// so the printer does nothing.
//
// The id is on the app's eufyMake sign-in screen after signing in, and under
// "Export your tokens and passwords". It is worth running a second time with
// the printer's internet cut off at the router.
//
// With LB_LIVE_E1_TEST_PRINT=1 on top of that, the third has the printer print
// its own test pattern, over that session alone. THAT USES INK, and prints on
// whatever is on the bed: put a test sheet down first. A printer that is busy
// fails it, with nothing sent but the question of how it is.
//
// Guarded twice like the other live suites: tagged `live_wifi`, and skipping
// itself unless LB_LIVE_E1=1.
//
//   LB_LIVE_E1=1 LB_LIVE_E1_P2P_ID=ABCDEF-012345-WXYZ \
//     flutter test --tags=live_wifi test/live/eufy_e1_lan_live_test.dart
//
// LB_LIVE_E1_HOST=<ip> tries that address as well as the broadcast one.
//
// With LB_LIVE_E1_KEY=<its MQTT key> as well, the second test asks it how it is
// over that session, as the app does, and prints what it is doing. That is a
// question only: the printer does nothing for it.
@Tags(['live_wifi'])
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/models/uv_printer.dart';
import 'package:liberated_bread_mobile/services/eufy_cloud_service.dart';
import 'package:liberated_bread_mobile/services/pppp_link.dart';
import 'package:liberated_bread_mobile/services/uv/e1_link.dart';
import 'package:liberated_bread_mobile/services/uv/e1_printer.dart';
import 'package:liberated_bread_mobile/services/uv/uv_printer_controller.dart';

import '../helpers/host_rust_lib.dart';

void main() {
  test(
    'a real E1 opens a P2P session on this network',
    () async {
      final env = Platform.environment;
      final id = env['LB_LIVE_E1_P2P_ID'];
      if (env['LB_LIVE_E1'] != '1' || id == null) {
        markTestSkipped(
          'live hardware run not requested '
          '(set LB_LIVE_E1=1 and LB_LIVE_E1_P2P_ID=<id>)',
        );
        return;
      }
      expect(await initHostRustLib(), isTrue, reason: 'needs the Rust library');

      // A failure says whether the printer was found and opened no session, or
      // was not found at all.
      final link = await PpppLink.open(
        id,
        lastAddress: env['LB_LIVE_E1_HOST'],
        within: const Duration(seconds: 15),
      );
      printOnFailure('open with ${link.address.address}');
      addTearDown(link.close);

      // Whatever it says unasked, by channel: what the next step has to read.
      // Lengths only, since the content may be private to its owner.
      final said = <String>[];
      final listening = link.data.listen(
        (data) =>
            said.add('channel ${data.channel}: ${data.bytes.length} bytes'),
      );
      await Future<void>.delayed(const Duration(seconds: 5));
      await listening.cancel();
      // ignore: avoid_print
      print(
        'P2P session open with the printer.\n'
        '${said.isEmpty ? 'It said nothing unasked.' : said.join('\n')}',
      );
    },
    timeout: const Timeout(Duration(minutes: 1)),
  );

  test(
    'a real E1 says how it is on this network, with no cloud asked',
    () async {
      final env = Platform.environment;
      final id = env['LB_LIVE_E1_P2P_ID'];
      final key = env['LB_LIVE_E1_KEY'];
      if (env['LB_LIVE_E1'] != '1' || id == null || key == null) {
        markTestSkipped(
          'live hardware run not requested (set LB_LIVE_E1=1, '
          'LB_LIVE_E1_P2P_ID=<id> and LB_LIVE_E1_KEY=<key>)',
        );
        return;
      }
      expect(await initHostRustLib(), isTrue, reason: 'needs the Rust library');

      final heard = <E1Message>[];
      final link = await E1LocalLink.open(
        heard.add,
        printer: EufyDevice(
          stationSn: 'live',
          secretKey: key,
          p2pDid: id,
          address: env['LB_LIVE_E1_HOST'],
        ),
      );
      addTearDown(link.close);

      // Twice, the second time past the age the printer ends a session at:
      // the link has to have opened another by then.
      for (final wait in [3, 17]) {
        heard.clear();
        await link.send({'commandType': e1StatusQuery, 'value': 0});
        await Future<void>.delayed(const Duration(seconds: 3));
        final kinds = {for (final said in heard) said['commandType']};
        expect(kinds, contains(1000), reason: 'it says what it is doing');
        final state = heard.lastWhere((m) => m['commandType'] == 1000);
        // ignore: avoid_print
        print('It answered with ${kinds.length} kinds of message: $state');
        await Future<void>.delayed(Duration(seconds: wait));
      }
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );

  test(
    'a real E1 prints its test pattern with no cloud asked',
    () async {
      final env = Platform.environment;
      final id = env['LB_LIVE_E1_P2P_ID'];
      final key = env['LB_LIVE_E1_KEY'];
      if (env['LB_LIVE_E1'] != '1' ||
          env['LB_LIVE_E1_TEST_PRINT'] != '1' ||
          id == null ||
          key == null) {
        markTestSkipped(
          'not asked to print (set LB_LIVE_E1_TEST_PRINT=1 as well; it uses '
          'ink)',
        );
        return;
      }
      expect(await initHostRustLib(), isTrue, reason: 'needs the Rust library');

      // The local way only: there is no cloud link for it to fall back to.
      final printer = E1Printer(
        id: 'live',
        name: 'Live E1',
        connect: (hear) => E1LocalLink.open(
          hear,
          printer: EufyDevice(
            stationSn: 'live',
            secretKey: key,
            p2pDid: id,
            address: env['LB_LIVE_E1_HOST'],
          ),
        ),
        isNearby: () async => true,
      );
      addTearDown(printer.dispose);
      final seen = <String>[];
      final watching = printer.statusChanges.listen((status) {
        final line =
            '${status.phase.name} ${status.activity ?? ''} '
            '${status.progress == null ? '' : '${(status.progress! * 100).round()}%'} '
            '(${status.route?.name})';
        if (seen.isEmpty || seen.last != line) {
          seen.add(line);
          // ignore: avoid_print
          print(line);
        }
      });
      addTearDown(watching.cancel);

      Future<void> until(
        bool Function(UvPrinterStatus) test,
        Duration within,
      ) async {
        final waited = Stopwatch()..start();
        while (!test(printer.status)) {
          if (waited.elapsed > within) {
            fail('still ${printer.status.phase.name} after $within');
          }
          await Future<void>.delayed(const Duration(seconds: 1));
        }
      }

      await until(
        (s) => s.phase != UvPhase.unknown,
        const Duration(seconds: 30),
      );
      expect(printer.status.phase, UvPhase.idle, reason: 'it is busy');
      expect(printer.status.route, UvRoute.local);

      final pattern = printer.tasks.firstWhere((t) => t.id == 'test-print');
      await printer.run(UvRunTask(pattern));
      await until(
        (s) => s.phase == UvPhase.printing,
        const Duration(minutes: 1),
      );
      expect(printer.status.activity, 'Its test pattern');

      // And back, when it is done.
      await until((s) => s.phase == UvPhase.idle, const Duration(minutes: 12));
    },
    timeout: const Timeout(Duration(minutes: 15)),
  );
}
