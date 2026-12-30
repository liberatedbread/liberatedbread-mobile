// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// savedPrintersProvider: which saved devices the asset-label picker offers —
// printers this build can actually drive, each over its own transport.

import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/providers/classic_printer_provider.dart';
import 'package:liberated_bread_mobile/providers/device_spec_match_provider.dart';
import 'package:liberated_bread_mobile/providers/printer_provider.dart';
import 'package:liberated_bread_mobile/providers/saved_device_provider.dart';
import 'package:liberated_bread_mobile/providers/spec_codec_provider.dart';
import 'package:liberated_bread_mobile/services/spec_codec.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../fakes/fake_spec_codec.dart';
import '../helpers/container.dart';
import '../helpers/spec_dtos.dart';

DeviceSpecDto _spec(String name) => testDeviceSpec(
  deviceName: name,
  manufacturer: 'Test',
  manufacturerStatus: 'active',
  defaultPort: null,
);

/// Answers per spec YAML, the way the real codec would per spec.
class _PerSpecCodec extends FakeSpecCodec {
  final Map<String, RasterPrintDto?> bySpec;
  _PerSpecCodec(this.bySpec);

  @override
  Future<RasterPrintDto?> rasterPrintForSpec({
    required String specYaml,
    String? variant,
  }) async {
    rasterPrintVariants.add(variant);
    return bySpec[specYaml];
  }
}

RasterPrintDto _raster(String? transport, {List<String> variants = const []}) =>
    RasterPrintDto(
      transport: transport,
      encodable: transport != null,
      dpi: 203,
      dpiAssumed: false,
      media: const [],
      variants: variants,
      hardwareTested: true,
    );

void main() {
  test('offers printers this build drives, over the right transport', () async {
    SharedPreferences.setMockInitialValues({
      'saved_devices_v1':
          '['
          '{"id":"a","name":"Cat","lastSeen":"2026-07-30T12:00:00.000",'
          '"category":"printer","specKey":"Cat|Test"},'
          '{"id":"b","name":"MXW01","lastSeen":"2026-07-30T12:00:00.000",'
          '"category":"printer","specKey":"MXW01|Test"},'
          '{"id":"c","name":"Lamp","lastSeen":"2026-07-30T12:00:00.000",'
          '"category":"light","specKey":"Lamp|Test"},'
          '{"id":"d","name":"Odd","lastSeen":"2026-07-30T12:00:00.000",'
          '"category":"printer","specKey":"Odd|Test"}'
          ']',
    });
    final prefs = await SharedPreferences.getInstance();
    final codec = _PerSpecCodec({
      'cat-yaml': _raster('ble_write_plan'),
      // Named in its spec, no encoder in this build.
      'mxw01-yaml': _raster(null),
      'lamp-yaml': null,
      // A raw-stream printer saved as a BLE device cannot be printed to.
      'odd-yaml': _raster('raw_stream'),
    });
    final container = testContainer([
      sharedPreferencesProvider.overrideWithValue(prefs),
      specCodecProvider.overrideWithValue(codec),
      specCatalogueProvider.overrideWith(
        (ref) async => FallbackSpecCatalogue.fromParsed(codec, [
          (spec: _spec('Cat'), yaml: 'cat-yaml'),
          (spec: _spec('MXW01'), yaml: 'mxw01-yaml'),
          (spec: _spec('Lamp'), yaml: 'lamp-yaml'),
          (spec: _spec('Odd'), yaml: 'odd-yaml'),
        ]),
      ),
    ]);

    final printers = await container.read(savedPrintersProvider.future);
    expect(printers.map((p) => p.name), ['Cat']);
    expect(printers.single.isBle, isTrue);
    expect(printers.single.specYaml, 'cat-yaml');
  });

  test('a saved B21 is not offered the D110-only print surface', () async {
    SharedPreferences.setMockInitialValues({
      'saved_devices_v1':
          '['
          '{"id":"b21","name":"B21","lastSeen":"2026-07-30T12:00:00.000",'
          '"category":"printer","specKey":"NIIMBOT|Test"},'
          '{"id":"d110","name":"D110","lastSeen":"2026-07-30T12:00:00.000",'
          '"category":"printer","specKey":"NIIMBOT|Test"}'
          ']',
    });
    final prefs = await SharedPreferences.getInstance();
    final codec = _PerSpecCodec({
      'niimbot-yaml': _raster('ble_write_plan', variants: ['D110']),
    });
    codec.bleVariantNames = (name, services) {
      expect(services, isEmpty);
      return [name];
    };
    final container = testContainer([
      sharedPreferencesProvider.overrideWithValue(prefs),
      specCodecProvider.overrideWithValue(codec),
      specCatalogueProvider.overrideWith(
        (ref) async => FallbackSpecCatalogue.fromParsed(codec, [
          (spec: _spec('NIIMBOT'), yaml: 'niimbot-yaml'),
        ]),
      ),
    ]);

    final printers = await container.read(savedPrintersProvider.future);
    expect(printers.map((printer) => printer.name), ['D110']);
  });

  test('a saved P-touch Cube is offered over SPP for its own head', () async {
    SharedPreferences.setMockInitialValues({
      'saved_devices_v1':
          '['
          '{"id":"A0:66:10:00:00:01","name":"PT-P710BT0001",'
          '"lastSeen":"2026-07-30T12:00:00.000",'
          '"category":"printer","specKey":"Cube|Test"}'
          ']',
    });
    final prefs = await SharedPreferences.getInstance();
    final codec = _PerSpecCodec({
      'cube-yaml': _raster('rfcomm_stream', variants: ['PT-P710BT']),
    })..rasterPrintVariant = 'PT-P710BT';
    final container = testContainer([
      sharedPreferencesProvider.overrideWithValue(prefs),
      specCodecProvider.overrideWithValue(codec),
      specCatalogueProvider.overrideWith(
        (ref) async => FallbackSpecCatalogue.fromParsed(codec, [
          (spec: _spec('Cube'), yaml: 'cube-yaml'),
        ]),
      ),
    ]);

    final printers = await container.read(savedPrintersProvider.future);
    expect(printers, hasLength(1));
    expect(printers.single.isClassic, isTrue);
    expect(printers.single.variant, 'PT-P710BT');
    expect(codec.rasterPrintVariants, ['PT-P710BT']);
  });

  test('a QL saved over Bluetooth is offered, as a Classic printer', () async {
    SharedPreferences.setMockInitialValues({
      'saved_devices_v1':
          '['
          '{"id":"60:98:66:AA:BB:CC","name":"QL-1110NWB0000",'
          '"lastSeen":"2026-07-30T12:00:00.000",'
          '"category":"printer","specKey":"QL|Test"}'
          ']',
    });
    final prefs = await SharedPreferences.getInstance();
    final codec = _PerSpecCodec({'ql-yaml': _raster('raw_stream')});
    final container = testContainer([
      sharedPreferencesProvider.overrideWithValue(prefs),
      specCodecProvider.overrideWithValue(codec),
      specCatalogueProvider.overrideWith(
        (ref) async => FallbackSpecCatalogue.fromParsed(codec, [
          (
            spec: testDeviceSpec(
              deviceName: 'QL',
              manufacturer: 'Test',
              manufacturerStatus: 'active',
              protocolHandler: brotherQlHandler,
            ),
            yaml: 'ql-yaml',
          ),
        ]),
      ),
    ]);

    final printers = await container.read(savedPrintersProvider.future);
    expect(printers.single.name, 'QL-1110NWB0000');
    expect(printers.single.isClassic, isTrue);
  });
}
