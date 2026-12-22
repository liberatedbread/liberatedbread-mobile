// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/material.dart';

/// What the owner typed, for one sign-in.
typedef IRobotSignIn = ({String email, String password, String country});

/// Email, password, sign in.
///
/// Shared by the adoption wizard (one robot, already found on the network) and
/// the account screen (every robot, none of them found yet), so the promise
/// made about the account password is written once.
class IRobotSignInForm extends StatefulWidget {
  /// True while a sign-in is running: the fields lock and a progress bar
  /// replaces the button.
  final bool busy;

  /// Runs the sign-in and answers whether iRobot accepted it. The password is
  /// cleared the moment it has been accepted, and kept after a refusal so a
  /// typo can be corrected rather than retyped. Must not throw: the caller
  /// shows its own failures.
  final Future<bool> Function(IRobotSignIn signIn) onSubmit;

  const IRobotSignInForm({
    super.key,
    required this.busy,
    required this.onSubmit,
  });

  @override
  State<IRobotSignInForm> createState() => _IRobotSignInFormState();
}

class _IRobotSignInFormState extends State<IRobotSignInForm> {
  final _email = TextEditingController();
  final _password = TextEditingController();

  /// What the endpoint directory is asked for. Prefilled from the device
  /// locale and tucked away: every country iRobot serves was handed the same
  /// sign-in when this was checked, so it is here for the day that changes,
  /// not as a question everybody has to answer.
  final _country = TextEditingController();

  String? _emailError;
  String? _passwordError;

  @override
  void initState() {
    super.initState();
    _country.text = _localeCountry();
  }

  @override
  void dispose() {
    _email.dispose();
    // The account password never leaves this widget except to be sent;
    // clearing it on the way out means it is not sitting in a controller.
    _password
      ..clear()
      ..dispose();
    _country.dispose();
    super.dispose();
  }

  /// The device's country, falling back to `US`.
  static String _localeCountry() {
    final country = PlatformDispatcher.instance.locale.countryCode;
    return (country == null || country.isEmpty) ? 'US' : country.toUpperCase();
  }

  Future<void> _submit() async {
    if (widget.busy) return;
    final email = _email.text.trim();
    final password = _password.text;
    setState(() {
      _emailError = email.isEmpty ? 'Enter your iRobot account email' : null;
      _passwordError = password.isEmpty
          ? 'Enter your iRobot account password'
          : null;
    });
    if (email.isEmpty || password.isEmpty) return;
    final country = _country.text.trim().toUpperCase();
    final accepted = await widget.onSubmit((
      email: email,
      password: password,
      country: country.isEmpty ? _localeCountry() : country,
    ));
    if (accepted && mounted) _password.clear();
  }

  @override
  Widget build(BuildContext context) => AutofillGroup(
    // A password manager may fill this in, but is never asked to save it: the
    // form promises the password is used once.
    onDisposeAction: AutofillContextAction.cancel,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Sign in with the account you use in the iRobot app. This reads '
          'each robot\'s BLID and password and saves them on this device. '
          'Your account password is used for that one request and is never '
          'saved.',
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _email,
          enabled: !widget.busy,
          keyboardType: TextInputType.emailAddress,
          textInputAction: TextInputAction.next,
          autofillHints: const [AutofillHints.username, AutofillHints.email],
          autocorrect: false,
          decoration: InputDecoration(
            labelText: 'iRobot account email',
            border: const OutlineInputBorder(),
            errorText: _emailError,
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _password,
          enabled: !widget.busy,
          obscureText: true,
          textInputAction: TextInputAction.done,
          autofillHints: const [AutofillHints.password],
          onSubmitted: (_) => _submit(),
          decoration: InputDecoration(
            labelText: 'iRobot account password',
            border: const OutlineInputBorder(),
            helperText: 'Not stored. Sent to iRobot once.',
            errorText: _passwordError,
          ),
        ),
        const SizedBox(height: 8),
        ExpansionTile(
          title: const Text('Account region'),
          tilePadding: EdgeInsets.zero,
          childrenPadding: const EdgeInsets.only(top: 8, bottom: 8),
          shape: const Border(),
          children: [
            TextField(
              controller: _country,
              enabled: !widget.busy,
              autocorrect: false,
              textCapitalization: TextCapitalization.characters,
              decoration: const InputDecoration(
                labelText: 'Country code',
                border: OutlineInputBorder(),
                helperText:
                    'Two letters. Only worth changing if your account was '
                    'opened in another country and no robots turn up.',
                helperMaxLines: 3,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (widget.busy)
          const LinearProgressIndicator()
        else
          FilledButton(
            onPressed: _submit,
            child: const Text('Sign in and get my robots'),
          ),
      ],
    ),
  );
}
