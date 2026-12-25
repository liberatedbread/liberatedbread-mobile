// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// Reading the data that ships inside the app.

import 'dart:convert';

import 'package:flutter/services.dart';

import '../core/geo.dart';
import '../core/log.dart';

/// The provinces and territories among the bundled "states".
const canadianProvinceCodes = {
  'AB', 'BC', 'MB', 'NB', 'NL', 'NS', 'NT', 'NU', 'ON', 'PE', 'QC', 'SK', //
  'YT',
};

/// One US state's or Canadian province's coarse extent, as one or more boxes.
///
/// More than one box only for states that cross the antimeridian — Alaska. A
/// single box for Alaska spans nearly every longitude, which would make it a
/// candidate from anywhere on earth.
class StateBounds {
  /// Postal abbreviation — what myGMRS's `state` parameter takes.
  final String code;

  /// What RepeaterBook's `state_id` parameter takes: the FIPS numeric code of
  /// a US state, or RepeaterBook's own code (`CA08`) for a province.
  ///
  /// Both are carried so neither client needs a lookup table of its own that
  /// could drift from the other's.
  final String fips;

  final String name;
  final List<({double minLat, double minLon, double maxLat, double maxLon})>
  boxes;

  const StateBounds({
    required this.code,
    required this.name,
    required this.boxes,
    this.fips = '',
  });

  /// Whether any part of this state falls inside the given latitude/longitude
  /// window. The window is the caller's search box, already padded for the
  /// radius, so this is a cheap rectangle overlap and not a distance test.
  bool overlaps({
    required double minLat,
    required double maxLat,
    required double minLon,
    required double maxLon,
  }) {
    for (final box in boxes) {
      final latOverlap = box.minLat <= maxLat && box.maxLat >= minLat;
      final lonOverlap = box.minLon <= maxLon && box.maxLon >= minLon;
      if (latOverlap && lonOverlap) return true;
    }
    return false;
  }

  /// Whether [point] is inside this state's box. Coarse by construction — a
  /// box is not a border — and used only to name the state a user is probably
  /// standing in.
  bool contains(GeoPoint point) => overlaps(
    minLat: point.lat,
    maxLat: point.lat,
    minLon: point.lon,
    maxLon: point.lon,
  );

  static StateBounds? fromJson(Map<String, dynamic> json) {
    final code = json['code'];
    final name = json['name'];
    final raw = json['boxes'];
    if (code is! String || code.isEmpty || raw is! List) return null;

    final boxes =
        <({double minLat, double minLon, double maxLat, double maxLon})>[];
    for (final entry in raw) {
      if (entry is! Map<String, dynamic>) continue;
      final minLat = entry['minLat'];
      final maxLat = entry['maxLat'];
      final minLon = entry['minLon'];
      final maxLon = entry['maxLon'];
      if (minLat is! num || maxLat is! num) continue;
      if (minLon is! num || maxLon is! num) continue;
      boxes.add((
        minLat: minLat.toDouble(),
        minLon: minLon.toDouble(),
        maxLat: maxLat.toDouble(),
        maxLon: maxLon.toDouble(),
      ));
    }
    if (boxes.isEmpty) return null;
    final fips = json['fips'];
    return StateBounds(
      code: code,
      fips: fips is String ? fips : '',
      name: name is String && name.isNotEmpty ? name : code,
      boxes: boxes,
    );
  }
}

/// Where a postal code is, and the state or province it belongs to.
typedef PostalPlace = ({GeoPoint point, String regionCode});

/// What looking a postal code up came to.
sealed class PostalLookup {
  const PostalLookup();
}

class PostalFound extends PostalLookup {
  final PostalPlace place;
  const PostalFound(this.place);
}

/// The first half of a Canadian code whose area is too spread out for one
/// point to stand for it. The whole code names a village in it.
class PostalAreaTooWide extends PostalLookup {
  const PostalAreaTooWide();
}

class PostalUnknown extends PostalLookup {
  const PostalUnknown();
}

/// Loads the app's bundled radio data.
///
/// Every load is defensive and every failure is empty-plus-a-log rather than
/// a throw: a corrupt or missing asset must cost the state-scoped online
/// sources, not the whole Radio tab. The presets and the plan editor do not
/// depend on any of this.
class RadioBundledData {
  static const stateBoundsAsset = 'assets/radio/state_bounds.json';

  static const postalCodesAsset = 'assets/radio/postal_codes.txt';

  final AssetBundle _bundle;

  RadioBundledData({AssetBundle? bundle}) : _bundle = bundle ?? rootBundle;

  List<StateBounds>? _cachedStates;

  /// The state extents, parsed once per app run.
  Future<List<StateBounds>> stateBounds() async {
    final cached = _cachedStates;
    if (cached != null) return cached;

    List<StateBounds> parsed;
    try {
      final raw = await _bundle.loadString(stateBoundsAsset);
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('state bounds is not a JSON object');
      }
      final states = decoded['states'];
      if (states is! List) {
        throw const FormatException('state bounds has no states list');
      }
      parsed = [
        for (final entry in states)
          if (entry is Map<String, dynamic>)
            if (StateBounds.fromJson(entry) case final StateBounds bounds)
              bounds,
      ];
    } catch (error) {
      Log.radio.warning('bundled state bounds unreadable', error: error);
      parsed = const [];
    }
    _cachedStates = parsed;
    return parsed;
  }

  /// Look up [code], in the form `normalizePostalCode` gives.
  ///
  /// Most Canadian codes are answered with the point of their first half,
  /// the area. A spread-out area has every full code listed instead, right
  /// after its own line, and nothing less than one of those will do.
  Future<PostalLookup> lookUpPostalCode(String code) async {
    final table = await _postalTable();
    final area = code.length == 6 ? code.substring(0, 3) : code;
    final isWide = area.length == 3 && table.contains(RegExp('\n$area\\d'));
    if (isWide && code == area) return const PostalAreaTooWide();
    final place = _postalLine(table, isWide ? code : area);
    return place == null ? const PostalUnknown() : PostalFound(place);
  }

  /// Which of [regionCodes] the postal code nearest to [point] is in, or null
  /// if none of them has any.
  Future<String?> regionOfNearestPostalCode(
    GeoPoint point,
    Set<String> regionCodes,
  ) async {
    final table = await _postalTable();
    String? best;
    var bestKm = double.infinity;
    String? region;
    for (final line in const LineSplitter().convert(table)) {
      if (line.startsWith('@')) {
        region = line.substring(1);
        continue;
      }
      if (!regionCodes.contains(region)) continue;
      final at = _pointFrom(line);
      if (at == null) continue;
      final km = haversineKm(point, at);
      if (km < bestKm) {
        bestKm = km;
        best = region;
      }
    }
    return best;
  }

  /// The table as text, not kept: a megabyte for the odd lookup, and finding
  /// a line in it takes less time than parsing it into a map would.
  Future<String> _postalTable() async {
    try {
      return await _bundle.loadString(postalCodesAsset, cache: false);
    } catch (error) {
      Log.radio.warning('bundled postal codes unreadable', error: error);
      return '';
    }
  }

  static PostalPlace? _postalLine(String table, String code) {
    final start = table.indexOf('\n$code ');
    if (start < 0) return null;
    final header = table.lastIndexOf('\n@', start);
    if (header < 0) return null;
    final end = table.indexOf('\n', start + 1);
    final point = _pointFrom(
      table.substring(start + 1, end < 0 ? table.length : end),
    );
    if (point == null) return null;
    return (
      point: point,
      regionCode: table.substring(header + 2, table.indexOf('\n', header + 1)),
    );
  }

  /// The point of a `code lat lon` line.
  static GeoPoint? _pointFrom(String line) {
    final cells = line.split(' ');
    if (cells.length != 3) return null;
    final lat = double.tryParse(cells[1]);
    final lon = double.tryParse(cells[2]);
    if (lat == null || lon == null) return null;
    final point = GeoPoint(lat, lon);
    return point.isValid ? point : null;
  }
}
