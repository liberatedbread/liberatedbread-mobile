// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// The network that demo mode is on.
import 'dart:async';
import 'dart:collection';
import 'dart:io';
import 'dart:typed_data';

import '../core/error_text.dart';
import '../core/log.dart';
import '../core/network_overrides.dart';

/// What a person is told about anything demo mode does not simulate.
const notInDemoMode = 'Not available in demo mode.';

/// Something demo mode does not simulate was asked for.
class DemoNetworkException implements UserFacingException {
  const DemoNetworkException();

  @override
  String get message => notInDemoMode;

  @override
  String toString() => message;
}

/// A simulated device: what it does on each port it has open.
class DemoDevice {
  /// Takes every connection made to a TCP port.
  final Map<int, void Function(Socket connection)> tcp;

  /// Answers every datagram sent to a UDP port.
  final Map<int, Iterable<List<int>> Function(Uint8List datagram)> udp;

  const DemoDevice({this.tcp = const {}, this.udp = const {}});
}

/// For [DemoDevice.tcp]: a port that speaks HTTP. A request gets back the XML
/// that [answer] gives for it, or is told there is no such thing for a null.
void Function(Socket connection) demoHttpPort(
  FutureOr<String?> Function(HttpRequest request) answer,
) {
  final connections = _Connections();
  HttpServer.listenOn(connections)
    // Its way of noticing an idle connection is a timer that never stops.
    ..idleTimeout = null
    ..listen((request) async {
      final xml = await answer(request);
      request.response
        ..statusCode = xml == null ? HttpStatus.notFound : HttpStatus.ok
        ..headers.contentType = ContentType('text', 'xml', charset: 'utf-8')
        ..write(xml ?? '');
      await request.response.close();
    });
  return connections.add;
}

/// The simulated devices, and nothing else.
///
/// Demo mode runs the code the app always runs, down to the socket. Only what
/// is at the other end differs, so what a demo shows is what the app does.
/// Everything that is not simulated is refused: nothing said here leaves the
/// machine it was said on.
final class DemoNetwork extends IOOverrides implements NetworkOverrides {
  /// By address.
  final Map<String, DemoDevice> devices;

  /// Every host refused, for a test that expects none.
  final Set<String> refused = {};

  DemoNetwork(this.devices);

  /// Put the whole app on this network.
  void install() {
    IOOverrides.global = this;
    HttpOverrides.global = _DemoHttp(this);
    NetworkOverrides.global = this;
  }

  /// Put the app back on the real one. Only a test has a reason to.
  static void uninstall() {
    IOOverrides.global = null;
    HttpOverrides.global = null;
    NetworkOverrides.global = null;
  }

  @override
  Never refuse(String host) {
    refused.add(host);
    Log.net.info('demo mode did not connect to $host');
    throw const DemoNetworkException();
  }

  DemoDevice _deviceAt(String host) => devices[host] ?? refuse(host);

  @override
  RawDatagramSocket datagramSocket() => _DemoDatagramSocket(this);

  @override
  Future<Socket> socketConnect(
    Object? host,
    int port, {
    Object? sourceAddress,
    int sourcePort = 0,
    Duration? timeout,
  }) {
    // How a desktop's own programs talk to each other (D-Bus, for one).
    if (host case InternetAddress(type: InternetAddressType.unix)) {
      return super.socketConnect(
        host,
        port,
        sourceAddress: sourceAddress,
        sourcePort: sourcePort,
        timeout: timeout,
      );
    }
    return _connect(host is InternetAddress ? host.address : '$host', port);
  }

  @override
  Future<ConnectionTask<Socket>> socketStartConnect(
    Object? host,
    int port, {
    Object? sourceAddress,
    int sourcePort = 0,
  }) async => ConnectionTask.fromSocket(
    Future.value(await socketConnect(host, port)),
    _nothingToCancel,
  );

  static void _nothingToCancel() {}

  Future<Socket> _connect(String host, int port) async {
    final answer = _deviceAt(host).tcp[port];
    if (answer == null) {
      throw SocketException(
        'Connection refused',
        address: InternetAddress(host),
        port: port,
      );
    }
    // Both ends of a real connection, one for the app and one for the device,
    // through a port open only while they meet: an app that is put away for a
    // while may find that a port it left open has been taken from it.
    final meeting = await super.serverSocketBind(
      InternetAddress.loopbackIPv4,
      0,
    );
    try {
      final device = meeting.first;
      final app = await super.socketConnect(meeting.address, meeting.port);
      answer(await device);
      return app;
    } finally {
      unawaited(meeting.close());
    }
  }
}

/// HTTP over a [DemoNetwork]. No simulated device speaks HTTPS.
class _DemoHttp extends HttpOverrides {
  final DemoNetwork _network;

  _DemoHttp(this._network);

  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      super.createHttpClient(context)
        ..connectionFactory = (url, _, _) =>
            _network.socketStartConnect(url.host, url.port);

  @override
  String findProxyFromEnvironment(Uri url, Map<String, String>? environment) =>
      'DIRECT';
}

/// Connections passed to an [HttpServer] that has no port of its own.
class _Connections extends Stream<Socket> implements ServerSocket {
  final _arrivals = StreamController<Socket>();

  void add(Socket connection) => _arrivals.add(connection);

  @override
  StreamSubscription<Socket> listen(
    void Function(Socket event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) => _arrivals.stream.listen(
    onData,
    onError: onError,
    onDone: onDone,
    cancelOnError: cancelOnError,
  );

  @override
  InternetAddress get address => InternetAddress.loopbackIPv4;

  @override
  int get port => 0;

  @override
  Future<ServerSocket> close() async {
    await _arrivals.close();
    return this;
  }
}

/// A UDP socket on a [DemoNetwork].
class _DemoDatagramSocket extends Stream<RawSocketEvent>
    implements RawDatagramSocket {
  final DemoNetwork _network;
  final _events = StreamController<RawSocketEvent>();
  final _received = Queue<Datagram>();
  bool _closed = false;

  _DemoDatagramSocket(this._network);

  @override
  int send(List<int> buffer, InternetAddress address, int port) {
    if (_closed) return 0;
    final DemoDevice device;
    try {
      device = _network._deviceAt(address.address);
    } on DemoNetworkException catch (e) {
      // Where a real socket reports that a send was refused, and it closes.
      _events.addError(e);
      close();
      return 0;
    }
    final replies = device.udp[port]?.call(Uint8List.fromList(buffer));
    for (final reply in replies ?? const <List<int>>[]) {
      _received.add(Datagram(Uint8List.fromList(reply), address, port));
      _events.add(RawSocketEvent.read);
    }
    return buffer.length;
  }

  @override
  Datagram? receive() => _received.isEmpty ? null : _received.removeFirst();

  @override
  void close() {
    if (_closed) return;
    _closed = true;
    _events.add(RawSocketEvent.closed);
    unawaited(_events.close());
  }

  @override
  StreamSubscription<RawSocketEvent> listen(
    void Function(RawSocketEvent event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) => _events.stream.listen(
    onData,
    onError: onError,
    onDone: onDone,
    cancelOnError: cancelOnError,
  );

  @override
  InternetAddress get address => InternetAddress.anyIPv4;
  @override
  int get port => 0;

  // Nothing here is routed, so none of these has anything to change.
  @override
  bool broadcastEnabled = false;
  @override
  bool readEventsEnabled = true;
  @override
  bool writeEventsEnabled = true;
  @override
  bool multicastLoopback = true;
  @override
  int multicastHops = 1;
  @override
  NetworkInterface? multicastInterface;
  @override
  void joinMulticast(InternetAddress group, [NetworkInterface? interface]) {}
  @override
  void leaveMulticast(InternetAddress group, [NetworkInterface? interface]) {}
  @override
  Uint8List getRawOption(RawSocketOption option) => option.value;
  @override
  void setRawOption(RawSocketOption option) {}
}
