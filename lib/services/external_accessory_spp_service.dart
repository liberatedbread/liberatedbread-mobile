// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../core/log.dart';
import 'classic_spp_service.dart';

/// Brother's external-accessory protocol string, from the Brother Print SDK
/// guide for iOS (recorded in brother-ptouch-cube.yaml's host_compatibility).
/// It has to match an entry under UISupportedExternalAccessoryProtocols in
/// ios/Runner/Info.plist: iOS opens a session for nothing else.
const brotherAccessoryProtocol = 'com.brother.ptcbp';

/// Whether ios/Runner/Info.plist declares [brotherAccessoryProtocol].
///
/// It does not yet. Brother asks an App Store app that declares its
/// protocol to hold a Brother-issued PPID (Product Plan ID) and to give it
/// in the App Review notes, and we have none. Until one arrives the key is
/// out of the plist, iOS would open no session, and an iPhone is told so in
/// words ([brotherClassicNotOnIos]) instead of being shown a sheet that
/// could never find the printer. Set this to true in the commit that puts
/// the key back; test/platform/ios_external_accessory_test.dart holds the
/// two together, and docs/APP_STORE_SUBMISSION.md ("Brother MFi: not
/// declared yet") lists the rest.
const brotherAccessoryDeclared = false;

/// What an iPhone or iPad says of Brother's Bluetooth Classic printers while
/// [brotherAccessoryDeclared] is false. It names no other platform: App
/// Review reads a mention of one as a Guideline 2.3.10 matter.
const brotherClassicNotOnIos =
    'Brother label printers that use Bluetooth Classic are not available on '
    'iPhone or iPad yet.';

/// What an accessory's device id starts with, so it can never be mistaken
/// for a BLE identifier (a MAC, or a CoreBluetooth UUID).
const externalAccessoryIdPrefix = 'ea:';

/// An Apple-certified accessory the phone is connected to and this app is
/// allowed to open.
@immutable
class ExternalAccessory {
  /// iOS's handle for this connection. Changes every time the accessory
  /// reconnects, so it is never stored.
  final int connectionId;
  final String name;
  final String manufacturer;
  final String model;
  final String serial;

  /// The protocol strings it speaks that Info.plist also declares.
  final List<String> protocols;

  const ExternalAccessory({
    required this.connectionId,
    required this.name,
    this.manufacturer = '',
    this.model = '',
    this.serial = '',
    this.protocols = const [],
  });

  /// The id the rest of the app files this accessory under: its serial
  /// number, which survives reconnects, or its name when it reports none.
  String get deviceId =>
      '$externalAccessoryIdPrefix${serial.isNotEmpty ? serial : name}';

  static ExternalAccessory? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'];
    final name = raw['name'];
    if (id is! int || name is! String) return null;
    String text(String key) {
      final value = raw[key];
      return value is String ? value : '';
    }

    final protocols = raw['protocols'];
    return ExternalAccessory(
      connectionId: id,
      name: name,
      manufacturer: text('manufacturer'),
      model: text('model'),
      serial: text('serial'),
      protocols: [
        if (protocols is List)
          for (final p in protocols)
            if (p is String) p,
      ],
    );
  }
}

/// The Dart end of ExternalAccessoryHandler (ios/Runner/AppDelegate.swift):
/// a byte pipe to one accessory at a time, and nothing that knows what the
/// bytes mean.
class ExternalAccessoryLink {
  static const channelName = 'ca.pigscanfly.liberatedbread/external_accessory';

  final MethodChannel _channel;
  final _data = StreamController<Uint8List>.broadcast();
  final _closed = StreamController<void>.broadcast();

  ExternalAccessoryLink({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel(channelName) {
    _channel.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'data':
          final bytes = call.arguments;
          if (bytes is Uint8List) _data.add(bytes);
        case 'closed':
          _closed.add(null);
      }
      return null;
    });
  }

  /// Bytes the open session has read.
  Stream<Uint8List> get data => _data.stream;

  /// Fires when the session ends without [close]: the accessory went away.
  Stream<void> get closed => _closed.stream;

  Future<List<ExternalAccessory>> accessories() async {
    final raw = await _channel.invokeMethod<List<Object?>>('accessories');
    return [
      for (final entry in raw ?? const <Object?>[])
        ?ExternalAccessory.fromMap(entry),
    ];
  }

  /// The system's sheet of nearby certified Bluetooth accessories.
  Future<void> showPicker() => _channel.invokeMethod<void>('showPicker');

  Future<void> open(int connectionId, String protocol) => _channel
      .invokeMethod<void>('open', {'id': connectionId, 'protocol': protocol});

  Future<void> write(List<int> bytes) => _channel.invokeMethod<void>('write', {
    'bytes': bytes is Uint8List ? bytes : Uint8List.fromList(bytes),
  });

  Future<void> close() => _channel.invokeMethod<void>('close');
}

/// [ClassicSppService] on an iPhone or iPad.
///
/// iOS has no RFCOMM socket. Bluetooth Classic reaches an app there only
/// through ExternalAccessory, only for Apple-certified (MFi) accessories,
/// and only for a protocol string the app declares — so this drives the
/// printers that are certified and whose string is public (Brother's), and
/// nothing else can be made to work from an iPhone by any app.
///
/// The framing is the Linux path's, in Dart: a status request is answered
/// by one 32-byte Brother status frame, and a job by a run of them ending
/// with one whose status type says the job is over.
///
/// NOT RUN AGAINST HARDWARE. Whether the iAP2 session carries the same
/// raster stream as the SPP socket is what the Brother SDK's own behaviour
/// implies and what the spec records as unestablished.
class ExternalAccessorySppService implements ClassicSppService {
  final ExternalAccessoryLink _link;
  final String protocol;

  /// One session at a time, in the order asked for.
  Future<void> _queue = Future.value();

  ExternalAccessorySppService({
    ExternalAccessoryLink? link,
    this.protocol = brotherAccessoryProtocol,
  }) : _link = link ?? ExternalAccessoryLink();

  static const frameLength = 32;

  /// Connected accessories this service can drive.
  Future<List<ExternalAccessory>> accessories() async {
    try {
      return [
        for (final accessory in await _link.accessories())
          if (accessory.protocols.contains(protocol)) accessory,
      ];
    } on MissingPluginException {
      return const [];
    } on PlatformException catch (e) {
      Log.ble.warning('listing external accessories failed', error: e);
      return const [];
    }
  }

  /// The accessory [address] names, among those connected.
  ///
  /// An `ea:` id is matched on the serial number or name it was made from.
  /// Any other id (a row that came from a Low Energy scan) names nothing
  /// ExternalAccessory knows, so it resolves only when exactly one usable
  /// accessory is connected: with two, guessing would print on the wrong one.
  Future<ExternalAccessory?> _find(String address) async {
    final usable = await accessories();
    if (address.startsWith(externalAccessoryIdPrefix)) {
      final key = address.substring(externalAccessoryIdPrefix.length);
      for (final accessory in usable) {
        if (accessory.serial == key) return accessory;
      }
      for (final accessory in usable) {
        if (accessory.name == key) return accessory;
      }
      return null;
    }
    if (usable.length > 1) {
      throw const ClassicSppException(
        'More than one certified printer is connected to this iPhone. Open '
        'the one you want from the accessories list on the Nearby tab.',
      );
    }
    return usable.firstOrNull;
  }

  /// Bring up the system accessory sheet, mapping its outcomes to words.
  Future<void> showPicker() async {
    try {
      await _link.showPicker();
    } on MissingPluginException {
      throw const ClassicSppException(
        'This build cannot open Apple-certified Bluetooth accessories.',
      );
    } on PlatformException catch (e) {
      throw ClassicSppException(switch (e.code) {
        'picker_cancelled' => 'No printer was chosen.',
        'picker_not_found' =>
          'No certified Bluetooth printer was found nearby. Turn the '
              'printer on, press its Bluetooth button, and try again.',
        _ =>
          'iOS could not connect to that accessory. Turn the printer off '
              'and on, then try again.',
      });
    }
  }

  @override
  Future<void> pair(String address) async {
    if (await _find(address) != null) return;
    // Not connected: the system sheet is the only way an app can ask iOS
    // to pair and connect a Classic accessory.
    await showPicker();
    if (await _find(address) == null) {
      throw const ClassicSppException(
        'That printer is not connected to this iPhone yet. Choose it in the '
        'accessory list, or connect it under Settings > Bluetooth, then try '
        'again.',
      );
    }
  }

  /// Run [body] with a session open to [address]'s accessory, closing it
  /// afterwards whatever happens. Bytes that arrive are handed to [onData].
  Future<T> _withSession<T>(
    String address,
    void Function(Uint8List bytes) onData,
    Future<T> Function(Future<void> gone) body,
  ) {
    final done = Completer<T>();
    _queue = _queue.then((_) async {
      StreamSubscription<Uint8List>? data;
      StreamSubscription<void>? closed;
      final gone = Completer<void>();
      void Function()? outcome;
      try {
        final accessory = await _find(address);
        if (accessory == null) {
          throw const ClassicSppException(
            'The printer is not connected to this iPhone. Turn it on and '
            'connect it under Settings > Bluetooth, then try again.',
          );
        }
        data = _link.data.listen(onData);
        closed = _link.closed.listen((_) {
          if (!gone.isCompleted) gone.complete();
        });
        try {
          await _link.open(accessory.connectionId, protocol);
        } on PlatformException catch (e) {
          Log.ble.warning('external accessory open failed', error: e);
          throw ClassicSppException(
            e.code == 'not_connected'
                ? 'The printer disconnected. Turn it on and try again.'
                : 'iOS would not open the printer. Close any other app that '
                      'is using it, then try again.',
          );
        }
        final value = await body(gone.future);
        outcome = () => done.complete(value);
      } on Object catch (e, st) {
        outcome = () => done.completeError(e, st);
      } finally {
        unawaited(data?.cancel());
        unawaited(closed?.cancel());
        try {
          await _link.close();
        } on Object catch (e) {
          Log.ble.debug('external accessory close failed: $e');
        }
        // Only once the session is closed: the caller's next step may be
        // another request, and the accessory takes one session at a time.
        outcome?.call();
      }
    });
    return done.future;
  }

  /// 'ok' when [answered] completes, 'gone' when the session ended first,
  /// 'timeout' after [timeout]. A timer this owns and cancels, so a reply
  /// that comes at once leaves nothing ticking behind it.
  static Future<String> _race(
    Future<void> answered,
    Future<void> gone,
    Duration timeout,
  ) {
    final outcome = Completer<String>();
    void settle(String value) {
      if (!outcome.isCompleted) outcome.complete(value);
    }

    final timer = Timer(timeout, () => settle('timeout'));
    unawaited(answered.then((_) => settle('ok')));
    unawaited(gone.then((_) => settle('gone')));
    return outcome.future.whenComplete(timer.cancel);
  }

  static const _disconnected = ClassicSppException(
    'The printer disconnected before it answered. Turn it on and try again.',
  );

  @override
  Future<Uint8List> request(
    String address,
    List<int> payload, {
    Duration timeout = const Duration(seconds: 12),
  }) {
    final reply = BytesBuilder();
    final enough = Completer<void>();
    return _withSession<Uint8List>(
      address,
      (bytes) {
        reply.add(bytes);
        if (reply.length >= frameLength && !enough.isCompleted) {
          enough.complete();
        }
      },
      (gone) async {
        await _link.write(payload);
        final outcome = await _race(enough.future, gone, timeout);
        if (outcome == 'gone') throw _disconnected;
        if (outcome == 'timeout') {
          throw const ClassicSppException(
            'The printer is connected, but did not answer its status '
            'request. Turn Bluetooth off and on at the printer, then try '
            'again.',
          );
        }
        final status = reply.takeBytes().sublist(0, frameLength);
        if (status[0] != 0x80 || status[1] != 0x20 || status[2] != 0x42) {
          throw const ClassicSppException(
            'The printer answered with something that is not a Brother '
            'status. It may not be a printer this app can drive.',
          );
        }
        return Uint8List.fromList(status);
      },
    );
  }

  @override
  Future<List<Uint8List>> sendJob(
    String address,
    List<int> job, {
    required int stopOffset,
    required Set<int> stopValues,
    Duration settle = Duration.zero,
    Duration timeout = const Duration(seconds: 60),
  }) {
    final frames = <Uint8List>[];
    final pending = BytesBuilder();
    final finished = Completer<void>();
    return _withSession<List<Uint8List>>(
      address,
      (bytes) {
        pending.add(bytes);
        while (pending.length >= frameLength) {
          final all = pending.takeBytes();
          final frame = Uint8List.fromList(all.sublist(0, frameLength));
          pending.add(all.sublist(frameLength));
          if (finished.isCompleted) continue;
          frames.add(frame);
          if (stopOffset < frameLength &&
              stopValues.contains(frame[stopOffset])) {
            finished.complete();
          }
        }
      },
      (gone) async {
        if (settle > Duration.zero) await Future<void>.delayed(settle);
        await _link.write(job);
        final outcome = await _race(finished.future, gone, timeout);
        if (outcome == 'gone') {
          throw const ClassicSppException(
            'The printer disconnected during the label. Check the tape and '
            'the printer, then try again.',
          );
        }
        if (outcome == 'timeout') {
          throw const ClassicSppException(
            'The printer took the label but never said it had finished. '
            'Check the tape and the printer, then try again.',
          );
        }
        return frames;
      },
    );
  }
}
