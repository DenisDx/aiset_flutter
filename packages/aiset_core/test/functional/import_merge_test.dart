/// Stage-4 slice 4a: the core Import primitive `AisetService.importDocument`
/// (`SPEC.md` amendment 12, `SPEC_.md` amendment 49 §49.5; IO-03, IO-04, REV-01).
///
/// What is pinned here is the primitive and nothing else:
///
/// * **Merge commit (IO-03).** The incoming source and the stored tree are
///   combined by the amendment-49 Layer-1 `merge`, the merged tree is rendered
///   to candidate JSON5, and the candidate is what lands in storage:
///   `arrayMode: both` unions the arrays, the commit goes through the one
///   write path, and the notification is delivered before the caller answers
///   and after the gate released (the T-61 shape).
/// * **The direction knob.** `loadPreference` says which document is the
///   `base` of the merge (§49.5): `loaded` (the default) layers the import on
///   the stored tree, `existing` inverts it. Both directions are pinned under
///   `replace`, so swapping the two arguments to `merge` fails a test.
/// * **IO-04.** Nothing is stored unless the MERGE RESULT validates, and a
///   failing incoming source stops before the merge. In both cases the stored
///   bytes and the revision token are unchanged.
/// * **The one write path.** A commit-stage refusal (stale CAS,
///   missing conditional-write capability) reaches the Import result through
///   the same `_commit` guarantees, not a second regime.
/// * **The answer shape.** `dryRun` previews and stores nothing;
///   an unknown document id is the `NOT_FOUND`-class failure value and never
///   an exception across the API boundary; the result summary names
///   pointers only, never a value.
///
/// Hermetic: memory storage, no fixture, no baseline, no Python, no
/// `AISET_PYTHON_BASELINE`. The concurrency case is a deterministic
/// sequential race between two services over one store, never a
/// timing-dependent one.
library;

import 'package:aiset_core/aiset_core.dart';
import 'package:test/test.dart';

/// The document id every case registers under.
const String doc = 'cfg';

/// A document shape with a bounded int, an int array and a bounded
/// string. [maxListItems] caps the array so a `both` union can
/// overshoot the descriptor — the way IO-04 is forced: two valid inputs
/// whose MERGE is not.
String descriptorSource({int? maxListItems}) => '''
{ descriptor_version: "1.0", root: { type: "object",
    children: { a: { type: "int", minimum: 0, maximum: 10, apply: "live" },
                list: { type: "array", apply: "live",
                        ${maxListItems == null ? '' : 'max_items: $maxListItems,'}
                        children: { type: "int" } },
                name: { type: "string", max_length: 16, apply: "live" },
                tpl: { type: "string", apply: "live", env: { allowed: true } } } } }
''';

/// The service over one memory store, plus the store it writes.
({AisetService service, AisetMemoryStorage storage}) harness({
  required String initialText,
  int? maxListItems,
  AuditSink? audit,
}) {
  final storage = AisetMemoryStorage(initialText: initialText);
  final service = AisetService(audit: audit)
    ..register(AisetDocumentRegistration(
      documentId: doc,
      storage: storage,
      descriptorSource: descriptorSource(maxListItems: maxListItems),
    ));
  return (service: service, storage: storage);
}

/// The fully-permitted principal every case imports with.
final Principal actor = Principal.demo();

/// The stored tree of the document, read back after a commit.
Future<Object?> storedTreeOf(AisetService service) async =>
    (await service.load(doc, principal: actor)).storedTree;

/// The stored tree of a candidate text.
Map<Object?, Object?> tree(String candidate) =>
    Json5Document(candidate, origin: 'candidate').storedValue()! as Map<Object?, Object?>;

void main() {
  group('golden path: merge commit', () {
    test('arrayMode both unions the arrays and stores the merged tree (IO-03)', () async {
      final h = harness(initialText: '{ a: 1, list: [1, 2] }');
      // The first read establishes the service state whose stored
      // tree the merge then takes as `base`.
      await h.service.load(doc, principal: actor);

      final result = await h.service.importDocument(doc, '{ a: 1, list: [1, 3] }',
          principal: actor, arrayMode: ArrayMergeMode.both);

      expect(result.failure, isNull, reason: '${result.failure}');
      expect(result.stored, isTrue);
      expect(result.write, isNotNull);
      expect(result.write!.stored, isTrue);

      // ANTI-VACUITY for the `both` union: the merged list is
      // [1, 2, 3], i.e. exactly THREE elements. A regression to
      // `replace` answers length 2 ([1, 3] or [1, 2]) and a
      // concatenation answers length 4 ([1, 2, 1, 3]); neither
      // passes.
      final merged = result.candidateText;
      expect(merged, isNotNull);
      final list = tree(merged!)['list']! as List<Object?>;
      expect(list.length, 3, reason: 'the both-union must have exactly 3 elements');
      expect(list, orderedEquals(<Object?>[1, 2, 3]));

      // The store holds exactly the validated candidate, and a
      // later read sees the merged tree.
      expect(h.storage.text, merged);
      expect(sameTreeValue(await storedTreeOf(h.service), tree(merged)), isTrue);

      // The diff names what the merge decided, by pointer:
      // `/list` changed and its third element appeared.
      expect(result.diff.changed, contains('/list'));
      expect(result.diff.added, contains('/list/2'));
      expect(result.diff.removed, isEmpty);

      // REV-01: the commit moved the revision to the one the
      // document now reports.
      final pair = await h.service.revisionPair(doc, principal: actor);
      expect(result.write!.revision, pair.source);
      expect(pair.source, isNotEmpty);
    });

    test('the committed write notifies its listeners (the T-61 delivery shape)',
        () async {
      final h = harness(initialText: '{ a: 1, list: [1, 2] }');
      final events = <String>[];
      h.service
        ..onAfterSave((before, after, event) {
          events.add('after-save:${event['revision']}');
        })
        ..subscribe(doc, ['/list'], (event) {
          events.add('listener');
        }, principal: actor);
      await h.service.load(doc, principal: actor);

      final result = await h.service.importDocument(doc, '{ a: 1, list: [7] }',
          principal: actor, arrayMode: ArrayMergeMode.both);
      expect(result.stored, isTrue);
      // Both delivery surfaces ran and completed BEFORE the
      // import's Future answered: subscriptions first, then the
      // post-commit observers, exactly as `applyOperations`
      // orders them. (Whether the gate was already released
      // when they ran is pinned structurally — the import awaits
      // `_commit` and delivers outside `_awaitWrite`, the same
      // call shape `notification_ordering_test` pins for the
      // batch path — and behaviorally by the reentrancy cases there.)
      expect(events, orderedEquals(['listener', startsWith('after-save:')]));
    });
  });

  group('loadPreference: which document is the base (§49.5)', () {
    test('loaded puts the STORED tree in base, so update preference takes the import',
        () async {
      final h = harness(initialText: '{ a: 1, name: "old" }');
      await h.service.load(doc, principal: actor);
      final result = await h.service.importDocument(doc, '{ a: 2, name: "new" }',
          principal: actor, preference: MergePreference.update);
      expect(result.stored, isTrue, reason: '${result.failure}');
      // base=stored, update=incoming, preference=update →
      // the incoming scalar wins the conflict.
      expect(tree(result.candidateText!)['a'], 2);
    });

    test('existing inverts the roles: base preference now keeps the INCOMING value',
        () async {
      final h = harness(initialText: '{ a: 1, list: [1, 2] }');
      await h.service.load(doc, principal: actor);
      final result = await h.service.importDocument(
        doc,
        '{ a: 9, list: [3] }',
        principal: actor,
        // The defaults are pinned by this case itself:
        // base preference and whole-array replace, only the
        // direction flips.
        loadPreference: LoadPreference.existing,
      );
      expect(result.failure, isNull, reason: '${result.failure}');
      // `existing` makes the INCOMING source the base, so under
      // `base` it is the incoming document whose scalar and
      // whole array survive the conflicts.
      final merged = tree(result.candidateText!);
      expect(merged['a'], 9, reason: 'the stored value must NOT win under existing+base');
      expect(merged['list'], orderedEquals(<Object?>[3]));
    });

    test('the mirrored winner: existing with update preference keeps the STORED value',
        () async {
      final h = harness(initialText: '{ a: 1, list: [1, 2] }');
      await h.service.load(doc, principal: actor);
      final result = await h.service.importDocument(
        doc,
        '{ a: 9, list: [3] }',
        principal: actor,
        loadPreference: LoadPreference.existing,
        // `replace` is the default and stays unmentioned: this
        // case only flips the preference.
        preference: MergePreference.update,
      );
      expect(result.stored, isTrue, reason: '${result.failure}');
      // The exact inversion of the case above: the stored tree is
      // now the `update`, so `update` preference keeps
      // the existing scalar and the existing array.
      final merged = tree(result.candidateText!);
      expect(merged['a'], 1);
      expect(merged['list'], orderedEquals(<Object?>[1, 2]));
    });
  });

  group('IO-04: nothing is stored unless the result validates', () {
    test('an out-of-range incoming value stops before the merge', () async {
      final h = harness(initialText: '{ a: 1, list: [1, 2] }');
      final before = await h.service.revisionPair(doc, principal: actor);

      final result = await h.service.importDocument(doc, '{ a: 99, list: [1] }',
          principal: actor);

      expect(result.stored, isFalse);
      expect(result.failure?.code, AisetErrorCode.validationError);
      expect(result.validation, isNotNull);
      expect(result.validation!.valid, isFalse);
      expect(result.validation!.issues, isNotEmpty, reason: 'IO-03: the outcome is attached');
      expect(result.candidateText, isNull);
      expect(result.diff.isEmpty, isTrue);
      // Nothing stored: the revision token is unchanged and
      // the bytes never moved.
      final after = await h.service.revisionPair(doc, principal: actor);
      expect(after.source, before.source);
      expect(after.descriptor, before.descriptor);
      expect(h.storage.text, '{ a: 1, list: [1, 2] }');
    });

    test('a merge result the descriptor rejects is refused although both inputs validate',
        () async {
      // The IO-04 shape: `list` is capped at two items, so the stored
      // document and the incoming file are each valid and the
      // `both` union of the two is not. The merge is what the
      // descriptor refuses, and IO-04 refuses the import
      // with it.
      final h = harness(initialText: '{ a: 1, list: [1, 2] }', maxListItems: 2);
      await h.service.load(doc, principal: actor);
      const incoming = '{ a: 1, list: [1, 3] }';
      // ANTI-VACUITY, part 1: each input validates on its own,
      // so the refusal below comes from the merge.
      expect((await h.service.validateDocumentSource(doc, incoming, principal: actor)).valid,
          isTrue);
      expect((await h.service.load(doc, principal: actor)).invalidOnDisk, isFalse);

      final result = await h.service.importDocument(doc, incoming,
          principal: actor, arrayMode: ArrayMergeMode.both);

      expect(result.stored, isFalse);
      expect(result.failure?.code, AisetErrorCode.validationError);
      expect([for (final issue in result.failure!.issues) issue.rule],
          contains('max_items'));
      expect(result.candidateText, isNull, reason: 'a refused merge reports no candidate');
      expect(h.storage.text, '{ a: 1, list: [1, 2] }');
      // ANTI-VACUITY, part 2: a union that stays inside the cap
      // DOES produce a candidate and store, so the null and the
      // refusal above come from the merge result and not from a
      // generally broken path.
      final good = await h.service.importDocument(doc, '{ a: 1, list: [2, 1] }',
          principal: actor, arrayMode: ArrayMergeMode.both);
      expect(good.stored, isTrue, reason: '${good.failure}');
      expect(good.candidateText, isNotNull);
    });
  });

  group('the one write path: commit-stage refusals are the pipeline\'s own', () {
    test('a document that changed underneath is refused REVISION_CONFLICT and then retries cleanly',
        () async {
      // The deterministic sequential race, two services over ONE
      // store (the cross-adapter CAS shape): both read, one
      // service imports, and the other — still holding the
      // revision the first commit replaced — must get the
      // pipeline's own conflict answer, then succeed once
      // its adopted state re-based the merge.
      final shared = AisetMemoryStorage(initialText: '{ a: 1, list: [1, 2] }');
      final stale = AisetService()
        ..register(AisetDocumentRegistration(
            documentId: doc, storage: shared, descriptorSource: descriptorSource()));
      final fresh = AisetService()
        ..register(AisetDocumentRegistration(
            documentId: doc, storage: shared, descriptorSource: descriptorSource()));
      await stale.load(doc, principal: actor);
      await fresh.load(doc, principal: actor);

      final winner = await fresh.importDocument(doc, '{ a: 2, list: [1] }',
          principal: actor, preference: MergePreference.update);
      expect(winner.stored, isTrue, reason: '${winner.failure}');

      final loser = await stale.importDocument(doc, '{ a: 3, list: [1] }',
          principal: actor, preference: MergePreference.update);
      expect(loser.stored, isFalse);
      expect(loser.write, isNotNull,
          reason: 'the refusal came from the commit stage, not from a bypass');
      expect(loser.write!.failure?.code, AisetErrorCode.revisionConflict);
      expect(loser.failure?.code, AisetErrorCode.revisionConflict);
      expect(shared.text, winner.candidateText, reason: 'the losing import changed nothing');

      // The conflict adopted the current state (R2-06), so the
      // retry merges over the NEW base: stored a=2 layered by
      // the incoming a=3 under `update`.
      final retry = await stale.importDocument(doc, '{ a: 3, list: [1] }',
          principal: actor, preference: MergePreference.update);
      expect(retry.stored, isTrue, reason: '${retry.failure}');
      expect(tree(retry.candidateText!)['a'], 3);
    });

    test('an adapter without a conditional write is refused UNSUPPORTED_CAPABILITY', () async {
      // The same refusal `applyOperations` answers (write
      // rule: a capability an adapter cannot honour is refused, never
      // emulated). The Import reuses the commit stage and
      // inherits the guarantee: a candidate was built and validated,
      // and zero writes reached the adapter.
      final store = _UnconditionalStorage(initialText: '{ a: 1, list: [1] }');
      final service = AisetService()
        ..register(AisetDocumentRegistration(
            documentId: doc, storage: store, descriptorSource: descriptorSource()));
      await service.load(doc, principal: actor);
      final result = await service.importDocument(doc, '{ a: 2, list: [1] }', principal: actor);
      expect(result.stored, isFalse);
      expect(result.failure?.code, AisetErrorCode.unsupportedCapability);
      expect(result.candidateText, isNotNull,
          reason: 'the candidate exists; only the commit refused');
      expect(store.writes, 0, reason: 'nothing reached the adapter');
    });
  });

  group('dryRun: the preview of steps a-d and f', () {
    test('answers with the candidate and the diff and changes nothing', () async {
      final audit = <(String, Map<String, Object?>)>[];
      final h = harness(
        initialText: '{ a: 1, list: [1, 2] }',
        audit: (name, payload) => audit.add((name, Map.of(payload))),
      );
      await h.service.load(doc, principal: actor);
      final before = await h.service.revisionPair(doc, principal: actor);

      final preview = await h.service.importDocument(doc, '{ a: 1, list: [1, 3] }',
          principal: actor, arrayMode: ArrayMergeMode.both, dryRun: true);

      expect(preview.stored, isFalse);
      expect(preview.write, isNull,
          reason: 'a preview commits nothing, so it has no write result');
      expect(preview.failure, isNull);
      final merged = tree(preview.candidateText!);
      expect(merged['list'], orderedEquals(<Object?>[1, 2, 3]));
      expect(preview.diff.changed, contains('/list'));
      expect(preview.diff.added, contains('/list/2'));

      // The stored source is byte-identical, the revision token
      // is unchanged, and neither a commit nor a
      // rejection was audited.
      expect(h.storage.text, '{ a: 1, list: [1, 2] }');
      final after = await h.service.revisionPair(doc, principal: actor);
      expect(after.source, before.source);
      final names = [for (final (name, _) in audit) name];
      expect(names, isNot(contains('operations')));
      expect(names, isNot(contains('rejected')));
    });
  });

  group('the answer shape', () {
    test('an unknown document id is a NOT_FOUND failure value, never an exception', () async {
      final h = harness(initialText: '{ a: 1, list: [1] }');
      // The read surfaces THROW NOT_FOUND for an
      // unregistered id; across this boundary the answer must arrive as
      // a value, so the Future must complete, not error.
      await expectLater(
        h.service.importDocument('no-such-document', '{ a: 1 }', principal: actor),
        completes,
      );
      final result =
          await h.service.importDocument('no-such-document', '{ a: 1 }', principal: actor);
      expect(result.stored, isFalse);
      expect(result.failure?.code, AisetErrorCode.notFound);
      expect(result.validation, isNull, reason: 'nothing was reached to validate');
      expect(result.diff.isEmpty, isTrue);
      expect(result.toString(), contains(AisetErrorCode.notFound));
    });

    test('a principal without the write permission is refused and may still preview', () async {
      final h = harness(initialText: '{ a: 1, list: [1] }');
      final reader =
          Principal('ro', {AisetPermission.readEffective, AisetPermission.validate});
      final result = await h.service.importDocument(doc, '{ a: 2, list: [1] }',
          principal: reader, preference: MergePreference.update);
      expect(result.stored, isFalse);
      expect(result.failure?.code, AisetErrorCode.forbidden);
      expect(h.storage.text, '{ a: 1, list: [1] }');
      final preview = await h.service.importDocument(doc, '{ a: 2, list: [1] }',
          principal: reader, dryRun: true, preference: MergePreference.update);
      expect(preview.failure, isNull, reason: '${preview.failure}');
      expect(preview.stored, isFalse);
      expect(tree(preview.candidateText!)['a'], 2);
    });

    test('write without the validate permission may still commit', () async {
      // The permission model mirrors `applyOperations`: the
      // internal validation of a committed write is not a
      // separate permission, only the standalone
      // validate surface and a dry run are.
      final h = harness(initialText: '{ a: 1, list: [1] }');
      final writer = Principal('wo', {AisetPermission.write, AisetPermission.readEffective});
      final result = await h.service.importDocument(doc, '{ a: 2, list: [1] }',
          principal: writer, preference: MergePreference.update);
      expect(result.failure, isNull, reason: '${result.failure}');
      expect(result.stored, isTrue);
      expect(result.write!.stored, isTrue);
    });

    test('a placeholder survives the candidate rendering as a placeholder', () async {
      // The stored value of a BARE `${…}` token is a
      // [TemplateRef] (a quoted one is plain text), so this is the
      // only shape that puts a placeholder in the tree
      // the encoder has to write back.
      final h = harness(initialText: '{ a: 1, list: [1], tpl: \${SHELL:-/bin/sh} }');
      await h.service.load(doc, principal: actor);
      final result = await h.service.importDocument(doc, '{ a: 2, list: [1] }', principal: actor);
      expect(result.stored, isTrue, reason: '${result.failure}');
      expect(result.candidateText, contains(r'${SHELL:-/bin/sh}'));
      expect(tree(result.candidateText!)['tpl'], isA<TemplateRef>(),
          reason: 're-serializing a placeholder as plain text would silently bind a variable');
    });

    test('the result summary, the diff and the envelope never carry a value',
        () async {
      final h = harness(initialText: '{ a: 1, list: [1, 2], name: "s3cr3t-text" }');
      await h.service.load(doc, principal: actor);
      final result = await h.service.importDocument(
          doc, '{ a: 1, list: [1, 3], name: "other-value" }',
          principal: actor, arrayMode: ArrayMergeMode.both, preference: MergePreference.update);
      expect(result.stored, isTrue, reason: '${result.failure}');
      expect(result.diff.changed, contains('/name'));
      // The candidate is document text and legitimately holds
      // the values; the SUMMARY surfaces must not.
      expect(result.toString(), isNot(contains('s3cr3t-text')));
      expect(result.toString(), isNot(contains('other-value')));
      expect(result.diff.toString(), isNot(contains('s3cr3t-text')));
      expect(result.toMap().toString(), isNot(contains('other-value')));
    });

    test('LoadPreference uses the wire-label idiom of the other merge knobs', () {
      expect(LoadPreference.loaded.label, 'loaded');
      expect(LoadPreference.existing.label, 'existing');
      expect(LoadPreference.tryParse('existing'), LoadPreference.existing);
      expect(LoadPreference.tryParse('loaded'), LoadPreference.loaded);
      expect(LoadPreference.tryParse('Existing'), isNull);
      expect(LoadPreference.tryParse(''), isNull);
    });
  });
}

/// A memory-shaped store that declares NO conditional write, the capability
/// the pipeline refuses to emulate.
final class _UnconditionalStorage implements AisetStorage {
  _UnconditionalStorage({required String initialText})
      : _text = initialText,
        _revision = sourceRevisionOfText(initialText);

  String _text;
  final String _revision;

  /// How many writes reached this adapter.
  int writes = 0;

  @override
  AisetStorageCapabilities get capabilities => const AisetStorageCapabilities(
        mode: StorageMode.memory,
        persistent: false,
        conditionalWrite: false,
        crossContextConcurrency: false,
        sourcePreservation: true,
        backup: false,
        history: false,
        loadLkg: false,
        changeNotifications: false,
        validationAuthority: ValidationAuthority.none,
        note: 'test store without a conditional write',
      );

  @override
  Future<AisetStoredDocument> read() async =>
      AisetStoredDocument(sourceText: _text, revision: _revision, loadedFrom: 'memory');

  @override
  Future<AisetCommitResult> compareAndSwap({
    required String expectedRevision,
    required String sourceText,
  }) async {
    writes++;
    _text = sourceText;
    return AisetCommitResult(AisetCommitStatus.committed, revision: _revision);
  }

  @override
  Future<AisetCommitResult> createIfAbsent(String sourceText) async =>
      AisetCommitResult(AisetCommitStatus.alreadyExists, revision: _revision);
}
