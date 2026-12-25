// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/constants.dart';
import '../core/log.dart';
import '../core/mono_text.dart';
import '../models/network_device.dart';
import '../models/svc_report.dart';
import '../providers/ble_provider.dart' show isMockMode;
import '../providers/ha_provider.dart' show urlOpenerProvider;
import '../providers/svc_report_provider.dart';
import '../services/svc_report_service.dart';

/// "Oh hey — unexpected services" (or "unexpected response"): a device
/// exposed services its matched spec does not describe, or answered with
/// something the app could not make sense of, and the user can tell us in
/// one tap. One banner for both, so a device with both does not stack two.
///
/// **Add details** opens an optional free-text box whose contents travel
/// with the report as `user_note`.
///
/// **Send report** posts the report to the svc-reports backend and says so
/// when it arrives. Only if that fails does it offer the user's mail app, with
/// the same report addressed to us, and it says why. **Email only** skips the
/// server. **What's sent?** shows the payload verbatim before anything leaves
/// the phone.
///
/// Renders nothing for a null [report], and leaves out every finding the
/// user already sent or dismissed ([SvcReport.itemKeys]), so it comes back
/// only for something new.
class UnexpectedServicesBanner extends ConsumerStatefulWidget {
  final SvcReport? report;

  /// Outer spacing, so a screen can drop the banner into its list without a
  /// wrapper that would take up room when the banner renders nothing.
  final EdgeInsetsGeometry padding;

  const UnexpectedServicesBanner({
    super.key,
    required this.report,
    this.padding = const EdgeInsets.only(bottom: 12),
  });

  @override
  ConsumerState<UnexpectedServicesBanner> createState() =>
      _UnexpectedServicesBannerState();
}

class _UnexpectedServicesBannerState
    extends ConsumerState<UnexpectedServicesBanner> {
  /// Fixed for this banner's life, so the details dialog, the POST and the
  /// email all name the same report — and a second tap after a failure is a
  /// retry the backend can recognise, not a duplicate.
  String _reportId = newReportId();
  String? _forKey;
  bool _busy = false;

  /// The optional details box: hidden until the user asks for it, so Send
  /// stays one tap. What is typed goes in the report as `user_note`.
  final TextEditingController _note = TextEditingController();
  bool _noteOpen = false;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  /// The findings still to report, under this banner's report id.
  SvcReport? _visible(Set<String> handled) {
    final draft = widget.report?.without(handled);
    if (draft == null) return null;
    final key = draft.itemKeys.join('\n');
    if (_forKey != key) {
      // A different set of findings: a different report.
      _forKey = key;
      _reportId = newReportId();
    }
    return draft
        .without(const {}, reportId: _reportId)!
        .withUserNote(_note.text);
  }

  SvcReport? get _report => _visible(ref.read(svcReportHandledProvider));

  Future<bool> _email(
    SvcReport report,
    Future<bool> Function(Uri) openUrl,
  ) async {
    try {
      return await openUrl(report.mailtoUri(AppConstants.svcReportsEmail));
    } on Exception catch (e) {
      // url_launcher says "nothing handles mailto" with false on one
      // platform and a PlatformException on another; both mean the same.
      Log.reports.info('no mail app for report ${report.reportId}', error: e);
      return false;
    }
  }

  Future<SvcReportSubmitResult> _post(SvcReport report) async {
    // Mock mode is the app's "no external dependencies" switch (see
    // AdBannerNotifier); a demo build does not file reports for real.
    if (isMockMode) {
      Log.reports.info('mock mode: not posting report ${report.reportId}');
      return const SvcReportAccepted();
    }
    return ref
        .read(svcReportServiceProvider)
        .submit(AppConstants.svcReportsUrl, report);
  }

  /// Send report: the server first, and the email only if that fails.
  Future<void> _sendToServer() async {
    // The snackbar's "Send to server" can be tapped after the screen under
    // it has gone, and `ref` is not there to read then.
    if (!mounted) return;
    final report = _report;
    if (report == null || _busy) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    // Held now: a report that reaches the server while this banner is being
    // torn down (the link dropped mid-send) is still a report that was sent,
    // and one not marked is offered again as a duplicate.
    final handledNotifier = ref.read(svcReportHandledProvider.notifier);
    setState(() => _busy = true);
    final result = await _post(report);
    if (mounted) setState(() => _busy = false);
    switch (result) {
      case SvcReportAccepted():
        _say(messenger, 'Report sent. Our server has it — thanks!');
        await handledNotifier.markHandled(report.itemKeys);
      case SvcReportFailed(:final reason):
        // The screen has gone, and with it the place to offer the email. The
        // findings stay unhandled, so the banner is back on the next visit.
        if (!mounted) {
          _say(messenger, "Our server didn't get your report ($reason).");
          return;
        }
        // Asked before the mail app opens, not said after: it covers this
        // screen, so an explanation left here would go unread. The dialog
        // can outlive this banner, and its button must still work then.
        final openUrl = ref.read(urlOpenerProvider);
        if (await _offerEmail(reason)) {
          await _sendByEmail(report, messenger, handledNotifier, openUrl);
        }
    }
  }

  /// Hands [report] to the mail app. Only the user can press send there, so
  /// this never says the report was sent.
  Future<void> _sendByEmail(
    SvcReport report,
    ScaffoldMessengerState? messenger,
    SvcReportHandledNotifier handledNotifier,
    Future<bool> Function(Uri) openUrl, {
    bool offerServer = false,
  }) async {
    if (mounted) setState(() => _busy = true);
    final opened = await _email(report, openUrl);
    if (mounted) setState(() => _busy = false);
    if (opened) {
      _say(messenger, 'Your email to us is ready — just hit send.');
      await handledNotifier.markHandled(report.itemKeys);
      return;
    }
    _say(
      messenger,
      'No mail app to open, so nothing was sent.',
      // Email only, and there is no mail app: offer the other route.
      action: offerServer
          ? SnackBarAction(
              label: 'Send to server',
              onPressed: () => unawaited(_sendToServer()),
            )
          : null,
    );
  }

  void _say(
    ScaffoldMessengerState? messenger,
    String message, {
    SnackBarAction? action,
  }) {
    if (messenger == null || !messenger.mounted) return;
    messenger.showSnackBar(SnackBar(content: Text(message), action: action));
  }

  /// Says the server did not get the report and why, and asks whether to
  /// email it instead.
  Future<bool> _offerEmail(String reason) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text("Our server didn't get your report"),
          content: Text(
            'Sending it failed ($reason). You can email us the same report '
            'instead: your mail app opens with it filled in, and you hit '
            'send there.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Not now'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Email it instead'),
            ),
          ],
        ),
      ) ??
      false;

  Future<void> _showDetails(SvcReport report) => showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text("What's sent"),
      content: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Exactly this, and nothing else. No Bluetooth or network '
              'address, no hostname, and no name you gave the device in '
              'this app. A Bluetooth device\'s own advertised name is '
              'included when it has one. A response includes only the part '
              'the app could not read.',
            ),
            const SizedBox(height: 12),
            SelectableText(
              report.toPrettyJson(),
              style: monoTextStyleOf(fontSize: 12),
            ),
            const SizedBox(height: 12),
            Text(
              'Sent to ${Uri.parse(AppConstants.svcReportsUrl).host} and/or '
              '${AppConstants.svcReportsEmail}.',
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final report = _visible(ref.watch(svcReportHandledProvider));
    if (report == null) return const SizedBox.shrink();

    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final isRadio = report.transport == SvcReportTransport.radio;
    final subject = report.subject;
    final services = report.unexpected.length;
    final answers = report.responses.length;
    final shows = services == 1 ? 'a service' : '$services services';
    final said = answers == 1
        ? 'answered in a way'
        : 'answered $answers times in ways';
    final what = isRadio
        ? "This radio $said $subject doesn't expect. Telling us helps fix "
              'the profile — the report names the model, never your channels '
              'or you.'
        : 'This device ${switch ((services > 0, answers > 0)) {
                (true, false) => "shows $shows that $subject doesn't describe",
                (false, true) => "$said $subject doesn't describe",
                _ => "shows $shows and $said $subject doesn't describe",
              }}. Telling us helps fix the spec — the report identifies the '
              'device type, not you.';

    return Padding(
      padding: widget.padding,
      child: Card(
        margin: EdgeInsets.zero,
        color: scheme.secondaryContainer,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 4, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.travel_explore,
                    color: scheme.onSecondaryContainer,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'Oh hey — ${report.headline}',
                      style: text.titleSmall?.copyWith(
                        color: scheme.onSecondaryContainer,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Dismiss',
                    icon: const Icon(Icons.close),
                    color: scheme.onSecondaryContainer,
                    onPressed: _busy
                        ? null
                        : () => unawaited(
                            ref
                                .read(svcReportHandledProvider.notifier)
                                .markHandled(report.itemKeys),
                          ),
                  ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.only(right: 12),
                child: Text(
                  what,
                  style: text.bodyMedium?.copyWith(
                    color: scheme.onSecondaryContainer,
                  ),
                ),
              ),
              if (_noteOpen)
                Padding(
                  padding: const EdgeInsets.fromLTRB(0, 12, 12, 0),
                  child: TextField(
                    key: const ValueKey('svc-report-note'),
                    controller: _note,
                    enabled: !_busy,
                    autofocus: true,
                    minLines: 2,
                    maxLines: 5,
                    maxLength: SvcReport.maxUserNoteChars,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: const InputDecoration(
                      labelText: 'Details (optional)',
                      hintText:
                          'Model number, firmware, what you were doing… '
                          "Please don't include personal information.",
                      border: OutlineInputBorder(),
                      filled: true,
                    ),
                  ),
                ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  FilledButton.icon(
                    onPressed: _busy ? null : () => unawaited(_sendToServer()),
                    icon: _busy
                        ? const SizedBox.square(
                            dimension: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.send),
                    label: Text(_busy ? 'Sending…' : 'Send report'),
                  ),
                  TextButton(
                    onPressed: _busy
                        ? null
                        : () => unawaited(
                            _sendByEmail(
                              _report ?? report,
                              ScaffoldMessenger.maybeOf(context),
                              ref.read(svcReportHandledProvider.notifier),
                              ref.read(urlOpenerProvider),
                              offerServer: true,
                            ),
                          ),
                    child: const Text('Email only'),
                  ),
                  if (!_noteOpen)
                    TextButton(
                      onPressed: _busy
                          ? null
                          : () => setState(() => _noteOpen = true),
                      child: const Text('Add details'),
                    ),
                  TextButton(
                    // Built at tap time, so it shows what was just typed.
                    onPressed: () => unawaited(_showDetails(_report ?? report)),
                    child: const Text("What's sent?"),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// [UnexpectedServicesBanner] for a Wi-Fi device's screen: resolves the
/// report from the matched [specKey] and whatever responses from [device]
/// have been recorded. Renders nothing for a null [specKey] (an opener that
/// did not know the spec), while the catalogue loads, or when nothing is
/// unexpected.
class WifiDeviceReportBanner extends ConsumerWidget {
  final String? specKey;
  final NetworkDevice device;
  final EdgeInsetsGeometry padding;

  const WifiDeviceReportBanner({
    super.key,
    required this.specKey,
    required this.device,
    this.padding = const EdgeInsets.only(bottom: 12),
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final key = specKey;
    if (key == null) return const SizedBox.shrink();
    return UnexpectedServicesBanner(
      padding: padding,
      report: ref
          .watch(wifiSvcReportProvider((specKey: key, device: device)))
          .valueOrNull,
    );
  }
}
