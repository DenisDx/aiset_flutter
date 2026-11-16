import 'package:aiset_core/aiset_core.dart';
import 'package:test/test.dart';

import 'test_utils/bootstrap_fixtures.dart';
import 'test_utils/scripted_storage.dart';

/// Amendment 11's first step and its whole
/// vocabulary, pinned on the core's own bootstrap (slice 2E-c2,
/// acceptance STO-06).
///
/// The DECISION ORDER is the load-bearing claim: "the app
/// must know which adapter to use before it can load the main
/// `AppConfig`", so a parameter problem must be answered with
/// ZERO document access. A [ScriptedStorage] is what makes
/// that observable — the recorder counts reads, conditional
/// writes and creates, and a run that "peeked" at the
/// document to decide anything would show up in the
/// log. (`capabilities` is legitimately read: the run cross-checks the
/// delivered adapter against the chosen mode, which is a
/// parameter check, not a document access, `SPEC.md`
/// amendment 10's "no hidden substitution".)
///
/// The second group pins the amendment-11 read table —
/// present-valid, present-invalid, absent, forbidden and
/// unavailable — as the two enums that carry
/// it, because every one of those classes must stay
/// distinguishable in the return value (STO-05).
void main() {
  group('step 1: the source is decided from PARAMETERS, with no storage call',
      () {
    test('an empty document id is rejected before the source is touched', () async {
      final storage = ScriptedStorage(reads: [present(kValidDocument)]);
      final result = await runBootstrap(
        AisetBootstrapSourceMemory(storage),
        documentId: '',
      );
      expect(result.outcome, AisetBootstrapOutcome.invalidParameters);
      expect(result.readOutcome, isNull,
          reason: 'the result doc: readOutcome is null exactly when the '
              'read never happened — the observable STO-06 proof');
      expect(result.failure!.code, AisetErrorCode.badRequest);
      expect(result.summary, contains('no storage call was made'));
      expect(storage.documentCalls, 0, reason: '${storage.calls}');
      expect(result.session, isNull);
      expect(result.isUsable, isFalse);
    });

    test('an adapter whose declared mode is not the chosen one is '
        'refused with no document access — no hidden substitution', () async {
      // The reverse pairing of the same rule: a LOCAL adapter handed
      // to a `host_api` source. The run refuses rather than
      // quietly reading the wrong place.
      final storage = ScriptedStorage(
        capabilities: const AisetStorageCapabilities(
          mode: StorageMode.local,
          persistent: true,
          conditionalWrite: true,
          crossContextConcurrency: true,
          sourcePreservation: true,
          backup: true,
          history: false,
          loadLkg: true,
          changeNotifications: false,
          note: 'a file adapter',
        ),
        reads: [present(kValidDocument)],
      );
      final result = await runBootstrap(AisetBootstrapSourceHostApi(storage));
      expect(result.outcome, AisetBootstrapOutcome.invalidParameters);
      expect(result.failure!.code, AisetErrorCode.badRequest);
      expect(result.failure!.message, contains('host_api'));
      expect(result.failure!.message, contains('local'));
      expect(result.failure!.message, contains('no hidden substitution'));
      expect(storage.documentCalls, 0, reason: '${storage.calls}');
    });

    test('the delivered adapter is cross-checked by capabilities, and a '
        'mode rejection still reports the CHOSEN mode', () async {
      // The `capabilities` call is the mode check itself, so it
      // legitimately happens; nothing else does.
      final storage = ScriptedStorage(reads: [present(kValidDocument)]);
      final result = await runBootstrap(AisetBootstrapSourceHostApi(storage));
      expect(storage.count(ScriptedCall.capabilities), greaterThan(0),
          reason: 'the adapter\'s self-description is read in order to refuse '
              'a mismatch');
      expect(result.mode, StorageMode.hostApi,
          reason: 'the result reports the mode the PARAMETERS selected, so a '
              'host can see what was asked for');
      expect(result.capabilities, same(storage.declaredCapabilities),
          reason: 'the capability snapshot in the result is the '
              'adapter\'s own object, verbatim and un-inflated');
    });

    test('a seed text that is not JSON5 source is rejected before the read',
        () async {
      // Amendment 11: "Seed or defaults are written only on a
      // confirmed absence" — a corrupt seed would create the
      // invalid-on-source state the run exists to avoid, so this is
      // checked from the parameters, not discovered on write.
      final storage = ScriptedStorage(reads: [absentFailure()]);
      final result = await runBootstrap(
        AisetBootstrapSourceMemory(storage),
        seedText: '{ volume: 1,,, }',
      );
      expect(result.outcome, AisetBootstrapOutcome.invalidParameters);
      expect(result.failure!.code, AisetErrorCode.badRequest);
      expect(result.failure!.message, contains('seed text'));
      expect(storage.documentCalls, 0, reason: '${storage.calls}');
    });

    test('a descriptor that does not compile is rejected before the read', () async {
      final storage = ScriptedStorage(reads: [present(kValidDocument)]);
      final result = await runBootstrap(
        AisetBootstrapSourceMemory(storage),
        descriptorSource: '{ descriptor_version: "1.0", root: { type: "nope" } }',
      );
      expect(result.outcome, AisetBootstrapOutcome.invalidParameters);
      expect(result.failure!.code, AisetErrorCode.invalidDescriptor);
      expect(storage.documentCalls, 0, reason: '${storage.calls}');
    });

    test('a descriptor that is not even parseable is the same '
        'parameter class, not a thrown exception', () async {
      // `run()` promises NEVER to throw for an outcome in the
      // amendment's classes, and names "a descriptor that does not
      // compile" as one of them. `compileDescriptor` raises the
      // PARSER's exception for a syntax-broken source, so the
      // parameter step must catch that union too: without it a
      // mistyped descriptor is an uncaught
      // Json5ParseException escaping the run.
      final storage = ScriptedStorage(reads: [present(kValidDocument)]);
      final result = await runBootstrap(
        AisetBootstrapSourceMemory(storage),
        descriptorSource: '{ descriptor_version: ',
      );
      expect(result.outcome, AisetBootstrapOutcome.invalidParameters);
      expect(result.failure!.code, AisetErrorCode.invalidDescriptor);
      expect(storage.documentCalls, 0);
    });

    test('the seed is validated before the descriptor: both broken names '
        'the seed', () async {
      // The parameter checks have a fixed order; pinning it keeps a
      // future refactor from silently changing which
      // rejection a host sees when several parameters are
      // wrong at once.
      final storage = ScriptedStorage(reads: [present(kValidDocument)]);
      final result = await runBootstrap(
        AisetBootstrapSourceMemory(storage),
        seedText: '[[[ not json5',
        descriptorSource: '{ descriptor_version: "1.0", root: { type: "nope" } }',
      );
      expect(result.outcome, AisetBootstrapOutcome.invalidParameters);
      expect(result.failure!.message, contains('seed text'),
          reason: 'the seed is the earlier check');
      expect(storage.documentCalls, 0);
    });

    test('a principal without the effective-read permission is a FORBIDDEN '
        'outcome with zero document calls', () async {
      // A refusal, never an absent document: the run answers
      // the same class the pipeline would, and the absence of any
      // write in the log is what makes the guarantee
      // unconditional.
      final storage = ScriptedStorage(reads: [present(kValidDocument)]);
      final result = await runBootstrap(
        AisetBootstrapSourceMemory(storage),
        principal: Principal('guest', {AisetPermission.readSource}),
      );
      expect(result.outcome, AisetBootstrapOutcome.failed);
      expect(result.readOutcome, AisetStorageOutcome.forbidden);
      expect(result.failure!.code, AisetErrorCode.forbidden);
      expect(storage.documentCalls, 0,
          reason: 'the refusal is a parameter-level truth and needs no read');
      expect(storage.count(ScriptedCall.createIfAbsent), 0);
      expect(storage.count(ScriptedCall.compareAndSwap), 0);
    });

    test('the declared remote profile is cross-checked against the adapter\'s '
        'self-description, WITHOUT a read', () async {
      // A note that names the OTHER profile is a
      // parameter-level mismatch. This is the only place a
      // profile claim is checked, and it never consults the
      // document (STO-06).
      final caps = const AisetStorageCapabilities(
        mode: StorageMode.remoteApi,
        persistent: true,
        conditionalWrite: true,
        crossContextConcurrency: true,
        sourcePreservation: true,
        backup: true,
        history: true,
        loadLkg: true,
        changeNotifications: false,
        note: 'aiset_service profile: the backend runs aiset operations',
      );
      final storage = ScriptedStorage(
          capabilities: caps, reads: [present(kValidDocument)]);
      final result = await runBootstrap(
        AisetBootstrapSourceRemoteApi(storage, profile: AisetRemoteProfile.documentApi),
      );
      expect(result.outcome, AisetBootstrapOutcome.invalidParameters);
      expect(result.failure!.message, contains('document_api'));
      expect(result.failure!.message, contains('never re-guessed from a read'));
      expect(storage.documentCalls, 0, reason: '${storage.calls}');
    });

    test('a wrapper adapter that names no profile is accepted with the '
        'unverified note', () async {
      // A host may wrap a profile adapter in its own
      // object; the bootstrap does not guess a profile from a
      // read, so it records the open question instead.
      final caps = const AisetStorageCapabilities(
        mode: StorageMode.remoteApi,
        persistent: true,
        conditionalWrite: true,
        crossContextConcurrency: true,
        sourcePreservation: true,
        backup: false,
        history: false,
        loadLkg: false,
        changeNotifications: false,
        note: 'host-managed gateway',
      );
      final storage = ScriptedStorage(
          capabilities: caps, reads: [present(kValidDocument)]);
      final result = await runBootstrap(
        AisetBootstrapSourceRemoteApi(storage, profile: AisetRemoteProfile.aisetService),
      );
      expect(result.outcome, AisetBootstrapOutcome.loaded);
      expect(result.notes, contains(AisetBootstrapNote.remoteProfileUnverified));
    });

    test('a source with a valid descriptor and adapter performs exactly '
        'one probe read', () async {
      // The other half of the order proof: step 2 reads
      // the chosen source exactly once, and no later step
      // re-opens the source decision.
      final storage = ScriptedStorage(reads: [present(kValidDocument)]);
      final result = await runBootstrap(AisetBootstrapSourceMemory(storage));
      expect(result.outcome, AisetBootstrapOutcome.loaded);
      expect(storage.count(ScriptedCall.read), 1);
      expect(storage.count(ScriptedCall.createIfAbsent), 0,
          reason: 'a present document is never seeded into');
      expect(storage.count(ScriptedCall.compareAndSwap), 0);
    });
  });

  group('the amendment-11 outcome vocabularies are stable values', () {
    test('the run outcomes, with their wire spellings', () {
      // Amendment 11: "absent, invalid, forbidden and failure are four
      // different results". A renamed label is a host-visible
      // break, so the labels are pinned, not the enum names
      // alone.
      expect(AisetBootstrapOutcome.values.map((o) => o.label), [
        'loaded',
        'seeded',
        'started_empty',
        'recovered_from_lkg',
        'invalid_parameters',
        'first_run_blocked',
        'failed',
      ]);
    });

    test('the read outcomes, with their wire spellings', () {
      expect(AisetStorageOutcome.values.map((o) => o.label), [
        'present_valid',
        'present_invalid',
        'absent',
        'invalid',
        'forbidden',
        'unavailable',
      ]);
    });

    test('a thrown failure classifies by its stable code', () {
      // The port's one code per fact, mapped to the
      // amendment's classes. `STORAGE_ERROR` without the marker
      // classifies as UNAVAILABLE, the safe direction: the LKG
      // policy must not fire on a guess about WHY
      // the backend broke.
      AisetFailure failure(String code, {String? detail}) =>
          AisetFailure(code, 'x', detail: detail);
      expect(AisetStorageOutcome.ofFailure(failure(AisetErrorCode.notFound)),
          AisetStorageOutcome.absent);
      expect(AisetStorageOutcome.ofFailure(failure(AisetErrorCode.forbidden)),
          AisetStorageOutcome.forbidden);
      expect(AisetStorageOutcome.ofFailure(failure(AisetErrorCode.secretAccessDenied)),
          AisetStorageOutcome.forbidden);
      expect(AisetStorageOutcome.ofFailure(failure(AisetErrorCode.unauthorized)),
          AisetStorageOutcome.forbidden);
      expect(AisetStorageOutcome.ofFailure(failure(AisetErrorCode.storageError)),
          AisetStorageOutcome.unavailable);
      expect(
          AisetStorageOutcome.ofFailure(failure(AisetErrorCode.storageError,
              detail: kAisetBootstrapInvalidOnSourceMarker)),
          AisetStorageOutcome.invalid);
      expect(AisetStorageOutcome.ofFailure(failure(AisetErrorCode.lockTimeout)),
          AisetStorageOutcome.unavailable);
      expect(AisetStorageOutcome.ofFailure(failure(AisetErrorCode.payloadTooLarge)),
          AisetStorageOutcome.unavailable);
      expect(AisetStorageOutcome.ofFailure(failure(AisetErrorCode.internalError)),
          AisetStorageOutcome.unavailable);
      // Absent is the one class NO failure detail can fake
      // into: only the `NOT_FOUND` code says it.
      expect(
          AisetStorageOutcome.ofFailure(failure(AisetErrorCode.storageError,
              detail: 'absent')),
          isNot(AisetStorageOutcome.absent));
    });

    test('the classification marker is matched in the detail only, and is '
        'case-sensitive', () {
      expect(kAisetBootstrapInvalidOnSourceMarker, 'invalid-on-source');
      // A message that merely contains the words does not
      // turn an unavailable backend into a corrupt document.
      expect(
          AisetStorageOutcome.ofFailure(AisetFailure(
              AisetErrorCode.storageError, 'INVALID-ON-SOURCE somewhere in prose')),
          AisetStorageOutcome.unavailable);
    });

    test('every outcome class has its own summary sentence, in '
        'stable vocabulary only', () {
      final summaries = <String>{};
      for (final outcome in AisetBootstrapOutcome.values) {
        final read = outcome == AisetBootstrapOutcome.invalidParameters
            ? null
            : AisetStorageOutcome.absent;
        final summary = AisetBootstrapResult.summaryOf(
            outcome, read, StorageMode.hostApi, 'cfg');
        expect(summary, contains('cfg'), reason: outcome.label);
        // The summary is built from the outcome, the read
        // class, the mode label and the document id — in
        // prose the class names may be spelled apart from
        // the wire labels (`started empty` vs `started_empty`), so
        // the pin here is that every class has ITS OWN
        // sentence.
        expect(summaries.add(summary), isTrue,
            reason: 'two outcome classes share one summary sentence');
      }
      // And the distinct sentences the amendment's
      // "reported to the host" duty needs.
      expect(
          AisetBootstrapResult.summaryOf(
              AisetBootstrapOutcome.recoveredFromLkg, null, StorageMode.local, 'cfg'),
          allOf(contains('not overwritten'), contains('last known good')));
      expect(
          AisetBootstrapResult.summaryOf(AisetBootstrapOutcome.firstRunBlocked,
              AisetStorageOutcome.absent, StorageMode.remoteApi, 'cfg'),
          contains('out of band'));
      expect(
          AisetBootstrapResult.summaryOf(AisetBootstrapOutcome.startedEmpty,
              AisetStorageOutcome.absent, StorageMode.memory, 'cfg'),
          contains('nothing was written'));
    });

    test('the result names the parameters it ran with', () async {
      final storage = ScriptedStorage(reads: [present(kValidDocument)]);
      final result =
          await runBootstrap(AisetBootstrapSourceHostApi(HostShapedStorage(storage)));
      expect(result.mode, StorageMode.hostApi);
      expect(result.documentId, 'cfg');
      expect(result.toString(), contains('loaded'));
    });
  });

  group('the source variants name their mode', () {
    test('each typed variant selects exactly one mode', () {
      // The mode selector is typed, not a string, so an
      // unknown mode cannot reach the run at all.
      final storage = AisetMemoryStorage(initialText: kValidDocument);
      expect(AisetBootstrapSourceLocal(storage).mode, StorageMode.local);
      expect(AisetBootstrapSourceMemory(storage).mode, StorageMode.memory);
      expect(AisetBootstrapSourceHostApi(storage).mode, StorageMode.hostApi);
      expect(
          AisetBootstrapSourceRemoteApi(storage,
                  profile: AisetRemoteProfile.documentApi)
              .mode,
          StorageMode.remoteApi);
      expect(AisetRemoteProfile.aisetService.label, 'aiset_service');
      expect(AisetRemoteProfile.documentApi.label, 'document_api');
    });

    test('a storage mode label round-trips through tryParse', () {
      for (final mode in StorageMode.values) {
        expect(StorageMode.tryParse(mode.label), mode);
      }
      expect(StorageMode.tryParse('nope'), isNull,
          reason: 'an unknown spelling stays unknown');
    });
  });
}

/// A [AisetStorage] that reports [StorageMode.hostApi] while
/// forwarding every call to [inner] — the shape of the
/// `aiset_storage_host` bridge, without this package depending
/// on that one.
final class HostShapedStorage implements AisetStorage {
  /// Forwards to [inner] under the host mode.
  HostShapedStorage(this.inner);

  /// The forwarded store.
  final ScriptedStorage inner;

  @override
  AisetStorageCapabilities get capabilities {
    final declared = inner.capabilities;
    return AisetStorageCapabilities(
      mode: StorageMode.hostApi,
      persistent: declared.persistent,
      conditionalWrite: declared.conditionalWrite,
      crossContextConcurrency: declared.crossContextConcurrency,
      sourcePreservation: declared.sourcePreservation,
      backup: declared.backup,
      history: declared.history,
      loadLkg: declared.loadLkg,
      changeNotifications: declared.changeNotifications,
      validationAuthority: declared.validationAuthority,
      note: declared.note,
    );
  }

  @override
  Future<AisetStoredDocument> read() => inner.read();

  @override
  Future<AisetCommitResult> compareAndSwap({
    required String expectedRevision,
    required String sourceText,
  }) =>
      inner.compareAndSwap(expectedRevision: expectedRevision, sourceText: sourceText);

  @override
  Future<AisetCommitResult> createIfAbsent(String sourceText) =>
      inner.createIfAbsent(sourceText);
}
