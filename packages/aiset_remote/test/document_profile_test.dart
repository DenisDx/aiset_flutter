import 'dart:convert';

import 'package:aiset_core/aiset_core.dart';
import 'package:aiset_remote/aiset_remote.dart';
import 'package:test/test.dart';

import 'test_utils/fake_document_server.dart';

/// The `document_api` profile against the
/// wire shape its own class doc defines (
/// DECISION(profile-wire): the Python baseline has
/// NO dumb-storage counterpart — verified against the
/// full route table `httpd.py:196-320` — so
/// unlike the service-profile tests,
/// NOTHING here cites aiset-python lines;
/// the cited standard is RFC 9110 conditional
/// requests, and the behavioral rules are the
/// `SPEC.md` amendments 8/10/11 contract).
void main() {
  const text = '{ a: 1 } // keep\n';
  const other = '{ a: 2 } // keep\n';

  ({AisetRemoteDocumentApiStorage storage, AisetFakeTransport fake, FakeDocumentServer server})
      build({
    String? initial = text,
    Duration timeout = const Duration(seconds: 5),
    void Function(String, Map<String, Object?>)? onAudit,
  }) {
    final server = FakeDocumentServer(text: initial);
    final fake = AisetFakeTransport();
    server.wire(fake);
    final storage = AisetRemoteDocumentApiStorage(
      AisetRemoteConfig(transport: fake, base: '/api', documentId: 'd', requestTimeout: timeout),
      onAudit: onAudit,
    );
    return (storage: storage, fake: fake, server: server);
  }

  group('read', () {
    test('happy read: bytes verbatim, sha256 revision of the '
        'EXACT bytes, loadedFrom remote', () async {
      final ctx = build();
      final stored = await ctx.storage.read();
      expect(stored.sourceText, text);
      expect(stored.revision, sourceRevisionOfBytes(utf8.encode(text)));
      expect(stored.loadedFrom, 'remote');
      expect(stored.metadata['storage'], 'document_api');
    });

    test('BOM-exact preservation (amendment 3): a stored BOM '
        'survives as the U+FEFF character and is part of the '
        'hashed bytes', () async {
      final bomText = '\uFEFF{ a: 1 }\n';
      final ctx = build(initial: bomText);
      final stored = await ctx.storage.read();
      expect(stored.sourceText, bomText);
      expect(stored.revision, sourceRevisionOfBytes(utf8.encode(bomText)));
      expect(stored.revision, isNot(sourceRevisionOfBytes(utf8.encode(bomText.substring(1)))),
          reason: 'a transport that stripped the BOM would compute a '
              'DIFFERENT token; the profile hashes the raw bytes');
    });

    test('CRLF pairs and a file-final newline survive verbatim', () async {
      final crlf = '{ a: 1 }\r\n// tail\r\n';
      final ctx = build(initial: crlf);
      expect((await ctx.storage.read()).sourceText, crlf);
    });

    test('a clean 404 is ABSENCE: NOT_FOUND (this wire shape CAN tell '
        'absent from corrupt, unlike the smart server)', () async {
      final ctx = build(initial: null);
      await expectLater(
        ctx.storage.read(),
        throwsA(isA<AisetFailure>().having((f) => f.code, 'code', AisetErrorCode.notFound)),
      );
    });

    test('a BARE 404 without an envelope body is absence too (the '
        'status is the contract on a raw store)', () async {
      final ctx = build(initial: null);
      ctx.server.strict404NoBody = true;
      await expectLater(
        ctx.storage.read(),
        throwsA(isA<AisetFailure>().having((f) => f.code, 'code', AisetErrorCode.notFound)),
      );
    });

    test('an UNREACHABLE server is STORAGE_ERROR, NEVER NOT_FOUND '
        '(STO-05: the seed-overwrite footgun this rule exists to close)',
        () async {
      final ctx = build();
      ctx.fake.failTransport('GET', '/api/document', 'connection-failed');
      await expectLater(
        ctx.storage.read(),
        throwsA(isA<AisetFailure>()
            .having((f) => f.code, 'code', AisetErrorCode.storageError)
            .having((f) => f.code, 'not-not-found', isNot(AisetErrorCode.notFound))),
      );
    });

    test('a timed-out read is STORAGE_ERROR (the '
        'timeout -> read-failure mapping)', () async {
      final ctx = build(timeout: const Duration(milliseconds: 30));
      ctx.fake.hang('GET', '/api/document');
      await expectLater(
        ctx.storage.read(),
        throwsA(isA<AisetFailure>().having((f) => f.code, 'code', AisetErrorCode.storageError)),
      );
    });

    test('an ETag that disagrees with the served bytes is a STORAGE_ERROR '
        '(body altered in transit; the previous version stays intact '
        'because nothing was written)', () async {
      final ctx = build();
      ctx.server.fakeEtag = 'sha256:deadbeefdeadbeefdeadbeefdeadbeef';
      await expectLater(
        ctx.storage.read(),
        throwsA(isA<AisetFailure>()
            .having((f) => f.code, 'code', AisetErrorCode.storageError)
            .having((f) => f.message, 'names-etag', contains('ETag'))),
      );
    });

    test('undecodable (non-UTF-8) stored bytes are a STORAGE '
        'ERROR, never absence and never a replacement-character guess',
        () async {
      final ctx = build();
      ctx.fake.route('GET', '/api/document', (_) => RemoteResponse.http(
            200,
            bodyBytes: [0xFF, 0xFE, 0x00, 0x41], // invalid UTF-8
            bodyText: '\uFFFD\uFFFD\u0000A',
            headers: {'etag': '"${sourceRevisionOfBytes(const [0xFF, 0xFE, 0x00, 0x41])}"'},
          ));
      await expectLater(
        ctx.storage.read(),
        throwsA(isA<AisetFailure>()
            .having((f) => f.code, 'code', AisetErrorCode.storageError)
            .having((f) => f.message, 'names-utf8', contains('UTF-8'))),
      );
    });
  });

  group('compareAndSwap (If-Match flow)', () {
    test('happy CAS: PUT carries the quoted If-Match token and '
        'the candidate bytes; 200 + ETag commits with the '
        'SERVER-confirmed token', () async {
      final ctx = build();
      final current = await ctx.storage.read();
      final result = await ctx.storage.compareAndSwap(
          expectedRevision: current.revision, sourceText: other);
      expect(result.status, AisetCommitStatus.committed);
      expect(result.revision, sourceRevisionOfBytes(utf8.encode(other)));
      expect(ctx.server.text, other);
      final put = ctx.server.requests.where((r) => r.method == 'PUT').single;
      expect(put.headers['If-Match'], '"${current.revision}"');
      expect(utf8.decode(put.bodyBytes!), other);
    });

    test('a stale token is 412 -> revisionConflict, the '
        'stored bytes untouched, and the follow-up GET '
        'discloses the CURRENT revision', () async {
      final ctx = build();
      final result = await ctx.storage.compareAndSwap(
          expectedRevision: 'sha256:00000000000000000000000000000000',
          sourceText: other);
      expect(result.status, AisetCommitStatus.revisionConflict);
      expect(result.revision, sourceRevisionOfBytes(utf8.encode(text)));
      expect(ctx.server.text, text); // NOTHING written
    });

    test('If-Match against an ABSENT document is revisionConflict '
        '(DECISION(port-contract-cas-absent): no '
        'expectation matches "no stored revision"; the initial '
        'create is the separate command)', () async {
      final ctx = build(initial: null);
      final result = await ctx.storage.compareAndSwap(
          expectedRevision: 'sha256:11111111111111111111111111111111',
          sourceText: other);
      expect(result.status, AisetCommitStatus.revisionConflict);
      expect(result.detail, contains('createIfAbsent'));
      expect(ctx.server.text, isNull);
    });

    test('a blank expectation is rejected with ZERO network '
        'activity (the port precondition)', () async {
      final ctx = build();
      final result = await ctx.storage.compareAndSwap(
          expectedRevision: '  ', sourceText: other);
      expect(result.status, AisetCommitStatus.rejected);
      expect(ctx.fake.requests, isEmpty);
    });

    test('a timed-out conditional save is UNCERTAIN — never '
        'rejected, never re-sent (the command may have landed; the '
        'state is RE-READ, per amendments 8 and 10)', () async {
      final ctx = build(timeout: const Duration(milliseconds: 30));
      final current = await ctx.storage.read();
      ctx.fake.hang('PUT', '/api/document');
      final result = await ctx.storage.compareAndSwap(
          expectedRevision: current.revision, sourceText: other);
      expect(result.status, AisetCommitStatus.uncertain);
      expect(result.detail, contains('timeout'));
      expect(result.detail, contains('do not repeat the write'));
      // Count on the FAKE: the hang route replaced
      // the server's PUT handler, so the
      // server's recorder never saw the request.
      expect(ctx.fake.requests.where((r) => r.method == 'PUT'), hasLength(1));
    });

    test('a connection failure on the save is UNCERTAIN too',
        () async {
      final ctx = build();
      final current = await ctx.storage.read();
      ctx.fake.failTransport('PUT', '/api/document', 'connection-failed');
      final result = await ctx.storage.compareAndSwap(
          expectedRevision: current.revision, sourceText: other);
      expect(result.status, AisetCommitStatus.uncertain);
    });

    test('a 5xx on the save is UNCERTAIN (a landed write behind a broken '
        'answer must not be reported as a refusal)', () async {
      final ctx = build();
      final current = await ctx.storage.read();
      ctx.fake.route('PUT', '/api/document', (_) => RemoteResponse.http(
          502, bodyText: '<html>bad gateway</html>'));
      final result = await ctx.storage.compareAndSwap(
          expectedRevision: current.revision, sourceText: other);
      expect(result.status, AisetCommitStatus.uncertain);
    });

    test('the committed revision comes from the ETag HEADER, never from '
        'hashing the 2xx response body (a conditional-save body is a '
        'status object, not the document; a token no GET can reproduce '
        'would poison every later conditional)', () async {
      final ctx = build();
      final current = await ctx.storage.read();
      const token = 'sha256:abcdabcdabcdabcdabcdabcdabcd';
      ctx.fake.route('PUT', '/api/document', (_) => RemoteResponse.http(
            200,
            bodyText: '{"stored": true}',
            bodyBytes: utf8.encode('{"stored": true}'),
            headers: {'etag': '"$token"'},
          ));
      final result = await ctx.storage.compareAndSwap(
          expectedRevision: current.revision, sourceText: other);
      expect(result.status, AisetCommitStatus.committed);
      expect(result.revision, token);
      expect(result.revision, isNot(sourceRevisionOfBytes(utf8.encode('{"stored": true}'))));
    });

    test('a 2xx with neither ETag nor bytes to hash is UNCERTAIN, never a '
        'guessed revision', () async {
      final ctx = build();
      final current = await ctx.storage.read();
      ctx.fake.route('PUT', '/api/document', (_) => RemoteResponse.http(200));
      final result = await ctx.storage.compareAndSwap(
          expectedRevision: current.revision, sourceText: other);
      expect(result.status, AisetCommitStatus.uncertain);
      expect(result.detail, contains('do not repeat the write'));
    });

    test('a 4xx stable-code refusal (payload too large) is '
        'rejected with the code preserved', () async {
      final ctx = build();
      final current = await ctx.storage.read();
      ctx.fake.route('PUT', '/api/document', (_) => RemoteResponse.http(
          413,
          bodyText: '{"ok": false, "error": {"code": "PAYLOAD_TOO_LARGE", '
              '"message": "over limit"}}'));
      final result = await ctx.storage.compareAndSwap(
          expectedRevision: current.revision, sourceText: other);
      expect(result.status, AisetCommitStatus.rejected);
      expect(result.detail, contains('PAYLOAD_TOO_LARGE'));
    });
  });

  group('createIfAbsent (If-None-Match: * flow)', () {
    test('absent -> 201 commits with the stored token; the '
        'condition and the write are ONE atomic operation '
        '(RFC 9110 §8.14.3) — no read-then-write window', () async {
      final ctx = build(initial: null);
      final result = await ctx.storage.createIfAbsent(text);
      expect(result.status, AisetCommitStatus.committed);
      expect(result.revision, sourceRevisionOfBytes(utf8.encode(text)));
      expect(ctx.server.text, text);
      final put = ctx.server.requests.where((r) => r.method == 'PUT').single;
      expect(put.headers['If-None-Match'], '*');
      expect(put.headers.containsKey('If-Match'), isFalse);
    });

    test('existing -> 412 maps to alreadyExists with the EXISTING revision '
        'and NOTHING overwritten (the two-launch convergence of '
        'amendment 11)', () async {
      final ctx = build();
      final result = await ctx.storage.createIfAbsent(other);
      expect(result.status, AisetCommitStatus.alreadyExists);
      expect(result.revision, sourceRevisionOfBytes(utf8.encode(text)));
      expect(ctx.server.text, text); // the create lost, not clobbered
    });

    test('a server that 404s the conditional create is an honest '
        'UNSUPPORTED_CAPABILITY refusal (no blind fallback, '
        'per the profile contract)', () async {
      final ctx = build(initial: null);
      ctx.fake.route('PUT', '/api/document', (_) => RemoteResponse.http(404, bodyText:
          '{"ok": false, "error": {"code": "NOT_FOUND", "message": "no create here"}}'));
      await expectLater(
        ctx.storage.createIfAbsent(text),
        throwsA(isA<AisetFailure>()
            .having((f) => f.code, 'code', AisetErrorCode.unsupportedCapability)),
      );
    });

    test('an unreachable server makes the create UNCERTAIN '
        '(the create is ONE conditional PUT: the failure '
        'cannot be proven pre-write, so '
        'amendment 8\'s indeterminate class is the honest answer; '
        'the caller re-reads and converges — alreadyExists after a '
        'landing, a fresh create otherwise. Contrast the SERVICE '
        'profile, whose create pre-check is a READ and '
        'therefore throws STORAGE_ERROR: the '
        'two readings differ because the '
        'REQUEST SHAPES differ)', () async {
      final ctx = build(initial: null);
      ctx.fake.failTransport('PUT', '/api/document', 'connection-failed');
      final result = await ctx.storage.createIfAbsent(text);
      expect(result.status, AisetCommitStatus.uncertain);
      expect(result.detail, contains('connection-failed'));
    });

    test('a timed-out create command is UNCERTAIN (the create may have '
        'landed; the caller re-reads and converges, '
        'exactly the amendment 8/10 rule)', () async {
      final ctx = build(initial: null, timeout: const Duration(milliseconds: 30));
      ctx.fake.hang('PUT', '/api/document');
      final result = await ctx.storage.createIfAbsent(text);
      expect(result.status, AisetCommitStatus.uncertain);
    });

    test('preconditions reject before any byte leaves: oversize and '
        'unpaired surrogates', () async {
      final ctx = build(initial: null);
      final huge = '{"a": "${'x' * (8 * 1024 * 1024 + 16)}"}';
      final oversized = await ctx.storage.createIfAbsent(huge);
      expect(oversized.status, AisetCommitStatus.rejected);
      expect(oversized.detail, contains('byte limit'));
      final surrogate = await ctx.storage.createIfAbsent('{"a": "\ud800"}');
      expect(surrogate.status, AisetCommitStatus.rejected);
      expect(surrogate.detail, contains('surrogate'));
      expect(ctx.fake.requests, isEmpty);
    });
  });

  group('the blind-write guard', () {
    test('the adapter NEVER sends an unconditioned PUT: '
        'the server refuses one (428), and that is tested as '
        'the server-side backstop of the wire shape', () async {
      final ctx = build();
      final response = await ctx.fake.send(RemoteRequest(
        method: 'PUT',
        path: '/api/document',
        query: {'document': 'd'},
        bodyBytes: utf8.encode(other),
        contentType: 'application/octet-stream',
      ));
      expect(response.status, 428);
      expect(ctx.server.text, text);
    });
  });

  group('capabilities as data (each flag justified at its code citation)', () {
    test('the document_api flag set', () {
      final ctx = build();
      final caps = ctx.storage.capabilities;
      expect(caps.mode, StorageMode.remoteApi);
      expect(caps.persistent, isTrue, reason: 'the profile IS a server-stored source');
      expect(caps.conditionalWrite, isTrue, reason: 'If-Match is atomic at the origin server by contract');
      expect(caps.crossContextConcurrency, isTrue, reason: 'the condition is evaluated by the one server owning the resource');
      expect(caps.sourcePreservation, isTrue, reason: 'raw bytes in, raw bytes out — never a decode-encode');
      expect(caps.backup, isFalse, reason: 'no backup route in this wire version');
      expect(caps.history, isFalse, reason: 'no history route');
      expect(caps.loadLkg, isFalse, reason: 'no LKG route — amendment 11 forbids imitating one from a local cache');
      expect(caps.changeNotifications, isFalse, reason: 'no notification surface; reread adopts external edits');
      expect(caps.validationAuthority, ValidationAuthority.none,
          reason: 'amendment 10: a dumb store MUST declare that it performs no descriptor validation');
    });

    test('a host declaration can LOWER flags but never RAISE them '
        '(a capability with no code behind it stays false)', () {
      final ctx = build();
      // A sharded deployment: declare the CAS away.
      final lowered = AisetRemoteDocumentApiStorage(
        AisetRemoteConfig(transport: ctx.fake, base: '/api', documentId: 'd'),
        advertisedCapabilities: const AisetStorageCapabilities(
          mode: StorageMode.remoteApi,
          persistent: true,
          conditionalWrite: false,
          crossContextConcurrency: false,
          sourcePreservation: true,
          backup: false,
          history: false,
          loadLkg: false,
          changeNotifications: false,
          validationAuthority: ValidationAuthority.none,
        ),
      );
      expect(lowered.capabilities.conditionalWrite, isFalse);
      expect(lowered.capabilities.crossContextConcurrency, isFalse);
      // A server "advertising" backups this adapter cannot read
      // must NOT gain the promise.
      final raised = AisetRemoteDocumentApiStorage(
        AisetRemoteConfig(transport: ctx.fake, base: '/api', documentId: 'd'),
        advertisedCapabilities: const AisetStorageCapabilities(
          mode: StorageMode.remoteApi,
          persistent: true,
          conditionalWrite: true,
          crossContextConcurrency: true,
          sourcePreservation: true,
          backup: true,
          history: true,
          loadLkg: true,
          changeNotifications: true,
          // validationAuthority left at its default:
          // even a "descriptor" advertisement must not raise the
          // adapter's declared authority above what the code enforces.
        ),
      );
      expect(raised.capabilities.backup, isFalse, reason: 'no code behind the promise (amendment 11)');
      expect(raised.capabilities.history, isFalse);
      expect(raised.capabilities.loadLkg, isFalse);
      expect(raised.capabilities.changeNotifications, isFalse);
      expect(raised.capabilities.validationAuthority, ValidationAuthority.none,
          reason: 'the authority is the CODE, not an advertisement');
    });
  });

  group('round trip through the port (the pipeline\'s view)', () {
    test('create -> read -> cas -> read converges byte-exactly, '
        'and every revision token equals the core sha256 of the stored '
        'bytes', () async {
      final ctx = build(initial: null);
      var result = await ctx.storage.createIfAbsent(text);
      expect(result.status, AisetCommitStatus.committed);
      var stored = await ctx.storage.read();
      expect(stored.sourceText, text);
      expect(stored.revision, result.revision);
      result = await ctx.storage.compareAndSwap(
          expectedRevision: stored.revision, sourceText: other);
      expect(result.status, AisetCommitStatus.committed);
      stored = await ctx.storage.read();
      expect(stored.sourceText, other);
      expect(stored.revision, result.revision);
      // The BOM survives the full cycle unchanged:
      const bom = '\uFEFF{ a: 1 }';
      result = await ctx.storage.compareAndSwap(
          expectedRevision: stored.revision, sourceText: bom);
      expect(result.status, AisetCommitStatus.committed);
      stored = await ctx.storage.read();
      expect(stored.sourceText, bom);
    });
  });
}
