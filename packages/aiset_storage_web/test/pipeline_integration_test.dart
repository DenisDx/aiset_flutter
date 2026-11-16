import 'package:aiset_core/aiset_core.dart';
import 'package:aiset_storage_web/aiset_storage_web.dart';
import 'package:test/test.dart';

import 'test_utils/fake_indexed_db.dart';
import 'test_utils/fake_local_storage.dart';
import 'test_utils/helpers.dart';

/// Both adapters through the real write pipeline of
/// `aiset_core` (`SPEC.md` amendment 8), the
/// slice-2E contract from 2D: "adapters are exercised
/// through the pipeline's conditional write, not in
/// isolation." This is where the capability flags meet
/// the consumer that reads them.
///
/// The localStorage adapter carries the explicit
/// limited-mode flag of amendment 10
/// (`allowSingleWriterStorage`): without it the
/// pipeline must REFUSE to write through an adapter
/// that declares no conditional write — the refusal
/// pinned below is the pipeline's side of the honesty
/// contract, and the host's opt-in is the
/// "documented single-writer/restricted mode" the amendment
/// allows. The IndexedDB adapter needs no such
/// flag: it declares `conditionalWrite: true` and
/// the pipeline's CAS precondition is real.
void main() {
  const documentId = 'cfg';

  AisetWebLocalStorageStorage localStorage(FakeLocalStorageBackend backend) =>
      AisetWebLocalStorageStorage.withBackend(
          backend: backend, storageKey: webStorageKey(namespace: 'ns', documentId: documentId));

  AisetWebIndexedDbStorage indexedDb(FakeIndexedDbBackend backend) =>
      AisetWebIndexedDbStorage.withBackend(backend: backend, documentKey: documentId);

  group('web_indexed_db through the pipeline', () {
    late FakeIndexedDbBackend backend;
    late AisetService service;
    late AisetWebIndexedDbStorage storage;
    final demo = Principal.demo();

    setUp(() async {
      backend = FakeIndexedDbBackend();
      storage = indexedDb(backend);
      service = AisetService();
      service.register(AisetDocumentRegistration(
        documentId: documentId,
        storage: storage,
        descriptorSource: testDescriptorSource,
      ));
      await storage.createIfAbsent(testConfigSource);
    });

    test('a pipeline batch commits one atomic store write', () async {
      final pair = await service.revisionPair(documentId, principal: demo);
      final result = await service.applyOperations(documentId, const [
        AisetOperation(kind: AisetOperationKind.set, path: '/a', valueText: '7'),
        AisetOperation(kind: AisetOperationKind.set, path: '/name', valueText: '"seven"'),
      ], expected: pair, principal: demo);
      expect(result.stored, isTrue, reason: '${result.failure}');
      expect(result.changedPaths, ['/a', '/name']);
      final stored = await storage.read();
      expect(stored.sourceText, result.candidateText,
          reason: 'the candidate is exactly what the store holds');
      expect(stored.revision, result.revision);
    });

    test('a rejected pipeline run leaves the stored text byte-for-byte '
        'unchanged', () async {
      final before = (await storage.read()).sourceText;
      final pair = await service.revisionPair(documentId, principal: demo);
      final result = await service
          .setValue(documentId, '/a', '900', expected: pair, principal: demo); // over maximum
      expect(result.stored, isFalse);
      expect(result.failure!.code, AisetErrorCode.validationError);
      expect((await storage.read()).sourceText, before);
    });

    test('comments and formatting survive a pipeline edit', () async {
      final pair = await service.revisionPair(documentId, principal: demo);
      await service.setValue(documentId, '/a', '9', expected: pair, principal: demo);
      final text = (await storage.read()).sourceText;
      expect(text, contains('// the integer'),
          reason: 'preservation: comments ride through the CST edit');
      expect(text, contains('name: "demo"'), reason: 'untouched member keeps its text');
    });

    test('two services on one store: the stale writer is '
        'refused through the pipeline', () async {
      final serviceA = service;
      final serviceB = AisetService()
        ..register(AisetDocumentRegistration(
          documentId: documentId,
          storage: indexedDb(backend), // same database, another adapter
          descriptorSource: testDescriptorSource,
        ));
      final pairA = await serviceA.revisionPair(documentId, principal: demo);
      final pairB = await serviceB.revisionPair(documentId, principal: demo);
      expect(pairA.source, pairB.source, reason: 'both read the same base');

      final first =
          await serviceA.setValue(documentId, '/a', '10', expected: pairA, principal: demo);
      expect(first.stored, isTrue);
      final second =
          await serviceB.setValue(documentId, '/name', '"B"', expected: pairB, principal: demo);
      expect(second.stored, isFalse,
          reason: 'SPEC.md 8: the stale revision is refused, not bulldozed');
      expect(second.failure!.code, AisetErrorCode.revisionConflict);
      final snapshot = await serviceA.reread(documentId, principal: demo);
      expect(snapshot.storedAt('/a'), 10, reason: 'A\'s value is still there');
    });
  });

  group('web_local_storage through the pipeline', () {
    test('the pipeline REFUSES to write unless the host opted into the '
        'single-writer mode', () async {
      final storage = localStorage(FakeLocalStorageBackend());
      await storage.createIfAbsent(testConfigSource);
      final service = AisetService()
        ..register(AisetDocumentRegistration(
          documentId: documentId,
          storage: storage,
          descriptorSource: testDescriptorSource,
          // allowSingleWriterStorage defaults to false.
        ));
      final pair = await service.revisionPair(documentId, principal: Principal.demo());
      final result = await service
          .setValue(documentId, '/a', '5', expected: pair, principal: Principal.demo());
      expect(result.stored, isFalse);
      expect(result.failure!.code, AisetErrorCode.unsupportedCapability,
          reason: 'the adapter declares no conditional write, and '
              'SPEC.md 8/10 forbid the pipeline from quietly hoping no '
              'second controller exists');
      expect((await storage.read()).sourceText, testConfigSource,
          reason: 'the refusal touched nothing');
    });

    test('with the explicit single-writer opt-in the pipeline '
        'writes through the per-context CAS', () async {
      final storage = localStorage(FakeLocalStorageBackend());
      await storage.createIfAbsent(testConfigSource);
      final service = AisetService()
        ..register(AisetDocumentRegistration(
          documentId: documentId,
          storage: storage,
          descriptorSource: testDescriptorSource,
          allowSingleWriterStorage: true, // the host owns the single-writer rule
        ));
      final pair = await service.revisionPair(documentId, principal: Principal.demo());
      final result = await service
          .setValue(documentId, '/a', '5', expected: pair, principal: Principal.demo());
      expect(result.stored, isTrue, reason: '${result.failure}');
      final stored = await storage.read();
      expect(stored.sourceText, result.candidateText);
      expect(stored.revision, result.revision);
    });
  });
}
