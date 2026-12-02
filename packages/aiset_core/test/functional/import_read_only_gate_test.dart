/// Finding R-P1-01 (CRITICAL): `SPEC.md` §12 lists the
/// `read_only` boundary among the things "checked on import", yet
/// the import path had no analogue of the staged-write gate
/// `authorization.dart` runs (`_authorizeWrite` refuses a change to a
/// stored `read_only` node with `FORBIDDEN`). Both `ImportMode.merge`
/// and the new `ImportMode.replaceDocument` could silently OVERWRITE a
/// `read_only` value, and `replaceDocument` — which genuinely removes what
/// the incoming file omits — could additionally DELETE one.
///
/// What is pinned here, through the PUBLIC service API only:
///
///  * a MERGE that would OVERWRITE a stored `read_only` value
///    is refused `FORBIDDEN`, stores nothing and notifies nobody;
///  * a `replaceDocument` that OVERWRITES a stored `read_only` value is
///    refused `FORBIDDEN`;
///  * a `replaceDocument` that OMITS (deletes) a stored `read_only` key is
///    refused `FORBIDDEN` — the NEW deletion capability §12 line
///    339-340 protects;
///  * a MERGE does NOT refuse the omission of a `read_only` key:
///    amendment 45's Layer-1 merge never drops a key, so base-priority
///    RETAINS the stored `read_only` value (the candidate holds it
///    identically and the import commits), while update-priority
///    OVERWRITES it and that genuine change IS refused;
///  * `read_only` INHERITS: a leaf descendant of a `read_only` object
///    ancestor is itself `read_only`, and the refusal names the OUTERMOST
///    protected pointer;
///  * a candidate that leaves the `read_only` position byte-identical
///    is NOT refused, so the gate targets only real changes;
///  * the refusal detail is POINTER-ONLY and never carries the
///    protected value's bytes (SEC-01 value-free discipline);
///  * the gate is not a permission: even `Principal.demo()` (every permission,
///    including `editSecret`) is refused — §12 "Import grants no additional
///    permissions".
///
/// Plus finding S-P1-06 (MEDIUM): a caller who passes
/// `preserveLocalSecrets: true` alongside `mode: ImportMode.replaceDocument`
/// asked for a merge option the replacement never consults, so
/// the flag was silently ignored. That combination is now a `BAD_REQUEST`
/// (a nonsensical parameter pair, NOT a permission question), pointing at
/// §12's restriction of the §49 secret pass to merged imports.
///
/// Hermetic: memory storage, no fixture, no baseline, no
/// Python. Every case is a deterministic sequential
/// preview/confirm over one store through the public API.
library;

import 'package:aiset_core/aiset_core.dart';
import 'package:test/test.dart';

/// The document id every case registers under.
const String doc = 'cfg';

/// The protected scalar value. The literal
/// `RO-VALUE-TOPSECRET` is the "must never appear in a refusal"
/// witness for SEC-01.
const String roStored = 'RO-VALUE-TOPSECRET';

/// A descriptor with:
///  * `a` — a writable int (the "everything else is fine" control),
///  * `ro` — a top-level `read_only` string (the overwrite/deletion target),
///  * `roObj` — a `read_only` OBJECT ancestor with an `inner` int leaf, so
///    a change to `/roObj/inner` must be caught as the inherited
///    `read_only` at `/roObj`,
///  * `keep` — a writable string, so a replacement can change one key
///    while holding `ro` identical.
const String descriptor = '''
{ descriptor_version: "1.0", root: { type: "object",
    children: {
      a: { type: "int", minimum: 0, maximum: 100, apply: "live" },
      ro: { type: "string", read_only: true, max_length: 64, apply: "live" },
      roObj: { type: "object", read_only: true, apply: "live",
               children: { inner: { type: "int", minimum: 0, maximum: 10 } } },
      keep: { type: "string", max_length: 32, apply: "live" } } } }
''';

/// The stored document every case starts from.
const String stored = '{ a: 1, ro: "$roStored", roObj: { inner: 3 }, keep: "old" }';

/// The service over one memory store, plus the store and the delivered
/// subscriber events.
({AisetService service, AisetMemoryStorage storage, List<ChangeEvent> delivered}) harness() {
  final storage = AisetMemoryStorage(initialText: stored);
  final delivered = <ChangeEvent>[];
  final service = AisetService()
    ..register(AisetDocumentRegistration(
      documentId: doc,
      storage: storage,
      descriptorSource: descriptor,
    ));
  service.subscribe(doc, const ['/a', '/ro', '/roObj', '/keep'], delivered.add,
      principal: Principal.demo());
  return (service: service, storage: storage, delivered: delivered);
}

/// The fully-permitted principal: read_only is not a permission, so even this
/// principal must be refused.
final Principal actor = Principal.demo();

/// Previews [source] under [mode]/[preference]. Both are nullable: an
/// omitted [mode] is the merge default and an omitted [preference] is
/// base, expressed by a call site that DROPS the argument (the
/// `avoid_redundant_argument_values` lint forbids passing the default
/// explicitly).
Future<AisetImportResult> preview(
  AisetService service,
  String source, {
  ImportMode? mode,
  MergePreference? preference,
}) {
  if (mode == null) {
    return service.importDocument(doc, source,
        principal: actor,
        preference: preference ?? MergePreference.base,
        dryRun: true);
  }
  return service.importDocument(doc, source,
      principal: actor,
      mode: mode,
      preference: preference ?? MergePreference.base,
      dryRun: true);
}

/// Confirms a prior preview of [source]. See [preview] for the nullable-arg
/// convention.
Future<AisetImportResult> confirm(
  AisetService service,
  String source, {
  required AisetImportReview review,
  ImportMode? mode,
  MergePreference? preference,
}) {
  if (mode == null) {
    return service.importDocument(doc, source,
        principal: actor,
        review: review,
        preference: preference ?? MergePreference.base);
  }
  return service.importDocument(doc, source,
      principal: actor,
      mode: mode,
      review: review,
      preference: preference ?? MergePreference.base);
}

/// A preview + confirm round trip in [mode], returning the commit
/// answer (the shape every overwrite/deletion case asserts). See [preview]
/// for the nullable-arg convention.
Future<AisetImportResult> reviewAndCommit(
  AisetService service,
  String source, {
  ImportMode? mode,
  MergePreference? preference,
}) async {
  final previewResult = await preview(service, source, mode: mode, preference: preference);
  expect(previewResult.review, isNotNull, reason: 'preview must issue a review token');
  return confirm(service, source, review: previewResult.review!, mode: mode,
      preference: preference);
}

void main() {
  group('R-P1-01: a MERGE that changes a stored read_only value is refused', () {
    test('update-priority merge overwriting a read_only value → FORBIDDEN, nothing stored, '
        'nothing notified', () async {
      final h = harness();
      final result = await reviewAndCommit(h.service, '{ a: 2, ro: "ATTACKER", roObj: { inner: 3 } }',
          mode: ImportMode.merge, preference: MergePreference.update);

      expect(result.stored, isFalse);
      expect(result.failure?.code, AisetErrorCode.forbidden, reason: '${result.failure}');
      expect(h.storage.text, stored, reason: 'the read_only byte stands untouched');
      expect(h.delivered, isEmpty, reason: 'a pre-commit refusal notifies nobody');
    });

    test('base-priority merge whose incoming file differs on read_only RETAINS the stored '
        'value and commits (base-priority writes nothing at the protected pointer)', () async {
      final h = harness();
      // base-priority: the stored document is the merge base and wins the
      // collision, so `/ro` resolves back to the stored value byte-for-byte —
      // the candidate does NOT change the protected pointer, so the
      // gate must not fire.
      final result = await reviewAndCommit(h.service, '{ a: 2, ro: "IGNORED", roObj: { inner: 3 } }',
          mode: ImportMode.merge, preference: MergePreference.base);

      expect(result.failure, isNull, reason: '${result.failure}');
      expect(result.stored, isTrue);
      expect(h.storage.text, contains('"$roStored"'),
          reason: 'base-priority keeps the stored read_only value');
    });

    test('a merge that OMITS a read_only key is refused only when it changes a value, not on '
        'omission: base-priority omission retains and commits', () async {
      final h = harness();
      // The incoming file drops `ro` entirely. A merge NEVER drops a key
      // (amendment 45), so base-priority retains the stored `ro`
      // identically — no protected change, no refusal.
      final result = await reviewAndCommit(h.service, '{ a: 2, roObj: { inner: 3 } }',
          mode: ImportMode.merge, preference: MergePreference.base);

      expect(result.failure, isNull, reason: 'retention is not a change: ${result.failure}');
      expect(result.stored, isTrue);
      expect(h.storage.text, contains('"$roStored"'),
          reason: 'the merge retained the omitted read_only key exactly as §49 fixes it');
    });

    test('a merge that changes NOTHING at a read_only pointer commits cleanly', () async {
      final h = harness();
      // The incoming file only touches the writable
      // `keep`; `/ro` and `/roObj/inner` are RETAINED identically
      // (a merge never drops a key), so no read_only pointer changes and the
      // gate must not fire. Update-priority so the `keep` collision
      // actually resolves to the incoming value.
      final result = await reviewAndCommit(h.service, '{ keep: "fresh" }',
          mode: ImportMode.merge, preference: MergePreference.update);

      expect(result.failure, isNull, reason: '${result.failure}');
      expect(result.stored, isTrue);
      expect(h.storage.text, contains('"$roStored"'));
      expect(h.storage.text, contains('fresh'));
    });
  });

  group('R-P1-01: replaceDocument refuses read_only OVERWRITE and DELETION alike', () {
    test('replaceDocument overwriting a read_only value → FORBIDDEN, nothing stored, nothing '
        'notified', () async {
      final h = harness();
      final result = await reviewAndCommit(h.service,
          '{ a: 2, ro: "REPLACED", roObj: { inner: 3 }, keep: "n" }',
          mode: ImportMode.replaceDocument);

      expect(result.stored, isFalse);
      expect(result.failure?.code, AisetErrorCode.forbidden, reason: '${result.failure}');
      expect(result.failure?.detail, contains('/ro'));
      expect(h.storage.text, stored);
      expect(h.delivered, isEmpty);
    });

    test('replaceDocument OMITTING a read_only key (the deletion case) → FORBIDDEN', () async {
      final h = harness();
      // The incoming file is a complete, valid document that simply
      // does not carry `ro`. A replacement removes it, which is
      // the NEW destructive capability §12 line 339-340 protects.
      final result = await reviewAndCommit(h.service, '{ a: 2, roObj: { inner: 3 } }',
          mode: ImportMode.replaceDocument);

      expect(result.stored, isFalse);
      expect(result.failure?.code, AisetErrorCode.forbidden, reason: '${result.failure}');
      expect(result.failure?.detail, contains('/ro'), reason: 'the pointer is named: ${result.failure}');
      expect(h.storage.text, stored, reason: 'the read_only key is not destroyed');
      expect(h.delivered, isEmpty);
    });

    test('replaceDocument that drops a read_only OBJECT ancestor is refused', () async {
      final h = harness();
      final result = await reviewAndCommit(h.service, '{ a: 2, ro: "$roStored" }',
          mode: ImportMode.replaceDocument);

      expect(result.stored, isFalse);
      expect(result.failure?.code, AisetErrorCode.forbidden);
      expect(result.failure?.detail, contains('/roObj'));
      expect(h.storage.text, stored);
    });

    test('replaceDocument that CARRIES the read_only value identically and changes a writable key '
        'commits, so the gate targets only real read_only changes', () async {
      final h = harness();
      final result = await reviewAndCommit(h.service,
          '{ a: 9, ro: "$roStored", roObj: { inner: 3 }, keep: "brand-new" }',
          mode: ImportMode.replaceDocument);

      expect(result.failure, isNull, reason: '${result.failure}');
      expect(result.stored, isTrue);
      expect(h.storage.text, contains('"$roStored"'), reason: 'the read_only value survived verbatim');
      expect(h.storage.text, contains('brand-new'));
      expect(h.delivered, hasLength(1), reason: 'a real commit notifies exactly once');
    });
  });

  group('R-P1-01: read_only inheritance and value-free refusal', () {
    test('a read_only OBJECT ancestor makes its LEAF descendant read_only (inherited)',
        () async {
      final h = harness();
      // `/roObj` is read_only and the compiler INHERITS it into `/roObj/inner`;
      // changing only the inner leaf is a read_only violation, and the outermost
      // protected pointer `/roObj` is what is named.
      final result = await reviewAndCommit(h.service,
          '{ a: 1, ro: "$roStored", roObj: { inner: 7 }, keep: "old" }',
          mode: ImportMode.replaceDocument);

      expect(result.stored, isFalse);
      expect(result.failure?.code, AisetErrorCode.forbidden);
      expect(result.failure?.detail, contains('/roObj'),
          reason: 'the OUTERMOST read_only pointer is named: ${result.failure}');
      expect(h.storage.text, stored);
    });

    test('the refusal detail and every reported surface are value-free (SEC-01)',
        () async {
      final h = harness();
      final result = await reviewAndCommit(h.service, '{ a: 2, roObj: { inner: 3 } }',
          mode: ImportMode.replaceDocument);

      expect(result.failure?.code, AisetErrorCode.forbidden);
      for (final surface in [
        '${result.failure}',
        '${result.failure?.detail}',
        '${result.diff}',
        '${result.candidateText}',
        '${result.review}',
      ]) {
        expect(surface, isNot(contains(roStored)), reason: 'SEC-01 value leak in: $surface');
      }
      expect(result.failure?.detail, contains('/ro'), reason: 'the pointer IS named');
    });

    test('read_only is not a permission: even the fully-permitted demo principal is refused',
        () async {
      // The `actor` here is Principal.demo() and holds editSecret etc.;
      // §12 "Import grants no additional permissions", and `read_only` is
      // nobody's to change, so no permission turns the gate off.
      final h = harness();
      final result = await reviewAndCommit(h.service, '{ a: 2, roObj: { inner: 3 } }',
          mode: ImportMode.replaceDocument);
      expect(actor.has(AisetPermission.write), isTrue, reason: 'demo principal can write');
      expect(result.failure?.code, AisetErrorCode.forbidden);
    });

    test('a read_only dry-run preview is NOT gated (it stores nothing), matching the '
        'shipped secret-boundary rule', () async {
      final h = harness();
      // A preview that would change a read_only value still
      // answers its candidate: it commits nothing, so the gate (a COMMIT
      // gate, `!dryRun`) does not fire on it — the same discipline the secret
      // write gate ships with.
      final result =
          await preview(h.service, '{ a: 2, roObj: { inner: 3 } }', mode: ImportMode.replaceDocument);
      expect(h.storage.text, stored, reason: 'a preview never writes');
      expect(result.review, isNotNull);
    });
  });

  group('S-P1-06: preserveLocalSecrets is a nonsensical option for replaceDocument', () {
    test('preserveLocalSecrets:true + mode:replaceDocument → BAD_REQUEST, nothing stored',
        () async {
      final h = harness();
      final result = await h.service.importDocument(doc, '{ a: 2, ro: "$roStored", roObj: { inner: 3 } }',
          principal: actor, mode: ImportMode.replaceDocument, preserveLocalSecrets: true);

      expect(result.stored, isFalse);
      expect(result.failure?.code, AisetErrorCode.badRequest, reason: '${result.failure}');
      expect(h.storage.text, stored);
      expect(h.delivered, isEmpty);
    });

    test('the BAD_REQUEST detail names the combination and points at §12', () async {
      final h = harness();
      final result = await h.service.importDocument(doc, '{ a: 2, ro: "$roStored", roObj: { inner: 3 } }',
          principal: actor, mode: ImportMode.replaceDocument, preserveLocalSecrets: true);

      final detail = '${result.failure}';
      expect(detail, contains('preserveLocalSecrets'));
      expect(detail, contains(ImportMode.replaceDocument.label));
      expect(detail, contains('§12'), reason: 'the refusal points at the governing clause');
    });

    test('the flag is still accepted for a merge (no regression): same flag, merge mode, '
        'passes the parameter check', () async {
      final h = harness();
      // readSecret is held by Principal.demo, so the merge reaches the
      // candidate stage rather than the readSecret permission
      // refusal, and this test's target — the S-P1-06 BAD_REQUEST — is NOT
      // raised for merge.
      // The mode is OMITTED here: merge is the default and the
      // `avoid_redundant_argument_values` lint forbids spelling it.
      final result = await h.service.importDocument(doc, '{ keep: "x" }',
          principal: actor, preserveLocalSecrets: true, dryRun: true);
      expect(result.failure?.code, isNot(AisetErrorCode.badRequest),
          reason: 'the new refusal is replacement-only: ${result.failure}');
    });
  });
}
