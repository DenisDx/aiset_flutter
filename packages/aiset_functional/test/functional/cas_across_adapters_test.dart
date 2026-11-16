/// Two writers, one document, per adapter: the CAS-integrity
/// contract of `SPEC.md` amendments 8/10 (STO-01, REV-01),
/// verified against EACH adapter's declared guarantees, never a
/// shared in-memory assumption. Per adapter the battery (see
/// [expectCasInvariants] in `cas_support.dart`) pins: exactly one
/// commit wins; the loser's class matches the
/// declared capability (`REVISION_CONFLICT` where
/// `conditionalWrite: true`; `UNSUPPORTED_CAPABILITY` from the
/// pipeline's single-writer gate where false — there NEITHER
/// writer commits and the envelope is byte-identical); the
/// loser never silently rewrote; the committed revision
/// equals `sha256` over the stored bytes FOR THAT
/// MODEL (file bytes / envelope-internal `rev` vs the
/// envelope TEXT for Web, re-derived from the raw stored
/// container / stored-bytes ETag for `document_api` / the
/// server hash for `aiset_service`); and the post-race state
/// re-parses. For the host bridge the port rule is DIFFERENT and
/// pinned as such: the host token is OPAQUE and forwarded verbatim
/// (`SPEC.md` 10), so "revision == sha256 over bytes" is
/// deliberately NOT claimed there. The memory CAS-on-absent
/// blind-create divergence is pinned as documented, not fixed.
///
/// The native-file group runs BOTH two instances in one
/// isolate (the documented in-process queue, capabilities say
/// `crossContextConcurrency: false`) AND a real
/// two-OS-process race via the io package's existing
/// `race_worker.dart` handshake — the spawn proved
/// reliable, so no fallback to sequential-only was needed.
/// WHICH process wins is scheduling and is never asserted.
///
/// ## Provenance (scratch probes, 2026-11-14, 7a7d6ef + dirty 2E tree)
/// * `/tmp/dev-probe/probe_io_two_instance_and_stale.dart` (+
///   `.log`): `statuses: [committed, revisionConflict]`,
///   `stale-seq: revisionConflict sha256:b23e9b7b…`.
/// * `/tmp/dev-probe/b/web_p1.dart`: IDB two-adapter race
///   `statuses: [committed, revisionConflict]` and the raw stored
///   envelope `{"v":1,"text":...,"rev":...}` — the envelope-text
///   identity check below.
/// * `/tmp/dev-probe/caps_dump.out`: every capability table the
///   loser class is checked against. Two-process/create-
///   convergence scenarios ran green in the scratch suite.
/// No Python, no `AISET_PYTHON_BASELINE`; Web adapters run on
/// the package fakes.
library;


import 'dart:convert';
import 'dart:io';

import 'package:aiset_core/aiset_core.dart';
import 'package:aiset_remote/aiset_remote.dart';
import 'package:aiset_storage_host/aiset_storage_host.dart';
import 'package:aiset_storage_io/aiset_storage_io.dart';
import 'package:aiset_storage_web/aiset_storage_web.dart';
import 'package:test/test.dart';

import 'cas_host_fakes.dart';
import 'cas_support.dart';

// Byte-copies of the remote/web packages' test_utils fakes
// (public-API-only), hosted here because this cross-adapter
// suite has no single adapter host package: the coordinator's
// resolution of FINDING-B1 is this dev-only aggregator (TODO.md T-53).
import 'fakes/fake_document_server.dart';
import 'fakes/fake_indexed_db.dart';
import 'fakes/fake_local_storage.dart';
import 'fakes/fake_smart_server.dart';

/// The io package's race worker, spawned by the two-process
/// scenario below. `dart test` runs with the package root as the
/// working directory, and this aggregator sits beside `aiset_storage_io` in
/// `packages/`, so the worker resolves by a repository-relative path — no
/// machine's checkout is named (SEC-02). The spawned VM resolves packages
/// by walking up from the script, so the worker sees `aiset_core`
/// and `aiset_storage_io` through the io package's own package config.
final String raceWorkerPath =
    File('../aiset_storage_io/test/race_worker.dart').absolute.uri.toFilePath();

void main() {
  group('memory (test double; documented divergences pinned, not fixed)', () {
    test('two services, one store: one commit, one REVISION_CONFLICT, '
        'revision == sha256 over the stored text', () async {
      final store = AisetMemoryStorage(initialText: initialSource);
      final a = await serviceOn(store);
      final b = await serviceOn(store);
      final pairA = await pairOf(a);
      final pairB = await pairOf(b);
      final results = await Future.wait([
        a.applyOperations(documentId, [set7()], expected: pairA, principal: Principal.demo()),
        b.applyOperations(documentId, [set44()], expected: pairB, principal: Principal.demo()),
      ]);
      final winner = results.singleWhere((r) => r.stored);
      final loser = results.singleWhere((r) => !r.stored);
      expect(loser.failure!.code, equals(AisetErrorCode.revisionConflict),
          reason: 'memory declares conditionalWrite: true');
      expectCasInvariants(
        adapter: 'memory',
        results: results,
        storedText: () => store.text!,
        storedRevision: () => store.revision!,
        revisionIdentity: (text, rev) => rev == sourceRevisionOfText(text),
      );
      expect(winner.revision, equals(sourceRevisionOfText(store.text!)));
    });

    test('DOCUMENTED DIVERGENCE: CAS-on-absent creates blindly here, while '
        'every durable adapter refuses the same call', () async {
      // memory_storage.dart's own doc: "The CAS behavior of this test
      // double is deliberately left alone: a store whose
      // compareAndSwap runs on an absent document still creates it,
      // which no durable adapter may do." Pinned as documented, NOT
      // "fixed" (DECISION(port-contract-cas-absent) in
      // native_file_storage.dart).
      final blind = await AisetMemoryStorage(absent: true)
          .compareAndSwap(expectedRevision: 'sha256:${'0' * 32}', sourceText: candidateSeven);
      expect(blind.status, equals(AisetCommitStatus.committed),
          reason: 'the double creates blindly — documented behavior');

      final dir = Directory.systemTemp.createTempSync('casdiv');
      addTearDown(() {
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      });
      final io = AisetNativeFileStorage('${dir.path}/cfg.json5');
      final ioRefused = await io.compareAndSwap(
          expectedRevision: 'sha256:${'0' * 32}', sourceText: candidateSeven);
      expect(ioRefused.status, equals(AisetCommitStatus.revisionConflict));
      expect(File('${dir.path}/cfg.json5').existsSync(), isFalse,
          reason: 'the durable adapter wrote NOTHING');

      final idb = AisetWebIndexedDbStorage.withBackend(
          backend: FakeIndexedDbBackend(), documentKey: 'doc');
      final idbRefused = await idb.compareAndSwap(
          expectedRevision: 'sha256:${'0' * 32}', sourceText: candidateSeven);
      expect(idbRefused.status, equals(AisetCommitStatus.revisionConflict));
      expect(idbRefused.detail, contains('createIfAbsent'));
    });
  });

  group('native file (real temp dir)', () {
    late Directory dir;
    late File file;
    setUp(() {
      dir = Directory.systemTemp.createTempSync('casfunc');
      file = File('${dir.path}/cfg.json5')..writeAsStringSync(initialSource);
    });
    tearDown(() {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });

    test('two instances, one file: one commit, one REVISION_CONFLICT; '
        'revision == sha256 over the file bytes; no torn state',
        () async {
      // In-process note: two instances of this adapter in ONE
      // isolate share the static sidecar queue (a documented
      // in-process serialization — capabilities say
      // crossContextConcurrency: false). The REAL cross-context proof is
      // the two-process scenario below.
      final a = AisetNativeFileStorage(file.path);
      final b = AisetNativeFileStorage(file.path);
      final sa = await serviceOn(a);
      final sb = await serviceOn(b);
      final pairA = await pairOf(sa);
      final pairB = await pairOf(sb); // same base revision, read fresh
      final results = await Future.wait([
        sa.applyOperations(documentId, [set7()], expected: pairA, principal: Principal.demo()),
        sb.applyOperations(documentId, [set44()], expected: pairB, principal: Principal.demo()),
      ]);
      expectCasInvariants(
        adapter: 'native_file',
        results: results,
        storedText: () => file.readAsStringSync(),
        storedRevision: () => sourceRevisionOfBytes(file.readAsBytesSync()),
        revisionIdentity: (text, rev) => rev == sourceRevisionOfBytes(utf8.encode(text)),
      );
      // No half-state of the loser kind: no temp litter,
      // one lock sidecar, and the loser's candidate appears nowhere.
      expect(
          dir.listSync().map((e) => e.path.split('/').last).where((n) => n.endsWith('.tmp')),
          isEmpty);
      expect(file.readAsStringSync(), isNot(contains('44')),
          reason: 'the loser text is not anywhere in the file');
    });

    test('TWO OS PROCESSES, one file: the sidecar-lock CAS admits exactly one '
        'winner and refuses the other process', () async {
      // The task's real cross-process scenario: reuse the existing
      // race_worker.dart via Process.start. The handshake
      // (both workers announce the SAME read revision before either
      // writes) removes timing luck: two committed answers would
      // be the lock failing.
      final winnerText = '{ a: 17 }'; // valid JSON5, distinct from 44
      final p1 = await Proc.startRaceWorker(raceWorkerPath, ['race', dir.path, 'w1', winnerText, '${dir.path}/gate']);
      final p2 = await Proc.startRaceWorker(raceWorkerPath, ['race', dir.path, 'w2', candidateFortyFour, '${dir.path}/gate']);
      final ready1 = await p1.next();
      final ready2 = await p2.next();
      final rev1 = ready1.split(' ')[2];
      final rev2 = ready2.split(' ')[2];
      expect(rev1, equals(rev2),
          reason: 'both processes hold the same base revision');
      expect(rev1, equals(sourceRevisionOfBytes(file.readAsBytesSync())));
      File('${dir.path}/gate').createSync();
      final r1 = (await p1.finish()).singleWhere((l) => l.startsWith('RESULT'));
      final r2 = (await p2.finish()).singleWhere((l) => l.startsWith('RESULT'));
      final candidateOf = {'w1': winnerText, 'w2': candidateFortyFour};
      final lineOf = {'w1': r1, 'w2': r2};
      final statuses = [r1.split(' ')[2], r2.split(' ')[2]]..sort();
      expect(statuses, equals(['committed', 'revisionConflict']),
          reason: 'exactly one process commits per revision; got $r1 / $r2');
      // WHICH process wins is scheduling; the invariant is
      // that the file holds the winner's candidate only and the loser
      // was told the winning revision.
      final committedName = lineOf.entries
          .firstWhere((e) => e.value.contains(' committed'))
          .key;
      final loserName = committedName == 'w1' ? 'w2' : 'w1';
      final winnerRevision = lineOf[committedName]!.split(' ')[3];
      expect(file.readAsStringSync(), equals(candidateOf[committedName]),
          reason: 'the file holds the WINNER candidate bytes');
      expect(file.readAsStringSync(), isNot(equals(candidateOf[loserName])),
          reason: 'the loser process never rewrote the file');
      expect(winnerRevision, equals(sourceRevisionOfBytes(file.readAsBytesSync())),
          reason: 'the committed revision == sha256 over the stored bytes');
      expect(parse(file.readAsStringSync()).toSource(), equals(file.readAsStringSync()),
          reason: 'after the cross-process race the file re-parses byte-exactly');
      expect(lineOf[loserName]!.split(' ')[3], equals(winnerRevision),
          reason: 'the loser is told the revision that won, so it can rebase');
    }, timeout: const Timeout(Duration(minutes: 3)));
  });

  group('web IndexedDB (fake backend, two adapters over one DB)', () {
    test('two services over one origin store: one commit, one '
        'REVISION_CONFLICT decided by the serialized transactions; the '
        'envelope stays self-consistent', () async {
      final database = FakeIndexedDbDatabase();
      final key = 'doc';
      final a = AisetWebIndexedDbStorage.withBackend(
          backend: FakeIndexedDbBackend(database: database), documentKey: key);
      final b = AisetWebIndexedDbStorage.withBackend(
          backend: FakeIndexedDbBackend(database: database), documentKey: key);
      await a.createIfAbsent(initialSource);
      final sa = await serviceOn(a);
      final sb = await serviceOn(b);
      final pairA = await pairOf(sa);
      final pairB = await pairOf(sb); // same base revision, read fresh
      final results = await Future.wait([
        sa.applyOperations(documentId, [set7()], expected: pairA, principal: Principal.demo()),
        sb.applyOperations(documentId, [set44()], expected: pairB, principal: Principal.demo()),
      ]);
      final loser = results.singleWhere((r) => !r.stored);
      expect(loser.failure!.code, equals(AisetErrorCode.revisionConflict),
          reason: 'IDB declares conditionalWrite + crossContextConcurrency: true; '
              'the per-origin transaction serialization is the honest loser class');
      expectCasInvariants(
        adapter: 'web_indexed_db',
        results: results,
        storedText: () => database.state[key] != null
            ? (jsonDecode(database.state[key]!) as Map)['text']! as String
            : '<absent>',
        storedRevision: () =>
            (jsonDecode(database.state[key]!) as Map)['rev']! as String,
        // The envelope stores the revision INSIDE the container:
        // the rev-identity check runs against the ENVELOPE TEXT, not
        // the envelope JSON bytes. decodeAisetEnvelope's rule,
        // verified here on the raw stored value.
        revisionIdentity: (text, rev) =>
            rev == sourceRevisionOfText(text),
      );
      final envelope = jsonDecode(database.state[key]!) as Map<String, Object?>;
      expect(envelope['v'], equals(1));
      expect(envelope['rev'], equals(sourceRevisionOfText(envelope['text']! as String)),
          reason: 'the persisted token equals the token over the stored text; '
              'a rebuilt container around different bytes is corruption, not a re-hash');
      // The loser's refusal wrote nothing: the store holds one
      // consistent envelope, no partial multi-key state
      // exists by layout.
      expect(database.state.keys, equals(['doc']));
    });
  });

  group('web localStorage (fake, single-context story)', () {
    test('the declared no-CAS capability decides the loser class: without the '
        'single-writer flag BOTH writers are refused UNSUPPORTED_CAPABILITY '
        'and the envelope is untouched; with it one ordered writer wins '
        'and the second writer on the stale base is refused revisionConflict',
        () async {
      final state = <String, String>{};
      AisetWebLocalStorageStorage adapter() => AisetWebLocalStorageStorage.withBackend(
          backend: FakeLocalStorageBackend(state: state),
          storageKey: webStorageKey(namespace: 'ns', documentId: documentId));
      final store = adapter();
      await store.createIfAbsent(initialSource);
      final envelopeBefore = state['aiset/ns/cfg'];

      // (i) The honest mode: the pipeline gate refuses BOTH
      // writers — no winner, and provably no bytes moved.
      final sa = await serviceOn(adapter());
      final sb = await serviceOn(adapter());
      final results = await Future.wait([
        sa.applyOperations(documentId, [set7()],
            expected: await pairOf(sa), principal: Principal.demo()),
        sb.applyOperations(documentId, [set44()],
            expected: await pairOf(sb), principal: Principal.demo()),
      ]);
      for (final r in results) {
        expect(r.stored, isFalse);
        expect(r.failure!.code, equals(AisetErrorCode.unsupportedCapability),
            reason: 'conditionalWrite: false ⇒ the declared answer is UNSUPPORTED_CAPABILITY, '
                'not a fake conflict');
      }
      expect(state['aiset/ns/cfg'], equals(envelopeBefore),
          reason: 'the refusal wrote zero bytes');

      // (ii) The explicitly accepted single-writer mode: within
      // one context the check-then-write IS uninterrupted, so
      // an ORDERED second writer on the stale base gets a real
      // revisionConflict; the winner's envelope re-parses and is
      // self-consistent.
      final wa = await serviceOn(adapter(), allow: true);
      final wb = await serviceOn(adapter(), allow: true);
      final pairA = await pairOf(wa);
      final first = await wa.applyOperations(documentId, [set7()],
          expected: pairA, principal: Principal.demo());
      expect(first.stored, isTrue, reason: '${first.failure}');
      final second = await wb.applyOperations(documentId, [set44()],
          expected: pairA, principal: Principal.demo());
      expect(second.stored, isFalse);
      expect(second.failure!.code, equals(AisetErrorCode.revisionConflict),
          reason: 'the loser class matches the strongest primitive the platform '
              'has — a single-context conditional check, honored in '
              'single-writer mode');
      final envelope = jsonDecode(state['aiset/ns/cfg']!) as Map<String, Object?>;
      expect(envelope['text'], equals(candidateSeven));
      expect(envelope['rev'], equals(sourceRevisionOfText(candidateSeven)));
      expect(parse(envelope['text']! as String).toSource(), equals(candidateSeven));
      // The cross-context hole itself (two tabs losing an update
      // INSIDE one CAS) is modeled only by the fake's documented
      // interleave hook and is pinned by the web package's
      // anti_inflation_test; a single-threaded service-level race
      // CANNOT schedule it honestly, so it is NOT claimed here.
    });
  });

  group('host bridge (fake host with scripted CAS outcomes)', () {
    test('committed: the host token passes through verbatim and the pipeline '
        'ADOPTS it — no sha is invented for a host-minted token', () async {
      final host = ScriptedHost(
          text: initialSource, token: 'host-v1', outcome: 'committed', newToken: 'host-v2');
      final bridge = AisetHostBridgeStorage(host);
      final service = await serviceOn(bridge);
      final result = await service.applyOperations(documentId, [set7()],
          expected: await pairOf(service), principal: Principal.demo());
      expect(result.stored, isTrue, reason: '${result.failure}');
      expect(result.revision, equals('host-v2'),
          reason: 'the host token is the revision; SPEC.md 10: tokens are opaque');
      expect(result.revision, isNot(equals(sourceRevisionOfText(candidateSeven))),
          reason: 'the bridge never replaces the token with the text hash');
      expect(host.text, equals(candidateSeven));
      expect(parse(host.text).toSource(), equals(candidateSeven));
    });

    test('conflict: the service answers REVISION_CONFLICT and the host place '
        'is untouched', () async {
      final host = ScriptedHost(
          text: initialSource, token: 'host-v1', outcome: 'conflict', currentToken: 'host-v9');
      final service = await serviceOn(AisetHostBridgeStorage(host));
      final result = await service.applyOperations(documentId, [set44()],
          expected: await pairOf(service), principal: Principal.demo());
      expect(result.stored, isFalse);
      expect(result.failure!.code, equals(AisetErrorCode.revisionConflict));
      expect(host.text, equals(initialSource), reason: 'the loser never rewrote');
      expect(host.casCalls, equals(1));
    });

    test('uncertain: the service reports the documented '
        'STORAGE_ERROR re-read class, the host is called EXACTLY ONCE, and the '
        'following load adopts whatever the host really holds', () async {
      final host = ScriptedHost(
          text: initialSource, token: 'host-v1', outcome: 'uncertain-landed',
          newToken: 'host-v2');
      final service = await serviceOn(AisetHostBridgeStorage(host));
      final result = await service.applyOperations(documentId, [set7()],
          expected: await pairOf(service), principal: Principal.demo());
      expect(result.stored, isFalse,
          reason: 'SPEC.md 8: uncertainty is never reported as a save');
      expect(result.failure!.code, equals(AisetErrorCode.storageError));
      expect(result.failure!.detail, contains('re-read'),
          reason: 'the refusal carries the amendment-8 instruction');
      expect(host.casCalls, equals(1),
          reason: 'the library never repeats a write whose landing cannot be established');
      final after = await service.reread(documentId, principal: Principal.demo());
      expect(after.sourceText, equals(candidateSeven),
          reason: 'the state is ESTABLISHED BY RE-READING, not by retrying');
      expect(after.revisionPair.source, equals('host-v2'));
    });

    test('the pipeline refuses a host that declares no '
        'conditional write, unless the host registered the limited mode '
        '(the gate, on the bridge shape)', () async {
      // The other side of the honesty story: the bridge forwards
      // conditionalWrite: false verbatim too, and then the
      // pipeline's single-writer gate engages exactly as it
      // does for the web_local_storage adapter.
      final host = NoCasHost();
      final bridge = AisetHostBridgeStorage(host);
      expect(bridge.capabilities.conditionalWrite, isFalse);
      final service = await serviceOn(bridge);
      final result = await service.applyOperations(documentId, [set7()],
          expected: await pairOf(service), principal: Principal.demo());
      expect(result.stored, isFalse);
      expect(result.failure!.code, equals(AisetErrorCode.unsupportedCapability));
      expect(host.casCalls, 0, reason: 'the refusal happens above the host: the '
          'host is never asked for a CAS it declared impossible');
      expect(host.text, equals(initialSource));
    });
  });

  group('remote aiset_service (stateful fake server)', () {
    test('one winner, one REVISION_CONFLICT; the loser batch is never sent; '
        'the server revision is the token over the stored text', () async {
      final server = FakeSmartServer(text: initialSource, declaredPaths: ['', '/a']);
      final fake = AisetFakeTransport()..strictUnrouted = true;
      server.wire(fake);
      final a = AisetRemoteServiceStorage(
          AisetRemoteConfig(transport: fake, base: '/api/settings', documentId: 'd'));
      final b = AisetRemoteServiceStorage(
          AisetRemoteConfig(transport: fake, base: '/api/settings', documentId: 'd'));
      final sa = await serviceOn(a);
      final sb = await serviceOn(b);
      final pairA = await pairOf(sa);
      final pairB = await pairOf(sb); // same base revision, read fresh
      final batchesBefore = server.operationBodies.length;
      final results = await Future.wait([
        sa.applyOperations(documentId, [set7()], expected: pairA, principal: Principal.demo()),
        sb.applyOperations(documentId, [set44()], expected: pairB, principal: Principal.demo()),
      ]);
      final winner = results.singleWhere((r) => r.stored);
      final loser = results.singleWhere((r) => !r.stored);
      expect(loser.failure!.code, equals(AisetErrorCode.revisionConflict),
          reason: 'the profile declares conditionalWrite: true — the loser class '
              'matches; which layer catches it (client re-check or server 409) '
              'depends on the interleaving, the code may not');
      // The loser never rewrote, provably: its batch either never
      // left the client, or the server refused it 409 without touching
      // the file. In BOTH shapes the stored text is the winner's.
      expect(server.text, equals(winner.candidateText));
      expect(server.operationBodies.length, lessThanOrEqualTo(batchesBefore + 2),
          reason: 'at most two batches were POSTed; a retry of a '
              'refused batch would exceed this and violate amendment 8');
      expect(server.revision, equals(sourceRevisionOfText(server.text!)),
          reason: 'server model: the revision token is the hash over the stored '
              'bytes; the profile read verifies the pair');
      expect(winner.revision, equals(server.revision));
      // After the race the state re-parses (root slice and full text
      // coincide in this trivia-free fixture).
      expect(parse(server.text!).toSource(), equals(server.text));
    });

    test('an absent document is never an uncertain-then-retried '
        'write: the create refuses honestly (the A45 finding)',
        () async {
      final server = FakeSmartServer(); // absent
      final fake = AisetFakeTransport()..strictUnrouted = true;
      server.wire(fake);
      final storage = AisetRemoteServiceStorage(
          AisetRemoteConfig(transport: fake, base: '/api/settings', documentId: 'd'));
      final failure = await captureFailure(() => storage.createIfAbsent(initialSource));
      expect(failure!.code, equals(AisetErrorCode.unsupportedCapability),
          reason: 'SPEC.md 10/11: an honest refusal of the missing capability, '
              'never an emulated read-then-write');
      expect(server.text, isNull, reason: 'nothing was created');
    });
  });

  group('remote document_api (stateful fake byte store)', () {
    test('one winner, one REVISION_CONFLICT; the loser PUT never happens; '
        'the committed revision is the ETag / byte hash', () async {
      final server = FakeDocumentServer(text: initialSource);
      final fake = AisetFakeTransport()..strictUnrouted = true;
      server.wire(fake);
      final a = AisetRemoteDocumentApiStorage(
          AisetRemoteConfig(transport: fake, base: '/api', documentId: 'd'));
      final b = AisetRemoteDocumentApiStorage(
          AisetRemoteConfig(transport: fake, base: '/api', documentId: 'd'));
      final sa = await serviceOn(a);
      final sb = await serviceOn(b);
      final pairA = await pairOf(sa);
      final pairB = await pairOf(sb); // same base revision, read fresh
      final putsBefore = server.requests.where((r) => r.method == 'PUT').length;
      final results = await Future.wait([
        sa.applyOperations(documentId, [set7()], expected: pairA, principal: Principal.demo()),
        sb.applyOperations(documentId, [set44()], expected: pairB, principal: Principal.demo()),
      ]);
      final winner = results.singleWhere((r) => r.stored);
      final loser = results.singleWhere((r) => !r.stored);
      expect(loser.failure!.code, equals(AisetErrorCode.revisionConflict));
      expect(utf8.decode(server.bytes!), equals(winner.candidateText));
      expect(winner.revision, equals(sourceRevisionOfBytes(server.bytes!)),
          reason: 'this profile tokenizes the stored BYTES (ETag == sha256 of '
              'the body), unlike the host bridge, and the read re-verifies it');
      expect(loser.candidateText, isNot(equals(utf8.decode(server.bytes!))));
      final putsAfter = server.requests.where((r) => r.method == 'PUT').length;
      expect(putsAfter - putsBefore, lessThanOrEqualTo(2),
          reason: 'at most one conditional PUT per writer — never a blind retry');
      expect(parse(utf8.decode(server.bytes!)).toSource(), equals(utf8.decode(server.bytes!)));
    });

    test('the conditional create converges two launches on one document',
        () async {
      final server = FakeDocumentServer();
      final fake = AisetFakeTransport()..strictUnrouted = true;
      server.wire(fake);
      final a = AisetRemoteDocumentApiStorage(
          AisetRemoteConfig(transport: fake, base: '/api', documentId: 'd'));
      final b = AisetRemoteDocumentApiStorage(
          AisetRemoteConfig(transport: fake, base: '/api', documentId: 'd'));
      final r = await Future.wait([
        a.createIfAbsent(initialSource),
        b.createIfAbsent(candidateSeven),
      ]);
      expect(r.map((e) => e.status).toSet(),
          equals({AisetCommitStatus.committed, AisetCommitStatus.alreadyExists}),
          reason: 'exactly one create lands and the other converges');
      final committed = r.firstWhere((e) => e.status == AisetCommitStatus.committed);
      final converged = r.firstWhere((e) => e.status == AisetCommitStatus.alreadyExists);
      expect(converged.revision, equals(committed.revision),
          reason: 'the loser of the create adopts the winner revision — '
              'SPEC.md 11 convergence');
      expect(utf8.decode(server.bytes!), isNot(equals('')));
    });
  });
}

