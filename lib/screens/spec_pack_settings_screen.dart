// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async' show unawaited;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/constants.dart';
import '../providers/device_spec_match_provider.dart';
import '../providers/spec_pack_provider.dart';
import '../services/spec_pack_service.dart';
import '../core/error_text.dart';

/// Install and manage downloadable packs of device definitions.
///
/// Shows the (editable, validated) manifest URL, an Install/Refresh action with
/// loading + success/error states, and the list of installed packs with a
/// per-pack remove and a clear-all action.
class SpecPackSettingsScreen extends ConsumerStatefulWidget {
  const SpecPackSettingsScreen({super.key});

  @override
  ConsumerState<SpecPackSettingsScreen> createState() =>
      _SpecPackSettingsScreenState();
}

class _SpecPackSettingsScreenState
    extends ConsumerState<SpecPackSettingsScreen> {
  final _urlController = TextEditingController();
  bool _seeded = false;
  bool _busy = false;
  String? _errorMessage;
  _Outcome? _success;

  @override
  void dispose() {
    _urlController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Seed the URL field once, when the persisted value first resolves.
    final urlAsync = ref.watch(specPackUrlProvider);
    if (!_seeded && urlAsync.hasValue) {
      _urlController.text = urlAsync.requireValue;
      _seeded = true;
    }

    final scheme = Theme.of(context).colorScheme;
    // Nothing to clear with no packs (or before the list has loaded): an
    // enabled button there confirmed and then printed "Cleared all installed
    // packs." over an already-empty list. A listing that FAILED keeps it:
    // clearing deletes the whole cache without reading it, the one way back
    // from a cache that cannot be listed.
    final packs = ref.watch(installedSpecPacksProvider);
    final hasPacks = packs.hasError || (packs.valueOrNull?.isNotEmpty ?? false);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Device Spec Packs'),
        actions: [
          // A menu entry with its name on it, not an icon: the sweep-bin up
          // here looked like the bin on each pack's row, and what it does —
          // remove every pack — is the one thing on this screen nobody
          // should reach by guessing at a glyph.
          PopupMenuButton<bool>(
            tooltip: 'Pack options',
            onSelected: (_) => _confirmClearAll(),
            itemBuilder: (_) => [
              PopupMenuItem(
                value: true,
                enabled: !_busy && hasPacks,
                child: const ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.delete_sweep_outlined),
                  title: Text('Clear all packs'),
                ),
              ),
            ],
          ),
        ],
      ),
      // Landscape is declared for iPhone; an explicitly-padded ListView ignores
      // MediaQuery.padding, so without this the field's edge sat under the
      // notch / Dynamic Island and the last row under the home indicator.
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            // Folded away: at a large text size the explanation filled the
            // first screen and the one control this screen has — the field
            // below — started under the fold.
            const _AboutPacks(),
            const SizedBox(height: 16),
            TextField(
              controller: _urlController,
              enabled: !_busy,
              keyboardType: TextInputType.url,
              autocorrect: false,
              onChanged: (_) => setState(() {
                _errorMessage = null;
                _success = null;
              }),
              decoration: const InputDecoration(
                labelText: 'Pack manifest URL',
                hintText: 'https://example.com/pack.json',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            Builder(
              builder: (context) {
                final install = FilledButton.icon(
                  onPressed: _busy ? null : _install,
                  icon: _busy
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.download),
                  label: Text(_busy ? 'Installing...' : 'Install / Refresh'),
                );
                final reset = TextButton(
                  onPressed: _busy ? null : _resetUrl,
                  child: const Text('Reset URL'),
                );
                // Side by side, "Reset URL" keeps its width and the install
                // button gets what is left: at the largest text sizes that
                // was four letters a line ("Inst / all / / Refr / esh"). Past
                // this scale each button takes the full width.
                if (MediaQuery.textScalerOf(context).scale(1) > 1.5) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [install, const SizedBox(height: 4), reset],
                  );
                }
                return Row(
                  children: [
                    Expanded(child: install),
                    const SizedBox(width: 8),
                    reset,
                  ],
                );
              },
            ),
            if (_errorMessage != null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  _errorMessage!,
                  style: TextStyle(color: scheme.error),
                ),
              ),
            if (_success != null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: _OutcomeCard(outcome: _success!),
              ),
            const Divider(height: 32),
            Text(
              'Installed packs',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            _buildPackList(),
          ],
        ),
      ),
    );
  }

  Widget _buildPackList() {
    final packsAsync = ref.watch(installedSpecPacksProvider);
    final scheme = Theme.of(context).colorScheme;
    return packsAsync.when(
      loading: () => const Padding(
        padding: EdgeInsets.all(24),
        child: Center(child: CircularProgressIndicator()),
      ),
      error: (e, _) => Text(
        friendlyErrorText(
          e,
          context: 'list installed packs',
          fallback: 'Could not read the installed packs.',
        ),
        style: TextStyle(color: scheme.error),
      ),
      data: (packs) {
        if (packs.isEmpty) {
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: Text(
              'No packs installed yet.',
              style: TextStyle(color: scheme.onSurfaceVariant),
            ),
          );
        }
        return Column(
          children: [
            for (final pack in packs)
              Card(
                child: ListTile(
                  // The name alone: with the version on the same line and
                  // two buttons beside it, a pack's name broke mid-word.
                  title: Text(pack.name),
                  // Two facts, two lines, each held together with
                  // non-breaking spaces — so neither wraps as "1 spec ·" /
                  // "installed …" nor is cut off ("installed 2026-0…").
                  // "Installed", not "updated": the stamp is also a first
                  // install's.
                  isThreeLine: true,
                  subtitle: Text(
                    'v${pack.version} · ${_definitions(pack.specCount, nbsp: true)}'
                    '\n'
                    'Installed\u00a0${_formatDate(pack.installedAt)}',
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        icon: const Icon(Icons.refresh),
                        tooltip: 'Update pack from its source',
                        onPressed: _busy ? null : () => _refreshPack(pack),
                      ),
                      IconButton(
                        icon: const Icon(Icons.delete_outline),
                        tooltip: 'Remove pack',
                        onPressed: _busy ? null : () => _removePack(pack),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  Future<void> _install() async {
    final url = _urlController.text.trim();
    final problem = SpecPackService.manifestUrlProblem(url);
    if (problem != null) {
      setState(() {
        _errorMessage = problem.message;
        _success = null;
      });
      return;
    }
    final container = ProviderScope.containerOf(context, listen: false);
    final service = container.read(specPackServiceProvider);
    setState(() {
      _busy = true;
      _errorMessage = null;
      _success = null;
    });
    try {
      // Persist the URL so it survives even if the download fails.
      await container.read(specPackUrlProvider.notifier).setUrl(url);
      // Gone before the download started: do not start it.
      if (!mounted) return;
      final InstallResult result;
      try {
        result = await service.install(url);
      } finally {
        _invalidatePacks(container);
      }
      if (!mounted) return;
      _showResult(container, result, 'Installed');
    } catch (e) {
      if (mounted) {
        setState(
          () => _errorMessage = friendlyErrorText(
            e,
            context: 'install spec pack',
            fallback: 'Something went wrong installing that pack.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _resetUrl() async {
    await ref.read(specPackUrlProvider.notifier).resetToDefault();
    // mounted before the ref.read: ConsumerState.ref throws after dispose.
    if (!mounted) return;
    final url = ref.read(specPackUrlProvider).valueOrNull;
    setState(() {
      if (url != null) _urlController.text = url;
      _errorMessage = null;
      _success = null;
    });
  }

  Future<void> _removePack(SpecPack pack) async {
    final container = ProviderScope.containerOf(context, listen: false);
    final service = container.read(specPackServiceProvider);
    setState(() {
      _busy = true;
      _errorMessage = null;
      _success = null;
    });
    try {
      try {
        await service.removePack(pack.name);
      } finally {
        _invalidatePacks(container);
      }
      if (!mounted) return;
      setState(() => _success = _Outcome('Removed "${pack.name}".'));
    } catch (e) {
      if (mounted) {
        setState(
          () => _errorMessage = friendlyErrorText(
            e,
            context: 'remove pack ${pack.name}',
            fallback: 'Could not remove "${pack.name}".',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Re-download a pack from its own stored source URL, so an updated remote
  /// pack can be pulled without re-typing the URL into the global field.
  Future<void> _refreshPack(SpecPack pack) async {
    final url = pack.sourceUrl;
    final problem = SpecPackService.manifestUrlProblem(url);
    if (problem != null) {
      // Pass the reason through: a pack installed from a public http://
      // address before https was required used to get only "no valid source
      // URL", with no hint that reinstalling over https fixes it. The
      // install field's "Enter a full https:// address" prompt makes no sense
      // here, so an empty source gets its own line.
      setState(() {
        _errorMessage = url.trim().isEmpty
            ? 'This pack has no source URL to update from.'
            : 'This pack cannot be updated from its saved address. '
                  '${problem.message}';
        _success = null;
      });
      return;
    }
    final container = ProviderScope.containerOf(context, listen: false);
    final service = container.read(specPackServiceProvider);
    setState(() {
      _busy = true;
      _errorMessage = null;
      _success = null;
    });
    try {
      final InstallResult result;
      try {
        result = await service.refresh(url);
      } finally {
        _invalidatePacks(container);
      }
      if (!mounted) return;
      _showResult(container, result, 'Updated');
    } catch (e) {
      if (mounted) {
        setState(
          () => _errorMessage = friendlyErrorText(
            e,
            context: 'refresh spec pack',
            fallback: 'Something went wrong updating that pack.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _confirmClearAll() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Clear all packs?'),
        // "This phone": everywhere else on this screen a device is the
        // gadget a definition describes.
        content: const Text(
          'This removes every downloaded device definition pack from this '
          'phone. The device definitions built into the app are unaffected. '
          'You can reinstall from the URL later.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          // Error colours mark the destructive choice apart from a primary
          // action.
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
              foregroundColor: Theme.of(context).colorScheme.onError,
            ),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Clear all'),
          ),
        ],
      ),
    );
    // mounted before touching context: the screen may be gone.
    if (confirmed != true || !mounted) return;
    final container = ProviderScope.containerOf(context, listen: false);
    final service = container.read(specPackServiceProvider);
    setState(() {
      _busy = true;
      _errorMessage = null;
      _success = null;
    });
    try {
      try {
        await service.clearCache();
      } finally {
        _invalidatePacks(container);
      }
      if (!mounted) return;
      // Ask what actually survived rather than trusting the call. clearCache
      // is best-effort BY DESIGN — a delete it cannot do is logged and
      // swallowed, because a pack cache that will not clear must not become an
      // exception on a settings screen — so its normal return says nothing
      // about whether anything was removed. Reporting "Cleared all installed
      // packs." off that return printed success over a list the user could
      // still see below it, on the one screen whose whole job is telling them
      // what is installed.
      final remaining = await container.read(installedSpecPacksProvider.future);
      if (!mounted) return;
      setState(() {
        if (remaining.isEmpty) {
          _success = const _Outcome('Cleared all installed packs.');
          _errorMessage = null;
          return;
        }
        _success = null;
        _errorMessage = remaining.length == 1
            ? 'Could not remove "${remaining.single.name}". It is still '
                  'installed.'
            : '${remaining.length} packs could not be removed and are still '
                  'installed.';
      });
    } catch (e) {
      if (mounted) {
        setState(
          () => _errorMessage = friendlyErrorText(
            e,
            context: 'clear spec packs',
            fallback: 'Something went wrong clearing the installed packs.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Shows an install's or update's outcome the moment it is known, then
  /// adds which built-in definitions it replaced once THAT is known.
  ///
  /// The replaced list needs the whole catalogue re-read and re-parsed with
  /// the new pack in it, and the screen used to wait for that before
  /// clearing "Installing...": the label sat there for over half a minute
  /// after the log said the install was done. The install is done when
  /// [SpecPackService] says so; the detail can follow.
  void _showResult(
    ProviderContainer container,
    InstallResult result,
    String verb,
  ) {
    switch (result) {
      case InstallOk(:final pack, :final partialFailures):
        final outcome = _okOutcome(verb, pack, partialFailures, const []);
        setState(() => _success = outcome);
        unawaited(
          _shadowedBy(container, result).then((shadowed) {
            // Not if the user has moved on: another action replaced or
            // cleared this outcome, or left the screen.
            if (!mounted || shadowed.isEmpty) return;
            if (!identical(_success, outcome)) return;
            setState(
              () =>
                  _success = _okOutcome(verb, pack, partialFailures, shadowed),
            );
          }),
        );
      case InstallFailed(:final error):
        setState(() => _errorMessage = _friendlyError(error));
    }
  }

  /// Drop both pack caches after a mutation, through a container captured
  /// BEFORE the first await. Doing it via `ref` behind a `mounted` check
  /// skipped it whenever the user backed out mid-download: the pack landed
  /// on (or left) disk while the non-autoDispose catalogue kept matching
  /// devices against the old or removed specs until the app restarted. Run
  /// from a `finally`, because a throw after a partial write or a partial
  /// clear still changed the disk.
  static void _invalidatePacks(ProviderContainer container) {
    container
      ..invalidate(installedSpecPacksProvider)
      ..invalidate(cachedSpecPacksProvider);
  }

  /// The built-in definitions an installed pack replaced, or empty when the
  /// install failed or the catalogue could not be read (the install itself
  /// succeeded; a naming failure must not turn it into an error).
  static Future<List<String>> _shadowedBy(
    ProviderContainer container,
    InstallResult result,
  ) async {
    if (result is! InstallOk) return const [];
    try {
      return await container.read(
        packShadowedBuiltInsProvider(result.pack.name).future,
      );
    } catch (_) {
      return const [];
    }
  }

  /// "1 device definition", "12 device definitions".
  static String _definitions(int count, {bool nbsp = false}) {
    final words = 'device definition${count == 1 ? '' : 's'}';
    return nbsp
        ? '$count\u00a0${words.replaceAll(' ', '\u00a0')}'
        : '$count $words';
  }

  static _Outcome _okOutcome(
    String verb,
    SpecPack pack,
    List<SpecDownloadFailure> skipped,
    List<String> shadowed,
  ) {
    // The app's own catalogue, fetched fresh. It "replaces" every built-in
    // definition by design — that is what an update is — and saying so in
    // the words used for a third-party pack overriding a built-in read like
    // a warning about the pack the app itself points at.
    final isDefault = pack.sourceUrl == AppConstants.defaultSpecPackUrl;
    final String? replaced;
    if (shadowed.isEmpty) {
      replaced = null;
    } else if (isDefault) {
      replaced =
          'This is the app\'s own catalogue: the built-in '
          '${shadowed.length == 1 ? 'definition for 1 device is' : 'definitions for ${shadowed.length} devices are'} '
          'now the latest published.';
    } else if (shadowed.length <= _shadowedNamedMax) {
      replaced =
          'It replaces the built-in definition'
          '${shadowed.length == 1 ? '' : 's'} for: ${shadowed.join(', ')}.';
    } else {
      // Naming each of a couple of hundred was a screenful of text under
      // the button.
      replaced =
          'It replaces the built-in definitions for ${shadowed.length} '
          'devices, among them '
          '${shadowed.take(_shadowedNamedShown).join(', ')}.';
    }
    return _Outcome(
      '$verb "${pack.name}" v${pack.version} '
      '(${_definitions(pack.specCount)}).',
      detail: replaced,
      skipped: skipped,
    );
  }

  /// Most replaced built-ins an install result names one by one, and how
  /// many it names when there are more than that.
  static const _shadowedNamedMax = 5;
  static const _shadowedNamedShown = 3;

  String _friendlyError(SpecPackError error) {
    return switch (error.kind) {
      // The service's message says why (a plain http:// address is only
      // accepted for a server on the user's own network).
      SpecPackErrorKind.invalidUrl => error.message,
      SpecPackErrorKind.timeout =>
        'The download timed out. Check your connection and try again.',
      SpecPackErrorKind.network =>
        'Could not reach the server. Check the URL and your connection.',
      SpecPackErrorKind.http =>
        'The server rejected the request (${error.message}).',
      SpecPackErrorKind.malformedManifest =>
        'That URL did not return a valid pack manifest.',
      // The service's message says what was too big (the manifest, or how
      // many specs it lists).
      SpecPackErrorKind.tooLarge =>
        '${error.message} The pack was not installed.',
      // The service's message names each spec and why it was refused: a
      // fetch that failed, a file that is not a spec, a spec that weakens
      // the built-in it replaces.
      SpecPackErrorKind.noSpecsInstalled => error.message,
      SpecPackErrorKind.cacheIo => error.message,
    };
  }

  static String _formatDate(DateTime dt) {
    final local = dt.toLocal();
    String two(int v) => v.toString().padLeft(2, '0');
    return '${local.year}-${two(local.month)}-${two(local.day)}';
  }
}

/// What the last action did, for the card under the buttons.
@immutable
class _Outcome {
  final String headline;

  /// A second sentence: which built-in definitions a pack replaced.
  final String? detail;

  /// Files the install left out, each with the reason it gave.
  final List<SpecDownloadFailure> skipped;

  const _Outcome(this.headline, {this.detail, this.skipped = const []});
}

/// The result of an install, update or removal.
///
/// A card in the ordinary text colour with a tick, rather than a paragraph
/// of green: the accent green on the page background was hard to read, and
/// a default-pack install wrote a wall of it. Skipped files are listed by
/// name with their reasons — "1 file(s) were skipped" told nobody which, or
/// whether it mattered.
class _OutcomeCard extends StatelessWidget {
  final _Outcome outcome;

  const _OutcomeCard({required this.outcome});

  /// Most skipped files listed one by one; a pack that lost more than this
  /// has a count for the rest (and the Diagnostics log has every one).
  static const _skippedShown = 5;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final skipped = outcome.skipped;
    final more = skipped.length - _skippedShown;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            skipped.isEmpty ? Icons.check_circle_outline : Icons.error_outline,
            size: 20,
            color: skipped.isEmpty ? scheme.tertiary : scheme.error,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: DefaultTextStyle.merge(
              style: text.bodyMedium?.copyWith(color: scheme.onSurface),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(outcome.headline),
                  if (outcome.detail != null) ...[
                    const SizedBox(height: 6),
                    Text(
                      outcome.detail!,
                      style: TextStyle(color: scheme.onSurfaceVariant),
                    ),
                  ],
                  if (skipped.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text(
                      skipped.length == 1
                          ? '1 file was skipped:'
                          : '${skipped.length} files were skipped:',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    for (final failure in skipped.take(_skippedShown))
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          failure.reason.trim().isEmpty
                              ? failure.specFile
                              : '${failure.specFile}: '
                                    '${failure.reason.trim()}',
                          maxLines: 4,
                          overflow: TextOverflow.ellipsis,
                          style: text.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    if (more > 0)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          '…and $more more. Diagnostics lists them all.',
                          style: text.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// What a pack is, folded behind its own heading.
class _AboutPacks extends StatelessWidget {
  const _AboutPacks();

  @override
  Widget build(BuildContext context) {
    return const Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        leading: Icon(Icons.info_outline),
        // Short: at the largest text size a longer heading ran to four
        // lines and pushed the URL field, the one control here, down.
        title: Text('About packs'),
        shape: Border(),
        collapsedShape: Border(),
        childrenPadding: EdgeInsets.fromLTRB(16, 0, 16, 16),
        expandedAlignment: Alignment.centerLeft,
        children: [
          Text(
            'A pack is a set of device definitions installed from a URL: '
            'data files that describe how a device identifies itself and '
            'which messages it understands. The URL '
            'points at a JSON manifest listing the definition files to '
            'download. A pack can also replace a built-in device '
            'definition, including how the app connects to that device; '
            'the install result names any it replaced.',
          ),
        ],
      ),
    );
  }
}
