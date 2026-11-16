import 'package:aiset_core/aiset_core.dart';
import 'package:aiset_storage_web/aiset_storage_web.dart';
// The codec is internal to the package; a test plants raw
// containers through it directly, which is
// exactly the "foreign value in the store" scenario.
import 'package:aiset_storage_web/src/envelope.dart' show encodeAisetEnvelope;
import 'package:test/test.dart';

import 'test_utils/fake_indexed_db.dart';
import 'test_utils/fake_local_storage.dart';
import 'test_utils/helpers.dart';

/// Absent vs corrupt: kept as different
/// outcome classes on both backends, and a
/// corrupt container is never permission to
/// report "no document" (which would authorize a seed
/// overwrite; `SPEC.md` amendments 10 and 11, STO-05, and the
/// slice brief's A42c/A44 lesson: undecodable state must
/// surface as an outcome, never a raw exception).
///
/// The mapping at the port:
///
/// * key absent (getItem null / IDB get null) →
///   `NOT_FOUND` thrown;
/// * value not JSON → `STORAGE_ERROR`;
/// * value JSON but not our envelope (bare string, array,
///   wrong version, missing member) → `STORAGE_ERROR`;
/// * envelope whose revision does not match its text →
///   `STORAGE_ERROR` (the container cannot be trusted; the
///   adapter never re-hashes it into agreement);
/// * a readable envelope with a text over the library limit →
///   `PAYLOAD_TOO_LARGE` (a THIRD, distinct answer: the document is
///   readable and merely too big).
void main() {
  late Map<String, String> localState;
  late FakeLocalStorageBackend localBackend;
  late AisetWebLocalStorageStorage localStorage;
  late FakeIndexedDbDatabase database;
  late FakeIndexedDbBackend dbBackend;
  late AisetWebIndexedDbStorage dbStorage;

  setUp(() {
    localState = <String, String>{};
    localBackend = FakeLocalStorageBackend(state: localState);
    localStorage = AisetWebLocalStorageStorage.withBackend(
        backend: localBackend, storageKey: webStorageKey(namespace: 'ns', documentId: 'doc'));
    database = FakeIndexedDbDatabase();
    dbBackend = FakeIndexedDbBackend(database: database);
    dbStorage = AisetWebIndexedDbStorage.withBackend(
        backend: dbBackend, documentKey: 'doc');
  });

  Future<void> seedBoth(String source) async {
    await localStorage.createIfAbsent(source);
    await dbStorage.createIfAbsent(source);
  }

  test('an absent document is NOT_FOUND on both backends', () async {
    for (final storage in <AisetStorage>[localStorage, dbStorage]) {
      final error = await captureError(storage.read());
      expect(error, isA<AisetFailure>(), reason: 'a clean outcome, not a raw crash');
      expect((error! as AisetFailure).code, AisetErrorCode.notFound);
    }
  });

  test('a good envelope reads back; the same value '
      'through createIfAbsent reports the stored revision',
      () async {
    await seedBoth('{ a: 1 }');
    expect((await localStorage.read()).sourceText, '{ a: 1 }');
    expect((await dbStorage.read()).sourceText, '{ a: 1 }');
    final existing = await localStorage.createIfAbsent('{ a: 2 }');
    expect(existing.status, AisetCommitStatus.alreadyExists);
    expect(existing.revision, revisionOf('{ a: 1 }'));
    final dbExisting = await dbStorage.createIfAbsent('{ a: 2 }');
    expect(dbExisting.status, AisetCommitStatus.alreadyExists);
    expect(dbExisting.revision, revisionOf('{ a: 1 }'));
  });

  group('corruption is STORAGE_ERROR, never NOT_FOUND', () {
    /// The hostile containers, planted directly into
    /// the fake stores (a foreign writer, a
    /// half-migrated format, a hand-edited token).
    Map<String, String> hostile(String text) => {
          'not json at all': '{ not json',
          'bare JSON string (foreign value, not our container)': '"just text"',
          'JSON array': '[1,2]',
          'JSON null': 'null',
          'unknown envelope version':
              '{"v":99,"text":"{ a: 1 }","rev":"${revisionOf('{ a: 1 }')}"}',
          'envelope with non-string text': '{"v":1,"text":42,"rev":"sha256:x"}',
          'envelope with mismatched revision token':
              encodeAisetEnvelope(sourceText: '{ a: 1 }', revision: revisionOf('{ a: 2 }')),
        };

    for (final entry in hostile('{ a: 1 }').entries) {
      test('${entry.key} → STORAGE_ERROR on both backends', () async {
        localState[localStorage.storageKey] = entry.value;
        database.state['doc'] = entry.value;
        for (final storage in <AisetStorage>[localStorage, dbStorage]) {
          final error = await captureError(storage.read());
          expect(error, isA<AisetFailure>(),
              reason: 'a corrupt stored value is a clean outcome, never a '
                  'raw exception escaping the adapter (2E-a A42c/A44)');
          expect((error! as AisetFailure).code, AisetErrorCode.storageError,
              reason: 'corruption is storage-side; NOT_FOUND would read as an '
                  'absent document and invite a seed overwrite (amendment 11)');
        }
      });
    }

    test('a corrupt container does not stop being corrupt on a '
        'second read, and the CAS refuses over it', () async {
      localState[localStorage.storageKey] = 'not json';
      database.state['doc'] = 'not json';
      for (final storage in <AisetStorage>[localStorage, dbStorage]) {
        final error = await captureError(
            storage.compareAndSwap(expectedRevision: revisionOf('{ a: 1 }'), sourceText: '{ a: 2 }'));
        expect((error! as AisetFailure).code, AisetErrorCode.storageError,
            reason: 'a write cannot be conditioned on a revision the '
                'container will not honestly give (amendment 11)');
      }
      // And the corrupt bytes survived: the adapter never
      // "repairs" a container by overwriting it.
      expect(localState[localStorage.storageKey], 'not json');
      expect(database.state['doc'], 'not json');
    });
  });

  test('an oversized but readable document is PAYLOAD_TOO_LARGE — '
      'a third, distinct answer', () async {
    // A 4-byte limit; the "{ a: 1 }" text is 8 bytes, so it exceeds the
    // limit while still being a readable, valid envelope.
    final tinyLocal = AisetWebLocalStorageStorage.withBackend(
      backend: localBackend,
      storageKey: localStorage.storageKey,
      settings: const AisetWebLocalStorageSettings(limits: Limits(maxFileSize: 4)),
    );
    final tinyDb = AisetWebIndexedDbStorage.withBackend(
      backend: dbBackend,
      documentKey: 'doc',
      settings: const AisetWebIndexedDbSettings(limits: Limits(maxFileSize: 4)),
    );
    await seedBoth('{ a: 1 }'); // 9 bytes
    for (final storage in <AisetStorage>[tinyLocal, tinyDb]) {
      final error = await captureError(storage.read());
      expect((error! as AisetFailure).code, AisetErrorCode.payloadTooLarge,
          reason: 'the document is readable; it merely exceeds the limit — '
              'NOT_FOUND and STORAGE_ERROR would both be wrong');
    }
    // The same document reads fine through the
    // default-limit adapters: the answer tracks the policy, not
    // the storage state.
    expect((await localStorage.read()).sourceText, '{ a: 1 }');
    expect((await dbStorage.read()).sourceText, '{ a: 1 }');
  });
}
