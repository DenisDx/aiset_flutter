/// The `dart:io` `HttpClient` transport.
///
/// This is the conditional-export leaf of the transport seam (see
/// `remote_transport.dart`): it compiles only where
/// `dart.library.io` exists (VM, mobile, desktop), which is the
/// native side of `aiset_remote`. It is the only file in
/// the package that imports `dart:io`, exactly as the browser
/// bindings leaf is the only `package:web` user in
/// `aiset_storage_web`.
///
/// The contract it implements is the `RemoteTransport` rule
/// "`send` never throws for a transport failure": every socket,
/// DNS, TLS, timeout or cancellation outcome is reported as a
/// `RemoteResponse` with `transportCompleted` `false`,
/// because an answer that never verifiably reached the server must
/// stay distinguishable from any HTTP status — the STO-05 separation
/// of `SPEC.md` amendment 11 (an unreachable backend is never an
/// absent document), and the uncertain-write rule of amendment 8 (a
/// timed-out write is never reported as a refusal).
///
/// A `RemoteRequest.timeout` is enforced as an
/// absolute deadline across connect + send + read, and a
/// breach CLOSES the client (the request's socket
/// cannot be cancelled mid-flight in `dart:io` without
/// releasing the connection). The cost is a
/// fresh connection for later requests on this instance — the
/// honest trade for a deadline that never leaves a
/// half-read socket behind.
///
/// A `RemoteRequest.maxResponseBytes` is enforced WHILE the
/// body is read (see `response_buffer.dart`): the moment the
/// budget would be crossed the subscription is cancelled and the
/// answer is the failed round trip `response-too-large`. It is a
/// transport failure, NOT an invented status, precisely so that a
/// WRITE whose acknowledgement was too large to read stays in the
/// uncertain class of amendment 8 (the state is re-read, the write is
/// not repeated).
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'remote_transport.dart';
import 'response_buffer.dart';

/// Builds the platform HTTP transport for [endpoint], the full
/// base URL of the backend API, e.g.
/// `https://settings.example.internal/api/settings`.
///
/// Every `RemoteRequest.path` is appended below that base;
/// `RemoteRequest.query` is URL-encoded. A host that needs
/// authentication puts the bearer/cookie headers into
/// `RemoteRequest.headers` — `aiset_remote` itself never
/// handles credentials (`SPEC.md` amendment 22).
RemoteTransport createPlatformHttpTransport({required String endpoint}) =>
    _IoHttpTransport(endpoint);

class _IoHttpTransport implements RemoteTransport {
  _IoHttpTransport(this.endpoint);

  final String endpoint;
  HttpClient? _client = HttpClient();

  @override
  Future<RemoteResponse> send(RemoteRequest request) async {
    final uri = _resolve(request);
    if (uri == null) {
      return RemoteResponse.failed('invalid-endpoint');
    }
    final client = _client;
    if (client == null) {
      return RemoteResponse.failed('transport-closed');
    }
    final timeout = request.timeout;
    final deadline = timeout == null ? null : DateTime.now().add(timeout);
    BoundedBodyRead? bodyRead;
    try {
      final outgoing = await _race(client.openUrl(request.method, uri), request.cancel, deadline);      outgoing.headers.contentType = ContentType.parse(request.contentType);
      request.headers.forEach(outgoing.headers.set);
      final json = request.jsonBody;
      final bytes = request.bodyBytes;
      assert((json == null) || (bytes == null), 'jsonBody and bodyBytes are exclusive');
      if (bytes != null) {
        outgoing.add(bytes);
      } else if (json != null) {
        outgoing.write(jsonEncode(json));
      }
      final response = await _race(outgoing.close(), request.cancel, deadline);
      // ONE bounded accumulation of the raw bytes; the budget is
      // checked as each chunk arrives, so a chunked response of
      // unknown length cannot grow the buffer past it.
      bodyRead = BoundedBodyRead(
        response,
        maxResponseBytes: request.maxResponseBytes,
        declaredContentLength: response.contentLength,
      );
      final body = await _race(bodyRead.future, request.cancel, deadline);
      if (body case ResponseBodyTooLarge()) {
        // The round trip demonstrably did not complete:
        // no status is reported, and neither the byte count
        // nor any content enters the reason. The socket is
        // half-read exactly like a timed-out one, so it is
        // released rather than reused for the next request.
        await _breakConnection();
        return RemoteResponse.failed(kRemoteResponseTooLarge);
      }
      final headers = <String, String>{};
      response.headers.forEach((name, values) => headers[name.toLowerCase()] = values.join(','));
      // The exact bytes are the single authoritative buffer; the
      // text form is decoded LAZILY by RemoteResponse only for a
      // consumer that asks for it, so a raw-document read costs no
      // second allocation and no unrequested UTF-8 decode.
      return RemoteResponse.http(
        response.statusCode,
        bodyBytes: (body as ResponseBodyOk).bytes,
        headers: headers,
      );
    } on TimeoutException {
      await _breakConnection();
      return RemoteResponse.failed('timeout');
    } on _RemoteCancelled {
      await _breakConnection();
      return RemoteResponse.failed('cancelled');
    } on SocketException {
      return RemoteResponse.failed('connection-failed');
    } on HandshakeException {
      return RemoteResponse.failed('tls-handshake-failed');
    } on HttpException {
      return RemoteResponse.failed('http-protocol-error');
    } on Object {
      // Anything unanticipated is still "no verified
      // answer", never a fabricated status.
      return RemoteResponse.failed('transport-error');
    } finally {
      await bodyRead?.cancel();
    }
  }

  /// Releases the shared client so a timed-out or cancelled
  /// request cannot keep its socket half-read,
  /// and installs a fresh one for later requests.
  Future<void> _breakConnection() async {
    final stale = _client;
    _client = HttpClient();
    stale?.close(force: true);
  }

  /// Joins `RemoteRequest.path` and `RemoteRequest.query` below
  /// [endpoint] by PATH CONCATENATION — the mount-
  /// prefix semantics a host needs when the API is
  /// mounted inside its own server
  /// (`SPEC.md` amendment 22). `Uri.resolve` is deliberately
  /// NOT used: its directory semantics would DROP the endpoint's
  /// last path segment (an `/api/settings` endpoint
  /// plus `/operations` would answer `/api/operations`).
  /// A malformed base yields `null` rather than a guess.
  Uri? _resolve(RemoteRequest request) {
    final base = Uri.tryParse(endpoint);
    if (base == null || !base.hasScheme || !base.hasAuthority) return null;
    final tail = request.path.startsWith('/') ? request.path : '/${request.path}';
    final joined = base.replace(path: _joinPaths(base.path, tail));
    if (request.query.isEmpty) return joined;
    return joined.replace(queryParameters: {
      ...Uri.splitQueryString(joined.query),
      ...request.query,
    });
  }

  static String _joinPaths(String head, String tail) {
    final h = head.endsWith('/') ? head.substring(0, head.length - 1) : head;
    final t = tail.startsWith('/') ? tail.substring(1) : tail;
    if (h.isEmpty) return '/$t';
    if (t.isEmpty) return h;
    return '$h/$t';
  }

  /// Awaits [work] until the absolute [deadline] and until
  /// [cancel] completes, whichever first; a `null` deadline
  /// means no timeout.
  Future<T> _race<T>(Future<T> work, Future<void>? cancel, DateTime? deadline) {
    var future = work;
    if (deadline != null) {
      final remaining = deadline.difference(DateTime.now());
      future = future.timeout(remaining.isNegative ? Duration.zero : remaining);
    }
    if (cancel == null) return future;
    return Future.any([
      future,
      cancel.then<Never>((_) => throw const _RemoteCancelled()),
    ]);
  }
}

class _RemoteCancelled implements Exception {
  const _RemoteCancelled();
}
