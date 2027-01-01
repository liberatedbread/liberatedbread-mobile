// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

/// Send [request] on [client] and buffer its body, refusing past [maxBytes]
/// and giving up — for real — after [timeout].
///
/// Both halves matter. The size cap has to sit on the stream read: the
/// device chooses how much it sends, and `package:http`'s convenience
/// helpers buffer the whole body before handing it over, so by the time a
/// caller could measure it the allocation has happened.
///
/// The deadline has to ABORT, through [abort] (the request's own trigger),
/// rather than merely stop waiting. A bare `Future.timeout` only abandons
/// the future: the request stays in flight, holding a socket and perhaps a
/// TLS session until the device or the OS gives up, and a screen that
/// retries stacks one of those per press. It is one `Future.timeout` around
/// the whole exchange and deliberately not `Stream.timeout` on the body,
/// which never delivers events under flutter_test's fake async.
///
/// A [request] with `followRedirects` off still follows a redirect that stays
/// on the same scheme, host and port, as dart:io would have: a device may send
/// a client from one of its own pages to another. One that leaves comes back
/// as the 3xx it is, so a command or a credential does not go with it.
///
/// [tooLarge] and [timedOut] build what is thrown, so each caller keeps its
/// own exception type and words.
Future<http.Response> sendBounded(
  http.Client client,
  http.AbortableRequest request,
  Completer<void> abort, {
  required Duration timeout,
  required int maxBytes,
  required Object Function() tooLarge,
  required Object Function() timedOut,
}) {
  return () async {
    var streamed = await client.send(request);
    for (var hop = 0; hop < 5 && !request.followRedirects; hop++) {
      final next = _sameOriginRedirect(request, streamed);
      if (next == null) break;
      await streamed.stream.listen((_) {}).cancel();
      streamed = await client.send(
        http.AbortableRequest('GET', next, abortTrigger: abort.future)
          ..followRedirects = false
          ..headers.addAll({
            for (final MapEntry(:key, :value) in request.headers.entries)
              if (key.toLowerCase() != 'content-type') key: value,
          }),
      );
    }
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in streamed.stream) {
      bytes.add(chunk);
      if (bytes.length > maxBytes) {
        // Throwing out of the `await for` cancels the subscription, and
        // that cancellation is what drops the connection. The abort
        // trigger is deliberately left alone: firing it here would push an
        // error into a stream already being cancelled.
        throw tooLarge();
      }
    }
    return http.Response.bytes(
      bytes.takeBytes(),
      streamed.statusCode,
      request: request,
      headers: streamed.headers,
      reasonPhrase: streamed.reasonPhrase,
    );
  }().timeout(
    timeout,
    onTimeout: () {
      if (!abort.isCompleted) abort.complete();
      throw timedOut();
    },
  );
}

/// Where [response] sends [request] on to, when that is the same origin and
/// dart:io would follow it: any redirect of a GET, and a 303 after a POST.
Uri? _sameOriginRedirect(http.Request request, http.StreamedResponse response) {
  final follows = switch (request.method) {
    'GET' => const {301, 302, 303, 307, 308},
    'POST' => const {303},
    _ => const <int>{},
  };
  final location = response.headers['location'];
  if (!follows.contains(response.statusCode) || location == null) return null;
  final target = Uri.tryParse(location);
  if (target == null) return null;
  final next = request.url.resolveUri(target);
  return next.scheme == request.url.scheme &&
          next.host == request.url.host &&
          next.port == request.url.port
      ? next
      : null;
}
