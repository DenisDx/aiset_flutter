/// The token-supplying transport wrapper: reference
/// `spec_aiset_extensions.md` A-F3, the Dart analogue of
/// `TokenRemoteAdapter(get_token=…, on_unauthorized=relogin)`.
///
/// [TokenRemoteAdapter] is a [RemoteTransport] that wraps another
/// [RemoteTransport] and adds exactly two behaviors to it:
///
/// * it supplies the bearer credential on the way out;
/// * it runs the host's re-login/refresh flow on the server's
///   unauthorized verdict, once per session
///   ([TokenRemoteAdapter.send]).
///
/// It is ADDITIVE: the static [RemoteRequest.headers] escape hatch
/// keeps working, and no profile changes because of it. A profile
/// never knows whether the transport it was given is wrapped — which
/// is the whole point of the seam (`DECISION(transport-seam)`).
///
/// ## The credential stays the host's
///
/// `SPEC.md` amendment 22 and §22 put auth with "the external host or
/// transport integration": this adapter IS a transport
/// integration, so it MOVES a credential the host already holds — it
/// never OWNS one. Concretely:
///
/// * the token is read from [RemoteTokenProvider] per request and is
///   stored nowhere: no field, no cache, no memoized "current" value.
///   The only place the value exists outside the host is inside the
///   request handed to the inner transport, for as long as that request
///   lives;
/// * the value never enters an error, a message, a `detail`, a key, a
///   `toString` or any other diagnostic (SEC-01: a value's content
///   never appears in errors or logs);
/// * nothing is persisted: the adapter has no storage of any kind, and
///   the one bit of state it keeps is the flow flag, not data.
///
/// One consequence of that posture is worth naming for host tests:
/// the credential lives on the request it is sent with, so whoever
/// keeps the request keeps the credential. `AisetFakeTransport`
/// (`fake_transport.dart:141`) records every request it is handed
/// VERBATIM in `requests`, header map included, and its `transcript`
/// (`fake_transport.dart:179`) prints `METHOD PATH?query` lines only — so the fake does
/// not print a credential, but the recorded objects hold it. A
/// host integration test that runs this wrapper against a REAL backend
/// through that fake therefore retains credential-bearing
/// requests for the life of the fake: keep such a fake in test scope
/// and never serialize or dump `requests`.
///
/// A host that needs a cookie, another scheme or a per-route header
/// supplies it through [RemoteRequest.headers]; the precedence rule
/// below then applies. Concretely, `sendGuarded` (`config.dart`) builds
/// the incoming request's headers as
/// `{...AisetRemoteConfig.headers, ...extraHeaders}`, so a
/// static profile header or a per-route one outranks this
/// adapter: once any `Authorization` is on the request, rule (1)
/// applies and [RemoteTokenProvider] is not consulted for it.
///
/// ## Which header goes out
///
/// Exactly one `Authorization`-shaped decision, in this order:
///
/// 1. **the caller already supplied the header** (any case of
///    [TokenRemoteAdapter.headerName]) → the request is forwarded to
///    the inner transport UNCHANGED. The host's value wins verbatim;
///    the adapter neither overwrites it nor duplicates it, and it does
///    not consult [RemoteTokenProvider] for such a request at all.
///    Rationale: the static header map is the documented escape
///    hatch, and an adapter that silently replaced a host's credential
///    would make that hatch unusable;
/// 2. **[RemoteTokenProvider] answers a non-empty token** → one extra
///    header, `Authorization: Bearer <token>`: the value verbatim
///    behind the `Bearer ` scheme prefix the reference names. Every
///    other field of the request is forwarded unchanged. Today that
///    prefix is ALWAYS applied, under ANY configured
///    [TokenRemoteAdapter.headerName]: that knob changes the
///    header's NAME, never
///    its scheme, so a service that expects the raw value under
///    a custom header cannot be served by this knob;
/// 3. **[RemoteTokenProvider] answers `null` or an empty string** →
///    the header is **OMITTED**. It is not sent empty and not sent as a
///    bare `Bearer `: an unauthenticated call and a call carrying an
///    empty credential are different requests to a server, and A-F3's
///    rule is that the header is *omitted* when no token exists. An
///    empty string is therefore read as "no token", never as a
///    credential.
///
/// ## The unauthorized verdict, and the once-per-session rule
///
/// **A [RemoteResponse.transportFailure] is not a status.** A failed
/// round trip carries `transportCompleted` `false` and `status` 0, and
/// it MUST NOT start a re-login: "the server was unreachable" and
/// "the server refused this credential" have always been different
/// outcomes in this package (amendment 11, STO-05: an unreachable
/// backend is never read as a server verdict), and the same separation
/// holds for a refusal. The adapter therefore tests the COMPLETED
/// answer's status, and only
/// [TokenRemoteAdapter.unauthorizedStatus] (default 401) is
/// unauthorized.
///
/// On that verdict the adapter:
///
/// 1. marks the session spent FIRST, then awaits
///    [RemoteUnauthorizedHandler]. The ordering is pinned on purpose:
///    marking after the call would let a re-entrant send — a login flow
///    that itself reads or writes settings through this same
///    adapter — start a second flow, i.e. a loop;
/// 2. resends the request once, through the same token-supplying path,
///    so a token the flow just installed is used. The retry is NOT
///    re-checked: if it is unauthorized again, that answer is returned
///    as it came. One flow and one retry per session — a server that
///    keeps refusing must not be looped at;
/// 3. returns any other status (400, 403, 404, 409, 500, …) verbatim:
///    it is a server verdict the profiles already know how to classify,
///    and re-logging in over it would destroy that verdict.
///
/// **A "session" for this adapter is one instance.** The reference
/// pins the count ("triggered exactly once per session on 401") and
/// names no session object; the instance is the natural boundary — it
/// is created with the transport it wraps, lives as long as that
/// connection configuration does, and is the smallest unit that can
/// hold the flag. Both consequences are pinned by tests:
///
/// * N consecutive unauthorized responses on one instance → the
///   handler has been called EXACTLY ONCE, and every answer
///   after the first is the server's own, unmodified;
/// * a fresh instance is a fresh session and may run the flow once
///   again. A host that re-authenticates deliberately (a user action, a
///   new login epoch) builds a new adapter; there is deliberately no
///   public reset, because an unbounded "reset and try again" would
///   reproduce the loop the cap exists to prevent.
///
/// **The failure mode of that boundary, stated plainly:** once the flow
/// has run, THIS INSTANCE never runs it again for the rest of its
/// life — there is no re-arm, no expiry and no reset. A host whose
/// credential expires MORE THAN ONCE per process lifetime therefore
/// degrades: the second expiry is answered by the server's own 401,
/// forwarded unchanged, and the flow is not started. Such a host
/// must build a new adapter for each login epoch (which is exactly
/// what a re-login through the host's own setup code does).
///
/// Once the flag is spent the adapter keeps calling
/// [RemoteTokenProvider] on every request: the flag caps the FLOW, not
/// the token. A host whose refresh path installs a new token into its
/// own store is therefore served by the very next request, with no flow
/// involved — out-of-band refresh is unaffected by the spent
/// flag, precisely because the token is re-read per request.
///
/// The flow is TRANSPORT-WIDE, not per credential: the flag belongs to
/// the instance, so a request that carries the caller's own
/// [TokenRemoteAdapter.headerName] (rule 1 above) can still consume the
/// single re-login
/// of this instance when the server answers unauthorized, and
/// its retry is the request re-supplied byte-identically.
/// Consuming the cap on a request the adapter did not authenticate is a
/// deliberate consequence of putting the cap on the transport: the
/// alternative, a per-credential allowance, would let one
/// refusing server be looped at once per distinct credential.
///
/// ## Platform
///
/// Pure Dart over the [RemoteTransport] interface: no `dart:io`, no
/// conditional import, no Flutter. It therefore compiles into a browser
/// build and wraps whatever transport that build injects. What it
/// cannot do is make the non-`dart:io` stub leaf (`transport_stub.dart`)
/// work: that leaf throws by design, and a wrapper around a throwing
/// transport still throws — the adapter adds no platform branch of
/// its own, so a browser host must inject its own
/// `fetch`-based transport exactly as it does without the wrapper.
///
/// Verification status of this path: the adapter's suite is
/// platform-free and runs green on the VM (`dart test`) and under a JS
/// runtime (`dart test -p node`), and the web build is compile-proven with
/// `dart compile js` against the flutter web platform. A
/// REAL browser run of the wrapper over a host `fetch` transport is
/// UNVERIFIED in this environment and is reported as a gap, not claimed as
/// coverage.
library;

import 'dart:async';

import 'package:aiset_core/aiset_core.dart' show AisetErrorCode, AisetFailure;

import 'remote_transport.dart';

/// The header [TokenRemoteAdapter] supplies and looks for by default:
/// the standard bearer-credential header.
const String kRemoteAuthorizationHeader = 'Authorization';

/// The status [TokenRemoteAdapter] reads a refused credential from by
/// default: HTTP 401 Unauthorized.
const int kRemoteUnauthorizedStatus = 401;

/// Answers the caller's current bearer token, or `null` when there is
/// none.
///
/// Called once per outgoing request, including the retry after the flow
/// has run, so a token the host installed in the meantime is picked up.
/// Answer `null` (or an empty string) rather than `' '` or `'Bearer'`
/// when no credential exists: that is what makes the adapter omit the
/// header instead of sending a non-credential.
///
/// A provider that THROWS propagates out of
/// [TokenRemoteAdapter.send] like any other host-callback exception: the
/// adapter cannot classify a credential it never received, and
/// inventing an unauthenticated request to cover for the failure
/// would send a request the host did not ask for.
typedef RemoteTokenProvider = String? Function();

/// Runs the host's configured re-login/refresh flow.
///
/// The adapter calls it at most once per instance, awaits it, and never
/// inspects or reports what it does. Returning normally means "the flow
/// ran"; it does NOT mean a token now exists — the adapter re-reads
/// [RemoteTokenProvider] for the retry and forwards whatever the server
/// then answers, so a login that failed silently surfaces as the
/// server's own verdict rather than as a fabricated success. A flow
/// that THROWS propagates: a broken login step is not the server's
/// verdict, and swallowing it would report a transport outcome that
/// never happened.
typedef RemoteUnauthorizedHandler = FutureOr<void> Function();

/// A [RemoteTransport] that supplies a bearer token and runs a
/// re-login/refresh flow exactly once per session on an unauthorized
/// verdict (reference A-F3).
///
/// See the library doc for the full contract: header precedence, the
/// omission rule, what counts as unauthorized, the session boundary and
/// the credential posture.
///
/// ```dart
/// final transport = TokenRemoteAdapter(
///   inner: createAisetHttpTransport(endpoint: endpoint),
///   getToken: () => auth.token(),
///   onUnauthorized: auth.relogin,
/// );
/// ```
final class TokenRemoteAdapter implements RemoteTransport {
  /// Wraps [inner] with the host's [getToken] and [onUnauthorized].
  ///
  /// The adapter holds references to those two callbacks and to
  /// [inner]; it holds no credential of its own.
  ///
  /// [unauthorizedStatus] and [headerName] exist for a host behind a
  /// gateway that spells the verdict differently (407 for a
  /// proxy-authentication contract, or a custom header name). The status
  /// comparison is EXACT: the adapter never infers an authorization
  /// problem from a status family, because 403 is a decision and 401 is
  /// a credential.
  ///
  /// Both are validated at RUNTIME, the way this package validates its
  /// other PUBLIC configuration — `config.dart:24-31` throws
  /// [AisetFailure]s for an empty document id and a malformed
  /// base — and not with an `assert` the way an internal invariant is
  /// (`transport_io.dart:83`). The distinction is what decides it:
  /// these two values are POLICY the host supplies, and an assert is
  /// compiled out of a release build, which is exactly where a browser
  /// host injects its own transport and its own idea of a
  /// status.
  TokenRemoteAdapter({
    required this.inner,
    required this.getToken,
    required this.onUnauthorized,
    this.unauthorizedStatus = kRemoteUnauthorizedStatus,
    this.headerName = kRemoteAuthorizationHeader,
  }) {
    if (unauthorizedStatus <= 0) {
      throw AisetFailure(
        AisetErrorCode.badRequest,
        'The unauthorized status must be a real HTTP status: 0 is this '
            'package\'s marker for "no server answered"',
      );
    }
    if (headerName.isEmpty) {
      throw AisetFailure(
        AisetErrorCode.badRequest,
        'The credential header name must not be empty',
      );
    }
  }

  /// The transport every request is actually sent through.
  final RemoteTransport inner;

  /// The host's current credential, read once per outgoing request.
  final RemoteTokenProvider getToken;

  /// The host's configured re-login/refresh flow.
  final RemoteUnauthorizedHandler onUnauthorized;

  /// The one status that triggers [onUnauthorized].
  final int unauthorizedStatus;

  /// The header [getToken] is supplied under, and whose presence means
  /// the caller authenticated this request itself.
  final String headerName;

  /// Whether THIS SESSION has already started the flow.
  ///
  /// Set before [onUnauthorized] is called and never cleared: this one
  /// bit is the adapter's entire state.
  bool _flowStarted = false;

  /// The lowercase form of [headerName], for the caller-supplied check.
  late final String _headerKey = headerName.toLowerCase();

  /// Sends [request] through [inner] with the bearer header attached
  /// where the contract calls for it.
  ///
  /// On the unauthorized verdict, see the library doc: the flag is set
  /// first, [onUnauthorized] is awaited, the request is resent once, and
  /// the retry's answer is returned as it came.
  ///
  /// Like every [RemoteTransport] it reports a failed round trip
  /// through [RemoteResponse.transportFailure] instead of throwing — and,
  /// also like every transport, a failed round trip is never read as a
  /// status. It does NOT contain an exception thrown by a host transport
  /// that breaks that rule: containment belongs to `sendGuarded`
  /// (`config.dart`), the one place that turns a raw exception into the
  /// `transport-error` failed round trip, and a wrapper that swallowed it
  /// here would invent an outcome the server never gave.
  @override
  Future<RemoteResponse> send(RemoteRequest request) async {
    final answer = await inner.send(_supplyToken(request));
    if (!_isUnauthorized(answer) || _flowStarted) return answer;
    // Mark BEFORE calling: a login flow that itself sends a
    // request through this instance must not start a second flow.
    _flowStarted = true;
    await onUnauthorized();
    return inner.send(_supplyToken(request));
  }

  /// Whether [answer] is the server's own refused-credential verdict.
  ///
  /// Both halves are written out even though today's two
  /// [RemoteResponse] factories make the second imply the first
  /// (`RemoteResponse.failed` always carries status 0): the rule this
  /// adapter has to encode is "only the server's status
  /// counts", and the contract it is enforcing is the one
  /// `remote_transport.dart:124-132` states — "a
  /// [transportCompleted] `false` answer must never be read as a
  /// server's 404, whatever a misbehaving proxy put in [status]"
  /// (STO-05, `SPEC.md` amendment 11). A failed round trip that
  /// carried a 401 in its status field is exactly that case, and
  /// the status test alone would send it to the flow.
  bool _isUnauthorized(RemoteResponse answer) =>
      answer.transportCompleted && answer.status == unauthorizedStatus;

  /// [request] with the bearer header added, or [request] unchanged when
  /// the caller supplied the header or no token exists.
  ///
  /// COUPLING: the [RemoteRequest] literal below is a hand-written
  /// copy, so it must name EVERY field of the record — a field
  /// added to `RemoteRequest` later would otherwise be dropped silently
  /// from every request that carries a token (the first
  /// send and the retry alike), and the copy would only be
  /// "the request plus a header" for today's field set. That is
  /// what `token_remote_adapter_test.dart`'s
  /// 'the forwarded request covers EVERY field the constructor takes'
  /// checks: it enumerates the constructor's parameter list at runtime
  /// and fails when the copy stops covering one of
  /// those names.
  RemoteRequest _supplyToken(RemoteRequest request) {
    // (1) The caller's own header wins verbatim, so the documented
    // escape hatch survives being wrapped, and getToken is not consulted.
    if (_callerSupplied(request.headers)) return request;
    final token = getToken();
    // (3) No token, or an empty string standing for none: omit.
    if (token == null || token.isEmpty) return request;
    // (2) One extra header; every other field is forwarded as it came.
    return RemoteRequest(
      method: request.method,
      path: request.path,
      query: request.query,
      jsonBody: request.jsonBody,
      bodyBytes: request.bodyBytes,
      contentType: request.contentType,
      headers: <String, String>{
        ...request.headers,
        headerName: 'Bearer $token',
      },
      timeout: request.timeout,
      cancel: request.cancel,
      maxResponseBytes: request.maxResponseBytes,
    );
  }

  /// Whether [headers] already carries [headerName] under any case.
  bool _callerSupplied(Map<String, String> headers) {
    for (final name in headers.keys) {
      if (name.toLowerCase() == _headerKey) return true;
    }
    return false;
  }

  /// Names the wrapper and its policy. The token is read per request and
  /// is never part of this representation.
  @override
  String toString() =>
      'TokenRemoteAdapter($headerName, unauthorizedStatus: $unauthorizedStatus)';
}
