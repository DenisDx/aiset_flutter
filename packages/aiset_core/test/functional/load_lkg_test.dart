/// Stage-4 slice 4e-core-lkg: the explicit read-only LKG view
/// `AisetService.loadLkg` (`SPEC.md` amendments 11 and 14; LKG-01;
/// the `settings_load_lkg` half of T-64).
///
/// What is pinned here is the primitive and nothing else:
///
/// * **The five outcome classes stay distinct** (amendment 11):
///   `recovered` / `absent` / `unavailable` / `allBackupsInvalid` /
///   `storageError`. `absent` (the chain has no slots) is not
///   `allBackupsInvalid` (slots exist, none passes), and
///   `unavailable` (no capability or no wired seam) is never an
///   empty success — a missing capability is reported missing, not
///   imitated.
/// * **Read-only (LKG-01).** No answer — not even `recovered` — commits,
///   creates, or adopts a service state: the current source reads back
///   byte-identical afterwards and the scripted storage's write log
///   stays empty.
/// * **The permission is enforced** (T-64 closure): a principal
///   without `settings_load_lkg` gets the `FORBIDDEN` value before the
///   capability or the seam is consulted. The unknown-document
///   `NOT_FOUND` keeps its caller-error precedence before the permission
///   check, as every other read surface does.
/// * **No source bytes leak through the answer surface**: `toString()`
///   carries the variant label and the revision token only.
///
/// Hermetic: scripted storage only, no fixture file, no baseline,
/// no `AISET_PYTHON_BASELINE`.
library;

import 'package:aiset_core/aiset_core.dart';
import 'package:test/test.dart';

import '../test_utils/scripted_storage.dart';

/// The document id every case registers under.
const String doc = 'cfg';

/// The two-field descriptor the scenarios validate against (the shape of
/// `test_utils/bootstrap_fixtures.dart`'s descriptor, kept local so this
/// file reads standalone).
const String lkgDescriptor =
    '{ descriptor_version: "1.0", root: { type: "object", children: {'
    ' volume: { type: "int" }, voice: { type: "string" } } } }';

/// The document the adapter currently stores.
const String currentDoc = '{ volume: 3, voice: "amy" }';

/// A copy the descriptor accepts: the seam's valid answer.
const String validLkgDoc = '{ volume: 1, voice: "bo" }';

/// A copy that PARSES and the descriptor REJECTS: a candidate that fails
/// validity is `allBackupsInvalid`, never a recovery.
const String invalidLkgDoc = '{ volume: "loud", voice: "bo" }';

/// An adapter that promises a fallback chain: the capability flag is what
/// unlocks the seam at all (amendment 11).
const AisetStorageCapabilities lkgCaps = AisetStorageCapabilities(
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

/// The fully-permitted demo principal; it holds `settings_load_lkg` as part
/// of [AisetPermission.all].
Principal get actor => Principal.demo();

/// The service under test: [storage] registered under [doc], with the LKG
/// seam attached to the registration when [seam] is given.
AisetService harness({
  required AisetStorage storage,
  AisetLastKnownGoodLoader? seam,
}) =>
    AisetService()
      ..register(AisetDocumentRegistration(
        documentId: doc,
        storage: storage,
        descriptorSource: lkgDescriptor,
        lastKnownGood: seam,
      ));

/// A seam that answers [body], counting the calls — the anti-vacuity
/// witness for the "never called" assertions.
({AisetLastKnownGoodLoader loader, int Function() calls}) countingSeam(
    Future<AisetStoredDocument> Function() body) {
  var calls = 0;
  return (
    loader: () async {
      calls++;
      return body();
    },
    calls: () => calls,
  );
}

void main() {
  group('recovered: a validated fallback copy is presented, nothing '
      'installed', () {
    test('valid seam bytes pass this descriptor → recovered snapshot',
        () async {
      final storage =
          ScriptedStorage(capabilities: lkgCaps, reads: [present(currentDoc)]);
      final seam = countingSeam(() async => const AisetStoredDocument(
          sourceText: validLkgDoc, revision: 'sha256:lkg-token', loadedFrom: 'lkg'));
      final service = harness(storage: storage, seam: seam.loader);

      final result = await service.loadLkg(doc, principal: actor);

      expect(result.outcome, AisetLoadLkgOutcome.recovered);
      expect(result.isRecovered, isTrue);
      expect(result.lkgRevision, 'sha256:lkg-token');
      expect(result.snapshot, isNotNull);
      expect(result.snapshot!.sourceText, validLkgDoc);
      expect(result.snapshot!.loadedFrom, 'lkg');
      expect(result.snapshot!.invalidOnDisk, isFalse);
      expect(seam.calls(), 1);
    });

    test('a bootstrapped session exposes the host-wired seam to the '
        'explicit loadLkg view', () async {
      // The mirror from `AisetBootstrap.lastKnownGood` onto the
      // registration it constructs (bootstrap/run.dart): the
      // bootstrap's automatic fallback and this explicit view are
      // SEPARATE calls on the SAME host seam (amendment 11).
      final storage =
          ScriptedStorage(capabilities: lkgCaps, reads: [present(currentDoc)]);
      final seam = countingSeam(() async =>
          const AisetStoredDocument(sourceText: validLkgDoc, revision: 'sha256:lkg'));
      final result = await AisetBootstrap(
        source: AisetBootstrapSourceMemory(storage),
        documentId: doc,
        principal: actor,
        descriptorSource: lkgDescriptor,
        lastKnownGood: seam.loader,
      ).run();
      expect(result.outcome, AisetBootstrapOutcome.loaded);
      expect(seam.calls(), 0,
          reason: 'a valid current source never consults the seam');

      final view =
          await result.session!.service.loadLkg(doc, principal: actor);

      expect(view.outcome, AisetLoadLkgOutcome.recovered);
      expect(seam.calls(), 1);
    });

    test('LKG-01: the recovered view leaves the authoritative source and '
        'the service state untouched', () async {
      final storage =
          ScriptedStorage(capabilities: lkgCaps, reads: [present(currentDoc)]);
      final service = harness(
          storage: storage,
          seam: () async =>
              const AisetStoredDocument(sourceText: validLkgDoc, revision: 'sha256:lkg'));

      // Prime the cached state through the normal load first.
      final before = await service.load(doc, principal: actor);
      await service.loadLkg(doc, principal: actor);

      final stored = await storage.read();
      expect(stored.sourceText, currentDoc,
          reason: 'the fallback is reported, NEVER written over the '
              'current source (amendment 11)');
      final after = await service.load(doc, principal: actor);
      expect(after.sourceText, currentDoc);
      expect(after.sourceRevision, before.sourceRevision,
          reason: 'no commit means no new revision pair');
      expect(storage.count(ScriptedCall.compareAndSwap), 0);
      expect(storage.count(ScriptedCall.createIfAbsent), 0);
      expect(storage.writeTexts, isEmpty);
    });
  });

  group('absent vs allBackupsInvalid: two distinct answers, pinned '
      'apart', () {
    test('seam answers NOT_FOUND → absent, and NOT allBackupsInvalid',
        () async {
      // The honest mapping (see the method's doc): NOT_FOUND is the
      // port's established confirmed-absence signal, and the adapter's
      // own NO_VALID_BACKUP is kept for "slots exist but none is valid"
      // even though the io chain walks empty to the same code —
      // folding the two would erase the distinction amendment 11 asks for.
      final storage =
          ScriptedStorage(capabilities: lkgCaps, reads: [present(currentDoc)]);
      final service = harness(
          storage: storage,
          seam: () => throw AisetFailure(
              AisetErrorCode.notFound, 'the chain holds no slots yet'));

      final result = await service.loadLkg(doc, principal: actor);

      expect(result.outcome, AisetLoadLkgOutcome.absent);
      expect(result.isRecovered, isFalse);
      expect(result.failure, isNull);
      expect(result.detail, isNotEmpty);
      final stored = await storage.read();
      expect(stored.sourceText, currentDoc, reason: 'a read never writes');
      expect(storage.count(ScriptedCall.compareAndSwap), 0);
    });

    test('seam answers NO_VALID_BACKUP → allBackupsInvalid, and NOT '
        'absent', () async {
      final storage =
          ScriptedStorage(capabilities: lkgCaps, reads: [present(currentDoc)]);
      final service = harness(
          storage: storage,
          seam: () =>
              throw AisetFailure(AisetErrorCode.noValidBackup, 'every slot invalid'));

      final result = await service.loadLkg(doc, principal: actor);

      expect(result.outcome, AisetLoadLkgOutcome.allBackupsInvalid);
      expect(result.failure?.code, AisetErrorCode.noValidBackup);
      expect(storage.count(ScriptedCall.compareAndSwap), 0);
    });

    test('a candidate that does not even parse → allBackupsInvalid, '
        'current source stands', () async {
      final storage =
          ScriptedStorage(capabilities: lkgCaps, reads: [present(currentDoc)]);
      final service = harness(
          storage: storage,
          seam: () async =>
              const AisetStoredDocument(sourceText: '{{{ broken', revision: 'r'));

      final result = await service.loadLkg(doc, principal: actor);

      expect(result.outcome, AisetLoadLkgOutcome.allBackupsInvalid);
      expect(result.failure?.code, AisetErrorCode.noValidBackup);
      expect(result.snapshot, isNull);
      final stored = await storage.read();
      expect(stored.sourceText, currentDoc);
    });

    test('a candidate that parses but this descriptor rejects → '
        'allBackupsInvalid with the issue named, never a snapshot',
        () async {
      final storage =
          ScriptedStorage(capabilities: lkgCaps, reads: [present(currentDoc)]);
      final service = harness(
          storage: storage,
          seam: () async =>
              const AisetStoredDocument(sourceText: invalidLkgDoc, revision: 'r'));

      final result = await service.loadLkg(doc, principal: actor);

      expect(result.outcome, AisetLoadLkgOutcome.allBackupsInvalid);
      expect(result.failure?.code, AisetErrorCode.noValidBackup);
      expect(result.failure?.message, contains('/volume'),
          reason: 'the candidate\'s first blocking issue is reported by '
              'rule and pointer, never by value');
      expect(result.failure?.message, isNot(contains('loud')));
      expect(storage.count(ScriptedCall.compareAndSwap), 0);
    });
  });

  group('unavailable: a missing capability is reported missing, never '
      'imitated', () {
    test('adapter declares loadLkg=false → unavailable and the seam is '
        'NEVER called', () async {
      // The key anti-vacuity case: the call would "succeed" just as
      // well by ignoring the flag, and amendment 11 forbids exactly
      // that — "a remote or host backend without backup gets no LKG
      // promise".
      final storage = ScriptedStorage(
          capabilities: kScriptedMemoryCaps, reads: [present(currentDoc)]);
      expect(kScriptedMemoryCaps.loadLkg, isFalse);
      final seam = countingSeam(() async =>
          const AisetStoredDocument(sourceText: validLkgDoc, revision: 'r'));
      final service = harness(storage: storage, seam: seam.loader);

      final result = await service.loadLkg(doc, principal: actor);

      expect(result.outcome, AisetLoadLkgOutcome.unavailable);
      expect(result.isRecovered, isFalse,
          reason: 'never an empty success over a backend that promises '
              'no chain');
      expect(result.detail, 'the adapter declared no `load_lkg` capability');
      expect(seam.calls(), 0);
      expect(storage.count(ScriptedCall.compareAndSwap), 0);
    });

    test('capable adapter but registration wires no seam → unavailable, '
        'different detail', () async {
      final storage =
          ScriptedStorage(capabilities: lkgCaps, reads: [present(currentDoc)]);
      final service = harness(storage: storage);

      final result = await service.loadLkg(doc, principal: actor);

      expect(result.outcome, AisetLoadLkgOutcome.unavailable);
      expect(result.detail, 'the host wired no LKG loader for this document');
      expect(storage.count(ScriptedCall.compareAndSwap), 0);
    });
  });

  group('the permission and caller-error gates fire before anything '
      'else', () {
    test('principal without settings_load_lkg → FORBIDDEN value, seam '
        'not consulted', () async {
      // T-64 closure: `settings_load_lkg` was declared unenforced; this
      // surface binds it. The answer must be the FORBIDDEN refusal, not
      // a downgrade to `unavailable` — the gate fires BEFORE the seam.
      final storage =
          ScriptedStorage(capabilities: lkgCaps, reads: [present(currentDoc)]);
      final seam = countingSeam(() async =>
          const AisetStoredDocument(sourceText: validLkgDoc, revision: 'r'));
      final service = harness(storage: storage, seam: seam.loader);
      final noLkg = actor.withoutPermissions([AisetPermission.loadLkg]);
      expect(noLkg.has(AisetPermission.loadLkg), isFalse);

      await expectLater(
          service.loadLkg(doc, principal: noLkg),
          throwsA(isA<AisetFailure>()
              .having((f) => f.code, 'code', AisetErrorCode.forbidden)));
      expect(seam.calls(), 0,
          reason: 'a refused call must not touch the fallback at all');
      expect(storage.count(ScriptedCall.compareAndSwap), 0);
    });

    test('an unregistered id is the NOT_FOUND caller error even before '
        'the permission check', () async {
      // The same precedence every read surface keeps (as
      // exportDocument does): NOT_FOUND before FORBIDDEN.
      final service = AisetService();
      await expectLater(
          service.loadLkg('nope', principal: Principal.none('anon')),
          throwsA(isA<AisetFailure>()
              .having((f) => f.code, 'code', AisetErrorCode.notFound)));
    });
  });

  group('storageError: a fallback that could not be consulted is '
      'never a recovery', () {
    test('seam throws STORAGE_ERROR → storageError result, no commit and '
        'no new revision pair', () async {
      final storage =
          ScriptedStorage(capabilities: lkgCaps, reads: [present(currentDoc)]);
      final service = harness(
          storage: storage,
          seam: () =>
              throw AisetFailure(AisetErrorCode.storageError, 'the disk is gone'));

      final before = await storage.read();
      final result = await service.loadLkg(doc, principal: actor);

      expect(result.outcome, AisetLoadLkgOutcome.storageError);
      expect(result.failure?.code, AisetErrorCode.storageError);
      expect(result.isRecovered, isFalse);
      expect(result.snapshot, isNull);
      final stored = await storage.read();
      expect(stored.revision, before.revision);
      expect(stored.sourceText, currentDoc);
      expect(storage.count(ScriptedCall.compareAndSwap), 0);
      expect(storage.count(ScriptedCall.createIfAbsent), 0);
      expect(storage.writeTexts, isEmpty);
    });

    test('a failure outside the seam contract (not an AisetFailure) → '
        'storageError, never permission to treat the document as '
        'recovered', () async {
      final storage =
          ScriptedStorage(capabilities: lkgCaps, reads: [present(currentDoc)]);
      final service =
          harness(storage: storage, seam: () => throw StateError('the chain itself crashed'));

      final result = await service.loadLkg(doc, principal: actor);

      expect(result.outcome, AisetLoadLkgOutcome.storageError);
      expect(result.failure?.code, AisetErrorCode.storageError);
      expect(storage.count(ScriptedCall.compareAndSwap), 0);
    });

    test('a seam that answers FORBIDDEN is a storageError, never a '
        'recovered snapshot — a forbidden answer is not a backup',
        () async {
      final storage =
          ScriptedStorage(capabilities: lkgCaps, reads: [present(currentDoc)]);
      final service = harness(
          storage: storage,
          seam: () => throw AisetFailure(
              AisetErrorCode.forbidden, 'the owner refused the chain read'));

      final result = await service.loadLkg(doc, principal: actor);

      expect(result.outcome, AisetLoadLkgOutcome.storageError);
      expect(result.failure?.code, AisetErrorCode.forbidden);
      expect(result.snapshot, isNull);
    });
  });

  group('the answer surface leaks no source bytes', () {
    test('toString and toMap of every outcome carry labels, the '
        'revision token and the stable code — never source text',
        () async {
      // Distinctive markers, not prefixes of each other, so a
      // containment failure names the exact leak.
      const currentMarker = 'CurMarkerText42';
      const lkgMarker = 'LkgMarkerText77';
      final storage = ScriptedStorage(capabilities: lkgCaps, reads: [
        present('{ volume: 3, voice: "$currentMarker" }')
      ]);
      final service = harness(
          storage: storage,
          seam: () async => const AisetStoredDocument(
              sourceText: '{ volume: 4, voice: "$lkgMarker" }',
              revision: 'sha256:lkg-token'));

      final recovered = await service.loadLkg(doc, principal: actor);
      expect(recovered.outcome, AisetLoadLkgOutcome.recovered);
      const samples = <AisetLoadLkgResult>[
        AisetLoadLkgResult.absent(detail: 'x'),
        AisetLoadLkgResult.unavailable(detail: 'y'),
      ];
      for (final result in [recovered, ...samples]) {
        final text = result.toString();
        expect(text, isNot(contains(currentMarker)),
            reason: 'toString must not echo the current source');
        expect(text, isNot(contains(lkgMarker)),
            reason: 'toString must not echo the recovered source');
        expect(text, isNot(contains('voice')));
        expect(text, isNot(contains('volume')));
        expect(result.toMap().values.whereType<String>().join(),
            isNot(contains(lkgMarker)));
      }
      // The token itself is hash-shaped and stays; the variant
      // label is present.
      expect(recovered.toString(), contains('recovered'));
      expect(recovered.toString(), contains('sha256:lkg-token'));
    });

    test('the recovered snapshot for a no-readSecret principal is the '
        'authorized projection, like load', () async {
      // SEC-01 "on every surface" (the bootstrap's finding R2-03 rule):
      // the fallback bytes are document data and a declared secret
      // must not reach a principal through the recovery path that
      // `load` redacts it from. The validity decision still ran on the
      // FULL candidate; only what this call returns is projected.
      const secretMarker = 'LkgSecretValue9';
      final storage =
          ScriptedStorage(capabilities: lkgCaps, reads: [present(currentDoc)]);
      final service = AisetService()
        ..register(AisetDocumentRegistration(
          documentId: doc,
          storage: storage,
          descriptorSource:
              '{ descriptor_version: "1.0", root: { type: "object", children: {'
              ' volume: { type: "int" },'
              ' voice: { type: "string", secret: true } } } }',
          lastKnownGood: () async => const AisetStoredDocument(
              sourceText: '{ volume: 1, voice: "LkgSecretValue9" }',
              revision: 'sha256:lkg'),
        ));
      final noSecrets = actor.withoutPermissions([AisetPermission.readSecret]);

      final result = await service.loadLkg(doc, principal: noSecrets);

      expect(result.outcome, AisetLoadLkgOutcome.recovered,
          reason: 'a redactable secret does not change the outcome class');
      final snapshot = result.snapshot!;
      expect(() => snapshot.sourceText, throwsA(isA<AisetFailure>()),
          reason: 'raw source withheld, exactly as load withholds it');
      expect(isMissing(snapshot.effectiveAtPointer('/voice')), isTrue,
          reason: 'the projected tree drops the secret subtree: absent, '
              'never the value');
      expect(
          result.toString(),
          isNot(contains(secretMarker)),
          reason: 'the answer surface itself never echoes source bytes');
    });
  });

  group('result ergonomics', () {
    test('the outcome labels are wire-stable and the base getters answer '
        'for every class', () async {
      final samples = <(AisetLoadLkgResult, AisetLoadLkgOutcome)>[
        (const AisetLoadLkgResult.absent(detail: 'a'), AisetLoadLkgOutcome.absent),
        (
          const AisetLoadLkgResult.unavailable(detail: 'u'),
          AisetLoadLkgOutcome.unavailable
        ),
        (
          AisetLoadLkgResult.allBackupsInvalid(),
          AisetLoadLkgOutcome.allBackupsInvalid
        ),
        (
          AisetLoadLkgResult.storageError(
              failure: AisetFailure(AisetErrorCode.storageError, 's')),
          AisetLoadLkgOutcome.storageError
        ),
      ];
      for (final (result, expected) in samples) {
        expect(result.outcome, expected);
        expect(result.isRecovered, isFalse);
        expect(result.snapshot, isNull);
        expect(result.lkgRevision, isNull);
      }
      expect(AisetLoadLkgOutcome.values.map((o) => o.label).toSet(), {
        'recovered',
        'absent',
        'unavailable',
        'all_backups_invalid',
        'storage_error',
      });
      expect(AisetLoadLkgOutcome.tryParse('all_backups_invalid'),
          AisetLoadLkgOutcome.allBackupsInvalid);
      expect(AisetLoadLkgOutcome.tryParse('nope'), isNull);
      // allBackupsInvalid with no failure is a legal value.
      expect(samples[2].$1.failure, isNull);
    });
  });
}
