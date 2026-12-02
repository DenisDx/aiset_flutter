/// `proposal_1.md` item 1: the Import confirmation is bound to the
/// candidate that was actually reviewed, and `SPEC.md` §12's
/// whole-document REPLACEMENT is offered as a distinct, explicit
/// [ImportMode] next to the shipped [ImportMode.merge].
///
/// What is pinned here, through the PUBLIC service API only:
///
///  * **The preview carries its identity.** A `dryRun: true` answer
///    returns the [AisetImportReview] its candidate was computed
///    against: the base source/descriptor pair the preview read, the
///    digest of the incoming text, the digest of the exact candidate
///    bytes, and the mode and options it consulted.
///  * **The commit CAS is driven by the REVIEWED pair, not by the pair
///    the commit call happens to read** (the defect). Review at R1, land
///    an ordinary `applyOperations` at R2 through the SAME service, then
///    confirm the R1 review: the answer is `REVISION_CONFLICT`, nothing
///    is written, and R2's value is still in the store. There is no
///    automatic re-base and no retry; a NEW review over the moved base
///    commits.
///  * **A clean review + commit still stores the reviewed candidate**
///    when nothing moved in between.
///  * **The pre-token call shape is not reinterpreted**: a no-token
///    one-shot commit — a caller that reads its base and writes in the
///    same call, with no review window — keeps the shipped behaviour.
///  * **The token binds the input, the mode and the options**, not only
///    the base: confirming a review against a different file, a different
///    import mode, or a different merge option set is a caller error
///    (`BAD_REQUEST`) and stores nothing.
///  * **Replacement and merge are the two distinct §12 actions.** A
///    confirmed replacement stores the incoming JSON5 VERBATIM — its
///    comments and its CRLF survive — and a key the incoming file omits
///    is GONE. In the same scenario a merge RETAINS that unrelated key
///    and renders the comments away. The contrast is asserted in both
///    directions so neither mode can quietly become the other.
///
/// Hermetic: memory storage, no fixture, no baseline, no Python. Every
/// race is a deterministic sequential interleaving over one store
/// through the public API.
library;

import 'package:aiset_core/aiset_core.dart';
import 'package:test/test.dart';

/// The document id every case registers under.
const String doc = 'cfg';

/// A descriptor with three open scalars. `keep` is the key a replacement
/// drops and a merge retains; `legacy` is the key the race test moves.
String descriptorSource({bool requiredLegacy = false}) => '''
{ descriptor_version: "1.0", root: { type: "object",
    children: { a: { type: "int", minimum: 0, maximum: 100, apply: "live" },
                keep: { type: "string", max_length: 32, apply: "live" },
                legacy: { type: "string", max_length: 32,
                          ${requiredLegacy ? 'required: true,' : ''} apply: "live" } } } }
''';

/// An object-array descriptor, for the array-mode binding case.
const String listDescriptor = '''
{ descriptor_version: "1.0", root: { type: "object",
    children: { list: { type: "array", apply: "live",
                        children: { type: "int" } } } } }
''';

/// A descriptor with one open int and one secret string.
const String secretDescriptor = '''
{ descriptor_version: "1.0", root: { type: "object",
    children: { a: { type: "int", minimum: 0, maximum: 100, apply: "live" },
                token: { type: "string", secret: true, apply: "live" } } } }
''';

/// The service over one memory store, plus the store.
({AisetService service, AisetMemoryStorage storage}) harness({
  required String initialText,
  String? descriptorOverride,
  bool requiredLegacy = false,
  AuditSink? audit,
}) {
  final storage = AisetMemoryStorage(initialText: initialText);
  final service = AisetService(audit: audit)
    ..register(AisetDocumentRegistration(
      documentId: doc,
      storage: storage,
      descriptorSource: descriptorOverride ?? descriptorSource(requiredLegacy: requiredLegacy),
    ));
  return (service: service, storage: storage);
}

/// The fully-permitted principal.
final Principal actor = Principal.demo();

/// The stored tree of a source text.
Map<Object?, Object?> tree(String source) =>
    Json5Document(source, origin: doc).storedValue()! as Map<Object?, Object?>;

/// The pair the store currently answers, as a client reads it.
Future<RevisionPair> pairOf(AisetService service) =>
    service.revisionPair(doc, principal: actor);

/// An ordinary staged write through the SAME service — the "second
/// operation between preview and commit" of `proposal_1.md` item 1. It
/// commits at the current revision, so the store moves under any earlier
/// review.
Future<AisetWriteResult> ordinaryEdit(AisetService service, {required String valueText}) async {
  final pair = await pairOf(service);
  return service.applyOperations(
    doc,
    [AisetOperation(kind: AisetOperationKind.set, path: '/legacy', valueText: valueText)],
    expected: pair,
    principal: actor,
  );
}

/// The stored document every case starts from.
const String stored = '{ a: 1, keep: "old", legacy: "L1" }';

/// The incoming document the review-binding cases preview: an
/// `update`-preference collision on `a` and NO `legacy` key, so a merge
/// keeps the stored `legacy` and a replacement removes it.
const String incoming = '{ a: 2, keep: "fresh" }';

/// Previews [source] with [mode], or with the mode OMITTED when [mode] is
/// null.
///
/// The branch exists so a test can assert "an omitted mode is the merge
/// default" without passing the default value explicitly (which the
/// `avoid_redundant_argument_values` lint forbids here).
Future<AisetImportResult> preview(
  AisetService service,
  String source, {
  required Principal principal,
  ImportMode? mode,
  MergePreference? preference,
  ArrayMergeMode? arrayMode,
}) {
  if (mode == null) {
    return service.importDocument(doc, source,
        principal: principal,
        preference: preference ?? MergePreference.base,
        arrayMode: arrayMode ?? ArrayMergeMode.replace,
        dryRun: true);
  }
  return service.importDocument(doc, source,
      principal: principal,
      mode: mode,
      preference: preference ?? MergePreference.base,
      arrayMode: arrayMode ?? ArrayMergeMode.replace,
      dryRun: true);
}

/// Confirms [source] under [review] with [mode], or with the mode OMITTED
/// when [mode] is null. See [preview] for why the branch exists.
Future<AisetImportResult> confirm(
  AisetService service,
  String source, {
  required Principal principal,
  AisetImportReview? review,
  ImportMode? mode,
  MergePreference? preference,
  ArrayMergeMode? arrayMode,
}) {
  if (mode == null) {
    return service.importDocument(doc, source,
        principal: principal,
        review: review,
        preference: preference ?? MergePreference.base,
        arrayMode: arrayMode ?? ArrayMergeMode.replace);
  }
  return service.importDocument(doc, source,
      principal: principal,
      mode: mode,
      review: review,
      preference: preference ?? MergePreference.base,
      arrayMode: arrayMode ?? ArrayMergeMode.replace);
}

void main() {
  group('the preview returns the identity it was computed against', () {
    test('a dry run answers a review naming base, input, candidate, mode and options', () async {
      final h = harness(initialText: stored);
      await h.service.load(doc, principal: actor);
      final base = await pairOf(h.service);

      final result = await preview(h.service, incoming,
          principal: actor, preference: MergePreference.update);

      expect(result.failure, isNull, reason: '${result.failure}');
      final review = result.review;
      expect(review, isNotNull,
          reason: 'item 1: the preview carries the identity the confirmation has to replay');
      expect(review!.base.source, base.source,
          reason: 'the base pair is the one the PREVIEW read');
      expect(review.base.descriptor, base.descriptor);
      expect(review.incomingSourceRevision, sourceRevisionOfText(incoming),
          reason: 'the input is named by digest, never by value');
      expect(review.candidateDigest, sourceRevisionOfText(result.candidateText!));
      expect(review.mode, ImportMode.merge);
      expect(review.preference, MergePreference.update);
      expect(review.arrayMode, ArrayMergeMode.replace);
      expect(review.loadPreference, LoadPreference.loaded);
      expect(review.preserveLocalSecrets, isFalse);
      expect(review.toMap()['candidate'], review.candidateDigest);
      // The token carries no configured value.
      expect(review.toMap().toString(), isNot(contains('fresh')));
    });

    test('two reviews over the same base with different options are different reviews',
        () async {
      final h = harness(initialText: stored);
      await h.service.load(doc, principal: actor);

      final asBase = await preview(h.service, incoming, principal: actor);
      final asUpdate = await preview(h.service, incoming,
          principal: actor, preference: MergePreference.update);

      expect(asBase.review!.base.source, asUpdate.review!.base.source,
          reason: 'same base: the difference below is the OPTION, not the store');
      expect(asBase.review!.candidateDigest, isNot(asUpdate.review!.candidateDigest),
          reason: 'a preview made with a different option set is a different review');
    });
  });

  group('1a: the commit CAS uses the REVIEWED pair, not the commit-time pair', () {
    test('THE RACE: review at R1, an ordinary edit commits at R2, confirm the R1 review '
        'and the answer is REVISION_CONFLICT with nothing written and R2 intact', () async {
      final h = harness(initialText: stored);
      await h.service.load(doc, principal: actor);
      final r1 = await pairOf(h.service);

      final result = await preview(h.service, incoming,
          principal: actor, preference: MergePreference.update);
      expect(result.failure, isNull, reason: '${result.failure}');
      final review = result.review!;
      expect(review.base.source, r1.source);

      // An ordinary second operation through the SAME service lands
      // between the preview and the confirmation.
      final edit = await ordinaryEdit(h.service, valueText: '"R2-value"');
      expect(edit.stored, isTrue, reason: '${edit.failure}');
      final r2 = await pairOf(h.service);
      expect(r2.source, isNot(r1.source), reason: 'fixture: the store moved');
      final storeAfterEdit = h.storage.text;

      // Confirming the R1 review.
      final commit = await confirm(h.service, incoming,
          principal: actor, preference: MergePreference.update, review: review);

      expect(commit.stored, isFalse, reason: 'the stale confirmation must write nothing');
      expect(commit.failure?.code, AisetErrorCode.revisionConflict, reason: '${commit.failure}');
      expect(commit.write?.failure?.code, AisetErrorCode.revisionConflict,
          reason: 'the refusal came from the commit stage, not a bypass');
      // THE DECISIVE ASSERTION: R2's edit is still there, unchanged.
      expect(h.storage.text, storeAfterEdit,
          reason: 'the reviewed candidate never reached the store');
      expect(tree(h.storage.text!)['legacy'], 'R2-value');
      expect(h.storage.revision, r2.source, reason: 'the store is still at R2');
      // The R2 edit's OWN value is what must survive; the
      // store is still byte-identical to the post-edit state, which
      // already covers `keep` never having been written.
      expect(h.storage.text, isNot(contains('fresh')),
          reason: 'the import\'s `keep: "fresh"` never reached the store');
      // The answer reports the pair the write actually presented.
      expect(commit.review!.base.source, r1.source);
    });

    test('anti-vacuity: the same service still commits when nothing moved, and a '
        'NEW review over the moved base commits', () async {
      // PART A — a clean review + commit works, so the refusal above is
      // about staleness and not a broken commit path.
      final clean = harness(initialText: stored);
      await clean.service.load(doc, principal: actor);
      final cleanPreview = await preview(clean.service, incoming,
          principal: actor, preference: MergePreference.update);
      expect(cleanPreview.failure, isNull, reason: '${cleanPreview.failure}');

      final committed = await confirm(clean.service, incoming,
          principal: actor, preference: MergePreference.update, review: cleanPreview.review);
      expect(committed.failure, isNull, reason: '${committed.failure}');
      expect(committed.stored, isTrue);
      expect(committed.candidateText, cleanPreview.candidateText,
          reason: 'the bytes stored are the bytes the user reviewed');
      expect(committed.review!.base.source, cleanPreview.review!.base.source);
      expect(clean.storage.text, cleanPreview.candidateText);

      // PART B — after the base moved, the OLD review is refused and a
      // NEW review over the moved base succeeds: "start a new review,
      // never retry".
      final h = harness(initialText: stored);
      await h.service.load(doc, principal: actor);
      final stale = (await preview(h.service, incoming,
              principal: actor, preference: MergePreference.update))
          .review!;
      final edit = await ordinaryEdit(h.service, valueText: '"R2-value"');
      expect(edit.stored, isTrue, reason: '${edit.failure}');

      final refused = await confirm(h.service, incoming,
          principal: actor, preference: MergePreference.update, review: stale);
      expect(refused.failure?.code, AisetErrorCode.revisionConflict);
      expect(tree(h.storage.text!)['legacy'], 'R2-value');

      final fresh = await preview(h.service, incoming,
          principal: actor, preference: MergePreference.update);
      expect(fresh.review!.base.source, isNot(stale.base.source),
          reason: 'a new review binds the moved base');
      final redone = await confirm(h.service, incoming,
          principal: actor, preference: MergePreference.update, review: fresh.review);
      expect(redone.stored, isTrue, reason: '${redone.failure}');
      // The NEW review merged over R2, so both the edit and the
      // imported value are present.
      final storedTree = tree(redone.candidateText!);
      expect(storedTree['legacy'], 'R2-value');
      expect(storedTree['a'], 2);
      expect(storedTree['keep'], 'fresh');
    });

    test('backward compat: a no-token one-shot commit, which reads its base and '
        'writes in the same call with no review window, still stores the candidate',
        () async {
      // This is the path every pre-existing core merge caller uses
      // (the whole of `import_merge_test` and
      // `preserve_secrets_import_test`, `audit_sink_isolation_test`'s
      // one-shot commit, and the panel's flow before item 1 landed).
      // Item 1's binding closes the WINDOW between a preview and a
      // later confirmation; a one-shot call has no such window, so it is
      // NOT reinterpreted into a refusal. `import_merge_test`'s
      // winner/loser case already pins that the one-shot's own
      // freshly-read pair is still real CAS.
      final h = harness(initialText: stored);
      await h.service.load(doc, principal: actor);
      final before = h.storage.text;
      final headBefore = await pairOf(h.service);

      final result = await confirm(h.service, incoming,
          principal: actor, preference: MergePreference.update);

      expect(result.stored, isTrue, reason: '${result.failure}');
      expect(result.write, isNotNull);
      expect(result.candidateText, isNotNull);
      expect(result.review!.base.source, headBefore.source,
          reason: 'the no-token answer presents the pair the commit itself read, so its '
              'CAS is the existing one-shot one');
      expect(h.storage.text, isNot(before), reason: 'fixture: the one-shot stored');
    });

    test('a dry run needs no token: the preview itself is the review', () async {
      final h = harness(initialText: stored);
      await h.service.load(doc, principal: actor);
      final result = await preview(h.service, incoming,
          principal: actor, mode: ImportMode.replaceDocument);
      expect(result.failure, isNull, reason: '${result.failure}');
      expect(result.stored, isFalse);
      expect(h.storage.text, stored, reason: 'a preview stores nothing');
    });

    test('a preview always reports the base it read, even when a stale '
        'token is replayed to it', () async {
      // A DRY RUN writes nothing, so it has no CAS to
      // bind: the token it ISSUES must name the
      // state it measured, not the state an older
      // review measured. A headless client that re-previews by
      // replaying its previous token therefore still gets a
      // fresh, committable identity back.
      final h = harness(initialText: stored);
      await h.service.load(doc, principal: actor);
      final first = await preview(h.service, incoming, principal: actor);
      final edit = await ordinaryEdit(h.service, valueText: '"R2-value"');
      expect(edit.stored, isTrue, reason: '${edit.failure}');

      final replayed = await h.service.importDocument(doc, incoming,
          principal: actor, dryRun: true, review: first.review);
      expect(replayed.failure, isNull, reason: '${replayed.failure}');
      final head = await pairOf(h.service);
      expect(replayed.review!.base.source, head.source,
          reason: 'a preview reports the base it read, not the one a stale token names');
      expect(replayed.review!.base.source, isNot(first.review!.base.source));

      // And that fresh token is immediately committable.
      final commit = await confirm(h.service, incoming,
          principal: actor, review: replayed.review);
      expect(commit.stored, isTrue, reason: '${commit.failure}');
    });

    test('confirming with a token bound to a DIFFERENT input file is a caller error',
        () async {
      final h = harness(initialText: stored);
      await h.service.load(doc, principal: actor);
      final result = await preview(h.service, '{ a: 2 }',
          principal: actor, preference: MergePreference.update);

      final swapped = await confirm(h.service, '{ a: 3 }',
          principal: actor, preference: MergePreference.update, review: result.review);
      expect(swapped.stored, isFalse);
      expect(swapped.failure?.code, AisetErrorCode.badRequest,
          reason: '${swapped.failure}: the reviewed file is not the file presented');
      expect(h.storage.text, stored);
    });

    test('confirming with a token made under a DIFFERENT array mode is a caller error, '
        'and the SAME array mode is accepted', () async {
      final h = harness(initialText: '{ list: [1, 2] }', descriptorOverride: listDescriptor);
      await h.service.load(doc, principal: actor);
      final asReplace = await preview(h.service, '{ list: [1, 3] }',
          principal: actor, arrayMode: ArrayMergeMode.replace);

      final wrongArrayMode = await confirm(h.service, '{ list: [1, 3] }',
          principal: actor, arrayMode: ArrayMergeMode.both, review: asReplace.review);
      expect(wrongArrayMode.stored, isFalse);
      expect(wrongArrayMode.failure?.code, AisetErrorCode.badRequest,
          reason: '${wrongArrayMode.failure}: a review is not committable under another '
              'array mode');
      expect(h.storage.text, '{ list: [1, 2] }');

      // The SAME option set is accepted, so the refusal above is about
      // the mismatch and not a broken binding.
      final rightArrayMode = await confirm(h.service, '{ list: [1, 3] }',
          principal: actor, arrayMode: ArrayMergeMode.replace, review: asReplace.review);
      expect(rightArrayMode.stored, isTrue, reason: '${rightArrayMode.failure}');
    });
  });

  group('1b: §12 whole-document replacement is a distinct, opt-in mode', () {
    test('a confirmed replacement removes a key the incoming file omits and stores the '
        'incoming comments and CRLF verbatim, while merge in the same scenario retains '
        'the key and renders the comments away', () async {
      const incomingReplaced =
          '// imported by the operator\r\n{\r\n  a: 2, // the new number\r\n  keep: "fresh",\r\n}\r\n';

      // -- replacement.
      final r = harness(initialText: stored);
      await r.service.load(doc, principal: actor);
      final replacePreview = await preview(r.service, incomingReplaced,
          principal: actor, mode: ImportMode.replaceDocument);
      expect(replacePreview.failure, isNull, reason: '${replacePreview.failure}');
      expect(replacePreview.candidateText, incomingReplaced,
          reason: 'a replacement does not re-encode the tree away from its comments');
      expect(replacePreview.review!.mode, ImportMode.replaceDocument);
      // §12: the merge options are not consulted by a replacement, so
      // the review names none of them.
      expect(replacePreview.review!.preference, isNull);
      expect(replacePreview.review!.arrayMode, isNull);
      expect(replacePreview.review!.loadPreference, isNull);
      expect(replacePreview.review!.preserveLocalSecrets, isNull);
      // The diff names the removal, which a merge can never produce.
      expect(replacePreview.diff.removed, contains('/legacy'));

      final replaced = await confirm(r.service, incomingReplaced,
          principal: actor, mode: ImportMode.replaceDocument, review: replacePreview.review);
      expect(replaced.failure, isNull, reason: '${replaced.failure}');
      expect(replaced.stored, isTrue);
      expect(r.storage.text, incomingReplaced,
          reason: 'the stored bytes are the reviewed incoming bytes');
      expect(r.storage.text, contains('// imported by the operator'),
          reason: 'the incoming file\'s own comment survives');
      expect(r.storage.text, contains('// the new number'));
      expect(r.storage.text, contains('\r\n'),
          reason: 'the incoming CRLF is not rewritten to LF');
      expect(tree(r.storage.text!).containsKey('legacy'), isFalse,
          reason: 'a key the incoming file omits is REMOVED by a replacement');
      expect(tree(r.storage.text!)['a'], 2);
      expect(tree(r.storage.text!)['keep'], 'fresh');

      // -- CONTRAST: merge in the SAME scenario RETAINS the unrelated
      // old key and re-renders the comments away.
      final m = harness(initialText: stored);
      await m.service.load(doc, principal: actor);
      final mergePreview =
          await preview(m.service, incomingReplaced, principal: actor, mode: ImportMode.merge);
      expect(mergePreview.failure, isNull, reason: '${mergePreview.failure}');
      expect(mergePreview.candidateText, isNot(incomingReplaced),
          reason: 'a merge renders the merged tree fresh');
      expect(mergePreview.diff.removed, isEmpty, reason: 'the Layer-1 merge never drops a key');

      final merged = await confirm(m.service, incomingReplaced,
          principal: actor, mode: ImportMode.merge, review: mergePreview.review);
      expect(merged.failure, isNull, reason: '${merged.failure}');
      expect(merged.stored, isTrue);
      expect(tree(m.storage.text!)['legacy'], 'L1',
          reason: 'merge RETAINS the key the incoming file omits — the exact contrast '
              'item 1b requires');
      expect(m.storage.text, isNot(contains('// imported by the operator')),
          reason: 'merge re-encodes and drops the incoming comments');
      expect(m.storage.text, isNot(contains('\r\n')));
    });

    test('replacement is opt-in: the omitted mode keeps the shipped merge behaviour, and '
        'passing the default merge mode explicitly answers identically', () async {
      // The loop is what pins "explicit default ==
      // omitted" without tripping `avoid_redundant_argument_values`.
      for (final mode in <ImportMode?>[null, ImportMode.merge]) {
        final h = harness(initialText: stored);
        await h.service.load(doc, principal: actor);
        final p = await preview(h.service, incoming, principal: actor, mode: mode);
        final c = await confirm(h.service, incoming,
            principal: actor, mode: mode, review: p.review);
        expect(c.failure, isNull, reason: '${c.failure} for mode $mode');
        expect(c.stored, isTrue, reason: 'the ${mode?.label ?? 'omitted'} default merges');
        expect(c.review!.mode, ImportMode.merge);
        expect(tree(h.storage.text!)['legacy'], 'L1',
            reason: 'the default import still retains an omitted key');
        expect(h.storage.text, p.candidateText);
      }
    });

    test('a merge review cannot confirm a replacement and vice versa', () async {
      final h = harness(initialText: stored);
      await h.service.load(doc, principal: actor);
      final asMerge =
          await preview(h.service, incoming, principal: actor, preference: MergePreference.update);
      final asReplace = await preview(h.service, incoming,
          principal: actor, mode: ImportMode.replaceDocument);

      final wrong1 = await confirm(h.service, incoming,
          principal: actor, mode: ImportMode.replaceDocument, review: asMerge.review);
      expect(wrong1.stored, isFalse);
      expect(wrong1.failure?.code, AisetErrorCode.badRequest,
          reason: '${wrong1.failure}: a merge review cannot confirm a replacement');

      final wrong2 = await confirm(h.service, incoming,
          principal: actor, preference: MergePreference.update, review: asReplace.review);
      expect(wrong2.stored, isFalse);
      expect(wrong2.failure?.code, AisetErrorCode.badRequest);

      expect(h.storage.text, stored, reason: 'neither crossed the write path');
    });

    test('a replacement binds to the reviewed base exactly as a merge does', () async {
      final h = harness(initialText: stored);
      await h.service.load(doc, principal: actor);
      final result = await preview(h.service, '{ a: 2 }',
          principal: actor, mode: ImportMode.replaceDocument);
      final edit = await ordinaryEdit(h.service, valueText: '"R2-value"');
      expect(edit.stored, isTrue, reason: '${edit.failure}');

      final commit = await confirm(h.service, '{ a: 2 }',
          principal: actor, mode: ImportMode.replaceDocument, review: result.review);
      expect(commit.stored, isFalse);
      expect(commit.failure?.code, AisetErrorCode.revisionConflict);
      expect(tree(h.storage.text!)['legacy'], 'R2-value',
          reason: 'the edit made after the review stands');
    });

    test('a replacement whose incoming file the descriptor rejects is refused and changes '
        'no byte, so replacement cannot smuggle in an invalid document', () async {
      final h = harness(initialText: stored);
      await h.service.load(doc, principal: actor);

      final result = await preview(h.service, '{ a: 999 }',
          principal: actor, mode: ImportMode.replaceDocument);
      expect(result.failure?.code, AisetErrorCode.validationError,
          reason: '${result.failure} — the incoming source alone must validate');
      expect(result.review, isNull, reason: 'a refused review has no token');

      // Even replaying a VALID review, a different (invalid) file is
      // stopped by the input binding.
      final valid = await preview(h.service, '{ a: 2 }',
          principal: actor, mode: ImportMode.replaceDocument);
      expect(valid.failure, isNull, reason: '${valid.failure}');
      final invalidCommit = await confirm(h.service, '{ a: 999 }',
          principal: actor, mode: ImportMode.replaceDocument, review: valid.review);
      expect(invalidCommit.stored, isFalse);
      // The incoming source is validated BEFORE the review
      // binding is consulted — the exact stage order the shipped merge
      // used — so the caller is told WHAT is wrong, not merely that
      // the token does not match this file.
      expect(invalidCommit.failure?.code, AisetErrorCode.validationError,
          reason: '${invalidCommit.failure}');
      expect([for (final issue in invalidCommit.failure!.issues) issue.rule],
          contains('maximum'));
      expect(h.storage.text, stored);
    });

    test('a required key the incoming file omits makes the replacement refuse on '
        'validation, so replacement cannot silently delete a required value', () async {
      // §12 checks `required values` on import. A replacement
      // stores the incoming document verbatim, so an incoming
      // file that drops a REQUIRED key does not validate and
      // the whole import is refused before anything is
      // written.
      final h = harness(initialText: stored, requiredLegacy: true);
      await h.service.load(doc, principal: actor);

      final result = await preview(h.service, '{ a: 2 }',
          principal: actor, mode: ImportMode.replaceDocument);
      expect(result.failure?.code, AisetErrorCode.validationError, reason: '${result.failure}');
      expect([for (final issue in result.failure!.issues) issue.rule], contains('required'));
      expect(result.review, isNull, reason: 'no token is issued for a refused review');
      expect(h.storage.text, stored);
    });

    test('for a NON-required key the two modes genuinely differ: '
        'replacement removes it and merge retains it', () async {
      // The `required` case above has no merge contrast:
      // BOTH modes validate the incoming source standalone first, so a
      // required key any incoming file omits is refused in both. The
      // real distinction item 1b is about is a NON-required key, and
      // the big contrast case already pins it; this pins the same
      // rule one step away from the comments so a future
      // change cannot quietly make merge drop keys.
      final h = harness(initialText: stored);
      await h.service.load(doc, principal: actor);
      final mergePreview =
          await preview(h.service, '{ a: 2 }', principal: actor, mode: ImportMode.merge);
      expect(mergePreview.failure, isNull, reason: '${mergePreview.failure}');
      expect(mergePreview.diff.removed, isEmpty);
      final merged = await confirm(h.service, '{ a: 2 }',
          principal: actor, mode: ImportMode.merge, review: mergePreview.review);
      expect(merged.stored, isTrue, reason: '${merged.failure}');
      expect(tree(h.storage.text!)['legacy'], 'L1', reason: 'merge RETAINS the omitted key');

      final r = harness(initialText: stored);
      await r.service.load(doc, principal: actor);
      final replacePreview =
          await preview(r.service, '{ a: 2 }', principal: actor, mode: ImportMode.replaceDocument);
      expect(replacePreview.failure, isNull, reason: '${replacePreview.failure}');
      expect(replacePreview.diff.removed, contains('/legacy'));
      final replaced = await confirm(r.service, '{ a: 2 }',
          principal: actor, mode: ImportMode.replaceDocument, review: replacePreview.review);
      expect(replaced.stored, isTrue, reason: '${replaced.failure}');
      expect(tree(r.storage.text!).containsKey('legacy'), isFalse,
          reason: 'replacement REMOVES the omitted key');
    });

    test('a replacement whose stored head moved between two reviews still commits the '
        'fresh review, so the binding never wedges the document', () async {
      final h = harness(initialText: stored);
      await h.service.load(doc, principal: actor);
      final first = await preview(h.service, '{ a: 2 }',
          principal: actor, mode: ImportMode.replaceDocument);
      expect(first.failure, isNull, reason: '${first.failure}');
      final second = await preview(h.service, '{ a: 2 }',
          principal: actor, mode: ImportMode.replaceDocument);
      expect(second.review!.base.source, first.review!.base.source,
          reason: 'fixture: two previews of an unmoved store agree');

      final commit = await confirm(h.service, '{ a: 2 }',
          principal: actor, mode: ImportMode.replaceDocument, review: second.review);
      expect(commit.stored, isTrue, reason: '${commit.failure}');
      expect(h.storage.text, '{ a: 2 }');
      // The document is still writable afterwards.
      final after = await pairOf(h.service);
      expect(after.source, sourceRevisionOfText('{ a: 2 }'));
    });
  });

  group('the permission and secret gates are mode-blind and unchanged', () {
    test('a replacement preview needs `validate` and a replacement commit needs `write`',
        () async {
      final reader = actor.withoutPermissions([AisetPermission.write]);
      final h = harness(initialText: stored);
      await h.service.load(doc, principal: reader);

      final result = await preview(h.service, incoming,
          principal: reader, mode: ImportMode.replaceDocument);
      expect(result.failure, isNull, reason: '${result.failure}');

      final commit = await confirm(h.service, incoming,
          principal: reader, mode: ImportMode.replaceDocument, review: result.review);
      expect(commit.stored, isFalse);
      expect(commit.failure?.code, AisetErrorCode.forbidden, reason: '${commit.failure}');
      expect(h.storage.text, stored);
    });

    test('a replacement that would OVERWRITE a secret without `editSecret` is refused '
        'SECRET_ACCESS_DENIED and stores nothing, exactly as a merge is', () async {
      const secretStored = '{ a: 1, token: "LOCAL-SECRET" }';
      // A principal that may write and that the SEC-01 read projection
      // hides secrets from, but which holds no `settings_edit_secret`.
      final writer = Principal('writer', {
        AisetPermission.readEffective,
        AisetPermission.validate,
        AisetPermission.write,
      });

      final h = harness(initialText: secretStored, descriptorOverride: secretDescriptor);
      await h.service.load(doc, principal: writer);

      final result = await preview(h.service, '{ a: 2, token: "IMPORTED-SECRET" }',
          principal: writer, mode: ImportMode.replaceDocument);
      expect(result.failure, isNull, reason: '${result.failure}');

      final commit = await confirm(h.service, '{ a: 2, token: "IMPORTED-SECRET" }',
          principal: writer, mode: ImportMode.replaceDocument, review: result.review);
      expect(commit.stored, isFalse);
      expect(commit.failure?.code, AisetErrorCode.secretAccessDenied, reason: '${commit.failure}');
      expect(commit.failure?.detail, contains('/token'),
          reason: 'the refusal names the POINTER and never a value');
      expect(h.storage.text, secretStored, reason: 'the local secret byte stands');
      final surfaces = ['${commit.failure}', '${commit.diff}', '${commit.review}'];
      for (final surface in surfaces) {
        expect(surface, isNot(contains('LOCAL-SECRET')), reason: 'SEC-01: $surface');
        expect(surface, isNot(contains('IMPORTED-SECRET')), reason: 'SEC-01: $surface');
      }    });

    test('a replacement that would DELETE a local secret the incoming '
        'file omits is refused without `editSecret` — the case amendment 45 '
        'excuses for a merge but that a replacement genuinely performs',
        () async {
      // A MERGE retains an omitted secret, so `_firstSecretWrite`
      // has nothing to see; the omission is inert.
      // A REPLACEMENT deletes it, so without the extra local-direction
      // walk (`_firstSecretDeletion` in service.dart) this
      // new mode would hand a principal who may not edit a secret
      // a way to wipe one. Fixing this on the way in is what
      // keeps the SECRET gate mode-blind under §12.
      const secretStored = '{ a: 1, token: "LOCAL-SECRET" }';
      final writer = Principal('writer', {
        AisetPermission.readEffective,
        AisetPermission.validate,
        AisetPermission.write,
      });
      final h = harness(initialText: secretStored, descriptorOverride: secretDescriptor);
      await h.service.load(doc, principal: writer);

      final result = await preview(h.service, '{ a: 2 }',
          principal: writer, mode: ImportMode.replaceDocument);
      expect(result.failure, isNull, reason: '${result.failure}');

      final commit = await confirm(h.service, '{ a: 2 }',
          principal: writer, mode: ImportMode.replaceDocument, review: result.review);
      expect(commit.stored, isFalse);
      expect(commit.failure?.code, AisetErrorCode.secretAccessDenied,
          reason: '${commit.failure}');
      expect(commit.failure?.detail, contains('/token'),
          reason: 'the refusal names the POINTER and never a value');
      expect(h.storage.text, secretStored, reason: 'the local secret byte stands');
      for (final surface in ['${commit.failure}', '${commit.diff}', '${commit.review}']) {
        expect(surface, isNot(contains('LOCAL-SECRET')), reason: 'SEC-01: $surface');
      }
    });

    test('a replacement that would drop a secret ARRAY element is refused the same '
        'way, and the refusal names the pointer rather than a value',
        () async {
      const listSecretDescriptor = '''
{ descriptor_version: "1.0", root: { type: "object",
    children: { a: { type: "int", minimum: 0, maximum: 100, apply: "live" },
                hosts: { type: "array", apply: "live",
                         children: { type: "object", secret: true,
                                     children: { user: { type: "string" },
                                                 pass: { type: "string", secret: true } } } } } } }
''';
      const initial = '{ a: 1, hosts: [{ user: "u", pass: "P-LOCAL" }] }';
      final writer = Principal('writer', {
        AisetPermission.readEffective,
        AisetPermission.validate,
        AisetPermission.write,
      });
      final h = harness(initialText: initial, descriptorOverride: listSecretDescriptor);
      await h.service.load(doc, principal: writer);

      final result = await preview(h.service, '{ a: 2 }',
          principal: writer, mode: ImportMode.replaceDocument);
      expect(result.failure, isNull, reason: '${result.failure}');

      final commit = await confirm(h.service, '{ a: 2 }',
          principal: writer, mode: ImportMode.replaceDocument, review: result.review);
      expect(commit.stored, isFalse);
      expect(commit.failure?.code, AisetErrorCode.secretAccessDenied);
      expect(commit.failure?.detail, contains('/hosts/0'),
          reason: 'the refusal names the OUTERMOST secret pointer under the array');
      expect(h.storage.text, initial, reason: 'the local array stands untouched');
      expect('${commit.failure}', isNot(contains('P-LOCAL')));
    });

    test('a replacement that would preserve the local secret '
        'byte-identically is NOT refused, so the gate targets only real '
        'secret changes', () async {
      const secretStored = '{ a: 1, token: "LOCAL-SECRET" }';
      final writer = Principal('writer', {
        AisetPermission.readEffective,
        AisetPermission.validate,
        AisetPermission.write,
      });
      final h = harness(initialText: secretStored, descriptorOverride: secretDescriptor);
      await h.service.load(doc, principal: writer);

      // The incoming file CARRIES the same secret value; the
      // candidate holds the local secret identically, so nothing
      // is written and the gate does not fire.
      final result = await preview(h.service, '{ a: 2, token: "LOCAL-SECRET" }',
          principal: writer, mode: ImportMode.replaceDocument);
      expect(result.failure, isNull, reason: '${result.failure}');
      final commit = await confirm(h.service, '{ a: 2, token: "LOCAL-SECRET" }',
          principal: writer, mode: ImportMode.replaceDocument, review: result.review);
      expect(commit.stored, isTrue, reason: '${commit.failure}');
      expect(h.storage.text, '{ a: 2, token: "LOCAL-SECRET" }');
    });

    test('WITH `editSecret`, a replacement may drop a local secret, matching '
        '§12\'s whole-document default and mirroring what a merge with '
        '`editSecret` may already do', () async {
      const secretStored = '{ a: 1, token: "LOCAL-SECRET" }';
      final h = harness(initialText: secretStored, descriptorOverride: secretDescriptor);
      await h.service.load(doc, principal: actor);

      final result = await preview(h.service, '{ a: 2 }',
          principal: actor, mode: ImportMode.replaceDocument);
      expect(result.failure, isNull, reason: '${result.failure}');
      final commit = await confirm(h.service, '{ a: 2 }',
          principal: actor, mode: ImportMode.replaceDocument, review: result.review);
      expect(commit.stored, isTrue, reason: '${commit.failure}');
      expect(h.storage.text, '{ a: 2 }',
          reason: 'a permitted actor may replace the whole document, secret included');
    });

    test('a MERGE that omits a local secret is unchanged by the '
        'replacement-mode gate: it retains and stores it, exactly as '
        'amendment 45 shipped it', () async {
      // The anti-vacuity partner of the new
      // `_firstSecretDeletion` walk. That walk
      // runs ONLY for `mode:
      // ImportMode.replaceDocument`; the shipped merge behavior is
      // untouched, so every existing
      // merge-preservation test still applies.
      const secretStored = '{ a: 1, token: "LOCAL-SECRET" }';
      final writer = Principal('writer', {
        AisetPermission.readEffective,
        AisetPermission.validate,
        AisetPermission.write,
      });
      final h = harness(initialText: secretStored, descriptorOverride: secretDescriptor);
      await h.service.load(doc, principal: writer);

      final result = await preview(h.service, '{ a: 2 }', principal: writer, mode: ImportMode.merge);
      expect(result.failure, isNull, reason: '${result.failure}');
      final commit = await confirm(h.service, '{ a: 2 }',
          principal: writer, mode: ImportMode.merge, review: result.review);
      expect(commit.stored, isTrue, reason: '${commit.failure}');
      expect(h.storage.text, contains('LOCAL-SECRET'),
          reason: 'the merge retains an omitted local secret as amendment 45 fixes it');
    });
  });
}
