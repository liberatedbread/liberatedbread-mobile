// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:io';

import 'package:http/http.dart' as http;

/// What package:http's IOClient throws for a failed connect: a
/// ClientException that is also the SocketException, errno intact.
///
/// A mock that throws a bare SocketException tests a failure no transport
/// built on package:http ever meets.
class WrappedSocketFailure extends http.ClientException
    implements SocketException {
  final SocketException cause;
  WrappedSocketFailure(this.cause) : super(cause.message);

  @override
  InternetAddress? get address => cause.address;
  @override
  OSError? get osError => cause.osError;
  @override
  int? get port => cause.port;

  // As package:http's own does: which exception, and the socket's own words.
  @override
  String toString() => 'ClientException with $cause';
}
