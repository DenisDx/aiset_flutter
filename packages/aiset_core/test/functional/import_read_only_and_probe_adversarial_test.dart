/// Adversarial REGRESSION LOCKS for the two backend fixes that close
/// `proposal_1.md` item 1: the §12 `read_only` import gate
/// (`_firstReadOnlyChange`) and the `replaceDocument` host-probe parity rung
/// (`_runProbes` inside `importDocument`, DECISION(import-probe-parity)).
///
/// Part 1 complements the fifteen cases shipped in
/// `import_read_only_gate_test.dart` with the shapes that file has no
/// coverage of: the ARRAY branch of the walk (`read_only` array
/// omission, positional rather than multiset equality, an
/// item-level `read_only` declaration that can only be caught by
/// index descent), value equality versus source-text equality,
/// adding a declared key INSIDE a protected subtree, the precedence of the
/// `read_only` and `secret` gates on one candidate, `loadPreference:
/// existing`, and a `read_only` key the stored document does not have yet.
///
/// Part 2 complements the six cases shipped in `import_probe_parity_test.dart`
/// by reading the CONTENT of the parity contract, which the shipped tests never
/// assert: the exact `changedPaths` list the probe receives versus the list the
/// commit reports (including the deleted positions of a replacement),
/// the merge half of that contract, the immutability of the trees handed to a
/// host callback, and what each probe failure SHAPE answers with — its own
/// `AisetFailure` code preserved into the result and the `rejected`
/// audit payload, a `Rejection`'s structured issues, the
/// `callbackTimeout` rung, and the refusal shape (no candidate echo,
/// empty diff, no `write`, no replayable review, no `operations` record).
///
/// One pinned discrepancy is called out in place below: the
/// `importDocument` probe comment claims a throwing probe "already
/// emits its own `callback_failed` audit through [CallbackRunner]", and it does
/// not (`CallbackRunner.call` reports only through `guarded`, which the probe
/// path does not use). The audit assertions pin the ACTUAL records.
///
/// Hermetic: memory storage, no fixture, no baseline, no Python. Every case is
/// a deterministic sequential preview/confirm through the PUBLIC service API.
library;

import 'package:aiset_core/aiset_core.dart';
import 'package:test/test.dart';

/// The document id every case registers under.
const String doc = 'cfg';

// ============ part 1 fixtures: the read_only gate ==========================

/// The protected scalar witness for the SEC-01 assertions.
const String roStored = 'RO-VALUE-TOPSECRET';

/// The protected secret witness for the SEC-01 precedence case.
const String secretStored = 'SEC-TOKEN-TOPSECRET';

/// A descriptor covering every shape the shipped gate tests miss.
///
///  * `a`, `keep` — writable controls.
///  * `ro` — a top-level `read_only` string (the shipped baseline shape).
///  * `roNum` — a `read_only` int, so the same value written differently can
///    be shown NOT to be a change.
///  * `roObj` — a `read_only` object with a declared, unseeded `extra` key.
///  * `arr` — a `read_only` ARRAY of ints (the array branch).
///  * `mix` — an OPEN array whose ITEM is `read_only` (index-level
///    protection, which only positional descent can name).
///  * `roSec` — a `read_only` object with a `secret` child (gate precedence).
const String roDescriptor = '''
{ descriptor_version: "1.0", root: { type: "object",
    children: {
      a: { type: "int", minimum: 0, maximum: 100, apply: "live" },
      keep: { type: "string", max_length: 32, apply: "live" },
      ro: { type: "string", read_only: true, max_length: 64, apply: "live" },
      roNum: { type: "int", read_only: true, minimum: 0, maximum: 1000, apply: "live" },
      roObj: { type: "object", read_only: true, apply: "live",
               children: { inner: { type: "int", minimum: 0, maximum: 10 },
                           extra: { type: "int", minimum: 0, maximum: 10 } } },
      arr: { type: "array", read_only: true, apply: "live", max_items: 8,
             children: { type: "int" } },
      mix: { type: "array", apply: "live", max_items: 8,
             children: { type: "int", read_only: true } },
      roSec: { type: "object", read_only: true, apply: "live",
               children: { token: { type: "string", secret: true, max_length: 32 },
                           n: { type: "int", minimum: 0, maximum: 9 } } } } } }
''';

/// The stored document every part-1 case starts from.
const String roStoredDoc =
    '{ a: 1, keep: "old", ro: "$roStored", roNum: 100, roObj: { inner: 3 }, '
    'arr: [1, 2], mix: [7, 8], roSec: { token: "$secretStored", n: 1 } }';

/// The fully-permitted principal. `read_only` is not a permission, so even
/// this principal is refused by the gate.
final Principal actor = Principal.demo();

/// A writer without either secret permission: the principal the secret gate
/// is actually about.
Principal get writerNoEditSecret => Principal(
  'w',
  AisetPermission.all.difference({
    AisetPermission.readSecret,
    AisetPermission.editSecret,
  }),
);

/// The part-1 service over one memory store, plus the store and the delivered
/// subscriber events.
({
  AisetService service,
  AisetMemoryStorage storage,
  List<ChangeEvent> delivered,
})
roHarness({
  String initialText = roStoredDoc,
  String descriptorSource = roDescriptor,
}) {
  final storage = AisetMemoryStorage(initialText: initialText);
  final delivered = <ChangeEvent>[];
  final service = AisetService()
    ..register(
      AisetDocumentRegistration(
        documentId: doc,
        storage: storage,
        descriptorSource: descriptorSource,
      ),
    );
  // `SubscriptionHandle.matches` overlaps by equality or a `/`-boundary
  // prefix, so `'/'` watches NOTHING but the root; a commit reports
  // top-level pointers.
  service.subscribe(
    doc,
    const ['/a', '/keep', '/ro', '/arr', '/mix'],
    delivered.add,
    principal: actor,
  );
  return (service: service, storage: storage, delivered: delivered);
}

/// The full part-1 candidate with every protected position held, so a case
/// varies only the one position it is about.
String candidate({
  String a = '1',
  String keep = '"old"',
  String ro = '"$roStored"',
  String roNum = '100',
  String roObj = '{ inner: 3 }',
  String arr = '[1, 2]',
  String mix = '[7, 8]',
  String roSec = '{ token: "$secretStored", n: 1 }',
}) =>
    '{ a: $a, keep: $keep, ro: $ro, roNum: $roNum, roObj: $roObj, '
    'arr: $arr, mix: $mix, roSec: $roSec }';

/// Previews [source] under the given options and confirms it, returning the
/// commit answer.
Future<AisetImportResult> reviewAndCommit(
  AisetService service,
  String source, {
  ImportMode? mode,
  MergePreference? preference,
  LoadPreference? loadPreference,
  Principal? principal,
}) async {
  final who = principal ?? actor;
  final preview = await service.importDocument(
    doc,
    source,
    principal: who,
    mode: mode ?? ImportMode.merge,
    preference: preference ?? MergePreference.base,
    loadPreference: loadPreference ?? LoadPreference.loaded,
    dryRun: true,
  );
  expect(
    preview.review,
    isNotNull,
    reason: 'preview must issue a review token: ${preview.failure}',
  );
  return service.importDocument(
    doc,
    source,
    principal: who,
    mode: mode ?? ImportMode.merge,
    preference: preference ?? MergePreference.base,
    loadPreference: loadPreference ?? LoadPreference.loaded,
    review: preview.review!,
  );
}

// ============ part 2 fixtures: the probe parity rung ====================

/// A descriptor with three writable live keys — the shipped probe harness.
const String plainDescriptor = '''
{ descriptor_version: "1.0", root: { type: "object",
    children: { a: { type: "int", minimum: 0, maximum: 100, apply: "live" },
                b: { type: "int", minimum: 0, maximum: 100, apply: "live" },
                c: { type: "string", max_length: 32, apply: "live" } } } }
''';

/// The stored document every part-2 case starts from.
const String plainStored = '{ a: 1, b: 1, c: "old" }';

/// The part-2 service over a fresh memory store, with the audit event names
/// and payloads collected and [probe] installed when given.
({
  AisetService service,
  AisetMemoryStorage storage,
  List<String> events,
  List<Map<String, Object?>> payloads,
})
probeHarness({ProbeCallback? probe, Duration? callbackTimeout}) {
  final storage = AisetMemoryStorage(initialText: plainStored);
  final events = <String>[];
  final payloads = <Map<String, Object?>>[];
  final service =
      AisetService(
        audit: (name, payload) {
          events.add(name);
          payloads.add(payload);
        },
        callbackTimeout: callbackTimeout,
      )..register(
        AisetDocumentRegistration(
          documentId: doc,
          storage: storage,
          descriptorSource: plainDescriptor,
        ),
      );
  if (probe != null) service.onProbeChanges(probe);
  return (
    service: service,
    storage: storage,
    events: events,
    payloads: payloads,
  );
}

/// Previews then confirms [source] under [mode]/[preference].
Future<AisetImportResult> probeCommit(
  AisetService service,
  String source, {
  required ImportMode mode,
  MergePreference preference = MergePreference.base,
}) async {
  final review = await service.importDocument(
    doc,
    source,
    principal: actor,
    mode: mode,
    preference: preference,
    dryRun: true,
  );
  return service.importDocument(
    doc,
    source,
    principal: actor,
    mode: mode,
    preference: preference,
    review: review.review,
  );
}

void main() {
  // =================== part 1: the read_only gate ===========================
  group('read_only over an ARRAY: the array branch of the walk', () {
    test('a replacement that OMITS a read_only ARRAY is refused as a deletion at /arr', () async {
      final h = roHarness();
      // The candidate holds every protected position EXCEPT `arr`, so the
      // outermost hit can only be the deleted array. The shipped deletion
      // case covered a scalar and an object ancestor; the array branch had
      // no deletion pin at all.
      final withoutArr =
          '{ a: 1, keep: "old", ro: "$roStored", roNum: 100, '
          'roObj: { inner: 3 }, mix: [7, 8], roSec: { token: "$secretStored", n: 1 } }';
      final result = await reviewAndCommit(
        h.service,
        withoutArr,
        mode: ImportMode.replaceDocument,
      );

      expect(result.stored, isFalse);
      expect(
        result.failure?.code,
        AisetErrorCode.forbidden,
        reason: '${result.failure}',
      );
      expect(
        result.failure?.detail,
        r"Path '/arr' is read-only",
        reason: 'the deleted ARRAY pointer is named: ${result.failure}',
      );
      expect(
        h.storage.text,
        roStoredDoc,
        reason: 'the protected array survives verbatim',
      );
      expect(h.delivered, isEmpty);
    });

    test('a read_only ARRAY is protected POSITIONALLY: the same multiset in a new order is '
        'a change, and an appended element is a change', () async {
      // Both refusals answer at `/arr`, which is only what the
      // array-descent branch can produce.
      final reordered = await reviewAndCommit(
        roHarness().service,
        candidate(arr: '[2, 1]'),
        mode: ImportMode.replaceDocument,
      );
      expect(
        reordered.failure?.code,
        AisetErrorCode.forbidden,
        reason: 'order is part of a read_only array: ${reordered.failure}',
      );
      expect(
        reordered.failure?.detail,
        r"Path '/arr' is read-only",
        reason: 'the exact outermost pointer is named: ${reordered.failure}',
      );

      final appended = await reviewAndCommit(
        roHarness().service,
        candidate(arr: '[1, 2, 3]'),
        mode: ImportMode.replaceDocument,
      );
      expect(
        appended.failure?.code,
        AisetErrorCode.forbidden,
        reason:
            'an added element mutates the read_only subtree: ${appended.failure}',
      );
      expect(
        appended.failure?.detail,
        r"Path '/arr' is read-only",
        reason: '${appended.failure}',
      );
    });

    test('an OPEN array whose ITEM is read_only is refused at the offending INDEX, for a '
        'shortened array and for a changed element alike', () async {
      // `/mix` itself is writable, so the protection can only come from the
      // ITEM declaration, i.e. only positional descent can name an index.
      final shortened = await reviewAndCommit(
        roHarness().service,
        candidate(mix: '[7]'),
        mode: ImportMode.replaceDocument,
      );
      expect(
        shortened.failure?.code,
        AisetErrorCode.forbidden,
        reason: '${shortened.failure}',
      );
      expect(
        shortened.failure?.detail,
        r"Path '/mix/1' is read-only",
        reason: 'the removed protected position is named: ${shortened.failure}',
      );

      final changed = await reviewAndCommit(
        roHarness().service,
        candidate(mix: '[9, 8]'),
        mode: ImportMode.replaceDocument,
      );
      expect(
        changed.failure?.code,
        AisetErrorCode.forbidden,
        reason: '${changed.failure}',
      );
      expect(
        changed.failure?.detail,
        r"Path '/mix/0' is read-only",
        reason: 'the changed protected position is named: ${changed.failure}',
      );
    });

    test('protected positions carried with the SAME VALUES in different source form are '
        'not a change, so the gate is a value comparison and not a byte comparison', () async {
      // (a) re-flowed arrays: a line break inside the list, a comment and
      // re-indented keys are the SAME VALUES; (b) `roNum: 0x64` is the
      // stored `100` in hex. Both must pass the equality test, and the
      // verbatim replacement then puts the NEW BYTES on disk — which is
      // observable precisely because the gate did not refuse the
      // re-formatting.
      final flowed = roHarness();
      final candidateText =
          '{ a: 1,\n'
          '  // re-flowed, not re-typed\n'
          '  keep: "fresh", ro: "$roStored", roNum: 100,\n'
          '  roObj: { inner: 3 },\n'
          '  arr: [1,\n 2],\n'
          '  mix: [7,/* c */8], roSec: { token: "$secretStored", n: 1 } }';
      final result = await reviewAndCommit(
        flowed.service,
        candidateText,
        mode: ImportMode.replaceDocument,
      );

      expect(result.failure, isNull, reason: '${result.failure}');
      expect(result.stored, isTrue);
      expect(
        flowed.storage.text,
        candidateText,
        reason:
            'a replacement stores the reviewed bytes verbatim, layout included',
      );
      expect(flowed.delivered, hasLength(1));

      final hexed = roHarness();
      final second = await reviewAndCommit(
        hexed.service,
        candidate(roNum: '0x64'),
        mode: ImportMode.replaceDocument,
      );
      expect(
        second.failure,
        isNull,
        reason:
            'no value changed at /roNum, only its JSON5 form: ${second.failure}',
      );
      expect(hexed.storage.text, contains('0x64'));
    });
  });

  group('read_only subtree and gate precedence', () {
    test(
      'a replacement that ADDS a declared key inside a read_only subtree is refused at the '
      'subtree root, because the protected value is the whole subtree',
      () async {
        final h = roHarness();
        // `extra` is declared under the read_only `roObj` and absent from the
        // stored document, so this is NOT the "seed a new protected key" case:
        // the CANDIDATE changes the value AT `/roObj`, the protected unit.
        final result = await reviewAndCommit(
          h.service,
          candidate(roObj: '{ inner: 3, extra: 4 }'),
          mode: ImportMode.replaceDocument,
        );

        expect(result.stored, isFalse);
        expect(
          result.failure?.code,
          AisetErrorCode.forbidden,
          reason: '${result.failure}',
        );
        expect(
          result.failure?.detail,
          r"Path '/roObj' is read-only",
          reason:
              'the OUTERMOST protected pointer is named, not a leaf below it: '
              '${result.failure}',
        );
        expect(h.storage.text, roStoredDoc);
      },
    );

    test('a principal WITHOUT editSecret is answered by the SECRET gate first, at the secret '
        'pointer, and neither value leaks', () async {
      final h = roHarness();
      // `/roSec` is read_only and `/roSec/token` inside it is secret. The
      // secret block runs BEFORE the read_only block and is
      // permission-conditioned, so a principal who may not touch a secret gets
      // the secret family's answer.
      final result = await reviewAndCommit(
        h.service,
        candidate(roSec: '{ token: "ATTACKED", n: 1 }'),
        mode: ImportMode.replaceDocument,
        principal: writerNoEditSecret,
      );

      expect(result.stored, isFalse);
      expect(
        result.failure?.code,
        AisetErrorCode.secretAccessDenied,
        reason: '${result.failure}',
      );
      expect(
        result.failure?.detail,
        r"Path '/roSec/token' is a secret subtree",
        reason: 'the SECRET answer, at the secret pointer: ${result.failure}',
      );
      for (final surface in [
        '${result.failure}',
        '${result.diff}',
        '${result.candidateText}',
      ]) {
        expect(
          surface,
          isNot(contains(secretStored)),
          reason: 'SEC-01 secret leak in: $surface',
        );
        expect(
          surface,
          isNot(contains('ATTACKED')),
          reason: 'SEC-01 candidate leak in: $surface',
        );
        expect(
          surface,
          isNot(contains(roStored)),
          reason: 'SEC-01 read_only leak in: $surface',
        );
      }
      expect(h.storage.text, roStoredDoc);
    });

    test('a principal WITH editSecret skips the secret gate and is answered by the read_only '
        'gate at the outermost protected pointer, value-free', () async {
      final h = roHarness();
      // The same candidate, now from the fully-permitted principal. The
      // secret gate is permission-conditioned and does not run, but the
      // read_only gate is NOT a permission question (§12 "Import grants no
      // additional permissions"), so the write is still refused — with
      // FORBIDDEN and the read_only wording, at the read_only pointer.
      final result = await reviewAndCommit(
        h.service,
        candidate(roSec: '{ token: "ATTACKED", n: 1 }'),
        mode: ImportMode.replaceDocument,
      );

      expect(result.stored, isFalse);
      expect(
        result.failure?.code,
        AisetErrorCode.forbidden,
        reason: '${result.failure}',
      );
      expect(
        result.failure?.detail,
        r"Path '/roSec' is read-only",
        reason: 'the read_only answer, not the secret one: ${result.failure}',
      );
      expect('${result.failure}', isNot(contains(secretStored)));
      expect(h.storage.text, roStoredDoc);
    });
  });

  group('read_only and the merge option space', () {
    test('a merge with loadPreference:existing that OMITS a read_only key is not a change and '
        'commits with the stored value retained', () async {
      final h = roHarness();
      // The shipped file pins only the default `loaded` direction. Inverting
      // the roles puts the incoming file in the BASE position and the stored
      // tree in the UPDATE position; amendment 45's Layer-1 merge still never
      // drops a key, so `/ro` resolves back to the stored bytes and the gate
      // must stay quiet.
      final result = await reviewAndCommit(
        h.service,
        '{ a: 2, roObj: { inner: 3 }, arr: [1, 2], mix: [7, 8] }',
        mode: ImportMode.merge,
        preference: MergePreference.base,
        loadPreference: LoadPreference.existing,
      );

      expect(
        result.failure,
        isNull,
        reason: 'omission is not a change: ${result.failure}',
      );
      expect(result.stored, isTrue);
      expect(
        h.storage.text,
        contains(roStored),
        reason: 'the read_only value survived in both load directions',
      );
    });
  });

  group('A read_only key the stored document does not have', () {
    test('seeding it through a replacement is accepted, and the seeded pointer is protected '
        'from then on', () async {
      // This pins the shipped behavior and its §12 reading: `read_only`
      // guards MUTATION of an existing value, not the initial appearance of
      // a declared key the document never held. The walk is LOCAL-directional,
      // so a candidate position with no stored counterpart cannot be a
      // violation. Once seeded, the same pointer IS protected — asserted in
      // the second half, so this case cannot survive a regression that turns
      // the gate off entirely.
      const seedDescriptor = '''
{ descriptor_version: "1.0", root: { type: "object",
    children: { a: { type: "int", minimum: 0, maximum: 100, apply: "live" },
                ro: { type: "string", read_only: true, max_length: 64, apply: "live" } } } }
''';
      final h = roHarness(
        initialText: '{ a: 1 }',
        descriptorSource: seedDescriptor,
      );
      final result = await reviewAndCommit(
        h.service,
        '{ a: 1, ro: "FIRST-SEED" }',
        mode: ImportMode.replaceDocument,
      );

      expect(
        result.failure,
        isNull,
        reason:
            'there was no stored read_only value to change: ${result.failure}',
      );
      expect(result.stored, isTrue);
      expect(h.storage.text, contains('FIRST-SEED'));

      final second = await reviewAndCommit(
        h.service,
        '{ a: 1, ro: "SECOND" }',
        mode: ImportMode.replaceDocument,
      );
      expect(
        second.failure?.code,
        AisetErrorCode.forbidden,
        reason: 'the seeded value is read_only from then on: ${second.failure}',
      );
      expect(h.storage.text, contains('FIRST-SEED'));
    });
  });

  // =================== part 2: the probe parity rung ========================
  group('The probe argument contract of a replacement', () {
    test('the probe sees the SAME changedPaths the commit reports, including the stored keys '
        'the incoming file deletes', () async {
      List<String>? sawPaths;
      Object? sawBefore;
      Object? sawAfter;
      final h = probeHarness(
        probe: (before, after, changedPaths) {
          sawPaths = [...changedPaths];
          sawBefore = before;
          sawAfter = after;
          return null;
        },
      );

      // `{ a: 7 }` DELETES `b` and `c`, so
      // `_importReplacementChangedPaths` must name both sides; a probe that
      // only saw `/a` could not police a destructive replacement.
      final result = await probeCommit(
        h.service,
        '{ a: 7 }',
        mode: ImportMode.replaceDocument,
      );

      expect(result.stored, isTrue, reason: '${result.failure}');
      expect(
        sawPaths,
        containsAllInOrder(const ['/a', '/b', '/c']),
        reason: 'the probe saw the deleted positions too: $sawPaths',
      );
      expect(
        sawPaths,
        result.write?.changedPaths,
        reason: 'the probe argument IS the commit change-path list',
      );
      expect(
        '$sawBefore',
        allOf(contains('a: 1'), contains('c: old')),
        reason: 'before is the pre-import stored tree',
      );
      expect(
        '$sawAfter',
        contains('a: 7'),
        reason: 'after is the candidate tree',
      );
      expect('$sawAfter', isNot(contains('c: old')));
    });

    test('the trees and the path list handed to the probe are unmodifiable, so a host callback '
        'cannot edit what it only judges', () async {
      final mutations = <String>[];
      Object? tryMutate(Map<Object?, Object?> tree) {
        try {
          tree['injected'] = 1;
          return null;
        } on Object catch (error) {
          return error;
        }
      }

      final h = probeHarness(
        probe: (before, after, changedPaths) {
          final seen = <String, Object?>{
            'before': tryMutate(before! as Map<Object?, Object?>),
            'after': tryMutate(after! as Map<Object?, Object?>),
          };
          Object? pathsError;
          try {
            changedPaths.add('/injected');
          } on Object catch (error) {
            pathsError = error;
          }
          seen['paths'] = pathsError;
          for (final entry in seen.entries) {
            if (entry.value == null) {
              mutations.add('${entry.key} is MUTABLE');
            } else if (entry.value is! UnsupportedError) {
              mutations.add('${entry.key}: ${entry.value.runtimeType}');
            }
          }
          return null;
        },
      );

      await probeCommit(
        h.service,
        '{ a: 7, b: 8, c: "new" }',
        mode: ImportMode.replaceDocument,
      );
      expect(mutations, isEmpty);
      expect(h.storage.text, '{ a: 7, b: 8, c: "new" }');
    });

    test('a MERGE commit reports the candidate\'s own top-level keys and still runs no probe '
        '(the merge half of the change-path contract)', () async {
      var calls = 0;
      final h = probeHarness(
        probe: (before, after, changedPaths) {
          calls++;
          return null;
        },
      );

      final result = await probeCommit(
        h.service,
        '{ a: 9, c: "merged" }',
        mode: ImportMode.merge,
        preference: MergePreference.update,
      );

      expect(result.stored, isTrue, reason: '${result.failure}');
      expect(
        calls,
        0,
        reason: 'DECISION(import-probe-parity) still holds for merge',
      );
      expect(
        result.write?.changedPaths,
        containsAllInOrder(const ['/a', '/b', '/c']),
        reason:
            'a merge names the merged keys, and `b` is RETAINED rather '
            'than deleted, so no deleted-only position appears',
      );
      expect(h.storage.text, isNot(plainStored));
      expect(h.storage.text, contains('merged'));
    });
  });

  group('What a probe failure answers with', () {
    test('a probe that fails with an AisetFailure keeps its OWN code in the answer AND in the '
        '`rejected` audit payload; nothing is stored and no `operations` record is emitted', () async {
      final h = probeHarness(
        probe: (before, after, changedPaths) => throw AisetFailure(
          AisetErrorCode.forbidden,
          'the host forbids this value',
        ),
      );

      final result = await probeCommit(
        h.service,
        '{ a: 7 }',
        mode: ImportMode.replaceDocument,
      );

      expect(result.stored, isFalse);
      expect(
        result.failure?.code,
        AisetErrorCode.forbidden,
        reason:
            'the pipeline does not wrap an AisetFailure into INTERNAL_ERROR: '
            '${result.failure}',
      );
      expect(result.failure?.message, 'the host forbids this value');
      expect(h.storage.text, plainStored);
      expect(h.events.where((e) => e == 'rejected'), hasLength(1));
      expect(
        h.events.where((e) => e == 'operations'),
        isEmpty,
        reason: 'the write never happened, so no commit record: ${h.events}',
      );
      final rejectedIndex = h.events.indexOf('rejected');
      expect(
        h.payloads[rejectedIndex]['code'],
        AisetErrorCode.forbidden,
        reason: 'the audit names the host\'s own code',
      );
      // Pinned ACTUAL behavior, see the file header: a probe
      // failure emits NO `callback_failed` record, contrary to the doc
      // comment on the import probe block.
      expect(h.events.where((e) => e == 'callback_failed'), isEmpty);
    });

    test('a Rejection veto keeps its structured issues and stays refusal-shaped: no '
        'candidateText, empty diff, no write, no review token', () async {
      final h = probeHarness(
        probe: (before, after, changedPaths) => const Rejection([
          AisetIssue(rule: 'host_policy', path: '/a', message: 'a must stay 1'),
        ], message: 'the host vetoes this candidate'),
      );

      final result = await probeCommit(
        h.service,
        '{ a: 7 }',
        mode: ImportMode.replaceDocument,
      );

      expect(result.failure?.code, AisetErrorCode.validationError);
      expect(result.failure?.issues.map((i) => i.rule), [
        'host_policy',
      ], reason: 'the host\'s structured reasons reach the caller');
      expect(result.failure?.issues.single.message, 'a must stay 1');
      expect(
        result.candidateText,
        isNull,
        reason: 'a refusal echoes no candidate bytes',
      );
      expect(result.diff, same(AisetImportDiff.empty));
      expect(result.write, isNull);
      expect(
        result.review,
        isNull,
        reason: 'the refused review is not replayable',
      );
      expect(h.storage.text, plainStored);
    });

    test('a probe that exceeds the callback bound stops the replacement with CALLBACK_TIMEOUT '
        'and stores nothing', () async {
      final h = probeHarness(
        callbackTimeout: const Duration(milliseconds: 30),
        probe: (before, after, changedPaths) async {
          await Future<void>.delayed(const Duration(seconds: 2));
          return null;
        },
      );

      final result = await probeCommit(
        h.service,
        '{ a: 7 }',
        mode: ImportMode.replaceDocument,
      );

      expect(result.stored, isFalse);
      expect(
        result.failure?.code,
        AisetErrorCode.callbackTimeout,
        reason: '${result.failure}',
      );
      expect(result.failure?.detail, '30ms');
      expect(h.storage.text, plainStored);
      expect(h.events.where((e) => e == 'operations'), isEmpty);
    });
  });
}
