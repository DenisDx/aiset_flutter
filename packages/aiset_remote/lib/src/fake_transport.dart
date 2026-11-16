/// The programmable fake HTTP host of `aiset_remote`'
/// tests, shipped in `lib/` so a HOST
/// integration test can fake the same contracts (the
/// `aiset_storage_web` package exports its fake
/// BACKENDS for exactly this reason).
///
/// The fake implements [RemoteTransport]: a route
/// table of `(method, path) -> handler`,
/// request recording for assertions, and the failure
/// injectors the profiles' tests need:
///
/// * [failTransport] — no server answered
///   ([RemoteResponse.failed]; the STO-05 class: an
///   unreachable backend, never a fake 404);
/// * timeout/cancellation ENFORCEMENT: when
///   a handler's answer is not ready within
///   [RemoteRequest.timeout] (or [RemoteRequest.cancel]
///   completes first), the fake answers
///   `RemoteResponse.failed('timeout'|'cancelled')`
///   itself — the same observable contract the
///   `dart:io` leaf implements, so the
///   profiles' uncertain-write paths are testable on the
///   VM with no server at all;
/// * [hang] — a route that only answers when
///   released, the model of a server that answers
///   LATER than the client gave up.
///
/// It is deliberately STUPID about aiset: every
/// baseline-shaped behavior (envelope keys, stable
/// codes, statuses) is encoded in the test files that
/// build routes from it, with `file:line`
/// citations to the executed baseline, so the fake
/// itself never asserts anything about Python.
library;

import 'dart:async';
import 'dart:convert';

import 'package:aiset_core/aiset_core.dart' show AisetErrorCode;

import 'remote_transport.dart';

/// One fake route: answers [request] with a response, or
/// throws to simulate a host-transport bug (a
/// THROWING route is a transport bug in the
/// fake, not the modeled "no server answered" —
/// use [AisetFakeTransport.failTransport] for that).
typedef FakeRoute = FutureOr<RemoteResponse> Function(RemoteRequest request);

/// A [RemoteTransport] that answers from a route table,
/// records everything it was asked, and enforces request
/// timeouts and cancellation.
final class AisetFakeTransport implements RemoteTransport {
  /// An empty fake: with [strictUnrouted] (the default)
  /// every request to an unregistered route is RECORDED
  /// in [unplanned] and answers as a FAILED round trip
  /// ([RemoteResponse.failed]) — the profiles then
  /// fail the operation as `STORAGE_ERROR` (read) or
  /// UNCERTAIN (write), so a test that expected success
  /// fails loudly on the OUTCOME, and a host that
  /// calls [send] directly can assert on [unplanned].
  /// It is never read as the fake's 404 as a
  /// server verdict.
  AisetFakeTransport({this.strictUnrouted = true});

  /// Whether unregistered routes fail the round trip
  /// (recorded in [unplanned]) instead of answering the
  /// baseline's unknown-route 404 envelope
  /// (`httpd.py:321 in-base / :148-150 outside base`).
  bool strictUnrouted;

  /// Requests received on an UNREGISTERED route
  /// (the strict-mode record; see
  /// [strictUnrouted]).
  final List<RemoteRequest> unplanned = [];

  final Map<String, FakeRoute> _routes = {};

  /// The requests this fake received, in order.
  final List<RemoteRequest> requests = [];

  /// Route one `(method, path)` pair. The path is the
  /// FULL request path (the profiles join the base before
  /// sending), so a route reads
  /// `('POST', '/api/settings/operations')`.
  void route(String method, String path, FakeRoute handler) {
    _routes[_key(method, path)] = handler;
  }

  /// Route a fixed [response].
  void reply(String method, String path, RemoteResponse response) =>
      route(method, path, (_) => response);

  /// Route a JSON `{"ok": true, …}` success envelope
  /// at [status].
  void replyJson(String method, String path, Map<String, Object?> envelope,
      {int status = 200}) {
    route(method, path, (_) => RemoteResponse.http(status, bodyText: jsonEncode(envelope)));
  }

  /// Route the baseline error envelope
  /// `{"ok": false, "error": {code, message, detail?, issues?}}`
  /// at [status] (default: the shared status table,
  /// `errors.py:28-47`).
  void replyError(String method, String path, String code, String message,
      {int? status, String? detail, List<Map<String, Object?>> issues = const []}) {
    final error = <String, Object?>{'code': code, 'message': message};
    if (issues.isNotEmpty) error['issues'] = issues;
    if (detail != null) error['detail'] = detail;
    replyJson(method, path, {
      'ok': false,
      'error': error,
    }, status: status ?? AisetErrorCode.statusOf(code));
  }

  /// Route a transport failure (no server answered): every
  /// request to `(method, path)` returns
  /// [RemoteResponse.failed] with [reason].
  void failTransport(String method, String path, String reason) {
    route(method, path, (_) => RemoteResponse.failed(reason));
  }

  /// Route a hang: the answer arrives only after
  /// [HangControl.release]. With a request timeout below the
  /// test's patience, the fake enforces it exactly like the
  /// production leaf: a failed round trip named
  /// `timeout`.
  HangControl hang(String method, String path) {
    final completer = Completer<RemoteResponse>();
    route(method, path, (_) => completer.future);
    return HangControl(completer);
  }

  /// The requests received SO FAR, excluding
  /// [requests]' tail growth races — a plain
  /// snapshot for assertions.
  List<RemoteRequest> get recorded => List<RemoteRequest>.unmodifiable(requests);

  @override
  Future<RemoteResponse> send(RemoteRequest request) async {
    requests.add(request);
    final handler = _routes[_key(request.method, request.path)];
    if (handler == null) {
      if (strictUnrouted) {
        unplanned.add(request);
        return RemoteResponse.failed(
            'unplanned-route: ${request.method} ${request.path} '
            '(planned:\n${_planned()})');
      }
      return RemoteResponse.http(404, bodyText: jsonEncode({
        'ok': false,
        'error': {'code': 'NOT_FOUND', 'message': 'Not found'},
      }));
    }
    final answered = Future<RemoteResponse>.value(handler(request));
    final timeout = request.timeout;
    if (timeout != null) {
      try {
        return await answered.timeout(timeout);
      } on TimeoutException {
        return RemoteResponse.failed('timeout');
      }
    }
    final cancel = request.cancel;
    if (cancel != null) {
      return await Future.any([
        answered,
        cancel.then<RemoteResponse>((_) => RemoteResponse.failed('cancelled')),
      ]);
    }
    return await answered;
  }

  String _planned() => [
        for (final key in _routes.keys) '  $key',
      ].join('\n');

  /// The full recorded request lines, for assertion messages.
  String get transcript => [
        for (final request in requests)
          '${request.method} ${request.path}'
              '${request.query.isEmpty ? '' : '?${request.query}'}',
      ].join('\n');
}

/// Handle to an [AisetFakeTransport.hang] route.
final class HangControl {
  /// Wraps the completer a hang route hands out.
  HangControl(this._completer);
  final Completer<RemoteResponse> _completer;

  /// Deliver [response] after the fact — the model of a
  /// server that answers LATER than the client gave up.
  void release(RemoteResponse response) {
    if (!_completer.isCompleted) _completer.complete(response);
  }
}

String _key(String method, String path) => '$method $path';
