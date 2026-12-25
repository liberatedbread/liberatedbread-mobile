// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// What went over a byte stream, kept short enough to show.

import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';

import '../core/hex.dart';

enum TrafficDirection { sent, received }

class TrafficEntry {
  final TrafficDirection direction;
  final BytesBuilder _bytes = BytesBuilder();

  TrafficEntry(this.direction, List<int> bytes) {
    _bytes.add(bytes);
  }

  int get length => _bytes.length;

  String get hex => bytesToHex(_bytes.toBytes());

  /// As text, with what would not show made to.
  String get text => utf8
      .decode(_bytes.toBytes(), allowMalformed: true)
      .replaceAll('\r\n', '\n')
      .replaceAll('\r', '\n')
      .replaceAllMapped(RegExp(r'[\x00-\x08\x0b-\x1f\x7f]'), (m) => '·');
}

/// The latest of what was sent and received, oldest first. Bytes that arrive
/// one after another read as one entry: how a stream was cut up on its way
/// says nothing.
class TrafficLog extends ChangeNotifier {
  static const _maxEntries = 500;
  static const _maxEntryBytes = 2048;

  final List<TrafficEntry> _entries = [];

  List<TrafficEntry> get entries => _entries;

  void add(TrafficDirection direction, List<int> bytes) {
    if (bytes.isEmpty) return;
    final last = _entries.lastOrNull;
    if (last != null &&
        direction == TrafficDirection.received &&
        last.direction == direction &&
        last.length < _maxEntryBytes) {
      last._bytes.add(bytes);
    } else {
      _entries.add(TrafficEntry(direction, bytes));
      if (_entries.length > _maxEntries) _entries.removeAt(0);
    }
    notifyListeners();
  }

  void clear() {
    _entries.clear();
    notifyListeners();
  }
}
