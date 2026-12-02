/// The injectable transport seam of `aiset_remote`.
///
/// `SPEC.md` amendment 22 binds the compatibility surface to the
/// Python backend's endpoints and JSON envelopes, not to any HTTP
/// library. This package therefore speaks through ONE interface,
/// [RemoteTransport.send], and carries zero third-party dependencies:
/// the profile classes are pure logic over request records, which is
/// what lets every test in `test/` run on the VM with no server and
/// no network at all (the fake transport models the executed baseline
/// contract, with `file:line` citations at every asserted behavior).
///
/// DECISION(transport-seam): the production transport is the
/// `dart:io` `HttpClient` behind a conditional-export leaf
/// (`transport_io.dart`, compiled only where
/// `dart.library.io` exists; the browser variant
/// `transport_stub.dart` fails loudly on use). Rationale, following
/// the in-tree precedent of `aiset_storage_web/lib/src/bindings/`:
/// the package stays pure Dart with ZERO HTTP package dependencies,
/// resolves and analyzes on every platform, and a browser build
/// still compiles; a `dart:io`-free host implements [RemoteTransport]
/// over its own platform calls and injects it. A conditional
/// IMPORT of a concrete class would force every platform to see
/// the same declaration; a conditional EXPORT of a factory does not.
library;

import 'dart:convert';

/// One remote call, in transport-neutral form.
final class RemoteRequest {
  /// Creates a request record.
  RemoteRequest({
    required this.method,
    required this.path,
    this.query = const {},
    this.jsonBody,
    this.bodyBytes,
    this.contentType = 'application/json; charset=utf-8',
    this.headers = const {},
    this.timeout,
    this.cancel,
    this.maxResponseBytes,
  });

  /// The HTTP method, upper case (`GET` / `POST` / `PUT` / `DELETE`).
  final String method;

  /// The path below the configured endpoint, starting with `/`.
  final String path;

  /// Query parameters. A transport URL-encodes them; a repeated key
  /// is not modeled because neither profile needs one.
  final Map<String, String> query;

  /// The JSON document to send as the body, or `null` when
  /// [bodyBytes] carries the body instead. A `List` encodes as a JSON
  /// array, a `Map` as an object.
  final Object? jsonBody;

  /// Raw request bytes (the `document_api` PUT sends the
  /// candidate's exact UTF-8 bytes, BOM included —
  /// `SPEC.md` amendment 3 source preservation). Mutually
  /// exclusive with [jsonBody].
  final List<int>? bodyBytes;

  /// The `Content-Type` for [bodyBytes]; the JSON body always
  /// sends `application/json; charset=utf-8` as the baseline's
  /// `_json` helper does (`httpd.py:366-369 + :25`).
  final String contentType;

  /// Extra request headers. Auth material is a host concern
  /// (`SPEC.md` amendment 22 puts auth, TLS, CORS and CSRF with the
  /// external host or transport integration); the adapters
  /// themselves never put a secret in here.
  final Map<String, String> headers;

  /// The deadline for this request. A transport that cannot meet it
  /// reports [RemoteResponse.transportCompleted] `false` with
  /// [RemoteResponse.transportFailure] naming a timeout — it MUST
  /// NOT invent a response.
  final Duration? timeout;

  /// An optional cancellation future: when it completes first, the
  /// transport aborts and reports [RemoteResponse.transportCompleted]
  /// `false`, exactly like a timeout, because a cancelled WRITE has
  /// the same indeterminate-outcome class (`SPEC.md` amendment 8:
  /// the state is re-read, the write is not repeated).
  final Future<void>? cancel;

  /// The largest response body this call may buffer, in bytes; `null`
  /// means the request sets no bound.
  ///
  /// The budget is enforced WHILE READING, so a response of unknown
  /// (chunked) length cannot make the transport allocate past
  /// it: the moment the running total would cross the budget the
  /// read stops and the answer is
  /// `RemoteResponse.failed([kRemoteResponseTooLarge])`. That is a
  /// FAILED ROUND TRIP like a timeout, never a fabricated status, so
  /// a WRITE whose acknowledgement was too large to read stays in the
  /// uncertain class of amendment 8 (re-read, do not repeat).
  ///
  /// DECISION(response-budget): the budget is the CALLER's policy, not
  /// the transport's, so the transport stays policy-free. The two
  /// profiles pass their own `Limits` byte bound: `maxFileSize` for
  /// the raw document route, `maxBodySize` for the envelope routes. A
  /// host transport that cannot enforce the bound says so by
  /// ignoring it; it MUST NOT then promise bounded memory.
  final int? maxResponseBytes;

  @override
  String toString() => 'RemoteRequest($method $path)';
}

/// The [RemoteResponse.transportFailure] name of a response body that
/// crossed [RemoteRequest.maxResponseBytes] while it was read.
///
/// It is a stable, value-free token: it names no byte count, no URL, no
/// header and never any part of the response, so it can
/// travel into an audit payload or a failure `detail` unchanged
/// (`SPEC.md` amendment 26: diagnostics carry no content or credentials).
const String kRemoteResponseTooLarge = 'response-too-large';

/// One remote answer, in transport-neutral form.
///
/// The two axes are deliberately separate: an HTTP answer EXISTS
/// independently of whether the transport established that the
/// request reached the server. The STO-05 rule of `SPEC.md`
/// amendment 11 (an unreachable backend is never an absent document)
/// depends on it: a [transportCompleted] `false` answer must never be
/// read as a server's 404, whatever a misbehaving proxy put in
/// [status].
final class RemoteResponse {
  /// Creates a transport-neutral answer.
  RemoteResponse._({
    required this.transportCompleted,
    this.status = 0,
    String? text,
    this.bodyBytes,
    this.headers = const {},
    this.transportFailure = '',
  }) : _bodyText = text;

  /// A server answered with [status] and this body.
  ///
  /// [bodyBytes] SHOULD carry the response bytes verbatim
  /// (the `document_api` routes need them for the
  /// BOM-exact revision, `SPEC.md` amendment 3); a transport that
  /// cannot provide them leaves it `null` and the
  /// raw-text routes then fail honestly rather than
  /// hashing a possibly-BOM-stripped string.
  ///
  /// [bodyText] is the decoded form for a transport that has it
  /// already; leaving it out means "derive it from
  /// [bodyBytes] on first use", which is what the native leaf does so
  /// that a raw byte response costs no second buffer and no
  /// unrequested UTF-8 decode.
  factory RemoteResponse.http(
    int status, {
    String? bodyText,
    List<int>? bodyBytes,
    Map<String, String> headers = const {},
  }) =>
      RemoteResponse._(
        transportCompleted: true,
        status: status,
        text: bodyText,
        bodyBytes: bodyBytes,
        headers: headers,
      );

  /// No server answered: [reason] names it (`timeout`,
  /// `connection-failed`, `cancelled`, `response-too-large`, …). It never
  /// contains response content or credentials.
  factory RemoteResponse.failed(String reason) =>
      RemoteResponse._(transportCompleted: false, transportFailure: reason);

  /// Whether the request verifiably completed a round trip with the
  /// server. `false` means the answer is NOT the server's.
  final bool transportCompleted;

  /// The HTTP status, when [transportCompleted].
  final int status;

  /// The response body decoded as UTF-8 text, when present. A
  /// transport that strips a leading BOM is fine HERE: the
  /// baseline's JSON answers never begin with a BOM, and
  /// BOM-prefixed DOCUMENT text travels inside JSON string
  /// values, where the character is an ordinary one.
  ///
  /// Decoded LAZILY from [bodyBytes] on first access when the
  /// transport did not decode it itself, so a consumer that only
  /// needs the bytes (the raw document route) never pays for a
  /// decoded copy of the whole body. `''` when there is neither text
  /// nor bytes. A malformed byte sequence becomes U+FFFD rather than
  /// throwing — reading text out of a body that is not valid
  /// UTF-8 is the caller's business, and the codec classifies it.
  String get bodyText =>
      _bodyText ??= bodyBytes == null ? '' : utf8.decode(bodyBytes!, allowMalformed: true);

  String? _bodyText;

  /// The exact response bytes, when the transport kept them.
  final List<int>? bodyBytes;


  /// Response headers, lowercase keys. The `document_api`
  /// conditional contract reads `ETag` from here
  /// (`test/document_profile_test.dart` pins the flow).
  final Map<String, String> headers;

  /// A short name for a [transportCompleted] `false` answer.
  final String transportFailure;

  /// The JSON document in [bodyText].
  ///
  /// Throws a [FormatException] for a body that is not JSON; the
  /// envelope codec classifies that as a storage error rather than
  /// reading it as data.
  Object? decodeJson() => jsonDecode(bodyText);

  @override
  String toString() => transportCompleted
      ? 'RemoteResponse($status)'
      : 'RemoteResponse(transport: $transportFailure)';
}

/// The one-method HTTP seam every adapter talks through.
///
/// A host may implement this itself — to add authentication, to
/// proxy, or to mock a backend in tests (see `fake_transport.dart`,
/// shipped in `lib/` so a host integration test can reuse it).
///
/// [send] MUST NOT throw for a transport failure: it returns the
/// [RemoteResponse] with [RemoteResponse.transportCompleted] `false`
/// instead, because the adapters distinguish "the server said
/// nothing" from "the server said 404" — that difference is what
/// keeps an offline app from seeding over a live document
/// (`SPEC.md` amendment 11, STO-05). A transport that cannot honor
/// [RemoteRequest.timeout] or [RemoteRequest.cancel] says so through
/// the same field; it never fakes completion.
abstract interface class RemoteTransport {
  /// Issues [request] and answers with the server's response, or
  /// with the [RemoteResponse] that says no server answered.
  Future<RemoteResponse> send(RemoteRequest request);
}
