// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/decoded_number.dart';
import '../core/gatt_read_policy.dart';
import '../core/hex.dart';
import '../core/log.dart';
import '../core/temperature_display.dart';
import '../core/value_format.dart';
import '../providers/ble_provider.dart';
import '../providers/ha_provider.dart';
import '../providers/network_control_provider.dart'
    show deviceCredentialStoreProvider;
import '../providers/spec_codec_provider.dart';
import '../providers/svc_report_provider.dart' show recordUndecodableBle;
import '../providers/temperature_unit_provider.dart';
import '../services/ble_credentials.dart';
import '../services/ble_service.dart';
import '../services/ble_write_plan_runner.dart';
import '../services/spec_codec.dart';
import '../core/error_text.dart';

/// Counts successful command writes per `deviceId|serviceUuid` (see
/// [serviceWriteKey]), so a decoded reading in the same service can read
/// again after one.
///
/// A light's Status sat on its first read under the command cards that had
/// just changed it — "Brightness: 80" after a send of 40 — unless the device
/// happened to notify. The writer bumps this; [DecodedValueWidget] and
/// `EntityValueBuilder` listen.
class ServiceWrites extends AutoDisposeFamilyNotifier<int, String> {
  @override
  int build(String key) => 0;

  void wrote() => state++;
}

final serviceWritesProvider = NotifierProvider.autoDispose
    .family<ServiceWrites, int, String>(ServiceWrites.new);

/// The [serviceWritesProvider] key for one device's service. Folded, so the
/// writer's and the reader's spellings of one UUID agree.
String serviceWriteKey(String deviceId, String serviceUuid) =>
    '$deviceId|${normalizeUuid(serviceUuid)}';

/// Writes one command and, once it lands, bumps [serviceWritesProvider] for
/// its service. Every spec-driven card that writes goes through here: only
/// the typed command card used to bump, so a brightness sent from the light
/// card — the main control once the light's own service folds away — left
/// the Status under that fold on its first read, "Brightness: 80" after 40.
///
/// Takes the [container] (`ProviderScope.containerOf`, taken before the
/// caller's first await) rather than a `WidgetRef`: the bump belongs to the
/// readings, not the writer, so it must land even when the writer unmounted
/// mid-write, and a ref throws once its widget is gone.
///
/// [stateServiceUuid] is the writing card's own state service, bumped too
/// when it differs: the card's reading (`EntityValueBuilder`) listens under
/// the service it READS, and an entity whose command and state sit in two
/// services would otherwise never hear about its own write.
Future<void> writeServiceCommand(
  ProviderContainer container, {
  required String deviceId,
  required String serviceUuid,
  required String charUuid,
  required List<int> bytes,
  String? stateServiceUuid,
}) async {
  await container
      .read(bleServiceProvider)
      .writeCharacteristic(deviceId, serviceUuid, charUuid, bytes);
  _bumpWrites(container, deviceId, serviceUuid, stateServiceUuid);
}

void _bumpWrites(
  ProviderContainer container,
  String deviceId,
  String serviceUuid,
  String? stateServiceUuid,
) {
  final keys = {
    serviceWriteKey(deviceId, serviceUuid),
    if (stateServiceUuid != null) serviceWriteKey(deviceId, stateServiceUuid),
  };
  for (final key in keys) {
    container.read(serviceWritesProvider(key).notifier).wrote();
  }
}

/// [writeServiceCommand] for a command the codec split across several
/// writes: every packet, in order, as one unit.
///
/// Handed to the stack whole when it is a [BlePacketWriter], which keeps
/// every other write to the device out of the middle — an Orba's SysEx
/// with another command's packet inside it is corrupt, though each write
/// succeeded. A stack without that capability gets the packets one by one,
/// which is all it can do anyway.
///
/// [onPacketWritten] is called once per packet that landed, so the caller
/// can report a run cut off partway. The readings are bumped once, after the
/// last packet, rather than once per packet as a loop over
/// [writeServiceCommand] did — and also when a run fails after some packets
/// landed, since those may have changed what the device reports.
Future<void> writeServiceCommandPackets(
  ProviderContainer container, {
  required String deviceId,
  required String serviceUuid,
  required String charUuid,
  required List<List<int>> packets,
  void Function()? onPacketWritten,
  String? stateServiceUuid,
}) async {
  final ble = container.read(bleServiceProvider);
  var landed = 0;
  void wrote() {
    landed++;
    onPacketWritten?.call();
  }

  try {
    if (ble is BlePacketWriter) {
      await ble.writeCharacteristicPackets(
        deviceId,
        serviceUuid,
        charUuid,
        packets,
        onPacketWritten: wrote,
      );
    } else {
      for (final packet in packets) {
        await ble.writeCharacteristic(deviceId, serviceUuid, charUuid, packet);
        wrote();
      }
    }
  } finally {
    if (landed > 0) {
      _bumpWrites(container, deviceId, serviceUuid, stateServiceUuid);
    }
  }
}

/// A command of several writes that stopped after some of them.
class _PartialWriteException implements UserFacingException {
  final int completed;
  final int total;
  final Object cause;

  /// [cause] in words fit for the screen, or empty. Through
  /// [friendlyErrorText] like any other error: this class is user-facing, so
  /// its message passes straight to the snackbar, and interpolating the raw
  /// cause put "Bad state: ..." or "PlatformException(...)" there. A BLE
  /// exception written for the user still says why the rest did not go;
  /// anything else is logged instead.
  final String _why;

  _PartialWriteException(this.completed, this.total, this.cause)
    : _why = friendlyErrorText(
        cause,
        context: 'packet $completed of $total',
        fallback: '',
      );

  @override
  String get message =>
      'Only $completed of $total packets were sent. '
      'Check the device before retrying.${_why.isEmpty ? '' : ' $_why'}';

  /// The raw cause, for the log line [friendlyErrorText] writes about this.
  @override
  String toString() =>
      'Only $completed of $total packets were sent; cause: $cause';
}

/// Whether [error] leaves it open that the device took the write: it never
/// answered, rather than answering no.
bool writeOutcomeUnknown(Object error) =>
    error is BleCharacteristicSilentException ||
    error is BleLinkDroppedException;

/// Encode a command and send it: what every card does with a press. With no
/// spec, [serviceUuid] is one of the Bluetooth standard's own services.
///
/// Through [SpecCodec.encodeCommandWrites], because a command may take more
/// than one write: a SugarFur coat's 21-byte power frame has to be cut to its
/// 20-byte chunks, and an Orba's SysEx always is. The codec is asked scoped to
/// [serviceUuid]: a characteristic UUID can repeat under another service with
/// its own command table, and an unscoped encode answers from whichever twin
/// comes first.
///
/// [onEncoded] runs once the bytes are ready and before any reach the radio,
/// for a caller that must tell a refused command from a failed write.
Future<void> sendServiceCommand(
  ProviderContainer container, {
  required String deviceId,
  required String? specYaml,
  required String serviceUuid,
  required String charUuid,
  required String commandName,
  required Map<String, double> params,
  String? stateServiceUuid,
  void Function()? onEncoded,
}) async {
  final codec = container.read(specCodecProvider);
  final exchanged = await runCommandExchange(
    container.read(bleServiceProvider),
    codec,
    deviceId: deviceId,
    specYaml: specYaml,
    serviceUuid: serviceUuid,
    charUuid: charUuid,
    commandName: commandName,
    params: params,
    onEncoded: onEncoded,
  );
  if (exchanged) {
    _bumpWrites(container, deviceId, serviceUuid, stateServiceUuid);
    return;
  }
  final credentials = await bleCredentialsFor(
    codec: codec,
    store: () => container.read(deviceCredentialStoreProvider),
    deviceId: deviceId,
    specYaml: specYaml,
    commandName: commandName,
  );
  final packets = credentials == null
      ? await codec.encodeCommandWrites(
          specYaml: specYaml,
          serviceUuid: serviceUuid,
          charUuid: charUuid,
          commandName: commandName,
          params: params,
        )
      : await codec.encodeCommandWritesWithCredentials(
          specYaml: specYaml!,
          serviceUuid: serviceUuid,
          charUuid: charUuid,
          commandName: commandName,
          params: params,
          credentials: credentials,
        );
  if (packets.isEmpty) {
    throw StateError('The command produced no BLE writes.');
  }
  onEncoded?.call();
  Log.ble.debug('sending $commandName to $deviceId');
  if (packets.length == 1) {
    return writeServiceCommand(
      container,
      deviceId: deviceId,
      serviceUuid: serviceUuid,
      charUuid: charUuid,
      bytes: packets.single.toList(),
      stateServiceUuid: stateServiceUuid,
    );
  }
  // As one run, not a loop of single writes: a fragmented command (an Orba's
  // BLE-MIDI SysEx) only means something if no other write to the device lands
  // between its packets.
  var completed = 0;
  try {
    await writeServiceCommandPackets(
      container,
      deviceId: deviceId,
      serviceUuid: serviceUuid,
      charUuid: charUuid,
      packets: packets,
      onPacketWritten: () => completed++,
      stateServiceUuid: stateServiceUuid,
    );
  } catch (e) {
    if (completed > 0) {
      throw _PartialWriteException(completed, packets.length, e);
    }
    rethrow;
  }
}

/// Reads a spec-described characteristic and renders its decoded, named fields
/// (e.g. "Power state: on", "Brightness: 80") instead of raw hex. Subscribes
/// for live updates when the characteristic supports notify.
class DecodedValueWidget extends ConsumerStatefulWidget {
  final String deviceId;
  final String serviceUuid;

  /// The matched spec, or null for a service the Bluetooth SIG defines and no
  /// spec describes, which the core reads from its own tables.
  final String? specYaml;
  final CharacteristicDto specChar;
  final bool canRead;
  final bool canNotify;

  const DecodedValueWidget({
    super.key,
    required this.deviceId,
    required this.serviceUuid,
    required this.specYaml,
    required this.specChar,
    required this.canRead,
    required this.canNotify,
  });

  @override
  ConsumerState<DecodedValueWidget> createState() => _DecodedValueWidgetState();
}

class _DecodedValueWidgetState extends ConsumerState<DecodedValueWidget> {
  List<DecodedValueDto>? _values;
  bool _loading = false;
  String? _error;
  StreamSubscription<List<int>>? _notifySub;

  /// The device let the last read time out without an answer.
  ///
  /// Such a characteristic costs the read's whole timeout every time it is
  /// asked, and the re-read after each command in its service would ask
  /// again on every button press — a spinner for seconds, then the same
  /// message. So the automatic re-read stops asking once it has gone
  /// unanswered; the refresh button still asks, and a read that is
  /// answered clears this.
  bool _readUnanswered = false;

  /// Identifies the spec/source generation a read or notification belongs to.
  int _generation = 0;

  /// Arrival order of the bytes being decoded, stamped when they arrive.
  /// Decodes run concurrently on FRB's worker pool, so a seed read's decode
  /// could finish after a later notification's and put the older reading
  /// back — on screen and, worse, forwarded to Home Assistant as current.
  /// A result or decode failure stamped below [_appliedSeq] is dropped.
  int _arrivalSeq = 0;
  int _appliedSeq = 0;

  bool get _canReadAutomatically =>
      widget.canRead && allowsAutomaticGattRead(widget.specChar.uuid);

  /// The notifications before the latest, oldest first, for a standard
  /// characteristic whose reading takes several (see
  /// [SpecCodec.decodeStandardValue]). Enough for a list sent an item at a
  /// time, such as a hearing aid's presets.
  static const _recentLimit = 32;
  final List<List<int>> _recent = [];

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void didUpdateWidget(covariant DecodedValueWidget old) {
    super.didUpdateWidget(old);
    if (old.deviceId == widget.deviceId &&
        old.serviceUuid == widget.serviceUuid &&
        old.specYaml == widget.specYaml &&
        old.specChar.uuid == widget.specChar.uuid &&
        old.canRead == widget.canRead &&
        old.canNotify == widget.canNotify) {
      return;
    }
    unawaited(_notifySub?.cancel());
    _notifySub = null;
    _start();
  }

  void _start() {
    final generation = ++_generation;
    _values = null;
    _loading = false;
    _error = null;
    _readUnanswered = false;
    _arrivalSeq = 0;
    _appliedSeq = 0;
    _recent.clear();
    if (_canReadAutomatically) unawaited(_read(generation));
    if (widget.canNotify) _subscribe(generation);
  }

  @override
  void dispose() {
    unawaited(_notifySub?.cancel());
    super.dispose();
  }

  Future<void> _decodeAndSet(
    List<int> bytes,
    int seq,
    int generation, {
    List<List<int>> recent = const [],
  }) async {
    if (!mounted || generation != _generation) return;
    final codec = ref.read(bleSpecCodecProvider(widget.deviceId));
    final forwarder = ref.read(haForwarderProvider);
    final deviceId = widget.deviceId;
    final specYaml = widget.specYaml;
    final serviceUuid = widget.serviceUuid;
    final specChar = widget.specChar;
    final List<DecodedValueDto> decoded;
    try {
      decoded = specYaml == null
          ? await codec.decodeStandardValue(
              serviceUuid: serviceUuid,
              charUuid: specChar.uuid,
              recent: recent,
              bytes: bytes,
            )
          : await codec.decodeValue(
              specYaml: specYaml,
              serviceUuid: serviceUuid,
              charUuid: specChar.uuid,
              bytes: bytes,
            );
    } catch (e) {
      // The device answered and the spec's format rejected it: what the
      // "unexpected response" banner reports. The callers still show their
      // own error.
      if (specYaml != null && mounted && generation == _generation) {
        recordUndecodableBle(
          ref,
          deviceId: deviceId,
          specYaml: specYaml,
          charUuid: specChar.uuid,
          entity: specChar.name,
          bytes: bytes,
          error: e,
        );
      }
      rethrow;
    }
    if (!mounted || generation != _generation) return;
    // Another kind of frame on this characteristic is not a new reading.
    if (decoded.isEmpty) {
      setState(() => _loading = false);
      return;
    }
    // Superseded by newer bytes: neither shown nor forwarded.
    if (seq < _appliedSeq) {
      setState(() => _loading = false);
      return;
    }
    _appliedSeq = seq;
    // Best-effort side channel to Home Assistant; never blocks or breaks
    // the local UI (the forwarder swallows its own errors).
    unawaited(
      forwarder.onDecodedValues(
        deviceId: deviceId,
        specChar: specChar,
        values: decoded,
      ),
    );
    setState(() {
      _values = decoded;
      _loading = false;
      _error = null;
    });
  }

  Future<void> _read(int generation) async {
    if (!mounted || generation != _generation) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    final issuedAt = _arrivalSeq;
    try {
      final ble = ref.read(bleServiceProvider);
      final bytes = await ble.readCharacteristic(
        widget.deviceId,
        widget.serviceUuid,
        widget.specChar.uuid,
      );
      if (!mounted || generation != _generation) return;
      _readUnanswered = false;
      await _decodeAndSet(bytes, ++_arrivalSeq, generation);
    } catch (e) {
      if (!mounted || generation != _generation) return;
      if (e is BleCharacteristicSilentException) _readUnanswered = true;
      // A late failure must not hide a newer live reading behind 'Error:'.
      if (_appliedSeq > issuedAt) {
        setState(() => _loading = false);
      } else {
        setState(() {
          _error = friendlyErrorText(
            e,
            context: 'read ${widget.specChar.uuid}',
            fallback: 'Could not read this value.',
          );
          _loading = false;
        });
      }
    }
  }

  void _subscribe(int generation) {
    final ble = ref.read(bleServiceProvider);
    _notifySub = ble
        .subscribeCharacteristic(
          widget.deviceId,
          widget.serviceUuid,
          widget.specChar.uuid,
        )
        .listen(
          (bytes) {
            if (generation != _generation) return;
            final seq = ++_arrivalSeq;
            final recent = List.of(_recent);
            _recent.add(bytes);
            if (_recent.length > _recentLimit) _recent.removeAt(0);
            unawaited(
              _decodeAndSet(bytes, seq, generation, recent: recent).catchError((
                Object e,
              ) {
                if (mounted &&
                    generation == _generation &&
                    seq >= _appliedSeq) {
                  setState(
                    () => _error = friendlyErrorText(
                      e,
                      context: 'decode ${widget.specChar.uuid}',
                      fallback: 'Could not decode the latest value.',
                    ),
                  );
                }
              }),
            );
          },
          onError: (Object e) {
            if (mounted && generation == _generation) {
              setState(
                () => _error = friendlyErrorText(
                  e,
                  context: 'notify ${widget.specChar.uuid}',
                  fallback: 'Live updates stopped.',
                ),
              );
            }
          },
        );
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(bleSpecCodecProvider(widget.deviceId));
    // Re-read after a command in this service lands: the write most likely
    // changed what this characteristic reports. One read, the same one the
    // refresh button makes, and only for a readable characteristic — a
    // notify-only one hears about the change from the device itself.
    ref.listen(
      serviceWritesProvider(
        serviceWriteKey(widget.deviceId, widget.serviceUuid),
      ),
      (_, _) {
        if (_canReadAutomatically && !_readUnanswered) _read(_generation);
      },
    );
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 24),
      title: Text(
        humanizeName(widget.specChar.name),
        style: const TextStyle(fontWeight: FontWeight.w600),
      ),
      subtitle: _buildBody(),
      trailing: widget.canRead
          ? IconButton(
              tooltip: 'Read ${widget.specChar.name} again',
              icon: const Icon(Icons.refresh, size: 18),
              onPressed: _loading ? null : () => _read(_generation),
            )
          : null,
    );
  }

  Widget _buildBody() {
    // Theme roles, not Colors.* literals: grey fails contrast on the light
    // surface and neither adapts to dark mode.
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    if (_loading && _values == null) {
      return const Text(
        'Reading...',
        style: TextStyle(fontStyle: FontStyle.italic),
      );
    }
    if (_error != null) {
      return Text(
        'Error: $_error',
        style: text.bodySmall?.copyWith(color: scheme.error),
      );
    }
    final values = _values;
    if (values == null || values.isEmpty) {
      return Text(
        // A strap or a scale sends when it has something to say, and nothing
        // is wrong until then.
        _values == null && widget.canNotify && !widget.canRead
            ? 'Waiting for a reading...'
            : '(no value)',
        style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: values.map(_buildField).toList(),
    );
  }

  Widget _buildField(DecodedValueDto v) {
    final label = humanizeName(v.name);
    final pct = _percentOf(v);
    final line = Text('$label: ${_valueText(v)}');
    if (pct == null) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 1),
        child: line,
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          line,
          const SizedBox(height: 2),
          LinearProgressIndicator(value: (pct / 100).clamp(0.0, 1.0)),
        ],
      ),
    );
  }

  /// One decoded field as text, using everything the spec said about it.
  ///
  /// This view used to print `DecodedValueDto.display` — the raw wire integer
  /// — while `scale`, `value_offset`, `unit`, `values` and `unit_source` all
  /// crossed the FFI beside it and went unread. A SIG temperature therefore
  /// read "2350" here and "23.5 °C" on the entity card above it, from the
  /// same characteristic and the same spec. The transform now arrives already
  /// applied (`decodedText`, from `rust/src/codec/number.rs`), so the two
  /// surfaces cannot say different things about one reading.
  ///
  /// A numeric code-table name keeps the raw code beside it, unlike the entity
  /// card which shows the name alone: this is the GATT browser, and someone
  /// reverse-engineering a device needs to see the byte that produced the
  /// word. Same "Label (value)" shape [allowedEntryLabel] uses for the write
  /// direction. A non-numeric status has no raw number to add.
  String _valueText(DecodedValueDto v) {
    final number = decodedTextOf(v);
    final named = v.valueLabel;
    final body = named == null || decodedNumberOf(v) == null
        ? named ?? number
        : '$named ($number)';
    final unit = unitOf(v);
    if (unit != null) {
      final converted = convertedTemperature(
        decodedNumberOf(v),
        unit,
        ref.watch(temperatureUnitProvider),
        decimals: decimalsIn(number),
        name: v.name,
      );
      return converted == null
          ? '$body $unit'
          : '${converted.text} ${converted.unit}';
    }
    // A device-setting unit is real but unknowable from here, and saying
    // nothing would imply the number is dimensionless.
    return unitFollowsDeviceSetting(v) && named == null
        ? '$body (unit set on the device)'
        : body;
  }

  /// A 0..100 reading for percentage fields, else null.
  ///
  /// Driven by the spec's declared `unit` first — a field saying `unit: "%"`
  /// is a percentage whatever it is called — and only falls back to the name
  /// for the many bundled fields that carry no unit at all. The bar is drawn
  /// from the DECODED value, so a scaled percentage fills correctly.
  ///
  /// The name fallback is now fenced two ways, because on its own it was a
  /// claim about a RANGE made from a WORD. A field called
  /// `battery_voltage_mv` carries millivolts; it matched `battery`, and the
  /// GATT browser drew it a 0-100% bar pinned at full under a reading of
  /// 3700. So the fallback applies only where the spec said nothing about
  /// the unit — a field that declares `mV` has already told us it is not a
  /// percentage — and only where the decoded value actually falls in 0..100,
  /// which is the range the bar is drawing. A declared `unit: "%"` keeps its
  /// bar whatever it reads, out-of-range included: there the spec asserted
  /// the scale, and clamping shows the reading is off rather than hiding it.
  double? _percentOf(DecodedValueDto v) {
    final unit = v.unit;
    if (unit == '%') return decodedNumberOf(v);
    if (unit != null && unit.isNotEmpty) return null;
    if (unitFollowsDeviceSetting(v)) return null;
    if (!v.name.toLowerCase().contains('battery')) return null;
    final number = decodedNumberOf(v);
    if (number == null || !number.isFinite) return null;
    return (number < 0 || number > 100) ? null : number;
  }
}
