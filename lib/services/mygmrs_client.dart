// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// myGMRS: the GMRS repeater directory.

import 'dart:convert';

import 'package:http/http.dart' as http;

import '../core/frequency.dart';
import '../core/geo.dart';
import '../core/log.dart';
import '../models/radio_channel.dart';
import '../models/suggested_channel.dart';
import 'preset_channels.dart';
import 'radio_bundled_data.dart' show canadianProvinceCodes;
import 'repeater_source.dart';

/// GMRS repeaters from myGMRS.com.
///
/// Anonymous: no token, no account. The endpoint is undocumented but public:
/// `{"success": true, "info": {"total": N}, "items": [...]}` with numeric
/// `Latitude`/`Longitude`.
///
/// THE FEED NO LONGER CARRIES A FREQUENCY. Until mid-2026 each item had a
/// `Frequency` string; the live API checked on 2026-12-21 sends none, and the
/// channel survives only in the name its owner typed ("Paris 700",
/// "Taylor725", "HASLET_462.575", "Carlos 725 - Ch 22"). [outputHzFromName]
/// reads it back out, and a listing whose name says nothing usable is
/// counted, not guessed at. `Frequency` is still honoured when present.
///
/// IT PAGES. Anonymous requests get 25 items unless asked for more, at most
/// 50 (`limit`), and `skip` walks the rest; `page` and `offset` are ignored.
/// [fetchStateReporting] walks every page and says when it could not.
///
/// TONES ARE NOT IN THIS FEED. The response carries no CTCSS or DCS at all,
/// which matters more for GMRS than it would for amateur: most GMRS repeaters
/// are tone-protected, so a channel built from this data will hear the
/// repeater and not key it. Every listing therefore says so in its details
/// rather than looking complete.
class MyGmrsClient implements RepeaterSource, ReportsShortfall {
  static const String sourceId = 'mygmrs';
  static const String host = 'api.mygmrs.com';

  /// GMRS repeater inputs sit exactly 5 MHz above their outputs. This is
  /// fixed by the channel plan in 47 CFR 95.1763, not a per-repeater choice,
  /// which is why the feed does not carry an input frequency.
  static const int repeaterOffsetHz = 5000000;

  /// The most items an anonymous request may ask for. Above this the API
  /// answers `success: false`, "limit cannot exceed 50 for anonymous
  /// requests".
  static const int pageSize = 50;

  /// A ceiling on pages per state, so an API that stopped honouring `skip`
  /// in some way the duplicate check misses cannot loop forever. 40 pages is
  /// 2,000 repeaters, several times the busiest state.
  static const int maxPages = 40;

  final http.Client _client;
  final Duration timeout;
  final String userAgent;

  MyGmrsClient({
    required this._client,
    required this.userAgent,
    this.timeout = const Duration(seconds: 20),
  });

  @override
  String get id => sourceId;

  @override
  String get displayName => 'myGMRS';

  @override
  String? get attribution => 'GMRS repeater data from myGMRS.com';

  /// Nothing to configure — it answers anonymously.
  @override
  Future<bool> isConfigured() async => true;

  @override
  Future<List<RepeaterListing>> fetchByState(String stateCode) async =>
      (await fetchStateReporting(stateCode)).listings;

  @override
  Future<StateFetch> fetchStateReporting(String stateCode) async {
    // GMRS repeaters are a US service and the directory lists none in Canada,
    // so there is no reason to tell it which province someone is near.
    if (canadianProvinceCodes.contains(stateCode)) return const StateFetch([]);
    final items = <Map<String, dynamic>>[];
    final seen = <Object>{};
    int? total;
    var skip = 0;
    // Why paging ended before the directory did, or null when it ran to the
    // end. Reported as a shortfall on its own, whatever `info.total` said or
    // failed to say: with no total there is nothing to count the missing
    // listings against, and an ID-less repeat inflates the count past any
    // total there is. Either way the list is short and must say so.
    String? stoppedEarly;

    for (var page = 0; ; page++) {
      if (page >= maxPages) {
        stoppedEarly = 'stopped after $maxPages pages';
        break;
      }
      final (items: pageItems, total: reported) = await _page(stateCode, skip);
      total ??= reported;

      var fresh = 0;
      for (final entry in pageItems) {
        if (entry is! Map<String, dynamic>) continue;
        // An entry with no ID is known by its whole content. Skipping only
        // repeated IDs let an ID-less page served twice through as new
        // listings, so a skip-ignoring API doubled the state instead of
        // stopping.
        if (!seen.add(entry['ID'] ?? 'content:${jsonEncode(entry)}')) continue;
        items.add(entry);
        fresh++;
      }
      skip += pageItems.length;

      if (pageItems.isEmpty) break;
      if (fresh == 0) {
        // A page of nothing new: the API is repeating itself (ignoring
        // `skip`, say), and asking again would get the same answer.
        stoppedEarly = 'the directory repeated a page, so paging stopped';
        break;
      }
      if (total != null) {
        if (skip >= total) break;
      } else if (pageItems.length < pageSize) {
        // No total to go by: a short page is the last one.
        break;
      }
    }

    final listings = <RepeaterListing>[];
    var noChannel = 0;
    var noPosition = 0;
    for (final item in items) {
      switch (_listingFrom(item)) {
        case final RepeaterListing listing:
          listings.add(listing);
        case _Unusable.noChannel:
          noChannel++;
        case _Unusable.noPosition:
          noPosition++;
      }
    }
    final listed = total != null && total > items.length ? total : items.length;
    final unsent = listed - items.length;
    // With a total above what arrived, [listed] is the directory's own count.
    // Without one, a list cut short is only a lower bound.
    final atLeast = stoppedEarly != null && unsent == 0 ? 'at least ' : '';
    Log.radio.debug(
      'myGMRS $stateCode: ${listings.length} usable of $atLeast$listed listed '
      '(${items.length} sent, $noChannel no channel, $noPosition no position'
      '${stoppedEarly != null ? ', $stoppedEarly' : ''})',
    );

    if (listings.isEmpty && listed > 0) {
      // A state that has repeaters and yields none is not "no repeaters
      // here", and must not look like it: thrown, so the screen says so and
      // the engine falls back to a cached copy rather than caching nothing.
      throw failure(
        SourceFailureKind.parse,
        'myGMRS listed $atLeast$listed repeater${listed == 1 ? '' : 's'} in '
        '$stateCode but none could be used '
        '(${_reasons(noChannel, noPosition, unsent, stoppedEarly)}). '
        'Anything cached is still shown.',
      );
    }
    final dropped = noChannel + noPosition + unsent;
    return StateFetch(
      listings,
      shortfall: dropped == 0 && stoppedEarly == null
          ? null
          : SourceFailure(
              sourceId: id,
              displayName: displayName,
              kind: SourceFailureKind.incomplete,
              message:
                  'Using ${listings.length} of $atLeast$listed repeaters '
                  'listed in $stateCode: '
                  '${_reasons(noChannel, noPosition, unsent, stoppedEarly)}.',
            ),
    );
  }

  static String _reasons(
    int noChannel,
    int noPosition,
    int unsent,
    String? stoppedEarly,
  ) => [
    if (noChannel > 0) '$noChannel name${noChannel == 1 ? 's' : ''} no channel',
    if (noPosition > 0)
      '$noPosition ha${noPosition == 1 ? 's' : 've'} no '
          'map position',
    if (unsent > 0) '$unsent were not sent',
    ?stoppedEarly,
  ].join(', ');

  /// One page: its items, and the `info.total` it reported, if any.
  Future<({List<Object?> items, int? total})> _page(
    String stateCode,
    int skip,
  ) async {
    final decoded = await getJson(
      _client,
      Uri.https(host, '/repeaters', {
        'state': stateCode,
        'limit': '$pageSize',
        if (skip > 0) 'skip': '$skip',
      }),
      headers: {'User-Agent': userAgent, 'Accept': 'application/json'},
      timeout: timeout,
    );
    if (decoded is! Map<String, dynamic>) {
      throw failure(
        SourceFailureKind.parse,
        'myGMRS sent an unexpected response.',
      );
    }
    if (decoded['success'] == false) {
      final message = _text(decoded['message']);
      throw failure(
        SourceFailureKind.parse,
        message == null
            ? 'myGMRS refused the request.'
            : 'myGMRS refused the request: $message',
      );
    }
    final items = decoded['items'];
    if (items is! List) {
      throw failure(SourceFailureKind.parse, 'myGMRS sent no repeater list.');
    }
    final info = decoded['info'];
    final total = info is Map<String, dynamic> ? info['total'] : null;
    return (items: items, total: total is num ? total.toInt() : null);
  }

  /// The GMRS repeater output a listing name points at, or null when it
  /// points at none or at more than one.
  ///
  /// Owners name repeaters by their output, three ways, and all three were
  /// seen in the live feed:
  ///
  /// - the last three digits of the output, alone or glued to a word:
  ///   "Paris 700", "Taylor725", "Flintrock Hill-625" mean 462.700 etc.
  ///   Only the eight real outputs (550-725 in 25s) count, so "DTO 770" and
  ///   "X370 Energy Corridor" do not;
  /// - the whole frequency: "HASLET_462.575", or the 467 MHz input, which is
  ///   the same pair;
  /// - the channel number: "Carlos 725 - Ch 22", "GMRS19R", "Lubbock 575
  ///   GMRS 16". Only 15-22 have repeater pairs, so "REACT Ch 1" does not.
  ///
  /// GMRS callsigns are four letters and three digits, so "WRPG595 POC"
  /// must not read as a channel; a callsign-shaped word is skipped. A name
  /// whose readings disagree is ambiguous and answers null: programming the
  /// wrong one of two repeaters is worse than offering neither.
  static int? outputHzFromName(String? name) {
    if (name == null) return null;
    final found = <int>{};

    for (final match in _fullMhz.allMatches(name)) {
      final hz = parseMegahertzToHz(match.group(1));
      if (hz == null) continue;
      if (isGmrsRepeaterOutputHz(hz)) {
        found.add(hz);
      } else if (isGmrsRepeaterOutputHz(hz - repeaterOffsetHz)) {
        found.add(hz - repeaterOffsetHz);
      }
    }

    for (final match in _shortDigits.allMatches(name)) {
      if (_inCallsign(name, match.start, match.end)) continue;
      final hz = 462000000 + int.parse(match.group(1)!) * 1000;
      if (isGmrsRepeaterOutputHz(hz)) found.add(hz);
    }

    for (final match in _channelNumber.allMatches(name)) {
      final hz = gmrsRepeaterOutputHz(int.parse(match.group(1)!));
      if (hz != null) found.add(hz);
    }

    return found.length == 1 ? found.single : null;
  }

  static final _fullMhz = RegExp(r'(?<![\d.])(46[27]\.\d{1,4})(?![\d.])');
  static final _shortDigits = RegExp(r'(?<![\d.])(\d{3})(?![\d.])');
  static final _channelNumber = RegExp(
    r'\b(?:ch(?:an(?:nel)?)?|gmrs|rpt|repeater)[\s#._-]*(\d{1,2})r?(?![\d])',
    caseSensitive: false,
  );
  static final _callsign = RegExp(r'^W[A-Z]{3}\d{3}$', caseSensitive: false);
  static final _letters = RegExp(r'[A-Za-z]');

  /// Whether the digits at [start]..[end] end a callsign-shaped word.
  static bool _inCallsign(String name, int start, int end) {
    var wordStart = start;
    while (wordStart > 0 && _letters.hasMatch(name[wordStart - 1])) {
      wordStart--;
    }
    return _callsign.hasMatch(name.substring(wordStart, end));
  }

  /// A listing, or the reason [item] cannot be one.
  Object _listingFrom(Map<String, dynamic> item) {
    // The old explicit field first, should it come back; then the name.
    final fromField = parseMegahertzToHz(item['Frequency']?.toString());
    final rxHz = fromField ?? outputHzFromName(_text(item['Name']));
    if (rxHz == null) return _Unusable.noChannel;

    final lat = item['Latitude'];
    final lon = item['Longitude'];
    final location = lat is num && lon is num
        ? GeoPoint(lat.toDouble(), lon.toDouble())
        : null;
    // A listing with no usable position cannot be distance-filtered, and
    // offering it unranked among ones that can would put a repeater 400 km
    // away at the top of the list.
    if (location == null || !location.isValid) return _Unusable.noPosition;

    final name = _text(item['Name']) ?? _text(item['Location']) ?? 'GMRS';
    final town = _text(item['Location']);
    final type = _text(item['Type']);
    final status = _text(item['Status']);

    final notes = <String>[
      ?town,
      ?type,
      if (status != null && status.toLowerCase() != 'online') 'Status: $status',
      // The feed has no frequency field any more; say where this one came
      // from, so a wrong guess is traceable to the listing that caused it.
      if (fromField == null) 'Channel read from the listing name',
      // Said every time, because a tone-protected repeater that the app
      // silently programmed without a tone would hear fine and never key.
      'Tone not published — confirm with the repeater owner',
    ];

    return RepeaterListing(
      channel: RadioChannel(
        name: name,
        rxFreqHz: rxHz,
        txFreqHz: rxHz + repeaterOffsetHz,
        // Wide, and it reaches the radio as the codeplug's bandwidth bit, so
        // it is worth being right about. The feed carries no bandwidth
        // field, so this is a default, and the rules settle which: both
        // halves of every GMRS repeater pair -- the 462 MHz output and the
        // 467 MHz input 5 MHz above it -- are main channels, and 47 CFR
        // 95.1773(a) authorises 20 kHz on every main channel. Only the 467
        // MHz interstitials (FRS 8-14) are narrow-only, and no repeater sits
        // on those. Repeaters run wide in practice, so a radio programmed
        // narrow from this feed put quiet audio into them and heard them
        // loud and clipped.
        mode: ChannelMode.fm,
        comment: town ?? '',
      ),
      category: SuggestionCategory.gmrs,
      location: location,
      callsign: _text(item['Owner']),
      details: notes.join(' · '),
    );
  }

  static String? _text(Object? value) {
    if (value is! String) return null;
    final trimmed = value.trim();
    return trimmed.isEmpty ? null : trimmed;
  }
}

/// Why an item from the feed did not become a listing.
enum _Unusable {
  /// Neither a `Frequency` field nor a name that points at one channel.
  noChannel,

  /// No coordinates, so no distance to rank it by.
  noPosition,
}
