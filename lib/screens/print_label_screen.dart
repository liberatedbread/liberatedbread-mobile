// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/decimal_input.dart';
import '../core/log.dart';
import '../core/stop_signal.dart';
import '../core/value_format.dart';
import '../providers/printer_choices_provider.dart';
import '../providers/saved_labels_provider.dart';
import '../providers/spec_codec_provider.dart';
import '../services/print/label_content.dart';
import '../services/print/label_renderer.dart';
import '../services/print/os_print_service.dart';
import '../services/print/pdf_documents.dart';
import '../services/print/photo_source.dart';
import '../services/print/print_target.dart';
import '../services/print/printer_choices_store.dart';
import '../services/print/saved_labels_store.dart';
import '../services/spec_codec.dart';
import '../widgets/confirm_dialog.dart';
import '../widgets/print/saved_labels_sheet.dart';
import '../widgets/small_spinner.dart';
import '../widgets/snack.dart';

/// Compose a label — text lines, a date, a QR code, or a photo — and print it
/// on a label printer, with a preview of exactly the dots that will burn.
///
/// Printer-agnostic: the [target] says how wide the head is and how to send
/// the job, so the same screen serves a Brother QL on the network and a BLE
/// thermal printer.
class PrintLabelScreen extends ConsumerStatefulWidget {
  final LabelPrintTarget target;

  /// Prefilled content (a device's asset label); a blank one-line label when
  /// null.
  final LabelContent? initial;

  /// A photo to start in photo mode with (one shared into the app).
  final Uint8List? initialPhoto;

  const PrintLabelScreen({
    super.key,
    required this.target,
    this.initial,
    this.initialPhoto,
  });

  @override
  ConsumerState<PrintLabelScreen> createState() => _PrintLabelScreenState();
}

/// The preview's mono raster and the image drawn from it.
class _Preview {
  final Uint8List rgb;
  final int width;
  final int height;
  final ui.Image image;
  const _Preview(this.rgb, this.width, this.height, this.image);
}

/// The lengths of die-cut label sold most for these printers.
const _lengthPresets = [30.0, 40.0, 50.0];
const _minLengthMm = 5.0;

/// The length list's way to a length that is not in it.
const _otherLength = -1.0;

/// What the label is made of.
enum _Mode { text, photo }

class _PrintLabelScreenState extends ConsumerState<PrintLabelScreen> {
  _Mode _mode = _Mode.text;
  Uint8List? _photo;
  PrintDither _dither = PrintDither.floydSteinberg;

  /// The luma a photo pixel must reach to stay white: the brightness knob.
  double _photoThreshold = 128;

  late LabelContent _content;
  late final List<TextEditingController> _lines;
  late final TextEditingController _qr;
  bool _withDate = false;
  int _copies = 1;
  bool _cutEach = true;

  /// How this printer is set; kept for the next label.
  late PrinterChoices _choices;

  /// The label's length, typed; null while it is picked from the list.
  TextEditingController? _length;
  String? _lengthError;

  _Preview? _preview;
  bool _rendering = false;
  bool _printing = false;

  /// Stops the print under way, where the printer has a way to stop.
  StopSignal? _cancel;
  String? _error;

  Timer? _debounce;

  /// An edit has scheduled a render that has not started: the preview on
  /// screen is the label before that edit, so it must not be printed.
  bool _renderPending = false;

  /// Bumped per render so a slow render cannot overwrite a newer one.
  int _renderEpoch = 0;

  @override
  void initState() {
    super.initState();
    _choices = ref.read(printerChoicesStoreProvider).get(widget.target.id);
    final length = _choices.lengthMm;
    if (length != null && !_lengthPresets.contains(length)) _typeLength();
    final geometry = widget.target.geometry;
    // Narrow heads read along the tape: across 12 mm a line fits a word.
    final narrow = geometry.widthDots * 25.4 / geometry.dpi < 25;
    final initial = widget.initial ?? LabelContent(alongTape: narrow);
    _content = initial;
    _lines = [
      for (final line in initial.lines.isEmpty ? [''] : initial.lines)
        TextEditingController(text: line),
    ];
    _qr = TextEditingController(text: initial.qrData ?? '');
    _withDate = initial.dateLine != null;
    if (widget.initialPhoto != null) {
      _mode = _Mode.photo;
      _photo = widget.initialPhoto;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _scheduleRender());
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _renderWatchdog?.cancel();
    for (final c in _lines) {
      c.dispose();
    }
    _qr.dispose();
    _length?.dispose();
    _preview?.image.dispose();
    super.dispose();
  }

  void _update(LabelContent Function(LabelContent) change) {
    setState(() => _content = change(_content));
    _scheduleRender();
  }

  void _choose(PrinterChoices choices) {
    setState(() => _choices = choices);
    unawaited(
      ref.read(printerChoicesStoreProvider).set(widget.target.id, choices),
    );
  }

  /// The canvas to draw on: the printer's, at the length its labels are.
  LabelGeometry get _geometry {
    final geometry = widget.target.geometry;
    final mm = widget.target.lengthLabel == null ? null : _choices.lengthMm;
    if (mm == null) return geometry;
    return geometry.withLength(
      (mm * geometry.dpi / 25.4).round().clamp(1, labelFeedLimit(geometry)),
    );
  }

  /// The longest label there is, in whole millimetres.
  double get _maxLengthMm {
    final geometry = widget.target.geometry;
    return (labelFeedLimit(geometry) * 25.4 / geometry.dpi).floorToDouble();
  }

  void _typeLength() => _length ??= TextEditingController(
    text: formatMm(_choices.lengthMm ?? _lengthPresets.first),
  );

  void _setLength(double? mm) {
    _lengthError = null;
    _choose(_choices.copyWith(lengthMm: () => mm));
    _scheduleRender();
  }

  /// As it is typed, not on leaving the field: Print must not be there for
  /// the length before this one.
  void _lengthTyped(String text) {
    final mm = double.tryParse(normalizeDecimalInput(text));
    if (mm != null && mm >= _minLengthMm && mm <= _maxLengthMm) {
      _setLength(mm);
    } else {
      setState(
        () => _lengthError =
            '${formatMm(_minLengthMm)} to ${formatMm(_maxLengthMm)} mm',
      );
    }
  }

  List<Widget> _lengthControls(String label) {
    final typed = _length;
    return [
      const SizedBox(height: 12),
      DropdownButtonFormField<double>(
        initialValue: typed != null ? _otherLength : _choices.lengthMm ?? 0,
        isExpanded: true,
        decoration: InputDecoration(
          labelText: label,
          border: const OutlineInputBorder(),
        ),
        items: [
          const DropdownMenuItem(
            value: 0,
            child: Text('Automatic, to fit what is on it'),
          ),
          for (final mm in _lengthPresets)
            DropdownMenuItem(value: mm, child: Text('${formatMm(mm)} mm')),
          const DropdownMenuItem(
            value: _otherLength,
            child: Text('Another length'),
          ),
        ],
        onChanged: (picked) {
          if (picked == _otherLength) {
            _typeLength();
            _lengthTyped(_length!.text);
          } else {
            _length?.dispose();
            _length = null;
            _setLength(picked == 0 ? null : picked);
          }
        },
      ),
      if (typed != null) ...[
        const SizedBox(height: 12),
        TextField(
          key: const ValueKey('label-length'),
          controller: typed,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            labelText: 'Length',
            suffixText: 'mm',
            errorText: _lengthError,
            border: const OutlineInputBorder(),
          ),
          onChanged: _lengthTyped,
        ),
      ],
    ];
  }

  void _syncText() {
    final date = _withDate
        ? MaterialLocalizations.of(context).formatMediumDate(DateTime.now())
        : null;
    _update(
      (c) => c.copyWith(
        lines: [for (final l in _lines) l.text],
        qrData: () => _qr.text.trim().isEmpty ? null : _qr.text,
        dateLine: () => date,
      ),
    );
  }

  Future<void> _openSavedLabels() async {
    final current = _mode == _Mode.text && !_content.isEmpty
        ? SavedLabel.of(_content, withDate: _withDate)
        : null;
    final picked = await showSavedLabels(context, current: current);
    if (picked == null || !mounted) return;
    if (current != null &&
        !current.sameAs(picked) &&
        !ref.read(savedLabelsProvider).any(current.sameAs)) {
      final replace = await confirmAction(
        context,
        title: 'Replace this label?',
        message: 'What is on it now has not been saved.',
        confirmLabel: 'Replace',
      );
      if (!replace || !mounted) return;
    }
    final content = picked.content;
    setState(() {
      _mode = _Mode.text;
      for (final line in _lines) {
        line.dispose();
      }
      _lines
        ..clear()
        ..addAll([
          for (final line in content.lines.isEmpty ? [''] : content.lines)
            TextEditingController(text: line),
        ]);
      _qr.text = content.qrData ?? '';
      _withDate = picked.withDate;
      _content = content;
    });
    // Dates it today.
    _syncText();
  }

  void _scheduleRender() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 150), _render);
    if (mounted && !_renderPending) setState(() => _renderPending = true);
  }

  /// How long a preview render may take before the screen gives up on it.
  /// A label is a few hundred kilobytes; ten seconds is a hang, not a slow
  /// phone.
  static const _renderTimeout = Duration(seconds: 10);

  /// Fires when a render has not come back. The draw goes through the GPU
  /// and the engine owes nobody a completion: a render that never returned
  /// left Print disabled behind a spinner for good, with nothing to say why.
  /// A timer the state owns, not `Future.timeout`, so dispose can cancel it.
  Timer? _renderWatchdog;

  Future<void> _render() async {
    final epoch = ++_renderEpoch;
    final codec = ref.read(specCodecProvider);
    _renderWatchdog?.cancel();
    _renderWatchdog = Timer(_renderTimeout, () {
      if (!mounted || epoch != _renderEpoch) return;
      Log.spec.warning('label render did not finish in $_renderTimeout');
      // Abandon it: a late completion sees a newer epoch and is dropped.
      _renderEpoch++;
      setState(() {
        _rendering = false;
        _preview?.image.dispose();
        _preview = null;
        _error = 'Could not draw the label.';
      });
    });
    setState(() {
      _rendering = true;
      _renderPending = false;
    });
    try {
      final photo = _photo;
      final isPhoto = _mode == _Mode.photo && photo != null;
      final label = await (isPhoto
          ? renderPhoto(photo, _geometry, alongTape: _content.alongTape)
          : renderLabel(_content, _geometry));
      final rgb = await codec.prepareMonoRaster(
        rgba: label.rgba,
        width: label.width,
        height: label.height,
        // Text wants a hard edge; a photo wants its tones as dot density.
        dither: isPhoto ? _dither : PrintDither.threshold,
        threshold: isPhoto ? _photoThreshold.round() : 160,
      );
      final image = await _imageFromRgb(rgb, label.width, label.height);
      if (!mounted || epoch != _renderEpoch) {
        image.dispose();
        return;
      }
      _renderWatchdog?.cancel();
      setState(() {
        _preview?.image.dispose();
        _preview = _Preview(rgb, label.width, label.height, image);
        _rendering = false;
        _error = null;
      });
    } on Object catch (e) {
      Log.spec.warning('label render failed', error: e);
      if (!mounted || epoch != _renderEpoch) return;
      _renderWatchdog?.cancel();
      setState(() {
        _rendering = false;
        // The old preview is not what the screen now describes; printing it
        // would send the label before the one that failed.
        _preview?.image.dispose();
        _preview = null;
        _error = e is QrLabelTooSmallException
            ? e.message
            : _mode == _Mode.photo
            ? 'Could not read that photo.'
            : 'Could not draw the label.';
      });
    }
  }

  Future<void> _print() async {
    final preview = _preview;
    // _printing too: the button is disabled only once the frame rebuilds,
    // and a second tap before that is a second label.
    if (preview == null || !_ready || _printing) return;
    final target = widget.target;
    final copies = _copies;
    setState(() {
      _printing = true;
      _cancel = target.stopsMidCopy || (target.stopsBetweenCopies && copies > 1)
          ? StopSignal()
          : null;
      _error = null;
    });
    final messenger = ScaffoldMessenger.of(context);
    final outcome = await target.printMono(
      preview.rgb,
      preview.width,
      preview.height,
      copies: copies,
      cancel: _cancel,
      options: PrintJobOptions(
        density: _offered(target.densityChoice, _choices.density),
        paperType: _offered(target.paperTypeChoice, _choices.paperType),
        cutEach: _cutEach,
      ),
    );
    if (!mounted) return;
    setState(() => _printing = false);
    switch (outcome) {
      case PrintOk():
        messenger.showSnackBar(
          SnackBar(
            content: Text(copies == 1 ? 'Label sent.' : '$copies labels sent.'),
          ),
        );
      case PrintCancelled(copies: final printed):
        messenger.say(
          copies == 1 ? 'Stopped.' : 'Stopped after $printed of $copies.',
        );
      case PrintFailed(:final reason):
        setState(() => _error = reason);
    }
  }

  /// The label at its true size on a page, through the system print dialog
  /// — for sticker sheets on an office printer.
  Future<void> _printOnPaper() async {
    final preview = _preview;
    if (preview == null || !_ready) return;
    try {
      await ref
          .read(osPrintServiceProvider)
          .printDocument(
            name: 'Label',
            build: (format) => labelImagePdf(
              format: format,
              rgb: preview.rgb,
              width: preview.width,
              height: preview.height,
              dpi: widget.target.geometry.dpi,
            ),
          );
    } on Object catch (e) {
      Log.spec.warning('printing the label on paper failed', error: e);
      if (mounted) setState(() => _error = 'Could not open the print dialog.');
    }
  }

  /// The preview is the label the controls describe, and it can be printed.
  bool get _ready =>
      _preview != null &&
      _hasContent &&
      !_rendering &&
      !_renderPending &&
      _lengthError == null;

  bool get _hasContent =>
      _mode == _Mode.photo ? _photo != null : !_content.isEmpty;

  Future<void> _pickPhoto(Future<Uint8List?> Function() pick) async {
    try {
      var bytes = await pick();
      if (bytes == null || !mounted) return;
      if (isPdf(bytes)) {
        // A document's first page, at the printer's own resolution.
        final pages = await ref
            .read(osPrintServiceProvider)
            .rasterizePdf(bytes, dpi: widget.target.geometry.dpi);
        if (pages.isEmpty || !mounted) return;
        bytes = pages.first;
      }
      setState(() => _photo = bytes);
      _scheduleRender();
    } on Object catch (e) {
      Log.spec.warning('photo pick failed', error: e);
      if (mounted) setState(() => _error = 'Could not open that photo.');
    }
  }

  List<Widget> _photoControls(TextTheme text) {
    final source = ref.read(photoSourceProvider);
    return [
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          OutlinedButton.icon(
            onPressed: () =>
                unawaited(_pickPhoto(() => source.pick(camera: false))),
            icon: const Icon(Icons.photo_library_outlined),
            label: const Text('Choose a photo'),
          ),
          if (source.canUseCamera)
            OutlinedButton.icon(
              onPressed: () =>
                  unawaited(_pickPhoto(() => source.pick(camera: true))),
              icon: const Icon(Icons.photo_camera_outlined),
              label: const Text('Take a photo'),
            ),
          OutlinedButton.icon(
            onPressed: () => unawaited(_pickPhoto(source.pickFile)),
            icon: const Icon(Icons.folder_open_outlined),
            label: const Text('Open a file'),
          ),
        ],
      ),
      const SizedBox(height: 16),
      Semantics(header: true, child: Text('Shading', style: text.titleSmall)),
      const SizedBox(height: 8),
      SegmentedButton<PrintDither>(
        segments: const [
          ButtonSegment(
            value: PrintDither.floydSteinberg,
            label: Text('Smooth'),
          ),
          ButtonSegment(value: PrintDither.atkinson, label: Text('Crisp')),
          ButtonSegment(value: PrintDither.threshold, label: Text('Solid')),
        ],
        selected: {_dither},
        onSelectionChanged: (s) {
          setState(() => _dither = s.first);
          _scheduleRender();
        },
      ),
      const SizedBox(height: 8),
      Row(
        children: [
          const Icon(Icons.brightness_low, size: 20),
          Expanded(
            child: Slider(
              value: _photoThreshold,
              min: 48,
              max: 208,
              label: 'Brightness',
              // Named and in the slider's own terms: the default read the
              // position as a bare percentage, with nothing saying of what.
              semanticFormatterCallback: (v) =>
                  'Photo brightness, ${((v - 48) / 160 * 100).round()} percent',
              onChanged: (v) => setState(() => _photoThreshold = v),
              onChangeEnd: (_) => _scheduleRender(),
            ),
          ),
          const Icon(Icons.brightness_high, size: 20),
        ],
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final geometry = widget.target.geometry;
    final qrTooLong = _qr.text.trim().isNotEmpty && !fitsInQr(_qr.text.trim());

    return Scaffold(
      appBar: AppBar(
        title: const Text('Print a label'),
        actions: [
          IconButton(
            tooltip: 'Saved labels',
            icon: const Icon(Icons.bookmarks_outlined),
            onPressed: () => unawaited(_openSavedLabels()),
          ),
          IconButton(
            tooltip: 'Print on a regular printer',
            icon: const Icon(Icons.local_printshop_outlined),
            onPressed: _ready ? () => unawaited(_printOnPaper()) : null,
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 40),
          children: [
            Text(
              [
                widget.target.name,
                if (geometry.mediaName != null) geometry.mediaName!,
              ].join(' · '),
              style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
            ),
            if (!geometry.hardwareTested) ...[
              const SizedBox(height: 8),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.science_outlined,
                    size: 18,
                    color: scheme.tertiary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Printing on this model follows community documentation '
                      "and hasn't been tried on one by this project yet. If a "
                      'label comes out wrong, the diagnostics log helps.',
                      style: text.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 12),
            _PreviewCard(preview: _preview, rendering: _rendering),
            const SizedBox(height: 16),
            SegmentedButton<_Mode>(
              segments: const [
                ButtonSegment(
                  value: _Mode.text,
                  label: Text('Text'),
                  icon: Icon(Icons.text_fields),
                ),
                ButtonSegment(
                  value: _Mode.photo,
                  label: Text('Photo'),
                  icon: Icon(Icons.image_outlined),
                ),
              ],
              selected: {_mode},
              onSelectionChanged: (s) {
                setState(() => _mode = s.first);
                _scheduleRender();
              },
            ),
            const SizedBox(height: 16),
            if (_mode == _Mode.photo) ..._photoControls(text),
            if (_mode == _Mode.text)
              for (var i = 0; i < _lines.length; i++)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: TextField(
                    key: ValueKey('label-line-$i'),
                    controller: _lines[i],
                    decoration: InputDecoration(
                      labelText: _lines.length == 1 ? 'Text' : 'Line ${i + 1}',
                      border: const OutlineInputBorder(),
                      suffixIcon: _lines.length > 1
                          ? IconButton(
                              tooltip: 'Remove line',
                              icon: const Icon(Icons.close),
                              onPressed: () {
                                setState(() => _lines.removeAt(i).dispose());
                                _syncText();
                              },
                            )
                          : null,
                    ),
                    onChanged: (_) => _syncText(),
                  ),
                ),
            if (_mode == _Mode.text && _lines.length < LabelContent.maxLines)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () =>
                      setState(() => _lines.add(TextEditingController())),
                  icon: const Icon(Icons.add),
                  label: const Text('Add a line'),
                ),
              ),
            if (_mode == _Mode.text) ...[
              const SizedBox(height: 8),
              SegmentedButton<LabelTextSize>(
                segments: const [
                  ButtonSegment(
                    value: LabelTextSize.small,
                    label: Text('Small'),
                  ),
                  ButtonSegment(
                    value: LabelTextSize.medium,
                    label: Text('Medium'),
                  ),
                  ButtonSegment(
                    value: LabelTextSize.large,
                    label: Text('Large'),
                  ),
                ],
                selected: {_content.size},
                onSelectionChanged: (s) =>
                    _update((c) => c.copyWith(size: s.first)),
              ),
              const SizedBox(height: 8),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text("Add today's date"),
                value: _withDate,
                onChanged: (v) {
                  _withDate = v;
                  _syncText();
                },
              ),
              const SizedBox(height: 8),
              TextField(
                key: const ValueKey('label-qr'),
                controller: _qr,
                decoration: InputDecoration(
                  labelText: 'QR code (optional)',
                  helperText: 'A link or any text',
                  errorText: qrTooLong ? 'Too long for a QR code' : null,
                  border: const OutlineInputBorder(),
                ),
                onChanged: (_) => _syncText(),
              ),
            ],
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(
                _mode == _Mode.photo
                    ? 'Photo along the tape'
                    : 'Text along the tape',
              ),
              subtitle: const Text('Rotate to run the length of the label'),
              value: _content.alongTape,
              onChanged: (v) => _update((c) => c.copyWith(alongTape: v)),
            ),
            if (widget.target.lengthLabel case final label?)
              ..._lengthControls(label),
            if (widget.target.densityChoice case final choice?)
              _ChoiceField(
                label: 'Darkness',
                choice: choice,
                value: _choices.density,
                onChanged: (v) => _choose(_choices.copyWith(density: v)),
              ),
            if (widget.target.paperTypeChoice case final choice?)
              _ChoiceField(
                label: 'Label stock',
                choice: choice,
                value: _choices.paperType,
                onChanged: (v) => _choose(_choices.copyWith(paperType: v)),
              ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(child: Text('Copies', style: text.bodyLarge)),
                IconButton(
                  tooltip: 'Fewer copies',
                  onPressed: _copies > 1
                      ? () => setState(() => _copies--)
                      : null,
                  icon: const Icon(Icons.remove),
                ),
                Text('$_copies', style: text.titleMedium),
                IconButton(
                  tooltip: 'More copies',
                  onPressed: _copies < 20
                      ? () => setState(() => _copies++)
                      : null,
                  icon: const Icon(Icons.add),
                ),
              ],
            ),
            if (widget.target.canChooseCut && _copies > 1)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Cut between labels'),
                subtitle: const Text('Off prints one strip, cut at the end'),
                value: _cutEach,
                onChanged: (v) => setState(() => _cutEach = v),
              ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(
                _error!,
                style: text.bodyMedium?.copyWith(color: scheme.error),
              ),
            ],
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: _ready && !_printing
                  ? () => unawaited(_print())
                  : null,
              icon: _printing
                  ? const SmallSpinner(size: 18)
                  : const Icon(Icons.print_outlined),
              label: Text(_printing ? 'Sending…' : 'Print'),
            ),
            if (_cancel case final cancel? when _printing) ...[
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: cancel.stopped ? null : () => setState(cancel.stop),
                icon: const Icon(Icons.stop_circle_outlined),
                label: Text(
                  !cancel.stopped
                      ? 'Cancel'
                      : widget.target.stopsMidCopy
                      ? 'Stopping…'
                      : 'Stops after this copy',
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// The values [choice] offers. They cross the FFI as BigInt.
List<int> _values(PrintChoiceDto? choice) => [
  for (final value in choice?.allowed ?? const <BigInt>[]) value.toInt(),
];

/// [value] when [choice] still offers it: a spec can change under a setting
/// remembered from it.
int? _offered(PrintChoiceDto? choice, int? value) =>
    _values(choice).contains(value) ? value : null;

/// One of a printer's settings, by the names its spec gives the values.
class _ChoiceField extends StatelessWidget {
  final String label;
  final PrintChoiceDto choice;
  final int? value;
  final ValueChanged<int> onChanged;

  const _ChoiceField({
    required this.label,
    required this.choice,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final values = _values(choice);
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: DropdownButtonFormField<int>(
        initialValue:
            _offered(choice, value) ?? _offered(choice, choice.defaultValue),
        isExpanded: true,
        decoration: InputDecoration(
          labelText: label,
          border: const OutlineInputBorder(),
        ),
        items: [
          for (var i = 0; i < values.length; i++)
            DropdownMenuItem(
              value: values[i],
              child: Text(
                i < choice.labels.length
                    ? capitalizeFirst(choice.labels[i])
                    : '${values[i]}',
              ),
            ),
        ],
        onChanged: (v) => v == null ? null : onChanged(v),
      ),
    );
  }
}

/// The label as it will print: black dots on white, at the head's aspect.
class _PreviewCard extends StatelessWidget {
  final _Preview? preview;
  final bool rendering;

  const _PreviewCard({required this.preview, required this.rendering});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final p = preview;
    return Container(
      constraints: const BoxConstraints(minHeight: 80, maxHeight: 320),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: scheme.outlineVariant),
      ),
      alignment: Alignment.center,
      child: p == null
          ? (rendering
                ? const CircularProgressIndicator(strokeWidth: 2)
                : const SizedBox.shrink())
          : Semantics(
              label: 'Label preview',
              image: true,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  boxShadow: [
                    BoxShadow(
                      color: scheme.shadow.withAlpha(40),
                      blurRadius: 4,
                    ),
                  ],
                ),
                child: RawImage(
                  image: p.image,
                  fit: BoxFit.contain,
                  // Nearest-neighbour: the preview is dots, not a photo.
                  filterQuality: FilterQuality.none,
                ),
              ),
            ),
    );
  }
}

/// RGB888 to a drawable image.
Future<ui.Image> _imageFromRgb(Uint8List rgb, int width, int height) {
  final completer = Completer<ui.Image>();
  ui.decodeImageFromPixels(
    rgbToRgba(rgb, width, height),
    width,
    height,
    ui.PixelFormat.rgba8888,
    completer.complete,
  );
  return completer.future;
}
