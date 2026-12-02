/// Shared configuration and the request dispatcher both remote
/// profiles use.
library;

import 'package:aiset_core/aiset_core.dart';

import 'envelope_codec.dart';
import 'remote_transport.dart';

/// The bootstrap parameters of a remote profile (`SPEC.md`
/// amendment 11: mode, document id, endpoint and credentials are
/// passed when the runtime is created; bootstrap is no second
/// settings store).
final class AisetRemoteConfig {
  /// Creates one profile's configuration.
  AisetRemoteConfig({
    required this.transport,
    required this.base,
    required this.documentId,
    this.requestTimeout = const Duration(seconds: 10),
    this.limits = Limits.defaultProfile,
    Map<String, String> headers = const {},
  }) : headers = Map<String, String>.unmodifiable(headers) {
    if (documentId.isEmpty) {
      throw AisetFailure(AisetErrorCode.badRequest, 'The document id is empty');
    }
    if (base.isNotEmpty && !base.startsWith('/')) {
      throw AisetFailure(
          AisetErrorCode.badRequest,
          'The API base must be empty or a path starting with /');
    }
  }

  /// The transport seam every request goes through. A host injects
  /// the `dart:io` one via `createAisetHttpTransport()`,
  /// its own (for authentication or a mock), or the test fake.
  final RemoteTransport transport;

  /// The API base path, e.g. `/api/settings` — the default
  /// `base` of the baseline's `create_app`
  /// (`httpd.py:47-54`). It is a PATH joined below the
  /// transport's endpoint (origin plus any mount prefix
  /// the transport carries). `''` means "the transport's
  /// endpoint already includes the API base", and every
  /// request path is then just the route.
  final String base;

  /// The registered document this adapter addresses. The
  /// baseline service selects the stored file by it and never lets
  /// a client pick a path (`service.py:340-370 register`).
  final String documentId;

  /// The deadline for every request. A timed-out READ answers
  /// `STORAGE_ERROR`; a timed-out WRITE answers UNCERTAIN,
  /// never rejected (`SPEC.md` amendments 8 and 11).
  final Duration requestTimeout;

  /// The candidate-size bound enforced before anything is sent
  /// (the port's contract: an over-limit candidate is
  /// [AisetCommitStatus.rejected] and the backend is not
  /// touched, as in `aiset_storage_io`).
  final Limits limits;

  /// Headers added to every request — the host's auth/tenant
  /// material. They never enter a log or an
  /// audit payload (`SPEC.md` amendment 22: auth belongs to the
  /// transport integration, documented
  /// explicitly).
  final Map<String, String> headers;

  /// The joined request path below the transport's origin.
  String route(String suffix) {
    final trimmed = base.endsWith('/') ? base.substring(0, base.length - 1) : base;
    return '$trimmed${suffix.startsWith('/') ? suffix : '/$suffix'}';
  }
}

/// Issues envelope-shaped requests and hands the decoded
/// [RemoteAnswer] to the calling profile. The profiles own the
/// mapping from answer to port outcome; this class
/// owns only the request shape (method, route, JSON body,
/// timeout, headers) and the envelope codec call.
final class RemoteCaller {
  /// Binds to [config].
  const RemoteCaller(this.config);

  /// The profile configuration.
  final AisetRemoteConfig config;

  /// Sends one request with the configured timeout/headers and
  /// decodes the answer.
  ///
  /// The response is buffered under
  /// [Limits.maxBodySize]: an envelope answer is a service
  /// body, and the budget is enforced WHILE the transport
  /// reads, so an oversized answer never allocates itself first.
  Future<RemoteAnswer> ask(
    String method,
    String suffix, {
    Map<String, String> query = const {},
    Object? jsonBody,
    List<int>? bodyBytes,
    String contentType = 'application/json; charset=utf-8',
    Future<void>? cancel,
  }) async {
    final response = await sendGuarded(config,
        method: method,
        suffix: suffix,
        query: query,
        jsonBody: jsonBody,
        bodyBytes: bodyBytes,
        contentType: contentType,
        cancel: cancel,
        maxResponseBytes: config.limits.maxBodySize);
    return decodeEnvelope(response);
  }

  /// The READ mapping: the server's success map, or a
  /// thrown [AisetFailure].
  ///
  /// Rules, shared by both profiles and pinned by their tests:
  ///
  /// * the server's own error envelope propagates its STABLE
  ///   CODE unchanged (amendment 26) — `NOT_FOUND` for an
  ///   unregistered document, `STORAGE_ERROR` for an
  ///   absent-or-unreadable file, `SECRET_ACCESS_DENIED` for
  ///   a denied secret subtree;
  /// * an unreached answer throws `STORAGE_ERROR`
  ///   with the transport reason: availability is never
  ///   absence (`SPEC.md` amendment 11, STO-05);
  /// * a reached-but-malformed answer throws
  ///   `STORAGE_ERROR` too — bytes that do not follow the
  ///   contract are not data, and guessing would be the
  ///   same conflation.
  Map<String, Object?> readOrThrow(RemoteAnswer answer, String what) {
    switch (answer) {
      case RemoteAnswerOk(:final data):
        return data;
      case RemoteAnswerError(:final failure, :final unknownCode):
        throw unknownCode == null
            ? failure
            : AisetFailure(failure.code, failure.message,
                issues: failure.issues,
                detail: '${failure.detail ?? ''} [remote code $unknownCode]');
      case RemoteAnswerMalformed(:final unreached, :final reason):
        throw AisetFailure(
          AisetErrorCode.storageError,
          'The remote $what could not be read '
              '(${unreached ? 'the server was not reached' : 'malformed answer'})',
          detail: reason,
        );
    }
  }
}

/// Sends one request, containing a host transport that
/// violates the `send` never-throws rule: a thrown exception is
/// reported as a FAILED ROUND TRIP
/// (`RemoteResponse.failed('transport-error')`), the same class the
/// profiles already map a timeout to — a
/// stable-code failure, never a raw exception past the
/// port. Lives here (not on the config) so
/// both the JSON and raw document routes
/// share it.
///
/// [maxResponseBytes] is the CALLER's byte budget for the answer
/// (`proposal_1.md` #4): the transport enforces it while
/// reading and reports a breach as the
/// `kRemoteResponseTooLarge` failed round trip — never a
/// status — so an over-budget WRITE acknowledgement keeps the
/// profiles' existing uncertain-write mapping.
/// `null` (the default) sets no bound for a host transport that has
/// no budget to speak of.
Future<RemoteResponse> sendGuarded(
  AisetRemoteConfig config, {
  required String method,
  required String suffix,
  Map<String, String> query = const {},
  Object? jsonBody,
  List<int>? bodyBytes,
  String contentType = 'application/json; charset=utf-8',
  Map<String, String>? extraHeaders,
  Future<void>? cancel,
  int? maxResponseBytes,
}) async {
  try {
    return await config.transport.send(RemoteRequest(
      method: method,
      path: config.route(suffix),
      query: query,
      jsonBody: jsonBody,
      bodyBytes: bodyBytes,
      contentType: contentType,
      headers: {...config.headers, ...?extraHeaders},
      timeout: config.requestTimeout,
      cancel: cancel,
      maxResponseBytes: maxResponseBytes,
    ));
  } on Object {
    return RemoteResponse.failed('transport-error');
  }
}
