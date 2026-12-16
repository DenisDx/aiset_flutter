/// Baseline differential sweep: WHOLE-DOCUMENT scenarios replayed
/// through the full `AisetService` pipeline and compared against the
/// recorded corpus (`fixtures/python_compat/`).
///
/// This is the integration counterpart of the unit suites:
/// `compat_corpus_test.dart` drives the raw CST editor per call and
/// `pipeline_corpus_test.dart` replays the pipeline areas' recorded
/// payloads. This file takes every `operations` fixture — raw-editor
/// cases with NO descriptor of their own — and sends the same batch
/// through a fresh `AisetService` (registration, revision pair,
/// authorization, candidate, resolve, validate, preserve, commit) over a
/// scratch [AisetMemoryStorage] seeded from the fixture's source, then
/// compares the STORED document byte-for-byte with the fixture's expected
/// output. It additionally replays `pipeline_operations` and
/// `pipeline_rejections` as whole-document service runs (result CLASS
/// plus every pinned field, including the byte-identity of a
/// rejection), and reads every `parse_accept` document back THROUGH the
/// service with a stored-value differential against the recorded
/// baseline tree.
///
/// ## Hermetic
/// The corpus is committed repository data produced earlier by
/// EXECUTING the Python baseline (see `fixtures/BASELINE` and
/// `TEST.md`); reading it needs no Python and no
/// `AISET_PYTHON_BASELINE`, exactly like `compat_corpus_test.dart`. The
/// divergence families named below cite the handoff-notes items
/// recorded when the corpus was generated; the unit
/// `compat_corpus_test.dart` re-pins those notes' shape on every run.
///
/// ## The two vocabularies, and what a service-level replay may assert
/// An `operations` fixture pins the RAW engine's answer: an accepted
/// splice's bytes, or a refusal in the raw vocabulary (`BAD_REQUEST`
/// for a veto, `PARSE_ERROR` for unparseable `value_text`,
/// `COMMENT_PRESERVATION_CONFLICT` for a comment-losing splice). The
/// service's answer to a refused staged batch is `VALIDATION_ERROR` with
/// one `operation` issue (`SPEC.md` amendments 8 and 26) — and that
/// mapping is not this test's invention: it is what the EXECUTED
/// baseline's own service layer records in `pipeline_rejections`
/// (`op_batch_unknown_kind`, `op_append_token_on_set`,
/// `rej_unparseable_value_text`, `rej_root_pointer`: baseline
/// `result: rejected` with `errorCode: VALIDATION_ERROR` and an
/// `operation` issue for exactly the raw refusals the operations area
/// files under `BAD_REQUEST`/`PARSE_ERROR`). So the sweep asserts, for a
/// rejected raw case: NOT stored, the store byte-identical, and the
/// service answers `VALIDATION_ERROR` + `operation` issue — or, for the
/// raw preservation conflicts, `COMMENT_PRESERVATION_CONFLICT`, the one
/// code both vocabularies share.
///
/// ## The synthesized permissive descriptor
/// `operations` fixtures carry only `input` + `operation`. To run them
/// through the service the sweep synthesizes, from the fixture's
/// OWN input tree, a permissive descriptor: every scalar position `any`
/// with `env.allowed: true`, every object `object` with dynamic
/// `any` children, every array an item node (`any`, or — when all
/// sample items are objects — an object node over the merged
/// item keys, so a key created INSIDE an item stays governed).
/// Constraints, defaults, secrets and protections are never
/// synthesized: a sweep that REFUSED a baseline-accepted edit for a
/// constraint the raw engine never consults would be testing the
/// synthesizer, not the product. What still refuses under THIS
/// descriptor is the pipeline's own policy, and those cases are
/// enumerated ([kPreserveGateExceptions], [kSynthesizedShapeExceptions])
/// — an unregistered new refusal FAILS the run, so the
/// exception tables cannot silently grow.
///
/// ## What this sweep claims, and against WHICH corpus
/// `AISET_COMPAT_FIXTURES` lets this file run against another corpus
/// generation. During the P0 sync the engine and the committed
/// corpus were deliberately on DIFFERENT revisions: the engine already
/// carried the adopted `0.1.1` semantics (`SPEC_.md` "adopted engine
/// semantics") while the corpus recorded the retired ones. P0-c has
/// since re-pinned the committed corpus onto `294f3db`, so the
/// stale-corpus wording below describes ONLY an external pre-P0-c
/// generation supplied through that variable; the `sweep integrity`
/// cured-state pin is what turns an accidental `fixtures/BASELINE`
/// revert into a loud failure instead of a silent change of semantics.
/// So the report case asserts the replayed counts as
/// claims ABOUT THE CORPUS UNDER TEST — derived from the fixtures it
/// loaded and from what this engine actually answered —
/// and pins the vintage-independent part instead: the
/// partition, the gate tables in both directions, and
/// the rule that every recorded-vs-observed disagreement is a NAMED case
/// ([kOwnershipGapIds] cluster C7a, [kMoveGapId] cluster C8,
/// [kGrammarGapIds] cluster C6). Against the cured expectations the
/// adopted gap must be fully CLOSED (no byte gap, no class gap):
/// C6 landed in p0-3b and P0-c re-pinned the corpus onto it, so
/// [kGrammarGapIds] is now the ONE operations case whose input the
/// adopted grammar refuses, and its
/// subtraction leaves nothing. The
/// `sweep integrity` register case derives that set from
/// the fixtures it loaded, so the register cannot go inert.
/// Against an external pre-P0-c generation supplied through
/// `AISET_COMPAT_FIXTURES` the gap must be EXACTLY the adopted
/// clusters and nothing else. An unregistered
/// disagreement FAILS the run in either direction.
///
/// ## Known divergences this sweep hits (all asserted against the
/// ## CORRECTED expectation; the unit suite pins the `divergence` blocks)
/// * `pipeline_operations/op_drop_under_closed_object` and
///   `op_batch_mixed_undeclared_and_live` — handoff item **A39**
///   (`PIPE-UNDECLARED-PATH-APPLIED`, `PIPE-UNDECLARED-PATH-MIXED-BATCH`):
///   the baseline applied a change under an undeclared path as
///   `applied`/live; `SPEC.md` amendment 8 fixes undeclared as
///   `restart`. The fixtures carry `divergence` blocks and their
///   `expected` IS the corrected answer; this sweep asserts the
///   corrected fields through the service.
/// * `pipeline_rejections/rej_readonly_descendant_write`,
///   `rej_readonly_identical_rewrite`,
///   `rej_secret_descendant_write_without_permission` — handoff item
///   **A38** (`PIPE-PROTECTION-BYPASS`): the baseline stored a container
///   write that changed a read-only descendant (or wrote a secret
///   descendant without the edit permission). The corrected expectation
///   (refusal with `FORBIDDEN`/`SECRET_ACCESS_DENIED`, bytes unchanged)
///   is asserted here too.
/// * The `operations` and `parse_accept` areas carry NO `divergence`
///   block — the raw engine's recorded answers are all taken as
///   evidence, and the integrity group pins that count, so the
///   accepted and rejected raw cases replay against their recorded
///   expectations directly.
///
/// Sweep counts: the fixture AREAS are pinned by population — operations
/// 135, pipeline areas 79 (30 `pipeline_operations` + 49 `pipeline_rejections`,
/// 5 divergence corrections), `fixtures/BASELINE`'s recorded `counts`
/// (asserted for the corpus actually loaded, since the
/// cured generation differs in `parse_accept`). The per-bucket
/// replay counts are printed by the report case and are derived
/// from the replay, not asserted as literals: which
/// class a revision records is precisely what the adopted changes move.
library;

import 'dart:convert';

import 'package:aiset_core/aiset_core.dart';
import 'package:test/test.dart';

import '../corpus_expectations.dart';

/// Accepted-at-raw cases the service's PRESERVE stage refuses: our
/// splice produces the baseline bytes exactly (the helper asserts the
/// candidate), but the batch drops comments it never addressed,
/// and the pipeline refuses such a candidate with
/// `COMMENT_PRESERVATION_CONFLICT` (`SPEC.md` amendment 3 write
/// rule 1, amendment 8). The expectation is RELOCATED to the candidate
/// bytes, never weakened.
///
/// EMPTY since the adopted comment-ownership semantics (user decision of
/// 2026-12-06, recorded in `SPEC_.md`). `remove_array_item_last_absorbs_separator`
/// and `remove_member_with_container_value` were registered here because the
/// RETIRED `d4adb45` splice orphaned a removed entry's own comment onto its
/// neighbour and the pipeline refused that comment-losing candidate. A removed
/// entry now takes the comments it owns with it, so neither batch drops an
/// unaddressed comment and both store — pinned by their own corpus case at full
/// byte equality, a stricter claim than the gate refusal it replaces.
const Map<String, String> kPreserveGateExceptions = {};

/// Accepted-at-raw cases the service's VALIDATE stage refuses because the
/// SYNTHESIZED descriptor declares the input's shape and the batch
/// replaces that position with another type. The raw
/// engine has no schema and accepts; a service-level
/// write that contradicts the document's declared shape is a
/// `VALIDATION_ERROR` here by design (a sweep could only reach
/// these by synthesizing the position as `any`, which would
/// then stop governing the keys under it).
/// The candidate is asserted to equal the recorded baseline
/// bytes, so the engine's own answer stays pinned.
const Map<String, String> kSynthesizedShapeExceptions = {
  'set_object_to_scalar':
      'The batch sets /o, an object in the input (and therefore in '
          'the synthesized descriptor), to a scalar: VALIDATION_ERROR '
          'with the `type` rule at the service level.',
};

/// The one `parse_accept` document the SERVICE class
/// differently from the raw parser, on purpose: the CST
/// accepts an overflowing decimal literal (baseline parity —
/// the fixture records `accepted: true` and the `inf` value), and the
/// validator layer REJECTS a non-finite number (`SPEC.md` amendment 3,
/// `docs/grammars.md` §: the rule that keeps such a value out of ordinary
/// JSON transport). So the load's snapshot is
/// invalid-on-disk with the `finite` issue, while the LOSSLESS
/// read-back — what this group is about — still holds. An honest
/// classification difference, registered, not a weakened expectation.
const Map<String, String> kServiceValidityExceptions = {
  'overflowing_float':
      '1e400 decodes to a non-finite double: the parser accepts '
          '(baseline), the validator refuses (SPEC.md amendment 3); the '
          'snapshot is invalid-on-disk with the `finite` issue.',
};

/// Counts the report group pins and prints.
final Map<String, int> _tally = {};

void _bump(String key, [int by = 1]) => _tally[key] = (_tally[key] ?? 0) + by;

/// The observed answer of each `operations` replay, by fixture id:
/// `stored`, `veto` or `preservation`.
///
/// Recorded BEFORE the case's own assertions, so a failing
/// byte expectation cannot shrink the tally: the buckets are a census of
/// what the engine answered, which is what the report case reconciles.
final Map<String, String> _verdict = {};

/// The `operations` ids whose STORED BYTES differ from the recorded output.
final Set<String> _byteGap = {};

/// Registers the observed answer of fixture [id] and bumps its
/// bucket, treating a registered service-gate table ([kPreserveGateExceptions],
/// [kSynthesizedShapeExceptions]) as the bucket it names.
void _observe(String id, {required bool stored, String? code}) {
  final String key;
  if (kPreserveGateExceptions.containsKey(id)) {
    key = 'accepted.preserve-gated';
  } else if (kSynthesizedShapeExceptions.containsKey(id)) {
    key = 'accepted.shape-gated';
  } else if (stored) {
    key = 'accepted.stored';
  } else if (code == AisetErrorCode.commentPreservationConflict) {
    key = 'rejected.preservation';
  } else {
    key = 'rejected.veto';
  }
  _verdict[id] = stored ? 'stored' : 'refused';
  _bump('operations.$key');
}

/// Records a fixture that this engine cannot even
/// parse: its input is refused by the grammar, so the pipeline
/// never sees an operation. The verdict is still a
/// REFUSAL and the bucket is still counted, because the
/// census invariant of this file is that every fixture lands in
/// exactly one bucket — a replay that throws before recording
/// would silently shrink the run, which is precisely what the
/// report case exists to catch.
void _observeParseRefusal(String id) {
  _verdict[id] = 'refused';
  _bump('operations.rejected.parse');
}

/// The ids whose verdict is [value] (`stored` or `refused`).
Set<String> _idsWhere(String value) =>
    {for (final e in _verdict.entries) if (e.value == value) e.key};

/// The comment-ownership cluster (audit **C7a**), adopted 2026-12-06
/// and recorded in `SPEC_.md` "adopted engine semantics". These are the
/// `operations` cases whose pinned `d4adb45` BYTES corrupt the source an
/// adopted engine must preserve: a removed entry's own comment was orphaned
/// onto its neighbour and re-indented to column 1 (in two of them a comment
/// was additionally duplicated or swallowed). `0.1.1` records the
/// corrected bytes, so these ids are the expected byte gap against a
/// pre-P0-c (`d4adb45`) generation and vanish against the
/// committed cured corpus.
const Set<String> kOwnershipGapIds = {
  'remove_array_item_last_absorbs_separator',
  'remove_array_item_trailing_comment_survives',
  'remove_member_leading_comment',
  'remove_member_trailing_comment_non_last',
  'remove_member_with_container_value',
  'remove_nested_deep',
  'set_create_in_empty_object_inline',
  'set_object_commented_child_same_comment',
};

/// The same-array move rule (audit **C8**), adopted with the rest of the engine
/// semantics. `d4adb45` read only the target's index token and discarded its
/// container, so a move whose target addresses a DIFFERENT array silently
/// became a no-op; `0.1.1` refuses it `PathError`/`BAD_REQUEST`.
/// The case is the expected CLASS gap against a pre-P0-c
/// (`d4adb45`) corpus (which records the no-op as accepted) and
/// vanishes against the committed cured one.
const String kMoveGapId = 'move_target_uses_source_container';

/// The JSON5 grammar cluster (audit **C6**) as it touches THIS file.
///
/// C6 landed in p0-3b and the corpus was re-pinned in P0-c, so
/// the three `parse_reject` documents this register used to name
/// (`comment_before_colon`, `space_before_colon`, `space_before_comma`)
/// are no longer gaps: they moved to `parse_accept` and this
/// engine reads them. The register is therefore exactly the one
/// `operations` case whose INPUT the adopted grammar refuses —
/// the comma-less middle array item the baseline rejects and whose
/// fixture now records that refusal, so the replay can never reach an
/// edit and lands in the parse bucket.
///
/// The 'the grammar gap register is exactly the unparseable inputs' case
/// below DERIVES this set from the fixtures it loaded, so this register
/// cannot silently go inert (an empty or stale set fails, rather than
/// quietly subtracting nothing from the gap).
const Set<String> kGrammarGapIds = {
  'remove_array_item_no_comma_middle',
};

/// Whether the corpus under test carries the CURED `0.1.1` expectations
/// (`AISET_COMPAT_FIXTURES` during the P0 sync) rather than the committed
/// `d4adb45` ones. Read from the recorded baseline commit, so the report
/// cannot disagree with the fixtures it actually loaded.
bool _corpusIsCured(CompatCorpus corpus) {
  final commit =
      (corpus.baseline()['baseline'] as Map<String, Object?>?)?['commit'] as String? ?? '';
  return !commit.startsWith('d4adb45');
}

/// Whether this engine parses [text] at all (used to derive, rather than
/// hard-code, how many `parse_accept` documents the replay can reach).
bool _parses(String text) {
  try {
    parse(text);
    return true;
  } on Json5SourceException {
    return false;
  }
}

/// A permissive `any` node with placeholders admitted.
/// A permissive `any` node with placeholders admitted.
/// A permissive `any` node with placeholders admitted.
Map<String, Object?> _any() => {'type': 'any', 'env': {'allowed': true}};

/// An open object declaring [sample]'s keys, each permissively
/// governed, and dynamic `any` children so a batch may create a
/// sibling key.
Map<String, Object?> _objectNode(Map<Object?, Object?> sample) => {
      'type': 'object',
      'env': {'allowed': true},
      'additional_children': _any(),
      'children': {
        for (final entry in sample.entries) entry.key! as String: _nodeFor(entry.value),
      },
    };

/// An array of one merged object shape when every sample item
/// is an object (so a key created INSIDE an item stays governed —
/// `set_create_nested`), or an array of permissive `any` items.
Map<String, Object?> _arrayNode(List<Object?> items) {
  if (items.isNotEmpty && items.every((item) => item is Map)) {
    final merged = <String, Object?>{};
    for (final item in items.cast<Map<Object?, Object?>>()) {
      for (final entry in item.entries) {
        final key = entry.key! as String;
        final existing = merged[key];
        if (existing == null) {
          merged[key] = entry.value;
        } else if (existing is Map && entry.value is Map) {
          merged[key] = <String, Object?>{
            ...existing.cast<String, Object?>(),
            ...(entry.value! as Map).cast<String, Object?>(),
          };
        } else if (existing is List && entry.value is List) {
          merged[key] = <Object?>[...existing, ...(entry.value! as List)];
        }
      }
    }
    return {
      'type': 'array',
      'env': {'allowed': true},
      'children': _objectNode(merged),
    };
  }
  return {'type': 'array', 'env': {'allowed': true}, 'children': _any()};
}

/// The permissive node governing the sample [value].
Map<String, Object?> _nodeFor(Object? value) {
  if (value is Map) return _objectNode(value);
  if (value is List) return _arrayNode(value);
  return _any();
}

/// The descriptor text for a fixture's [sourceText]:
/// the envelope over [_nodeFor]. The document root may also be a
/// scalar (a JSON5 document can be one token) or a bare array;
/// both synthesize to the matching root.
String synthesizeDescriptorFor(String sourceText) {
  final root = parse(sourceText).storedValue();
  return jsonEncode({
    'descriptor_version': '1.0',
    'project': 'corpus-sweep',
    'config_version': '1',
    'root': root is Map || root is List ? _nodeFor(root) : _any(),
  });
}

void main() {
  final corpus = CompatCorpus.load();

  group('sweep integrity', () {
    test('the replayed areas are present and counted in BASELINE', () {
      final counts = corpus.baseline()['counts']! as Map<String, Object?>;
      for (final area in const [
        'operations',
        'pipeline_operations',
        'pipeline_rejections',
        'parse_accept',
      ]) {
        expect(counts[area], equals(corpus.area(area).length), reason: area);
        expect(counts[area]! as int, greaterThan(0), reason: area);
      }
      expect(counts['operations'], equals(135));
      expect(counts['pipeline_operations'], equals(30));
      expect(counts['pipeline_rejections'], equals(49));
    });

    test('the grammar gap register is exactly the unparseable inputs', () {
      // R1. `kGrammarGapIds` is subtracted from the recorded-vs-observed
      // class gap, so a register that no longer describes anything real
      // would weaken that assertion silently: the reviewer
      // showed that substituting an arbitrary set keeps the suite
      // green while the ids name nothing. Deriving the shape from the
      // fixtures actually loaded closes that hole in both directions — a
      // stale id (the grammar moves back and the input parses
      // again) and a missing one (a newly unparseable fixture)
      // both FAIL here, loudly, instead of skewing the gap.
      final unparseable = {
        for (final testCase in corpus.area('operations'))
          if (!_parses(testCase.input)) testCase.id,
      };
      expect(unparseable, equals(kGrammarGapIds),
          reason: 'kGrammarGapIds must be exactly the operations fixtures whose '
              'INPUT this engine refuses to parse; observed $unparseable, '
              'registered $kGrammarGapIds');
      expect(kGrammarGapIds, isNotEmpty,
          reason: 'an empty register would make the gap subtraction a no-op '
              'and hide every class disagreement');
    });

    test('the committed corpus carries the cured 0.1.1 expectations', () {
      // R2, the P0-c transition pin. `_corpusIsCured` decides which of
      // the two report branches runs, and with the re-pinned
      // corpus committed the STALE branch is unreachable — so a
      // BASELINE revert or a re-pin against `d4adb45` would silently move
      // the sweep onto a branch whose expectations no longer
      // describe this engine. Naming the state here makes that move a
      // failure instead of a quiet change of semantics.
      expect(_corpusIsCured(corpus), isTrue,
          reason: 'the committed fixtures are the P0-c re-pin; a run that '
              'reports the stale corpus is reading another generation');
      final commit =
          (corpus.baseline()['baseline'] as Map<String, Object?>?)?['commit']
              as String?;
      expect(commit, startsWith('294f3db'),
          reason: 'the cured generation is bound to aiset 0.1.1 `294f3db` '
              '(fixtures/BASELINE); the retired d4adb45 expectations are '
              'the OTHER branch of this file');
    });

    test('the areas carry exactly the divergence population the header claims', () {
      // The operations area has NO registered divergence (the raw
      // engine's answers are all taken as evidence); the pipeline areas
      // carry the A39 pair and the A38 triple named above.
      int divergences(String area) =>
          corpus.area(area).where((c) => c.divergence != null).length;
      expect(divergences('operations'), equals(0));
      expect(divergences('parse_accept'), equals(0));
      expect(divergences('pipeline_operations'), equals(2),
          reason: 'the A39 family: op_drop_under_closed_object and '
              'op_batch_mixed_undeclared_and_live');
      // The A38 family is exactly three. The registered
      // union drift-drop divergence (D-4, `SPEC_.md`
      // "deliberate divergence on union drift-drop") is the catalog's
      // fourth; it becomes a fixture divergence only when the corpus
      // is re-pinned from the catalog, so it is named apart rather than
      // folded into the family count (which would otherwise
      // silently break at the re-pin).
      expect(
          corpus
              .area('pipeline_rejections')
              .where((c) => c.divergence != null && c.id != 'op_drop_union_drifted_key')
              .length,
          equals(3),
          reason: 'the A38 family: the two read-only and the one '
              'secret-descendant container writes');
    });

    test('every operations fixture is complete for a service replay', () {
      final counts = corpus.baseline()['counts']! as Map<String, Object?>;
      var accepted = 0;
      var rejected = 0;
      for (final testCase in corpus.area('operations')) {
        expect(testCase.input, isNotEmpty, reason: testCase.id);
        expect(testCase.operation, isNotNull, reason: testCase.id);
        expect(testCase.expected['ok'], isA<bool>(), reason: testCase.id);
        if (testCase.expected['ok'] == true) {
          accepted++;
          expect(testCase.expected['output'], isA<String>(), reason: testCase.id);
        } else {
          rejected++;
          expect(testCase.expected['errorCode'], isA<String>(), reason: testCase.id);
        }
      }
      // The completeness claim, NOT a pinned population: which
      // cases a revision records as accepted is exactly
      // what the adopted engine semantics change (C7a moved two cases
      // across the preserve gate, C8 reclassified the cross-array
      // move), so this counts the area it loaded and lets the
      // vintage-specific total be pinned where it is
      // vintage-independent: `fixtures/BASELINE`
      // (asserted by the case above) and the recorded-vs-engine gap
      // reconciliation in the report case below.
      expect(accepted + rejected, equals(corpus.area('operations').length),
          reason: 'every operations fixture is either accepted or rejected');
      expect(accepted + rejected, equals(counts['operations']! as int),
          reason: 'the replayed population is the population BASELINE '
              'records for this corpus');
    });
  });

  group('operations area, replayed through the full service', () {
    for (final testCase in corpus.area('operations')) {
      test(testCase.id, () async {
        final operation = _operationFromRaw(testCase.operation!);
        if (!_parses(testCase.input)) {
          // Grammar cluster C6 (`SPEC_.md` "adopted engine
          // semantics"): this engine now refuses the fixture's INPUT
          // itself, so no descriptor can be synthesized from its tree and
          // the pipeline never sees the operation. The verdict is
          // recorded BEFORE any assertion, exactly as the replay
          // below does, because the census must not shrink when a case
          // fails; the recorded class is then reconciled by the
          // report case against the registered gap set.
          _observeParseRefusal(testCase.id);
          expect(testCase.expected['ok'], isFalse,
              reason: '${testCase.id}: the engine refuses the input under '
                  'the adopted grammar, so a fixture that '
                  'records an ACCEPTED edit here is the stale '
                  'reading; re-pinning it is P0-c, never a '
                  'silent pass in this file');
          return;
        }
        final storage = AisetMemoryStorage(initialText: testCase.input);
        final service = AisetService()
          ..register(AisetDocumentRegistration(
              documentId: 'cfg',
              storage: storage,
              descriptorSource: synthesizeDescriptorFor(testCase.input)));
        final principal = Principal.demo();
        final pair = (await service.load('cfg', principal: principal)).revisionPair;
        final outcome = await service.applyOperations('cfg', [operation],
            expected: pair, principal: principal);
        final expected = testCase.expected;

        // The census first: which bucket this case lands in
        // must not depend on which of its assertions fails.
        _observe(testCase.id,
            stored: outcome.stored,
            code: outcome.stored ? null : outcome.failure?.code);

        if (expected['ok'] == true) {
          final want = expected['output']! as String;
          if (outcome.stored && storage.text != want) _byteGap.add(testCase.id);
          if (kPreserveGateExceptions.containsKey(testCase.id)) {
            _expectGateRefusal(outcome, storage, testCase, want,
                code: AisetErrorCode.commentPreservationConflict,
                rule: null);
            return;
          }
          if (kSynthesizedShapeExceptions.containsKey(testCase.id)) {
            _expectGateRefusal(outcome, storage, testCase, want,
                code: AisetErrorCode.validationError, rule: 'type');
            return;
          }
          expect(outcome.stored, isTrue,
              reason: '${testCase.id}: a baseline-accepted edit must store '
                  'through the service; refused with ${outcome.failure?.code} '
                  'and issues ${outcome.issues.map((i) => i.rule).toList()} — '
                  'an unregistered service gate (FINDING or a new '
                  'exception-table entry, never a silent pass)');
          expect(storage.text, equals(want),
              reason: '${testCase.id}: the STORED document must equal the '
                  'recorded baseline output byte-for-byte');
          expect(outcome.revision, equals(sourceRevisionOfText(want)),
              reason: '${testCase.id}: the result carries the stored revision');
          expect(outcome.failure, isNull);
          return;
        }

        // A raw-level refusal: the service must refuse too, store
        // nothing, and speak its own vocabulary (header).
        // Byte-identity of the store is amendment 3's promise, asserted
        // independently of what the fixture pinned.
        expect(outcome.stored, isFalse, reason: '${testCase.id}: must not store');
        expect(storage.text, equals(testCase.input),
            reason: '${testCase.id}: a refused batch leaves the source byte-identical');
        final rawCode = expected['errorCode']! as String;
        if (rawCode == AisetErrorCode.commentPreservationConflict) {
          // The one code both vocabularies share: the splice engine's
          // refusal IS the pipeline's.
          expect(outcome.failure?.code, equals(rawCode),
              reason: '${testCase.id}: the raw COMMENT_PRESERVATION_CONFLICT must '
                  'surface as the pipeline\'s own preservation refusal, not as a '
                  'generic validation error');
        } else {
          expect(outcome.failure?.code, equals(AisetErrorCode.validationError),
              reason: '${testCase.id}: a refused staged batch answers '
                  'VALIDATION_ERROR — the executed baseline\'s own service '
                  'vocabulary (header); observed ${outcome.failure?.code}');
          expect(
            outcome.issues.any((issue) => issue.rule == 'operation'),
            isTrue,
            reason: '${testCase.id}: the refusal must name the failed operation with '
                'an `operation` issue, the way pipeline_rejections records the '
                'baseline doing it',
          );
        }
      });
    }

    test('the gate-exception tables are exactly the observed gated population', () {
      // Anti-drift: a NEW silently-gated accepted case fails its own
      // replay (it is not in a table) before reaching here, and
      // a STALE table entry — a case that now stores — fails the
      // equality below because the stored bucket grew.
      expect(_tally['operations.accepted.preserve-gated'] ?? 0,
          equals(kPreserveGateExceptions.length),
          reason: 'the preserve-gated table claims '
              '${kPreserveGateExceptions.length} cases');
      expect(_tally['operations.accepted.shape-gated'] ?? 0,
          equals(kSynthesizedShapeExceptions.length),
          reason: 'the shape-gated table claims '
              '${kSynthesizedShapeExceptions.length} cases');
    });
  });

  group('pipeline areas, replayed as whole-document service runs', () {
    for (final area in const ['pipeline_operations', 'pipeline_rejections']) {
      for (final testCase in corpus.area(area)) {
        test('${testCase.id} ($area)', () async {
          final body = testCase.body;
          final config = body['config']! as String;
          final storage = AisetMemoryStorage(initialText: config);
          final service = AisetService(limits: _limits(body['limits']));
          service.register(AisetDocumentRegistration(
            documentId: 'cfg',
            storage: storage,
            descriptorSource: body['descriptor']! as String,
            resolver: _resolver(body['layers']),
          ));
          final principal = _principal(body['principal']! as String);
          final snapshot = await service.load('cfg', principal: principal);
          final pair = _revisionPair(body['expectedRevisions'] as String?, snapshot);
          final operations = [
            for (final raw in (body['operations']! as List))
              AisetOperation.fromMap(raw! as Map<String, Object?>),
          ];
          final outcome = await service.applyOperations(
            'cfg',
            operations,
            expected: pair,
            principal: principal,
            dryRun: body['dryRun'] == true,
          );
          final session = await service.load('cfg', principal: principal);
          final actual = _servicePayload(
            outcome: outcome,
            storedText: storage.text,
            config: config,
            sessionText: session.sourceText,
          );
          final expected = testCase.expected;

          // (a) the RESULT CLASS is asserted for every case, pinned or
          // not: stored / rejected / reported (a dry-run report).
          // The census is taken first: a case whose class
          // the adopted changes reclassify still counts as replayed.
          _bump('pipeline.replayed');
          if (testCase.divergence != null) _bump('pipeline.divergences.hit');
          if (expected['result'] == 'rejected') _bump('pipeline.rejected.withCode');
          expect(actual['result'], equals(expected['result']),
              reason: '${testCase.id}: result class — ${testCase.description}');

          // (b) every field the fixture pins, field by field. A
          // divergence case's `expected` IS the corrected answer
          // (`SPEC_.md` amendment 38), so this asserts the correction.
          for (final entry in expected.entries) {
            if (!actual.containsKey(entry.key)) continue;
            if (entry.key == 'issues') {
              _expectIssueMultiset(
                  actual['issues']! as List<Object?>, entry.value! as List<Object?>, testCase.id);
              continue;
            }
            expect(actual[entry.key], equals(_plain(entry.value)),
                reason: '${testCase.id}: ${entry.key} — ${testCase.description}');
          }
          if (expected['result'] == 'rejected') {
            expect(expected['errorCode'], isA<String>(),
                reason: '${testCase.id}: the sweep requires a pinned code on every '
                    'rejection');
            expect(actual['errorCode'], equals(expected['errorCode']),
                reason: '${testCase.id}: rejection code');
          }

          // (c) the whole-document byte promises, independent of the pins.
          if (expected['result'] == 'rejected') {
            expect(outcome.stored, isFalse);
            expect(storage.text, equals(config),
                reason: '${testCase.id}: a rejection must leave the source byte-identical');
            expect(session.sourceText, equals(config),
                reason: '${testCase.id}: the session view must not adopt a refused '
                    'candidate');
          } else if (expected['result'] == 'stored') {
            expect(outcome.stored, isTrue);
            if (expected.containsKey('fileText')) {
              expect(storage.text, equals(expected['fileText']),
                  reason: '${testCase.id}: the stored document must equal the '
                      'recorded bytes byte-for-byte');
            }
          }
        });
      }
    }
  });

  group('parse_accept documents read back through the service', () {
    for (final testCase in corpus.area('parse_accept')) {
      test('${testCase.id} via AisetService.load', () async {
        // The unit suite's lossless round-trip and stored-value
        // differential, re-earned through the SERVICE: register, load,
        // and compare the snapshot's decoded tree against
        // the recorded baseline tree.
        // Attempted BEFORE anything can throw: a document this
        // engine cannot parse (cluster C6: the
        // comma-less member form the adopted grammar refuses, still
        // counted here even though C6 made this population
        // empty) must still be counted as attempted, so the report
        // case cannot quietly lose cases.
        _bump('parse_accept.attempted');
        final storage = AisetMemoryStorage(initialText: testCase.input);
        final service = AisetService()
          ..register(AisetDocumentRegistration(
              documentId: 'cfg',
              storage: storage,
              descriptorSource: synthesizeDescriptorFor(testCase.input)));
        final snapshot = await service.load('cfg', principal: Principal.demo());
        if (kServiceValidityExceptions.containsKey(testCase.id)) {
          expect(snapshot.invalidOnDisk, isTrue,
              reason: '${testCase.id}: the registered service-validity exception '
                  'must still be refused by the validator layer');
          expect(snapshot.issues.any((issue) => issue.rule == 'finite'), isTrue,
              reason: '${testCase.id}: the refusal is specifically the `finite` rule; '
                  'observed ${snapshot.issues.map((i) => i.rule).toList()}');
          _bump('parse_accept.validity-exception');
        } else {
          expect(snapshot.invalidOnDisk, isFalse,
              reason: '${testCase.id}: a baseline-accepted source must not be invalid '
                  'on disk (${snapshot.issues.map((i) => '${i.rule}@${i.path}').toList()} '
                  '— a new service-level rejection: FINDING or a new '
                  'kServiceValidityExceptions entry, never a silent pass)');
        }
        expect(snapshot.document.toSource(), equals(testCase.input),
            reason: '${testCase.id}: the service keeps the source losslessly');
        expect(
          describeMismatch(snapshot.storedTree, decodeTagged(testCase.expected['storedValue'])),
          isNull,
          reason: '${testCase.id}: the service\'s stored tree must decode to the '
              'recorded baseline value',
        );
        expect(snapshot.sourceRevision, equals(sourceRevisionOfText(testCase.input)),
            reason: '${testCase.id}: the memory adapter reports the revision of '
                'exactly these bytes');
        _bump('parse_accept.replayed');
      });
    }
  });

  group('sweep report', () {
    // Declared last, so it runs last: the buckets are the run's
    // own tallies and must partition the fixtures.
    test('the replayed counts are the counts this sweep claims', () {
      // Anti-vacuity for the whole file. Every claim here is
      // DERIVED from the corpus actually loaded
      // (`fixtures/python_compat/`, or `AISET_COMPAT_FIXTURES` during the P0
      // sync) and from what this engine really answered — never from a
      // snapshot of one baseline's numbers. A frozen snapshot would be
      // a lie in one direction or the other while the corpus
      // and the engine are deliberately on different revisions, and it
      // would hide a real regression behind an unrelated count.
      //
      // What stays pinned, and is the actual point: (1) the replay
      // really covers every fixture and every fixture lands in exactly
      // one bucket; (2) wherever this engine's ANSWER or BYTES disagree with
      // the recorded expectation, the disagreement is inside the declared
      // adoption/deferral gap list — an unregistered new
      // disagreement FAILS; (3) against the CURED corpus the adopted
      // clusters' gap is fully CLOSED and the expected
      // signal is therefore nothing —
      // `classGap.difference(kGrammarGapIds)` and `_byteGap`
      // are both empty, which is what the report line prints as
      // `recorded-vs-engine gap 0 named case(s), byte gap 0`.
      final operations = corpus.area('operations');
      final recorded = {
        for (final c in operations)
          c.id: c.expected['ok'] == true ? 'accepted' : 'rejected'
      };
      expect(_verdict.length, equals(operations.length),
          reason: 'every operations fixture must reach exactly one verdict; '
              'observed ${_verdict.length} of ${operations.length} — a replay '
              'that never ran would silently shrink the run');
      expect(_idsWhere('stored').length + _idsWhere('refused').length,
          equals(operations.length),
          reason: 'the two observed classes must partition the area');

      // (1) The buckets partition the area, and the registered
      // service-gate tables are exactly the gated population.
      final bucketSum = _tally.entries
          .where((e) => e.key.startsWith('operations.'))
          .fold<int>(0, (sum, e) => sum + e.value);
      expect(bucketSum, equals(operations.length),
          reason: 'every operations fixture must land in exactly one bucket; '
              'observed $_tally');
      expect(_tally['operations.accepted.preserve-gated'] ?? 0,
          equals(kPreserveGateExceptions.length),
          reason: 'the preserve gate must really refuse exactly the cases '
              'its table names (both directions, so the table cannot '
              'silently grow or go stale)');
      expect(_tally['operations.accepted.shape-gated'] ?? 0,
          equals(kSynthesizedShapeExceptions.length),
          reason: 'the shape gate must really refuse exactly the case its '
              'table names');

      // (2) The recorded-vs-observed CLASS disagreement.
      final acceptedIds = recorded.entries
          .where((e) => e.value == 'accepted')
          .map((e) => e.key)
          .toSet();
      final observedStored = {
        ..._idsWhere('stored'),
        ...kPreserveGateExceptions.keys,
        ...kSynthesizedShapeExceptions.keys,
      };
      final classGap = {...acceptedIds.difference(observedStored),
        ...observedStored.difference(acceptedIds)};
      final declaredGap = {...kOwnershipGapIds, kMoveGapId, ...kGrammarGapIds};
      expect(classGap.difference(declaredGap), isEmpty,
          reason: 'a case whose recorded class this engine contradicts '
              'must be named by the adoption/deferral gap list '
              '(C7a ownership, C8 same-array move, C6 grammar) — observed '
              '${classGap.difference(declaredGap)}');
      if (_corpusIsCured(corpus)) {
        // The adopted semantics are fully converged with the
        // cured expectations: the C7a/C8 gap is closed and no class gap
        // remains once the C6 register - the operations case
        // whose INPUT the adopted grammar refuses, derived and pinned by
        // the `sweep integrity` register case above - is set aside.
        expect(classGap.difference(kGrammarGapIds), isEmpty,
            reason: 'against the cured corpus the adopted C7a and C8 '
                'cases must agree with the recorded class; still '
                'disagreeing: ${classGap.difference(kGrammarGapIds)}');
        expect(_byteGap, isEmpty,
            reason: 'against the cured corpus every accepted operations case '
                'must store the recorded bytes byte-for-byte; differs: $_byteGap');
      } else {
        // Reached ONLY for an external pre-P0-c generation
        // supplied through `AISET_COMPAT_FIXTURES`: against
        // such a stale corpus the gap is EXACTLY the
        // adopted clusters, in both directions: the adopted behavior must
        // be VISIBLE (a reverted C7a or C8 change would otherwise make
        // this file agree with the retired baseline again and
        // pass silently), and no other case may drift.
        // `kGrammarGapIds` is subtracted because a stale
        // corpus cannot record the C6 grammar move: its
        // `remove_array_item_no_comma_middle` expectation was
        // generated while the comma-less form parsed, so the
        // replay of that one case disagrees with the record by
        // construction and not by regression.
        expect(classGap.difference(kGrammarGapIds), equals({kMoveGapId}),
            reason: 'the stale-corpus CLASS gap is exactly the same-array move '
                'refusal (C8): it is the one adopted case the stale corpus '
                'records with the opposite class. Observed '
                '${classGap.difference(kGrammarGapIds)} — an empty set means '
                'the C8 refusal was reverted');
        expect(_byteGap, equals(kOwnershipGapIds),
            reason: 'the stale-corpus BYTE gap is exactly the adopted comment-'
                'ownership cluster (C7a); observed $_byteGap. Missing ids mean '
                'the ownership change was reverted; extra ids are a new, '
                'unregistered byte disagreement');
      }

      // (3) The pipeline areas: replayed in full, every registered
      // divergence really landed on its corrected expectation, and
      // every recorded rejection answered with a pinned code.
      final pipelineCases = [
        ...corpus.area('pipeline_operations'),
        ...corpus.area('pipeline_rejections'),
      ];
      expect(_tally['pipeline.replayed'] ?? 0, equals(pipelineCases.length),
          reason: 'pipeline_operations + pipeline_rejections, replayed in full');
      expect(_tally['pipeline.divergences.hit'] ?? 0,
          equals(pipelineCases.where((c) => c.divergence != null).length),
          reason: 'the A39 pair and the A38 triple, each asserted against its '
              'corrected expectation');
      expect(_tally['pipeline.rejected.withCode'] ?? 0,
          equals(pipelineCases.where((c) => c.expected['result'] == 'rejected').length),
          reason: 'every recorded rejection must answer with its pinned code');

      // (4) parse_accept: the documents read back through the service are
      // exactly the documents this engine can read at all. A document it
      // cannot parse fails its OWN replay case (`load` throws), so it is
      // never a quiet skip. C6 landed with p0-3b and the committed
      // cured corpus keeps every `parse_accept` input readable, so there
      // the remainder is empty (the report line prints 60 of 60) and
      // this expect is what reconciles that population. The
      // `sweep integrity` register case derives the same
      // shape for the `operations` area, where one refused input does remain.
      final parseAccept = corpus.area('parse_accept');
      final readable = parseAccept.where((c) => _parses(c.input)).map((c) => c.id).toSet();
      expect(_tally['parse_accept.replayed'] ?? 0, equals(readable.length),
          reason: 'every parse_accept document this engine parses is read back '
              'through the service with a stored-value differential; the '
              'remainder is the grammar gap named by C6 '
              '(${parseAccept.map((c) => c.id).toSet().difference(readable)})');
      expect(_tally['parse_accept.validity-exception'] ?? 0, equals(1),
          reason: 'the one registered parser-accepts/validator-refuses case '
              '(overflowing_float, SPEC.md amendment 3)');

      // The report itself, visible in the run output.
      print('corpus sweep (${_corpusIsCured(corpus) ? 'cured 0.1.1' : 'committed d4adb45'} '
          'corpus): operations ${operations.length} replayed '
          '(${_tally['operations.accepted.stored']} stored byte-equal, '
          '${_tally['operations.accepted.shape-gated']} shape-gated, '
          '${_tally['operations.accepted.preserve-gated'] ?? 0} preserve-gated, '
          '${_tally['operations.rejected.veto']} + '
          '${_tally['operations.rejected.preservation']} refused with their '
          'service-level codes); recorded-vs-engine gap ${classGap.length} '
          'named case(s), byte gap ${_byteGap.length}; pipeline areas '
          '${_tally['pipeline.replayed']} replayed, '
          '${_tally['pipeline.divergences.hit']} divergence corrections asserted '
          '(A39 x2, A38 x3); parse_accept ${_tally['parse_accept.replayed']} of '
          '${parseAccept.length} documents read back through the service');
    });
  });
}

// -- the replay plumbing ----------------------------------------------------------

/// Asserts the registered shape of a gate-exception case: the refusal
/// code (and, for the shape gate, the `type` issue), the
/// byte-identical store, AND — the non-weakened half — our engine's
/// candidate equal to the recorded baseline output. What refuses is the
/// service-level policy, not the splice engine; the engine's byte
/// answer stays pinned.
void _expectGateRefusal(
  AisetWriteResult outcome,
  AisetMemoryStorage storage,
  CompatCase testCase,
  String baselineBytes, {
  required String code,
  required String? rule,
}) {
  expect(outcome.failure?.code, equals(code),
      reason: '${testCase.id}: the registered gate must answer $code; observed '
          '${outcome.failure?.code} — the case no longer matches its '
          'exception entry');
  expect(outcome.stored, isFalse);
  expect(storage.text, equals(testCase.input),
      reason: '${testCase.id}: a refused batch leaves the source byte-identical');
  if (rule != null) {
    expect(
      outcome.issues.any((issue) => issue.rule == rule),
      isTrue,
      reason: '${testCase.id}: the refusal must carry the `$rule` issue',
    );
  }
  expect(outcome.candidateText, equals(baselineBytes),
      reason: '${testCase.id}: our CST engine must produce the recorded baseline '
          'bytes exactly — the gate refuses those bytes, and if the '
          'candidate itself differs the registered exception is stale');
}

/// The staged operation an `operations` fixture records, mapped from the
/// raw corpus envelope (`pointer`/`source`/`target`/`new_key`) to the
/// pipeline's wire shape.
AisetOperation _operationFromRaw(Map<String, Object?> raw) => AisetOperation.fromMap({
      'op': raw['op'],
      'path': raw['pointer'] ?? raw['target'],
      if (raw['value_text'] != null) 'value_text': raw['value_text'],
      if (raw['op'] == 'move') 'from': raw['source'],
      if (raw['op'] == 'rename') 'to': raw['new_key'],
    });

/// The service payload in the fixture's field vocabulary. The unit
/// `pipeline_corpus_test.dart` records the same shape; this sweep keeps
/// its own copy because the unit suite is pinned as-is.
Map<String, Object?> _servicePayload({
  required AisetWriteResult outcome,
  required String? storedText,
  required String config,
  required String sessionText,
}) =>
    {
      'result': outcome.stored ? 'stored' : (outcome.failure == null ? 'reported' : 'rejected'),
      'stored': outcome.stored,
      'valid': outcome.valid,
      'issues': [
        for (final issue in outcome.issues)
          {'rule': issue.rule, 'path': issue.path, 'severity': issue.severity.label},
      ],
      'changedPaths': outcome.changedPaths,
      'fileUnchanged': storedText == config,
      'stateTextUnchanged': sessionText == config,
      if (outcome.stored) 'fileText': storedText,
      if (outcome.stored) 'revision': outcome.revision,
      if (outcome.stored) 'descriptorRevision': outcome.descriptorRevision,
      if (outcome.stored) 'activeRevision': outcome.activeRevision,
      if (outcome.stored) 'activeMatchesRevision': outcome.activeRevision == outcome.revision,
      if (outcome.stored) 'application': outcome.applicationState?.label,
      if (outcome.failure != null) 'errorCode': outcome.failure!.code,
    };

/// Compares issue lists as multisets of (rule, path, severity): which
/// rules fire at which pointer is the contract, the walk order is not
/// (the unit suite's convention, kept identical).
void _expectIssueMultiset(List<Object?> actual, List<Object?> expected, String id) {
  expect(actual.length, equals(expected.length),
      reason: '$id: ${_render(actual)} vs ${_render(expected)}');
  final remaining = [...expected];
  for (final issue in actual) {
    final found = (issue! as Map).cast<String, Object?>();
    final match = remaining.indexWhere((candidate) {
      final want = (candidate! as Map).cast<String, Object?>();
      return (!want.containsKey('rule') || want['rule'] == found['rule']) &&
          (!want.containsKey('path') || want['path'] == found['path']) &&
          (!want.containsKey('severity') || want['severity'] == found['severity']);
    });
    if (match < 0) fail('$id: unexpected issue $found; expected ${_render(expected)}');
    remaining.removeAt(match);
  }
  if (remaining.isNotEmpty) {
    fail('$id: missing issues ${_render(remaining)}; got ${_render(actual)}');
  }
}

String _render(List<Object?> issues) => '[${issues.map((issue) {
      final map = (issue! as Map).cast<String, Object?>();
      return '${map['rule']}@${map['path']}';
    }).join(', ')}]';

Object? _plain(Object? expected) =>
    expected is Map || expected is List ? decodeTaggedTree(expected) : expected;

/// The revision pair the case presents (the three shapes the pipeline
/// corpus records).
RevisionPair _revisionPair(String? kind, AisetSnapshot snapshot) {
  switch (kind) {
    case 'absent':
      return const RevisionPair();
    case 'stale_source':
      return RevisionPair(source: 'sha256:${'0' * 32}', descriptor: snapshot.descriptorRevision);
    case 'stale_descriptor':
      return RevisionPair(source: snapshot.sourceRevision, descriptor: 'sha256:${'0' * 32}');
    default:
      return snapshot.revisionPair;
  }
}

Limits _limits(Object? raw) {
  if (raw is! Map) return Limits.defaultProfile;
  final limits = raw.cast<String, Object?>();
  int read(String key, int fallback) => limits[key] == null ? fallback : limits[key]! as int;
  return Limits(
    maxDepth: read('max_depth', Limits.defaultProfile.maxDepth),
    maxCollectionSize: read('max_collection_size', Limits.defaultProfile.maxCollectionSize),
    maxStringLength: read('max_string_length', Limits.defaultProfile.maxStringLength),
    maxPatternLength: read('max_pattern_length', Limits.defaultProfile.maxPatternLength),
  );
}

Resolver _resolver(Object? raw) {
  final layers = (raw! as Map).cast<String, Object?>();
  Map<String, String> read(String key) => {
        for (final entry in (layers[key]! as Map).cast<String, Object?>().entries)
          entry.key: entry.value! as String,
      };
  return Resolver(
      overrides: read('overrides'), environment: read('environ'), dotenv: read('dotenv'));
}

Principal _principal(String name) => switch (name) {
      'demo' => Principal.demo(),
      'no_write' => Principal.demo(id: 'n')
          .withoutPermissions(const [AisetPermission.write, AisetPermission.editSecret]),
      'no_secret_edit' =>
        Principal.demo(id: 's').withoutPermissions(const [AisetPermission.editSecret]),
      'no_secret_read' =>
        Principal.demo(id: 'r').withoutPermissions(const [AisetPermission.readSecret]),
      'validate_only' => Principal.demo(id: 'v').withoutPermissions(const [
          AisetPermission.write,
          AisetPermission.editSecret,
          AisetPermission.validate,
        ]),
      _ => throw StateError('unknown principal $name'),
    };
