import 'package:aiset_core/aiset_core.dart';
import 'package:aiset_storage_web/aiset_storage_web.dart';
import 'package:aiset_storage_web/src/envelope.dart' show encodeAisetEnvelope;
import 'package:test/test.dart';

import 'test_utils/fake_indexed_db.dart';
import 'test_utils/fake_local_storage.dart';
import 'test_utils/helpers.dart';

/// The conditional-write contract at the port
/// boundary, for BOTH adapters (`SPEC.md` amendments 8 and 10):
/// the outcome classes, the untouched stored value on
/// every refusal, and — where the backend supports
/// it — the interleaved two-writer proof
/// that makes `conditionalWrite: true` honest.
///
/// The localStorage half documents the SAME
/// outcomes the adapter DOES honor (a refusal is a
/// refusal even without a cross-context promise) while
/// `anti_inflation_test.dart` shows what it CANNOT honor.
void main() {
  group('web_local_storage', () {
    late FakeLocalStorageBackend backend;
    late AisetWebLocalStorageStorage storage;

    setUp(() {
      backend = FakeLocalStorageBackend();
      storage = AisetWebLocalStorageStorage.withBackend(
        backend: backend,
        storageKey: webStorageKey(namespace: 'ns', documentId: 'doc'),
      );
    });

    test('a matching revision commits and reports the new revision',
        () async {
      await storage.createIfAbsent('{ a: 1 }');
      final stored = await storage.read();
      final result = await storage.compareAndSwap(
          expectedRevision: stored.revision, sourceText: '{ a: 2 }');
      expect(result.status, AisetCommitStatus.committed);
      expect(result.revision, revisionOf('{ a: 2 }'));
      expect((await storage.read()).sourceText, '{ a: 2 }');
    });

    test('a stale revision is refused and the stored text is untouched',
        () async {
      await storage.createIfAbsent('{ a: 1 }');
      final stored = await storage.read();
      // A second write moves the revision on.
      await storage.compareAndSwap(
          expectedRevision: stored.revision, sourceText: '{ a: 2 }');
      final stale = await storage.compareAndSwap(
          expectedRevision: stored.revision, sourceText: '{ a: 3 }');
      expect(stale.status, AisetCommitStatus.revisionConflict);
      expect(stale.revision, revisionOf('{ a: 2 }'),
          reason: 'a conflict reports the CURRENT token');
      expect((await storage.read()).sourceText, '{ a: 2 }',
          reason: 'the refusal wrote nothing');
    });

    test('CAS over an absent document refuses without creating', () async {
      final result = await storage.compareAndSwap(
          expectedRevision: revisionOf('whatever'), sourceText: '{ a: 1 }');
      expect(result.status, AisetCommitStatus.revisionConflict);
      expect(backend.state, isEmpty,
          reason: 'the initial create is NOT smuggled through CAS');
    });

    test('a blank expected revision is rejected before any operation',
        () async {
      await storage.createIfAbsent('{ a: 1 }');
      final before = backend.operationLog.length;
      final result =
          await storage.compareAndSwap(expectedRevision: '  ', sourceText: '{ a: 2 }');
      expect(result.status, AisetCommitStatus.rejected);
      expect(backend.operationLog.length, before,
          reason: 'zero backend operations issued');
    });

    test('createIfAbsent commits once and never overwrites',
        () async {
      final first = await storage.createIfAbsent('{ a: 1 }');
      expect(first.status, AisetCommitStatus.committed);
      final second = await storage.createIfAbsent('{ a: 2 }');
      expect(second.status, AisetCommitStatus.alreadyExists);
      expect(second.revision, revisionOf('{ a: 1 }'));
      expect((await storage.read()).sourceText, '{ a: 1 }',
          reason: 'two launches: the first create wins, the second is refused');
    });

    test('two contexts racing the create: the create is only '
        'per-context atomic here, and the port says so', () async {
      // The honesty mirror of the conditionalWrite tests, for the
      // create path. SEQUENTIALLY, a second context over the same
      // origin map sees the first context's document and converges
      // (alreadyExists with the first revision) — the port
      // outcome holds. What this backend CANNOT promise is
      // the CONCURRENT case, and `anti_inflation_test.dart`
      // pins exactly that: with another tab's create landing between
      // this adapter's getItem and its setItem, both answer
      // `committed` and the last write wins. The
      // capabilities therefore declare
      // `crossContextConcurrency: false`, and
      // `web_indexed_db` is the mode a multi-window document
      // must use.
      final state = <String, String>{};
      final tabA = AisetWebLocalStorageStorage.withBackend(
          backend: FakeLocalStorageBackend(state: state),
          storageKey: webStorageKey(namespace: 'ns', documentId: 'doc'));
      await tabA.createIfAbsent('{ v: "A" }');
      final tabB = AisetWebLocalStorageStorage.withBackend(
          backend: FakeLocalStorageBackend(state: state),
          storageKey: webStorageKey(namespace: 'ns', documentId: 'doc'));
      final converged = await tabB.createIfAbsent('{ v: "B" }');
      expect(converged.status, AisetCommitStatus.alreadyExists);
      expect(converged.revision, revisionOf('{ v: "A" }'));
      expect(state, hasLength(1), reason: 'one key, one document');
      expect((await tabB.read()).sourceText, '{ v: "A" }');
    });
  });

  group('web_indexed_db', () {
    late FakeIndexedDbBackend backend;
    late AisetWebIndexedDbStorage storage;

    setUp(() {
      backend = FakeIndexedDbBackend();
      storage =
          AisetWebIndexedDbStorage.withBackend(backend: backend, documentKey: 'doc');
    });

    test('a matching revision commits and reports the new revision', () async {
      await storage.createIfAbsent('{ a: 1 }');
      final stored = await storage.read();
      final result = await storage.compareAndSwap(
          expectedRevision: stored.revision, sourceText: '{ a: 2 }');
      expect(result.status, AisetCommitStatus.committed);
      expect(result.revision, revisionOf('{ a: 2 }'));
      expect((await storage.read()).sourceText, '{ a: 2 }');
    });

    test('a stale revision is refused and the stored text is untouched',
        () async {
      await storage.createIfAbsent('{ a: 1 }');
      final stored = await storage.read();
      await storage.compareAndSwap(
          expectedRevision: stored.revision, sourceText: '{ a: 2 }');
      final stale = await storage.compareAndSwap(
          expectedRevision: stored.revision, sourceText: '{ a: 3 }');
      expect(stale.status, AisetCommitStatus.revisionConflict);
      expect(stale.revision, revisionOf('{ a: 2 }'));
      expect((await storage.read()).sourceText, '{ a: 2 }');
    });

    test('the refusal rolls its transaction back: no partial state',
        () async {
      await storage.createIfAbsent('{ a: 1 }');
      final stored = await storage.read();
      final commitBefore = backend.database.eventLog
          .where((line) => line.startsWith('commit'))
          .length;
      final stale = await storage.compareAndSwap(
          expectedRevision: 'sha256:${'0' * 32}', sourceText: '{ a: 9 }');
      expect(stale.status, AisetCommitStatus.revisionConflict);
      // The stored container is byte-identical:
      // the refused transaction stored nothing.
      final key = 'doc';
      expect(backend.database.state[key], encodeAisetEnvelope(
          sourceText: stored.sourceText, revision: stored.revision));
      final commitAfter = backend.database.eventLog
          .where((line) => line.startsWith('commit'))
          .length;
      expect(commitAfter, commitBefore,
          reason: 'a refusal commits no transaction');
    });

    test('CAS over an absent document refuses without creating', () async {
      final result = await storage.compareAndSwap(
          expectedRevision: revisionOf('whatever'), sourceText: '{ a: 1 }');
      expect(result.status, AisetCommitStatus.revisionConflict);
      expect(backend.database.state, isEmpty);
    });

    test('a blank expected revision is rejected before any transaction',
        () async {
      await storage.createIfAbsent('{ a: 1 }');
      final begins = backend.database.eventLog
          .where((line) => line.startsWith('begin'))
          .length;
      final result =
          await storage.compareAndSwap(expectedRevision: '', sourceText: '{ a: 2 }');
      expect(result.status, AisetCommitStatus.rejected);
      expect(
          backend.database.eventLog.where((line) => line.startsWith('begin')).length,
          begins,
          reason: 'no transaction even started');
    });

    test('createIfAbsent commits once and never overwrites', () async {
      final first = await storage.createIfAbsent('{ a: 1 }');
      expect(first.status, AisetCommitStatus.committed);
      final second = await storage.createIfAbsent('{ a: 2 }');
      expect(second.status, AisetCommitStatus.alreadyExists);
      expect(second.revision, revisionOf('{ a: 1 }'));
      expect((await storage.read()).sourceText, '{ a: 1 }');
    });

    test('two contexts racing the create through the transaction: '
        'exactly one create commits, the other converges', () async {
      // The cross-context proof behind the create on this
      // backend, the mirror of the concurrent-CAS test
      // below: two independent adapters ("tabs") over one
      // origin store, both starting from an ABSENT
      // document. The exists-check and the put run inside ONE
      // readwrite transaction and the store serializes those, so
      // the second transaction's get sees the first one's
      // committed envelope — one `committed`, one
      // `alreadyExists` with the WINNER's revision, and the
      // document holds exactly one complete text. This is the
      // guarantee `web_local_storage` cannot make
      // (anti_inflation_test.dart shows it double-create).
      final database = FakeIndexedDbDatabase();
      final tabA = AisetWebIndexedDbStorage.withBackend(
          backend: FakeIndexedDbBackend(database: database), documentKey: 'doc');
      final tabB = AisetWebIndexedDbStorage.withBackend(
          backend: FakeIndexedDbBackend(database: database), documentKey: 'doc');

      final results = await Future.wait([
        tabA.createIfAbsent('{ v: "A" }'),
        tabB.createIfAbsent('{ v: "B" }'),
      ]);
      const candidateTexts = ['{ v: "A" }', '{ v: "B" }'];
      final created = results.where((r) => r.isCommitted).toList();
      final converged =
          results.where((r) => r.status == AisetCommitStatus.alreadyExists).toList();
      expect(created, hasLength(1), reason: 'exactly one create lands: $results');
      expect(converged, hasLength(1),
          reason: 'the other launch converges instead of clobbering: $results');
      final loserIndex =
          results.indexWhere((r) => r.status == AisetCommitStatus.alreadyExists);
      final winnerText = candidateTexts[1 - loserIndex];
      final now = await tabA.read();
      expect(now.sourceText, winnerText, reason: 'the winner created; the loser did not');
      expect(database.state.values, hasLength(1),
          reason: 'one key, one complete document — no double create, no mix');
      expect(converged.single.revision, now.revision,
          reason: 'the loser is handed the EXISTING revision so both '
              'launches end up on the same token');
      expect(created.single.revision, now.revision);
    });

    test('a cross-context create committed BETWEEN a tab\'s get and '
        'its commit cannot double-create either', () async {
      // The airtight version, mirroring the CAS mid-flight
      // test: B's WHOLE create transaction is started after A's
      // transaction already read "absent". The serialized
      // queue runs A to its commit first, so B's get sees A's
      // committed envelope and B answers alreadyExists
      // with A's revision — the loser never writes over the
      // winner.
      final database = FakeIndexedDbDatabase();
      final tabA = AisetWebIndexedDbStorage.withBackend(
          backend: FakeIndexedDbBackend(database: database), documentKey: 'doc');
      final tabB = AisetWebIndexedDbStorage.withBackend(
          backend: FakeIndexedDbBackend(database: database), documentKey: 'doc');

      Future<AisetCommitResult>? bRacing;
      database.afterGetOf = (int id, String key) {
        bRacing ??= tabB.createIfAbsent('{ v: "B" }');
      };
      final resultA = await tabA.createIfAbsent('{ v: "A" }');
      final resultB = await bRacing;

      expect(resultA.status, AisetCommitStatus.committed,
          reason: "A's transaction was already in flight and commits first");
      expect(resultB!.status, AisetCommitStatus.alreadyExists,
          reason: 'B, enqueued behind A by the store serialization, reads '
              "A's committed envelope and converges — compare the "
              'localStorage case in anti_inflation_test.dart where both '
              'contexts create and the last one silently wins');
      expect(resultB.revision, resultA.revision,
          reason: 'the loser converges on the winner, not on its own candidate');
      expect((await tabB.read()).sourceText, '{ v: "A" }');
      expect(database.state.values, hasLength(1));
    });

    test('the CAS is one readwrite transaction, not a check in one and a '
        'write in another', () async {
      // The structural proof behind `conditionalWrite: true`:
      // the get, the put and the commit belong to ONE
      // transaction id, and the next writer's
      // transaction only begins after this one settled.
      await storage.createIfAbsent('{ a: 1 }');
      final stored = await storage.read();
      backend.database.eventLog.clear();
      final result = await storage.compareAndSwap(
          expectedRevision: stored.revision, sourceText: '{ a: 2 }');
      expect(result.status, AisetCommitStatus.committed);
      final log = backend.database.eventLog;
      final rwBegin = log.indexWhere((line) => line.contains('(readwrite)'));
      expect(rwBegin, greaterThanOrEqualTo(0));
      final id = RegExp(r'begin (\d+)').firstMatch(log[rwBegin])!.group(1);
      expect(log, contains('get $id doc'));
      expect(log, contains('put $id doc'));
      expect(log, contains('commit $id'));
      // And the order inside the log is
      // begin → get → put → commit: the comparison (the
      // body between get and put) happened INSIDE
      // the transaction.
      final order = [
        log.indexOf('get $id doc'),
        log.indexOf('put $id doc'),
        log.indexOf('commit $id'),
      ];
      expect(order, order.toList()..sort(),
          reason: 'the request chain of one transaction is ordered: '
              '${log.join(' | ')}');
    });

    test('two concurrent writers through the transaction: the '
        'stale one is refused, the committed one survives', () async {
      // This is the scenario the localStorage
      // adapter CANNOT honor (anti_inflation_test.dart proves
      // it loses) and the IndexedDB adapter
      // DOES: both writers start from the
      // same read revision and race; the serialized
      // readwrite queue decides — exactly one
      // commits and the other is refused with its stored
      // value intact. Two in-process adapters over one
      // shared database model two same-origin tabs, because the
      // serialization the claim rests on is per-origin
      // and per-store, which the database-level queue
      // models (see the fake's fidelity notes).
      final database = FakeIndexedDbDatabase();
      final tabA = AisetWebIndexedDbStorage.withBackend(
          backend: FakeIndexedDbBackend(database: database), documentKey: 'doc');
      await tabA.createIfAbsent('{ a: 1 }');
      final shared = await tabA.read();

      final tabB = AisetWebIndexedDbStorage.withBackend(
          backend: FakeIndexedDbBackend(database: database), documentKey: 'doc');

      final results = await Future.wait([
        tabA.compareAndSwap(expectedRevision: shared.revision, sourceText: '{ a: "A" }'),
        tabB.compareAndSwap(expectedRevision: shared.revision, sourceText: '{ a: "B" }'),
      ]);
      const candidateTexts = ['{ a: "A" }', '{ a: "B" }'];
      final committed = results.where((r) => r.isCommitted).toList();
      final refused = results.where((r) => r.status == AisetCommitStatus.revisionConflict).toList();
      expect(committed, hasLength(1), reason: 'exactly one writer lands');
      expect(refused, hasLength(1), reason: 'the stale writer is refused');
      final loserIndex = results.indexWhere(
          (r) => r.status == AisetCommitStatus.revisionConflict);
      final winnerText = candidateTexts[1 - loserIndex];
      final now = await tabA.read();
      expect(now.sourceText, winnerText,
          reason: 'the winner wrote and the loser did not');
      expect(database.state.values, hasLength(1));
      expect(now.revision, revisionOf(winnerText));
      expect(refused.single.revision, now.revision,
          reason: 'the loser is told the CURRENT token so it can rebase');
    });
  });
}
