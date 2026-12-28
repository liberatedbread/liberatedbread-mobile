// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/error_text.dart';
import '../providers/file_share_provider.dart'
    show fileShareProvider, hasShareSheetProvider, shareOriginOf;
import '../providers/secrets_export_provider.dart';
import '../services/secrets_export.dart';
import '../widgets/copyable_field.dart';

/// Hands the user every token and password the app holds, so they can move to
/// another client — or off this app — without re-pairing.
///
/// Everything here is a secret the app stored on sign-in or pairing: it is
/// shown in clear text on purpose, which is the whole point of an export, and
/// the warning says so. The file the share button writes is deleted when this
/// screen closes ([SecretsExport.clearExports]).
class SecretsExportScreen extends ConsumerStatefulWidget {
  const SecretsExportScreen({super.key});

  @override
  ConsumerState<SecretsExportScreen> createState() =>
      _SecretsExportScreenState();
}

class _SecretsExportScreenState extends ConsumerState<SecretsExportScreen> {
  /// How long every credential at once may sit on the clipboard, where any
  /// app that reads it, and some keyboards' histories, would have them.
  static const _clipboardLifetime = Duration(seconds: 60);

  final GlobalKey _shareAnchorKey = GlobalKey();

  /// What "Copy all" put on the clipboard, until it is taken off again.
  String? _copied;
  Timer? _clipboardTimer;
  late final SecretsExport _export;
  late Future<List<SecretGroup>> _groups;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _export = ref.read(secretsExportProvider);
    _groups = _export.groups();
  }

  @override
  void dispose() {
    // The clear-text file has no business outliving this screen, and nor
    // has the clipboard's copy.
    _export.clearExports();
    unawaited(_forgetCopy());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Export tokens & passwords')),
      body: SafeArea(
        child: FutureBuilder<List<SecretGroup>>(
          future: _groups,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snapshot.hasError) {
              return _Message(
                friendlyErrorText(
                  snapshot.error!,
                  context: 'secrets export',
                  fallback: 'Could not read your saved tokens and passwords.',
                ),
                isError: true,
              );
            }
            final groups = snapshot.data ?? const [];
            if (groups.isEmpty) {
              return const _Message(
                'No saved tokens or passwords yet. Sign in to a service — '
                'Home Assistant, an iRobot account — or pair a device, and it '
                'will show up here to export.',
              );
            }
            return _content(context, groups);
          },
        ),
      ),
    );
  }

  Widget _content(BuildContext context, List<SecretGroup> groups) {
    final scheme = Theme.of(context).colorScheme;
    final total = groups.fold<int>(0, (n, g) => n + g.entries.length);
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          color: scheme.errorContainer,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.warning_amber, color: scheme.onErrorContainer),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'These are passwords and access tokens in clear text. '
                    'Anyone who gets this file can control your devices and '
                    'reach your accounts. Share it only with a tool or person '
                    'you trust, over a channel you trust, and delete it when '
                    'you are done.',
                    style: TextStyle(color: scheme.onErrorContainer),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        Text(
          total == 1
              ? '1 saved secret across ${groups.length} '
                    '${groups.length == 1 ? "service" : "services"}'
              : '$total saved secrets across ${groups.length} '
                    '${groups.length == 1 ? "service" : "services"}',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 16),
        for (final group in groups) ...[
          Text(group.label, style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 8),
          Card(
            color: Theme.of(context).colorScheme.surfaceContainerHighest,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final entry in group.entries)
                    CopyableField(label: entry.field, value: entry.value),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
        ],
        FilledButton.icon(
          key: _shareAnchorKey,
          onPressed: _busy ? null : _share,
          icon: const Icon(Icons.ios_share),
          label: Text(
            ref.read(hasShareSheetProvider)
                ? 'Export as a file…'
                : 'Save to a file…',
          ),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: _busy ? null : _copyJson,
          icon: const Icon(Icons.copy_all),
          label: const Text('Copy all as JSON'),
        ),
      ],
    );
  }

  Future<void> _copyJson() async {
    final messenger = ScaffoldMessenger.of(context);
    final json = await _export.buildJson();
    // Left while the export was being built: copy nothing.
    if (!mounted) return;
    await Clipboard.setData(ClipboardData(text: json));
    _copied = json;
    if (!mounted) {
      // Left while the copy was being made, after dispose() looked: take
      // it back off at once rather than leave it for the timer.
      await _forgetCopy();
      return;
    }
    _clipboardTimer?.cancel();
    _clipboardTimer = Timer(_clipboardLifetime, () => unawaited(_forgetCopy()));
    messenger.showSnackBar(
      const SnackBar(
        content: Text(
          'All secrets copied as JSON. The clipboard is cleared in a minute, '
          'or when you leave this screen.',
        ),
      ),
    );
  }

  /// Take the copied secrets off the clipboard, unless something else has
  /// been copied over them since.
  Future<void> _forgetCopy() async {
    _clipboardTimer?.cancel();
    _clipboardTimer = null;
    final copied = _copied;
    _copied = null;
    if (copied == null) return;
    try {
      final now = await Clipboard.getData(Clipboard.kTextPlain);
      if (now?.text == copied) {
        await Clipboard.setData(const ClipboardData(text: ''));
      }
    } on Object {
      // A clipboard that cannot be read cannot be told apart from one the
      // user has reused, so it is left as it is.
    }
  }

  Future<void> _share() async {
    final messenger = ScaffoldMessenger.of(context);
    final share = ref.read(fileShareProvider);
    // Taken before the first await, while the button is certainly laid out: an
    // iPad shows the share sheet as a popover and refuses one without an anchor.
    final origin = shareOriginOf(_shareAnchorKey.currentContext ?? context);
    setState(() => _busy = true);
    try {
      final exported = await _export.exportFile();
      if (ref.read(hasShareSheetProvider)) {
        await share([exported], origin: origin);
      } else {
        await Clipboard.setData(ClipboardData(text: exported.file.path));
        if (!mounted) return;
        messenger.showSnackBar(
          SnackBar(
            content: Text('Saved to ${exported.file.path} (path copied)'),
          ),
        );
      }
    } catch (error) {
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            friendlyErrorText(
              error,
              context: 'secrets export',
              fallback: 'Could not export your tokens and passwords.',
            ),
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }
}

class _Message extends StatelessWidget {
  final String text;
  final bool isError;

  const _Message(this.text, {this.isError = false});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Text(
          text,
          textAlign: TextAlign.center,
          style: isError ? TextStyle(color: scheme.error) : null,
        ),
      ),
    );
  }
}
