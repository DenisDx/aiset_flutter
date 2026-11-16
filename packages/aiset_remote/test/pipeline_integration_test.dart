import 'package:aiset_core/aiset_core.dart';
import 'package:aiset_remote/aiset_remote.dart';
import 'package:test/test.dart';

import 'test_utils/fake_document_server.dart';
import 'test_utils/fake_smart_server.dart';

/// Both remote profiles through the REAL write pipeline of
/// `aiset_core` (`SPEC.md` amendment 8), the slice-2E contract
/// the other adapter packages already meet
/// (`aiset_storage_web/test/pipeline_integration_test.dart`
/// is the precedent): "adapters are exercised through the
/// pipeline's conditional write, not in isolation."
///
/// This is where the profiles stop being transport
/// testers and become STORAGE: the pipeline loads the
/// document through the port, builds a candidate
/// locally with the core CST, validates it against the
/// descriptor, and commits it via
/// [AisetStorage.compareAndSwap] — the
/// service profile translating that call into a planned
/// `POST /operations` batch, the document profile into
/// one conditional PUT.
///
/// The round trip proves the two contracts the
/// profiles exist for: (1) the candidate the
/// PIPELINE built is what the STORE ends up holding,
/// byte for byte; (2) an
/// `AisetStorage`-typed variable holds either
/// profile — no adapter-specific code in the pipeline
/// path (`SPEC.md` amendment 10: "the same editor and
/// controller MUST work with all modes").
void main() {
  const documentId = 'd';

  const descriptorSource = '''
{ descriptor_version: "1.0", project: "remote-pipeline", config_version: "1",
  root: {
    type: "object",
    children: {
      // the integer the tests edit
      a: { type: "int", minimum: 0, maximum: 100, apply: "reload" },
      name: { type: "string", apply: "live" },
    },
  },
}
''';

  const configSource = '''
{
  // the integer
  a: 1,
  name: "demo",
}
''';

  group('document_api through the pipeline', () {
    late FakeDocumentServer server;
    late AisetRemoteDocumentApiStorage storage;
    late AisetService service;
    final demo = Principal.demo();

    setUp(() async {
      server = FakeDocumentServer();
      final fake = AisetFakeTransport()..strictUnrouted = true;
      server.wire(fake);
      storage = AisetRemoteDocumentApiStorage(
          AisetRemoteConfig(transport: fake, base: '/api', documentId: documentId));
      service = AisetService();
      service.register(AisetDocumentRegistration(
        documentId: documentId,
        storage: storage,
        descriptorSource: descriptorSource,
      ));
      await storage.createIfAbsent(configSource);
    });

    test('a pipeline batch commits through the conditional save and the '
        'store holds the candidate byte-for-byte', () async {
      final pair = await service.revisionPair(documentId, principal: demo);
      final result = await service.applyOperations(documentId, const [
        AisetOperation(kind: AisetOperationKind.set, path: '/a', valueText: '7'),
        AisetOperation(kind: AisetOperationKind.set, path: '/name', valueText: '"seven"'),
      ], expected: pair, principal: demo);
      expect(result.stored, isTrue, reason: '${result.failure}');
      expect(result.changedPaths, ['/a', '/name']);
      final stored = await storage.read();
      expect(stored.sourceText, result.candidateText);
      expect(stored.revision, result.revision);
      // The comments of the untouched sibling rode
      // along (amendment 3):
      expect(stored.sourceText, contains('// the integer'));
    });

    test('a rejected pipeline run never PUTs (the server refused nothing '
        'because the CLIENT refused first)', () async {
      final pair = await service.revisionPair(documentId, principal: demo);
      // PUTs so far are only setUp's createIfAbsent.
      final putsBefore = server.requests.where((r) => r.method == 'PUT').length;
      final result =
          await service.setValue(documentId, '/a', '900', expected: pair, principal: demo);
      expect(result.stored, isFalse);
      expect(result.failure!.code, AisetErrorCode.validationError);
      // amendment 10: the document_api profile validates
      // LOCALLY; the dumb server is never even asked to
      // save the rejected candidate.
      expect(server.requests.where((r) => r.method == 'PUT'), hasLength(putsBefore));
    });

    test('a concurrent store change surfaces as a pipeline '
        'REVISION_CONFLICT, not a lost update', () async {
      final pair = await service.revisionPair(documentId, principal: demo);
      // A foreign context rewrites the resource first.
      server.bytes = configSource.replaceAll('"demo"', '"foreign"').codeUnits;
      final result = await service.setValue(documentId, '/a', '2', expected: pair, principal: demo);
      expect(result.stored, isFalse);
      expect(result.failure!.code, AisetErrorCode.revisionConflict);
    });
  });

  group('aiset_service through the pipeline', () {
    late FakeSmartServer server;
    late AisetRemoteServiceStorage storage;
    late AisetService service;
    final demo = Principal.demo();

    setUp(() async {
      // The fake's descriptor-declaration model must
      // cover the pointers the pipeline's candidate
      // batches address.
      server = FakeSmartServer(
        text: configSource,
        declaredPaths: const ['', '/a', '/name'],
      );
      final fake = AisetFakeTransport()..strictUnrouted = true;
      server.wire(fake);
      storage = AisetRemoteServiceStorage(
          AisetRemoteConfig(transport: fake, base: '/api/settings', documentId: documentId));
      service = AisetService();
      service.register(AisetDocumentRegistration(
        documentId: documentId,
        storage: storage,
        descriptorSource: descriptorSource,
      ));
    });

    test('a pipeline batch becomes ONE operations POST and the store '
        'lands the candidate exactly (planner + simulation gate '
        'agreeing with the stateful fake)', () async {
      final pair = await service.revisionPair(documentId, principal: demo);
      final result = await service.applyOperations(documentId, const [
        AisetOperation(kind: AisetOperationKind.set, path: '/a', valueText: '7'),
        AisetOperation(kind: AisetOperationKind.set, path: '/name', valueText: '"seven"'),
      ], expected: pair, principal: demo);
      expect(result.stored, isTrue, reason: '${result.failure}');
      expect(server.operationBodies, hasLength(1));
      // The FILE keeps its outer trivia (the final
      // newline); the candidate is the ROOT SLICE the
      // adapter handed out, so the comparison is
      // slice-to-slice (the executed root-slice rule).
      expect(server.storedRootSlice, result.candidateText,
          reason: 'the batch the planner sent lands the candidate the '
              'pipeline built — byte for byte, over the seam');
      final stored = await storage.read();
      expect(stored.sourceText, result.candidateText);
      expect(stored.revision, result.revision);
    });

    test('comments and untouched members survive the remote '
        'round trip verbatim', () async {
      final pair = await service.revisionPair(documentId, principal: demo);
      final result =
          await service.setValue(documentId, '/a', '9', expected: pair, principal: demo);
      expect(result.stored, isTrue, reason: '${result.failure}');
      expect(server.storedRootSlice, contains('// the integer'));
      expect(server.storedRootSlice, contains('name: "demo"'));
    });

    test('the pipeline\'s own validation precedes the network: a bad value '
        'never POSTs', () async {
      final pair = await service.revisionPair(documentId, principal: demo);
      final result =
          await service.setValue(documentId, '/a', '900', expected: pair, principal: demo);
      expect(result.stored, isFalse);
      expect(result.failure!.code, AisetErrorCode.validationError);
      expect(server.operationBodies, isEmpty);
    });

    test('a server-side conflict after the client re-check '
        '(the race window) surfaces as REVISION_CONFLICT through the '
        'pipeline', () async {
      final fake = AisetFakeTransport();
      server.wire(fake);
      // Everything healthy until the POST, which
      // answers the executed 409 shape.
      fake.route('POST', '/api/settings/operations', (r) => RemoteResponse.http(
          409,
          bodyText: '{"ok": false, "error": {"code": "REVISION_CONFLICT", '
              '"message": "The document changed on disk; re-read before saving", '
              '"detail": "current=${server.revision} client=${server.revision}"}}'));
      final racing = AisetRemoteServiceStorage(
          AisetRemoteConfig(transport: fake, base: '/api/settings', documentId: documentId));
      final result = await racing.compareAndSwap(
          expectedRevision: server.revision,
          sourceText: server.storedRootSlice!.replaceFirst('a: 1', 'a: 42'));
      expect(result.status, AisetCommitStatus.revisionConflict);
    });
  });

  group('the port holds both profiles in one variable', () {
    test('AisetStorage is the only type the pipeline sees', () async {
      final documentApi = FakeDocumentServer(text: configSource);
      final fakeA = AisetFakeTransport();
      documentApi.wire(fakeA);
      final serviceProfileServer =
          FakeSmartServer(text: configSource, declaredPaths: const ['', '/a', '/name']);
      final fakeB = AisetFakeTransport();
      serviceProfileServer.wire(fakeB);
      final AisetStorage a = AisetRemoteDocumentApiStorage(
          AisetRemoteConfig(transport: fakeA, base: '/api', documentId: documentId));
      final AisetStorage b = AisetRemoteServiceStorage(
          AisetRemoteConfig(transport: fakeB, base: '/api/settings', documentId: documentId));
      for (final storage in [a, b]) {
        expect(storage.capabilities.mode, StorageMode.remoteApi);
        expect(storage.capabilities.conditionalWrite, isTrue);
        final stored = await storage.read();
        expect(stored.sourceText, isNotEmpty);
      }
    });
  });
}
