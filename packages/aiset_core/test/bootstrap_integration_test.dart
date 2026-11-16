import 'package:aiset_core/aiset_core.dart';
import 'package:test/test.dart';

import 'test_utils/bootstrap_fixtures.dart';
import 'test_utils/scripted_storage.dart';

/// The bootstrap's last step and its only
/// non-decision: a valid document is registered and loaded
/// through the NORMAL pipeline, and the session handle the
/// run returns IS the service the editor keeps using.
///
/// The bootstrap implements no pipeline logic of its own
/// (`bootstrap.dart` library doc, step 6), so the smoke
/// test here is deliberately an INTEGRATION one:
/// seed a real memory store, take the returned handle, and do a
/// read + validate round trip through [AisetService] — proving the
/// run left a working runtime, a shared
/// revision, and no second access path.
void main() {
  group('happy path: absent → seeded → a usable session', () {
    test('the seeded session reads, and validate round-trips '
        'through AisetService', () async {
      final store = AisetMemoryStorage(absent: true);
      final result = await runBootstrap(
        AisetBootstrapSourceMemory(store),
        seedText: kSeedDocument,
      );
      expect(result.outcome, AisetBootstrapOutcome.seeded);
      final session = result.session!;

      // The read side.
      final value =
          await session.service.get('cfg', '/volume', principal: session.principal);
      expect(value.exists, isTrue);
      expect(value.storedValue, 1, reason: 'the seed\'s bytes are the document');
      expect(value.effective, 1);

      // The validate side: a legal candidate is accepted and
      // an illegal one is refused, both against the revision the
      // bootstrap handed back.
      final pair = session.snapshot.revisionPair;
      expect(pair.source, result.revision,
          reason: 'the editor and the bootstrap share one token');
      final good = await session.service.validateValue('cfg', '/volume', '9',
          expected: pair, principal: session.principal);
      expect(good.valid, isTrue);
      expect(good.candidateText, isNotNull);
      final bad = await session.service.validateValue('cfg', '/volume', '"loud"',
          expected: pair, principal: session.principal);
      expect(bad.valid, isFalse);
      expect(bad.issues.map((issue) => issue.rule), contains('type'));
      expect(store.text, kSeedDocument,
          reason: 'a dry validation wrote nothing');
    });

    test('the session\'s first real write goes through the pipeline and '
        'lands in the store', () async {
      final store = AisetMemoryStorage(absent: true);
      final result = await runBootstrap(
        AisetBootstrapSourceMemory(store),
        seedText: kSeedDocument,
      );
      final session = result.session!;
      final write = await session.service.setValue('cfg', '/voice', '"zoe"',
          expected: session.snapshot.revisionPair, principal: session.principal);
      expect(write.stored, isTrue);
      expect(store.text, contains('zoe'));
      expect(store.text, contains('volume: 1'),
          reason: 'the untouched seed line survives the edit '
              '(the pipeline\'s preservation contract, reached '
              'through the bootstrap\'s session)');
    });

    test('the document id of the run is the addressable id afterwards',
        () async {
      final store = AisetMemoryStorage(initialText: kValidDocument);
      final result =
          await runBootstrap(AisetBootstrapSourceMemory(store), documentId: 'main-config');
      expect(result.documentId, 'main-config');
      expect(result.session!.documentId, 'main-config');
      expect(result.session!.service.listDocuments(principal: kBootstrapPrincipal),
          ['main-config']);
    });

    test('an existing service receives the document: one runtime, many '
        'bootstrapped documents', () async {
      // The `service` parameter is how a host bootstraps
      // several documents into one runtime (params.dart).
      final service = AisetService();
      final first = await runBootstrap(
        AisetBootstrapSourceMemory(AisetMemoryStorage(initialText: kValidDocument)),
        documentId: 'a',
        service: service,
      );
      final second = await runBootstrap(
        AisetBootstrapSourceMemory(AisetMemoryStorage(initialText: kValidDocument)),
        documentId: 'b',
        service: service,
      );
      expect(identical(first.session!.service, service), isTrue);
      expect(identical(second.session!.service, service), isTrue);
      expect(service.listDocuments(principal: kBootstrapPrincipal), ['a', 'b']);
    });

    test('a run with no service creates its own, and only that '
        'run sees it', () async {
      final first = await runBootstrap(
          AisetBootstrapSourceMemory(AisetMemoryStorage(initialText: kValidDocument)));
      final second = await runBootstrap(
          AisetBootstrapSourceMemory(AisetMemoryStorage(initialText: kValidDocument)));
      expect(identical(first.session!.service, second.session!.service), isFalse,
          reason: 'the bootstrap holds nothing past the run — it is not a '
              'second settings store (amendment 11)');
    });

    test('a reread adopts a document an external first-run creator '
        'installed', () async {
      // The startedEmpty story taken to its end: the
      // session began over an in-memory placeholder, the host
      // (or another launch) created the real document out of
      // band, and the pipeline's load-boundary reread adopts
      // it — the only sanctioned way forward.
      final store = AisetMemoryStorage(absent: true);
      final result = await runBootstrap(AisetBootstrapSourceMemory(store));
      expect(result.outcome, AisetBootstrapOutcome.startedEmpty);

      await store.createIfAbsent(kValidDocument);
      final adopted = await result.session!.reread();
      expect(adopted.invalidOnDisk, isFalse);
      expect(adopted.sourceText, kValidDocument);
      expect(result.session!.snapshot.sourceRevision, isEmpty,
          reason: 'the placeholder the run returned is unchanged — a '
              'snapshot is a value');
      expect(adopted.sourceRevision, sourceRevisionOfText(kValidDocument));
    });
  });

  group('the run reports itself to the host and the audit log', () {
    test('the audit event carries the stable vocabularies and '
        'no values', () async {
      // Amendments 26 and 36 (acceptance SEC-02): the audit line has
      // the document id, the outcome label, the mode
      // label and the read class — never a path, an
      // endpoint or a configured value.
      final audit = auditSink();
      await runBootstrap(
        AisetBootstrapSourceMemory(AisetMemoryStorage(initialText: kValidDocument)),
        audit: audit.sink,
      );
      final bootstrapEvents =
          audit.events.where((entry) => entry.$1 == 'bootstrap').toList();
      expect(bootstrapEvents, hasLength(1));
      final payload = bootstrapEvents.single.$2;
      expect(payload['document'], 'cfg');
      expect(payload['outcome'], AisetBootstrapOutcome.loaded.label);
      expect(payload['mode'], StorageMode.memory.label);
      expect(payload['read'], AisetStorageOutcome.presentValid.label);
      expect(payload.containsKey('code'), isFalse,
          reason: 'no failure, so no stable code is invented');
      const allowed = {'document', 'outcome', 'mode', 'read', 'code', 'notes'};
      expect(payload.keys.where((key) => !allowed.contains(key)), isEmpty,
          reason: 'the audit line carries only the stable vocabularies');
      expect(payload.values.whereType<String>().join(' '),
          isNot(contains(kValidDocument)),
          reason: 'the seed/value text is never an audit field');
    });

    test('a rejected parameter run is audited too, with its '
        'code, and still made no document call', () async {
      final audit = auditSink();
      final storage = ScriptedStorage(reads: [present(kValidDocument)]);
      final result = await runBootstrap(AisetBootstrapSourceMemory(storage),
          documentId: '', audit: audit.sink);
      expect(result.outcome, AisetBootstrapOutcome.invalidParameters);
      final entry = audit.events.singleWhere((e) => e.$1 == 'bootstrap');
      expect(entry.$2['outcome'], AisetBootstrapOutcome.invalidParameters.label);
      expect(entry.$2['code'], AisetErrorCode.badRequest);
      expect(entry.$2.containsKey('read'), isFalse,
          reason: 'the read never happened, so the audit says so');
      expect(storage.documentCalls, 0);
    });

    test('the notes ride into the audit payload as stable names',
        () async {
      final audit = auditSink();
      await runBootstrap(
        AisetBootstrapSourceMemory(AisetMemoryStorage(absent: true)),
        audit: audit.sink,
      );
      final entry = audit.events.singleWhere((e) => e.$1 == 'bootstrap');
      expect(entry.$2['notes'], contains(AisetBootstrapNote.emptyNotStored));
    });

    test('the summary of every non-completed class says the source was not '
        'modified', () async {
      // The amendment's "reported to the host"
      // duty, in one sentence per class.
      final unavailable = await runBootstrap(
        AisetBootstrapSourceMemory(
            ScriptedStorage(reads: [AisetFailure(AisetErrorCode.storageError, 'down')])),
        seedText: kSeedDocument,
      );
      expect(unavailable.summary, contains('the source state was not modified'));
      expect(unavailable.summary, contains('[STORAGE_ERROR]'),
          reason: 'the emitter appends the stable code in brackets');

      final blocked = await runBootstrap(
        AisetBootstrapSourceMemory(ScriptedStorage(
          reads: [absentFailure()],
          createThrows:
              AisetFailure(AisetErrorCode.unsupportedCapability, 'no create'),
        )),
        seedText: kSeedDocument,
      );
      expect(blocked.summary, contains('the seed was not written'));

      final rejected = await runBootstrap(
          AisetBootstrapSourceMemory(ScriptedStorage(reads: [present(kValidDocument)])),
          documentId: '');
      expect(rejected.summary, contains('no storage call was made'));
    });

    test('the run never throws for an outcome class, only for '
        'nothing at all', () async {
      // The umbrella claim of result.dart: a
      // caller that ignores exceptions still cannot mistake one
      // class for another. Every branch above returns;
      // this pins the two nastiest inputs (a raw
      // exception out of the adapter, and a descriptor that
      // is not parseable) that used to escape as
      // throws.
      expect(
          await runBootstrap(AisetBootstrapSourceMemory(
              ScriptedStorage(reads: [StateError('adapter exploded')]))),
          isA<AisetBootstrapResult>());
      expect(
          await runBootstrap(
              AisetBootstrapSourceMemory(ScriptedStorage(reads: [absentFailure()])),
              descriptorSource: '{ descriptor_version: '),
          isA<AisetBootstrapResult>());
    });
  });

  group('single-writer and limits are forwarded, not invented', () {
    test('an adapter with no conditional write LOADS, and its first '
        'WRITE is refused unless the host registered the limited mode',
        () async {
      // The pipeline's gate is a COMMIT-time refusal
      // (`service.dart:_commit`), and the bootstrap's duty is to
      // forward `allowSingleWriterStorage`
      // verbatim (params.dart) without softening the
      // capability anywhere. A LOAD of a present
      // document is not a write, so it succeeds either
      // way — the difference shows up the moment the
      // session tries to save.
      Future<(AisetBootstrapResult, AisetWriteResult, AisetMemoryStorage)> attempt({
        required bool allow,
      }) async {
        final store = AisetMemoryStorage(initialText: kValidDocument);
        final result = await runBootstrap(
          AisetBootstrapSourceMemory(SingleWriterMemory(store)),
          allowSingleWriterStorage: allow,
        );
        final session = result.session!;
        final write = await session.service.setValue('cfg', '/voice', '"zoe"',
            expected: session.snapshot.revisionPair, principal: session.principal);
        return (result, write, store);
      }

      final (refusedResult, refusedWrite, refusedStore) = await attempt(allow: false);
      expect(refusedStore.text, kValidDocument,
          reason: 'the refused write reached neither the '
              'single-writer adapter nor the store behind it');
      expect(refusedResult.outcome, AisetBootstrapOutcome.loaded,
          reason: 'reading a present document writes nothing, so the '
              'single-writer flag is not its business');
      expect(refusedResult.capabilities.conditionalWrite, isFalse,
          reason: 'and the result still reports the host\'s honest flag');
      expect(refusedWrite.stored, isFalse);
      expect(refusedWrite.failure!.code, AisetErrorCode.unsupportedCapability);
      expect(refusedWrite.failure!.message, contains('no atomic conditional write'));

      final (acceptedResult, acceptedWrite, acceptedStore) = await attempt(allow: true);
      expect(acceptedStore.text, contains('zoe'));
      expect(acceptedResult.outcome, AisetBootstrapOutcome.loaded);
      expect(acceptedResult.session!.registration.allowSingleWriterStorage, isTrue,
          reason: 'the parameter reached the registration unchanged');
      expect(acceptedWrite.stored, isTrue,
          reason: 'the host explicitly accepted the limited mode');
    });

    test('the limits of an existing service rule, and the bootstrap does '
        'not override them', () async {
      // params.dart: "When service is given, that service's own
      // limits rule and this value is ignored."
      final tight = AisetService(limits: const Limits(maxStringLength: 16));
      final result = await runBootstrap(
        AisetBootstrapSourceMemory(AisetMemoryStorage(initialText: kValidDocument)),
        service: tight,
      );
      expect(identical(result.session!.service, tight), isTrue);
      expect(result.session!.service.limits.maxStringLength, 16);
    });
  });
}

/// A memory store that declares NO conditional write, the
/// `web_local_storage` shape, without this file depending on a
/// browser package.
final class SingleWriterMemory implements AisetStorage {
  /// Wraps the honest reference [store].
  SingleWriterMemory(this.store);

  /// The forwarded store.
  final AisetMemoryStorage store;

  @override
  AisetStorageCapabilities get capabilities {
    final declared = store.capabilities;
    return AisetStorageCapabilities(
      mode: declared.mode,
      persistent: declared.persistent,
      conditionalWrite: false,
      crossContextConcurrency: false,
      sourcePreservation: declared.sourcePreservation,
      backup: declared.backup,
      history: declared.history,
      loadLkg: declared.loadLkg,
      changeNotifications: declared.changeNotifications,
      validationAuthority: declared.validationAuthority,
      note: 'single-writer adapter',
    );
  }

  @override
  Future<AisetStoredDocument> read() => store.read();

  @override
  Future<AisetCommitResult> compareAndSwap({
    required String expectedRevision,
    required String sourceText,
  }) =>
      // The `web_local_storage` shape: the write pair
      // EXISTS and works, it is simply not
      // atomic — which is exactly why
      // `conditionalWrite` is false and why the
      // pipeline must refuse it unless the host registered the
      // limited mode. The refusal is what the test
      // proves by watching this method: without the
      // registration it must never be called.
      store.compareAndSwap(expectedRevision: expectedRevision, sourceText: sourceText);

  @override
  Future<AisetCommitResult> createIfAbsent(String sourceText) =>
      store.createIfAbsent(sourceText);
}
