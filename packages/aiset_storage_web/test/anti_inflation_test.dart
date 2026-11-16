import 'package:aiset_core/aiset_core.dart';
import 'package:aiset_storage_web/aiset_storage_web.dart';
import 'package:test/test.dart';

import 'test_utils/fake_indexed_db.dart';
import 'test_utils/fake_local_storage.dart';
import 'test_utils/helpers.dart';

/// The ANTI-INFLATION tests: the scenarios that make the
/// capability table in `capabilities_test.dart` true
/// rather than decorative. Each test demonstrates a
/// concrete failure of a STRONGER claim — if the
/// localStorage adapter's `conditionalWrite` or
/// `crossContextConcurrency` were flipped to `true`, the
/// behavior asserted here is the bug that claim would hide.
/// The IndexedDB counterpart shows the SAME scenario ending
/// in a refusal, which is what licenses that adapter's
/// `true` flags.
///
/// FAKE FIDELITY NOTE (read before judging these):
/// a real localStorage is shared between CONCURRENT
/// JavaScript contexts (separate tabs, possibly separate
/// threads/processes), and the HTML storage specification
/// tells authors to assume there is NO LOCKING between
/// them ("...read the value of a key, increment its
/// value, then write it back out ... in two different
/// browser windows ... might end up using the same 'unique'
/// identifier for both sessions"). Single-threaded Dart
/// cannot interleave two synchronous call sequences by
/// itself, so the fake provides
/// [FakeLocalStorageBackend.interleaveAfterRead]: a hook
/// that runs another context's operation BETWEEN the
/// adapter's `getItem` and its `setItem` — the exact
/// window the spec's lost-update example describes. The
/// hook models a property of the PLATFORM that a VM fake
/// cannot otherwise reproduce; the adapter is
/// unaware of it, and the same code, run without the
/// hook, is a correct single-writer localStorage.
void main() {
  group('a localStorage CAS is not race-free across contexts', () {
    test('the adapter reads and writes with TWO separate operations',
        () async {
      // The structural premise of everything below: the
      // localStorage CAS is getItem-then-setItem. If it
      // were a single platform-level compare-and-set,
      // the lost update could not happen.
      final backend = FakeLocalStorageBackend();
      final storage = AisetWebLocalStorageStorage.withBackend(
          backend: backend,
          storageKey: webStorageKey(namespace: 'ns', documentId: 'doc'));
      await storage.createIfAbsent('{ v: 1 }');
      backend.operationLog.clear();
      await storage.compareAndSwap(
          expectedRevision: revisionOf('{ v: 1 }'), sourceText: '{ v: 2 }');
      expect(backend.operationLog,
          ['getItem aiset/ns/doc', 'setItem aiset/ns/doc'],
          reason: 'the whole CAS is these two unguarded operations');
    });

    test('a foreign tab write BETWEEN the two operations lands '
        'as a silent lost update — the guarantee the flags must not claim',
        () async {
      // The scenario: tab A reads (matching revision),
      // tab B commits its own change, tab A writes — over
      // B's committed version. This is exactly the
      // hole a `conditionalWrite: true` claim would hide.
      final database = <String, String>{};
      final tabABackend = FakeLocalStorageBackend(state: database);
      final tabA = AisetWebLocalStorageStorage.withBackend(
          backend: tabABackend,
          storageKey: webStorageKey(namespace: 'ns', documentId: 'doc'));
      final tabB = AisetWebLocalStorageStorage.withBackend(
          backend: FakeLocalStorageBackend(state: database),
          storageKey: webStorageKey(namespace: 'ns', documentId: 'doc'));

      await tabA.createIfAbsent('{ v: 1 }');
      final shared = await tabA.read();

      // tabB's CAS body is fully synchronous (the
      // localStorage adapter never awaits), so calling it
      // inside the hook commits B's write after tabA's
      // getItem read the old value and before tabA's
      // setItem runs — the "no locking" window.
      tabABackend.interleaveAfterRead = () {
        tabB.compareAndSwap(
            expectedRevision: shared.revision, sourceText: '{ v: "B won" }');
      };

      final lost = await tabA.compareAndSwap(
          expectedRevision: shared.revision, sourceText: '{ v: "A" }');
      expect(lost.status, AisetCommitStatus.committed,
          reason: 'A believes its write landed on the base it checked');
      expect((await tabA.read()).sourceText, '{ v: "A" }',
          reason: "A clobbered B's committed version — the lost update "
              'the spec predicts. A localStorage adapter claiming '
              'conditionalWrite/crossContextConcurrency sells this hole.');
    });

    test('createIfAbsent across two contexts can double-create', () async {
      // The same class of gap on the create path: two
      // contexts that both see "absent" both create, and the
      // second silently wins. This is why even the
      // create on localStorage is only per-context safe.
      final database = <String, String>{};
      final tabABackend = FakeLocalStorageBackend(state: database);
      final tabA = AisetWebLocalStorageStorage.withBackend(
          backend: tabABackend,
          storageKey: webStorageKey(namespace: 'ns', documentId: 'doc'));
      final tabB = AisetWebLocalStorageStorage.withBackend(
          backend: FakeLocalStorageBackend(state: database),
          storageKey: webStorageKey(namespace: 'ns', documentId: 'doc'));

      tabABackend.interleaveAfterRead = () {
        tabB.createIfAbsent('{ v: "B" }');
      };
      final first = await tabA.createIfAbsent('{ v: "A" }');
      expect(first.status, AisetCommitStatus.committed);
      expect((await tabA.read()).sourceText, '{ v: "A" }',
          reason: "A clobbered B's create too: this backend has no "
              'atomic check-then-write; SPEC.md 8/10 are explicit that this '
              'mode MUST NOT claim otherwise');
    });
  });

  group('the same scenarios under IndexedDB are refused', () {
    test('a second writer over one database cannot clobber the first',
        () async {
      // Point-for-point contrast: identical scenario, real
      // serialized transaction backend, the stale writer is
      // REFUSED instead of silently overwriting. This is the
      // evidence that licenses web_indexed_db's
      // `conditionalWrite: true` / `crossContextConcurrency:
      // true` while web_local_storage must declare false.
      final database = FakeIndexedDbDatabase();
      final tabA = AisetWebIndexedDbStorage.withBackend(
          backend: FakeIndexedDbBackend(database: database), documentKey: 'doc');
      final tabB = AisetWebIndexedDbStorage.withBackend(
          backend: FakeIndexedDbBackend(database: database), documentKey: 'doc');
      await tabA.createIfAbsent('{ v: 1 }');
      final shared = await tabA.read();

      final results = await Future.wait([
        tabA.compareAndSwap(expectedRevision: shared.revision, sourceText: '{ v: "A" }'),
        tabB.compareAndSwap(expectedRevision: shared.revision, sourceText: '{ v: "B" }'),
      ]);
      final committed = results.where((r) => r.isCommitted);
      final refused =
          results.where((r) => r.status == AisetCommitStatus.revisionConflict);
      expect(committed, hasLength(1));
      expect(refused, hasLength(1),
          reason: 'the stale writer is refused — a lost update is impossible here');
      final now = await tabA.read();
      expect(now.sourceText, isNot('{ v: 1 }'));
      expect(refused.single.revision, now.revision);
    });

    test("a cross-context transaction committed BETWEEN a tab's "
        'get and its commit cannot be clobbered either', () async {
      // The airtight version. A real second tab runs on
      // its own thread; its whole committed transaction can
      // land in the window between THIS tab's get and its
      // commit. The fake models that window with an
      // after-get hook that starts a SECOND COMPLETE
      // readwrite transaction through the database — a
      // genuine concurrent context, not a bare map write.
      //
      // Why the adapter is safe: readwrite transactions on
      // one store are SERIALIZED per origin. The tab already
      // in its transaction (A) completes and commits first;
      // B's transaction, requested mid-flight, is
      // enqueued behind it and its get therefore
      // reads A's committed value — so B's CAS check
      // against the shared base fails. B is
      // refused; A's value survives; no lost update.
      final database = FakeIndexedDbDatabase();
      final tabA = AisetWebIndexedDbStorage.withBackend(
          backend: FakeIndexedDbBackend(database: database), documentKey: 'doc');
      final tabB = AisetWebIndexedDbStorage.withBackend(
          backend: FakeIndexedDbBackend(database: database), documentKey: 'doc');
      await tabA.createIfAbsent('{ v: 1 }');
      final shared = await tabA.read();

      Future<AisetCommitResult>? bRacing;
      database.afterGetOf = (int id, String key) {
        bRacing ??= tabB.compareAndSwap(
            expectedRevision: shared.revision, sourceText: '{ v: "B mid-flight" }');
      };
      // A's transaction reads (get), the hook starts B's
      // transaction, then A decides + puts + commits.
      final resultA = await tabA.compareAndSwap(
          expectedRevision: shared.revision, sourceText: '{ v: "A" }');
      final resultB = await bRacing;

      expect(resultA.status, AisetCommitStatus.committed,
          reason: "A's transaction was already in flight and "
              'commits first');
      expect(resultB!.status, AisetCommitStatus.revisionConflict,
          reason: 'B, enqueued behind A by the store serialization, reads A\'s '
              'committed value and is refused — the mid-flight cross-context '
              'writer does NOT clobber; compare the localStorage '
              "test above where it does");
      expect((await tabA.read()).sourceText, '{ v: "A" }');
    });

    test('the fake really serializes readwrite transactions: one never '
        'overlaps another', () async {
      // The premise the tests above stand on, asserted
      // directly on the fake: the database's transaction log
      // shows each transaction fully settled (closed by its
      // commit/rollback) before the next begins — no two
      // transactions overlap on the store. This is
      // the property the adapter's cross-context claim rests
      // on (a real backend provides it per origin per store;
      // the fake provides it per database).
      final database = FakeIndexedDbDatabase();
      final a = AisetWebIndexedDbStorage.withBackend(
          backend: FakeIndexedDbBackend(database: database), documentKey: 'doc');
      final b = AisetWebIndexedDbStorage.withBackend(
          backend: FakeIndexedDbBackend(database: database), documentKey: 'doc');
      await a.createIfAbsent('{ v: 1 }');
      await Future.wait([
        a.compareAndSwap(expectedRevision: revisionOf('{ v: 1 }'), sourceText: '{ v: "A" }'),
        b.compareAndSwap(expectedRevision: revisionOf('{ v: 1 }'), sourceText: '{ v: "B" }'),
      ]);
      final active = <String>{};
      for (final line in database.eventLog) {
        final begin = RegExp(r'^begin (\d+)').firstMatch(line);
        final end = RegExp(r'^(?:commit|rollback) (\d+)').firstMatch(line);
        if (begin != null) {
          expect(active, isEmpty,
              reason: 'a transaction began while another was still open: '
                  '${database.eventLog.join(' | ')}');
          active.add(begin.group(1)!);
        } else if (end != null) {
          expect(active, contains(end.group(1)!));
          active.remove(end.group(1)!);
        }
      }
      expect(active, isEmpty);
    });
  });
}
