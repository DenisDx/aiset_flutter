import 'package:aiset_core/aiset_core.dart';
import 'package:aiset_storage_web/aiset_storage_web.dart';
import 'package:test/test.dart';

import 'test_utils/fake_indexed_db.dart';
import 'test_utils/fake_local_storage.dart';
import 'test_utils/helpers.dart';

/// Quota and availability mapped to the RIGHT outcome
/// class, and never to "absent" (`SPEC.md`
/// amendments 10, 11 and 26, STO-05): "a valid document within
/// the library limit may not fit the chosen storage, which
/// returns a storage error WITHOUT DAMAGING THE
/// PREVIOUS VERSION", and "an
/// unavailable backend is not an absent document".
///
/// Platform facts (HTML storage + IndexedDB specs, read
/// during this slice):
///
/// * localStorage `setItem`: "If value cannot be stored, throw a
///   QuotaExceededError. Set this's map[key] to value." —
///   the throw happens BEFORE the store, so the previous
///   value survives; the adapter reports
///   `rejected`, not `uncertain`.
/// * IndexedDB reports a commit-time
///   QuotaExceededError by aborting the WHOLE
///   transaction; nothing lands. Same `rejected`
///   mapping, and the fake models the rollback.
void main() {
  group('web_local_storage', () {
    late FakeLocalStorageBackend backend;
    late AisetWebLocalStorageStorage storage;

    setUp(() {
      backend = FakeLocalStorageBackend(quota: 2048);
      storage = AisetWebLocalStorageStorage.withBackend(
        backend: backend,
        storageKey: webStorageKey(namespace: 'ns', documentId: 'doc'),
      );
    });

    test('a quota refusal on CAS is `rejected`, not absent, '
        'and the previous version survives', () async {
      await storage.createIfAbsent('{ a: 1 }');
      final stored = await storage.read();
      final big = '{ a: 1 } // ${'x' * 4096}';
      final result = await storage.compareAndSwap(
          expectedRevision: stored.revision, sourceText: big);
      expect(result.status, AisetCommitStatus.rejected,
          reason: 'quota is a capacity refusal; the port has '
              'a status for it');
      expect((await storage.read()).sourceText, '{ a: 1 }',
          reason: 'the previous version is byte-intact');
    });

    test('a quota refusal on create is `rejected` and creates nothing',
        () async {
      final big = '{ a: 1 } // ${'x' * 4096}';
      final result = await storage.createIfAbsent(big);
      expect(result.status, AisetCommitStatus.rejected);
      expect(backend.state, isEmpty);
    });

    test('an unavailable backend is `STORAGE_ERROR`, never '
        '`NOT_FOUND`', () async {
      backend.available = false;
      final error = await captureError(storage.read());
      expect(error, isA<AisetFailure>());
      expect((error as AisetFailure).code, AisetErrorCode.storageError,
          reason: 'STO-05: a storage failure is not an absent document');
    });

    test('unavailability does not change the declared capabilities',
        () {
      // The capability table describes the BACKEND, not
      // this moment's health; availability is a read-time
      // outcome. (Amendment 11: absent/unavailable/invalid
      // stay distinct at the port, they are not flags.)
      backend.available = false;
      expect(storage.capabilities.persistent, isTrue);
    });

    test('an over-limit candidate is `rejected` before any write, '
        'and is distinct from quota', () async {
      await storage.createIfAbsent('{ a: 1 }');
      final stored = await storage.read();
      // A text over the LIBRARY limit (tiny), well under
      // the backend quota.
      final tiny = AisetWebLocalStorageStorage.withBackend(
        backend: backend,
        storageKey: webStorageKey(namespace: 'ns', documentId: 'doc'),
        settings: const AisetWebLocalStorageSettings(limits: Limits(maxFileSize: 8)),
      );
      final result =
          await tiny.compareAndSwap(expectedRevision: stored.revision, sourceText: '{ a: 2222222222 }');
      expect(result.status, AisetCommitStatus.rejected);
      expect(result.detail, contains('limit'));
      expect((await storage.read()).sourceText, '{ a: 1 }',
          reason: 'the library-limit refusal never '
              'reaches the backend, so the stored version is untouched');
    });
  });

  group('web_indexed_db', () {
    late FakeIndexedDbBackend backend;
    late AisetWebIndexedDbStorage storage;

    setUp(() {
      backend = FakeIndexedDbBackend(database: FakeIndexedDbDatabase(quota: 4096));
      storage =
          AisetWebIndexedDbStorage.withBackend(backend: backend, documentKey: 'doc');
    });

    test('a commit-time quota refusal is `rejected` and rolls the '
        'transaction back', () async {
      await storage.createIfAbsent('{ a: 1 }');
      final stored = await storage.read();
      final big = '{ a: 1 } // ${'x' * 8192}';
      final result = await storage.compareAndSwap(
          expectedRevision: stored.revision, sourceText: big);
      expect(result.status, AisetCommitStatus.rejected,
          reason: 'the transaction failed at commit and rolled back; '
              'the previous version is provably intact');
      expect((await storage.read()).sourceText, '{ a: 1 }');
      expect(backend.database.eventLog.any((line) => line.contains('(quota)')), isTrue,
          reason: 'the fake really evaluated the quota at commit time');
    });

    test('an unavailable database is `STORAGE_ERROR` on read and on '
        'open-for-write', () async {
      backend.available = false;
      final readError = await captureError(storage.read());
      expect((readError as AisetFailure).code, AisetErrorCode.storageError);
      final casError = await captureError(
          storage.compareAndSwap(expectedRevision: revisionOf('x'), sourceText: '{ a: 1 }'));
      expect((casError! as AisetFailure).code, AisetErrorCode.storageError,
          reason: 'a store we cannot open is a storage failure, not an '
              'absent document and not an uncertain write');
    });

    test('an over-limit candidate is `rejected` before any transaction',
        () async {
      await storage.createIfAbsent('{ a: 1 }');
      final stored = await storage.read();
      final tiny = AisetWebIndexedDbStorage.withBackend(
        backend: backend,
        documentKey: 'doc',
        settings: const AisetWebIndexedDbSettings(limits: Limits(maxFileSize: 8)),
      );
      backend.database.eventLog.clear();
      final result = await tiny.compareAndSwap(
          expectedRevision: stored.revision, sourceText: '{ a: 2222222222 }');
      expect(result.status, AisetCommitStatus.rejected);
      expect(
          backend.database.eventLog.where((line) => line.startsWith('begin')),
          isEmpty,
          reason: 'the refusal precedes any transaction');
    });

    test('an unexplained backend commit failure maps to `uncertain`, never a '
        'silent success or an absent', () async {
      await storage.createIfAbsent('{ a: 1 }');
      final stored = await storage.read();
      // The transaction runs (get, compare, put) and
      // then fails AT COMMIT with a non-quota backend abort —
      // the landing cannot be established from here.
      backend.database.failNextCommit = const AisetWebStoreException(
          AisetWebStoreProblem.aborted, detail: 'injected backend commit abort');
      final result = await storage.compareAndSwap(
          expectedRevision: stored.revision, sourceText: '{ a: 2 }');
      expect(result.status, AisetCommitStatus.uncertain,
          reason: 'amendment 8: when the landing cannot be established the '
              'caller re-reads; the adapter never guesses success');
      expect((await storage.read()).sourceText, '{ a: 1 }',
          reason: 'the failed transaction rolled back: the previous version '
              'is intact while the outcome stays honest');
    });
  });

  group('both adapters refuse unrepresentable candidates', () {
    test('a lone high surrogate is rejected, a well-formed astral pair is not',
        () async {
      final local = AisetWebLocalStorageStorage.withBackend(
          backend: FakeLocalStorageBackend(),
          storageKey: webStorageKey(namespace: 'ns', documentId: 'doc'),
        );
      final lone = 'lead${'\ud800'}tail';
      final loneResult = await local.createIfAbsent(lone);
      expect(loneResult.status, AisetCommitStatus.rejected,
          reason: 'an unpaired surrogate has no byte-stable revision; refuse '
              'rather than store a hash that is not injective');
      final astral = await local.createIfAbsent('lead${'\u{1F600}'}tail');
      expect(astral.status, AisetCommitStatus.committed,
          reason: 'a well-formed pair is byte-stable and round-trips');
    });
  });

  group('a FAILED read is never an absent document (STO-05)', () {
    // The fake's one-shot read-failure hooks
    // exercise the headline amendment-11 claim: the
    // adapter must keep "the store refused to
    // answer" distinct from "the key is not there".

    test('web_local_storage read: a refused getItem is STORAGE_ERROR, '
        'not NOT_FOUND', () async {
      final backend = FakeLocalStorageBackend();
      backend.failNextGet = const AisetWebStorageException(
          AisetWebStorageProblem.failure, detail: 'injected read refusal');
      final storage = AisetWebLocalStorageStorage.withBackend(
          backend: backend,
          storageKey: webStorageKey(namespace: 'ns', documentId: 'doc'));
      final error = await captureError(storage.read());
      expect((error! as AisetFailure).code, AisetErrorCode.storageError,
          reason: 'a read that failed is a different class from a key that is '
              'absent; the adapter must not turn one into the other');
    });

    test('web_local_storage CAS: a failed check-read is STORAGE_ERROR, '
        'never an uncertain write', () async {
      final backend = FakeLocalStorageBackend();
      final storage = AisetWebLocalStorageStorage.withBackend(
          backend: backend,
          storageKey: webStorageKey(namespace: 'ns', documentId: 'doc'));
      await storage.createIfAbsent('{ a: 1 }');
      final stored = await storage.read();
      backend.operationLog.clear(); // measure ONLY the CAS
      backend.failNextGet = const AisetWebStorageException(
          AisetWebStorageProblem.failure, detail: 'injected read refusal');
      final error = await captureError(storage.compareAndSwap(
          expectedRevision: stored.revision, sourceText: '{ a: 2 }'));
      expect((error! as AisetFailure).code, AisetErrorCode.storageError,
          reason: 'the check never succeeded, so the write never started: this '
              'is a storage error, NOT an uncertain commit');
      expect(backend.operationLog, isNot(contains('setItem aiset/ns/doc')),
          reason: 'the refused check-read meant no write was attempted');
      expect((await storage.read()).sourceText, '{ a: 1 }',
          reason: 'nothing was written');
    });

    test('web_local_storage create: a failed read is STORAGE_ERROR, never '
        'a create-over-unknown', () async {
      final backend = FakeLocalStorageBackend();
      final storage = AisetWebLocalStorageStorage.withBackend(
          backend: backend,
          storageKey: webStorageKey(namespace: 'ns', documentId: 'doc'));
      backend.failNextGet = const AisetWebStorageException(
          AisetWebStorageProblem.failure, detail: 'injected read refusal');
      final error = await captureError(storage.createIfAbsent('{ a: 1 }'));
      expect((error! as AisetFailure).code, AisetErrorCode.storageError,
          reason: 'the adapter cannot confirm absence, so it must not write '
              '(amendment 11: a read error never authorizes an overwrite)');
      expect(backend.state, isEmpty);
    });

    test('web_indexed_db read: a refused get is STORAGE_ERROR, not '
        'NOT_FOUND', () async {
      final database = FakeIndexedDbDatabase();
      final storage = AisetWebIndexedDbStorage.withBackend(
          backend: FakeIndexedDbBackend(database: database), documentKey: 'doc');
      database.failNextGet = const AisetWebStoreException(
          AisetWebStoreProblem.failure, detail: 'injected read refusal');
      final error = await captureError(storage.read());
      expect((error! as AisetFailure).code, AisetErrorCode.storageError);
    });

    test('web_indexed_db CAS: a failed read INSIDE the transaction is '
        'STORAGE_ERROR, never uncertain, and stores nothing', () async {
      final database = FakeIndexedDbDatabase();
      final storage = AisetWebIndexedDbStorage.withBackend(
          backend: FakeIndexedDbBackend(database: database), documentKey: 'doc');
      await storage.createIfAbsent('{ a: 1 }');
      final stored = await storage.read();
      database.failNextGet = const AisetWebStoreException(
          AisetWebStoreProblem.failure, detail: 'injected read refusal');
      final error = await captureError(storage.compareAndSwap(
          expectedRevision: stored.revision, sourceText: '{ a: 2 }'));
      expect((error! as AisetFailure).code, AisetErrorCode.storageError,
          reason: 'the transaction body failed on the read and threw '
              'STORAGE_ERROR unchanged (not reclassified as a commit '
              'uncertainty); the transaction rolled back');
      expect((await storage.read()).sourceText, '{ a: 1 }',
          reason: 'the failed transaction stored nothing');
    });
  });
}
