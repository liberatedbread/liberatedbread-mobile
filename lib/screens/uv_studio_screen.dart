// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/error_text.dart';
import '../core/value_format.dart';
import '../models/uv_printer.dart';
import '../providers/file_share_provider.dart';
import '../providers/uv_printer_provider.dart';
import '../services/plan_export_service.dart' show ExportedFile;
import '../services/print/os_print_service.dart';
import '../services/print/photo_source.dart';
import '../services/share_in_service.dart' show SharedFile;
import '../services/uv/uv_art_engine.dart';
import '../services/uv/uv_image_import.dart';
import '../services/uv/uv_job.dart';
import '../services/uv/uv_layout.dart';
import '../services/uv/uv_previews.dart';
import '../services/uv/uv_printer_controller.dart';
import '../widgets/ad_banner_bar.dart';
import '../widgets/announce.dart';
import '../widgets/confirm_dialog.dart';
import '../widgets/device_list_tile.dart' show SectionHeader;
import '../widgets/uv/mm_field.dart';
import '../widgets/uv/uv_bed_view.dart';
import '../widgets/uv/uv_choices.dart';
import '../widgets/uv/uv_item_controls.dart';
import 'uv_pattern_screen.dart';
import 'uv_printer_screen.dart';

/// Lay images out on a UV printer's bed, give them a relief, and print them
/// or save the files that do.
///
/// The same screen for every printer: what it offers comes from the
/// [UvPrinterController]. It is for when [uvPrintersProvider] has one.
class UvStudioScreen extends ConsumerStatefulWidget {
  /// An image or PDF to start with.
  final SharedFile? file;

  const UvStudioScreen({super.key, this.file});

  @override
  ConsumerState<UvStudioScreen> createState() => _UvStudioScreenState();
}

class _UvStudioScreenState extends ConsumerState<UvStudioScreen> {
  late UvPrinterController _printer = ref.read(uvPrintersProvider).first;
  late final _layout = UvLayoutModel(_printer.profile);
  late final _previews = UvPreviews(_layout);

  /// The save button, where an iPad points its share sheet.
  final _saveKey = GlobalKey();

  // How to print it, as far as the printer leaves that open.
  late int _dpi = _printer.profile.resolutions.first;
  late UvLayers? _layers = _printer.profile.layers.firstOrNull;
  final Set<UvOption> _options = {};
  double? _surfaceMm;

  /// What the app is in the middle of, for the person waiting on it.
  String? _busy;
  String? _error;

  /// What to do with the files last saved.
  String? _saved;
  int _imported = 0;

  @override
  void initState() {
    super.initState();
    if (widget.file case final file?) {
      unawaited(_addArtwork(() async => file.bytes, name: file.name));
    }
  }

  @override
  void dispose() {
    _previews.dispose();
    _layout.dispose();
    super.dispose();
  }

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
      if (mounted) {
        setState(() => _error = message);
        sayFailure(context, message);
      }
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  /// Ask where a picture should come from. Null when nothing was chosen.
  Future<Future<Uint8List?> Function()?> _askSource(String title) {
    final photos = ref.read(photoSourceProvider);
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
                () => photos.pick(camera: false, maxSide: null),
              ),
              if (photos.canUseCamera)
                (
                  Icons.photo_camera_outlined,
                  'Take a photo',
                  () => photos.pick(camera: true, maxSide: null),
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

  /// Read what [pick] gives, [load] it into the engine and [use] it.
  Future<void> _open(
    Future<Uint8List?> Function()? pick, {
    required int maxPixels,
    required Future<UvArtwork> Function(UvPixels pixels) load,
    required void Function(UvArtwork art, UvPixels pixels) use,
  }) async {
    if (pick == null || !mounted) return;
    await _while(
      'Opening the image…',
      fallback: 'Could not open that image.',
      () async {
        final bytes = await pick();
        if (bytes == null) return;
        final pixels = await decodeUvImage(
          bytes,
          pdf: ref.read(osPrintServiceProvider),
          maxPixels: maxPixels,
        );
        final art = await load(pixels);
        if (!mounted) return art.dispose();
        use(art, pixels);
      },
    );
  }

  Future<void> _addArtwork(
    Future<Uint8List?> Function()? pick, {
    String? name,
  }) => _open(
    pick,
    maxPixels: uvArtworkMaxPixels,
    load: ref.read(uvArtEngineProvider).load,
    use: (art, pixels) => _layout.add(
      art,
      name: name ?? 'Artwork ${++_imported}',
      pixelWidth: pixels.width,
      pixelHeight: pixels.height,
    ),
  );

  Future<void> _addHeightMap(UvLayoutItem item) async => _open(
    await _askSource('Choose a height map: white is tallest'),
    maxPixels: uvHeightMapMaxPixels,
    load: (map) => item.art.withHeightMap(
      width: map.width,
      height: map.height,
      rgba: map.rgba,
    ),
    use: (art, _) => _layout.useHeightMap(item.id, art),
  );

  void _setBed(UvPrinterController printer, UvBed bed) {
    final profile = printer.profile;
    if (!identical(printer, _printer)) {
      setState(() {
        _printer = printer;
        _dpi = profile.resolutions.first;
        _layers = profile.layers.firstOrNull;
        _options.clear();
        _surfaceMm = null;
      });
    }
    if (!_layout.setPrinter(profile, bed)) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Relief lowered to ${formatMm(profile.maxReliefMm)} mm, the most '
          'this printer can build.',
        ),
      ),
    );
  }

  /// [option] can be used: nothing has to be calibrated for it first.
  bool _usable(UvOption option) => _printer.calibrationFor(option) == null;

  Future<UvPrintJob> _render({required bool keep}) async => renderUvJob(
    ref.read(uvArtEngineProvider),
    _layout,
    dpi: _dpi,
    folder: await ref.read(uvFolderProvider)(uvJobName(_layout), keep: keep),
    layers: _layers,
    options: _options.where(_usable).toSet(),
    surfaceMm: _surfaceMm,
  );

  static const _renderFailed =
      'Could not make the print files. A lower resolution takes less memory.';

  Future<void> _save() => _while(
    'Making the print files…',
    fallback: _renderFailed,
    () async {
      final shares = ref.read(hasShareSheetProvider);
      final job = await _render(keep: !shares);
      final files = [job.colours, ?job.heights];
      if (!mounted) return;
      if (shares) {
        await ref.read(fileShareProvider)([
          for (final file in files)
            ExportedFile(file: file, displayName: file.uri.pathSegments.last),
        ], origin: shareOriginOf(_saveKey.currentContext ?? context));
        if (!mounted) return;
      }
      setState(
        () => _saved = [
          if (!shares) 'Saved ${files.map((f) => f.path).join(' and ')}.',
          'The artwork is ${formatMm(job.widthMm)} × '
              '${formatMm(job.heightMm)} mm, ${formatMm(job.xMm)} mm from the '
              'left of the bed and ${formatMm(job.yMm)} mm from the top.',
          if (job.heights != null)
            "In the printer's own software, use the height map with a full "
                'height of ${formatMm(job.reliefMm)} mm.',
        ].join('\n'),
      );
    },
  );

  /// What could spoil this print without stopping it.
  Future<List<String>> _doubts() async {
    final log = await ref.read(uvCareLogProvider.future);
    return [
      for (final item in _layout.items) ...[
        if (item.overhangs(_layout.bed))
          '${item.name} hangs off the bed, and that part will not print.',
        if (item.isSoft)
          '${item.name} has too few pixels for its size, and will look soft.',
      ],
      ..._printer.status.warnings(DateTime.now()),
      for (final task in _printer.tasks)
        if (log.isDue(_printer, task) &&
            !UvOption.values.any((o) => _printer.calibrationFor(o) == task))
          'Due: ${task.title}.',
    ];
  }

  Future<void> _print() => _while(
    'Getting the print ready…',
    fallback: 'Could not print this.',
    () async {
      final printer = _printer;
      final doubts = await _doubts();
      if (!mounted) return;
      final agreed = await confirmAction(
        context,
        title: 'Print on ${printer.name}?',
        message: [
          'It starts at once. Check that what you are printing on lies where '
              'the layout has it, and that nothing else is on the bed.',
          if (doubts.isNotEmpty) doubts.map((d) => '• $d').join('\n'),
        ].join('\n\n'),
        confirmLabel: 'Print',
      );
      if (!agreed || !mounted) return;
      final job = await _render(keep: false);
      // Left while it was being made: that is a no.
      if (!mounted) return;
      await printer.run(UvPrint(job));
      if (mounted) _show(UvPrinterScreen(printer: printer));
    },
  );

  void _show(Widget screen) => unawaited(
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen)),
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
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([_layout, _previews]),
    builder: (context, _) => PopScope(
      canPop: _layout.items.isEmpty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_leave());
      },
      child: Scaffold(
        bottomNavigationBar: DeviceAdBannerBar(
          category: 'printer',
          specKey: _printer.specKey,
        ),
        appBar: AppBar(title: const Text('UV print studio')),
        body: SafeArea(
          child: LayoutBuilder(
            builder: (context, size) {
              final bed = Padding(
                padding: const EdgeInsets.all(12),
                child: UvBedView(layout: _layout, previews: _previews),
              );
              final wide = size.maxWidth > size.maxHeight;
              return Flex(
                direction: wide ? Axis.horizontal : Axis.vertical,
                children: [
                  Expanded(flex: 4, child: bed),
                  Expanded(flex: wide ? 4 : 5, child: _controls(context)),
                ],
              );
            },
          ),
        ),
      ),
    ),
  );

  Widget _controls(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final item = _layout.selected;
    return Column(
      children: [
        // These stay put while the list scrolls: the view switch is for
        // watching the relief while its sliders are moved.
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
          child: _toolbar(),
        ),
        if (_busy case final busy?) ...[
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
                  onImportHeightMap: () => unawaited(_addHeightMap(item)),
                ),
              ] else
                Text(
                  _layout.items.isEmpty
                      ? 'Add an image to place it on the bed, size it and '
                            'give it relief.'
                      : 'Tap an artwork to size it or give it relief.',
                ),
              const Divider(height: 32),
              // What the printer says decides what is offered from here on.
              StreamBuilder(
                stream: _printer.statusChanges,
                builder: (context, _) => Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ..._printerControls(context),
                    const Divider(height: 32),
                    ..._output(context),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _toolbar() => Align(
    alignment: AlignmentDirectional.centerStart,
    child: Wrap(
      spacing: 12,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        FilledButton.tonalIcon(
          onPressed: _busy != null
              ? null
              : () async =>
                    unawaited(_addArtwork(await _askSource('Add artwork'))),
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

  List<Widget> _printerControls(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final printers = ref.watch(uvPrintersProvider);
    final profile = _printer.profile;
    final status = _printer.status;
    return [
      const SectionHeader(label: 'Printer'),
      if (printers.length > 1)
        DropdownButton<UvPrinterController>(
          isExpanded: true,
          value: printers.contains(_printer) ? _printer : null,
          items: [
            for (final printer in printers)
              DropdownMenuItem(value: printer, child: Text(printer.name)),
          ],
          onChanged: (printer) => _setBed(printer!, printer.profile.beds.first),
        ),
      if (profile.beds.length > 1)
        UvChoices(
          profile.beds,
          selected: _layout.bed,
          label: (bed) => bed.name,
          onSelected: (bed) => _setBed(_printer, bed),
        ),
      Text(
        'The bed is ${formatMm(_layout.bed.widthMm)} × '
        '${formatMm(_layout.bed.heightMm)} mm, and relief goes up to '
        '${formatMm(profile.maxReliefMm)} mm.',
        style: text.bodySmall,
      ),
      ListTile(
        contentPadding: EdgeInsets.zero,
        title: Text('${_printer.name}: ${status.phase.label}'),
        subtitle: Text(
          ['Controls and care.', ...status.warnings(DateTime.now())].join(' '),
        ),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => _show(UvPrinterScreen(printer: _printer)),
      ),
    ];
  }

  List<Widget> _output(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final profile = _printer.profile;
    final ready = _busy == null && _layout.items.isNotEmpty;
    final asksHeight = profile.asksHeightUpToMm;
    final blocker =
        _printer.printBlocker(_layout.bed) ??
        (asksHeight != null && _surfaceMm == null
            ? 'Say how tall the thing you print on is.'
            : null);
    return [
      const SectionHeader(label: 'Print'),
      const SizedBox(height: 8),
      if (profile.resolutions.length > 1)
        UvChoices(
          profile.resolutions,
          selected: _dpi,
          label: (dpi) => '$dpi dpi',
          onSelected: (dpi) => setState(() => _dpi = dpi),
        ),
      if (_printer.canPrint) ...[
        if (_layers case final layers?) ...[
          UvChoices(
            profile.layers,
            selected: layers,
            label: (layers) => layers.label,
            onSelected: (layers) => setState(() => _layers = layers),
          ),
          Text(layers.detail, style: text.bodySmall),
        ],
        for (final option in profile.options) _optionSwitch(option),
        if (asksHeight != null)
          MmField(
            label: 'Height of what you print on',
            value: _surfaceMm,
            min: 0,
            max: asksHeight,
            onChanged: (mm) => setState(() => _surfaceMm = mm),
            // Never print at the last object's height for this one.
            onInvalid: () => setState(() => _surfaceMm = null),
          ),
        const SizedBox(height: 8),
        FilledButton.icon(
          onPressed: ready && blocker == null
              ? () => unawaited(_print())
              : null,
          icon: const Icon(Icons.print_outlined),
          label: Text('Print on ${_printer.name}'),
        ),
        if (blocker != null) Text(blocker, style: text.bodySmall),
      ] else
        Text(
          "Save the files and print them from the printer's own software.",
          style: text.bodySmall,
        ),
      const SizedBox(height: 8),
      OutlinedButton.icon(
        key: _saveKey,
        onPressed: ready ? () => unawaited(_save()) : null,
        icon: const Icon(Icons.save_alt),
        label: const Text('Save print files'),
      ),
      if (_saved case final saved?)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: SelectableText(saved, style: text.bodySmall),
        ),
    ];
  }

  /// A switch for [option], or the way to what has to be done before it can
  /// be used.
  Widget _optionSwitch(UvOption option) {
    final calibration = _printer.calibrationFor(option);
    if (calibration != null) {
      return ListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(option.label),
        subtitle: Text('First: ${calibration.title}'),
        trailing: const Icon(Icons.chevron_right),
        onTap: () =>
            _show(UvPatternScreen(printer: _printer, task: calibration)),
      );
    }
    return SwitchListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(option.label),
      subtitle: Text(option.detail),
      value: _options.contains(option),
      onChanged: (on) =>
          setState(() => on ? _options.add(option) : _options.remove(option)),
    );
  }
}
