/// Stage-4 slice 4e-core-views: the named validation surface
/// `AisetService.validateOperations` (`SPEC.md` amendment 14's mandatory
/// operations list).
///
/// The method is `applyOperations(..., dryRun: true)` under the
/// amendment's name, and everything pinned here follows from that one
/// fact:
///
/// * **It goes through the pipeline.** A batch the descriptor rejects
///   comes back as a REPORTED invalid batch — issues plus the would-be
///   candidate text, not a refusal — which is `applyOperations`' dry-run
///   contract (`SPEC.md` amendment 8) and rules out a second validation
///   engine bolted onto the named surface.
/// * **The gate is `settings_validate`, not `settings_write`** — the
///   permission `applyOperations` already picks for a dry run. A
///   validate-only principal gets an answer; a principal without it gets
///   the `FORBIDDEN` result value, with a detail that names no pointer
///   and no configured value.
/// * **Read-only.** `stored` is false, no commit is attempted, and
///   the document's whole loadable state — revisions, the three
///   trees, raw source bytes — reads back identical, including after a
///   batch that would have written.
/// * **Equivalence by result.** On the same input the named surface and
///   `applyOperations(..., dryRun: true)` agree field for field, so the
///   alias cannot drift from the path it delegates to.
///
/// Hermetic: memory storage, no fixture file, no baseline, no
/// `AISET_PYTHON_BASELINE`.
library;

import 'dart:convert';

import 'package:aiset_core/aiset_core.dart';
import 'package:test/test.dart';

/// The document id every case registers under.
const String doc = 'cfg';

/// A descriptor with two bounded fields: each supplies a distinct,
/// deterministic blocking rule (`maximum`, `max_length`) for the
/// invalid-batch cases.
const String viewDescriptor = '''
{ descriptor_version: "1.0", root: { type: "object", children: {
    port:  { type: "int",    minimum: 1, maximum: 1024, apply: "live" },
    name:  { type: "string", max_length: 4, apply: "live" },
    level: { type: "int",    required: true, apply: "live" } } } }
''';

/// The stored document the cases validate against.
const String initialSource = '{ port: 80, name: "amy", level: 1 }';

/// The fully-permitted local-demo principal.
Principal get actor => Principal.demo();

/// May validate and read the effective view, may
/// NOT write — the AI-agent permission shape of `SPEC.md` amendment 14.
Principal get validatorOnly =>
    Principal('validator', {AisetPermission.readEffective, AisetPermission.validate});

/// May read the effective view only: neither validates nor writes.
Principal get readOnly => Principal('reader', {AisetPermission.readEffective});

/// The service under test: a fresh memory store holding [initialSource],
/// registered under [doc].
AisetService service() => AisetService()
  ..register(AisetDocumentRegistration(
    documentId: doc,
    storage: AisetMemoryStorage(initialText: initialSource),
    descriptorSource: viewDescriptor,
  ));

/// The current revision pair of [doc] for [principal].
Future<RevisionPair> pair(AisetService s, {Principal? principal}) =>
    s.revisionPair(doc, principal: principal ?? actor);

/// A batch the descriptor accepts.
List<AisetOperation> validBatch() => [
      AisetOperation(kind: AisetOperationKind.set, path: '/port', valueText: '443'),
      AisetOperation(kind: AisetOperationKind.set, path: '/name', valueText: '"bo"'),
    ];

/// A batch that applies cleanly and is then REJECTED on two pointers.
List<AisetOperation> invalidBatch() => [
      AisetOperation(kind: AisetOperationKind.set, path: '/port', valueText: '99999'),
      AisetOperation(kind: AisetOperationKind.set, path: '/name', valueText: '"astronomical"'),
    ];

/// The user-observable fields of a write result, as a comparable map.
///
/// `AisetWriteResult` has no value equality, so equivalence between two
/// results is asserted field-wise; issues and the failure are compared in
/// their serialized form so a difference in message or pointer shows up.
Map<String, Object?> observable(AisetWriteResult r) => {
      'document': r.document,
      'stored': r.stored,
      'revision': r.revision,
      'descriptorRevision': r.descriptorRevision,
      'activeRevision': r.activeRevision,
      'applicationState': r.applicationState,
      'changedPaths': r.changedPaths,
      'valid': r.valid,
      'rejected': r.rejected,
      'candidateText': r.candidateText,
      'commit': r.commit,
      'layerRevision': r.layerRevision,
      'resolverRevision': r.resolverRevision,
      'registryRevision': r.registryRevision,
      'issues': [for (final issue in r.issues) issue.toMap()],
      'failure': r.failure?.toEnvelope(),
    };

/// Every part of a load answer that a validate call could disturb:
/// the revisions, the three views, and the raw source bytes.
Map<String, Object?> stateSignature(AisetSnapshot s) => {
      'sourceRevision': s.sourceRevision,
      'descriptorRevision': s.descriptorRevision,
      'activeRevision': s.activeRevision,
      'layersRevision': s.layersRevision,
      'resolverRevision': s.resolverRevision,
      'registryRevision': s.registryRevision,
      'loadedFrom': s.loadedFrom,
      'invalidOnDisk': s.invalidOnDisk,
      'sourceText': s.sourceText,
      'storedTree': jsonEncode(s.storedTree),
      'effectiveTree': jsonEncode(s.effectiveTree),
      'activeTree': jsonEncode(s.activeTree),
    };

void main() {
  group('the named surface validates without writing', () {
    test('valid batch → valid, no issues, nothing stored, no commit', () async {
      final s = service();
      final result = await s
          .validateOperations(doc, validBatch(), expected: await pair(s), principal: actor);

      expect(result.failure, isNull, reason: '${result.failure}');
      expect(result.valid, isTrue);
      expect(result.rejected, isFalse);
      expect(result.issues, isEmpty);
      // ANTI-VACUITY: the batch really was applied to the
      // candidate, and the candidate is NOT what is stored.
      expect(result.candidateText, isNotNull);
      expect(result.candidateText, contains('443'));
      expect(result.candidateText, isNot(initialSource));
      expect(result.stored, isFalse);
      expect(result.commit, isNull, reason: 'a validation never attempts a commit');
      expect(result.applicationState, isNull);
      expect(result.changedPaths, isEmpty,
          reason: 'a dry run reports no changed paths: nothing changed');
    });

    test('a validator-rejecting batch is REPORTED, not refused, and its '
        'issues are the ones applyOperations(dryRun: true) gives',
        () async {
      final s = service();
      final result = await s
          .validateOperations(doc, invalidBatch(), expected: await pair(s), principal: actor);
      final direct = await s.applyOperations(doc, invalidBatch(),
          expected: await pair(s), principal: actor, dryRun: true);

      // The contract the amendment-14 name inherits: the caller asked
      // what would happen, and an invalid batch IS the answer. A
      // `failure` here would mean the method re-refuses the way the
      // non-dry-run path does.
      expect(result.failure, isNull);
      expect(result.rejected, isFalse);
      expect(result.valid, isFalse);
      expect(result.issues, isNotEmpty);

      final blocking = {
        for (final issue in result.issues)
          if (issue.severity == AisetSeverity.error) (issue.rule, issue.path)
      };
      expect(blocking, {('maximum', '/port'), ('max_length', '/name')});

      // The would-be candidate is still produced and shown, and the
      // report is identical to the delegated path's.
      expect(result.candidateText, isNotNull);
      expect(result.candidateText, contains('99999'));
      expect([for (final i in result.issues) i.toMap()],
          [for (final i in direct.issues) i.toMap()],
          reason: 'the named surface reports exactly the issues the '
              'pipeline produces for the same batch');
      expect(result.candidateText, direct.candidateText);
    });
  });

  group('the permission gate is settings_validate', () {
    test('a principal without settings_validate → FORBIDDEN result value, '
        'no exception, and no pointer or value in the answer', () async {
      final s = service();
      expect(readOnly.has(AisetPermission.validate), isFalse);

      final result = await s
          .validateOperations(doc, validBatch(), expected: await pair(s), principal: readOnly);

      expect(result.rejected, isTrue);
      expect(result.failure?.code, AisetErrorCode.forbidden);
      expect(result.valid, isFalse);
      expect(result.stored, isFalse);
      expect(result.candidateText, isNull,
          reason: 'the batch never got far enough to have a candidate');
      // The refusal names the permission it is about and nothing
      // else (amendments 26 and 38).
      expect(result.failure?.message, contains(AisetPermission.validate));
      expect(result.failure?.detail ?? '', isNot(matches(RegExp('/port|/name|amy'))));
      expect(result.issues, isEmpty);
    });

    test('a validate-only principal may validate and still may not write',
        () async {
      // The other half of the gate: `settings_write` is NOT required
      // here, and the same principal IS refused on the commit path — so the
      // named surface is not a write dressed up as a read.
      final storage = AisetMemoryStorage(initialText: initialSource);
      final s = AisetService()
        ..register(AisetDocumentRegistration(
          documentId: doc,
          storage: storage,
          descriptorSource: viewDescriptor,
        ));
      expect(validatorOnly.has(AisetPermission.validate), isTrue);
      expect(validatorOnly.has(AisetPermission.write), isFalse);

      final validated = await s
          .validateOperations(doc, validBatch(), expected: await pair(s), principal: validatorOnly);
      expect(validated.failure, isNull, reason: '${validated.failure}');
      expect(validated.valid, isTrue);

      final written = await s
          .applyOperations(doc, validBatch(), expected: await pair(s), principal: validatorOnly);
      expect(written.failure?.code, AisetErrorCode.forbidden);
      expect(storage.text, initialSource, reason: 'both calls leave the source alone');
    });
  });

  group('read-only: no state and no bytes change', () {
    test('the whole load signature is identical before and after, including '
        'after a batch that would have written', () async {
      final s = service();
      final before = stateSignature(await s.load(doc, principal: actor));

      await s.validateOperations(doc, validBatch(), expected: await pair(s), principal: actor);
      await s.validateOperations(doc, invalidBatch(), expected: await pair(s), principal: actor);
      await s.validateOperations(doc, [
        AisetOperation(kind: AisetOperationKind.remove, path: '/level'),
      ], expected: await pair(s), principal: actor);

      final after = stateSignature(await s.load(doc, principal: actor));
      expect(after, equals(before),
          reason: 'no commit means no new revision pair, no adopted active '
              'tree and no rewritten source bytes');
      expect(after['sourceText'], initialSource);
      expect(after['activeTree'], before['activeTree']);
    });
  });

  group('equivalence by result with applyOperations(dryRun: true)', () {
    test('every user-observable field agrees on a valid, a rejecting, an '
        'illegal, an empty batch and a refused principal', () async {
      final batches = <String, List<AisetOperation>>{
        'valid': validBatch(),
        'rejected by the descriptor': invalidBatch(),
        'illegal for the principal': [
          AisetOperation(kind: AisetOperationKind.set, path: '/nope/inside', valueText: '1'),
        ],
        'empty': const [],
      };
      for (final principal in [actor, readOnly]) {
        for (final entry in batches.entries) {
          final s = service();
          final named = await s
              .validateOperations(doc, entry.value, expected: await pair(s), principal: principal);
          final direct = await s.applyOperations(doc, entry.value,
              expected: await pair(s), principal: principal, dryRun: true);

          expect(observable(named), equals(observable(direct)),
              reason: '${entry.key} / ${principal.id}');
        }
      }
    });

    test('the named surface does NOT agree with the commit path, which is '
        'what makes the equivalence above meaningful', () async {
      // The control case: if `validateOperations` silently dropped
      // `dryRun`, it would answer like this write instead.
      final s = service();
      final named = await s
          .validateOperations(doc, invalidBatch(), expected: await pair(s), principal: actor);
      final commit = await s
          .applyOperations(doc, invalidBatch(), expected: await pair(s), principal: actor);

      expect(named.rejected, isFalse);
      expect(commit.rejected, isTrue, reason: 'a real write refuses the batch');
      expect(commit.failure?.code, AisetErrorCode.validationError);
      expect(commit.stored, isFalse);
      expect(observable(named), isNot(equals(observable(commit))));
    });
  });

  group('the caller-error family is preserved', () {
    test('an unregistered id gives the same NOT_FOUND-class answer as '
        'applyOperations does, before any permission check',
        () async {
      // `applyOperations` resolves the registration first, so an unknown
      // id surfaces as the `NOT_FOUND` caller error through the named
      // surface exactly as it does through the flag — including for a
      // principal holding no permissions at all, which is the family's
      // established precedence.
      final s = service();
      Future<AisetFailure?> failureOf(Future<AisetWriteResult> Function() call) =>
          call().then<AisetFailure?>((_) => null, onError: (Object error) => error as AisetFailure);

      final named = await failureOf(() => s.validateOperations('nope', validBatch(),
          expected: const RevisionPair(), principal: actor));
      final flag = await failureOf(() => s.applyOperations('nope', validBatch(),
          expected: const RevisionPair(), principal: actor, dryRun: true));
      final anonymous = await failureOf(() => s.validateOperations('nope', validBatch(),
          expected: const RevisionPair(), principal: Principal.none('anon')));

      expect(named?.code, AisetErrorCode.notFound);
      expect(named?.toEnvelope(), flag?.toEnvelope(),
          reason: 'the delegation is literal, so no third answer is invented '
              'for the named surface');
      expect(anonymous?.code, AisetErrorCode.notFound,
          reason: 'NOT_FOUND keeps precedence over FORBIDDEN, as every other '
              'surface in the family');
      expect(s.registrationOf(doc).documentId, doc,
          reason: 'the failed lookups did not disturb the registered document');
    });
  });
}
