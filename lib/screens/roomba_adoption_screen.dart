// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/error_text.dart';
import 'roomba_transport_screen.dart';
import '../providers/ha_provider.dart' show urlOpenerProvider;
import '../providers/roomba_provider.dart';
import '../services/ha_api_client.dart';
import '../services/irobot_cloud_service.dart';
import '../services/roomba_control_service.dart';
import '../services/roomba_credential_store.dart';
import '../services/spec_codec.dart' show SpecModelDto;
import '../widgets/copyable_field.dart';
import '../widgets/error_card.dart';
import '../widgets/irobot_sign_in_form.dart';
import '../widgets/local_access_notice.dart';
import '../widgets/numbered_step.dart';

/// Where dorita980 lives. Shown, and tappable, on every step — the protocol
/// below is entirely koalazak's work and the app says so rather than
/// implying otherwise by silence.
final _dorita980 = Uri.parse('https://github.com/koalazak/dorita980');
final _rest980 = Uri.parse('https://github.com/koalazak/rest980');

/// Which way the owner is getting the robot's password.
enum _Route { chooser, button, account, paste }

/// Adopting a Roomba: get its password, show it to the owner, keep it.
///
/// The robot already speaks a complete local protocol; the only thing standing
/// between an owner and it is a credential the robot will hand over if you ask
/// correctly. This screen is that asking, in the three forms it takes.
///
/// The credential reveal at the end is not a confirmation dialog — it is the
/// point. The password changes only on a factory reset, and it is the same
/// pair Home Assistant, dorita980 and every other local client will want. An
/// owner who screenshots it there never has to do this again, on any device.
class RoombaAdoptionScreen extends ConsumerStatefulWidget {
  /// The robot's stable identity, from the discovery announcement.
  final String blid;

  /// Where it answered. A DHCP lease, so it is remembered as a convenience and
  /// never as identity.
  final String host;

  /// The owner's name for it, when discovery carried one.
  final String? robotName;

  /// Model code, when discovery carried one.
  final String? sku;

  /// How many times to ask the robot inside one disclosure window. Real
  /// callers keep the service default, which retries because j-series firmware
  /// drops the first connection or two; tests shrink it so a failure path does
  /// not spend the retry interval four times over.
  final int passwordAttempts;

  const RoombaAdoptionScreen({
    super.key,
    required this.blid,
    required this.host,
    this.robotName,
    this.sku,
    this.passwordAttempts = RoombaPasswordService.defaultAttempts,
  });

  @override
  ConsumerState<RoombaAdoptionScreen> createState() =>
      _RoombaAdoptionScreenState();
}

class _RoombaAdoptionScreenState extends ConsumerState<RoombaAdoptionScreen> {
  _Route _route = _Route.chooser;
  bool _busy = false;
  String? _error;

  /// True when the failure was the TLS cipher gap. Held separately from
  /// [_error] because it changes what to offer next: retrying cannot help, and
  /// the honest advice is a different tool or a rest980 server.
  bool _legacyTls = false;

  /// Whether the owner of a model that a password probably can't help asked
  /// for the password routes anyway.
  bool _tryAnyway = false;

  int _attempt = 0;

  /// Non-null once a password is in hand. Rendering the reveal is the whole
  /// end state of this screen.
  RoombaCredentials? _revealed;

  /// The account's other robots, saved by the same sign-in. Named on the
  /// reveal, because saving something nobody was told about is a surprise.
  List<RoombaCredentials> _alsoSaved = const [];

  final _blidController = TextEditingController();
  final _passwordController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _blidController.text = widget.blid;
  }

  @override
  void dispose() {
    _blidController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Watched, not read: [iRobotCloudServiceProvider] is autoDispose and holds
    // an http.Client carrying a Gigya sign-in. This watch is what gives it the
    // lifetime its doc promises — alive while the wizard is, closed when the
    // wizard is popped — instead of a client that lives as long as the app.
    ref.watch(iRobotCloudServiceProvider);
    final unreachable = ref
        .watch(unreachableRoombaProvider(widget.sku))
        .valueOrNull;
    final revealed = _revealed;
    return Scaffold(
      appBar: AppBar(title: Text(widget.robotName ?? 'Adopt this Roomba')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (revealed != null)
              _CredentialReveal(
                credentials: revealed,
                host: widget.host,
                alsoSaved: _alsoSaved,
                onDone: () => Navigator.of(context).pop(revealed),
              )
            else ...[
              if (unreachable == null)
                _header(context)
              else
                LocalAccessNotice.unreachableModel(
                  unreachable,
                  padding: EdgeInsets.zero,
                ),
              const SizedBox(height: 16),
              if (_error != null) ...[
                _ErrorPanel(
                  message: _error!,
                  legacyTls: _legacyTls,
                  onOpen: _open,
                  onChooseTransport: _openTransportChooser,
                ),
                const SizedBox(height: 16),
              ],
              switch (_route) {
                _Route.chooser => _chooser(context, unreachable),
                _Route.button => _buttonRoute(context),
                _Route.account => _accountRoute(context),
                _Route.paste => _pasteRoute(context),
              },
            ],
            const SizedBox(height: 24),
            _CreditLine(onOpen: _open),
          ],
        ),
      ),
    );
  }

  Widget _header(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'This robot already speaks a local protocol',
          style: theme.textTheme.titleMedium,
        ),
        const SizedBox(height: 8),
        Text(
          'It runs its own MQTT broker on ${widget.host}. To use it you need '
          'two values from the robot: its BLID and a password. The password '
          'only changes if the robot is factory reset, so this is a one-time '
          'job.',
          style: theme.textTheme.bodyMedium,
        ),
      ],
    );
  }

  Widget _chooser(BuildContext context, SpecModelDto? unreachable) {
    // Led by Home Assistant when it is connected, because if HA is in the
    // house it is already talking to the robot — and the robot serves one
    // local client at a time. Adopting a password here would make this app a
    // second contender for that slot; routing through HA makes it a client of
    // the thing that already has it. Not offered when HA is not connected,
    // because there would be nothing to pick from — unless it is the only
    // route that can work, and then its screen says how to get there.
    final viaHomeAssistant =
        unreachable != null || ref.watch(haRoombaClientProvider) != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (viaHomeAssistant) ...[
          FilledButton.icon(
            onPressed: _openTransportChooser,
            icon: const Icon(Icons.home_outlined),
            label: const Text('Use Home Assistant'),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(
              unreachable == null
                  ? 'Recommended. Home Assistant already holds this robot, '
                        'and it only talks to one thing at a time. Going '
                        'through it needs no password on this phone at all — '
                        'and keeps working if the robot is somewhere the '
                        'phone cannot reach.'
                  : 'If Home Assistant can control this robot, this app can '
                        'control it from there, without a password.',
              textAlign: TextAlign.center,
            ),
          ),
          const Divider(height: 32),
        ],
        if (unreachable == null || _tryAnyway)
          ..._passwordRoutes(context)
        else
          TextButton(
            onPressed: () => setState(() => _tryAnyway = true),
            child: const Text('Try to control it directly anyway'),
          ),
      ],
    );
  }

  /// The three routes that end in this app holding the robot's password.
  List<Widget> _passwordRoutes(BuildContext context) => [
    FilledButton.icon(
      onPressed: () => setState(() => _route = _Route.account),
      icon: const Icon(Icons.login),
      label: const Text('Sign in with iRobot'),
    ),
    const Padding(
      padding: EdgeInsets.symmetric(vertical: 8),
      child: Text(
        'Easiest. Sign in once and the app gets the password of every robot '
        'on your account. Do it before you block the robots from the '
        'internet: this is the one step that needs iRobot\'s servers.',
        textAlign: TextAlign.center,
      ),
    ),
    const SizedBox(height: 8),
    OutlinedButton.icon(
      onPressed: () => setState(() => _route = _Route.button),
      icon: const Icon(Icons.touch_app),
      label: const Text('Hold the HOME button'),
    ),
    const Padding(
      padding: EdgeInsets.symmetric(vertical: 8),
      child: Text(
        'Works offline and needs no iRobot account. One robot at a time, and '
        'some newer firmware refuses.',
        textAlign: TextAlign.center,
      ),
    ),
    const SizedBox(height: 8),
    TextButton(
      onPressed: () => setState(() => _route = _Route.paste),
      child: const Text('I already have the BLID and password'),
    ),
  ];

  // ── Route 1: the HOME button ───────────────────────────────────────────────

  Widget _buttonRoute(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Do this in order', style: theme.textTheme.titleMedium),
        const SizedBox(height: 12),
        // A numbered list rather than a paragraph because the order
        // genuinely matters — doing step 3 before step 2 is why the
        // handshake fails.
        const NumberedStep(
          number: 1,
          text: 'Put the robot on its dock, powered on.',
        ),
        const NumberedStep(
          number: 2,
          text:
              'Close the iRobot app on every phone in the house. The robot '
              'only talks to one thing at a time, and the app will hold the '
              'slot.',
        ),
        const NumberedStep(
          number: 3,
          text:
              'Hold HOME for about two seconds, until the robot plays a '
              'series of tones. Release it.',
        ),
        const NumberedStep(
          number: 4,
          text:
              'Tap below straight away — the robot only answers for a few '
              'seconds.',
        ),
        const SizedBox(height: 16),
        if (_busy)
          Column(
            children: [
              const LinearProgressIndicator(),
              const SizedBox(height: 8),
              Text(
                _attempt <= 1
                    ? 'Asking the robot…'
                    : 'Asking the robot (try $_attempt)…',
                textAlign: TextAlign.center,
              ),
            ],
          )
        else
          FilledButton(
            onPressed: _runButtonRoute,
            child: const Text('I held HOME — ask the robot'),
          ),
        const SizedBox(height: 8),
        TextButton(
          onPressed: _busy
              ? null
              : () => setState(() => _route = _Route.chooser),
          child: const Text('Back'),
        ),
      ],
    );
  }

  Future<void> _runButtonRoute() async {
    setState(() {
      _busy = true;
      _error = null;
      _legacyTls = false;
      _attempt = 0;
    });
    try {
      final password = await ref
          .read(roombaPasswordServiceProvider)
          .fetchPassword(
            widget.host,
            blid: widget.blid,
            attempts: widget.passwordAttempts,
            onAttempt: (attempt) {
              if (mounted) setState(() => _attempt = attempt);
            },
          );
      await _adopt(
        RoombaCredentials(
          blid: widget.blid,
          password: password,
          name: widget.robotName,
          sku: widget.sku,
          lastIp: widget.host,
        ),
      );
    } catch (e) {
      _fail(e, 'The robot did not hand over a password.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // ── Route 2: the iRobot account ────────────────────────────────────────────

  Widget _accountRoute(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      IRobotSignInForm(busy: _busy, onSubmit: _runAccountRoute),
      const SizedBox(height: 8),
      TextButton(
        onPressed: _busy ? null : () => setState(() => _route = _Route.chooser),
        child: const Text('Back'),
      ),
    ],
  );

  /// Answers whether iRobot accepted the sign-in, whatever came of it after.
  Future<bool> _runAccountRoute(IRobotSignIn signIn) async {
    setState(() {
      _busy = true;
      _error = null;
      _legacyTls = false;
    });
    var accepted = false;
    try {
      final store = ref.read(roombaCredentialStoreProvider);
      final robots = await ref
          .read(iRobotCloudServiceProvider)
          .fetchCredentials(
            email: signIn.email,
            password: signIn.password,
            countryCode: signIn.country,
          );
      accepted = true;

      // This screen was opened for ONE robot: the scan flow carries on to the
      // device it started from, and looks its password up by that BLID.
      //
      // Falling back to the account's first robot instead of failing is worse
      // than it sounds. It stores a different robot's password under that
      // robot's own BLID, so the adoption reports success, the robot the user
      // actually picked still has nothing saved, and the failure surfaces
      // later somewhere else entirely.
      final wanted = widget.blid.toUpperCase();
      final match = robots
          .where((robot) => robot.blid.toUpperCase() == wanted)
          .firstOrNull;
      if (match == null) {
        // Never empty: the service throws rather than return no robots.
        final names = robots
            .map((robot) => robot.name ?? robot.blid)
            .where((name) => name.isNotEmpty)
            .join(', ');
        throw IRobotCloudException(
          'This robot (${widget.blid}) is not on that account. It holds: '
          '$names. Sign in with the account that owns this robot, or use the '
          'HOME-button route instead.',
        );
      }
      // The owner signed in once and should not have to again: the rest of
      // the account is kept too, each robot under its own BLID.
      final others = robots.where((robot) => robot != match).toList();
      await store.saveAll(others);
      _alsoSaved = others;
      await _adopt(match.copyWith(lastIp: widget.host));
    } catch (e) {
      _fail(
        e,
        accepted
            ? 'Could not save that password on this device.'
            : 'Could not read your robots from iRobot.',
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    return accepted;
  }

  /// Offer the transport chooser from the failure panel.
  ///
  /// This is the answer for the two failures that are NOT "try again": a robot
  /// whose firmware only speaks a cipher the phone cannot, and a robot already
  /// held by something else. Both are fixed by not talking to the robot
  /// directly — which is what the chooser is for.
  ///
  /// No credential is passed: reaching here means the app never got one. The
  /// chooser therefore shows only the Home Assistant route, which is the one
  /// that needs no password in this app at all.
  Future<void> _openTransportChooser() async {
    final entity = await Navigator.of(context).push<HaEntityState>(
      MaterialPageRoute(builder: (_) => RoombaTransportScreen(sku: widget.sku)),
    );
    if (entity == null || !mounted) return;
    // Adopted with no password of our own: Home Assistant holds it, and the
    // robot is reachable through the entity id alone.
    try {
      await _adopt(
        RoombaCredentials(
          blid: widget.blid,
          password: '',
          name: widget.robotName,
          sku: widget.sku,
          lastIp: widget.host,
          haEntityId: entity.entityId,
        ),
      );
    } catch (e) {
      // Same hole as the paste route: the record is small and carries no
      // secret, but it is still a keychain write, and losing it silently
      // leaves a robot the user believes is routed through Home Assistant
      // going back to the direct path that has no password.
      _fail(e, 'Could not save this robot on this device.');
    }
  }

  // ── Route 3: paste what you already have ───────────────────────────────────

  Widget _pasteRoute(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const Text(
        'If you already ran dorita980 or roombapy on a computer, or you '
        'have these in Home Assistant, paste them here.',
      ),
      const SizedBox(height: 16),
      TextField(
        controller: _blidController,
        autocorrect: false,
        decoration: const InputDecoration(
          labelText: 'BLID',
          border: OutlineInputBorder(),
        ),
      ),
      const SizedBox(height: 12),
      TextField(
        controller: _passwordController,
        autocorrect: false,
        decoration: const InputDecoration(
          labelText: 'Password',
          border: OutlineInputBorder(),
          // The mistake this field invites, named before it happens.
          helperText: 'Paste the whole thing, including the leading colon.',
        ),
      ),
      const SizedBox(height: 16),
      FilledButton(
        onPressed: _busy ? null : _savePasted,
        child: const Text('Save'),
      ),
      const SizedBox(height: 8),
      TextButton(
        onPressed: _busy ? null : () => setState(() => _route = _Route.chooser),
        child: const Text('Back'),
      ),
    ],
  );

  Future<void> _savePasted() async {
    final blid = _blidController.text.trim();
    final password = _passwordController.text.trim();
    if (blid.isEmpty || password.isEmpty) {
      setState(() => _error = 'Both the BLID and the password are needed.');
      return;
    }
    // The same trap the account route had: this screen was opened for ONE
    // robot, and the scan flow that follows looks its password up by THAT
    // blid. Saving under a different one reports success and then fails later
    // as "No password saved for this robot yet" — with the credential sitting
    // right there under the wrong key. The field is prefilled, so a mismatch
    // means it was edited.
    if (blid.toUpperCase() != widget.blid.toUpperCase()) {
      setState(
        () => _error =
            'That BLID is not this robot. This screen is adopting '
            '${widget.blid}; saving ${blid.toUpperCase()} here would store the '
            'password where nothing will look for it. Re-check the BLID, or go '
            'back and pick the other robot.',
      );
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await _adopt(
        RoombaCredentials(
          blid: blid,
          password: password,
          name: widget.robotName,
          sku: widget.sku,
          lastIp: widget.host,
        ),
      );
    } catch (e) {
      // The two routes above already funnel their failures here; this one and
      // the Home Assistant one did not, and the only thing that can fail on
      // this path is the write itself. A keychain that refuses the save (a
      // locked keystore, a device under MDM, a simulator with no entitlement)
      // therefore threw out of a fire-and-forget button callback: the spinner
      // cleared, the panel stayed exactly as it was, and nothing anywhere said
      // the password had not been stored. The next screen then reported "no
      // password saved for this robot yet" as if the user had never been here.
      _fail(e, 'Could not save that password on this device.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // ── Shared ─────────────────────────────────────────────────────────────────

  Future<void> _adopt(RoombaCredentials credentials) async {
    await ref.read(roombaCredentialStoreProvider).save(credentials);
    if (mounted) setState(() => _revealed = credentials);
  }

  void _fail(Object error, String fallback) {
    if (!mounted) return;
    setState(() {
      _legacyTls =
          error is RoombaConnectionException && error.legacyTlsSuspected;
      _error = friendlyErrorText(
        error,
        context: 'roomba adoption',
        fallback: fallback,
      );
    });
  }

  Future<void> _open(Uri url) => ref.read(urlOpenerProvider)(url);
}

/// The end of the flow, and the reason it is a screen rather than a sheet.
///
/// These two values outlive the app, the phone, and quite possibly the
/// company. An owner who captures them here never repeats this — and every
/// other local client, Home Assistant included, asks for exactly these.
class _CredentialReveal extends StatelessWidget {
  final RoombaCredentials credentials;
  final String host;
  final List<RoombaCredentials> alsoSaved;
  final VoidCallback onDone;

  const _CredentialReveal({
    required this.credentials,
    required this.host,
    this.alsoSaved = const [],
    required this.onDone,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final haEntityId = credentials.haEntityId;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Icon(Icons.check_circle, color: theme.colorScheme.primary),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Adopted — saved to this device',
                style: theme.textTheme.titleMedium,
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        Card(
          color: theme.colorScheme.surfaceContainerHighest,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Screenshot this', style: theme.textTheme.titleSmall),
                const SizedBox(height: 4),
                Text(
                  // Adopted through Home Assistant, the app never saw the
                  // password: this used to show a blank Password row (with
                  // a working Copy button) under text calling it what every
                  // local client will ask for.
                  haEntityId != null
                      ? 'This app reaches the robot through Home Assistant, '
                            'by the entity below, so it has no password for '
                            'it.'
                      : 'These only change if the robot is factory reset. '
                            'They are what Home Assistant, dorita980 and any '
                            'other local client will ask you for.',
                  style: theme.textTheme.bodySmall,
                ),
                const SizedBox(height: 16),
                CopyableField(label: 'BLID', value: credentials.blid),
                if (haEntityId != null)
                  CopyableField(
                    label: 'Home Assistant entity',
                    value: haEntityId,
                  )
                else
                  CopyableField(label: 'Password', value: credentials.password),
                CopyableField(label: 'Address', value: host),
                if (credentials.sku != null)
                  CopyableField(label: 'Model', value: credentials.sku!),
              ],
            ),
          ),
        ),
        if (alsoSaved.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(
            'Also saved from your account: '
            '${alsoSaved.map((robot) => robot.name ?? robot.blid).join(', ')}. '
            'They open without signing in again.',
          ),
        ],
        const SizedBox(height: 16),
        FilledButton(onPressed: onDone, child: const Text('Control the robot')),
      ],
    );
  }
}

/// A failure, and what to do about it.
class _ErrorPanel extends StatelessWidget {
  final String message;
  final bool legacyTls;
  final Future<void> Function(Uri) onOpen;
  final Future<void> Function() onChooseTransport;

  const _ErrorPanel({
    required this.message,
    required this.legacyTls,
    required this.onOpen,
    required this.onChooseTransport,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ErrorCard(
      message: message,
      children: [
        // The cipher gap is not a retry situation, so the panel offers the
        // things that actually work instead of implying "try again". The
        // button comes first: it is the one route that needs nothing from
        // this phone's TLS stack, because the robot is reached through
        // something else entirely.
        if (legacyTls) ...[
          const SizedBox(height: 12),
          Text(
            'This robot\'s firmware only offers a cipher this phone cannot '
            'use, so no amount of retrying will reach it directly. What '
            'does work is letting something else hold the robot: Home '
            'Assistant, or a rest980 server. Either one can use the old '
            'cipher, and then this app just asks it. Failing that, run '
            'dorita980 on a computer and paste the password in here.',
            style: TextStyle(color: theme.colorScheme.onErrorContainer),
          ),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: onChooseTransport,
            child: const Text('Reach it another way'),
          ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 8,
            children: [
              TextButton(
                onPressed: () => onOpen(_dorita980),
                child: const Text('dorita980'),
              ),
              TextButton(
                onPressed: () => onOpen(_rest980),
                child: const Text('rest980'),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

/// Whose work this is. On every step, not tucked into an about screen.
class _CreditLine extends StatelessWidget {
  final Future<void> Function(Uri) onOpen;

  const _CreditLine({required this.onOpen});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      children: [
        const Divider(),
        const SizedBox(height: 8),
        Text(
          'The password handshake and the local API are koalazak/dorita980\'s '
          'work (MIT). We only wrote the wrapper.',
          style: theme.textTheme.bodySmall,
          textAlign: TextAlign.center,
        ),
        TextButton(
          onPressed: () => onOpen(_dorita980),
          child: const Text('github.com/koalazak/dorita980'),
        ),
      ],
    );
  }
}
