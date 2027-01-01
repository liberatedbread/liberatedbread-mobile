// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/log.dart';
import '../providers/spec_codec_provider.dart';
import '../services/spec_codec.dart' show DeviceSpecDto, SpecModelDto;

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

/// [localAccessWarning] for a model that the spec its device matched can't
/// control. One with a local way of its own gets a warning too, because that
/// way isn't this app's: a Roomba with Matter needs a Matter controller.
({String title, IconData icon}) unreachableModelWarning(SpecModelDto model) =>
    localAccessWarning(model.localAccessStatus) ??
    (
      title: 'This app probably can\'t control this model directly',
      icon: Icons.alt_route,
    );

/// The notice itself. Renders nothing for a status that needs no warning.
class LocalAccessNotice extends StatelessWidget {
  final String? status;

  /// The spec's own sentence or two on what works and what does not.
  final String? summary;
  final EdgeInsetsGeometry padding;

  /// The model it is about, or null when it is about the whole spec.
  final SpecModelDto? _model;

  const LocalAccessNotice({
    super.key,
    required this.status,
    this.summary,
    this.padding = const EdgeInsets.only(bottom: 12),
  }) : _model = null;

  /// The notice for a model that [unreachableModelWarning] is about.
  LocalAccessNotice.unreachableModel(
    SpecModelDto model, {
    super.key,
    this.padding = const EdgeInsets.only(bottom: 12),
  }) : _model = model,
       status = model.localAccessStatus,
       summary = model.localAccessSummary;

  @override
  Widget build(BuildContext context) {
    final model = _model;
    final warning = model == null
        ? localAccessWarning(status)
        : unreachableModelWarning(model);
    if (warning == null) return const SizedBox.shrink();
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
                child: Icon(warning.icon, color: scheme.onTertiaryContainer),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (model != null)
                      Text(
                        model.name,
                        style: text.labelLarge?.copyWith(
                          color: scheme.onTertiaryContainer,
                        ),
                      ),
                    Text(
                      warning.title,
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
          padding: widget.padding,
        );
      },
    );
  }
}
