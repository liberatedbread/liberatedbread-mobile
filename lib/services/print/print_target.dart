// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show immutable;

import '../../core/log.dart';
import '../../core/stop_signal.dart';
import '../ble_connect_within.dart';
import '../ble_service.dart';
import '../ble_write_plan_runner.dart';
import '../brother_ql_print_service.dart';
import '../classic_spp_service.dart';
import '../spec_codec.dart';

/// The canvas a label printer prints: dots across the head, the fixed length
/// of one die-cut label (null for continuous stock), and resolution.
@immutable
class LabelGeometry {
  final int widthDots;
  final int? lengthDots;
  final int dpi;

  /// The loaded roll's name, for the composer's header, when known.
  final String? mediaName;

  /// False when the printer's spec says its protocol has not been run on
  /// real hardware; the composer says so before the first print.
  final bool hardwareTested;

  /// The longest label the printer takes, in feed dots, when its spec says.
  final int? maxLengthDots;

  const LabelGeometry({
    required this.widthDots,
    required this.dpi,
    this.lengthDots,
    this.mediaName,
    this.hardwareTested = true,
    this.maxLengthDots,
  });

  /// This canvas, for labels of [lengthDots].
  LabelGeometry withLength(int lengthDots) => LabelGeometry(
    widthDots: widthDots,
    dpi: dpi,
    lengthDots: lengthDots,
    mediaName: mediaName,
    hardwareTested: hardwareTested,
    maxLengthDots: maxLengthDots,
  );

  /// Continuous stock with no content yet still needs some length to show.
  int get defaultLengthDots => lengthDots ?? (dpi * 30 / 25.4).round();
}

/// How a print went. Like the transports underneath, a target never throws:
/// every failure is a result the print button can show.
sealed class PrintOutcome {
  const PrintOutcome();
}

class PrintOk extends PrintOutcome {
  const PrintOk();
}

class PrintFailed extends PrintOutcome {
  final String reason;
  const PrintFailed(this.reason);
}

/// The user stopped it, with [copies] printed in full.
class PrintCancelled extends PrintOutcome {
  final int copies;
  const PrintCancelled(this.copies);
}

/// What the user picked for a print, where the printer lets them pick.
@immutable
class PrintJobOptions {
  /// One of [LabelPrintTarget.densityChoice]'s values, or null for the
  /// printer's own.
  final int? density;

  /// One of [LabelPrintTarget.paperTypeChoice]'s values, likewise.
  final int? paperType;

  /// Whether each copy is cut off, where [LabelPrintTarget.canChooseCut]; one
  /// strip, cut at its end, when not.
  final bool cutEach;

  const PrintJobOptions({this.density, this.paperType, this.cutEach = true});
}

/// A printer the label composer can print to.
abstract class LabelPrintTarget {
  const LabelPrintTarget();

  /// What tells this printer from the others, to remember its settings by.
  String get id;

  /// The printer's name, for the composer's title.
  String get name;

  LabelGeometry get geometry;

  /// How dark it can print; null when it takes no such setting.
  PrintChoiceDto? get densityChoice => null;

  /// The kinds of label stock it can be told of; null when it takes none.
  PrintChoiceDto? get paperTypeChoice => null;

  /// Whether a run of copies can be left as one uncut strip.
  bool get canChooseCut => false;

  /// What to call the length of a label, where the user may fix one; null
  /// where the printer knows it, or prints on plain paper with no labels.
  String? get lengthLabel => null;

  /// Whether a print can be stopped partway through a label.
  bool get stopsMidCopy => false;

  /// Whether each copy is sent by itself, so that a print can be stopped
  /// after any of them.
  bool get stopsBetweenCopies => false;

  /// Print [copies] of a black-and-white RGB888 label of [width] x [height]
  /// (the output of [SpecCodec.prepareMonoRaster], at most
  /// [LabelGeometry.widthDots] wide). [cancel] stops it, as soon as
  /// [stopsMidCopy] and [stopsBetweenCopies] allow.
  Future<PrintOutcome> printMono(
    Uint8List rgb,
    int width,
    int height, {
    int copies = 1,
    PrintJobOptions options = const PrintJobOptions(),
    StopSignal? cancel,
  });
}

/// A Brother QL: the job is encoded in Rust for the loaded media, and is the
/// same bytes over the network and over Bluetooth.
abstract class _BrotherQl extends LabelPrintTarget {
  final SpecCodec codec;
  final String specYaml;
  final BrotherQlJobParamsDto params;

  @override
  final String name;

  @override
  final LabelGeometry geometry;

  _BrotherQl({
    required this.codec,
    required this.specYaml,
    required this.params,
    required this.name,
    required LabelCanvasDto canvas,
    required bool hardwareTested,
    int? maxLengthDots,
  }) : geometry = LabelGeometry(
         widthDots: canvas.widthDots,
         lengthDots: canvas.lengthDots,
         dpi: canvas.dpi,
         mediaName: canvas.mediaName,
         hardwareTested: hardwareTested,
         maxLengthDots: maxLengthDots,
       );

  @override
  String? get lengthLabel =>
      geometry.lengthDots == null ? 'Label length' : null;

  /// The job for [copies] of a label, or null when this roll cannot take it.
  Future<Uint8List?> _encode(
    Uint8List rgb,
    int width,
    int height, {
    int copies = 1,
    bool cutEach = true,
  }) async {
    try {
      return await codec.renderBrotherQlJob(
        specYaml: specYaml,
        params: BrotherQlJobParamsDto(
          mediaWidthMm: params.mediaWidthMm,
          mediaLengthMm: params.mediaLengthMm,
          mediaDieCut: params.mediaDieCut,
          autoCut: cutEach,
        ),
        rgb: rgb,
        width: width,
        height: height,
        copies: copies,
      );
    } on Object {
      return null;
    }
  }

  static const _notEncoded = PrintFailed(
    'Could not encode the label for this roll.',
  );
}

/// A Brother QL on the network, written to over its raw TCP stream.
class BrotherQlTarget extends _BrotherQl {
  final BrotherQlPrintService transport;
  final String host;
  final int port;

  @override
  String get id => host;

  /// Die-cut labels are apart already. Off, the job still cuts at its end.
  @override
  bool get canChooseCut => !params.mediaDieCut;

  BrotherQlTarget({
    required super.codec,
    required this.transport,
    required super.specYaml,
    required this.host,
    required this.port,
    required super.params,
    required super.name,
    required super.canvas,
    super.hardwareTested = true,
    super.maxLengthDots,
  });

  /// Resolve the canvas for [params] and build the target.
  static Future<BrotherQlTarget> resolve({
    required SpecCodec codec,
    required BrotherQlPrintService transport,
    required String specYaml,
    required String host,
    required int port,
    required BrotherQlJobParamsDto params,
    required String name,
  }) async {
    final raster = await codec.rasterPrintForSpec(specYaml: specYaml);
    return BrotherQlTarget(
      codec: codec,
      transport: transport,
      specYaml: specYaml,
      host: host,
      port: port,
      params: params,
      name: name,
      canvas: await codec.brotherQlLabelCanvas(
        specYaml: specYaml,
        params: params,
      ),
      hardwareTested: raster?.hardwareTested ?? true,
      maxLengthDots: raster?.maxLengthDots,
    );
  }

  @override
  Future<PrintOutcome> printMono(
    Uint8List rgb,
    int width,
    int height, {
    int copies = 1,
    PrintJobOptions options = const PrintJobOptions(),
    StopSignal? cancel,
  }) async {
    // Pages of one job, not a job each: the printer can refuse a second
    // connection while it is still printing the first label, and a run
    // that stopped there had no way to say how many had come out.
    final job = await _encode(
      rgb,
      width,
      height,
      copies: copies,
      cutEach: options.cutEach,
    );
    if (job == null) return _BrotherQl._notEncoded;
    final result = await transport.send(host, port, job);
    if (result case BrotherQlSendFailed(:final reason)) {
      return PrintFailed(reason);
    }
    return const PrintOk();
  }
}

/// A Brother QL over Bluetooth Classic SPP, which its spec says takes the
/// network job byte for byte.
///
/// A job a copy, unlike over the network: the printer reports each page done,
/// and the first such report ends the exchange and closes the socket.
class BrotherQlSppTarget extends _BrotherQl {
  final ClassicSppService spp;
  final String address;

  @override
  String get id => address;

  @override
  bool get stopsBetweenCopies => true;

  BrotherQlSppTarget({
    required super.codec,
    required this.spp,
    required this.address,
    required super.specYaml,
    required super.params,
    required super.name,
    required super.canvas,
    super.maxLengthDots,
    // Whatever its spec says of the network path: nobody has run this one.
  }) : super(hardwareTested: false);

  /// Pair if needed, ask the printer what is loaded, and build the target
  /// for it.
  static Future<BrotherQlSppTarget> resolve({
    required SpecCodec codec,
    required ClassicSppService spp,
    required String address,
    required String specYaml,
    required String name,
  }) async {
    BrotherQlStatusDto? status;
    try {
      await spp.pair(address);
      status = await codec.decodeBrotherQlStatus(
        reply: await spp.request(address, await codec.brotherQlStatusRequest()),
      );
    } on Object catch (e) {
      Log.ble.warning('QL status read failed for $address', error: e);
    }
    final params = brotherParamsFor(status);
    return BrotherQlSppTarget(
      codec: codec,
      spp: spp,
      address: address,
      specYaml: specYaml,
      params: params,
      name: name,
      canvas: await codec.brotherQlLabelCanvas(
        specYaml: specYaml,
        params: params,
      ),
      maxLengthDots: (await codec.rasterPrintForSpec(
        specYaml: specYaml,
      ))?.maxLengthDots,
    );
  }

  @override
  Future<PrintOutcome> printMono(
    Uint8List rgb,
    int width,
    int height, {
    int copies = 1,
    PrintJobOptions options = const PrintJobOptions(),
    StopSignal? cancel,
  }) async {
    final job = await _encode(rgb, width, height);
    if (job == null) return _BrotherQl._notEncoded;
    return _printOverSpp(
      spp,
      address,
      job,
      copies: copies,
      cancel: cancel,
      ending: (frame) async {
        final last = await codec.decodeBrotherQlStatus(reply: frame);
        return (type: last.statusType, errors: last.errors);
      },
    );
  }
}

/// Status byte 18 is the status type in both Brother languages; 01 completed,
/// 02 error and 04 turned off end a job.
const _statusTypeOffset = 18;
const _statusCompleted = 0x01;
const _statusError = 0x02;
const _statusTurnedOff = 0x04;

/// The vendor SDK waits this long after connecting to a Cube before it
/// writes; Ircama allows a minute for the job to finish.
const _sppSettle = Duration(milliseconds: 500);
const _sppJobTimeout = Duration(seconds: 60);

/// Send [job] once per copy, taking each as printed when the printer says so.
/// [ending] reads the status frame that ended a job.
Future<PrintOutcome> _printOverSpp(
  ClassicSppService spp,
  String address,
  Uint8List job, {
  required int copies,
  required StopSignal? cancel,
  required Future<({int type, List<String> errors})> Function(Uint8List frame)
  ending,
}) async {
  for (var i = 0; i < copies; i++) {
    if (cancel?.stopped ?? false) return PrintCancelled(i);
    final List<Uint8List> frames;
    try {
      frames = await spp.sendJob(
        address,
        job,
        stopOffset: _statusTypeOffset,
        stopValues: const {_statusCompleted, _statusError, _statusTurnedOff},
        settle: _sppSettle,
        timeout: _sppJobTimeout,
      );
    } on ClassicSppException catch (e) {
      return PrintFailed(e.message);
    } on Object catch (e) {
      Log.ble.warning('SPP print job failed for $address', error: e);
      return const PrintFailed('Could not send the label to the printer.');
    }
    if (frames.isEmpty) {
      return const PrintFailed('The printer did not answer the label.');
    }
    final int type;
    final List<String> errors;
    try {
      (:type, :errors) = await ending(frames.last);
    } on Object {
      return const PrintFailed('The printer answered with something else.');
    }
    if (type == _statusCompleted) continue;
    if (type == _statusTurnedOff) {
      return const PrintFailed('The printer turned off during the label.');
    }
    return PrintFailed(
      errors.isEmpty
          ? 'The printer stopped with an error and dropped the label.'
          : 'The printer stopped: ${errors.join(', ')}.',
    );
  }
  return const PrintOk();
}

/// A Brother P-touch Cube over Bluetooth Classic SPP: the job is encoded in
/// Rust for the variant's head and the loaded tape, written to the
/// printer's RFCOMM socket, and the printer's own status pushes say whether
/// it printed. Only where [ClassicSppService] has a socket to open.
class BrotherPtTarget extends LabelPrintTarget {
  final SpecCodec codec;
  final ClassicSppService spp;
  final String address;

  @override
  String get id => address;

  @override
  bool get stopsBetweenCopies => true;

  final String specYaml;
  final String? variant;
  final int tapeWidthMm;

  @override
  final String name;

  @override
  final LabelGeometry geometry;

  @override
  String get lengthLabel => 'Strip length';

  /// Every Cube takes 12 mm tape: the width assumed when the printer does
  /// not say what is loaded.
  static const fallbackTapeMm = 12;

  BrotherPtTarget({
    required this.codec,
    required this.spp,
    required this.address,
    required this.specYaml,
    required this.variant,
    required this.tapeWidthMm,
    required this.name,
    required LabelCanvasDto canvas,
    bool hardwareTested = true,
    int? maxLengthDots,
  }) : geometry = LabelGeometry(
         widthDots: canvas.widthDots,
         dpi: canvas.dpi,
         mediaName: canvas.mediaName,
         hardwareTested: hardwareTested,
         maxLengthDots: maxLengthDots,
       );

  /// Pair if needed, ask the printer which tape is loaded, and build the
  /// target for that tape on [variant]'s head.
  static Future<BrotherPtTarget> resolve({
    required SpecCodec codec,
    required ClassicSppService spp,
    required String address,
    required String specYaml,
    required String? variant,
    required String name,
  }) async {
    var tape = fallbackTapeMm;
    try {
      await spp.pair(address);
      final reply = await spp.request(
        address,
        await codec.brotherPtStatusRequest(
          specYaml: specYaml,
          variant: variant,
        ),
      );
      final status = await codec.decodeBrotherPtStatus(reply: reply);
      if (status.mediaWidthMm > 0) tape = status.mediaWidthMm;
    } on Object catch (e) {
      Log.ble.warning('P-touch status read failed for $address', error: e);
    }
    final raster = await codec.rasterPrintForSpec(
      specYaml: specYaml,
      variant: variant,
    );
    return BrotherPtTarget(
      codec: codec,
      spp: spp,
      address: address,
      specYaml: specYaml,
      variant: variant,
      tapeWidthMm: tape,
      name: name,
      canvas: await codec.brotherPtLabelCanvas(
        specYaml: specYaml,
        variant: variant,
        tapeWidthMm: tape,
      ),
      hardwareTested: raster?.hardwareTested ?? true,
      maxLengthDots: raster?.maxLengthDots,
    );
  }

  @override
  Future<PrintOutcome> printMono(
    Uint8List rgb,
    int width,
    int height, {
    int copies = 1,
    PrintJobOptions options = const PrintJobOptions(),
    StopSignal? cancel,
  }) async {
    final Uint8List job;
    try {
      job = await codec.renderBrotherPtJob(
        specYaml: specYaml,
        variant: variant,
        tapeWidthMm: tapeWidthMm,
        rgb: rgb,
        width: width,
        height: height,
      );
    } on Object catch (e) {
      Log.ble.warning('P-touch encode failed for $address', error: e);
      return const PrintFailed('Could not encode the label for this tape.');
    }
    return _printOverSpp(
      spp,
      address,
      job,
      copies: copies,
      cancel: cancel,
      ending: (frame) async {
        final last = await codec.decodeBrotherPtStatus(reply: frame);
        return (type: last.statusType, errors: last.errors);
      },
    );
  }
}

/// A BLE raster printer the app is connected to (cat printer, Fichero D11):
/// the label is encoded by the spec's image-upload handler into a GATT
/// write plan and written over the live connection.
class BleRasterTarget extends LabelPrintTarget {
  final SpecCodec codec;
  final BleService ble;
  final String deviceId;
  final String specYaml;

  /// How long one GATT write may take before the job is failed. Without it
  /// a write the stack never completes held the print sheet forever.
  final Duration writeTimeout;

  /// How long one copy's whole plan may run. The plan's own reply waits are
  /// bounded already; this stops the plan, rather than only ceasing to wait
  /// for it, so nothing is left writing behind a failed print.
  final Duration jobTimeout;

  @override
  final String name;

  @override
  final LabelGeometry geometry;

  @override
  final PrintChoiceDto? densityChoice;

  @override
  final PrintChoiceDto? paperTypeChoice;

  /// The spec's command that ends a job early. A printer with none is left to
  /// finish its label: whether it would take half of one is not known.
  final String? _cancelCommand;

  @override
  String get id => deviceId;

  @override
  bool get stopsMidCopy => _cancelCommand != null;

  @override
  bool get stopsBetweenCopies => true;

  /// A printer with label stock to choose from takes labels; the others print
  /// on a plain roll, as long as what is on it.
  @override
  String? get lengthLabel => paperTypeChoice == null ? null : 'Label length';

  BleRasterTarget({
    required this.codec,
    required this.ble,
    required this.deviceId,
    required this.specYaml,
    required this.name,
    required RasterPrintDto raster,
    this.writeTimeout = const Duration(seconds: 8),
    this.jobTimeout = const Duration(minutes: 5),
  }) : geometry = LabelGeometry(
         // 384 is the 58 mm roll every cat printer takes, and the widest
         // any BLE thermal printer in the catalogue is.
         widthDots: raster.printableDots ?? raster.headDots ?? 384,
         dpi: raster.dpi,
         hardwareTested: raster.hardwareTested,
         maxLengthDots: raster.maxLengthDots,
       ),
       densityChoice = raster.density,
       paperTypeChoice = raster.paperType,
       _cancelCommand = raster.cancelCommand;

  @override
  Future<PrintOutcome> printMono(
    Uint8List rgb,
    int width,
    int height, {
    int copies = 1,
    PrintJobOptions options = const PrintJobOptions(),
    StopSignal? cancel,
  }) async {
    final payload = await writePayloadFor(ble, deviceId, timeout: writeTimeout);
    final ImageWritePlanDto plan;
    try {
      plan = await codec.encodePrintJob(
        specYaml: specYaml,
        width: width,
        height: height,
        rgb: rgb,
        maxPayloadPerWrite: payload,
        density: options.density,
        paperType: options.paperType,
      );
    } on Object catch (e) {
      Log.ble.warning('print encode failed for $deviceId', error: e);
      return const PrintFailed('Could not encode the label for this printer.');
    }
    var printed = 0;
    try {
      for (; printed < copies; printed++) {
        if (cancel?.stopped ?? false) return PrintCancelled(printed);
        await _runCopy(plan, stopsMidCopy ? cancel : null);
      }
    } on ImagePlanStoppedException {
      if (stopsMidCopy && (cancel?.stopped ?? false)) {
        await _abortJob(plan);
        return PrintCancelled(printed);
      }
      Log.ble.warning('printer $deviceId job passed its deadline');
      await _abortJob(plan);
      return const PrintFailed(
        'The printer took too long, so the label was stopped. Check it is on '
        'and in range, then try again.',
      );
    } on DeviceRefusedException catch (e) {
      Log.ble.warning('printer $deviceId refused the job', error: e);
      await _abortJob(plan);
      final reason = await _refusalReason(e.reply);
      return PrintFailed(
        reason != null
            ? 'The printer will not print: $reason.'
            : 'The printer refused the label. Check the lid is shut and the '
                  'labels are loaded.',
      );
    } on PollNotDoneException catch (e) {
      // Still answering, but never ready: what it said is the reason.
      Log.ble.warning('printer $deviceId never reported ready', error: e);
      await _abortJob(plan);
      final reason = await _refusalReason(e.reply);
      return PrintFailed(
        reason != null
            ? 'The printer will not print: $reason.'
            : 'The printer did not finish the label in time. Check it is on '
                  'and has labels, then try again.',
      );
    } on TimeoutException catch (e) {
      Log.ble.warning('printer $deviceId stopped answering', error: e);
      await _abortJob(plan);
      return const PrintFailed(
        'The printer stopped answering partway through. Check it is on and '
        'in range, then try again.',
      );
    } on Object catch (e) {
      Log.ble.warning('print write failed for $deviceId', error: e);
      await _abortJob(plan);
      return const PrintFailed(
        'The printer stopped responding. Check it is on and in range.',
      );
    }
    return const PrintOk();
  }

  /// One copy, until [cancel], under [jobTimeout] and with every write under [writeTimeout],
  /// the way a group run bounds an upload.
  Future<void> _runCopy(ImageWritePlanDto plan, StopSignal? cancel) async {
    final stop = StopSignal();
    unawaited(cancel?.whenStopped.then((_) => stop.stop()));
    final deadline = Timer(jobTimeout, stop.stop);
    try {
      await runImageWritePlan(
        ble,
        deviceId,
        plan,
        stop: stop,
        writeTimeout: writeTimeout,
      );
    } finally {
      deadline.cancel();
    }
  }

  /// Best effort: tell a printer whose job ended partway that it is over,
  /// with [_cancelCommand] on the plan's control channel. A failure here is
  /// logged and nothing more; the user is told how the print itself ended.
  Future<void> _abortJob(ImageWritePlanDto plan) async {
    final control =
        plan.completionPoll?.request.characteristicUuid ??
        (plan.writes.isEmpty ? null : plan.writes.first.characteristicUuid);
    final name = _cancelCommand;
    if (control == null || name == null) return;
    try {
      final bytes = await codec.encodeCommand(
        specYaml: specYaml,
        serviceUuid: plan.serviceUuid,
        charUuid: control,
        commandName: name,
        params: const {},
      );
      await ble
          .writeCharacteristic(deviceId, plan.serviceUuid, control, bytes)
          .timeout(writeTimeout);
    } on Object catch (e) {
      Log.ble.debug('printer $deviceId: $name not sent: $e');
    }
  }

  Future<String?> _refusalReason(List<int> reply) async {
    try {
      return await codec.describePrintRefusal(specYaml: specYaml, reply: reply);
    } on Object {
      return null;
    }
  }
}

/// A BLE printer the app is NOT connected to — one picked from the saved
/// devices: connect for the print, then let go, the way a group run does. A
/// scan still running is stopped first; connecting mid-scan is flaky on both
/// platforms.
class ConnectingBleTarget extends LabelPrintTarget {
  final BleRasterTarget inner;
  final Duration connectTimeout;

  ConnectingBleTarget(
    this.inner, {
    this.connectTimeout = const Duration(seconds: 15),
  });

  @override
  String get id => inner.id;

  @override
  String get name => inner.name;

  @override
  LabelGeometry get geometry => inner.geometry;

  @override
  PrintChoiceDto? get densityChoice => inner.densityChoice;

  @override
  PrintChoiceDto? get paperTypeChoice => inner.paperTypeChoice;

  @override
  String? get lengthLabel => inner.lengthLabel;

  @override
  bool get stopsMidCopy => inner.stopsMidCopy;

  @override
  bool get stopsBetweenCopies => inner.stopsBetweenCopies;

  @override
  Future<PrintOutcome> printMono(
    Uint8List rgb,
    int width,
    int height, {
    int copies = 1,
    PrintJobOptions options = const PrintJobOptions(),
    StopSignal? cancel,
  }) async {
    final ble = inner.ble;
    final id = inner.deviceId;
    var connected = false;
    try {
      await ble.stopScan().catchError((Object _) {});
      await connectWithin(ble, id, connectTimeout);
      connected = true;
      await ble.discoverServices(id).timeout(connectTimeout);
    } on Object catch (e) {
      Log.ble.warning('print connect failed for $id', error: e);
      if (connected) await ble.disconnect(id).catchError((Object _) {});
      return PrintFailed('Could not connect to ${inner.name}. Is it on?');
    }
    try {
      return await inner.printMono(
        rgb,
        width,
        height,
        copies: copies,
        options: options,
        cancel: cancel,
      );
    } finally {
      if (connected) await ble.disconnect(id).catchError((Object _) {});
    }
  }
}

/// One explicitly selected roll from the spec's media table. Round die-cut
/// labels use the same raster media-type byte as rectangular die-cut stock.
BrotherQlJobParamsDto brotherParamsForMedia(PrintMediaDto media) =>
    BrotherQlJobParamsDto(
      mediaWidthMm: media.widthMm.round(),
      mediaLengthMm: media.lengthMm?.round() ?? 0,
      mediaDieCut: media.kind != 'continuous',
      autoCut: true,
    );

/// The media to print on: what a Brother QL reported loaded, or a
/// conservative default — 62 mm continuous, the common DK-22205 roll — when
/// it stayed silent.
BrotherQlJobParamsDto brotherParamsFor(BrotherQlStatusDto? status) {
  if (status == null) {
    return const BrotherQlJobParamsDto(
      mediaWidthMm: 62,
      mediaLengthMm: 0,
      mediaDieCut: false,
      autoCut: true,
    );
  }
  return BrotherQlJobParamsDto(
    mediaWidthMm: status.mediaWidthMm,
    mediaLengthMm: status.mediaLengthMm,
    mediaDieCut: status.mediaType == 'die_cut',
    autoCut: true,
  );
}

/// Ask a Brother QL what is loaded, for a caller that has not asked yet (the
/// printer picker). Null when it does not answer — the caller then prints on
/// [brotherParamsFor]'s default.
Future<BrotherQlStatusDto?> readBrotherStatus({
  required SpecCodec codec,
  required BrotherQlPrintService transport,
  required String host,
  required int port,
}) async {
  try {
    final result = await transport.send(
      host,
      port,
      await codec.brotherQlStatusRequest(),
      readStatus: true,
    );
    if (result case BrotherQlSendOk(:final statusReply?)) {
      return await codec.decodeBrotherQlStatus(reply: statusReply);
    }
  } on Object catch (e) {
    Log.spec.debug('brother status read failed', error: e);
  }
  return null;
}
