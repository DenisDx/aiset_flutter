/// `spec_aiset_extensions.md` A-F3: the token-supplying remote
/// adapter, pinned against a SCRIPTED transport.
///
/// The fake is the established one in this package —
/// [AisetFakeTransport] from `lib/src/fake_transport.dart`, which
/// `service_profile_test.dart`, `document_profile_test.dart` and
/// `test_utils/fake_document_server.dart` all drive the seam through —
/// so the wrapper is tested through the same transport the
/// profiles are. Onto it this file mounts [_script]: fixed
/// responses consumed in order, the LAST one repeating, so "N consecutive
/// 401s" is one scripted entry plus a counted request loop. No timer, no
/// wall clock, no socket, no randomness.
///
/// [AisetFakeTransport.requests] records every outgoing request WITH its
/// header map, so the header pins (omitted / supplied verbatim /
/// caller-supplied wins) OBSERVE the request that reached the transport
/// instead of inferring it from an adapter-side call count. The credential
/// posture is pinned too: the host owns the token, the adapter reads it per
/// request, and the value appears in no diagnostic (SEC-01).
library;

import 'dart:async';
import 'dart:convert';

import 'package:aiset_core/aiset_core.dart';
import 'package:aiset_remote/aiset_remote.dart';
import 'package:test/test.dart';

import 'test_utils/fake_document_server.dart';
import 'test_utils/fake_smart_server.dart';

/// The path [_request] addresses, and the route every script here is wired at.
const String _path = '/api/document';

/// The stored text and the candidate of the `aiset_service`
/// composition group: the same pair `service_profile_test.dart`
/// drives, so the batch the planner emits is a one-token `set`.
const String _serviceText = '{\n    "a": "one"\n}';
const String _serviceCandidate = '{\n    "a": "two"\n}';

/// The host's credential for these tests: a distinctive value, so
/// a leak into a diagnostic or a wrong header spelling would show.
const String _credential = 'TkN-AbC_123~x.y';

/// The host side of the A-F3 contract: it holds the token and the login flow,
/// and the adapter reaches it only through [read] and [rel].
///
/// [tokenReads] and [flowRuns] are counters. Neither observes the token's
/// VALUE, so counting them cannot leak it.
class _HostAuth {
  _HostAuth({this.token});

  /// The current credential, or `null` while signed out.
  String? token;

  /// How many times the adapter asked for a token.
  int tokenReads = 0;

  /// How many times the adapter ran the re-login/refresh flow.
  int flowRuns = 0;

  /// Answers the token and counts the read.
  String? read() {
    tokenReads++;
    return token;
  }

  /// The configured re-login flow: it counts, and installs [fresh] as the new
  /// credential when one is given.
  void Function() rel({String? fresh}) => () {
        flowRuns++;
        if (fresh != null) token = fresh;
      };
}

/// An [AisetFakeTransport] whose `(method, path)` route answers [answers] in
/// order and then repeats the LAST entry forever.
///
/// This is the scripted, deterministic half; the recording half is the
/// package's own fake, which keeps the request (headers included) in
/// [AisetFakeTransport.requests].
AisetFakeTransport _script(List<RemoteResponse> answers,
    {String method = 'GET', String path = _path}) {
  final fake = AisetFakeTransport();
  var consumed = 0;
  fake.route(method, path, (_) {
    final answer = answers[consumed < answers.length ? consumed : answers.length - 1];
    consumed++;
    return answer;
  });
  return fake;
}

/// A request of the shape a profile sends.
RemoteRequest _request({Map<String, String> headers = const {}}) =>
    RemoteRequest(method: 'GET', path: _path, headers: headers);

/// Wraps [inner] with [auth]'s callbacks, with the package defaults unless a
/// test overrides one.
TokenRemoteAdapter _wrap(
  RemoteTransport inner, {
  required _HostAuth auth,
  int status = kRemoteUnauthorizedStatus,
  String header = kRemoteAuthorizationHeader,
}) =>
    TokenRemoteAdapter(
      inner: inner,
      getToken: auth.read,
      onUnauthorized: auth.rel(),
      unauthorizedStatus: status,
      headerName: header,
    );

/// The names in [headers] that ARE the credential header, under any case.
///
/// Empty means the header was OMITTED (acceptance (a)); exactly one entry
/// means "supplied, and not duplicated".
Iterable<String> _credentialNames(Map<String, String> headers,
        {String name = 'Authorization'}) =>
    headers.keys.where((key) => key.toLowerCase() == name.toLowerCase());

/// ---------------------------------------------------------------------
/// The P6A-07 field-coverage machinery.
///
/// `_supplyToken` writes its [RemoteRequest] copy out field by field, so a
/// field added to the record later would be dropped from the forwarded
/// request SILENTLY. Two halves defend that, and neither
/// alone is enough:
///
/// * the [typedef] below plus its typed assignment is the
///   COMPILE-TIME half: renaming, retyping or removing a covered
///   parameter makes `dart analyze` fail. It CANNOT catch an
///   ADDED parameter, because a function type with fewer named parameters is
///   assignable from one with more (measured here, not assumed: a typedef
///   missing one parameter analyzes clean);
/// * the runtime half enumerates the CONSTRUCTOR's own signature
///   and compares the forwarded request against the original field by
///   field, so an added parameter goes red. It is reflection-free: it
///   reads `runtimeType.toString()` of the constructor tear-off and
///   `Function.apply`, both measured to work on the VM, under DDC
///   (`dart test -p node`) and under dart2js — and dart2js keeps the
///   named-parameter spellings even at `-O4`, where the TYPE names in that
///   same string are minified.
///
/// A name list copied out of the source would catch nothing, so the list
/// here is DERIVED from the constructor, and any name the pin cannot
/// supply a value for, or cannot read back, THROWS rather than being
/// skipped.
/// ---------------------------------------------------------------------

/// Today's [RemoteRequest] constructor, spelled out as a type.
///
/// The assignment under it is the compile-time half of the P6A-07 defense:
/// it stops compiling if a covered parameter is renamed, retyped or removed.
typedef _RemoteRequestConstructor = RemoteRequest Function({
  required String method,
  required String path,
  Map<String, String> query,
  Object? jsonBody,
  List<int>? bodyBytes,
  String contentType,
  Map<String, String> headers,
  Duration? timeout,
  Future<void>? cancel,
  int? maxResponseBytes,
});

/// The [RemoteRequest] constructor under [_RemoteRequestConstructor]:
/// assignment-checked against the typedef above.
_RemoteRequestConstructor _remoteRequestCtor = RemoteRequest.new;

/// The named parameters of the [RemoteRequest] constructor, read from that
/// constructor's own runtime signature.
///
/// Declaration order differs between the VM and the JS backends, so nothing
/// here depends on order. Throws when the signature cannot be read: an
/// empty list would make every check built on it vacuous.
List<String> _constructorNames() {
  final signature = _remoteRequestCtor.runtimeType.toString();
  final open = signature.indexOf('{');
  final close = signature.lastIndexOf('}');
  if (open < 0 || close <= open) {
    throw StateError('cannot read the RemoteRequest signature: $signature');
  }
  // Split on top-level commas only: `Map<String, String>` has one inside it.
  final parts = <String>[];
  var depth = 0;
  final buffer = StringBuffer();
  for (final char in signature.substring(open + 1, close).split('')) {
    if (char == '<' || char == '(') depth++;
    if (char == '>' || char == ')') depth--;
    if (char == ',' && depth == 0) {
      parts.add(buffer.toString());
      buffer.clear();
    } else {
      buffer.write(char);
    }
  }
  parts.add(buffer.toString());
  return [
    for (final part in parts) part.trim().substring(part.trim().lastIndexOf(' ') + 1),
  ];
}

/// The probe value for constructor parameter [name]: chosen so it is NEVER
/// equal to that parameter's own default, because a dropped field is only
/// observable if the copy differs from the default.
///
/// The `default` branch is the tripwire for a parameter this pin has never
/// heard of: it throws, so the case fails, instead of quietly testing
/// one field fewer.
Object? _probeValue(String name) => switch (name) {
      'method' => 'PATCH',
      'path' => _path,
      'query' => const {'probe': 'query'},
      'jsonBody' => const <String, Object?>{'probe': 'json'},
      'bodyBytes' => const [0x01, 0x02],
      'contentType' => 'application/x-aiset-probe',
      'headers' => const {'X-Probe': 'header'},
      'timeout' => const Duration(seconds: 3),
      'cancel' => Completer<void>().future,
      'maxResponseBytes' => 4096,
      _ => throw StateError(
          'the RemoteRequest constructor took a parameter "$name" this pin cannot '
          'supply: TokenRemoteAdapter._supplyToken and this file must both learn '
          'it'),
    };

/// The value of field [name] of [request], read back through the record's
/// public API.
///
/// The `default` branch is the other half of the tripwire: a parameter with
/// no readable field of the same name fails the pin loudly.
Object? _fieldOf(RemoteRequest request, String name) => switch (name) {
      'method' => request.method,
      'path' => request.path,
      'query' => request.query,
      'jsonBody' => request.jsonBody,
      'bodyBytes' => request.bodyBytes,
      'contentType' => request.contentType,
      'headers' => request.headers,
      'timeout' => request.timeout,
      'cancel' => request.cancel,
      'maxResponseBytes' => request.maxResponseBytes,
      _ => throw StateError('RemoteRequest exposes no field named "$name": the '
          'field-coverage pin must learn where to read it'),
    };

void main() {
  group('the token on the way out', () {
    test('no token: the outgoing request carries NO Authorization header at all', () async {
      final auth = _HostAuth();
      final fake = _script([RemoteResponse.http(200, bodyText: '{}')]);

      final answer = await _wrap(fake, auth: auth).send(_request());

      expect(answer.status, 200);
      expect(fake.requests, hasLength(1));
      final sent = fake.requests.single;
      // Absent — not present-and-empty, and not a bare "Bearer ".
      expect(_credentialNames(sent.headers), isEmpty,
          reason: 'A-F3: the Authorization header is omitted when no token exists');
      expect(sent.headers.containsKey('Authorization'), isFalse);
      expect(sent.headers.containsValue(''), isFalse);
      expect(sent.headers.containsValue('Bearer '), isFalse);
      expect(sent.headers, isEmpty);
      // The adapter DID ask the host, so the omission is a decision and not a
      // wrapper that never consulted the credential.
      expect(auth.tokenReads, 1);
    });

    test('an empty-string token is no token: the header is omitted, never sent as "Bearer "',
        () async {
      final auth = _HostAuth(token: '');
      final fake = _script([RemoteResponse.http(200, bodyText: '{}')]);

      await _wrap(fake, auth: auth).send(_request());

      expect(_credentialNames(fake.requests.single.headers), isEmpty);
    });

    test('a token: the header is "Bearer <token>" verbatim, under the standard name', () async {
      final auth = _HostAuth(token: _credential);
      final fake = _script([RemoteResponse.http(200, bodyText: '{}')]);

      await _wrap(fake, auth: auth).send(_request());

      final sent = fake.requests.single;
      expect(sent.headers['Authorization'], 'Bearer $_credential');
      expect(_credentialNames(sent.headers), ['Authorization'],
          reason: 'exactly one credential header, spelled as the standard spells it');
      expect(auth.tokenReads, 1);
    });

    test('the token is read per request, never cached: a rotated credential goes out next time',
        () async {
      final auth = _HostAuth(token: 'tkn-1');
      final fake = _script([RemoteResponse.http(200, bodyText: '{}')]);
      final wrapped = _wrap(fake, auth: auth);

      await wrapped.send(_request());
      auth.token = 'tkn-2'; // the host rotated it on its own: no flow involved
      await wrapped.send(_request());

      expect(fake.requests[0].headers['Authorization'], 'Bearer tkn-1');
      expect(fake.requests[1].headers['Authorization'], 'Bearer tkn-2');
      expect(auth.tokenReads, 2);
      expect(auth.flowRuns, 0);
    });

    test('a credential the host withdrew is really gone: the adapter kept no copy', () async {
      // The other half of "the adapter stores nothing": it is not enough
      // to read the token per request, it must not have kept a
      // second one. Signing out has to reach the wire.
      final auth = _HostAuth(token: _credential);
      final fake = _script([RemoteResponse.http(200, bodyText: '{}')]);
      final wrapped = _wrap(fake, auth: auth);

      await wrapped.send(_request());
      auth.token = null; // the host signed out
      await wrapped.send(_request());

      expect(fake.requests[0].headers['Authorization'], 'Bearer $_credential');
      expect(_credentialNames(fake.requests[1].headers), isEmpty,
          reason: 'no cached token may survive the host signing out');
      expect(auth.tokenReads, 2);
    });

    test('a caller-supplied Authorization wins verbatim: not overwritten, not duplicated, not '
        'consulted', () async {
      final auth = _HostAuth(token: _credential);
      final fake = _script([RemoteResponse.http(200, bodyText: '{}')]);

      await _wrap(fake, auth: auth).send(_request(headers: {'Authorization': 'Basic dXNlcjp4'}));

      final sent = fake.requests.single;
      // The static header map is the documented escape hatch
      // (`AisetRemoteConfig.headers`, and the auth posture stated in
      // `transport_io.dart`): a host that authenticated the request itself is
      // forwarded UNCHANGED.
      expect(sent.headers['Authorization'], 'Basic dXNlcjp4');
      expect(_credentialNames(sent.headers), ['Authorization'],
          reason: 'kept, not added alongside as a second credential header');
      // Counting the reads is what proves the header decision was made WITHOUT
      // consulting the token.
      expect(auth.tokenReads, 0);
    });

    test('a caller-supplied credential header is recognised under any case', () async {
      final auth = _HostAuth(token: _credential);
      final fake = _script([RemoteResponse.http(200, bodyText: '{}')]);

      await _wrap(fake, auth: auth).send(_request(headers: {'AUTHORIZATION': 'Bearer host-set'}));

      final sent = fake.requests.single;
      expect(sent.headers['AUTHORIZATION'], 'Bearer host-set');
      expect(_credentialNames(sent.headers), ['AUTHORIZATION'],
          reason: 'no second header under the default spelling');
      expect(auth.tokenReads, 0);
    });

    test('a caller-supplied header that is NOT the credential header does not suppress the token',
        () async {
      final auth = _HostAuth(token: _credential);
      final fake = _script([RemoteResponse.http(200, bodyText: '{}')]);

      await _wrap(fake, auth: auth).send(_request(headers: {'X-Tenant': 't7'}));

      final sent = fake.requests.single;
      expect(sent.headers['X-Tenant'], 't7', reason: 'the wrapper is additive');
      expect(sent.headers['Authorization'], 'Bearer $_credential');
    });

    test('every other field of the request is forwarded unchanged', () async {
      final auth = _HostAuth(token: _credential);
      final fake = _script([RemoteResponse.http(200, bodyText: '{}')]);
      final bytes = [0xFE, 0xFF, 0x41];
      final cancel = Completer<void>();
      final original = RemoteRequest(
        method: 'PUT',
        path: _path,
        query: const {'document': 'd'},
        bodyBytes: bytes,
        contentType: 'application/octet-stream',
        headers: const {'If-Match': '"rev-1"'},
        timeout: const Duration(seconds: 30),
        cancel: cancel.future,
        maxResponseBytes: 4096,
      );

      await _wrap(fake, auth: auth).send(original);

      final sent = fake.requests.single;
      expect(identical(sent, original), isFalse, reason: 'adding a header builds a new record');
      expect(sent.method, 'PUT');
      expect(sent.path, _path);
      expect(sent.query, {'document': 'd'});
      expect(sent.jsonBody, isNull);
      expect(identical(sent.bodyBytes, bytes), isTrue,
          reason: 'the exact bytes are forwarded, not a copy: a BOM-bearing '
              'candidate must hash the same on the server');
      expect(sent.contentType, 'application/octet-stream');
      expect(sent.headers['If-Match'], '"rev-1"', reason: 'the profile\'s own condition survives');
      expect(sent.timeout, const Duration(seconds: 30));
      expect(identical(sent.cancel, cancel.future), isTrue);
      expect(sent.maxResponseBytes, 4096, reason: 'the caller\'s response budget survives');
    });

    test('the forwarded request covers EVERY field the constructor takes', () async {
      // P6A-07: `_supplyToken` writes its RemoteRequest copy out field by
      // field, so a field added to the record later would be dropped
      // SILENTLY — the request the wrapper retries with would quietly stop
      // being the caller's request. The field list is DERIVED from the
      // constructor's own runtime signature (`_constructorNames`), so a new
      // parameter lands here without anyone editing this case and then goes
      // red twice over: first because `_probeValue` refuses an unknown name,
      // then — once the pin has been taught the field but the hand-written
      // copy has not — because the forwarded request answers that field's
      // DEFAULT where the original answers the probe value. Every probe value
      // is therefore deliberately different from its parameter's default, or
      // a dropped field would be invisible.
      //
      // `jsonBody` and `bodyBytes` are exclusive by contract (the same
      // invariant `transport_io.dart:83` asserts), so one round carries raw
      // bytes and the other a JSON document: together they cover every field.
      final names = _constructorNames();
      // Anti-vacuity floor for the signature parse: an empty or garbage list
      // would make the loop below check nothing.
      expect(names, containsAll(<String>['method', 'path']),
          reason: 'the derived list must be real parameter names, got $names');

      for (final useJsonBody in const [false, true]) {
        final auth = _HostAuth(token: _credential);
        final named = <Symbol, Object?>{for (final name in names) Symbol(name): _probeValue(name)};
        named.remove(useJsonBody ? #bodyBytes : #jsonBody);
        final original =
            Function.apply(_remoteRequestCtor, const [], named) as RemoteRequest;
        final fake = _script([RemoteResponse.http(200, bodyText: '{}')],
            method: original.method, path: original.path);

        final answer = await _wrap(fake, auth: auth).send(original);

        expect(answer.status, 200, reason: 'the probe request was routed');
        expect(fake.unplanned, isEmpty);
        final sent = fake.requests.single;
        expect(identical(sent, original), isFalse,
            reason: 'the copy path must actually run: a token always exists '
                'on this round, so forwarding the same object would make every '
                'field check below vacuous');
        for (final name in names) {
          // The header map is the one field the wrapper is meant to
          // change; it is compared just below.
          if (name == 'headers') continue;
          expect(_fieldOf(sent, name), equals(_fieldOf(original, name)),
              reason: 'the field "$name" was dropped by the hand-written copy in '
                  '_supplyToken (body carrier: ${useJsonBody ? 'jsonBody' : 'bodyBytes'})');
        }
        expect(sent.headers, equals({...original.headers, 'Authorization': 'Bearer $_credential'}),
            reason: 'the caller\'s header map plus exactly one credential header');
      }
    });

    test('the token never reaches a diagnostic: neither the adapter nor the request names the '
        'value', () async {
      final auth = _HostAuth(token: _credential);
      final fake = _script([RemoteResponse.http(200, bodyText: '{}')]);
      final wrapped = _wrap(fake, auth: auth);

      await wrapped.send(_request());

      final diagnostics = [
        wrapped.toString(),
        for (final r in fake.requests) r.toString(),
        fake.transcript,
      ];
      for (final text in diagnostics) {
        expect(text, isNot(contains(_credential)), reason: 'SEC-01: no value in a diagnostic');
        expect(text, isNot(contains('Bearer')), reason: 'not even the credential shape');
      }
      expect(wrapped.toString(), contains('TokenRemoteAdapter'));
      expect(auth.token, _credential,
          reason: 'the host still owns it: nothing was copied into the adapter');
    });
  });

  group('the unauthorized verdict', () {
    test('401 runs the configured re-login flow, and the outcome follows the flow instead of '
        'being a plain failure', () async {
      final auth = _HostAuth();
      final fake = _script([
        RemoteResponse.http(401, bodyText: 'login required'),
        RemoteResponse.http(200, bodyText: '{}'),
      ]);

      final answer = await _wrap(fake, auth: auth).send(_request());

      expect(auth.flowRuns, 1, reason: 'the configured flow ran');
      expect(answer.status, 200, reason: 'the outcome follows the flow, not a plain failure');
      expect(fake.requests, hasLength(2), reason: 'one send, one retry');
    });

    test('the retry re-reads the token, so a flow that installed a credential is honoured',
        () async {
      final auth = _HostAuth();
      final fake = _script([
        RemoteResponse.http(401, bodyText: 'login required'),
        RemoteResponse.http(200, bodyText: '{}'),
      ]);
      final wrapped = TokenRemoteAdapter(
        inner: fake,
        getToken: auth.read,
        onUnauthorized: auth.rel(fresh: 'tkn-fresh'),
      );

      await wrapped.send(_request());

      expect(_credentialNames(fake.requests[0].headers), isEmpty);
      expect(fake.requests[1].headers['Authorization'], 'Bearer tkn-fresh');
      expect(auth.tokenReads, 2, reason: 'once for the original, once for the retry');
    });

    test('the flow is AWAITED before the retry: a credential installed one microtask later is '
        'already on the retried request', () async {
      final auth = _HostAuth(token: 'tkn-stale');
      final fake = _script([
        RemoteResponse.http(401, bodyText: 'login required'),
        RemoteResponse.http(200, bodyText: '{}'),
      ]);
      final wrapped = TokenRemoteAdapter(
        inner: fake,
        getToken: auth.read,
        // A real refresh is asynchronous. A wrapper that fired the flow and
        // retried without awaiting it would send tkn-stale a second time.
        onUnauthorized: () async {
          auth.flowRuns++;
          await Future<void>.value();
          auth.token = 'tkn-refreshed';
        },
      );

      await wrapped.send(_request());

      expect(fake.requests, hasLength(2));
      expect(fake.requests[0].headers['Authorization'], 'Bearer tkn-stale');
      expect(fake.requests[1].headers['Authorization'], 'Bearer tkn-refreshed');
    });

    test('the retry is not re-checked: a second 401 comes back as the server\'s own answer',
        () async {
      final auth = _HostAuth(token: _credential);
      final unauthorized = RemoteResponse.http(401, bodyText: 'login required');
      final fake = _script([unauthorized, unauthorized, unauthorized]);

      final answer = await _wrap(fake, auth: auth).send(_request());

      expect(auth.flowRuns, 1);
      expect(answer, same(unauthorized), reason: 'the server\'s verdict is forwarded unchanged');
      expect(fake.requests, hasLength(2), reason: 'one retry per session, never a loop');
    });

    test('a transport failure is NOT a 401: no flow, no retry, the failure is forwarded', () async {
      // The seam's other axis. RemoteResponse.failed answers
      // transportCompleted false with status 0, and "the server was not
      // reached" must never be read as "the server refused this credential" —
      // the same separation amendment 11 / STO-05 draws for a 404.
      final auth = _HostAuth(token: _credential);
      final fake = _script([RemoteResponse.failed('connection-failed')]);

      final answer = await _wrap(fake, auth: auth).send(_request());

      expect(auth.flowRuns, 0);
      expect(answer.transportCompleted, isFalse);
      expect(answer.transportFailure, 'connection-failed');
      expect(fake.requests, hasLength(1), reason: 'a failed round trip is not retried here');
    });

    test('a timeout and a cancellation are not a 401 either', () async {
      final auth = _HostAuth(token: _credential);
      final fake = _script([
        RemoteResponse.failed('timeout'),
        RemoteResponse.failed('cancelled'),
      ]);
      final wrapped = _wrap(fake, auth: auth);

      expect((await wrapped.send(_request())).transportFailure, 'timeout');
      expect((await wrapped.send(_request())).transportFailure, 'cancelled');
      expect(auth.flowRuns, 0);
      expect(fake.requests, hasLength(2));
    });

    test('the response-budget failure is not a 401 either', () async {
      // This package's own value-free failure token: still a failed
      // round trip, so still the uncertain-write class of amendment 8, so still
      // nothing a re-login can fix.
      final auth = _HostAuth(token: _credential);
      final fake = _script([RemoteResponse.failed(kRemoteResponseTooLarge)]);

      final answer = await _wrap(fake, auth: auth).send(_request());

      expect(auth.flowRuns, 0);
      expect(answer.transportFailure, kRemoteResponseTooLarge);
    });

    test('a host transport that breaks the send-never-throws rule: the wrapper propagates and '
        'invents no verdict', () async {
      // The containment of a throwing transport belongs to
      // `sendGuarded`/`config.dart`, the one place that turns a raw exception
      // into the `transport-error` failed round trip. A wrapper that
      // swallowed the throw here would fabricate an outcome the
      // server never gave, and would hide the containment
      // owner. The throw is also NOT a status, so the flow
      // stays untouched.
      final auth = _HostAuth(token: _credential);
      final throwing = AisetFakeTransport()
        ..route('GET', _path, (_) => throw StateError('the host transport is broken'));

      await expectLater(_wrap(throwing, auth: auth).send(_request()), throwsA(isA<StateError>()));

      expect(auth.flowRuns, 0);
      expect(throwing.requests, hasLength(1), reason: 'one send, no retry after a throw');
      expect(_credentialNames(throwing.requests.single.headers), ['Authorization'],
          reason: 'the throw happened after the credential was supplied, so the wrapper is '
              'transparent about what it changed');
    });

    for (final status in const [400, 403, 404, 409, 412, 428, 500, 503]) {
      test('HTTP $status never runs the flow and is forwarded verbatim', () async {
        // 403 is the sharp case: it is a decision, not a credential problem,
        // and re-logging in over it would replace a real refusal with a retry
        // the server has already declined.
        final auth = _HostAuth(token: _credential);
        final answer = RemoteResponse.http(status, bodyText: '{"ok":false}');
        final fake = _script([answer, RemoteResponse.http(200, bodyText: '{}')]);

        final got = await _wrap(fake, auth: auth).send(_request());

        expect(auth.flowRuns, 0);
        expect(got, same(answer));
        expect(fake.requests, hasLength(1), reason: 'no retry after a non-401 verdict');
      });
    }

    test('the configured unauthorized status replaces 401 exactly, in both directions', () async {
      // A host behind a gateway that answers 407: the flow must fire on 407 and
      // must NOT fire on 401. An adapter that treated the whole 4xx family as
      // "unauthorized" would break both halves.
      final auth = _HostAuth(token: _credential);
      final notMine = _script([RemoteResponse.http(401, bodyText: '{}')]);
      await _wrap(notMine, auth: auth, status: 407).send(_request());
      expect(auth.flowRuns, 0, reason: '401 is not the configured verdict anymore');
      expect(notMine.requests, hasLength(1));

      final mine = _script([RemoteResponse.http(407, bodyText: '{}')]);
      await _wrap(mine, auth: auth, status: 407).send(_request());
      expect(auth.flowRuns, 1);
      expect(mine.requests, hasLength(2), reason: 'the configured status also gets its one retry');
    });

    test('the configured header name is supplied and recognised under that name', () async {
      final auth = _HostAuth(token: _credential);
      final supplied = _script([RemoteResponse.http(200, bodyText: '{}')]);
      await _wrap(supplied, auth: auth, header: 'X-Access-Token').send(_request());
      expect(supplied.requests.single.headers['X-Access-Token'], 'Bearer $_credential');
      expect(_credentialNames(supplied.requests.single.headers), isEmpty,
          reason: 'the default name is not also written');

      final caller = _script([RemoteResponse.http(200, bodyText: '{}')]);
      await _wrap(caller, auth: auth, header: 'X-Access-Token')
          .send(_request(headers: {'x-access-token': 'host-value'}));
      expect(caller.requests.single.headers['x-access-token'], 'host-value');
      expect(caller.requests.single.headers.containsKey('X-Access-Token'), isFalse);
      expect(auth.tokenReads, 1, reason: 'only the first request consulted the host');
    });

    test('the RETRY itself failing at transport level is the answer: no second flow, no '
        'substituted verdict', () async {
      // P6A-09. The retry's answer is returned exactly as it came, and
      // "exactly as it came" includes a FAILED ROUND TRIP: the server's
      // 401 is not handed back instead of the transport failure the retry
      // actually hit, and the failure is not read as another
      // unauthorized verdict (which would want a second flow the
      // session does not have). The STO-05 separation of
      // `remote_transport.dart:124-132` holds across the retry too.
      final auth = _HostAuth(token: _credential);
      final failure = RemoteResponse.failed('connection-failed');
      final fake = _script([
        RemoteResponse.http(401, bodyText: 'login required'),
        failure,
      ]);

      final answer = await _wrap(fake, auth: auth).send(_request());

      expect(identical(answer, failure), isTrue,
          reason: 'the retry\'s own answer is returned, not the 401 '
              'that triggered the flow');
      expect(answer.transportCompleted, isFalse);
      expect(answer.transportFailure, 'connection-failed');
      expect(answer.status, 0, reason: 'a failed round trip carries no server status');
      expect(auth.flowRuns, 1, reason: 'the flow ran for the 401 and is not run again here');
      expect(fake.requests, hasLength(2), reason: 'one send plus exactly one retry');
    });

    test('a throwing login flow propagates: a broken flow is never reported as a transport '
        'outcome', () async {
      final auth = _HostAuth(token: _credential);
      final unauthorized = RemoteResponse.http(401, bodyText: 'login required');
      final fake = _script([unauthorized]);
      final wrapped = TokenRemoteAdapter(
        inner: fake,
        getToken: auth.read,
        onUnauthorized: () {
          auth.flowRuns++;
          throw StateError('the login step failed');
        },
      );

      await expectLater(wrapped.send(_request()), throwsA(isA<StateError>()));

      expect(auth.flowRuns, 1);
      expect(fake.requests, hasLength(1), reason: 'no retry is sent after a flow that blew up');

      // The session stays spent: A-F3's count is once per session, and the
      // flag is set BEFORE the call, so a flow that throws has still spent
      // it. Otherwise a login step that throws on every attempt would throw on
      // every 401 — the loop the cap exists to prevent, in another shape.
      expect(await wrapped.send(_request()), same(unauthorized));
      expect(auth.flowRuns, 1);
      expect(fake.requests, hasLength(2), reason: 'the later 401 is simply forwarded');
    });
  });

  group('exactly once per session (one instance is one session)', () {
    test('three consecutive 401s run the flow EXACTLY once', () async {
      final auth = _HostAuth(token: _credential);
      final unauthorized = RemoteResponse.http(401, bodyText: 'login required');
      final fake = _script([unauthorized]);
      final wrapped = _wrap(fake, auth: auth);

      for (var i = 0; i < 3; i++) {
        expect(await wrapped.send(_request()), same(unauthorized));
      }

      // Pinned to 1, so a wrapper that never ran the flow AND one that ran it
      // per 401 are both rejected.
      expect(auth.flowRuns, 1);
      expect(auth.flowRuns, isNot(0), reason: 'the flow did run');
      expect(auth.flowRuns, isNot(2), reason: 'and not twice');
      // And the traffic shape: request 1 got its retry, requests 2 and 3 were
      // forwarded once each. A wrapper that suppressed the retry entirely would
      // keep flowRuns == 1 and fail HERE.
      expect(fake.requests, hasLength(4), reason: '3 requests + exactly 1 retry');
    });

    test('five consecutive 401s still run the flow once, and every answer is the server\'s own',
        () async {
      final auth = _HostAuth(token: _credential);
      final unauthorized = RemoteResponse.http(401, bodyText: 'login required');
      final fake = _script([unauthorized]);
      final wrapped = _wrap(fake, auth: auth);

      final answers = [for (var i = 0; i < 5; i++) await wrapped.send(_request())];

      expect(auth.flowRuns, 1);
      expect(answers, everyElement(same(unauthorized)));
      expect(fake.requests, hasLength(6),
          reason: '5 requests + exactly 1 retry, in the first exchange');
      expect(auth.tokenReads, 6, reason: 'the cap is on the FLOW; the token is read per request');
    });

    test('a 401 later in the same session, after successes in between, does not re-trigger the '
        'flow', () async {
      // This is what separates "once per consecutive run of 401s" from A-F3's
      // "exactly once per session": a success in the middle must NOT re-arm the
      // flow.
      final auth = _HostAuth(token: _credential);
      final unauthorized = RemoteResponse.http(401, bodyText: 'login required');
      final ok = RemoteResponse.http(200, bodyText: '{}');
      final fake = _script([unauthorized, ok, ok, unauthorized]);
      final wrapped = _wrap(fake, auth: auth);

      expect(await wrapped.send(_request()), same(ok)); // the 401, then its retry
      expect(await wrapped.send(_request()), same(ok));
      expect(await wrapped.send(_request()), same(unauthorized));

      expect(auth.flowRuns, 1);
      expect(fake.requests, hasLength(4));
    });

    test('a re-entrant send from inside the flow cannot start a second flow', () async {
      // The real shape of the bug: a login flow that reads settings through
      // this same adapter. Marking the session spent AFTER the call would let
      // the nested request start a second flow, and that one a third.
      final auth = _HostAuth(token: _credential);
      final unauthorized = RemoteResponse.http(401, bodyText: 'login required');
      final fake = _script([unauthorized]);
      var reentered = false;
      late TokenRemoteAdapter wrapped;
      wrapped = TokenRemoteAdapter(
        inner: fake,
        getToken: auth.read,
        onUnauthorized: () async {
          auth.flowRuns++;
          if (reentered) return; // a bounded probe: re-enter exactly once
          reentered = true;
          await wrapped.send(_request());
        },
      );

      expect(await wrapped.send(_request()), same(unauthorized));

      expect(auth.flowRuns, 1, reason: 'the session was marked spent BEFORE the flow ran');
      expect(fake.requests, hasLength(3),
          reason: 'original + the flow\'s own request + one retry');
    });

    test('two CONCURRENT 401s share the ONE per-session flow', () async {
      // P6A-01, and the shape the sequential pins above CANNOT
      // prove. Every other case in this group awaits each send
      // before starting the next, so by the time the second request
      // begins the flag is already set: those tests hold even for
      // an implementation that starts one flow per unauthorized
      // REQUEST. Here both sends are in flight before any answer
      // lands — the route handler and the login flow each yield to
      // the event loop — so an implementation without the shared
      // session flag answers flowRuns 2 and dies on the
      // `isNot(2)` assertion below.
      final auth = _HostAuth(token: _credential);
      final unauthorized = RemoteResponse.http(401, bodyText: 'login required');
      final fake = AisetFakeTransport();
      fake.route('GET', _path, (_) async {
        // Both originals are recorded and pending BEFORE the first
        // answer is delivered: this is the overlap, not a
        // formality.
        await Future<void>.value();
        return unauthorized;
      });
      final wrapped = TokenRemoteAdapter(
        inner: fake,
        getToken: auth.read,
        onUnauthorized: () async {
          auth.flowRuns++;
          await Future<void>.value(); // a real flow is asynchronous
        },
      );

      final answers = await Future.wait([wrapped.send(_request()), wrapped.send(_request())]);

      expect(auth.flowRuns, 1);
      expect(auth.flowRuns, isNot(2),
          reason: 'the cap is per SESSION, not per unauthorized request');
      expect(fake.requests, hasLength(3),
          reason: 'the two originals plus EXACTLY ONE shared retry');
      expect(answers, everyElement(same(unauthorized)),
          reason: 'neither caller is handed a fabricated answer');
      expect(auth.tokenReads, 3, reason: 'two originals plus the one retry, each re-read');
    });

    test('a caller-authenticated 401 still spends the instance\'s ONE re-login (the cap is '
        'transport-wide)', () async {
      // P6A-10, PINNED AS DOCUMENTED BEHAVIOR, not asserted as desirable:
      // the flag lives on the instance, so a request that carried the
      // host's OWN credential header consumes the shared allowance when
      // the server refuses it, and the retry re-sends that
      // request byte-identically (the supplying path is a no-op on a
      // caller-supplied header, so "re-supplied" and "unchanged" are the
      // same bytes here).
      final auth = _HostAuth(token: _credential);
      final unauthorized = RemoteResponse.http(401, bodyText: 'login required');
      final fake = _script([unauthorized]);
      final wrapped = _wrap(fake, auth: auth);

      final answer = await wrapped.send(
          _request(headers: const {'Authorization': 'Basic dXNlcjp4'}));

      expect(auth.flowRuns, 1,
          reason: 'the flow ran for a request the adapter did not authenticate');
      expect(fake.requests, hasLength(2));
      expect(fake.requests[1].headers, equals(fake.requests[0].headers),
          reason: 'the retry is byte-identical: no bearer header was added alongside '
              'the caller\'s own credential');
      expect(fake.requests[1].headers['Authorization'], 'Basic dXNlcjp4');
      expect(auth.tokenReads, 0, reason: 'the token was never consulted on this path');
      expect(answer, same(unauthorized));

      // And the allowance is really GONE: the next 401, on a request the
      // adapter DOES authenticate, is forwarded without a flow.
      expect(await wrapped.send(_request()), same(unauthorized));
      expect(auth.flowRuns, 1, reason: 'the single re-login was spent by the caller-authenticated '
          'request');
      expect(fake.requests, hasLength(3), reason: 'the second 401 gets no retry');
      expect(auth.tokenReads, 1, reason: 'and THAT request finally consulted the host');
    });

    test('a fresh instance is a fresh session and may run the flow once again', () async {
      // The session boundary is the instance, as the library doc states: a host
      // that starts a new login epoch builds a new adapter and gets a new
      // once-per-session allowance. There is deliberately no reset on a live
      // instance — that would reproduce the loop the cap exists to prevent.
      final unauthorized = RemoteResponse.http(401, bodyText: 'login required');
      final fake = _script([unauthorized]);
      final auth = _HostAuth(token: _credential);

      final first = _wrap(fake, auth: auth);
      await first.send(_request());
      await first.send(_request());
      expect(auth.flowRuns, 1);

      await _wrap(fake, auth: auth).send(_request());
      expect(auth.flowRuns, 2, reason: 'a new instance is a new session');
      expect(fake.requests, hasLength(5), reason: '2 + 1 forwarded + the new session\'s retry');
    });

    test('the cap does not disable the token: after the flow ran, requests still carry it',
        () async {
      final auth = _HostAuth(token: 'tkn-after');
      final fake = _script([
        RemoteResponse.http(401, bodyText: 'login required'),
        RemoteResponse.http(200, bodyText: '{}'),
      ]);
      final wrapped = _wrap(fake, auth: auth);

      await wrapped.send(_request());
      await wrapped.send(_request());

      expect(auth.flowRuns, 1);
      expect(fake.requests.map((r) => r.headers['Authorization']),
          everyElement('Bearer tkn-after'));
    });
  });

  group('the constructor validates its configuration at runtime', () {
    // P6A-06: the same posture as the package's other PUBLIC
    // configuration (`config.dart:24-31` throws for an empty document id
    // and a malformed base), because these two values are
    // host-supplied policy and an `assert` is compiled out of a release
    // build. The concrete damage of shipping them unchecked:
    // `unauthorizedStatus: 0` collides with the status
    // `RemoteResponse` carries when NO SERVER ANSWERED, so a host
    // transport that completes with an unread status (`RemoteResponse.http(0)`:
    // a proxy, a JS wrapper that never set the field) sends the
    // login flow on a non-verdict; and an empty
    // `headerName` writes a header with an EMPTY NAME onto every
    // authenticated request.
    RemoteRequest probe() => _request();

    test('unauthorizedStatus 0 is refused: it is this package\'s "no server answered" '
        'marker', () async {
      expect(
        () => TokenRemoteAdapter(
          inner: AisetFakeTransport(),
          getToken: () => null,
          onUnauthorized: () {},
          unauthorizedStatus: 0,
        ),
        throwsA(isA<AisetFailure>()
            .having((f) => f.code, 'code', AisetErrorCode.badRequest)
            .having((f) => f.message, 'message',
                contains('0 is this package\'s marker for "no server answered"'))),
      );
    });

    test('a negative unauthorizedStatus is refused too', () async {
      expect(
        () => TokenRemoteAdapter(
          inner: AisetFakeTransport(),
          getToken: () => null,
          onUnauthorized: () {},
          unauthorizedStatus: -1,
        ),
        throwsA(isA<AisetFailure>().having((f) => f.code, 'code', AisetErrorCode.badRequest)),
      );
    });

    test('an empty headerName is refused: it would put a nameless header on the '
        'wire', () async {
      // The concrete damage, read off the code: `_callerSupplied`
      // matches `''` against the lowercased names of the
      // incoming map, which no real header equals, so the adapter
      // takes the SUPPLYING path and writes
      // `{...headers, '': 'Bearer <token>'}` — a request
      // carrying a nameless header — while a caller that
      // authenticated the request itself is no longer recognised as
      // having done so.
      expect(
        () => TokenRemoteAdapter(
          inner: AisetFakeTransport(),
          getToken: () => null,
          onUnauthorized: () {},
          headerName: '',
        ),
        throwsA(isA<AisetFailure>()
            .having((f) => f.code, 'code', AisetErrorCode.badRequest)
            .having((f) => f.message, 'message', contains('header name must not be empty'))),
      );
    });

    test('the valid boundary values still construct, and the check is not a blanket '
        'throw', () async {
      // The other half of a validation pin: without it, a constructor
      // that ALWAYS threw would survive both cases above.
      final auth = _HostAuth(token: _credential);
      final ok = RemoteResponse.http(200, bodyText: '{}');
      final fake = _script([ok]);
      final wrapped = _wrap(fake, auth: auth, status: 1, header: 'X-Access-Token');
      expect(wrapped.unauthorizedStatus, 1, reason: 'the smallest real status is admitted');
      expect(wrapped.headerName, 'X-Access-Token');
      expect(await wrapped.send(probe()), same(ok));
      expect(fake.requests.single.headers['X-Access-Token'], 'Bearer $_credential');
    });

    test('the defaults are not tripped by the new check', () async {
      final auth = _HostAuth(token: _credential);
      final ok = RemoteResponse.http(200, bodyText: '{}');
      final fake = _script([ok]);
      final wrapped = TokenRemoteAdapter(
        inner: fake,
        getToken: auth.read,
        onUnauthorized: auth.rel(),
      );
      expect(wrapped.unauthorizedStatus, kRemoteUnauthorizedStatus);
      expect(wrapped.headerName, kRemoteAuthorizationHeader);
      expect(await wrapped.send(probe()), same(ok));
    });
  });

  group('composed with the aiset_service profile (the command-bearing POST)', () {
    // P6A-02. The document profile above retries a GET and a
    // whole-file PUT; this profile's `compareAndSwap` ends in
    // `POST {base}/operations`, which is the one resend that
    // carries a COMMAND. The guardrail is explicit and is
    // respected here: this profile classifies NO HTTP status as an
    // authorization verdict today (grep `401|unauthorized|forbidden` over
    // `service_profile_storage.dart` and `envelope_codec.dart` answers 0
    // hits), so nothing below asserts a new commit-status meaning.
    // What is pinned is the TRANSPORT SHAPE — one flow, the command
    // re-sent exactly once, and the profile's OWN classification of
    // the answer it ends up with.
    ({AisetRemoteServiceStorage storage, AisetFakeTransport fake, FakeSmartServer server})
        compose({required _HostAuth auth}) {
      final server = FakeSmartServer(text: _serviceText, declaredPaths: const ['', '/a']);
      final fake = AisetFakeTransport();
      server.wire(fake);
      // A gateway in front of the backend refuses a credential-less
      // COMMAND. It refuses BEFORE the server runs anything (the
      // fixture's intercept answers ahead of its own handler), which is
      // the only honest shape for "401 from the auth layer": a
      // 401 that had already executed the batch would be a
      // different, much worse scenario, and this file
      // does not claim to model one.
      server.intercept = (request) => request.path.endsWith('/operations') &&
              _credentialNames(request.headers).isEmpty
          ? RemoteResponse.http(401, bodyText: 'login required')
          : null;
      final storage = AisetRemoteServiceStorage(AisetRemoteConfig(
        transport: TokenRemoteAdapter(
          inner: fake,
          getToken: auth.read,
          onUnauthorized: auth.rel(fresh: 'tkn-fresh'),
        ),
        base: '/api/settings',
        documentId: 'd',
      ));
      return (storage: storage, fake: fake, server: server);
    }

    test('a 401 on the command POST runs the flow once, re-sends the command once, and the '
        'profile answers with its own classification of the retry', () async {
      // No token to begin with: the wrapper omits the header, the
      // gateway refuses the command, the flow installs a credential and
      // the retry is authenticated.
      final auth = _HostAuth();
      final ctx = compose(auth: auth);

      final current = await ctx.storage.read();
      final beforeCommand = ctx.fake.requests.length;
      final result = await ctx.storage.compareAndSwap(
          expectedRevision: current.revision, sourceText: _serviceCandidate);

      // -- the transport shape.
      expect(auth.flowRuns, 1, reason: 'one re-login for the refused command');
      final commands = [
        for (final r in ctx.fake.requests.skip(beforeCommand))
          if (r.path.endsWith('/operations')) r,
      ];
      expect(commands, hasLength(2),
          reason: 'the refused command plus EXACTLY ONE resend — this is where '
              '"resend once" re-issues a POST that executes');
      expect(_credentialNames(commands[0].headers), isEmpty);
      expect(commands[1].headers['Authorization'], 'Bearer tkn-fresh');
      expect(commands[1].jsonBody, equals(commands[0].jsonBody),
          reason: 'the resend is the SAME batch with the SAME expected revision pair: '
              'the wrapper replays the command verbatim apart from the credential');
      // -- and the server's own view of that shape (the fixture is
      // honest: its intercept answered BEFORE its handler, so the
      // refused attempt never executed).
      expect(ctx.server.operationBodies, hasLength(1),
          reason: 'exactly one batch EXECUTED: the refused attempt did not reach the '
              'server\'s command handler');
      // -- the profile's answer, unchanged by the wrapper: an
      // ok + stored envelope is the committed case
      // `service_profile_test.dart` already pins.
      expect(result.status, AisetCommitStatus.committed);
      expect(result.revision, sourceRevisionOfText(_serviceCandidate));
      expect(ctx.server.text, _serviceCandidate);
    });

  });

  group('composed with the document_api profile (the wrapper is additive)', () {
    /// The REAL profile over the wrapper and the package's stateful document
    /// fake, rigged to answer 401 exactly when a request carries no credential
    /// header. So the 401 comes from "this server demands a bearer token" and
    /// the success path is the profile's own pipeline, not a hand-written pair
    /// of responses.
    ({
      AisetRemoteDocumentApiStorage storage,
      AisetFakeTransport fake,
      FakeDocumentServer server,
    }) profile({required _HostAuth auth, Map<String, String> staticHeaders = const {}}) {
      final server = FakeDocumentServer(text: '{ a: 1 } // keep\n');
      final fake = AisetFakeTransport();
      server.wire(fake);
      server.intercept = (request) => _credentialNames(request.headers).isEmpty
          ? RemoteResponse.http(401, bodyText: 'login required')
          : null;
      final storage = AisetRemoteDocumentApiStorage(AisetRemoteConfig(
        transport: TokenRemoteAdapter(
          inner: fake,
          getToken: auth.read,
          onUnauthorized: auth.rel(fresh: 'tkn-fresh'),
        ),
        base: '/api',
        documentId: 'd',
        headers: staticHeaders,
      ));
      return (storage: storage, fake: fake, server: server);
    }

    test('an unauthenticated read becomes a re-login and a successful read', () async {
      final auth = _HostAuth();
      final ctx = profile(auth: auth);

      final stored = await ctx.storage.read();

      expect(stored.sourceText, '{ a: 1 } // keep\n',
          reason: 'A-F3: the 401 is handled by the flow, not surfaced as a failure');
      expect(auth.flowRuns, 1);
      expect(ctx.fake.requests, hasLength(2));
      expect(_credentialNames(ctx.fake.requests[0].headers), isEmpty);
      expect(ctx.fake.requests[1].headers['Authorization'], 'Bearer tkn-fresh');
    });

    test('the profile then works without any further flow', () async {
      final auth = _HostAuth();
      final ctx = profile(auth: auth);

      await ctx.storage.read();
      await ctx.storage.read();

      expect(auth.flowRuns, 1);
      expect(ctx.fake.requests, hasLength(3));
    });

    test('AisetRemoteConfig.headers still reaches the wire unchanged through the wrapper',
        () async {
      // The static escape hatch and the adapter coexist: a host that already
      // authenticated the request is forwarded untouched, and the token
      // callback is never consulted.
      final auth = _HostAuth(token: _credential);
      final ctx = profile(auth: auth, staticHeaders: const {'Authorization': 'Bearer host-static'});

      final stored = await ctx.storage.read();

      expect(stored.sourceText, '{ a: 1 } // keep\n');
      expect(ctx.fake.requests.single.headers['Authorization'], 'Bearer host-static');
      expect(auth.tokenReads, 0);
      expect(auth.flowRuns, 0);
    });

    test('the wrapper leaves the profile\'s own non-401 verdict alone', () async {
      // Absence over this wire shape is a clean 404, which the profile reads as
      // NOT_FOUND. The adapter must not turn it into an authentication problem,
      // and must not swallow it.
      final auth = _HostAuth(token: _credential);
      final ctx = profile(auth: auth);
      ctx.server.bytes = null;

      await expectLater(
        ctx.storage.read(),
        throwsA(isA<AisetFailure>().having((f) => f.code, 'code', AisetErrorCode.notFound)),
      );
      expect(auth.flowRuns, 0);
      expect(ctx.fake.requests, hasLength(1));
    });

    test('the wrapper leaves a conditional write\'s own headers and bytes intact', () async {
      final auth = _HostAuth(token: _credential);
      final ctx = profile(auth: auth);
      final current = await ctx.storage.read();

      final result = await ctx.storage.compareAndSwap(
          expectedRevision: current.revision, sourceText: '{ a: 2 } // keep\n');

      expect(result.status, AisetCommitStatus.committed);
      final put = ctx.fake.requests.last;
      expect(put.method, 'PUT');
      expect(put.headers['If-Match'], '"${current.revision}"');
      expect(put.headers['Authorization'], 'Bearer $_credential');
      expect(utf8.decode(put.bodyBytes!), '{ a: 2 } // keep\n',
          reason: 'the exact candidate bytes still go out through the wrapper');
      expect(auth.flowRuns, 0);
      expect(auth.tokenReads, ctx.fake.requests.length,
          reason: 'one token read per outgoing request, no caching');
    });
  });

  group('the scripted fake itself is honest', () {
    test('it answers in order and repeats its LAST answer forever', () async {
      // The N-consecutive-401 pins lean on this: one scripted 401 stands for N
      // of them, so the N is counted by the request loop, not by the fixture.
      final first = RemoteResponse.http(401, bodyText: 'a');
      final second = RemoteResponse.http(200, bodyText: 'b');
      final fake = _script([first, second]);

      expect(await fake.send(_request()), same(first));
      expect(await fake.send(_request()), same(second));
      expect(await fake.send(_request()), same(second));
      expect(await fake.send(_request()), same(second));
      expect(fake.requests, hasLength(4));
      expect(fake.unplanned, isEmpty, reason: 'every send hit the routed path');
    });

    test('it keeps the request OBJECTS verbatim, so a recorded request is a retained '
        'credential', () async {
      // P6A-11: the documented consequence, pinned. `requests.add(request)`
      // stores the CALLER'S object (`fake_transport.dart:141`), and
      // `transcript` prints only `METHOD PATH?query`
      // (`fake_transport.dart:179`). So the fake never
      // PRINTS a credential — but anything it records
      // holds the header map for as long as the fake lives. That is
      // fine for a scripted test and is a real caution for a host
      // integration test that puts this fake in front of a LIVE
      // backend and then dumps or serialises `requests`.
      final inbound = _request(headers: const {'Authorization': 'Bearer $_credential'});
      final fake = _script([RemoteResponse.http(200, bodyText: '{}')]);

      await fake.send(inbound);

      expect(fake.requests.single, same(inbound),
          reason: 'the recorded request is the same object, not a scrubbed copy');
      expect(fake.requests.single.headers['Authorization'], 'Bearer $_credential',
          reason: 'the credential survives in the record');
      expect(fake.transcript, isNot(contains(_credential)),
          reason: "the fake's own diagnostic surface carries no value");
    });

    test('it records the exact header map it was handed', () async {
      // Acceptance (g): the headers are OBSERVED, not inferred. A fake that
      // dropped request.headers would make every header pin above vacuous.
      final fake = _script([RemoteResponse.http(200, bodyText: '{}')]);

      await fake.send(_request(headers: const {'Authorization': 'Bearer x', 'If-Match': '"r"'}));

      expect(fake.requests.single.headers,
          {'Authorization': 'Bearer x', 'If-Match': '"r"'});
    });
  });
}
