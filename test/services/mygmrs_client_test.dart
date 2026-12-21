// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:liberated_bread_mobile/models/radio_channel.dart';
import 'package:liberated_bread_mobile/models/suggested_channel.dart';
import 'package:liberated_bread_mobile/services/mygmrs_client.dart';
import 'package:liberated_bread_mobile/services/repeater_source.dart';

const _userAgent = 'LiberatedBreadMobile/test (+https://example.invalid)';

MyGmrsClient _client(MockClient mock) =>
    MyGmrsClient(client: mock, userAgent: _userAgent);

MyGmrsClient _answering(String body, {int status = 200}) => _client(
  MockClient(
    (_) async => http.Response(
      body,
      status,
      headers: {'content-type': 'application/json'},
    ),
  ),
);

void main() {
  late String fixture;

  setUpAll(() async {
    fixture = await File('test/fixtures/radio/mygmrs_ri.json').readAsString();
  });

  test('identifies itself and its attribution', () {
    final client = _answering('{"items": []}');
    expect(client.id, 'mygmrs');
    expect(client.displayName, 'myGMRS');
    expect(client.attribution, contains('myGMRS'));
  });

  test('is not told about Canada, where it lists nothing', () async {
    final client = _client(
      MockClient((request) async => fail('asked for ${request.url}')),
    );
    expect(await client.fetchByState('ON'), isEmpty);
  });

  test('needs no configuration', () async {
    expect(await _answering('{"items": []}').isConfigured(), isTrue);
  });

  test(
    'asks for the state it was given, as JSON, identifying itself',
    () async {
      late http.Request seen;
      final client = _client(
        MockClient((request) async {
          seen = request;
          return http.Response('{"items": []}', 200);
        }),
      );
      await client.fetchByState('RI');

      expect(seen.url.host, 'api.mygmrs.com');
      expect(seen.url.path, '/repeaters');
      expect(seen.url.queryParameters['state'], 'RI');
      // 25 is the default page; 50 is the most an anonymous caller may ask.
      expect(seen.url.queryParameters['limit'], '50');
      expect(seen.url.queryParameters, isNot(contains('skip')));
      expect(seen.headers['User-Agent'], _userAgent);
      expect(seen.headers['Accept'], contains('json'));
    },
  );

  group('parsing', () {
    test('builds a GMRS repeater pair from an output frequency', () async {
      final listings = await _answering(fixture).fetchByState('RI');
      final first = listings.first;

      expect(first.channel.rxFreqHz, 462625000);
      // The input is fixed at +5 MHz by the channel plan, which is why the
      // feed does not carry one.
      expect(first.channel.txFreqHz, 467625000);
      expect(first.channel.offsetHz, MyGmrsClient.repeaterOffsetHz);
      expect(first.category, SuggestionCategory.gmrs);
      expect(first.callsign, 'kt1est');
      expect(first.location!.lat, closeTo(41.498, 0.001));
    });

    test('parses the frequency exactly', () async {
      // "462.625" through a double is 462624999.99999994. A hertz low here
      // would break de-duplication against the same repeater from elsewhere.
      final listings = await _answering(fixture).fetchByState('RI');
      expect(listings.first.channel.rxFreqHz, 462625000);
    });

    test('says on every listing that the tone is not published', () async {
      // The feed has no tone field at all, and most GMRS repeaters are
      // tone-protected: a channel built from this hears the repeater and
      // never keys it. Saying so is the difference between a working channel
      // and a mystery.
      final listings = await _answering(fixture).fetchByState('RI');
      expect(listings, isNotEmpty);
      for (final listing in listings) {
        expect(listing.channel.txTone, ToneSetting.none);
        expect(listing.details, contains('Tone not published'));
      }
    });

    test('carries the town and the system type into the details', () async {
      final listings = await _answering(fixture).fetchByState('RI');
      expect(listings.first.details, contains('Testville'));
      expect(listings.first.details, contains('Open System'));
    });

    test('flags a repeater that is not online', () async {
      final listings = await _answering(fixture).fetchByState('RI');
      final offline = listings.firstWhere(
        (l) => l.channel.name == 'Far Ridge Ch 17',
      );
      expect(offline.details, contains('Offline'));
    });

    test('drops listings that cannot be placed or tuned', () async {
      // Five items in the fixture; two are unusable. A listing with no
      // position cannot be distance-ranked, and offering it unranked would
      // put a repeater 400 km away at the top of the list. One whose name
      // points at no channel cannot be programmed at all.
      final listings = await _answering(fixture).fetchByState('RI');
      expect(
        [for (final l in listings) l.channel.name],
        ['Test Hill 625', 'Far Ridge Ch 17', 'Bayview_462.575'],
      );
    });

    test('reads the channel from the name, since the feed has no '
        'Frequency field any more', () async {
      final listings = await _answering(fixture).fetchByState('RI');
      expect(
        {for (final l in listings) l.channel.name: l.channel.rxFreqHz},
        {
          'Test Hill 625': 462625000,
          'Far Ridge Ch 17': 462600000,
          'Bayview_462.575': 462575000,
        },
      );
      for (final listing in listings) {
        expect(listing.details, contains('read from the listing name'));
      }
    });

    test('still honours a Frequency field if the feed sends one', () async {
      final listings = await _answering('''
        {"success": true, "info": {"total": 1}, "items": [
          {"ID": 1, "Name": "Hill 700", "Frequency": "462.650",
           "Latitude": 41.5, "Longitude": -71.3}
        ]}
      ''').fetchByState('RI');
      // The field wins over the name, and nothing claims it was inferred.
      expect(listings.single.channel.rxFreqHz, 462650000);
      expect(listings.single.details, isNot(contains('listing name')));
    });

    test('says how much of the state it could not use', () async {
      final report = await _answering(fixture).fetchStateReporting('RI');
      expect(report.listings, hasLength(3));
      final shortfall = report.shortfall!;
      expect(shortfall.kind, SourceFailureKind.incomplete);
      expect(shortfall.sourceId, 'mygmrs');
      expect(shortfall.message, contains('3 of 5'));
      expect(shortfall.message, contains('1 names no channel'));
      expect(shortfall.message, contains('1 has no map position'));
    });

    test('a state where nothing is usable is a failure, not an empty '
        'state', () async {
      // The regression this guards: the feed dropped its Frequency field
      // and every state silently became "no repeaters here".
      SourceFailure? failure;
      try {
        await _answering('''
          {"success": true, "info": {"total": 2}, "items": [
            {"ID": 1, "Name": "Waco", "Latitude": 31.5, "Longitude": -97.1},
            {"ID": 2, "Name": "Hood County", "Latitude": 32.4,
             "Longitude": -97.8}
          ]}
        ''').fetchByState('TX');
      } on RepeaterSourceException catch (error) {
        failure = error.failure;
      }
      expect(failure, isNotNull);
      expect(failure!.kind, SourceFailureKind.parse);
      expect(failure.message, contains('listed 2 repeaters in TX'));
      expect(failure.message, contains('2 name no channel'));
      expect(failure.message.toLowerCase(), contains('cached'));
    });

    test('is wideband: both halves of a pair are 20 kHz main channels '
        '(47 CFR 95.1773(a))', () async {
      // The mode reaches the radio as the codeplug's bandwidth bit; a
      // narrow default put quiet audio into every wide GMRS repeater.
      final listings = await _answering(fixture).fetchByState('RI');
      expect(listings, isNotEmpty);
      for (final listing in listings) {
        expect(listing.channel.mode, ChannelMode.fm);
      }
    });

    test('an empty state is an empty list, not a failure', () async {
      final listings = await _answering(
        '{"success": true, "items": []}',
      ).fetchByState('WY');
      expect(listings, isEmpty);
    });
  });

  group('paging', () {
    /// A feed of [total] items served [served] at a time, honouring `skip`
    /// unless [ignoreSkip]. Every request is recorded.
    MyGmrsClient paged(
      List<Uri> requests, {
      required int total,
      int served = 50,
      bool ignoreSkip = false,
    }) => _client(
      MockClient((request) async {
        requests.add(request.url);
        final skip = ignoreSkip
            ? 0
            : int.parse(request.url.queryParameters['skip'] ?? '0');
        final end = (skip + served).clamp(0, total);
        final items = [
          for (var i = skip; i < end; i++)
            '{"ID": $i, "Name": "Site $i 550", '
                '"Latitude": 41.5, "Longitude": -71.3}',
        ];
        return http.Response(
          '{"success": true, "info": {"total": $total}, '
          '"items": [${items.join(',')}]}',
          200,
        );
      }),
    );

    test('walks every page with skip until the total is reached', () async {
      final requests = <Uri>[];
      final report = await paged(
        requests,
        total: 120,
      ).fetchStateReporting('TX');
      expect(report.listings, hasLength(120));
      expect(report.shortfall, isNull);
      expect(
        [for (final uri in requests) uri.queryParameters['skip']],
        [null, '50', '100'],
      );
    });

    test('copes with a smaller page than it asked for', () async {
      // If the anonymous cap drops below 50 the API may send fewer; skip
      // advances by what actually arrived, so nothing is jumped over.
      final requests = <Uri>[];
      final report = await paged(
        requests,
        total: 60,
        served: 25,
      ).fetchStateReporting('TX');
      expect(report.listings, hasLength(60));
      expect(requests, hasLength(3));
    });

    test('stops, and says so, when the API ignores skip', () async {
      final requests = <Uri>[];
      final report = await paged(
        requests,
        total: 80,
        served: 25,
        ignoreSkip: true,
      ).fetchStateReporting('TX');
      // The second page repeated the first: stop rather than loop, and
      // report the 55 the API never sent instead of passing 25 off as 80.
      expect(requests, hasLength(2));
      expect(report.listings, hasLength(25));
      expect(report.shortfall!.message, contains('25 of 80'));
      expect(report.shortfall!.message, contains('55 were not sent'));
    });

    /// A feed that serves full pages forever, or [pages] then a short one,
    /// never sending `info.total` and never repeating unless [ignoreSkip].
    /// Without [ids] its items carry no `ID`.
    MyGmrsClient untotalled(
      List<Uri> requests, {
      bool ignoreSkip = false,
      bool ids = true,
      bool sendTotal = false,
      int total = 0,
    }) => _client(
      MockClient((request) async {
        requests.add(request.url);
        final skip = ignoreSkip
            ? 0
            : int.parse(request.url.queryParameters['skip'] ?? '0');
        final items = [
          for (var i = skip; i < skip + 50; i++)
            '{${ids ? '"ID": $i, ' : ''}"Name": "Site $i 550", '
                '"Latitude": 41.5, "Longitude": -71.3}',
        ];
        final info = sendTotal ? '"info": {"total": $total}, ' : '';
        return http.Response(
          '{"success": true, $info"items": [${items.join(',')}]}',
          200,
        );
      }),
    );

    test(
      'a repeated page with no total still says the list is short',
      () async {
        // D3: with no info.total the shortfall was computed against what
        // arrived, so stopping on a repeat reported a whole state.
        final requests = <Uri>[];
        final report = await untotalled(
          requests,
          ignoreSkip: true,
        ).fetchStateReporting('TX');
        expect(requests, hasLength(2));
        expect(report.listings, hasLength(50));
        final shortfall = report.shortfall!;
        expect(shortfall.kind, SourceFailureKind.incomplete);
        expect(shortfall.message, contains('50 of at least 50'));
        expect(shortfall.message, contains('repeated a page'));
      },
    );

    test('an ID-less repeated page with no total is caught too', () async {
      final requests = <Uri>[];
      final report = await untotalled(
        requests,
        ignoreSkip: true,
        ids: false,
      ).fetchStateReporting('TX');
      expect(requests, hasLength(2));
      expect(report.listings, hasLength(50));
      expect(report.shortfall!.message, contains('repeated a page'));
    });

    test('an ID-less repeated page is not counted twice against a '
        'total', () async {
      // D3, pass 2: total 80, two identical ID-less 50-item pages. Before,
      // every entry was new, skip reached 100 >= 80, and 100 listings came
      // back with no shortfall: half of them the same 50 twice.
      final requests = <Uri>[];
      final report = await untotalled(
        requests,
        ignoreSkip: true,
        ids: false,
        sendTotal: true,
        total: 80,
      ).fetchStateReporting('TX');
      expect(requests, hasLength(2));
      expect(report.listings, hasLength(50));
      final message = report.shortfall!.message;
      expect(message, contains('50 of 80'));
      expect(message, contains('30 were not sent'));
      expect(message, contains('repeated a page'));
    });

    test('hitting the page cap says the list is short', () async {
      final requests = <Uri>[];
      final report = await untotalled(requests).fetchStateReporting('TX');
      expect(requests, hasLength(MyGmrsClient.maxPages));
      // Every page arrived (some generated names read as no channel, so
      // the count of usable listings is not the point here).
      final message = report.shortfall!.message;
      expect(message, contains('of at least ${MyGmrsClient.maxPages * 50}'));
      expect(message, contains('stopped after ${MyGmrsClient.maxPages} pages'));
    });

    test('a refused request says what the API said', () async {
      SourceFailure? failure;
      try {
        await _answering(
          '{"success": false, "message": "limit cannot exceed 50 for '
          'anonymous requests"}',
        ).fetchByState('TX');
      } on RepeaterSourceException catch (error) {
        failure = error.failure;
      }
      expect(failure?.kind, SourceFailureKind.parse);
      expect(failure?.message, contains('limit cannot exceed 50'));
    });
  });

  group('channel from the name', () {
    // Every name here is shaped like one seen in the live feed.
    const cases = <String, int?>{
      'Paris 700': 462700000,
      'Addicks-Howell 700': 462700000,
      'Flintrock Hill-625': 462625000,
      'Taylor725': 462725000,
      'LV650': 462650000,
      'Weslaco GMRS 650': 462650000,
      'HASLET_462.575': 462575000,
      'Lake 462.7250': 462725000,
      // The input of a pair names the same pair.
      'Ridge 467.600': 462600000,
      'Carlos 725 - Ch 22': 462725000,
      'Lubbock 575 GMRS 16': 462575000,
      'GMRS19R': 462650000,
      'GMRS22R': 462725000,
      'Summit Channel 15': 462550000,
      // Nothing to read.
      'Henderson': null,
      'Portsmouth EMA': null,
      'SA GMRS Northeast': null,
      // Not a repeater output, or not GMRS at all.
      'DTO 770': null,
      'X370 Energy Corridor HTX': null,
      'Dallas County REACT Ch 1': null,
      'DCR Channel 3': null,
      'Hill 462.5625': null,
      'KJ7RF 442.600': null,
      // GMRS callsigns are four letters and three digits.
      'WRPG595 POC': null,
      'WTST625': null,
      'WTST625 Hill 700': 462700000,
      // Two channels named: which one is a guess, so neither.
      'Hill 550 / Peak 600': null,
      'Carlos 725 - Ch 15': null,
      // Digits that are part of a longer number.
      'Route 1550': null,
      'Ch 222': null,
    };
    for (final MapEntry(key: name, value: hz) in cases.entries) {
      test('"$name" -> ${hz ?? 'none'}', () {
        expect(MyGmrsClient.outputHzFromName(name), hz);
      });
    }

    test('no name is no channel', () {
      expect(MyGmrsClient.outputHzFromName(null), isNull);
    });
  });

  group('failures', () {
    Future<SourceFailure> failureFrom(Future<void> Function() run) async {
      try {
        await run();
      } on RepeaterSourceException catch (error) {
        return error.failure;
      }
      fail('expected a RepeaterSourceException');
    }

    test('a rate limit says so, and says to wait', () async {
      final failure = await failureFrom(
        () => _answering('slow down', status: 429).fetchByState('RI'),
      );
      expect(failure.kind, SourceFailureKind.rateLimited);
      expect(failure.message.toLowerCase(), contains('slow down'));
      expect(failure.isActionable, isFalse);
    });

    test('a server error is a network failure', () async {
      final failure = await failureFrom(
        () => _answering('boom', status: 503).fetchByState('RI'),
      );
      expect(failure.kind, SourceFailureKind.network);
      expect(failure.message, contains('503'));
    });

    test('an unreachable service is a network failure', () async {
      final client = _client(
        MockClient(
          (_) async => throw const SocketException('no route to host'),
        ),
      );
      final failure = await failureFrom(() => client.fetchByState('RI'));
      expect(failure.kind, SourceFailureKind.network);
    });

    test('a failed TLS handshake is a network failure, not a raw '
        'exception', () async {
      // IOClient wraps only SocketException and HttpException; a captive
      // portal answering for the host with the wrong certificate arrives as
      // a HandshakeException, which used to escape getJson and fail the
      // whole suggestion search.
      final client = _client(
        MockClient(
          (_) async =>
              throw const HandshakeException('CERTIFICATE_VERIFY_FAILED'),
        ),
      );
      final failure = await failureFrom(() => client.fetchByState('RI'));
      expect(failure.kind, SourceFailureKind.network);
      expect(failure.message, contains('secure connection failed'));
    });

    test('a timeout is a network failure that mentions the cache', () async {
      final client = MyGmrsClient(
        client: MockClient((_) => Completer<http.Response>().future),
        userAgent: _userAgent,
        timeout: const Duration(milliseconds: 20),
      );
      final failure = await failureFrom(() => client.fetchByState('RI'));
      expect(failure.kind, SourceFailureKind.network);
      expect(failure.message.toLowerCase(), contains('cached'));
    });

    test('a non-JSON body is a parse failure', () async {
      final failure = await failureFrom(
        () => _answering('<html>maintenance</html>').fetchByState('RI'),
      );
      expect(failure.kind, SourceFailureKind.parse);
    });

    test('JSON of the wrong shape is a parse failure', () async {
      for (final body in ['[1,2,3]', '{"success": true}', '{"items": 7}']) {
        final failure = await failureFrom(
          () => _answering(body).fetchByState('RI'),
        );
        expect(failure.kind, SourceFailureKind.parse, reason: body);
      }
    });

    test('a failure carries the source it came from', () async {
      final failure = await failureFrom(
        () => _answering('nope', status: 500).fetchByState('RI'),
      );
      expect(failure.sourceId, 'mygmrs');
      expect(failure.displayName, 'myGMRS');
    });
  });
}
