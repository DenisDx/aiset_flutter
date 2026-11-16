import 'package:aiset_core/aiset_core.dart';
import 'package:test/test.dart';

import 'test_utils/bootstrap_fixtures.dart';
import 'test_utils/scripted_storage.dart';

/// Amendment 11's steps 3–6: what the run DOES with the
/// read class. Every branch of that switch is
/// pinned against the call log of a scripted
/// adapter, because the amendment's rules are
/// prohibitions: seed ONLY on a confirmed absence
/// (STO-05); an unavailable or forbidden source is surfaced as
/// ITSELF and no write is attempted; an invalid source is never
/// overwritten and only the adapter's OWN `loadLkg` promise
/// lets the seam be consulted (LKG-01); a create
/// refusal is told honestly and never replaced by a
/// blind write (the A45 lesson, acceptance A45
/// for the `aiset_service` profile).
void main() {
  group('the read table reaches its bootstrap class', () {
    test('present-valid → loaded, session usable, host token kept',
        () async {
      final storage = ScriptedStorage(
          reads: [present(kValidDocument, revision: kOpaqueRevision)]);
      final result = await runBootstrap(AisetBootstrapSourceMemory(storage));
      expect(result.outcome, AisetBootstrapOutcome.loaded);
      expect(result.readOutcome, AisetStorageOutcome.presentValid);
      expect(result.isUsable, isTrue);
      expect(result.session!.documentId, 'cfg');
      expect(result.revision, kOpaqueRevision,
          reason: 'the revision the run ends on is the ADAPTER\'s opaque token, '
              'never a locally computed guess');
      expect(result.descriptorRevision, isNotNull);
      expect(result.snapshot!.loadedFrom, 'scripted',
          reason: 'the load-boundary label travels with the snapshot');
    });

    test('present-invalid (the descriptor refuses it) → '
        'present_invalid, no seed, no overwrite', () async {
      final storage = ScriptedStorage(
          reads: [present(kDescriptorInvalidDocument, revision: kOpaqueRevision)]);
      final result = await runBootstrap(
        AisetBootstrapSourceMemory(storage),
        seedText: kSeedDocument,
      );
      expect(result.outcome, AisetBootstrapOutcome.failed);
      expect(result.readOutcome, AisetStorageOutcome.presentInvalid);
      expect(result.failure!.code, AisetErrorCode.storageError);
      expect(result.failure!.detail, contains(kAisetBootstrapInvalidOnSourceMarker),
          reason: 'the run names the corruption so the LKG classifier of '
              'amendment 11 has something to act on');
      expect(storage.count(ScriptedCall.createIfAbsent), 0,
          reason: 'a seed is never written over bytes the descriptor refuses');
      expect(storage.count(ScriptedCall.compareAndSwap), 0);
      expect(result.session, isNull);
    });

    test('an invalid document does not even get a probe re-read for '
        'comfort', () async {
      // The failure branch must be the ONLY storage
      // use after the refusing load: amendment 11 leaves the
      // source untouched, and every extra read here would be
      // a hint that a second strategy exists.
      final storage = ScriptedStorage(reads: [present(kDescriptorInvalidDocument)]);
      await runBootstrap(AisetBootstrapSourceMemory(storage), seedText: kSeedDocument);
      expect(storage.documentCalls, 1, reason: '${storage.calls}');
    });

    test('absent + no seed → startedEmpty, nothing written', () async {
      final storage = ScriptedStorage(reads: [absentFailure()]);
      final result = await runBootstrap(AisetBootstrapSourceMemory(storage));
      expect(result.outcome, AisetBootstrapOutcome.startedEmpty);
      expect(result.readOutcome, AisetStorageOutcome.absent);
      expect(result.isUsable, isTrue);
      expect(result.revision, isNull,
          reason: 'nothing is stored to have a revision');
      expect(result.snapshot!.loadedFrom, 'empty');
      expect(result.snapshot!.sourceText, '{}');
      expect(result.snapshot!.sourceRevision, isEmpty,
          reason: 'the placeholder carries NO token, so the pipeline\'s own '
              'revision gate will refuse a blind write against a real '
              'document');
      // R2-08 (`TODO.md` T-63): the placeholder reports an ABSENT
      // document, which amendment 11 keeps DISTINCT from an invalid one.
      // The stage-3 editor branches on `invalidOnDisk`, so a first run
      // over this descriptor must never look like a corrupt file.
      expect(result.snapshot!.invalidOnDisk, isFalse,
          reason: 'nothing is on disk, so nothing on disk is invalid');
      expect(result.snapshot!.invalidReason, isEmpty);
      expect(result.snapshot!.issues, isEmpty,
          reason: 'the empty source of this descriptor resolves cleanly, '
              'so this case pins the flags themselves; the '
              'unmet-required shape is the case below');
      expect(result.notes, contains(AisetBootstrapNote.emptyNotStored));
      expect(storage.count(ScriptedCall.createIfAbsent), 0);
      expect(storage.count(ScriptedCall.compareAndSwap), 0);
    });

    test('absent + no seed over a descriptor with REQUIRED fields → '
        'startedEmpty: the placeholder stays absent, not invalid, and the '
        'unmet required is visible only as an outcome note', () async {
      // The R2-08 case (finding R2-08, `TODO.md` T-63): `'{}'` against a
      // descriptor whose fields are REQUIRED makes the ordinary
      // snapshot builder report `required` ERRORS — correct for a
      // real read, which is when the two amendment-11 classes are
      // actually in question. It was WRONG for this placeholder
      // (pre-fix, executed: `invalidOnDisk: true`,
      // `loadedFrom: 'invalid'`, one `required` error per field), because
      // a confirmed absence is not a corrupt file, and the stage-3
      // editor branches on exactly that flag.
      //
      // ANTI-VACUITY: the wrong implementation returns the built
      // snapshot verbatim, i.e. `invalidOnDisk == true` and
      // `loadedFrom == 'invalid'`. The corrected shape
      // is asserted here on the RESULT snapshot and on the
      // SESSION snapshot, because the session is what
      // the editor reads.
      final storage = ScriptedStorage(reads: [absentFailure()]);
      final result = await runBootstrap(
        AisetBootstrapSourceMemory(storage),
        descriptorSource: kRequiredDescriptor,
      );
      expect(result.outcome, AisetBootstrapOutcome.startedEmpty,
          reason: 'the outcome class is untouched by the flag correction');
      expect(result.readOutcome, AisetStorageOutcome.absent);
      final snapshot = result.snapshot!;
      expect(snapshot.loadedFrom, 'empty',
          reason: 'not "invalid": amendment 11\'s absent class, labeled as such');
      expect(snapshot.invalidOnDisk, isFalse,
          reason: 'the editor\'s corrupt-document branch must not fire on a '
              'first run');
      expect(snapshot.invalidReason, isEmpty);
      expect(snapshot.issues, isEmpty,
          reason: 'no ERROR-severity validity report for the empty source: '
              'the `required` violations are suppressed, not downgraded');
      expect(identical(result.session!.snapshot, snapshot), isTrue,
          reason: 'the session reports the SAME corrected copy as the result');

      // The unmet-required fact is NOT hidden: it rides in the
      // outcome notes, which is where amendment 11 puts the edges of
      // the run.
      expect(result.notes, contains(AisetBootstrapNote.emptyNotStored),
          reason: 'the host still learns the document is not stored');
      expect(result.revision, isNull);
      expect(snapshot.sourceText, '{}');
      expect(snapshot.sourceRevision, isEmpty,
          reason: 'the revision gate is unchanged: a write over the '
              'placeholder still answers REVISION_REQUIRED');

      // The other outcomes keep their spelling: the SAME
      // required descriptor over a present-invalid source still reports the
      // invalid class, so the suppression belongs to the placeholder and
      // not to the validator.
      final invalidRead = ScriptedStorage(
          reads: [present('{ volume: "loud" }', revision: kOpaqueRevision)]);
      final broken = await runBootstrap(AisetBootstrapSourceMemory(invalidRead),
          descriptorSource: kRequiredDescriptor);
      expect(broken.outcome, AisetBootstrapOutcome.failed,
          reason: 'a real invalid source is still its own class');
      expect(broken.readOutcome, AisetStorageOutcome.presentInvalid);
      expect(broken.failure!.detail, contains(kAisetBootstrapInvalidOnSourceMarker));
      expect(invalidRead.count(ScriptedCall.createIfAbsent), 0,
          reason: 'and it is still never seeded over');
    });

    test('a startedEmpty session writes NOTHING: the empty '
        'placeholder has no token to CAS with', () async {
      // Amendment 11: the empty session is usable for
      // READING defaults, and the first real
      // write must go through a re-read of the
      // source — which is absent, and answers NOT_FOUND,
      // never a silent create.
      final storage = ScriptedStorage(reads: [absentFailure()]);
      final result = await runBootstrap(AisetBootstrapSourceMemory(storage));
      final session = result.session!;
      await expectLater(
        session.reread(),
        throwsA(isA<AisetFailure>()
            .having((f) => f.code, 'code', AisetErrorCode.notFound)),
        reason: 'the reread is the way to adopt an external create, and '
            'until one exists it honestly reports absence',
      );
      expect(storage.count(ScriptedCall.createIfAbsent), 0);
      expect(storage.count(ScriptedCall.compareAndSwap), 0);
    });

    test('absent + seed + policy forbidding a create → startedEmpty '
        'with the denial note', () async {
      final storage = ScriptedStorage(reads: [absentFailure()]);
      final result = await runBootstrap(
        AisetBootstrapSourceMemory(storage),
        seedText: kSeedDocument,
        seedPolicy: const AisetSeedPolicy.noCreate(),
      );
      expect(result.outcome, AisetBootstrapOutcome.startedEmpty);
      expect(result.notes, contains(AisetBootstrapNote.seedPolicyDenied));
      expect(storage.count(ScriptedCall.createIfAbsent), 0,
          reason: 'the POLICY is honored: a seed exists and still nothing '
              'is written');
    });

    test('forbidden at the adapter → failed with read=forbidden and no '
        'write', () async {
      for (final code in const [
        AisetErrorCode.forbidden,
        AisetErrorCode.unauthorized,
        AisetErrorCode.secretAccessDenied,
      ]) {
        final storage =
            ScriptedStorage(reads: [AisetFailure(code, 'refused at the source')]);
        final result = await runBootstrap(
          AisetBootstrapSourceMemory(storage),
          seedText: kSeedDocument,
        );
        expect(result.outcome, AisetBootstrapOutcome.failed, reason: code);
        expect(result.readOutcome, AisetStorageOutcome.forbidden, reason: code);
        expect(result.failure!.code, code, reason: 'the stable code survives');
        expect(storage.count(ScriptedCall.createIfAbsent), 0,
            reason: 'a refusal is NOT a confirmed absence: $code must never '
                'license a seed');
        expect(storage.count(ScriptedCall.compareAndSwap), 0);
      }
    });

    test('unavailable at the adapter → failed with '
        'read=unavailable and no write (STO-05)', () async {
      // THE STO-05 heart: an unreachable backend is
      // never reported as an absent document and never seeded
      // over. Every code below lands in the same class with
      // the same zero-write log.
      for (final failure in [
        AisetFailure(AisetErrorCode.storageError, 'backend down'),
        AisetFailure(AisetErrorCode.lockTimeout, 'lock busy'),
        AisetFailure(AisetErrorCode.payloadTooLarge, 'oversized envelope'),
        AisetFailure(AisetErrorCode.internalError, 'adapter bug'),
      ]) {
        final storage = ScriptedStorage(reads: [failure]);
        final result = await runBootstrap(
          AisetBootstrapSourceMemory(storage),
          seedText: kSeedDocument,
        );
        expect(result.outcome, AisetBootstrapOutcome.failed, reason: failure.code);
        expect(result.readOutcome, AisetStorageOutcome.unavailable,
            reason: failure.code);
        expect(result.failure!.code, failure.code);
        expect(storage.count(ScriptedCall.createIfAbsent), 0,
            reason: '${failure.code}: unavailable is not absence');
        expect(storage.count(ScriptedCall.compareAndSwap), 0);
        expect(storage.documentCalls, 1,
            reason: 'exactly the probe, then the refusal');
      }
    });

    test('a STORAGE_ERROR carrying the invalid marker classifies as '
        'INVALID, not unavailable, and gets the LKG policy', () async {
      // The refinement constant exists for the
      // adapters that CAN name the corruption (the host
      // bridge does); the run must route them to
      // the invalid branch, where amendment 11's
      // backup/LKG rule applies.
      final storage = ScriptedStorage(reads: [
        AisetFailure(AisetErrorCode.storageError, 'corrupt envelope',
            detail: kAisetBootstrapInvalidOnSourceMarker),
      ]);
      final result = await runBootstrap(
        AisetBootstrapSourceMemory(storage),
        seedText: kSeedDocument,
      );
      expect(result.outcome, AisetBootstrapOutcome.failed);
      expect(result.readOutcome, AisetStorageOutcome.invalid);
      expect(result.notes, contains(AisetBootstrapNote.lkgNotConsulted),
          reason: 'the invalid branch fired and reported its LKG '
              'decision');
      expect(storage.count(ScriptedCall.createIfAbsent), 0);
    });

    test('an adapter exception outside the port contract is '
        'unavailable, never absence', () async {
      final storage = ScriptedStorage(reads: [StateError('host object crashed')]);
      final result = await runBootstrap(
        AisetBootstrapSourceMemory(storage),
        seedText: kSeedDocument,
      );
      expect(result.outcome, AisetBootstrapOutcome.failed);
      expect(result.readOutcome, AisetStorageOutcome.unavailable);
      expect(result.failure!.code, AisetErrorCode.storageError);
      expect(storage.count(ScriptedCall.createIfAbsent), 0);
    });

    test('unparsable bytes on the source → the invalid class with the '
        'parser\'s own words', () async {
      // A present document whose text is not JSON5 at
      // all: the pipeline's parse throws, and the run
      // classifies it as INVALID (not absent, not a
      // mere unavailable), so amendment 11's LKG rule is
      // reachable.
      final storage = ScriptedStorage(
          reads: [present('{ this is (not json5', revision: kOpaqueRevision)]);
      final result = await runBootstrap(
        AisetBootstrapSourceMemory(storage),
        seedText: kSeedDocument,
      );
      expect(result.readOutcome, AisetStorageOutcome.invalid);
      expect(result.failure!.detail, contains(kAisetBootstrapInvalidOnSourceMarker));
      expect(storage.count(ScriptedCall.createIfAbsent), 0,
          reason: 'an uninterpretable document is not an absent one; a seed '
              'here would bury the corruption (STO-05)');
    });
  });

  group('step 3: seed ONLY on a confirmed absence, only through '
      'createIfAbsent', () {
    test('absent + seed → the create is attempted once, verbatim, and '
        'the loaded session holds the stored bytes', () async {
      // The memory store is the core's own honest
      // reference adapter: create-if-absent over an absent
      // document commits, and the pipeline's normal
      // load reads the REAL bytes back.
      final store = AisetMemoryStorage(absent: true);
      final result = await runBootstrap(
        AisetBootstrapSourceMemory(store),
        seedText: kSeedDocument,
      );
      expect(result.outcome, AisetBootstrapOutcome.seeded);
      expect(result.readOutcome, AisetStorageOutcome.absent,
          reason: 'the read class the run acted on stays visible');
      expect(result.isUsable, isTrue);
      expect(store.text, kSeedDocument,
          reason: 'the seed is stored VERBATIM — never merged, never '
              'reformatted (amendment 11)');
      expect(result.revision, sourceRevisionOfText(kSeedDocument));
      expect(result.snapshot!.effectiveAtPointer('/volume'), 1);
    });

    test('the seed create goes through createIfAbsent and NEVER '
        'through a CAS write', () async {
      final storage = ScriptedStorage(
        reads: [absentFailure(), present(kSeedDocument, revision: kOpaqueRevision)],
        createResult: const AisetCommitResult(AisetCommitStatus.committed,
            revision: kOpaqueRevision),
      );
      final result = await runBootstrap(
        AisetBootstrapSourceMemory(storage),
        seedText: kSeedDocument,
      );
      expect(result.outcome, AisetBootstrapOutcome.seeded);
      expect(storage.createTexts, [kSeedDocument]);
      expect(storage.count(ScriptedCall.createIfAbsent), 1);
      expect(storage.count(ScriptedCall.compareAndSwap), 0,
          reason: 'the conditional write is not the initial-create path, '
              'even though this store could answer one');
    });

    test('a racing launch won the create: already_exists converges on '
        'the winner with the convergence note', () async {
      // The other first launch's bytes win; the port
      // hands back the winner's revision, and the run re-reads
      // and adopts them — neither clobbers the
      // other (amendment 11).
      final winner = '{ volume: 2, voice: "ivy" }';
      final storage = ScriptedStorage(
        reads: [absentFailure(), present(winner, revision: kOpaqueRevision)],
        createResult: const AisetCommitResult(AisetCommitStatus.alreadyExists,
            revision: kOpaqueRevision),
      );
      final result = await runBootstrap(
        AisetBootstrapSourceMemory(storage),
        seedText: kSeedDocument,
      );
      expect(result.outcome, AisetBootstrapOutcome.seeded);
      expect(result.notes, contains(AisetBootstrapNote.createConverged));
      expect(result.snapshot!.sourceText, winner,
          reason: 'the session holds the WINNER\'s bytes, not this '
              'run\'s seed');
      expect(storage.count(ScriptedCall.createIfAbsent), 1,
          reason: 'exactly one create; a converged run does not '
              '"try again with its own bytes"');
      expect(storage.count(ScriptedCall.compareAndSwap), 0);
    });

    test('a committed create whose re-read finds an INVALID document '
        'fails with the recheck note and never repeats the '
        'create', () async {
      final storage = ScriptedStorage(
        reads: [
          absentFailure(),
          present(kDescriptorInvalidDocument, revision: kOpaqueRevision),
        ],
        createResult:
            const AisetCommitResult(AisetCommitStatus.committed, revision: kOpaqueRevision),
      );
      final result = await runBootstrap(
        AisetBootstrapSourceMemory(storage),
        seedText: kSeedDocument,
      );
      expect(result.outcome, AisetBootstrapOutcome.failed);
      expect(result.readOutcome, AisetStorageOutcome.presentInvalid,
          reason: 'the state the re-read OBSERVED is what is reported');
      expect(result.notes, contains(AisetBootstrapNote.createUncertainRechecked));
      expect(storage.count(ScriptedCall.createIfAbsent), 1,
          reason: 'amendment 8: observed truth changes the answer, the create '
              'is not repeated');
      expect(storage.count(ScriptedCall.compareAndSwap), 0);
    });

    test('an UNCERTAIN create that landed → seeded with the recheck '
        'note, and the create is not repeated', () async {
      final storage = ScriptedStorage(
        reads: [absentFailure(), present(kSeedDocument, revision: kOpaqueRevision)],
        createResult: const AisetCommitResult(AisetCommitStatus.uncertain,
            revision: kOpaqueRevision),
      );
      final result = await runBootstrap(
        AisetBootstrapSourceMemory(storage),
        seedText: kSeedDocument,
      );
      expect(result.outcome, AisetBootstrapOutcome.seeded);
      expect(result.notes, contains(AisetBootstrapNote.createUncertainRechecked));
      expect(storage.count(ScriptedCall.createIfAbsent), 1);
      expect(storage.count(ScriptedCall.compareAndSwap), 0);
    });

    test('an UNCERTAIN create that did not land → failed with the '
        'recheck note; no second create, no CAS', () async {
      final storage = ScriptedStorage(
        reads: [absentFailure(), absentFailure()],
        createResult: const AisetCommitResult(AisetCommitStatus.uncertain),
      );
      final result = await runBootstrap(
        AisetBootstrapSourceMemory(storage),
        seedText: kSeedDocument,
      );
      expect(result.outcome, AisetBootstrapOutcome.failed);
      expect(result.readOutcome, AisetStorageOutcome.absent,
          reason: 'the class this run acted on — a confirmed absence — stays '
              'visible even though the re-read confirmed it '
              'still absent');
      expect(result.failure!.code, AisetErrorCode.storageError);
      expect(result.notes, contains(AisetBootstrapNote.createUncertainRechecked));
      expect(storage.count(ScriptedCall.createIfAbsent), 1,
          reason: 'the blind repeat amendment 8 forbids');
      expect(storage.count(ScriptedCall.compareAndSwap), 0,
          reason: 'and no substitute write through the other door');
    });

    test('a policy REJECTION of the create is surfaced; no blind CAS '
        'follows', () async {
      final storage = ScriptedStorage(
        reads: [absentFailure()],
        createResult:
            const AisetCommitResult(AisetCommitStatus.rejected, detail: 'quota spent'),
      );
      final result = await runBootstrap(
        AisetBootstrapSourceMemory(storage),
        seedText: kSeedDocument,
      );
      expect(result.outcome, AisetBootstrapOutcome.failed);
      expect(result.failure!.code, AisetErrorCode.storageError);
      expect(result.failure!.detail, contains('quota spent'));
      expect(storage.count(ScriptedCall.compareAndSwap), 0,
          reason: 'the A45 lesson: a refused create never turns into a '
              'write anyway');
      expect(storage.count(ScriptedCall.createIfAbsent), 1);
    });

    test('a throwing create with an established landing is re-read, '
        'never repeated', () async {
      final storage = ScriptedStorage(
        reads: [absentFailure(), present(kSeedDocument, revision: kOpaqueRevision)],
        createThrows: AisetFailure(AisetErrorCode.storageError, 'crash mid-write'),
      );
      final result = await runBootstrap(
        AisetBootstrapSourceMemory(storage),
        seedText: kSeedDocument,
      );
      // The throw is NOT the unsupported code,
      // so the run cannot claim a clean
      // refusal; it reports the failure of the attempt with
      // the landing unknown, and the re-read is the
      // only thing that decided anything.
      expect(result.outcome, AisetBootstrapOutcome.failed);
      expect(result.failure!.code, AisetErrorCode.storageError);
      expect(storage.count(ScriptedCall.createIfAbsent), 1);
      expect(storage.count(ScriptedCall.compareAndSwap), 0);
    });
  });

  group('A45: a create the source cannot express is told, not '
      'emulated', () {
    test('createIfAbsent THROWS UNSUPPORTED_CAPABILITY (the '
        'aiset_service shape) → firstRunBlocked, out-of-band guidance, zero '
        'writes', () async {
      final storage = ScriptedStorage(
        reads: [absentFailure()],
        createThrows: AisetFailure(
          AisetErrorCode.unsupportedCapability,
          'The backend cannot create documents over its API; seed the '
              'document out of band',
        ),
      );
      final result = await runBootstrap(
        AisetBootstrapSourceMemory(storage),
        seedText: kSeedDocument,
      );
      expect(result.outcome, AisetBootstrapOutcome.firstRunBlocked);
      expect(result.readOutcome, AisetStorageOutcome.absent,
          reason: 'the absence the run honestly confirmed before the '
              'refusal');
      expect(result.failure!.code, AisetErrorCode.unsupportedCapability);
      expect(result.summary, contains('out of band'),
          reason: 'the guidance the host must receive: create '
              'the document out of band or through a source whose '
              'create is expressible');
      expect(result.session, isNull);
      expect(storage.count(ScriptedCall.createIfAbsent), 1,
          reason: 'asked once, refused, and not asked again');
      expect(storage.count(ScriptedCall.compareAndSwap), 0,
          reason: 'THE A45 RULE: no blind CAS substitutes for the refused '
              'create');
      expect(storage.writeTexts, isEmpty);
    });

    test('createIfAbsent REFUSES in the port result naming '
        'UNSUPPORTED_CAPABILITY (the host-bridge shape) → the same '
        'firstRunBlocked story', () async {
      final storage = ScriptedStorage(
        reads: [absentFailure()],
        createResult: const AisetCommitResult(AisetCommitStatus.rejected,
            detail: 'UNSUPPORTED_CAPABILITY: the host has no atomic create'),
      );
      final result = await runBootstrap(
        AisetBootstrapSourceMemory(storage),
        seedText: kSeedDocument,
      );
      expect(result.outcome, AisetBootstrapOutcome.firstRunBlocked);
      expect(result.failure!.code, AisetErrorCode.unsupportedCapability);
      expect(result.failure!.detail, contains('the host has no atomic create'));
      expect(storage.count(ScriptedCall.compareAndSwap), 0);
      expect(storage.writeTexts, isEmpty);
    });

    test('a first-run refusal writes NOTHING even when the '
        'adapter would answer a CAS happily', () async {
      // The trap the naive implementation falls into:
      // "create refused? write the seed with a
      // blind CAS then." The scripted store CAN answer
      // compareAndSwap, so if the bootstrap ever
      // reached for it, the write log and the store state would
      // show it.
      final storage = ScriptedStorage(
        reads: [absentFailure()],
        createThrows:
            AisetFailure(AisetErrorCode.unsupportedCapability, 'no create route'),
        writeResult:
            const AisetCommitResult(AisetCommitStatus.committed, revision: 'oops'),
      );
      final result = await runBootstrap(
        AisetBootstrapSourceMemory(storage),
        seedText: kSeedDocument,
      );
      expect(result.outcome, AisetBootstrapOutcome.firstRunBlocked);
      expect(storage.count(ScriptedCall.compareAndSwap), 0,
          reason: 'the CAS was AVAILABLE and still must not be '
              'touched');
      expect(storage.writeTexts, isEmpty);
    });

    test('without a seed text the same refusal shape is NOT a blocked '
        'first run', () async {
      // A confirmed absence with no seed is `startedEmpty` and
      // never even reaches the create — the blocked
      // story is about a seed the source cannot install, and
      // this pins that the run does not cry wolf on a
      // plain empty start.
      final storage = ScriptedStorage(reads: [absentFailure()]);
      final result = await runBootstrap(AisetBootstrapSourceMemory(storage));
      expect(result.outcome, AisetBootstrapOutcome.startedEmpty);
      expect(storage.count(ScriptedCall.createIfAbsent), 0,
          reason: 'nothing to create, so the create is not even '
              'offered');
    });
  });

  group('step 4: the LKG seam is consulted only where the adapter '
      'promises it', () {
    final invalidCaps = const AisetStorageCapabilities(
      mode: StorageMode.memory,
      persistent: false,
      conditionalWrite: true,
      crossContextConcurrency: false,
      sourcePreservation: true,
      backup: true,
      history: false,
      loadLkg: true,
      changeNotifications: false,
      note: 'scripted store with a backup chain',
    );

    test('invalid current source + a loadLkg adapter + a valid backup → '
        'recoveredFromLkg: reported, no session, no overwrite', () async {
      final storage =
          ScriptedStorage(capabilities: invalidCaps, reads: [present(kDescriptorInvalidDocument)]);
      final result = await runBootstrap(
        AisetBootstrapSourceMemory(storage),
        lastKnownGood: () async => const AisetStoredDocument(
            sourceText: kValidDocument, revision: 'sha256:lkg-token', loadedFrom: 'lkg'),
      );
      expect(result.outcome, AisetBootstrapOutcome.recoveredFromLkg);
      expect(result.readOutcome, AisetStorageOutcome.presentInvalid,
          reason: 'the class of the ORIGINAL read failure stays visible');
      expect(result.session, isNull,
          reason: 'LKG-01: no session opens over a still-broken '
              'authoritative source');
      expect(result.snapshot, isNotNull,
          reason: 'the recovered document is handed to the host to inspect, '
              'export or restore');
      expect(result.snapshot!.loadedFrom, 'lkg');
      expect(result.snapshot!.invalidOnDisk, isFalse);
      expect(result.revision, 'sha256:lkg-token');
      expect(result.notes, contains(AisetBootstrapNote.lkgFallbackReported));
      expect(storage.count(ScriptedCall.compareAndSwap), 0,
          reason: 'the fallback is NOT installed over the invalid '
              'source (amendment 11: a fallback MUST NOT overwrite an invalid '
              'current source)');
      expect(storage.count(ScriptedCall.createIfAbsent), 0);
    });

    test('the seam is consulted exactly once and the invalid '
        'source is read exactly once', () async {
      var seamCalls = 0;
      final storage =
          ScriptedStorage(capabilities: invalidCaps, reads: [present(kDescriptorInvalidDocument)]);
      final result = await runBootstrap(
        AisetBootstrapSourceMemory(storage),
        lastKnownGood: () async {
          seamCalls++;
          return const AisetStoredDocument(sourceText: kValidDocument, revision: 'r');
        },
      );
      expect(result.outcome, AisetBootstrapOutcome.recoveredFromLkg);
      expect(seamCalls, 1, reason: 'load and loadLkg are SEPARATE calls, and '
          'the load side is never retried here');
      expect(storage.count(ScriptedCall.read), 1);
    });

    test('a capable adapter but NO wired seam → the invalid source is '
        'surfaced with lkg-not-consulted', () async {
      final storage =
          ScriptedStorage(capabilities: invalidCaps, reads: [present(kDescriptorInvalidDocument)]);
      final result = await runBootstrap(AisetBootstrapSourceMemory(storage));
      expect(result.outcome, AisetBootstrapOutcome.failed);
      expect(result.readOutcome, AisetStorageOutcome.presentInvalid);
      expect(result.notes, contains(AisetBootstrapNote.lkgNotConsulted));
      expect(storage.count(ScriptedCall.compareAndSwap), 0);
      expect(storage.count(ScriptedCall.createIfAbsent), 0);
    });

    test('a seam that is wired against an adapter that promises no '
        'loadLkg is NEVER called', () async {
      // Amendment 11: "a remote or host backend without backup gets
      // no LKG promise from a local non-authoritative
      // cache." The capabilities flag, not the host's
      // optimism, gates the fallback.
      var seamCalls = 0;
      final storage = ScriptedStorage(
          capabilities: kScriptedMemoryCaps, reads: [present(kDescriptorInvalidDocument)]);
      final result = await runBootstrap(
        AisetBootstrapSourceMemory(storage),
        lastKnownGood: () async {
          seamCalls++;
          return const AisetStoredDocument(sourceText: kValidDocument, revision: 'r');
        },
      );
      expect(result.outcome, AisetBootstrapOutcome.failed);
      expect(result.notes, contains(AisetBootstrapNote.lkgNotConsulted));
      expect(seamCalls, 0, reason: 'the flag says there is no fallback to '
          'consult; calling the seam anyway would be the emulated capability '
          'amendment 11 forbids');
    });

    test('a seam that answers NO_VALID_BACKUP ends the run with '
        'NO_VALID_BACKUP, never an empty success', () async {
      final storage =
          ScriptedStorage(capabilities: invalidCaps, reads: [present(kDescriptorInvalidDocument)]);
      final result = await runBootstrap(
        AisetBootstrapSourceMemory(storage),
        lastKnownGood: () =>
            throw AisetFailure(AisetErrorCode.noValidBackup, 'every slot invalid'),
      );
      expect(result.outcome, AisetBootstrapOutcome.failed);
      expect(result.failure!.code, AisetErrorCode.noValidBackup);
      expect(result.session, isNull);
      expect(result.isUsable, isFalse);
    });

    test('a seam that throws outside its contract is still '
        'NO_VALID_BACKUP, never a license to overwrite', () async {
      final storage =
          ScriptedStorage(capabilities: invalidCaps, reads: [present(kDescriptorInvalidDocument)]);
      final result = await runBootstrap(
        AisetBootstrapSourceMemory(storage),
        lastKnownGood: () => throw StateError('the chain itself crashed'),
      );
      expect(result.outcome, AisetBootstrapOutcome.failed);
      expect(result.failure!.code, AisetErrorCode.noValidBackup);
      expect(result.notes, contains(AisetBootstrapNote.lkgCandidateInvalid));
      expect(storage.count(ScriptedCall.compareAndSwap), 0);
    });

    test('a fallback candidate that is itself invalid for this '
        'descriptor → NO_VALID_BACKUP with the candidate-invalid note',
        () async {
      final storage =
          ScriptedStorage(capabilities: invalidCaps, reads: [present(kDescriptorInvalidDocument)]);
      final result = await runBootstrap(
        AisetBootstrapSourceMemory(storage),
        lastKnownGood: () async =>
            const AisetStoredDocument(sourceText: kDescriptorInvalidDocument, revision: 'r'),
      );
      expect(result.outcome, AisetBootstrapOutcome.failed);
      expect(result.failure!.code, AisetErrorCode.noValidBackup);
      expect(result.notes, contains(AisetBootstrapNote.lkgCandidateInvalid));
      expect(result.session, isNull);
    });

    test('a fallback candidate that does not even parse → NO_VALID_BACKUP, '
        'not a half-recovered session', () async {
      final storage =
          ScriptedStorage(capabilities: invalidCaps, reads: [present(kDescriptorInvalidDocument)]);
      final result = await runBootstrap(
        AisetBootstrapSourceMemory(storage),
        lastKnownGood: () async =>
            const AisetStoredDocument(sourceText: '{{{ broken', revision: 'r'),
      );
      expect(result.outcome, AisetBootstrapOutcome.failed);
      expect(result.failure!.code, AisetErrorCode.noValidBackup);
      expect(result.notes, contains(AisetBootstrapNote.lkgCandidateInvalid));
    });

    test('recoveredFromLkg is DISTINCT from loaded at every observable '
        'surface', () async {
      // Amendment 11, LKG-01: "a fallback is reported, not folded
      // into a plain load". Outcome label, session presence,
      // snapshot provenance and notes all differ.
      final plain = await runBootstrap(
          AisetBootstrapSourceMemory(AisetMemoryStorage(initialText: kValidDocument)));
      final recovered = await runBootstrap(
        AisetBootstrapSourceMemory(ScriptedStorage(
            capabilities: invalidCaps, reads: [present(kDescriptorInvalidDocument)])),
        lastKnownGood: () async => const AisetStoredDocument(
            sourceText: kValidDocument, revision: 'sha256:lkg', loadedFrom: 'lkg'),
      );
      expect(plain.outcome, AisetBootstrapOutcome.loaded);
      expect(recovered.outcome, AisetBootstrapOutcome.recoveredFromLkg);
      expect(plain.outcome.label, isNot(recovered.outcome.label));
      expect(plain.isUsable, isTrue);
      expect(recovered.isUsable, isFalse);
      expect(recovered.snapshot!.loadedFrom, 'lkg');
      expect(plain.snapshot!.loadedFrom, isNot('lkg'));
    });
  });
}
