// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';
import 'dart:typed_data';

import 'package:liberated_bread_mobile/services/byte_link.dart';
import 'package:liberated_bread_mobile/services/classic_link_service.dart';
import 'package:liberated_bread_mobile/services/serial_port_service.dart';

/// Links to a device that answers with what [reply] says to each write.
class FakeClassicLinks implements ClassicLinkService {
  final List<ClassicDevice> paired;
  List<List<int>> Function(List<int> written)? reply;
  Object? connectError;

  /// Whether the device has stopped taking what is written.
  bool stalled = false;

  /// How long each write was given.
  final List<Duration> writeTimeouts = [];
  bool allowed = true;

  final List<List<int>> written = [];
  final List<List<ClassicEndpoint>> connects = [];
  FakeByteLink? link;

  FakeClassicLinks({this.paired = const [], this.reply});

  @override
  SerialAvailability get availability => const SerialAvailability.supported();

  @override
  Future<List<ClassicDevice>> pairedDevices({bool ask = false}) async {
    if (ask) allowed = true;
    if (!allowed) throw const ClassicPermissionException();
    return paired;
  }

  @override
  Future<ByteLink> connect(
    String address,
    List<ClassicEndpoint> endpoints, {
    required Duration timeout,
  }) async {
    connects.add(endpoints);
    if (connectError case final error?) throw error;
    return link = FakeByteLink._(this);
  }
}

class FakeByteLink implements ByteLink {
  final FakeClassicLinks _links;
  final StreamController<Uint8List> _input = StreamController();
  bool closed = false;

  FakeByteLink._(this._links);

  void push(List<int> bytes) => _input.add(Uint8List.fromList(bytes));

  void hangUp() => unawaited(_input.close());

  @override
  Stream<Uint8List> get input => _input.stream;

  @override
  Future<void> write(
    List<int> bytes, {
    Duration timeout = ByteLink.writeTimeout,
  }) async {
    _links.written.add(bytes);
    _links.writeTimeouts.add(timeout);
    if (_links.stalled) {
      await Future<void>.delayed(timeout);
      throw const ClassicLinkException('The device stopped taking data.');
    }
    for (final piece in _links.reply?.call(bytes) ?? const <List<int>>[]) {
      push(piece);
    }
  }

  @override
  Future<void> close() async {
    closed = true;
    if (!_input.isClosed) unawaited(_input.close());
  }
}

/// An A170 pill box, answering as its spec says one does.
class FakePillBox {
  int battery = 90;
  int ring = 1;
  int volume = 1;
  bool silent = false;

  /// What each alarm slot was last written with, after its number.
  final Map<int, List<int>> slots = {};

  List<List<int>> answer(List<int> frame) {
    if (silent || frame.length < 3 || frame[0] != 0x23) return const [];
    switch ((frame[1], frame[2])) {
      case (0x47, 0x04):
        return [
          [0x26, 0x47, 0x04, ...'BOX000000000001'.codeUnits],
        ];
      case (0x47, 0x05):
        return [
          [0x26, 0x47, 0x05, ring, volume],
        ];
      case (0x47, 0x06):
        return [
          [0x26, 0x47, 0x06, 1, 2, 3],
        ];
      case (0x47, 0x08):
        // In two reads, as a stream may.
        return [
          [0x26, 0x47],
          [0x08, 0, 0, battery],
        ];
      case (0x53, 0x03):
        slots[frame[3]] = frame.sublist(4);
      case (0x53, 0x05):
        ring = frame[3];
        volume = frame[4];
    }
    return const [];
  }
}
