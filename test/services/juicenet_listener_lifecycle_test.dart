// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// The JuiceNet listener knowing whether it is still listening. iOS takes a
// suspended app's sockets back, and dart:io closes a datagram socket after
// reporting an error on it; `listening` used to be "a socket object
// exists", which stayed true through both.
import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/services/juicenet_listener.dart';

Future<void> _settle() =>
    Future<void>.delayed(const Duration(milliseconds: 50));

/// A free loopback UDP port that nothing asking for "any port" can be given.
///
/// These tests close a socket and bind its port again. With a port the
/// system picked (bind 0) that port goes back into the ephemeral pool for
/// the moment in between, and anything else binding 0 just then — the
/// suites this one runs beside bind ports by the hundred — can be handed
/// it; held for longer than the listener's retries, that failed whichever
/// rebind test was unlucky (seen as "a resume landing while start is still
/// binding does not bind twice"; one rebind in ~800 lost its port this way
/// with forty listeners in one process). A charger is pointed at a
/// configured port, never an ephemeral one, so the tests use one too:
/// below both macOS's (49152+) and Linux's (32768+) ephemeral ranges.
Future<int> _portOutsideEphemeralRange() async {
  final random = Random();
  for (var attempt = 0; attempt < 50; attempt++) {
    final port = 20000 + random.nextInt(10000);
    final RawDatagramSocket probe;
    try {
      probe = await RawDatagramSocket.bind(InternetAddress.loopbackIPv4, port);
    } on SocketException {
      continue;
    }
    // Closed for certain before it is handed out: close() only asks.
    final closed = Completer<void>();
    probe.listen((_) {}, onDone: closed.complete);
    probe.close();
    await closed.future.timeout(const Duration(seconds: 2), onTimeout: () {});
    return port;
  }
  throw StateError('no free UDP port between 20000 and 30000');
}

void main() {
  late List<RawDatagramSocket> bound;
  late List<int> askedFor;
  SocketException? failBinds;

  /// What a bind of port 0 is given in these tests, standing in for the
  /// system's choice — see [_portOutsideEphemeralRange].
  late int assigned;

  JuiceNetListener make() => JuiceNetListener(
    port: 0,
    rebindOnResume: false,
    bind: (port) async {
      askedFor.add(port);
      final failure = failBinds;
      if (failure != null) throw failure;
      final socket = await RawDatagramSocket.bind(
        InternetAddress.loopbackIPv4,
        port == 0 ? assigned : port,
      );
      bound.add(socket);
      return socket;
    },
  );

  setUp(() async {
    bound = [];
    askedFor = [];
    failBinds = null;
    assigned = await _portOutsideEphemeralRange();
  });

  test('status follows start and stop', () async {
    final listener = make();
    addTearDown(listener.dispose);
    final seen = <JuiceNetListenerStatus>[];
    listener.status.addListener(() => seen.add(listener.status.value));

    expect(listener.listening, isFalse);
    expect(listener.status.value, JuiceNetListenerStatus.stopped);
    await listener.start();
    expect(listener.listening, isTrue);
    await listener.stop();
    expect(listener.listening, isFalse);
    expect(listener.boundPort, isNull);
    expect(seen, [
      JuiceNetListenerStatus.listening,
      JuiceNetListenerStatus.stopped,
    ]);
  });

  test('a socket closed underneath it is reported as lost', () async {
    final listener = make();
    addTearDown(listener.dispose);
    await listener.start();

    // What iOS does to a suspended app's socket, as far as dart:io can
    // tell: it is simply closed.
    bound.single.close();
    await _settle();

    expect(listener.listening, isFalse);
    expect(listener.status.value, JuiceNetListenerStatus.lost);
    expect(listener.lostReason, isNotNull);
    expect(listener.boundPort, isNull);
  });

  test('rebind takes the same port again after a loss', () async {
    final listener = make();
    addTearDown(listener.dispose);
    await listener.start();
    final port = listener.boundPort!;
    bound.single.close();
    await _settle();

    expect(await listener.rebind(), isTrue);
    expect(listener.listening, isTrue);
    expect(listener.lostReason, isNull);
    // The charger was pointed at this port; an ephemeral 0 must not move it.
    expect(askedFor, [0, port]);
    expect(listener.boundPort, port);
  });

  test('rebind replaces a socket that still looks alive, and the old '
      'socket closing is not a loss', () async {
    final listener = make();
    addTearDown(listener.dispose);
    await listener.start();
    final port = listener.boundPort!;

    expect(await listener.rebind(), isTrue);
    await _settle();

    expect(bound, hasLength(2));
    expect(listener.status.value, JuiceNetListenerStatus.listening);
    expect(listener.boundPort, port);
  });

  test('a rebind that cannot have the port stays lost and says why', () async {
    final listener = make();
    addTearDown(listener.dispose);
    await listener.start();
    listener.rebindRetryDelay = const Duration(milliseconds: 1);
    failBinds = const SocketException(
      'bind failed',
      osError: OSError('Address already in use', 48),
    );

    expect(await listener.rebind(), isFalse);
    expect(listener.status.value, JuiceNetListenerStatus.lost);
    expect(listener.lostReason, contains('Address already in use'));
    // It asked more than once before giving up: the port it just closed
    // can take a moment to come free.
    expect(askedFor.length, 1 + JuiceNetListener.rebindAttempts);

    // And the next return to the foreground can still recover.
    failBinds = null;
    expect(await listener.rebind(), isTrue);
    expect(listener.listening, isTrue);
  });

  test('a port that is briefly still in use is waited out', () async {
    final listener = make();
    addTearDown(listener.dispose);
    await listener.start();
    listener.rebindRetryDelay = const Duration(milliseconds: 20);
    failBinds = const SocketException(
      'bind failed',
      osError: OSError('Address already in use', 48),
    );
    final rebinding = listener.rebind();
    await Future<void>.delayed(const Duration(milliseconds: 10));
    failBinds = null;

    expect(await rebinding, isTrue);
    expect(listener.status.value, JuiceNetListenerStatus.listening);
  });

  test('rebind does nothing for a listener that was stopped or never '
      'started', () async {
    final listener = make();
    addTearDown(listener.dispose);
    expect(await listener.rebind(), isFalse);
    await listener.start();
    await listener.stop();
    expect(await listener.rebind(), isFalse);
    expect(bound, hasLength(1));
    expect(listener.status.value, JuiceNetListenerStatus.stopped);
  });

  test('a resume landing while start is still binding does not bind '
      'twice', () async {
    final listener = make();
    addTearDown(listener.dispose);
    final starting = listener.start();
    final rebinding = listener.rebind();
    await starting;
    await rebinding;
    await _settle();
    // start, then the rebind's replacement — never two live at once.
    expect(listener.listening, isTrue);
    expect(bound.length, 2);
    expect(bound.first.port, bound.last.port);
    // One ask each: nothing else can be handed [assigned] in between, and
    // the rebind waits for the first socket to finish closing.
    expect(askedFor, [0, assigned]);
  });

  test('back-to-back rebinds each get the port at the first ask', () async {
    // close() only asks; the port is "in use" until dart:io has let go of
    // the descriptor, so rebind waits for the old socket's `closed` event
    // before it binds. On this loopback the gap is too short to lose
    // without the wait, so this does not prove the wait — it pins the
    // outcome it is for: no rebind in a run of them needs a timed retry,
    // and none is told a loss by the socket it replaced.
    final listener = make();
    addTearDown(listener.dispose);
    await listener.start();
    listener.rebindRetryDelay = Duration.zero;
    for (var i = 0; i < 25; i++) {
      expect(await listener.rebind(), isTrue, reason: 'rebind $i');
    }
    expect(askedFor, [0, ...List.filled(25, assigned)]);
    expect(listener.boundPort, assigned);
    expect(listener.status.value, JuiceNetListenerStatus.listening);
    expect(listener.lostReason, isNull);
  });
}
