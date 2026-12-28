// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:io';

/// Stands in for the network where dart:io offers nothing that does.
///
/// [IOOverrides] and [HttpOverrides] cover TCP and HTTP, for the whole app at
/// once. A UDP socket, a TLS connection that is not HTTP's, a name lookup and
/// a platform plugin that fetches for itself have no such thing, so each is
/// opened in one place, and that place asks here first.
/// `test/platform/network_overrides_test.dart` finds one that does not.
abstract interface class NetworkOverrides {
  /// What is in force, or null for the real network. Demo mode sets it.
  static NetworkOverrides? global;

  /// A UDP socket to use instead of a real one.
  RawDatagramSocket datagramSocket();

  /// Throws what to tell the person: nothing stands in for reaching [host] in
  /// any of the other ways.
  Never refuse(String host);
}

/// [SecureSocket.connect].
Future<SecureSocket> connectSecureSocket(
  String host,
  int port, {
  Duration? timeout,
  bool Function(X509Certificate certificate)? onBadCertificate,
  SecurityContext? context,
}) async {
  NetworkOverrides.global?.refuse(host);
  return SecureSocket.connect(
    host,
    port,
    context: context,
    timeout: timeout,
    onBadCertificate: onBadCertificate,
  );
}

/// [InternetAddress.lookup].
Future<List<InternetAddress>> lookUpHost(
  String host, {
  InternetAddressType type = InternetAddressType.any,
}) async {
  NetworkOverrides.global?.refuse(host);
  return InternetAddress.lookup(host, type: type);
}
