/// Finding F-A2-04 (spec gap on the §12 const boundary): `SPEC.md` §12
/// "Checked on import: … `read_only`, `const`, `secret` boundaries" makes
/// the `const` protection a WRITE rule an import cannot slip past.
/// The const-VALUE direction was already closed — the IO-04
/// re-validation refuses a candidate whose value at a const position
/// differs from the declared value, in BOTH modes (the shipped
/// `MERGE change-const` / `REPLACE change-const` refusals). What stayed
/// open was the DELETION direction of the NEW
/// `ImportMode.replaceDocument`: an incoming file that simply OMITTED a
/// stored const-declared key used to delete it silently
/// (`stored=true`, final document without the key). A merge never drops a
/// key (amendment 45), so the hole and its gate are
/// replacement-only.
///
/// What is pinned here, through the PUBLIC service API only:
///
///  * a `replaceDocument` commit that OMITS a top-level const-declared key
///    is refused `FORBIDDEN`, stores nothing and notifies nobody;
///  * the refusal detail names the OUTERMOST offending POINTER and never
///    the const value (SEC-01 value-free discipline);
///  * a `replaceDocument` commit that CARRIES the const value
///    byte-identically commits normally — no false positive;
///  * a `replaceDocument` commit that omits a NON-const key commits —
///    the gate does not over-refuse an ordinary replacement deletion;
///  * a `replaceDocument` commit that keeps a const CONTAINER but drops
///    the const LEAF inside it is refused at the leaf pointer;
///  * a MERGE whose incoming file omits the const key RETAINS it
///    (amendment 45) and commits — the new mode-guarded block
///    never fires on merge.
///
/// The dry-run-preview-is-not-gated discipline is
/// already pinned in `import_read_only_gate_test.dart` and needs no
/// repeat here.
///
/// Hermetic: memory storage, no fixture, no baseline, no Python. Every
/// case is a deterministic sequential preview/confirm over one store
/// through the public API, mirroring `import_read_only_gate_test.dart`.
library;

import 'package:aiset_core/aiset_core.dart';
import 'package:test/test.dart';

/// The document id every case registers under.
const String doc = 'cfg';

/// The protected const value. The literal `42` is the "must never
/// appear in a refusal detail" witness for SEC-01.
const int constStored = 42;

/// A descriptor with:
///  * `a` — a writable int (the "everything else is fine" control),
///  * `c1` — a top-level `const`-declared int (the deletion target),
///  * `obj` — a writable object with a `const`-declared int leaf `c2`, so a
///    candidate that drops `/obj/c2` is refused at the const leaf pointer,
///  * `keep` — a writable string, so a replacement can change one key
///    while holding the const values identical.
const String descriptor = '''
{ descriptor_version: "1.0", root: { type: "object",
    children: {
      a:  { type: "int", minimum: 0, maximum: 100, apply: "live" },
      c1: { type: "int", const: 42, apply: "live" },
      obj: { type: "object", apply: "live",
             children: { c2: { type: "int", const: 42, apply: "live" } } },
      keep: { type: "string", max_length: 32, apply: "live" } } } }
''';

/// The stored document every case starts from: both const positions hold
/// their declared value.
const String stored = '{ a: 1, c1: 42, obj: { c2: 42 }, keep: "old" }';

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
  service.subscribe(doc, const ['/a', '/c1', '/obj', '/keep'], delivered.add,
      principal: Principal.demo());
  return (service: service, storage: storage, delivered: delivered);
}

/// The fully-permitted principal: const is not a permission, so even this
/// principal must be refused.
final Principal actor = Principal.demo();

/// Previews [source] under [mode]/[preference]. Both are nullable: an
/// omitted [mode] is the merge default and an omitted [preference] is
/// base, expressed by a call site that DROPS the argument (the
/// `avoid_redundant_argument_values` lint forbids passing the default
/// explicitly).
/// Previews [source] under [mode]/[preference]/[loadPreference]. All are
/// nullable: an omitted [mode] is the merge default, an
/// omitted [preference] is base and an omitted
/// [loadPreference] is `loaded`, each expressed by a call site that DROPS
/// the argument (the `avoid_redundant_argument_values` lint forbids passing
/// a default explicitly). The review binding compares the option
/// set, so a confirmation must replay the same [loadPreference].
Future<AisetImportResult> preview(
  AisetService service,
  String source, {
  ImportMode? mode,
  MergePreference? preference,
  LoadPreference? loadPreference,
}) {
  if (loadPreference != null) {
    if (mode == null) {
      return service.importDocument(doc, source,
          principal: actor,
          preference: preference ?? MergePreference.base,
          loadPreference: loadPreference,
          dryRun: true);
    }
    return service.importDocument(doc, source,
        principal: actor,
        mode: mode,
        preference: preference ?? MergePreference.base,
        loadPreference: loadPreference,
        dryRun: true);
  }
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
  LoadPreference? loadPreference,
}) {
  if (loadPreference != null) {
    if (mode == null) {
      return service.importDocument(doc, source,
          principal: actor,
          review: review,
          preference: preference ?? MergePreference.base,
          loadPreference: loadPreference);
    }
    return service.importDocument(doc, source,
        principal: actor,
        mode: mode,
        review: review,
        preference: preference ?? MergePreference.base,
        loadPreference: loadPreference);
  }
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
/// answer (the shape every deletion case asserts). See [preview] for the
/// nullable-arg convention.
Future<AisetImportResult> reviewAndCommit(
  AisetService service,
  String source, {
  ImportMode? mode,
  MergePreference? preference,
  LoadPreference? loadPreference,
}) async {
  final previewResult = await preview(service, source,
      mode: mode, preference: preference, loadPreference: loadPreference);
  expect(previewResult.review, isNotNull, reason: 'preview must issue a review token');
  return confirm(service, source,
      review: previewResult.review!,
      mode: mode,
      preference: preference,
      loadPreference: loadPreference);
}

void main() {
  group('F-A2-04: replaceDocument refuses to DELETE a const-declared key', () {
    test('replaceDocument OMITTING a top-level const key → FORBIDDEN, nothing stored, '
        'nothing notified', () async {
      final h = harness();
      // The incoming file is a complete, valid document that simply does
      // not carry `c1`. Before the gate this committed (stored=true) and
      // silently destroyed the const key.
      final result = await reviewAndCommit(h.service, '{ a: 2, obj: { c2: 42 } }',
          mode: ImportMode.replaceDocument);

      expect(result.stored, isFalse);
      expect(result.failure?.code, AisetErrorCode.forbidden, reason: '${result.failure}');
      expect(result.failure?.detail, contains('/c1'),
          reason: 'the outermost const pointer is named: ${result.failure}');
      // SEC-01 value-free discipline: the const value is
      // `42`; the detail names the POINTER and never the value.
      expect(result.failure?.detail, isNot(contains('42')),
          reason: 'SEC-01 value leak in: ${result.failure?.detail}');
      expect(h.storage.text, stored, reason: 'the const key is not destroyed');
      expect(h.delivered, isEmpty, reason: 'a pre-commit refusal notifies nobody');
    });

    test('replaceDocument dropping a NESTED const leaf is refused at the leaf pointer',
        () async {
      final h = harness();
      // The incoming file keeps the `obj` container but drops
      // its const leaf `c2` — the same "outermost short-circuit"
      // discipline as the read_only gate names `/obj/c2`.
      final result = await reviewAndCommit(h.service, '{ a: 2, c1: 42, obj: {} }',
          mode: ImportMode.replaceDocument);

      expect(result.stored, isFalse);
      expect(result.failure?.code, AisetErrorCode.forbidden, reason: '${result.failure}');
      expect(result.failure?.detail, contains('/obj/c2'));
      expect(h.storage.text, stored);
    });

    test('replaceDocument that KEEPS the const byte-identical and changes writable keys '
        'commits, so the gate targets only real const deletions', () async {
      final h = harness();
      final result = await reviewAndCommit(h.service,
          '{ a: 9, c1: 42, obj: { c2: 42 }, keep: "brand-new" }',
          mode: ImportMode.replaceDocument);

      expect(result.failure, isNull, reason: '${result.failure}');
      expect(result.stored, isTrue);
      expect(h.storage.text, contains('c1: 42'), reason: 'the const value survived verbatim');
      expect(h.storage.text, contains('brand-new'));
      expect(h.delivered, hasLength(1), reason: 'a real commit notifies exactly once');
    });

    test('replaceDocument that omits a NON-const key commits (the ordinary replacement '
        'deletion the gate must not over-refuse)', () async {
      final h = harness();
      // `keep` is a plain writable key; removing it with a
      // replacement is exactly what §12 says replacement does.
      final result = await reviewAndCommit(
          h.service, '{ a: 2, c1: 42, obj: { c2: 42 } }',
          mode: ImportMode.replaceDocument);

      expect(result.failure, isNull, reason: '${result.failure}');
      expect(result.stored, isTrue);
      expect(h.storage.text, isNot(contains('keep')), reason: 'the omitted plain key is gone');
      expect(h.storage.text, contains('c1: 42'), reason: 'the const stands');
    });
  });

  group('F-A2-04: MERGE is untouched by the gate (amendment 45 retains what is '
      'omitted)', () {
    test('a merge whose incoming file omits the const key RETAINS it and commits; the '
        'mode-guarded block does not fire', () async {
      final h = harness();
      // `loadPreference: existing` plus base preference puts the
      // stored tree in the winning layer, so the omitted
      // `c1` is RETAINED identically — the merge never drops a key and
      // the const boundary is not crossed.
      final result = await reviewAndCommit(h.service, '{ a: 2 }',
          mode: ImportMode.merge, loadPreference: LoadPreference.existing);

      expect(result.failure, isNull, reason: 'retention is not a deletion: ${result.failure}');
      expect(result.stored, isTrue);
      expect(h.storage.text, contains('c1: 42'),
          reason: 'the merge retained the omitted const key exactly as §49 fixes it');
      expect(h.storage.text, contains('c2: 42'));
    });
  });
}
