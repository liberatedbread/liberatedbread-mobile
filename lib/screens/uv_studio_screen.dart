// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/error_text.dart';
import '../models/uv_printer.dart';
import '../providers/file_share_provider.dart';
import '../providers/uv_printer_provider.dart';
import '../services/print/os_print_service.dart';
import '../services/print/photo_source.dart';
import '../services/share_in_service.dart' show SharedFile;
import '../services/uv/uv_art_engine.dart';
import '../services/uv/uv_export_service.dart';
import '../services/uv/uv_image_import.dart';
import '../services/uv/uv_layout.dart';
import '../services/uv/uv_previews.dart';
import '../services/uv/uv_printer_controller.dart';
import '../widgets/confirm_dialog.dart';
import '../widgets/uv/mm_field.dart';
import '../widgets/uv/uv_bed_view.dart';
import '../widgets/uv/uv_item_controls.dart';
import '../widgets/uv/uv_printer_status_builder.dart';
import 'uv_printer_screen.dart';

/// Lay images out on a UV printer's bed, give them a relief, and print them
/// or save the files that do.
///
/// The same screen for every printer: the bed and the tallest relief come
/// from its profile, and printing is offered when the app can drive it.
class UvStudioScreen extends ConsumerStatefulWidget {
  /// An image or PDF to start with.
  final SharedFile? file;

  const UvStudioScreen({super.key, this.file});

  @override
  ConsumerState<UvStudioScreen> createState() => _UvStudioScreenState();
}

class _UvStudioScreenState extends ConsumerState<UvStudioScreen> {
  final _layout = UvLayoutModel(builtInUvPrinters.first);
  late final _previews = UvPreviews(_layout);

  /// The save button, where an iPad points its share sheet.
  final _saveKey = GlobalKey();

  static const _resolutions = [300, 720];
  int _dpi = _resolutions.first;

  /// What the app is in the middle of, for the person waiting on it.
  String? _busy;
  String? _error;

  /// What to do with the files last saved.
  String? _saved;
  int _imported = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_start());
  }

  Future<void> _start() async {
    final choice = await ref.read(uvPrinterChoiceProvider.future);
    if (!mounted) return;
    final profiles = _profiles(choice);
    final printer = profiles.firstWhere(
      (p) => p.id == choice.printerId,
      orElse: () => profiles.first,
    );
    _layout.setPrinter(printer, printer.bed(choice.bedId));
    if (widget.file case final file?) {
      await _import(() async => file.bytes, name: file.name);
    }
  }

  @override
  void dispose() {
    _previews.dispose();
    _layout.dispose();
    super.dispose();
  }

  List<UvPrinterProfile> _profiles(UvPrinterChoice choice) =>
      uvPrinterProfiles(ref.read(uvPrintersProvider), choice.other);

  /// Do [work] with [doing] on screen, and [fallback] if it goes wrong.
  Future<void> _while(
    String doing,
    Future<void> Function() work, {
    required String fallback,
  }) async {
    if (_busy != null) return;
    setState(() {
      _busy = doing;
      _error = null;
      _saved = null;
    });
    try {
      await work();
    } on Object catch (e) {
      final message = friendlyErrorText(
        e,
        context: 'UV studio',
        fallback: fallback,
      );
      if (mounted) setState(() => _error = message);
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  /// Ask where a picture should come from. Null when nothing was chosen.
  Future<Future<Uint8List?> Function()?> _askSource(String title) {
    final photos = ref.read(photoSourceProvider);
    // As many pixels as an artwork keeps, at the shape a camera takes.
    Future<Uint8List?> photo({required bool camera}) =>
        photos.pick(camera: camera, maxSide: 5700);
    return showModalBottomSheet<Future<Uint8List?> Function()>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text(
                title,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            for (final (icon, label, pick) in [
              (
                Icons.photo_library_outlined,
                'Choose a photo',
                () => photo(camera: false),
              ),
              if (photos.canUseCamera)
                (
                  Icons.photo_camera_outlined,
                  'Take a photo',
                  () => photo(camera: true),
                ),
              (Icons.folder_open_outlined, 'Open a file', photos.pickFile),
            ])
              ListTile(
                leading: Icon(icon),
                title: Text(label),
                onTap: () => Navigator.pop(context, pick),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _addArtwork() async {
    final pick = await _askSource('Add artwork');
    if (pick != null && mounted) await _import(pick);
  }

  Future<void> _import(Future<Uint8List?> Function() pick, {String? name}) =>
      _while(
        'Opening the image…',
        fallback: 'Could not open that image.',
        () async {
          final bytes = await pick();
          if (bytes == null) return;
          final pixels = await decodeUvImage(
            bytes,
            pdf: ref.read(osPrintServiceProvider),
          );
          final art = await ref.read(uvArtEngineProvider).load(pixels);
          if (!mounted) return art.dispose();
          _layout.add(
            art,
            name: name ?? 'Artwork ${++_imported}',
            pixelWidth: pixels.width,
            pixelHeight: pixels.height,
          );
        },
      );

  Future<void> _importHeightMap(UvLayoutItem item) async {
    final pick = await _askSource('Choose a height map: white is tallest');
    if (pick == null || !mounted) return;
    await _while(
      'Opening the height map…',
      fallback: 'Could not open that height map.',
      () async {
        final bytes = await pick();
        if (bytes == null) return;
        final pixels = await decodeUvImage(
          bytes,
          pdf: ref.read(osPrintServiceProvider),
          maxPixels: uvHeightMapMaxPixels,
        );
        final art = await item.art.withHeightMap(pixels);
        if (!mounted) return art.dispose();
        _layout.useHeightMap(item.id, art);
      },
    );
  }

  void _setPrinter(UvPrinterProfile printer, UvBed bed) {
    if (!_layout.setPrinter(printer, bed)) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Relief lowered to ${formatMm(printer.maxReliefMm)} mm, the most '
          'this printer can build.',
        ),
      ),
    );
  }

  void _choosePrinter(UvPrinterProfile printer, UvBed bed) {
    _setPrinter(printer, bed);
    unawaited(ref.read(uvPrinterChoiceProvider.notifier).choose(printer, bed));
  }

  void _describePrinter(UvCustomPrinter other) {
    final printer = other.profile;
    _setPrinter(printer, printer.beds.first);
    unawaited(ref.read(uvPrinterChoiceProvider.notifier).setOther(other));
  }

  Future<UvPrintJob> _render() =>
      renderUvJob(ref.read(uvArtEngineProvider), _layout, dpi: _dpi);

  static const _renderFailed =
      'Could not make the print files. A lower resolution takes less memory.';

  Future<void> _save() => _while(
    'Making the print files…',
    fallback: _renderFailed,
    () async {
      final job = await _render();
      final files = await ref.read(uvExportServiceProvider).save(job);
      if (!mounted) return;
      final shares = ref.read(hasShareSheetProvider);
      if (shares) {
        await ref.read(filesShareProvider)(
          files,
          origin: shareOriginOf(_saveKey.currentContext ?? context),
        );
        if (!mounted) return;
      }
      setState(
        () => _saved = [
          if (!shares) 'Saved ${files.map((f) => f.file.path).join(' and ')}.',
          'The artwork is ${formatMm(job.widthMm)} × '
              '${formatMm(job.heightMm)} mm, ${formatMm(job.xMm)} mm from the '
              'left of the bed and ${formatMm(job.yMm)} mm from the top.',
          if (job.heightMapPng != null)
            "In the printer's own software, use the height map with a full "
                'height of ${formatMm(job.reliefMm)} mm.',
        ].join('\n'),
      );
    },
  );

  Future<void> _print(UvPrinterController printer) async {
    final agreed = await confirmAction(
      context,
      title: 'Print on ${printer.name}?',
      message:
          'It starts at once. Check that what you are printing on lies where '
          'the layout has it, and that nothing else is on the bed.',
      confirmLabel: 'Print',
    );
    if (!agreed || !mounted) return;
    await _while(
      'Getting the print ready…',
      fallback: 'Could not print this.',
      () async {
        final job = await _render();
        // Left while it was being made: that is a no.
        if (!mounted) return;
        await printer.print(job);
        if (mounted) _openControls(printer);
      },
    );
  }

  void _openControls(UvPrinterController printer) => unawaited(
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => UvPrinterScreen(printer: printer),
      ),
    ),
  );

  Future<void> _leave() async {
    final leave = await confirmAction(
      context,
      title: 'Leave this layout?',
      message: 'The layout is not saved, and will be gone.',
      confirmLabel: 'Leave',
    );
    if (leave && mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final choice =
        ref.watch(uvPrinterChoiceProvider).valueOrNull ??
        const UvPrinterChoice();
    final printers = ref.watch(uvPrintersProvider);
    return ListenableBuilder(
      listenable: Listenable.merge([_layout, _previews]),
      builder: (context, _) {
        final driver = printers
            .where((p) => p.profile.id == _layout.printer.id)
            .firstOrNull;
        return PopScope(
          canPop: _layout.items.isEmpty,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) unawaited(_leave());
          },
          child: Scaffold(
            appBar: AppBar(
              title: const Text('UV print studio'),
              actions: [
                if (driver != null)
                  IconButton(
                    icon: const Icon(Icons.tune),
                    tooltip: 'Printer controls',
                    onPressed: () => _openControls(driver),
                  ),
              ],
            ),
            body: SafeArea(
              child: LayoutBuilder(
                builder: (context, size) {
                  final bed = Padding(
                    padding: const EdgeInsets.all(12),
                    child: UvBedView(layout: _layout, previews: _previews),
                  );
                  final controls = _controls(context, choice, driver);
                  return size.maxWidth > size.maxHeight
                      ? Row(
                          children: [
                            Expanded(child: bed),
                            Expanded(child: controls),
                          ],
                        )
                      : Column(
                          children: [
                            Expanded(flex: 4, child: bed),
                            Expanded(flex: 5, child: controls),
                          ],
                        );
                },
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _controls(
    BuildContext context,
    UvPrinterChoice choice,
    UvPrinterController? driver,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final item = _layout.selected;
    final busy = _busy;
    return Column(
      children: [
        // These stay put while the list scrolls: the view switch is for
        // watching the relief while its sliders are moved.
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
          child: _toolbar(busy: busy != null),
        ),
        if (busy != null) ...[
          const LinearProgressIndicator(),
          Padding(
            padding: const EdgeInsets.all(8),
            child: Semantics(liveRegion: true, child: Text(busy)),
          ),
        ],
        if (_error case final error?)
          Padding(
            padding: const EdgeInsets.all(8),
            child: Text(error, style: TextStyle(color: scheme.error)),
          ),
        Expanded(
          child: ListView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
            children: [
              if (item != null) ...[
                // Keyed by artwork: a half-typed width is not another's.
                UvPlacementControls(
                  key: ValueKey(('placement', item.id)),
                  layout: _layout,
                  item: item,
                ),
                const Divider(height: 32),
                UvReliefControls(
                  key: ValueKey(('relief', item.id)),
                  layout: _layout,
                  item: item,
                  picture: _previews[item.id],
                  onImportHeightMap: () => unawaited(_importHeightMap(item)),
                ),
              ] else if (_layout.items.isNotEmpty)
                const Text('Tap an artwork to size it or give it relief.')
              else
                const Text(
                  'Add an image to place it on the bed, size it and give it '
                  'relief.',
                ),
              const Divider(height: 32),
              ..._printerControls(context, choice),
              const Divider(height: 32),
              ..._output(context, driver),
            ],
          ),
        ),
      ],
    );
  }

  Widget _toolbar({required bool busy}) => Align(
    alignment: AlignmentDirectional.centerStart,
    child: Wrap(
      spacing: 12,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        FilledButton.tonalIcon(
          onPressed: busy ? null : () => unawaited(_addArtwork()),
          icon: const Icon(Icons.add_photo_alternate_outlined),
          label: const Text('Add artwork'),
        ),
        if (_layout.items.isNotEmpty)
          SegmentedButton<UvView>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: UvView.colour, label: Text('Colour')),
              ButtonSegment(value: UvView.height, label: Text('Height')),
              ButtonSegment(value: UvView.lit, label: Text('Lit')),
            ],
            selected: {_previews.view},
            onSelectionChanged: (view) => _previews.view = view.first,
          ),
      ],
    ),
  );

  List<Widget> _printerControls(BuildContext context, UvPrinterChoice choice) {
    final text = Theme.of(context).textTheme;
    final printer = _layout.printer;
    final profiles = _profiles(choice);
    final other = choice.other;
    return [
      Semantics(header: true, child: Text('Printer', style: text.titleSmall)),
      DropdownButton<String>(
        isExpanded: true,
        value: printer.id,
        items: [
          for (final profile in profiles)
            DropdownMenuItem(value: profile.id, child: Text(profile.name)),
        ],
        onChanged: (id) {
          final chosen = profiles.firstWhere((p) => p.id == id);
          _choosePrinter(chosen, chosen.beds.first);
        },
      ),
      if (printer.beds.length > 1)
        Wrap(
          spacing: 8,
          children: [
            for (final bed in printer.beds)
              ChoiceChip(
                label: Text(bed.name),
                selected: bed.id == _layout.bed.id,
                onSelected: (_) => _choosePrinter(printer, bed),
              ),
          ],
        ),
      if (printer.id == otherUvPrinterId) ...[
        const SizedBox(height: 8),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final (label, value, min, max, change) in [
              (
                'Bed width',
                other.widthMm,
                UvCustomPrinter.minBedMm,
                UvCustomPrinter.maxBedMm,
                (double mm) => other.copyWith(widthMm: mm),
              ),
              (
                'Bed height',
                other.heightMm,
                UvCustomPrinter.minBedMm,
                UvCustomPrinter.maxBedMm,
                (double mm) => other.copyWith(heightMm: mm),
              ),
              (
                'Tallest relief',
                other.maxReliefMm,
                UvCustomPrinter.minRelief,
                UvCustomPrinter.maxRelief,
                (double mm) => other.copyWith(maxReliefMm: mm),
              ),
            ])
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: MmField(
                    key: ValueKey(label),
                    label: label,
                    value: value,
                    min: min,
                    max: max,
                    onChanged: (mm) => _describePrinter(change(mm)),
                  ),
                ),
              ),
          ],
        ),
      ] else
        Text(
          'The bed is ${formatMm(_layout.bed.widthMm)} × '
          '${formatMm(_layout.bed.heightMm)} mm, and relief goes up to '
          '${formatMm(printer.maxReliefMm)} mm.',
          style: text.bodySmall,
        ),
    ];
  }

  List<Widget> _output(BuildContext context, UvPrinterController? driver) {
    final text = Theme.of(context).textTheme;
    final ready = _busy == null && _layout.items.isNotEmpty;
    return [
      Semantics(header: true, child: Text('Print', style: text.titleSmall)),
      const SizedBox(height: 8),
      Wrap(
        spacing: 8,
        children: [
          for (final dpi in _resolutions)
            ChoiceChip(
              label: Text('$dpi dpi'),
              selected: dpi == _dpi,
              onSelected: (_) => setState(() => _dpi = dpi),
            ),
        ],
      ),
      const SizedBox(height: 8),
      if (driver != null && driver.canPrint)
        UvPrinterStatusBuilder(
          printer: driver,
          builder: (context, status) {
            final blocker = status.printBlocker;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                FilledButton.icon(
                  onPressed: ready && blocker == null
                      ? () => unawaited(_print(driver))
                      : null,
                  icon: const Icon(Icons.print_outlined),
                  label: Text('Print on ${driver.name}'),
                ),
                if (blocker != null) Text(blocker, style: text.bodySmall),
              ],
            );
          },
        )
      else
        Text(
          'This app cannot drive this printer yet. Save the files and print '
          "them from the printer's own software.",
          style: text.bodySmall,
        ),
      const SizedBox(height: 8),
      Align(
        alignment: AlignmentDirectional.centerStart,
        child: OutlinedButton.icon(
          key: _saveKey,
          onPressed: ready ? () => unawaited(_save()) : null,
          icon: const Icon(Icons.save_alt),
          label: const Text('Save print files'),
        ),
      ),
      if (_saved case final saved?)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: SelectableText(saved, style: text.bodySmall),
        ),
    ];
  }
}
