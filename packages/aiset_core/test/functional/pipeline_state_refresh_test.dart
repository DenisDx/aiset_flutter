/// Finding R2-06 (`TODO.md` T-62) at the service level: after the
/// conditional write could not be established, and after the under-lock
/// recheck proved the candidate stale, the pipeline must RE-READ the source
/// and report/adopt what the store actually holds — never the pre-write
/// snapshot it happened to have cached (`SPEC.md` amendment 8: "recheck
/// snapshot, then commit", and its uncertain-commit rule "the caller must
/// re-read the state, never repeat the write").
///
/// What is pinned, family by family, each with the answer the
/// UNFIXED implementation gave:
///
/// * the uncertain commit whose bytes LANDED — the refusal reports the CURRENT
///   stored revision and the following `load` serves the landed
///   bytes;
/// * the uncertain commit whose bytes did NOT land — the refusal reports the
///   revision the re-read established, which happens to be the original one;
/// * the under-lock recheck that finds an EXTERNAL commit — the refusal detail
///   carries the actual stored revision and the following `load` returns the
///   external content;
/// * a re-read that FAILS or answers bytes this engine cannot interpret — the
///   cache is INVALIDATED (the next `load` demonstrably re-fetches, by the
///   double's own call count) and no false success appears anywhere on the
///   result.
///
/// The store is the bootstrap suite's scripted double
/// (`test/test_utils/scripted_storage.dart`), whose `reads` list is consumed one
/// entry per `read()` call and whose LAST entry repeats — so a scenario says
/// exactly "the document the prepare read saw, the document the recheck saw, the
/// document the store holds now", and its `calls` log is the machine-checkable
/// difference between an adopted state and a cache hit. The tokens are opaque
/// (`probe:*`, never a `sha256:` digest), so a reported revision can only come
/// from the answer the double gave, never from a value the service
/// computed for its own candidate.
///
/// Hermetic: no Python, no `AISET_PYTHON_BASELINE`. Every expectation here was
/// captured by EXECUTING the path (`/tmp/dev-probe/t62/`,
/// 2026-11-15): the fixed values against the amended code, and the
/// WRONG values each anti-vacuity note quotes against both R2-06 hunks in
/// `pipeline/service.dart` reverted to their pre-fix text (7 of the 8
/// cases fail there; the 8th is the observer-silence control and passes
/// on both, by design — it pins that the fix added no side effect).
library;

import 'package:aiset_core/aiset_core.dart';
import 'package:test/test.dart';

import '../test_utils/bootstrap_fixtures.dart';
import '../test_utils/scripted_storage.dart';

/// The document id every case registers under.
const String refreshDocument = 'cfg';

/// The opaque token the store answers for [kValidDocument] before anything
/// is written. Opaque on purpose (class doc): it is the `client=` half of every
/// refusal below and can never be mistaken for a digest the
/// pipeline computed itself.
const String kPreToken = 'probe:pre';

/// The opaque token the store answers once the uncertain write has LANDED its
/// bytes — the revision the re-read must establish and the result must
/// report.
const String kLandedToken = 'probe:landed';

/// The document the store answers for [kLandedToken]: exactly the
/// candidate the `set /volume 9` batch produces over [kValidDocument].
const String kLandedDocument = '{ volume: 9, voice: "amy" }';

/// The external commit of the recheck-conflict case: valid for
/// [kBootstrapDescriptor] and different from [kValidDocument] in BOTH fields, so
/// a stale serve can never satisfy an assertion about it.
const String kExternalDocument = '{ volume: 5, voice: "bo" }';

/// The token of [kExternalDocument] as the store reports it.
const String kExternalToken = 'probe:external';

/// `set /volume 9`, the one-operation batch every case submits.
const AisetOperation raiseVolume =
    AisetOperation(kind: AisetOperationKind.set, path: '/volume', valueText: '9');

/// The `uncertain` answer of the port's vocabulary: the adapter
/// cannot tell whether the write landed (`SPEC.md` amendment 8).
AisetCommitResult uncertainWrite(String detail) =>
    AisetCommitResult(AisetCommitStatus.uncertain, detail: detail);

/// One wired case: the scripted store, the service over it, and the audit log
/// it fills.
final class _RefreshHarness {
  _RefreshHarness(ScriptedStorage store) : audit = <(String, Map<String, Object?>)>[] {
    service = AisetService(audit: (name, payload) => audit.add((name, Map.of(payload))))
      ..register(AisetDocumentRegistration(
        documentId: refreshDocument,
        storage: store,
        descriptorSource: kBootstrapDescriptor,
      ));
  }

  /// The case's service.
  late final AisetService service;

  /// Every audit record the case produced, in order.
  final AuditLog audit;

  /// The payloads of the [name] event.
  List<Map<String, Object?>> event(String name) =>
      [for (final (event, payload) in audit) if (event == name) payload];

  /// The revision pair of the document as the case's FIRST read reports
  /// it — what a client presents, and what the pipeline holds cached
  /// when the commit starts.
  Future<RevisionPair> prime() async {
    await service.load(refreshDocument, principal: Principal.demo());
    return service.revisionPair(refreshDocument, principal: Principal.demo());
  }
}

/// The `/volume` value the value view answers for the case's
/// document — the read a stage-3 editor performs, so "the stale snapshot is
/// gone" is asserted on a consumer surface and not only on the snapshot.
Future<Object?> volumeOf(AisetService service) async =>
    (await service.get(refreshDocument, '/volume', principal: Principal.demo())).effective;

void main() {
  // --------------------------------------------- uncertain, bytes landed --
  group('uncertain commit: the refusal and the cache report the CURRENT '
      'stored revision', () {
    test('the write LANDED: the result revision, the refusal detail and the '
        'audit are the revision the re-read established, and the following '
        'load serves the landed bytes from the adopted state', () async {
      // ANTI-VACUITY. What the implementation WITHOUT
      // the R2-06 re-read returned on this exact scenario (executed by
      // reverting the hunk): `result.revision` = `probe:pre`, the detail =
      // the adapter's own uncertainty line and nothing else, the
      // `commit_uncertain` audit = `stored: probe:pre`, and the following
      // `load` = the PRE-WRITE snapshot with `volume: 3` and zero reads.
      // Each pinned value below differs from that answer.
      final store = ScriptedStorage(
        reads: [
          present(kValidDocument, revision: kPreToken), // the prepare/prime read
          present(kValidDocument, revision: kPreToken), // the under-lock recheck
          present(kLandedDocument, revision: kLandedToken), // the re-read
        ],
        writeResult: uncertainWrite('the bytes landed; the response was lost'),
      );
      final harness = _RefreshHarness(store);
      final expected = await harness.prime();

      final result = await harness.service.applyOperations(
        refreshDocument,
        const [raiseVolume],
        expected: expected,
        principal: Principal.demo(),
      );

      expect(result.stored, isFalse,
          reason: 'an uncertainty is never reported as a save (SPEC.md amendment 8)');
      expect(result.rejected, isTrue);
      expect(result.failure!.code, AisetErrorCode.storageError);
      expect(result.revision, kLandedToken,
          reason: 'the revision the document NOW holds, established by '
              'the re-read — not the pre-write token ${expected.source}');
      expect(result.failure!.detail,
          allOf(
            contains('re-read established stored revision $kLandedToken'),
            isNot(contains(kPreToken)),
          ),
          reason: 'the caller is told which revision stands; the stale token does '
              'not reappear in the message');
      expect(result.activeRevision, kPreToken,
          reason: 'the refresh says what the SOURCE holds, not what the host '
              'applied: the application bookkeeping survives the adoption '
              '(SPEC.md amendment 8, APP-01)');
      expect(result.applicationState, isNull, reason: 'nothing was applied');
      expect(result.changedPaths, isEmpty, reason: 'nothing was announced');
      expect(harness.event('commit_uncertain'), [
        {'document': refreshDocument, 'stored': kLandedToken},
      ], reason: 'the audit no longer records the pre-write revision as stored');
      expect(store.count(ScriptedCall.compareAndSwap), 1,
          reason: 'amendment 8: the uncertain write is re-read, never repeated');
      expect(store.writeTexts, [kLandedDocument],
          reason: 'and it was handed the exact candidate once');

      // The adoption, as opposed to a fresh read doing the work: a cache HIT
      // that answers the LANDED document is only possible if the re-read put
      // it in the cache.
      final readsBefore = store.count(ScriptedCall.read);
      final snapshot = await harness.service.load(refreshDocument, principal: Principal.demo());
      expect(store.count(ScriptedCall.read), readsBefore,
          reason: 'served from the cache — which is what makes the two assertions '
              'below a claim about the ADOPTED state rather than a fresh read');
      expect(snapshot.sourceText, kLandedDocument);
      expect(snapshot.sourceRevision, kLandedToken);
      expect(snapshot.loadedFrom, 'scripted', reason: 'the load-boundary label travels with it');
      expect(snapshot.invalidOnDisk, isFalse, reason: 'the landed candidate is valid');
      expect(await volumeOf(harness.service), 9,
          reason: 'the stale pre-write view is gone from the value surface too');
    });

    test('the write did NOT land: the refusal reports the revision the re-read '
        'established, which is the original one, and the submitted value never '
        'reaches the document', () async {
      // ANTI-VACUITY, and the pair that makes the case above mean
      // something: here the CORRECT reported token and the buggy
      // one are the SAME (`probe:pre`), because the store still holds what it
      // held before — so `result.revision` alone cannot pin the re-read,
      // and it is the landed case above that discriminates a real
      // re-read from a stale cache. What DOES discriminate here
      // (executed against the pre-fix code, which fails on it) is the
      // refusal's claim that the revision was ESTABLISHED BY THE RE-READ,
      // plus this case's other job: pinning the opposite
      // defect — an implementation that treats `uncertain` as
      // `committed` and so would report the CANDIDATE's digest, mark
      // the write applied, or serve `volume: 9`.
      final store = ScriptedStorage(
        reads: [present(kValidDocument, revision: kPreToken)],
        writeResult: uncertainWrite('the adapter lost the response before the write'),
      );
      final harness = _RefreshHarness(store);
      final expected = await harness.prime();

      final result = await harness.service.applyOperations(
        refreshDocument,
        const [raiseVolume],
        expected: expected,
        principal: Principal.demo(),
      );

      expect(result.stored, isFalse);
      expect(result.failure!.code, AisetErrorCode.storageError);
      expect(result.revision, kPreToken,
          reason: 'established by READING, not by assuming the write failed');
      expect(result.failure!.detail, contains('re-read established stored revision'));
      expect(harness.event('commit_uncertain'), [
        {'document': refreshDocument, 'stored': kPreToken},
      ]);
      expect(store.count(ScriptedCall.compareAndSwap), 1);

      final snapshot = await harness.service.load(refreshDocument, principal: Principal.demo());
      expect(snapshot.sourceText, kValidDocument);
      expect(snapshot.sourceRevision, kPreToken);
      expect(await volumeOf(harness.service), 3,
          reason: 'the refused value is not in the document either');
    });

    test('the uncertainty fires no observer: no application, no '
        'after-save, no subscription — on either landing', () async {
      // The third consumer of a false success. With no R2-06
      // adoption the pipeline still refuses here, so this case pins
      // that the FIX introduced no success-shaped side effect on
      // the uncertain path; it runs both landing sub-shapes so the observer
      // silence cannot be an artifact of the store having kept its bytes.
      for (final landed in [true, false]) {
        final store = ScriptedStorage(
          reads: [
            present(kValidDocument, revision: kPreToken),
            present(kValidDocument, revision: kPreToken),
            if (landed) present(kLandedDocument, revision: kLandedToken),
          ],
          writeResult: uncertainWrite('the commit outcome is unknown'),
        );
        final harness = _RefreshHarness(store);
        var applied = 0;
        var saved = 0;
        var notified = 0;
        harness.service
          ..onApplication((previous, current, paths) => applied++)
          ..onAfterSave((previous, current, event) => saved++);
        harness.service.subscribe(refreshDocument, ['/volume'], (event) => notified++,
            principal: Principal.demo());

        final expected = await harness.prime();
        final result = await harness.service.applyOperations(
          refreshDocument,
          const [raiseVolume],
          expected: expected,
          principal: Principal.demo(),
        );

        expect(result.stored, isFalse, reason: 'landed: $landed');
        expect(applied, 0, reason: 'landed: $landed — nothing was applied');
        expect(saved, 0, reason: 'landed: $landed — no post-commit observer ran');
        expect(notified, 0, reason: 'landed: $landed — no subscriber was notified');
        expect(store.count(ScriptedCall.compareAndSwap), 1, reason: 'landed: $landed');
      }
    });
  });

  // ------------------------------------------------ recheck: external commit --
  group('the under-lock recheck finds an external commit', () {
    test('the refusal detail carries the ACTUAL stored revision and the '
        'following load returns the external content', () async {
      // ANTI-VACUITY. Without the adoption the same run answered
      // `result.revision` = `probe:pre` — i.e. the result reported as the
      // document's current revision the very token its own
      // detail line had just declared stale — and the following
      // `load`, a pure cache hit, returned `{ volume: 3, ... }` again. The
      // external bytes were invisible to the caller until it thought to call
      // `reread`.
      final store = ScriptedStorage(reads: [
        present(kValidDocument, revision: kPreToken), // the prime read
        present(kExternalDocument, revision: kExternalToken), // the recheck read
      ]);
      final harness = _RefreshHarness(store);
      final expected = await harness.prime();

      final result = await harness.service.applyOperations(
        refreshDocument,
        const [raiseVolume],
        expected: expected,
        principal: Principal.demo(),
      );

      expect(result.rejected, isTrue);
      expect(result.stored, isFalse);
      expect(result.failure!.code, AisetErrorCode.revisionConflict);
      expect(result.failure!.detail, 'stored=$kExternalToken client=$kPreToken',
          reason: 'the refusal names the revision the source actually holds');
      expect(result.revision, kExternalToken,
          reason: 'and the result agrees with its own detail instead of '
              'reporting the stale client token as the current revision');
      expect(harness.event('revision_conflict_on_commit'), [
        {'document': refreshDocument, 'client': kPreToken, 'stored': kExternalToken},
      ]);
      expect(store.count(ScriptedCall.compareAndSwap), 0,
          reason: 'a conflict is refused BEFORE the conditional write: the external '
              'commit is never overwritten');

      final readsBefore = store.count(ScriptedCall.read);
      final snapshot = await harness.service.load(refreshDocument, principal: Principal.demo());
      expect(store.count(ScriptedCall.read), readsBefore,
          reason: 'the load is a cache HIT — so the external content it answers '
              'with IS the adopted state, not a second read hiding a stale cache');
      expect(snapshot.sourceText, kExternalDocument);
      expect(snapshot.sourceRevision, kExternalToken);
      expect(await volumeOf(harness.service), 5);
    });

    test('an external commit that PARSES but fails validation is adopted as '
        'the invalid-on-disk state: the refusal reports its revision and the '
        'following load serves it', () async {
      // The adoption is a real re-read of a REAL stored
      // document, and a descriptor-invalid one is a normal state of
      // it (`SPEC.md` amendment 11 keeps "present but invalid" its own
      // class). ANTI-VACUITY: without the adoption the
      // refusal carried the stale `probe:pre` as the document's
      // current revision — contradicting its own detail — and the
      // following `load` (a cache hit) answered `volume: 3`, the
      // pre-external content, until the caller happened to call
      // `reread`.
      final invalid = '{ volume: "loud" }'; // parses, fails the descriptor
      final store = ScriptedStorage(reads: [
        present(kValidDocument, revision: kPreToken), // the prime read
        present(invalid, revision: 'probe:broken'), // the recheck read
      ]);
      final harness = _RefreshHarness(store);
      final expected = await harness.prime();

      final result = await harness.service.applyOperations(
        refreshDocument,
        const [raiseVolume],
        expected: expected,
        principal: Principal.demo(),
      );

      expect(result.failure!.code, AisetErrorCode.revisionConflict);
      expect(result.revision, 'probe:broken',
          reason: 'the state WAS established — as an invalid document — and '
              'that is what the refusal reports');
      expect(result.failure!.detail, 'stored=probe:broken client=$kPreToken');
      expect(harness.event('invalid_document'), [
        {'document': refreshDocument, 'reason': isNotEmpty},
      ], reason: 'adopting an invalid source audits it exactly as a plain '
          'load of that source would');

      final readsBefore = store.count(ScriptedCall.read);
      final snapshot = await harness.service.load(refreshDocument, principal: Principal.demo());
      expect(store.count(ScriptedCall.read), readsBefore,
          reason: 'cache hit: the adopted invalid state is what the load serves');
      expect(snapshot.invalidOnDisk, isTrue,
          reason: 'the external bytes are present-but-invalid, never absent');
      expect(snapshot.loadedFrom, 'invalid');
      expect(snapshot.sourceRevision, 'probe:broken');
      expect(snapshot.sourceText, invalid);
    });

    test('external bytes this engine cannot PARSE still refuse with a '
        'result, and invalidate the cache instead of throwing or '
        're-asserting', () async {
      // ANTI-VACUITY, the best-effort half of the same hunk. Executed
      // against the pre-fix code (the adoption hunk removed):
      // the refusal carried `revision: probe:pre` and the following
      // `load` was a CACHE HIT (zero reads) answering the pre-external
      // `volume: 3` — the stale serve the adoption exists to
      // prevent. The `try` around the adoption is what keeps a
      // broken external source from turning this RESULT path into a raw
      // parser throw out of `applyOperations`; the version WITHOUT
      // that guard is a design alternative reasoned about here, not
      // an executed probe.
      final unparseable = '{ volume: }';
      final store = ScriptedStorage(reads: [
        present(kValidDocument, revision: kPreToken), // the prime read
        present(unparseable, revision: 'probe:garbage'), // the recheck read
      ]);
      final harness = _RefreshHarness(store);
      final expected = await harness.prime();

      final result = await harness.service.applyOperations(
        refreshDocument,
        const [raiseVolume],
        expected: expected,
        principal: Principal.demo(),
      );

      expect(result.failure!.code, AisetErrorCode.revisionConflict,
          reason: 'the conflict stays a RESULT — a refusal is never a throw');
      expect(result.rejected, isTrue);
      expect(result.stored, isFalse);
      expect(result.failure!.detail, 'stored=probe:garbage client=$kPreToken');
      expect(result.revision, '',
          reason: 'no revision is claimed for a state this engine could not '
              'establish: the cache was invalidated, not re-asserted');
      expect(harness.event('rejected'), hasLength(1), reason: 'the refusal path completed');

      final readsBefore = store.count(ScriptedCall.read);
      await expectLater(
        harness.service.load(refreshDocument, principal: Principal.demo()),
        throwsA(isA<Json5ParseException>()),
        reason: 'the load re-asked the store, and the store still holds '
            'bytes no snapshot can be built from — the parser\'s own words, '
            'the same contract a plain load of those bytes has',
      );
      expect(store.count(ScriptedCall.read) - readsBefore, 1,
          reason: 'exactly one fresh read — the pre-write snapshot was NOT left '
              'in the cache');
    });
  });

  // ------------------------------------------------------- the failed refresh --
  group('the uncertain-commit re-read fails: the state is invalidated, not '
      're-asserted, and nothing claims success', () {
    test('the refresh read throws STORAGE_ERROR: no revision is reported, the '
        'refusal says the re-read failed, and the next load re-fetches and '
        'succeeds once the store recovers', () async {
      // ANTI-VACUITY. What the pre-fix code EXECUTED on this scenario
      // (the re-read hunk reverted, run captured): it kept the PRE-WRITE
      // cache, so the refusal carried `revision: probe:pre` — a
      // revision the caller must treat as live while the
      // adapter says it may not be — and the next `load` answered `volume: 3`
      // with ZERO reads. The other false answer this shape forbids,
      // a version that ADOPTED THE CANDIDATE as if the write had committed
      // (`stored: true`, the candidate digest, `applied`), is a design
      // alternative reasoned about here, not an executed probe; the
      // `revision`/`stored`/`applicationState` pins reject it too. What
      // is pinned instead is the third answer: NO revision at all, an explicit
      // "invalidated, not re-asserted" in the refusal, and one fresh read on
      // the next `load`.
      final unavailable = AisetFailure(AisetErrorCode.storageError, 'the refresh read is down');
      final store = ScriptedStorage(
        reads: [
          present(kValidDocument, revision: kPreToken), // the prime read
          present(kValidDocument, revision: kPreToken), // the under-lock recheck
          unavailable, // the re-read: FAILS
          present(kLandedDocument, revision: kLandedToken), // the store recovered
        ],
        writeResult: uncertainWrite('the bytes landed; the response was lost'),
      );
      final harness = _RefreshHarness(store);
      final expected = await harness.prime();

      final result = await harness.service.applyOperations(
        refreshDocument,
        const [raiseVolume],
        expected: expected,
        principal: Principal.demo(),
      );

      expect(result.stored, isFalse);
      expect(result.failure!.code, AisetErrorCode.storageError);
      expect(result.revision, '',
          reason: 'the stored revision was NOT established, so none is reported — '
              'not even the pre-write token, which the adapter cannot vouch for');
      expect(result.activeRevision, '');
      expect(result.applicationState, isNull);
      expect(result.changedPaths, isEmpty);
      expect(result.valid, isFalse);
      expect(result.candidateText, kLandedDocument,
          reason: 'the candidate is still reported for the caller\'s '
              'recovery, and it is NOT mistaken for the stored state');
      expect(
          result.failure!.detail,
          allOf(
            contains('the bytes landed; the response was lost'),
            contains('the re-read failed (${AisetErrorCode.storageError})'),
            contains('the state is invalidated, not re-asserted'),
            isNot(contains('re-read established')),
          ),
          reason: 'the refusal names the failure by its stable code and says the '
              'revision was not established');
      expect(harness.event('commit_uncertain'), [
        {
          'document': refreshDocument,
          'stored': kPreToken,
          're_read': AisetErrorCode.storageError,
        },
      ], reason: 'the audit falls back to the last revision known to have been '
          'stored BEFORE the refused write and marks the re-read failed: it makes '
          'no claim about the present');
      expect(store.count(ScriptedCall.compareAndSwap), 1, reason: 'never repeated');

      // The invalidation is the observable half: the store has
      // recovered, so the next `load` re-fetches and succeeds. A stale
      // cache would answer here WITHOUT reading (delta 0) and with
      // `volume: 3`.
      final readsBefore = store.count(ScriptedCall.read);
      final snapshot = await harness.service.load(refreshDocument, principal: Principal.demo());
      expect(store.count(ScriptedCall.read) - readsBefore, 1,
          reason: 'exactly one fresh read — the failed re-read left NO cached state');
      expect(snapshot.sourceText, kLandedDocument);
      expect(snapshot.sourceRevision, kLandedToken);
      expect(snapshot.loadedFrom, 'scripted');
      expect(snapshot.invalidOnDisk, isFalse);
      expect(await volumeOf(harness.service), 9,
          reason: 'the uncertainty is resolved by reading, not by assuming either side');
    });

    test('the refresh read answers uninterpretable bytes: same invalidation, the '
        'failure labelled by its class and never by a value', () async {
      // The second shape of the same branch: the read SUCCEEDS at the port
      // level and the state builder refuses the bytes. What the
      // pre-fix code EXECUTED (re-read hunk reverted): the
      // stale PRE-WRITE cache survived, so `revision` was `probe:pre`
      // and the next `load` was served from it with ZERO
      // reads. The purpose of the `try`/`_states.remove` guard this
      // case pins — the parser exception escaping `applyOperations`
      // as a throw, or the uninterpretable view being
      // adopted — is reasoned about here, not separately executed.
      final store = ScriptedStorage(
        reads: [
          present(kValidDocument, revision: kPreToken), // the prime read
          present(kValidDocument, revision: kPreToken), // the under-lock recheck
          present('{ volume: }', revision: 'probe:garbage'), // the re-read: unparseable
        ],
        writeResult: uncertainWrite('the bytes landed; the response was lost'),
      );
      final harness = _RefreshHarness(store);
      final expected = await harness.prime();

      final result = await harness.service.applyOperations(
        refreshDocument,
        const [raiseVolume],
        expected: expected,
        principal: Principal.demo(),
      );

      expect(result.stored, isFalse);
      expect(result.failure!.code, AisetErrorCode.storageError);
      expect(result.revision, '');
      expect(
          result.failure!.detail,
          allOf(
            contains('the re-read failed (Json5ParseException)'),
            contains('the state is invalidated, not re-asserted'),
            isNot(contains('probe:garbage')),
          ),
          reason: 'the label names the CLASS of the error and no value or token '
              '(`SPEC.md` amendment 26)');
      expect(harness.event('commit_uncertain'), [
        {
          'document': refreshDocument,
          'stored': kPreToken,
          're_read': 'Json5ParseException',
        },
      ]);
      expect(store.count(ScriptedCall.compareAndSwap), 1);

      // The cache is gone, so the next `load` asks the store again — and the
      // store still answers with the broken bytes, so the parser exception
      // surfacing FROM THE LOAD is itself the proof that nothing was
      // served from a cache.
      final readsBefore = store.count(ScriptedCall.read);
      await expectLater(
        harness.service.load(refreshDocument, principal: Principal.demo()),
        throwsA(isA<Json5ParseException>()),
      );
      expect(store.count(ScriptedCall.read) - readsBefore, 1,
          reason: 'the load RE-FETCHED: the uninterpretable refresh answer left the '
              'cache invalidated, not re-asserted');
    });
  });
}
