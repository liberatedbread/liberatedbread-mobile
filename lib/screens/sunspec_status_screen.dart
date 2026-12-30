// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/error_text.dart';
import '../core/temperature_display.dart';
import '../models/network_device.dart';
import '../providers/network_control_provider.dart';
import '../providers/spec_codec_provider.dart';
import '../providers/temperature_unit_provider.dart';
import '../services/sunspec_client.dart';
import '../services/spec_codec.dart';
import '../widgets/read_only_status_scaffold.dart';
import '../widgets/reading_rows_card.dart';
import '../widgets/small_spinner.dart';

/// Builds the client this screen reads through. A provider so a test can hand
/// it a fake instead of a socket.
final sunSpecClientFactoryProvider =
    Provider<SunSpecClient Function(String host, int port, int unitId)>(
      (ref) =>
          (host, port, unitId) =>
              ModbusSunSpecClient(host: host, port: port, unitId: unitId),
    );

/// A SolarEdge inverter's readings over Modbus TCP.
///
/// Read-only: there is no control on this screen and no path from it to one.
/// While open it reads again [pollInterval] after each read ends, the
/// solaredge-modbus-multi default the spec records. Timed from the END of a
/// read because one can outlast the interval, and the inverter takes one client:
/// a second read on a fixed tick would be a second connection competing with
/// the first, and could land an older result over a newer one.
class SunSpecStatusScreen extends ConsumerStatefulWidget {
  final NetworkDevice device;
  final NetworkControls controls;
  final String? category;
  final String? specKey;
  final Duration pollInterval;

  const SunSpecStatusScreen({
    super.key,
    required this.device,
    required this.controls,
    this.category,
    this.specKey,
    this.pollInterval = const Duration(seconds: 10),
  });

  @override
  ConsumerState<SunSpecStatusScreen> createState() =>
      _SunSpecStatusScreenState();
}

class _SunSpecStatusScreenState extends ConsumerState<SunSpecStatusScreen> {
  static const _fallbackPort = 1502;

  ReadOnlySurfaceDto? _surface;
  SunSpecClient? _client;
  SunSpecReading? _reading;
  String? _error;
  bool _loading = true;
  bool _readInFlight = false;
  Timer? _nextRead;

  @override
  void initState() {
    super.initState();
    unawaited(_start());
  }

  @override
  void dispose() {
    _nextRead?.cancel();
    super.dispose();
  }

  Future<void> _start() async {
    // Awaited before the client is built, so the spec's default port is
    // known by the time a connection is opened.
    final surface = await loadReadOnlySurface(
      ref.read(specCodecProvider),
      widget.controls.specYaml,
    );
    if (!mounted) return;
    if (surface != null) setState(() => _surface = surface);
    final device = widget.device;
    _client = ref.read(sunSpecClientFactoryProvider)(
      device.host,
      device.port ?? _surface?.defaultPort ?? _fallbackPort,
      ModbusSunSpecClient.unitIdFromTxt(device.txt),
    );
    await _read();
  }

  Future<void> _read() async {
    final client = _client;
    if (client == null || _readInFlight) return;
    _readInFlight = true;
    _nextRead?.cancel();
    if (mounted) setState(() => _loading = true);
    try {
      final reading = await client.read();
      if (!mounted) return;
      setState(() {
        _reading = reading;
        _error = null;
        _loading = false;
      });
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = friendlyErrorText(
          e,
          context: 'SunSpec read ${widget.device.host}',
          fallback: 'Could not read the inverter.',
        );
      });
    } finally {
      _readInFlight = false;
      if (mounted) {
        _nextRead = Timer(widget.pollInterval, () => unawaited(_read()));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final reading = _reading;
    final surface = _surface;
    return ReadOnlyStatusScaffold(
      device: widget.device,
      category: widget.category,
      specKey: widget.specKey,
      surface: surface,
      actions: [
        IconButton(
          tooltip: 'Refresh',
          onPressed: _loading ? null : () => unawaited(_read()),
          icon: const Icon(Icons.refresh),
        ),
      ],
      children: [
        if (_error != null) ...[
          Text(
            reading == null ? _error! : '$_error These are the last readings.',
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
          const SizedBox(height: 12),
        ],
        if (reading == null && _error == null)
          const Row(
            children: [
              SmallSpinner(),
              SizedBox(width: 14),
              Expanded(child: Text('Reading the inverter…')),
            ],
          ),
        if (reading != null) ...[
          ReadingRowsCard(title: 'Inverter', rows: _inverterRows(reading)),
          const SizedBox(height: 12),
          _meter(reading),
          const SizedBox(height: 12),
          ReadingRowsCard(
            title: 'Identity',
            rows: [
              ('Manufacturer', reading.common.manufacturer),
              ('Model', reading.common.model),
              ('Firmware', reading.common.version),
              ('Serial', reading.common.serial),
            ],
          ),
          const SizedBox(height: 12),
        ],
      ],
    );
  }

  Widget _meter(SunSpecReading reading) {
    final power = reading.meterPower;
    if (power == null) {
      return const ReadingRowsCard(
        title: 'Meter',
        rows: [('Meter 1', 'None answered at its address')],
      );
    }
    return ReadingRowsCard(
      title: 'Meter',
      rows: [
        if ((reading.meter?.role ?? '').isNotEmpty)
          ('Role', reading.meter!.role),
        ('Power (magnitude)', _value(power.magnitudeW, 'W', 1)),
      ],
      footnote:
          'Shown without a direction. SolarEdge does not say which sign means '
          'export, so this app does not guess whether power is flowing to or '
          'from the grid.',
    );
  }

  List<(String, String)> _inverterRows(SunSpecReading reading) {
    final i = reading.inverter;
    return [
      ('State', i.statusLabel ?? 'Unknown (${i.statusCode})'),
      ('AC power', _value(i.acPowerW, 'W', 0)),
      ('Lifetime energy', _value(reading.lifetimeEnergyWh, 'Wh', 0)),
      ('DC power', _value(i.dcPowerW, 'W', 0)),
      (
        'Heat sink',
        i.heatSinkC == null
            ? 'Not reported'
            : temperatureText(
                i.heatSinkC!.toStringAsFixed(1),
                '°C',
                ref.watch(temperatureUnitProvider),
              ),
      ),
      ('AC current', _value(i.acCurrentA, 'A', 2)),
      ('AC voltage (L-N)', _value(i.acVoltageAnV, 'V', 1)),
      ('Frequency', _value(i.acFrequencyHz, 'Hz', 2)),
    ];
  }

  String _value(double? value, String unit, int digits) =>
      value == null ? 'Not reported' : '${value.toStringAsFixed(digits)} $unit';
}
