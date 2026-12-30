// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/entity_live_value.dart';
import '../core/error_text.dart';
import '../core/hex.dart';
import '../providers/ble_provider.dart';
import '../providers/entity_poll_provider.dart';
import '../providers/spec_codec_provider.dart';
import '../providers/svc_report_provider.dart' show recordUndecodableBle;
import '../services/ble_service.dart' show BleReadyNotificationStream;
import '../services/reading_recorder.dart';
import '../services/spec_codec.dart';
import 'decoded_value_widget.dart'
    show ServiceWrites, serviceWriteKey, serviceWritesProvider;

// The model half (EntityLiveValue and its status enum) lives in core so
// non-widget consumers share the same value-picking rules; re-exported here
// so this file remains the one import every entity card needs.
export '../core/entity_live_value.dart' show EntityLiveValue, EntityValueStatus;

/// Counts the times the user asked for one characteristic to be read again, by
/// [readingRefreshKey]. Every tile that shows a part of it listens, so one tap
/// never leaves two of them disagreeing. Apart from [serviceWritesProvider],
/// which would set every other card of the service reading as well.
final readingRefreshProvider = NotifierProvider.autoDispose
    .family<ServiceWrites, int, String>(ServiceWrites.new);

String readingRefreshKey(
  String deviceId,
  String serviceUuid,
  String characteristicUuid,
) =>
    '${serviceWriteKey(deviceId, serviceUuid)}|'
    '${normalizeUuid(characteristicUuid)}';

/// Owns the read/notify/decode loop for one entity and hands each snapshot to
/// [builder].
///
/// This is the plumbing every entity-backed card shares — extracted from the
/// sensor card so switch/light/binary-sensor cards reflect device state
/// without re-implementing it. Behaviour it preserves exactly:
/// - one initial read, then a notify subscription when the spec says the
///   characteristic streams;
/// - a dropped notify stream (or an undecodable notification) never
///   overwrites the last good value — the device screen's connection watcher
///   owns surfacing disconnects;
/// - an entity with no decodable state reports [EntityValueStatus.unavailable]
///   immediately and touches no BLE at all;
/// - a reading the device has to be ASKED for ([EntityDto.poll]) is asked for
///   once the subscription its reply arrives on is up — and again after a
///   command lands in the service, never on a clock (see
///   [EntityPollCoordinator]).
class EntityValueBuilder extends ConsumerStatefulWidget {
  final String deviceId;

  /// Discovered service that owns the entity's state characteristic.
  final String serviceUuid;
  final EntityDto entity;
  final String specYaml;
  final Widget Function(BuildContext context, EntityLiveValue value) builder;

  /// What keeps this reading, for one that is kept.
  final ReadingRecorder? recorder;

  const EntityValueBuilder({
    super.key,
    required this.deviceId,
    required this.serviceUuid,
    required this.entity,
    required this.specYaml,
    required this.builder,
    this.recorder,
  });

  @override
  ConsumerState<EntityValueBuilder> createState() => _EntityValueBuilderState();
}

class _EntityValueBuilderState extends ConsumerState<EntityValueBuilder> {
  late EntityLiveValue _value;
  StreamSubscription<List<int>>? _notifySub;

  /// Bumped every time [_start] opens a loop. An in-flight read or a
  /// notification decoded against the PREVIOUS entity resolves after the
  /// switch, and its answer belongs to a characteristic this builder is no
  /// longer watching — applying it would put the old device's reading under
  /// the new entity's name.
  int _generation = 0;

  /// Arrival order of the bytes being decoded, stamped when they ARRIVE (a
  /// read returning, a notification landing) — not when the decode ends.
  /// Each decode is its own FFI call on FRB's worker pool, so the seed
  /// read's decode could finish after a later notification's and put the
  /// older reading back; on a device that notifies only on change (lock,
  /// switch, setpoint) it then stayed on screen. A result whose stamp is
  /// below [_appliedSeq] is dropped.
  int _arrivalSeq = 0;
  int _appliedSeq = 0;

  /// Whether discovery says the state characteristic can be read: null
  /// until [_seed] asks, or when it could not. Gates the after-write
  /// re-read, which a notify-only characteristic would only fail.
  bool? _stateReadable;

  /// Whether a read the user asked for is still out: a second tap then has
  /// nothing to add.
  bool _refreshing = false;

  /// Ends the wait on a poll nothing answered. Without it a request the
  /// device ignored (asleep, wrong generation, out of range mid-write) left
  /// "Reading..." on screen for as long as the screen stayed open.
  Timer? _pollTimeout;

  /// How long a polled reading may stay in `loading` after its request went
  /// out. Blue Connect samples for about eight seconds before it answers.
  static const _pollAnswerWindow = Duration(seconds: 15);

  @override
  void initState() {
    super.initState();
    _start();
  }

  /// Re-run the whole loop when the thing being watched changes.
  ///
  /// This builder is placed by cards that are rebuilt with a NEW entity under
  /// the same element — a spec-match refinement renaming or re-binding the
  /// entity, a variant resolving, a screen swapping which entity a card
  /// surfaces. Without this the state kept reading, subscribing to and
  /// decoding the entity it was first built with: the card's title said one
  /// characteristic and its reading came from another, indefinitely, because
  /// nothing else ever re-seeds [_value].
  ///
  /// Compared on the fields the loop actually uses — the device, the service,
  /// the entity's own binding, and the spec the decode runs against. An
  /// unrelated rebuild changes none of them and costs nothing.
  @override
  void didUpdateWidget(covariant EntityValueBuilder old) {
    super.didUpdateWidget(old);
    if (old.deviceId == widget.deviceId &&
        old.serviceUuid == widget.serviceUuid &&
        old.specYaml == widget.specYaml &&
        old.entity.name == widget.entity.name &&
        old.entity.stateCharacteristic == widget.entity.stateCharacteristic &&
        old.entity.canNotify == widget.entity.canNotify &&
        old.entity.hasFormat == widget.entity.hasFormat &&
        old.entity.poll?.commandName == widget.entity.poll?.commandName &&
        old.entity.poll?.characteristicUuid ==
            widget.entity.poll?.characteristicUuid) {
      return;
    }
    unawaited(_notifySub?.cancel());
    _notifySub = null;
    _pollTimeout?.cancel();
    _pollTimeout = null;
    setState(_start);
  }

  /// Seed [_value] and open the read/notify loop for the current entity.
  /// Assigns rather than setStates — the two callers own that (initState is
  /// before the first build, [didUpdateWidget] wraps it).
  void _start() {
    final generation = ++_generation;
    _arrivalSeq = 0;
    _appliedSeq = 0;
    _stateReadable = null;
    final stateChar = widget.entity.stateCharacteristic;
    if (stateChar == null || !widget.entity.hasFormat) {
      _value = EntityLiveValue(
        entity: widget.entity,
        status: EntityValueStatus.unavailable,
      );
      return;
    }
    _value = EntityLiveValue(
      entity: widget.entity,
      status: EntityValueStatus.loading,
    );
    unawaited(_seed(stateChar, generation));
    final subscribed = widget.entity.canNotify
        ? _subscribe(stateChar, generation)
        : Future<void>.value();
    if (widget.entity.poll != null) {
      // Not before the subscription is up: the reply is a notification, and
      // one sent to a characteristic nobody has enabled yet is simply lost.
      unawaited(subscribed.then((_) => _poll(stateChar, generation)));
    }
  }

  /// Ask the device for this reading. See [EntityDto.poll].
  ///
  /// A failed request is the card's error only while it has nothing to show:
  /// once a reading is on screen, a refresh that did not go out leaves it
  /// there rather than replacing a good value with a complaint.
  Future<void> _poll(String stateChar, int generation) async {
    final poll = widget.entity.poll;
    if (poll == null || !mounted || generation != _generation) return;
    try {
      await ref
          .read(entityPollProvider)
          .request(
            deviceId: widget.deviceId,
            specYaml: widget.specYaml,
            poll: poll,
          );
    } catch (e) {
      if (!mounted || generation != _generation) return;
      // An earlier failure gives way to this one: "enter the PIN" must not
      // outlive a PIN that was entered and turned down.
      if (_value.status == EntityValueStatus.live) return;
      setState(() {
        _value = EntityLiveValue(
          entity: widget.entity,
          status: EntityValueStatus.error,
          error: friendlyErrorText(
            e,
            context: 'send ${poll.commandName}',
            fallback: 'Could not ask the device for this value.',
          ),
        );
      });
      return;
    }
    if (!mounted || generation != _generation) return;
    if (!widget.entity.canNotify) {
      // Nothing streams the answer, so it is collected: the device parks it
      // in the characteristic for the next read.
      if (_stateReadable != false) {
        await _read(stateChar, generation, afterWrite: true);
      }
      return;
    }
    if (_value.status != EntityValueStatus.loading) return;
    _pollTimeout?.cancel();
    _pollTimeout = Timer(_pollAnswerWindow, () {
      if (!mounted || generation != _generation) return;
      if (_value.status != EntityValueStatus.loading) return;
      setState(() {
        _value = EntityLiveValue(
          entity: widget.entity,
          status: EntityValueStatus.error,
          error: 'The device did not answer.',
        );
      });
    });
  }

  /// Read once to seed the card — unless discovery says the characteristic
  /// is notify-only AND this entity actually subscribes. Those used to get
  /// the read anyway and wear its failure as "Could not read this value"
  /// until the first notification arrived; waiting in `loading` is the
  /// honest state — but only while a subscription exists to end the wait.
  /// The spec side must agree ([EntityDto.canNotify] gates [_subscribe], and
  /// covers only `notify` where discovery's flag also covers indicate), or
  /// an indicate-only or spec-drifted entity would have no read, no
  /// subscription, and a spinner forever. The check goes through the
  /// service's per-connection discovery cache (no extra radio work), and any
  /// failure to answer falls back to attempting the read — a wrong error
  /// beats a silently skipped seed.
  Future<void> _seed(String stateChar, int generation) async {
    try {
      final services = await ref
          .read(bleServiceProvider)
          .discoverServices(widget.deviceId);
      final target = normalizeUuid(stateChar);
      final char = services
          .where(
            (s) => normalizeUuid(s.uuid) == normalizeUuid(widget.serviceUuid),
          )
          .expand((s) => s.characteristics)
          .where((c) => normalizeUuid(c.uuid) == target)
          .firstOrNull;
      if (generation == _generation) _stateReadable = char?.canRead;
      if (widget.entity.canNotify &&
          char != null &&
          !char.canRead &&
          char.canNotify) {
        return;
      }
    } catch (_) {
      // Discovery unavailable: proceed with the read as before.
    }
    if (!mounted || generation != _generation) return;
    await _read(stateChar, generation);
  }

  /// Read again because the user asked. It is tried even where discovery calls
  /// the characteristic unreadable, as [_seed] did: nothing else would tell
  /// them.
  Future<void> _refresh(String stateChar) async {
    if (_refreshing) return;
    _refreshing = true;
    try {
      await _read(stateChar, _generation, afterWrite: true);
    } finally {
      _refreshing = false;
    }
  }

  @override
  void dispose() {
    unawaited(_notifySub?.cancel());
    _pollTimeout?.cancel();
    super.dispose();
  }

  /// [afterWrite] marks the re-read a command in this service triggers: its
  /// failure keeps a reading already on screen instead of turning a good
  /// card into an error over one missed read.
  Future<void> _read(
    String stateChar,
    int generation, {
    bool afterWrite = false,
  }) async {
    // What had arrived when the read went out: a failure is not news once
    // something newer than that has been applied.
    final issuedAt = _arrivalSeq;
    try {
      final bytes = await ref
          .read(bleServiceProvider)
          .readCharacteristic(widget.deviceId, widget.serviceUuid, stateChar);
      if (!mounted || generation != _generation) return;
      await _decodeAndSet(
        stateChar,
        bytes,
        generation,
        ++_arrivalSeq,
        pushed: false,
      );
    } catch (e) {
      if (!mounted || generation != _generation) return;
      // A late failure must not mark a newer live reading as an error.
      if (_appliedSeq > issuedAt) return;
      if (afterWrite && _value.decoded.isNotEmpty) return;
      setState(() {
        _value = EntityLiveValue(
          entity: widget.entity,
          status: EntityValueStatus.error,
          error: friendlyErrorText(
            e,
            context: 'read $stateChar',
            fallback: 'Could not read this value.',
          ),
          // Keep any earlier reading so a transient failure doesn't blank
          // the card.
          decoded: _value.decoded,
        );
      });
    }
  }

  /// Open the notify subscription. The future completes when the platform
  /// reports the subscription set up (or failed to: the failure itself goes
  /// to the stream's error handler below), and at once for a stack that
  /// cannot say.
  Future<void> _subscribe(String stateChar, int generation) {
    final stream = ref
        .read(bleServiceProvider)
        .subscribeCharacteristic(
          widget.deviceId,
          widget.serviceUuid,
          stateChar,
        );
    _notifySub = stream.listen(
      (bytes) => unawaited(
        _decodeAndSet(
          stateChar,
          bytes,
          generation,
          ++_arrivalSeq,
          pushed: true,
        ).catchError((Object _) {}),
      ),
      onError: (Object error) {
        // A dropped notify stream leaves the last value on screen; the
        // connection-state watcher on the device screen owns surfacing the
        // disconnect, so this must not overwrite a good reading with an
        // error. But a subscription that fails before ANY value arrived is
        // a different statement — for a notify-only characteristic the seed
        // read was skipped, making this failure the card's only signal
        // ("pair this device" on a refused CCCD write), and swallowing it
        // would leave a spinner forever.
        if (!mounted ||
            generation != _generation ||
            _value.status != EntityValueStatus.loading) {
          return;
        }
        setState(() {
          _value = EntityLiveValue(
            entity: widget.entity,
            status: EntityValueStatus.error,
            error: friendlyErrorText(
              error,
              context: 'subscribe $stateChar',
              fallback: 'Could not read this value.',
            ),
          );
        });
      },
    );
    return stream is BleReadyNotificationStream
        ? stream.ready
        : Future<void>.value();
  }

  Future<void> _decodeAndSet(
    String stateChar,
    List<int> bytes,
    int generation,
    int seq, {
    required bool pushed,
  }) async {
    final List<DecodedValueDto> decoded;
    try {
      decoded = await ref
          .read(bleSpecCodecProvider(widget.deviceId))
          .decodeValue(
            specYaml: widget.specYaml,
            serviceUuid: widget.serviceUuid,
            charUuid: stateChar,
            bytes: bytes,
          );
    } catch (e) {
      // The device answered and the spec's format rejected it: what the
      // "unexpected response" banner reports. The caller still shows its
      // own error.
      if (mounted) {
        recordUndecodableBle(
          ref,
          deviceId: widget.deviceId,
          specYaml: widget.specYaml,
          charUuid: stateChar,
          entity: widget.entity.name,
          bytes: bytes,
          error: e,
        );
      }
      rethrow;
    }
    if (!mounted || generation != _generation) return;
    // A frame of another kind on the same characteristic (a spec's
    // `format_match` said this is not the state): nothing to show, and the
    // card keeps its last state. The Lumalou streams its clock once a second
    // between state reports.
    if (decoded.isEmpty) return;
    // The answer to another tile's question, on a characteristic that
    // carries them all.
    final field = widget.entity.valueField;
    if (widget.entity.poll != null &&
        field != null &&
        !decoded.any((value) => value.name == field)) {
      return;
    }
    // Older bytes than what is on screen; see [_arrivalSeq].
    if (seq < _appliedSeq) return;
    _appliedSeq = seq;
    _pollTimeout?.cancel();
    _pollTimeout = null;
    setState(() {
      _value = EntityLiveValue(
        entity: widget.entity,
        status: EntityValueStatus.live,
        decoded: decoded,
      );
    });
    widget.recorder?.take(_value, pushed: pushed);
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(bleSpecCodecProvider(widget.deviceId));
    // Re-read once a command in this service lands. The cards write through
    // [writeServiceCommand], which bumps this; only the GATT browser's
    // reader listened, so a card's own headline (Gerbing's Heat Level:
    // read+write, no notify) kept its first read after the user set a new
    // value. Skipped for a characteristic discovery says cannot be read —
    // a notify-only one hears about the change from the device itself.
    ref.listen(
      serviceWritesProvider(
        serviceWriteKey(widget.deviceId, widget.serviceUuid),
      ),
      (_, _) {
        final stateChar = widget.entity.stateCharacteristic;
        if (stateChar == null || !widget.entity.hasFormat) return;
        // A polled reading hears about the change by asking again; the
        // request reads it back itself where nothing streams the answer.
        if (widget.entity.poll != null) {
          unawaited(_poll(stateChar, _generation));
          return;
        }
        if (_stateReadable == false) return;
        unawaited(_read(stateChar, _generation, afterWrite: true));
      },
    );
    if (widget.entity.stateCharacteristic case final stateChar?
        when widget.entity.hasFormat) {
      ref.listen(
        readingRefreshProvider(
          readingRefreshKey(widget.deviceId, widget.serviceUuid, stateChar),
        ),
        (_, _) => unawaited(_refresh(stateChar)),
      );
    }
    return widget.builder(context, _value);
  }
}
