// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/services/linux_spp_transport.dart';

void main() {
  group('sppPollVerdict', () {
    const pollin = 1, pollout = 4, pollerr = 8, pollhup = 0x10, pollnval = 0x20;

    // Before the fix any hangup failed the wait, so a printer that sent its
    // last status frame and closed had that frame thrown away.
    test('data that arrived before a hangup is read', () {
      expect(sppPollVerdict(pollin, pollin | pollhup), SppPollVerdict.ready);
      expect(sppPollVerdict(pollin, pollin | pollerr), SppPollVerdict.ready);
    });

    test('a hangup or error with nothing to read is a dropped link', () {
      expect(sppPollVerdict(pollin, pollhup), SppPollVerdict.dropped);
      expect(sppPollVerdict(pollin, pollerr), SppPollVerdict.dropped);
      expect(sppPollVerdict(pollin, pollnval), SppPollVerdict.dropped);
    });

    test('a failed connect is not a writable socket', () {
      expect(
        sppPollVerdict(pollout, pollout | pollerr),
        SppPollVerdict.dropped,
      );
      expect(
        sppPollVerdict(pollout, pollout | pollhup),
        SppPollVerdict.dropped,
      );
      expect(sppPollVerdict(pollout, pollout), SppPollVerdict.ready);
    });

    test('a wake for something else waits again', () {
      expect(sppPollVerdict(pollin, pollout), SppPollVerdict.notYet);
      expect(sppPollVerdict(pollin, 0), SppPollVerdict.notYet);
    });
  });
}
