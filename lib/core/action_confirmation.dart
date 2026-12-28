// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import '../services/spec_codec.dart';
import 'error_text.dart';

/// The question a person has to say yes to before [action] is sent with
/// [values], or null when it may simply go out.
///
/// Every send asks again: a grill is lit once per yes.
String? confirmationFor(NetworkActionDto action, Map<String, String> values) {
  final question = action.confirm;
  if (question == null || action.confirmValues.isEmpty) return question;
  final about = action.userParams.map((name) => values[name]).nonNulls;
  // Nothing chosen is nothing to rule the question out by.
  if (about.isEmpty) return question;
  return about.any((value) => _listed(action.confirmValues, value))
      ? question
      : null;
}

/// Compared as numbers where both are, so `2.0` is not a way round `2`.
bool _listed(List<String> listed, String value) {
  final number = double.tryParse(value);
  return listed.any(
    (one) => one == value || (number != null && double.tryParse(one) == number),
  );
}

/// Whether [action] can ask anything at all. What runs without a person in
/// front of it (a group, a timer) leaves these out.
bool mayNeedConfirmation(NetworkActionDto action) => action.confirm != null;

/// A send that needed a person's yes was attempted without one.
class UnconfirmedActionException implements UserFacingException {
  const UnconfirmedActionException();

  @override
  String get message =>
      'This has to be confirmed on the device\'s own screen first.';

  @override
  String toString() => 'UnconfirmedActionException: $message';
}
