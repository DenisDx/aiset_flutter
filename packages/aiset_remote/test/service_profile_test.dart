import 'package:aiset_core/aiset_core.dart';
import 'package:aiset_remote/aiset_remote.dart';
import 'package:test/test.dart';

import 'test_utils/fake_smart_server.dart';

/// The `aiset_service` profile against a STATEFUL FAKE
/// TRANSPORT that models the EXECUTED baseline
/// contract (route-by-route citations in
/// `test_utils/fake_smart_server.dart`). Every fake behavior was
/// additionally CONFIRMED by executing the baseline
/// in-process at d4adb45 — the probe outputs (envelope shapes,
/// absent-file codes, null-vs-nocheck semantics, LKG
/// adoption) are recorded in the 2E-c1 slice report,
/// which is this fake's authority.
void main() {
  const rootText = '{\n    "a": "one"\n}';
  const candidate = '{\n    "a": "two"\n}';

  ({AisetRemoteServiceStorage storage, AisetFakeTransport fake, FakeSmartServer server, List<String> events})
      build({
    String? text = rootText,
    List<String> declared = const ['', '/a'],
    Duration timeout = const Duration(seconds: 5),
  }) {
    final server = FakeSmartServer(text: text, declaredPaths: declared);
    final fake = AisetFakeTransport();
    server.wire(fake);
    final events = <String>[];
    final storage = AisetRemoteServiceStorage(
      AisetRemoteConfig(
          transport: fake, base: '/api/settings', documentId: 'd', requestTimeout: timeout),
      onAudit: (name, payload) => events.add(name),
    );
    return (storage: storage, fake: fake, server: server, events: events);
  }

  group('read: the executed /load + /value pair', () {
    test('happy read returns the root slice, the server revision and the '
        'remote metadata', () async {
      final ctx = build();
      final stored = await ctx.storage.read();
      expect(stored.sourceText, rootText);
      expect(stored.revision, ctx.server.revision);
      expect(stored.loadedFrom, 'remote');
      expect(stored.metadata['storage'], 'aiset_service');
      expect(stored.metadata['textIsRootSlice'], true);
    });

    test('the executed root-slice rule: the document\'s OUTER trivia is not '
        'part of value_text (probe: a file ending in a newline '
        'answers without it)', () async {
      final ctx = build(text: '// why\n{\n    "a": "one"\n}\n');
      final stored = await ctx.storage.read();
      expect(stored.sourceText, '{\n    "a": "one"\n}');
    });

    test('the revision is the SERVER token of the FULL stored bytes, never a '
        'local hash of the slice', () async {
      final ctx = build(text: '{\n    "a": "one"\n}\n');
      final stored = await ctx.storage.read();
      expect(stored.revision, sourceRevisionOfText('{\n    "a": "one"\n}\n'));
      expect(stored.revision, isNot(sourceRevisionOfText(stored.sourceText)),
          reason: 'the slice and the file differ by the outer trivia; the '
              'token follows the FILE bytes, like store.revision_of_bytes');
    });

    test('the executed server LKG fallback (invalid current + valid backup) '
        'labels the read lkg and hands out the BACKUP text', () async {
      final ctx = build();
      ctx.server.setCorrupt('{oops', backup: rootText);
      final stored = await ctx.storage.read();
      expect(stored.loadedFrom, 'lkg');
      expect(stored.sourceText, rootText);
    });
  });

  group('STO-05: absent vs corrupt vs unreachable stay DIFFERENT results', () {
    test('the executed absent-FILE answer (500 STORAGE_ERROR — the same shape '
        'an unreadable file answers) is a STORAGE_ERROR, NEVER NOT_FOUND', () async {
      final ctx = build(text: null);
      await expectLater(
        ctx.storage.read(),
        throwsA(isA<AisetFailure>()
            .having((f) => f.code, 'code', AisetErrorCode.storageError)
            .having((f) => f.code, 'not-not-found', isNot(AisetErrorCode.notFound))),
      );
    });

    test('an unreachable backend is a STORAGE_ERROR too', () async {
      final ctx = build();
      ctx.fake.failTransport('POST', '/api/settings/load', 'connection-failed');
      await expectLater(
        ctx.storage.read(),
        throwsA(isA<AisetFailure>().having((f) => f.code, 'code', AisetErrorCode.storageError)),
      );
    });

    test('a timed-out read is a STORAGE_ERROR (request-timeout -> '
        'read-failure mapping)', () async {
      final ctx = build(timeout: const Duration(milliseconds: 30));
      ctx.fake.hang('POST', '/api/settings/load');
      await expectLater(
        ctx.storage.read(),
        throwsA(isA<AisetFailure>().having((f) => f.code, 'code', AisetErrorCode.storageError)),
      );
    });

    test('a present-but-invalid document with NO backup is a STORAGE_ERROR, '
        'and the server dummy {} is NEVER handed out as text', () async {
      final ctx = build();
      ctx.server.setCorrupt('{oops'); // invalid, no backup
      await expectLater(
        ctx.storage.read(),
        throwsA(isA<AisetFailure>()
            .having((f) => f.code, 'code', AisetErrorCode.storageError)
            .having((f) => f.message, 'names-invalid', contains('invalid'))),
      );
      // The dummy proof: the invalid branch fired on /load, so the
      // adapter never trusted /value's answer either.
      expect(ctx.server.requests.where((r) => r.path.endsWith('/value')), isEmpty);
    });

    test('the executed UNREGISTERED-document answer (404 NOT_FOUND) stays '
        'NOT_FOUND (and is NOT the capability refusal)', () async {
      final ctx = build();
      ctx.fake.route('POST', '/api/settings/load', (_) => RemoteResponse.http(404, bodyText:
          '{"ok": false, "error": {"code": "NOT_FOUND", "message": "Unknown document \'nope\'"}}'));
      await expectLater(
        ctx.storage.read(),
        throwsA(isA<AisetFailure>().having((f) => f.code, 'code', AisetErrorCode.notFound)),
      );
    });
  });

  group('compareAndSwap: re-check, plan, pair, POST', () {
    test('happy CAS: exactly one operations POST with expected_revision + '
        'the FRESH descriptor revision; the stateful server lands the '
        'candidate bytes', () async {
      final ctx = build();
      final result = await ctx.storage.compareAndSwap(
          expectedRevision: ctx.server.revision, sourceText: candidate);
      expect(result.status, AisetCommitStatus.committed);
      expect(result.revision, sourceRevisionOfText(candidate));
      expect(result.report?.committed, isTrue);
      expect(result.report?.uncertain, isFalse);
      final posts = ctx.server.requests.where((r) => r.path.endsWith('/operations')).toList();
      expect(posts, hasLength(1));
      final body = posts.single.jsonBody! as Map<String, Object?>;
      expect(body['document'], 'd');
      expect(body['expected_revision'], sourceRevisionOfText(rootText));
      expect(body['expected_descriptor_revision'], ctx.server.descriptorRevision);
      final planned = (body['operations']! as List).cast<Map<String, Object?>>();
      expect(planned, [
        {'op': 'set', 'path': '/a', 'value_text': '"two"'},
      ]);
      // The STATEFUL proof: the fake applied the batch the way the
      // baseline does, and the stored text now EQUALS the
      // candidate — committed-means-stored, end to end.
      expect(ctx.server.text, candidate);
    });

    test('a candidate byte-equal to the stored slice commits WITHOUT sending '
        'any batch (the baseline refuses an empty batch: service.py:775-777, '
        'executed)', () async {
      final ctx = build();
      final result = await ctx.storage.compareAndSwap(
          expectedRevision: ctx.server.revision, sourceText: rootText);
      expect(result.status, AisetCommitStatus.committed);
      expect(result.revision, ctx.server.revision);
      expect(ctx.server.operationBodies, isEmpty);
    });

    test('a stale expectedRevision is refused CLIENT-side against the fresh '
        '/load, with the stored revision and NO batch sent', () async {
      final ctx = build();
      ctx.server.writeExternally('{\n    "a": "foreign"\n}'); // landed between reads
      final result = await ctx.storage.compareAndSwap(
          expectedRevision: 'sha256:00000000000000000000000000000000', sourceText: candidate);
      expect(result.status, AisetCommitStatus.revisionConflict);
      expect(result.revision, sourceRevisionOfText('{\n    "a": "foreign"\n}'));
      expect(ctx.server.operationBodies, isEmpty);
      expect(ctx.server.text, '{\n    "a": "foreign"\n}'); // untouched
    });

    test('a server-side REVISION_CONFLICT (intercepted: the external writer '
        'lands AFTER our re-check) maps to a conflict with the stable code '
        'and the disclosed current revision', () async {
      final ctx = build();
      final revisionBefore = ctx.server.revision;
      ctx.fake.route('POST', '/api/settings/operations', (r) {
        ctx.server.writeExternally('{\n    "a": "foreign"\n}');
        return RemoteResponse.http(409, bodyText:
            '{"ok": false, "error": {"code": "REVISION_CONFLICT", '
            '"message": "The document changed on disk; re-read before saving", '
            '"detail": "current=${ctx.server.revision} client=$revisionBefore"}}');
      });
      final result = await ctx.storage.compareAndSwap(
          expectedRevision: revisionBefore, sourceText: candidate);
      expect(result.status, AisetCommitStatus.revisionConflict);
      expect(result.revision, ctx.server.revision);
      expect(result.detail, contains('REVISION_CONFLICT'));
    });

    test('a VALIDATION_ERROR refusal is rejected with the STABLE CODE '
        'preserved', () async {
      final ctx = build();
      ctx.fake.route('POST', '/api/settings/operations', (_) => RemoteResponse.http(
          422,
          bodyText: '{"ok": false, "error": {"code": "VALIDATION_ERROR", '
              '"message": "Candidate configuration is invalid", "issues": '
              '[{"path": "/a", "rule": "read_only", "message": "Path is read-only", '
              '"severity": "error"}]}}'));
      final result = await ctx.storage.compareAndSwap(
          expectedRevision: ctx.server.revision, sourceText: candidate);
      expect(result.status, AisetCommitStatus.rejected);
      expect(result.detail, contains('VALIDATION_ERROR'));
      expect(ctx.server.text, rootText); // the refusal wrote nothing
    });

    test('preconditions reject with ZERO network activity', () async {
      final ctx = build();
      final blank = await ctx.storage.compareAndSwap(
          expectedRevision: '   ', sourceText: rootText);
      expect(blank.status, AisetCommitStatus.rejected);
      final huge = '{"a": "${'x' * (8 * 1024 * 1024 + 16)}"}';
      final oversized = await ctx.storage.compareAndSwap(
          expectedRevision: 'sha256:11111111111111111111111111111111', sourceText: huge);
      expect(oversized.status, AisetCommitStatus.rejected);
      expect(oversized.detail, contains('byte limit'));
      final surrogate = await ctx.storage.compareAndSwap(
          expectedRevision: 'sha256:11111111111111111111111111111111', sourceText: '{"a": "\ud800"}');
      expect(surrogate.status, AisetCommitStatus.rejected);
      expect(surrogate.detail, contains('surrogate'));
      expect(ctx.fake.requests, isEmpty); // NOTHING left the isolate.
    });

    test('an inexpressible candidate (root kind change) is a rejected '
        'UNSUPPORTED_CAPABILITY refusal and the server was NOT asked to '
        'write', () async {
      final ctx = build();
      final result = await ctx.storage.compareAndSwap(
          expectedRevision: ctx.server.revision, sourceText: '[1, 2]');
      expect(result.status, AisetCommitStatus.rejected);
      expect(result.detail, contains('UNSUPPORTED_CAPABILITY'));
      expect(ctx.server.operationBodies, isEmpty);
      expect(ctx.server.text, rootText); // unchanged
    });
  });

  group('uncertain outcomes: the amendment 8/10 class', () {
    test('a timed-out POST /operations is UNCERTAIN — never rejected, never '
        're-sent (rereading is the pipeline\'s job)', () async {
      final ctx = build(timeout: const Duration(milliseconds: 40));
      ctx.fake.hang('POST', '/api/settings/operations');
      final result = await ctx.storage.compareAndSwap(
          expectedRevision: ctx.server.revision, sourceText: candidate);
      expect(result.status, AisetCommitStatus.uncertain);
      expect(result.detail, contains('timeout'));
      expect(result.detail, contains('do not repeat the write'));
      // The never-re-sent proof, on the FAKE's own record
      // (the hang route replaces the server's, so the
      // server's recorder never sees it).
      expect(ctx.fake.requests.where((r) => r.path.endsWith('/operations')), hasLength(1));
    });

    test('a connection failure on the write command is UNCERTAIN too', () async {
      final ctx = build();
      ctx.fake.route('POST', '/api/settings/operations', (_) => RemoteResponse.failed('connection-failed'));
      final result = await ctx.storage.compareAndSwap(
          expectedRevision: ctx.server.revision, sourceText: candidate);
      expect(result.status, AisetCommitStatus.uncertain);
      expect(result.detail, contains('connection-failed'));
    });

    test('the executed post-commit-crash shape (dispatcher 500 INTERNAL_ERROR '
        'wrapping the apply/notify/audit tail, service.py:816-835 + '
        'httpd.py:153-162) is UNCERTAIN even though the write LANDED', () async {
      final ctx = build();
      ctx.fake.route('POST', '/api/settings/operations', (r) {
        ctx.server.applyOperationsLikeBaseline(r); // the replace happened…
        return RemoteResponse.http(500, bodyText:
            '{"ok": false, "error": {"code": "INTERNAL_ERROR", "message": '
            '"Unexpected server failure", "detail": "AttributeError"}}'); // …then the tail crashed
      });
      final result = await ctx.storage.compareAndSwap(
          expectedRevision: ctx.server.revision, sourceText: candidate);
      expect(result.status, AisetCommitStatus.uncertain);
      expect(result.detail, contains('INTERNAL_ERROR'));
      expect(ctx.server.text, candidate); // the pipeline's re-read will find it
    });

    test('the server\'s OWN uncertain CommitReport (500 STORAGE_ERROR, '
        'service.py:810-813 + store.py:343-348) is UNCERTAIN', () async {
      final ctx = build();
      ctx.fake.route('POST', '/api/settings/operations', (_) => RemoteResponse.http(500, bodyText:
          '{"ok": false, "error": {"code": "STORAGE_ERROR", "message": '
          '"The document could not be persisted", "detail": "write failed after 3 attempts"}}'));
      final result = await ctx.storage.compareAndSwap(
          expectedRevision: ctx.server.revision, sourceText: candidate);
      expect(result.status, AisetCommitStatus.uncertain);
    });

    test('CALLBACK_TIMEOUT (post-commit tail) is UNCERTAIN; LOCK_TIMEOUT '
        '(taken strictly BEFORE the critical section, store.py:151-169) is a '
        'REJECTED refusal with its code preserved', () async {
      final ctx = build();
      ctx.fake.route('POST', '/api/settings/operations', (_) => RemoteResponse.http(504, bodyText:
          '{"ok": false, "error": {"code": "CALLBACK_TIMEOUT", "message": "bound"}}'));
      expect(
        (await ctx.storage.compareAndSwap(
                expectedRevision: ctx.server.revision, sourceText: candidate))
            .status,
        AisetCommitStatus.uncertain,
      );
      final second = build();
      second.fake.route('POST', '/api/settings/operations', (_) => RemoteResponse.http(503, bodyText:
          '{"ok": false, "error": {"code": "LOCK_TIMEOUT", "message": "Could not acquire the store lock"}}'));
      final lock = await second.storage.compareAndSwap(
          expectedRevision: second.server.revision, sourceText: candidate);
      expect(lock.status, AisetCommitStatus.rejected);
      expect(lock.detail, contains('LOCK_TIMEOUT'));
    });

    test('ok:true WITHOUT stored:true is outside the contract and '
        'UNCERTAIN (OperationsResult.to_dict sets stored with the application '
        'block, service.py:1623-1627; executed)', () async {
      final ctx = build();
      ctx.fake.route('POST', '/api/settings/operations', (_) =>
          RemoteResponse.http(200, bodyText: '{"ok": true, "document": "d", "valid": true}'));
      final result = await ctx.storage.compareAndSwap(
          expectedRevision: ctx.server.revision, sourceText: candidate);
      expect(result.status, AisetCommitStatus.uncertain);
    });

    test('an unparseable 200 after the POST is UNCERTAIN, never a fake '
        'commit', () async {
      final ctx = build();
      ctx.fake.route('POST', '/api/settings/operations', (_) =>
          RemoteResponse.http(200, bodyText: '<html>ok</html>'));
      final result = await ctx.storage.compareAndSwap(
          expectedRevision: ctx.server.revision, sourceText: candidate);
      expect(result.status, AisetCommitStatus.uncertain);
    });
  });

  group('post-commit verification (the committed-means-THESE-bytes promise)',
      () {
    test('a server that stored bytes DIFFERENT from the candidate downgrades '
        'to UNCERTAIN with the diverged audit event (the baseline array '
        're-render is the real-world path)', () async {
      final ctx = build();
      ctx.fake.route('POST', '/api/settings/operations', (r) {
        ctx.server.writeExternally('{\n    "a": "two" /*normalized*/\n}');
        return ctx.server.operationsAccepted(r);
      });
      final result = await ctx.storage.compareAndSwap(
          expectedRevision: ctx.server.revision, sourceText: candidate);
      expect(result.status, AisetCommitStatus.uncertain);
      expect(result.detail, contains('diverges'));
      expect(ctx.events, contains('server_text_diverged'));
    });

    test('a commit whose verification read fails is UNCERTAIN with the '
        'command never re-sent', () async {
      final ctx = build();
      ctx.fake.route('POST', '/api/settings/operations', (r) {
        ctx.server.applyOperationsLikeBaseline(r);
        return ctx.server.operationsAccepted(r);
      });
      var valueCalls = 0;
      final healthyValue = ctx.fake; // capture for routing
      healthyValue.route('GET', '/api/settings/value', (r) {
        valueCalls++;
        if (valueCalls > 1) return RemoteResponse.failed('connection-failed');
        return ctx.server.valueResponse();
      });
      final result = await ctx.storage.compareAndSwap(
          expectedRevision: ctx.server.revision, sourceText: candidate);
      expect(result.status, AisetCommitStatus.uncertain);
      expect(ctx.fake.requests.where((r) => r.path.endsWith('/operations')), hasLength(1));
    });

    test('the verification re-read confirms the ordinary commit '
        '(value is asked exactly twice: read phase + verify)', () async {
      final ctx = build();
      final result = await ctx.storage.compareAndSwap(
          expectedRevision: ctx.server.revision, sourceText: candidate);
      expect(result.status, AisetCommitStatus.committed);
      expect(ctx.server.requests.where((r) => r.path.endsWith('/value')), hasLength(2));
    });
  });

  group('the remove/drop fallback (executed: service.py:878-886, :987-988, '
      ':958-980)', () {
    test('a NOT_FOUND-deletion refusal re-issues the SAME batch ONCE with '
        'drop for the named key, with the SAME revision pair', () async {
      final ctx = build(
        text: '{\n    "a": "one",\n    "undeclared": 5\n}',
        // declared stays the default ['', '/a'] —
        // 'undeclared' is NOT declared.
      );
      final result = await ctx.storage.compareAndSwap(
        expectedRevision: ctx.server.revision,
        sourceText: '{\n    "a": "one"\n}',
      );
      expect(result.status, AisetCommitStatus.committed);
      final posts = ctx.server.operationBodies;
      expect(posts, hasLength(2), reason: 'one refused remove, one re-issue with drop');
      expect((posts[0]['operations']! as List).cast<Map<String, Object?>>().single['op'], 'remove');
      final second = posts[1];
      final ops = (second['operations']! as List).cast<Map<String, Object?>>();
      expect(ops.single, {'op': 'drop', 'path': '/undeclared'});
      expect(second['expected_revision'], posts[0]['expected_revision']);
      expect(second['expected_descriptor_revision'], posts[0]['expected_descriptor_revision']);
      expect(ctx.server.text, '{\n    "a": "one"\n}'); // the drop landed
    });

    test('a VALIDATION_ERROR that does not name a deleted path is a plain '
        'refusal; the batch is NEVER re-sent unchanged', () async {
      final ctx = build();
      ctx.fake.route('POST', '/api/settings/operations', (_) => RemoteResponse.http(
          422,
          bodyText: '{"ok": false, "error": {"code": "VALIDATION_ERROR", '
              '"message": "Candidate configuration is invalid", "issues": '
              '[{"path": "/a", "rule": "read_only", "message": "Path is read-only", '
              '"severity": "error"}]}}'));
      final result = await ctx.storage.compareAndSwap(
          expectedRevision: ctx.server.revision, sourceText: candidate);
      expect(result.status, AisetCommitStatus.rejected);
      expect(ctx.fake.requests.where((r) => r.path.endsWith('/operations')), hasLength(1));
    });

    test('the fallback re-issue is bounded: a refusal that names '
        'the SAME path again does NOT trigger a third POST', () async {
      final ctx = build(
        text: '{\n    "a": "one",\n    "undeclared": 5\n}',
      );
      var posts = 0;
      ctx.fake.route('POST', '/api/settings/operations', (r) {
        posts++;
        return RemoteResponse.http(422, bodyText:
            '{"ok": false, "error": {"code": "VALIDATION_ERROR", "message": "nope", '
            '"issues": [{"path": "/undeclared", "rule": "operation", '
            '"message": "Operation 1 (drop) failed: forbidden", "severity": "error"}]}}');
      });
      final result = await ctx.storage.compareAndSwap(
        expectedRevision: ctx.server.revision,
        sourceText: '{\n    "a": "one"\n}',
      );
      expect(result.status, AisetCommitStatus.rejected);
      expect(posts, 2); // the ONE allowed re-issue, never a loop
    });
  });

  group('createIfAbsent: THE FINDING, in code', () {
    test('the executed absent-file answer (500 STORAGE_ERROR — the SAME shape '
        'an unreadable file answers) yields an honest UNSUPPORTED_CAPABILITY '
        'refusal, never a blind create', () async {
      final ctx = build(text: null);
      await expectLater(
        ctx.storage.createIfAbsent(rootText),
        throwsA(isA<AisetFailure>()
            .having((f) => f.code, 'code', AisetErrorCode.unsupportedCapability)
            .having((f) => f.message, 'names-the-gap', contains('cannot create'))
            .having((f) => f.message, 'names-the-reason', contains('STORAGE_ERROR'))
            .having((f) => f.message, 'points-to-alternative', contains('document_api'))),
      );
      expect(ctx.server.operationBodies, isEmpty);
      expect(ctx.server.text, isNull); // still absent
    });

    test('a present document converges: alreadyExists with the EXISTING '
        'revision and no write request', () async {
      final ctx = build();
      final result = await ctx.storage.createIfAbsent(rootText);
      expect(result.status, AisetCommitStatus.alreadyExists);
      expect(result.revision, ctx.server.revision);
      expect(ctx.server.operationBodies, isEmpty);
    });

    test('a present-but-INVALID document is still existence: alreadyExists '
        'with a resolve-the-state note, never a seed opportunity', () async {
      final ctx = build();
      ctx.server.setCorrupt('{oops'); // invalid, no backup
      final result = await ctx.storage.createIfAbsent(rootText);
      expect(result.status, AisetCommitStatus.alreadyExists);
      expect(result.revision, ctx.server.revision);
      expect(result.detail, contains('invalid'));
    });

    test('an unreachable backend is STORAGE_ERROR for the create pre-check '
        '(availability is never absence, STO-05)', () async {
      final ctx = build();
      ctx.fake.failTransport('POST', '/api/settings/load', 'connection-failed');
      await expectLater(
        ctx.storage.createIfAbsent(rootText),
        throwsA(isA<AisetFailure>().having((f) => f.code, 'code', AisetErrorCode.storageError)),
      );
    });

    test('an UNREGISTERED id is NOT_FOUND, not the capability refusal (the '
        'finding is about absent FILES, not about ids)', () async {
      final ctx = build();
      ctx.fake.route('POST', '/api/settings/load', (_) => RemoteResponse.http(404, bodyText:
          '{"ok": false, "error": {"code": "NOT_FOUND", "message": "Unknown document \'d\'"}}'));
      await expectLater(
        ctx.storage.createIfAbsent(rootText),
        throwsA(isA<AisetFailure>().having((f) => f.code, 'code', AisetErrorCode.notFound)),
      );
    });
  });

  group('loadLkg and the descriptor handshake', () {
    test('POST /load/lkg adopts the backup server-side and the pair is '
        'returned labeled lkg', () async {
      final ctx = build();
      ctx.server.setCorrupt('{oops', backup: rootText);
      final stored = await ctx.storage.loadLkg();
      expect(stored.loadedFrom, 'lkg');
      expect(stored.sourceText, rootText);
      expect(stored.revision, ctx.server.revision);
    });

    test('NO_VALID_BACKUP (404, service.py:1153-1159) propagates its stable '
        'code', () async {
      final ctx = build();
      ctx.server.setCorrupt('{oops'); // invalid, no backup
      await expectLater(
        ctx.storage.loadLkg(),
        throwsA(isA<AisetFailure>().having((f) => f.code, 'code', AisetErrorCode.noValidBackup)),
      );
    });

    test('serverDescriptorRevision returns the /descriptor revision (the '
        'baseline has NO capability-advertisement route, so amendment 22\'s '
        'explicit handshake uses this)', () async {
      final ctx = build();
      expect(await ctx.storage.serverDescriptorRevision(), ctx.server.descriptorRevision);
    });
  });

  group('capabilities as data (each flag justified at its code citation)', () {
    test('the aiset_service flag set', () {
      final ctx = build();
      final caps = ctx.storage.capabilities;
      expect(caps.mode, StorageMode.remoteApi);
      expect(caps.persistent, isTrue, reason: 'the backend store is a real file (store.py)');
      expect(caps.conditionalWrite, isTrue,
          reason: 'pair check + under-lock disk re-compare + atomic replace (service.py:802-814)');
      expect(caps.crossContextConcurrency, isTrue,
          reason: 'the SERVER-sidecar flock serializes every writer (store.py:151-172)');
      expect(caps.sourcePreservation, isTrue,
          reason: 'the server edits the stored source text with localized CST operations (jsonsrc.py)');
      expect(caps.backup, isFalse, reason: 'the .back chain exists but NO route exposes it');
      expect(caps.history, isFalse, reason: 'no history route');
      expect(caps.loadLkg, isTrue, reason: 'POST /load/lkg exists (httpd.py:296-299)');
      expect(caps.changeNotifications, isFalse, reason: 'no event/SSE route in the baseline');
      expect(caps.validationAuthority, ValidationAuthority.descriptor,
          reason: 'the server validates authoritatively (amendment 10)');
      expect(caps.note, contains('NO create route'));
    });
  });

  test('a host transport that THROWS on send is contained: reads answer '
      'STORAGE_ERROR, never a raw exception past the port', () async {
    final storage = AisetRemoteServiceStorage(AisetRemoteConfig(
      transport: _ThrowingTransport(),
      base: '/api/settings',
      documentId: 'd',
    ));
    await expectLater(
      storage.read(),
      throwsA(isA<AisetFailure>().having((f) => f.code, 'code', AisetErrorCode.storageError)),
    );
  });

}

/// A transport that violates the `send` never-throws rule the
/// way a careless host implementation might; the adapter must
/// still answer with the port's stable failure, not the raw
/// exception.
final class _ThrowingTransport implements RemoteTransport {
  @override
  Future<RemoteResponse> send(RemoteRequest request) async {
    throw StateError('host transport bug');
  }
}
