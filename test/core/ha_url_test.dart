// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/core/ha_url.dart';

void main() {
  group('classifyHaUrl', () {
    const cases = <String, HaUrlKind>{
      // Private/LAN addresses.
      'http://192.168.1.10:8123': HaUrlKind.privateLan,
      'http://10.0.0.5:8123': HaUrlKind.privateLan,
      'http://172.16.0.1:8123': HaUrlKind.privateLan,
      'http://172.31.255.255': HaUrlKind.privateLan,
      'http://169.254.1.1': HaUrlKind.privateLan,
      'http://127.0.0.1:8123': HaUrlKind.privateLan,
      'http://localhost:8123': HaUrlKind.privateLan,
      // Names only a home resolver answers.
      'http://homeassistant:8123': HaUrlKind.privateLan,
      'ha:8123': HaUrlKind.privateLan,
      'http://ha.home.arpa:8123': HaUrlKind.privateLan,
      // An IPv6 literal is not a bare name; a global one is public.
      'http://[2001:db8::1]:8123': HaUrlKind.publicHttp,
      // IPv6 that never leaves the LAN: loopback, link-local, unique-local.
      'http://[::1]:8123': HaUrlKind.privateLan,
      'http://[fe80::1]:8123': HaUrlKind.privateLan,
      'http://[fd00::1]:8123': HaUrlKind.privateLan,
      'http://[fc00:1234::5]:8123': HaUrlKind.privateLan,
      // fc00::/7 ends at fdff::; fe00:: is not unique-local.
      'http://[fe00::1]:8123': HaUrlKind.publicHttp,
      // Not private: outside 172.16/12.
      'http://172.32.0.1': HaUrlKind.publicHttp,
      // mDNS.
      'http://homeassistant.local:8123': HaUrlKind.mdnsLocal,
      // Tailscale.
      'https://ha.tail1234.ts.net': HaUrlKind.tailscale,
      'https://ha.TAIL1234.TS.NET': HaUrlKind.tailscale,
      'http://100.101.1.2:8123': HaUrlKind.tailscale,
      // CGNAT boundary checks.
      'http://100.63.0.1': HaUrlKind.publicHttp,
      'http://100.128.0.1': HaUrlKind.publicHttp,
      // Public.
      'https://ha.example.com': HaUrlKind.publicHttps,
      'http://ha.example.com': HaUrlKind.publicHttp,
      // Invalid.
      '': HaUrlKind.invalid,
      'not a url at all': HaUrlKind.invalid,
      'ftp://ha.example.com': HaUrlKind.invalid,
    };

    cases.forEach((input, expected) {
      test('"$input" -> $expected', () {
        expect(classifyHaUrl(input), expected);
      });
    });

    test('defaults to http scheme when missing', () {
      expect(classifyHaUrl('192.168.1.10:8123'), HaUrlKind.privateLan);
      expect(classifyHaUrl('ha.example.com'), HaUrlKind.publicHttp);
    });
  });

  group('normalizeHaBaseUrl', () {
    test('trims whitespace and trailing slashes', () {
      expect(
        normalizeHaBaseUrl('  http://ha.local:8123/  '),
        'http://ha.local:8123',
      );
      expect(
        normalizeHaBaseUrl('http://ha.local:8123///'),
        'http://ha.local:8123',
      );
    });

    test('adds http scheme when missing', () {
      expect(normalizeHaBaseUrl('ha.local:8123'), 'http://ha.local:8123');
    });

    test('keeps https scheme', () {
      expect(normalizeHaBaseUrl('https://ha.ts.net'), 'https://ha.ts.net');
    });

    test('empty stays empty', () {
      expect(normalizeHaBaseUrl('   '), '');
    });
  });

  group('isPrivateIpv4', () {
    test('rejects non-IP and out-of-range octets', () {
      expect(isPrivateIpv4('example.com'), isFalse);
      expect(isPrivateIpv4('192.168.1'), isFalse);
      expect(isPrivateIpv4('192.168.1.256'), isFalse);
    });
  });

  group('isPrivateIpv6', () {
    test('a zone id does not hide a link-local address', () {
      expect(isPrivateIpv6('fe80::1%en0'), isTrue);
      expect(isPrivateIpv6('fe80::1'), isTrue);
    });

    test('a global or mapped-public address is not private', () {
      expect(isPrivateIpv6('2001:db8::1'), isFalse);
      expect(isPrivateIpv6('::ffff:8.8.8.8'), isFalse);
      expect(isPrivateIpv6('192.168.1.10'), isFalse);
    });
  });

  group('haUrlProblem', () {
    test('a usable address has no problem', () {
      for (final ok in [
        'http://homeassistant.local:8123',
        'homeassistant.local:8123',
        'https://ha.example.com/',
        'http://192.168.1.10:8123',
        'http://[fd00::1]:8123',
        'http://ha.example.com.:8123',
        'ha',
      ]) {
        expect(haUrlProblem(ok), isNull, reason: ok);
      }
    });

    // Each malformed shape gets the sentence that says how to fix it. The
    // first six used to throw FormatException inside the API client, which
    // the screen showed as "Something went wrong".
    const cases = <String, String>{
      'http://ha.local:8123:8123': 'port must be a number',
      'http://ha.local:abc': 'port must be a number',
      'homeassistant.local:8123:': 'port must be a number',
      'http://[::1': 'not a valid address',
      'https:ha.local': 'Start the address with http://',
      'http://ha.local:8123|': 'port must be a number',
      'http://ha local:8123': 'cannot contain spaces',
      'ftp://ha.local': 'Use an http:// or https://',
      'http:/ha.local': 'Start the address with http://',
      'http//ha.local': 'Start the address with http://',
      'http://ha.local:99999': 'between 1 and 65535',
      'http://ha.local:0': 'between 1 and 65535',
      'http://user@ha.local:8123': 'only the server address',
      'http://ha.local:8123/?x=1': 'only the server address',
      'http://ha.local:8123/#x': 'only the server address',
      'http://ha..local:8123': 'server name is not valid',
      'http://-ha.local': 'server name is not valid',
      'http://ha%zz': 'server name is not valid',
    };
    cases.forEach((input, problem) {
      test(input, () {
        expect(haUrlProblem(input), contains(problem));
        expect(classifyHaUrl(input), HaUrlKind.invalid);
      });
    });
  });
}
