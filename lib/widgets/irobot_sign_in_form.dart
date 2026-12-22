// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:flutter/material.dart';

import 'cloud_sign_in_form.dart';

/// What the owner typed, for one sign-in.
typedef IRobotSignIn = ({String email, String password, String country});

/// The iRobot account sign-in: [CloudSignInForm] in iRobot's words.
///
/// Shared by the adoption wizard (one robot, already found on the network) and
/// the account screen (every robot, none of them found yet), so the promise
/// made about the account password is written once — now once more over, in
/// the generic form every vendor sign-in uses.
class IRobotSignInForm extends StatelessWidget {
  /// True while a sign-in is running: the fields lock and a progress bar
  /// replaces the button.
  final bool busy;

  /// Runs the sign-in and answers whether iRobot accepted it. The password is
  /// cleared once accepted and kept after a refusal. Must not throw.
  final Future<bool> Function(IRobotSignIn signIn) onSubmit;

  const IRobotSignInForm({
    super.key,
    required this.busy,
    required this.onSubmit,
  });

  @override
  Widget build(BuildContext context) => CloudSignInForm(
    busy: busy,
    onSubmit: (signIn) => onSubmit((
      email: signIn.email,
      password: signIn.password,
      country: signIn.region,
    )),
    intro:
        'Sign in with the account you use in the iRobot app. This reads '
        'each robot\'s BLID and password and saves them on this device. '
        'Your account password is used for that one request and is never '
        'saved.',
    emailLabel: 'iRobot account email',
    emailEmptyError: 'Enter your iRobot account email',
    passwordLabel: 'iRobot account password',
    passwordHelper: 'Not stored. Sent to iRobot once.',
    passwordEmptyError: 'Enter your iRobot account password',
    regionTitle: 'Account region',
    regionFieldLabel: 'Country code',
    regionHelper:
        'Two letters. Only worth changing if your account was opened in '
        'another country and no robots turn up.',
    submitLabel: 'Sign in and get my robots',
  );
}
