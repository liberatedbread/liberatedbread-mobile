// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/log.dart';
import '../core/web_link.dart';
import '../providers/spec_codec_provider.dart';
import '../src/rust/api/device_api.dart'
    show DeviceSpecDto, LocalAccessSoftwareDto;

/// What a spec's `local_access.status` means for someone holding the device,
/// or null for a status that needs no warning (`native`, or none stated).
///
/// The catalogue describes some devices it cannot drive: the spec exists so
/// the app can name the thing and say, honestly, that nothing local is known
/// to work. Without this the screen is a name above an empty list and the
/// user is left wondering what they did wrong.
({String title, IconData icon})? localAccessWarning(String? status) {
  switch (status) {
    case 'none_known':
      return (
        title: 'No known way to control this without its maker\'s app',
        icon: Icons.cloud_off,
      );
    case 'bridge_hardware':
      return (
        title: 'Local control needs extra bridge hardware',
        icon: Icons.device_hub,
      );
    case 'replacement_hardware':
      return (
        title: 'Local control needs replacement hardware',
        icon: Icons.build_circle_outlined,
      );
  }
  return null;
}

/// The notice itself. Renders nothing when the status needs no warning and
/// the spec names no third-party software.
class LocalAccessNotice extends StatelessWidget {
  final String? status;

  /// The spec's own sentence or two on what works and what does not.
  final String? summary;

  /// Third-party software the spec names as providing local control
  /// (`local_access.software`).
  final List<LocalAccessSoftwareDto> software;
  final LinkLauncher launcher;
  final EdgeInsetsGeometry padding;

  const LocalAccessNotice({
    super.key,
    required this.status,
    this.summary,
    this.software = const [],
    this.launcher = launchExternally,
    this.padding = const EdgeInsets.only(bottom: 12),
  });

  @override
  Widget build(BuildContext context) {
    final warning = localAccessWarning(status);
    if (warning == null && software.isEmpty) return const SizedBox.shrink();
    final heading =
        warning ??
        (
          title: 'Local control uses third-party software',
          icon: Icons.extension_outlined,
        );
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final detail = summary?.trim() ?? '';
    return Padding(
      padding: padding,
      child: Card(
        key: const ValueKey('local-access-notice'),
        margin: EdgeInsets.zero,
        color: scheme.tertiaryContainer,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ExcludeSemantics(
                child: Icon(heading.icon, color: scheme.onTertiaryContainer),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      heading.title,
                      style: text.titleSmall?.copyWith(
                        color: scheme.onTertiaryContainer,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (detail.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        detail,
                        style: text.bodySmall?.copyWith(
                          color: scheme.onTertiaryContainer,
                        ),
                      ),
                    ],
                    for (final item in software) ...[
                      const SizedBox(height: 10),
                      _SoftwareEntry(item: item, launcher: launcher),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

String _softwareRoleLabel(String role) => switch (role) {
  'controller' => 'Controller',
  'bridge_daemon' => 'Bridge daemon',
  'credential_tool' => 'Credential tool',
  'reference_implementation' => 'Reference implementation',
  _ => role,
};

class _SoftwareEntry extends StatelessWidget {
  final LocalAccessSoftwareDto item;
  final LinkLauncher launcher;

  const _SoftwareEntry({required this.item, required this.launcher});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final meta = [
      _softwareRoleLabel(item.role),
      if (item.language?.trim().isNotEmpty ?? false) item.language!.trim(),
      if (item.vendor?.trim().isNotEmpty ?? false) item.vendor!.trim(),
    ].join(' · ');
    final covers = item.covers?.trim() ?? '';
    final url = item.url?.trim() ?? '';
    final openable = isWebLink(Uri.tryParse(url));
    return Container(
      key: ValueKey('local-access-software-${item.name}'),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: scheme.surface.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            item.name,
            style: text.titleSmall?.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 2),
          Text(meta, style: text.bodySmall),
          if (covers.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(covers, style: text.bodySmall),
          ],
          if (openable)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                style: TextButton.styleFrom(
                  minimumSize: const Size(0, 44),
                  padding: EdgeInsets.zero,
                ),
                onPressed: () => openWebLink(context, url, launcher: launcher),
                icon: const Icon(Icons.open_in_new, size: 17),
                label: Text('Open ${item.name}'),
              ),
            ),
        ],
      ),
    );
  }
}

/// [LocalAccessNotice] for a screen that holds the spec as YAML: parses it
/// (cached by the codec) and renders nothing until, and unless, the spec
/// carries a status worth warning about.
class SpecLocalAccessNotice extends ConsumerStatefulWidget {
  final String specYaml;
  final EdgeInsetsGeometry padding;

  const SpecLocalAccessNotice({
    super.key,
    required this.specYaml,
    this.padding = const EdgeInsets.only(bottom: 12),
  });

  @override
  ConsumerState<SpecLocalAccessNotice> createState() =>
      _SpecLocalAccessNoticeState();
}

class _SpecLocalAccessNoticeState extends ConsumerState<SpecLocalAccessNotice> {
  Future<DeviceSpecDto?>? _spec;
  String? _forYaml;

  Future<DeviceSpecDto?> _load() {
    if (_spec != null && _forYaml == widget.specYaml) return _spec!;
    _forYaml = widget.specYaml;
    if (widget.specYaml.isEmpty) return _spec = Future.value();
    return _spec = ref
        .read(specCodecProvider)
        .loadDeviceSpec(widget.specYaml)
        .then<DeviceSpecDto?>((spec) => spec)
        .catchError((Object e) {
          Log.spec.debug('no local-access statement readable: $e');
          return null;
        });
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<DeviceSpecDto?>(
      future: _load(),
      builder: (context, snapshot) {
        final spec = snapshot.data;
        if (spec == null) return const SizedBox.shrink();
        return LocalAccessNotice(
          status: spec.localAccessStatus,
          summary: spec.localAccessSummary,
          software: spec.localAccessSoftware,
          padding: widget.padding,
        );
      },
    );
  }
}
