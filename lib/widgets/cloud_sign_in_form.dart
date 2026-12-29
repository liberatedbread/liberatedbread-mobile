// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/material.dart';

/// What the owner typed, for one cloud sign-in: an account email, its
/// password, a region/country code that steers which regional API is used, and
/// the code the vendor emailed, when it was asked for and given.
typedef CloudSignIn = ({
  String email,
  String password,
  String region,
  String? emailedCode,
});

/// Email, password, (collapsed) region, sign in — the shared control behind
/// every vendor cloud sign-in the app offers.
///
/// It exists so the one promise that matters — the account password is sent
/// once and never stored — is written, styled and autofill-configured in a
/// single place, and so a second vendor (iRobot, then eufyMake) is a few
/// strings rather than a second form. The wording that differs per vendor is
/// passed in; the behaviour that must not differ is not.
class CloudSignInForm extends StatefulWidget {
  /// True while a sign-in is running: the fields lock and a progress bar
  /// replaces the button.
  final bool busy;

  /// Runs the sign-in and answers whether the vendor accepted it. The password
  /// is cleared the moment it has been accepted, and kept after a refusal so a
  /// typo can be corrected rather than retyped. Must not throw: the caller
  /// shows its own failures.
  final Future<bool> Function(CloudSignIn signIn) onSubmit;

  /// The paragraph above the fields, in the vendor's own terms.
  final String intro;

  final String emailLabel;
  final String emailEmptyError;
  final String passwordLabel;

  /// The line under the password that states what becomes of it.
  final String passwordHelper;
  final String passwordEmptyError;

  /// The collapsed disclosure's title and the field and help inside it.
  final String regionTitle;
  final String regionFieldLabel;
  final String regionHelper;

  /// Whether the vendor has emailed the owner a code and waits for it: shows a
  /// field for it. Left empty, the sign-in starts over, which sends a new one.
  final bool asksForCode;

  /// The submit button's label.
  final String submitLabel;

  const CloudSignInForm({
    super.key,
    required this.busy,
    required this.onSubmit,
    required this.intro,
    required this.emailLabel,
    required this.emailEmptyError,
    required this.passwordLabel,
    required this.passwordHelper,
    required this.passwordEmptyError,
    required this.regionTitle,
    required this.regionFieldLabel,
    required this.regionHelper,
    required this.submitLabel,
    this.asksForCode = false,
  });

  @override
  State<CloudSignInForm> createState() => _CloudSignInFormState();
}

class _CloudSignInFormState extends State<CloudSignInForm> {
  final _email = TextEditingController();
  final _password = TextEditingController();

  /// Prefilled from the device locale and tucked away: the common case is the
  /// account's region matching the phone's, so this is here for the day it does
  /// not, not as a question everyone has to answer.
  final _region = TextEditingController();

  final _code = TextEditingController();

  String? _emailError;
  String? _passwordError;

  @override
  void initState() {
    super.initState();
    _region.text = _localeCountry();
  }

  @override
  void didUpdateWidget(CloudSignInForm oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.asksForCode) _code.clear();
  }

  @override
  void dispose() {
    _email.dispose();
    _code.dispose();
    // The account password never leaves this widget except to be sent;
    // clearing it on the way out means it is not sitting in a controller.
    _password
      ..clear()
      ..dispose();
    _region.dispose();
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
      _emailError = email.isEmpty ? widget.emailEmptyError : null;
      _passwordError = password.isEmpty ? widget.passwordEmptyError : null;
    });
    if (email.isEmpty || password.isEmpty) return;
    final region = _region.text.trim().toUpperCase();
    final code = widget.asksForCode ? _code.text.trim() : '';
    final accepted = await widget.onSubmit((
      email: email,
      password: password,
      region: region.isEmpty ? _localeCountry() : region,
      emailedCode: code.isEmpty ? null : code,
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
        Text(widget.intro),
        const SizedBox(height: 16),
        TextField(
          controller: _email,
          enabled: !widget.busy,
          keyboardType: TextInputType.emailAddress,
          textInputAction: TextInputAction.next,
          autofillHints: const [AutofillHints.username, AutofillHints.email],
          autocorrect: false,
          decoration: InputDecoration(
            labelText: widget.emailLabel,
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
            labelText: widget.passwordLabel,
            border: const OutlineInputBorder(),
            helperText: widget.passwordHelper,
            errorText: _passwordError,
          ),
        ),
        if (widget.asksForCode) ...[
          const SizedBox(height: 12),
          TextField(
            controller: _code,
            enabled: !widget.busy,
            autofocus: true,
            autocorrect: false,
            keyboardType: TextInputType.number,
            textInputAction: TextInputAction.done,
            autofillHints: const [AutofillHints.oneTimeCode],
            onSubmitted: (_) => _submit(),
            decoration: const InputDecoration(
              labelText: 'Code from the email',
              border: OutlineInputBorder(),
              helperText: 'Leave empty to be sent a new one.',
            ),
          ),
        ],
        const SizedBox(height: 8),
        ExpansionTile(
          title: Text(widget.regionTitle),
          tilePadding: EdgeInsets.zero,
          childrenPadding: const EdgeInsets.only(top: 8, bottom: 8),
          shape: const Border(),
          children: [
            TextField(
              controller: _region,
              enabled: !widget.busy,
              autocorrect: false,
              textCapitalization: TextCapitalization.characters,
              decoration: InputDecoration(
                labelText: widget.regionFieldLabel,
                border: const OutlineInputBorder(),
                helperText: widget.regionHelper,
                helperMaxLines: 3,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (widget.busy)
          const LinearProgressIndicator()
        else
          FilledButton(onPressed: _submit, child: Text(widget.submitLabel)),
      ],
    ),
  );
}
