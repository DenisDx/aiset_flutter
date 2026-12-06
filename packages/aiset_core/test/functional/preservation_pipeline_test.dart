/// End-to-end source preservation through the real service pipeline.
///
/// Unlike `test/compat_corpus_test.dart`, which drives the raw CST editor,
/// every case here goes through [AisetService.applyOperations]: a registered
/// document, a compiled descriptor, an authorized principal, and the whole
/// `authorize → revisions → candidate → resolve → validate → preserve → probe →
/// recheck → commit → apply → audit` chain of `SPEC.md` amendment 8.
///
/// ## What each scenario asserts
///
/// * **acceptance** — the batch commits; the stored bytes equal the pinned
///   text; the stored source re-parses and the lossless tree reads it back
///   byte-for-byte (`toSource() == bytes`); comments the batch does not address
///   keep their exact UTF-8 byte offset and their exact owner, which is a much
///   stronger claim than "the text still occurs somewhere"; and the untouched
///   byte bands around the edit are pinned in length.
/// * **rejection** — a batch that must be refused (a `read_only`, `const`,
///   `required`, `secret`, closed-object or stale-revision violation) answers
///   with the documented stable code and leaves the stored bytes
///   hash-identical, and so does the service's own view of them.
///
/// The scenarios live in `preservation_scenarios.dart`, the expectation table in
/// `preservation_pins.dart`. The tests are hermetic (each gets its own
/// `Directory.systemTemp` scratch directory, removed on teardown) and
/// deterministic, and they pass with **no** `AISET_PYTHON_BASELINE` set.
///
/// ## Provenance of the encoded baseline facts
///
/// The pinned numbers were read out of the running pipeline by
/// `/tmp/dev-probe/gen_pins_file.dart`, and re-derived for the F6 row by
/// `/tmp/dev-probe/p0-1b2/gen_f6_pins.dart` after the adopted comment-ownership
/// change (see the bullet below). Where a fact is a *baseline* fact it was
/// established by **executing** the Python oracle (read-only, with
/// `PYTHONDONTWRITEBYTECODE=1`; the clone was left pristine), from scenario
/// sources dumped out of `preservation_scenarios.dart` so that both engines provably
/// process byte-identical documents. Nothing here depends on Python at
/// run time.
///
/// * `/tmp/dev-probe/gen_oracle_cases.dart` → `oracle_cases.json`: the same
///   sources and batches as JSON.
/// * `/tmp/dev-probe/oracle_functional_mirror.py` replays each batch through
///   `aiset.jsonsrc.Document.apply_set / apply_add / apply_remove` sequentially
///   over the running text, which is how the Dart pipeline builds one candidate.
///   Baseline `d4adb45`. Output summary (`/tmp/dev-probe/oracle_run.log`,
///   cross-checked by `/tmp/dev-probe/probe_parity_check.dart`): **F1, F2, F3,
///   F5, F6, F7 and F8 are byte-identical to the Dart result**
///   (`dart==python -> true` for all seven); **F4 ends in
///   `ParseError: Expected a value (line 8, column 15)`**. That cross-check was
///   made against `d4adb45` and **predates the adopted `0.1.1` engine semantics**:
///   it no longer holds for F6 (and for any case whose stored bytes comment
///   ownership changed).
/// * **Comment ownership when an edited node is removed** —
///   `/tmp/dev-probe/probe_preservation_ownership.py` (Python) against
///   `/tmp/dev-probe/probe_remove_mid.py` (Dart). F6's
///   surviving/moved/removed comment table follows the executed Python
///   `0.1.1` (`294f3db`) reading of `SPEC.md` §3 rule 2: a comment is owned by
///   the entry it belongs to, so a removed entry's **leading** *and* its
///   **same-line trailing** comment both leave with it, and a container's
///   **block-end** comment stays when the container's own value is removed.
///   `d4adb45` left the same-line trailing comment behind, re-owned to the
///   next item; that behavior was retired by the user decision of
///   2026-12-06, so the earlier byte-identity cross-check against `d4adb45` is
///   kept only as a record of how the table was first produced. The
///   F6 row itself was regenerated from the running Dart pipeline
///   (`/tmp/dev-probe/p0-1b2/gen_f6_pins.dart`), not hand-written.
/// * **CRLF and inserted lines** — `/tmp/dev-probe/probe_python_crlf_insert.py`:
///   the baseline splices an appended entry with a bare `\n` even inside a
///   CRLF document (`bare LF in out: 1`), which is what our engine does too, so
///   F1/F2 pin the resulting mixed line endings.
///   `/tmp/dev-probe/probe_cr.dart` confirms an edit never removes an existing CR.
/// * **BOM as content** — `/tmp/dev-probe/probe_bom.dart` and
///   `/tmp/dev-probe/probe_bom2.dart`: a leading U+FEFF is whitespace to both
///   engines and belongs to the revision, and an interior U+FEFF is ordinary
///   string content (F5 pins one surviving a byte-exact edit).
///   `dart:convert`'s `utf8.decode` **strips** a leading BOM, so every byte
///   comparison in the harness goes through `decodeUtf8PreserveBom`.
/// * **Trailing-comma style** — `/tmp/dev-probe/probe_inline_trailing.py` and
///   `/tmp/dev-probe/probe_f4_evidence.py`: see the divergence note below.
///
/// ## F4 is a registered divergence, not a copied baseline result
///
/// Baseline `Document(src).apply_add('/list/-', '3')` over an inline array that
/// already ends in a trailing comma produces `list: [1, 2,, 3]` — a doubled
/// separator, and the result no longer parses. Our engine produces
/// `list: [1, 2, 3,]`, which both engines read back. Per `SPEC_.md` amendment 38
/// the corrected behavior is asserted and the baseline bytes are kept as
/// evidence ([f4BaselineEvidence]); this is never a skipped test, and the
/// expectation is never weakened to match the broken output. The nearest recorded
/// items in the handoff notes for the Python team are **A9** and **A32** — the same
/// "an accepted edit destroys the source" family, but at an *object* end, so the
/// array-end shape pinned here is a new item (proposed: the next live-notes
/// entry, A46).
library;

import 'dart:convert';
import 'dart:io';

import 'package:aiset_core/aiset_core.dart';
import 'package:test/test.dart';

import '../fixtures_io.dart';
import 'preservation_pins.dart';
import 'preservation_scenarios.dart';

/// The document id every scenario registers under.
const String documentId = 'cfg';

/// The bytes the **baseline** leaves behind mid-way through F4's batch, kept as
/// evidence of the divergence described above.
///
/// This is the output of the batch's first operation,
/// `Document(src).apply_add('/list/-', '3')`, recorded by
/// `/tmp/dev-probe/probe_f4_evidence.py` against `d4adb45`. The baseline cannot
/// even finish the batch: its second operation raises
/// `ParseError: Expected a value (line 8, column 15)` because the text its
/// own first operation produced no longer parses.
const String f4BaselineEvidence = '{ // opening trivia\n'
    '  port: 1,\n'
    '  ro: "keep",\n'
    '  fixed: "nope",\n'
    '  need: 7,\n'
    '  obj: { a: "b", },\n'
    '  closed: { a: 1, },\n'
    '  list: [1, 2,, 3],\n'
    '  tail: 3,\n'
    '}';

void main() {
  group('acceptance: a committed batch preserves everything it did not address', () {
    test('the scenario set and the pin table describe the same work', () {
      // Guards against a scenario drifting away from its pin: an unpinned
      // scenario would silently assert nothing, and an unnoticed source
      // change would silently invalidate every byte offset in the table.
      expect(scenarios.map((s) => s.id), equals(pins.keys.toList()),
          reason: 'preservation_scenarios.dart and preservation_pins.dart must '
              'list the same scenarios in the same order');
      expect(scenarios.length, greaterThanOrEqualTo(6));
      for (final scenario in scenarios) {
        final document = parse(scenario.source);
        expect(document.toSource(), equals(scenario.source),
            reason: '${scenario.id}: a scenario source must itself be lossless');
        expect(utf8.encode(scenario.source).length, equals(pins[scenario.id]!.sourceBytes),
            reason: '${scenario.id}: the pinned source byte count');
        expect(scenario.operations.length, greaterThanOrEqualTo(2),
            reason: '${scenario.id}: the batch must be a batch, not one edit');
      }
    });

    test('the descriptor declares every protection the rejection half needs', () {
      // Otherwise a "refused because read_only" case could pass on an
      // unrelated rejection.
      final descriptor = compileDescriptor(scenariosDescriptor);
      expect(descriptor.nodeAt('/ro')!.readOnly, isTrue);
      expect(descriptor.nodeAt('/fixed')!.hasConst, isTrue);
      expect(descriptor.nodeAt('/need')!.required, isTrue);
      expect(descriptor.nodeAt('/secret_token')!.secret, isTrue);
      expect(descriptor.nodeAt('/closed')!.additionalChildren, isNull,
          reason: '/closed must stay a closed object for the add refusal');
      expect(descriptor.nodeAt('/obj')!.additionalChildren, isNotNull,
          reason: '/obj must accept a dynamic key for the acceptance half');
      expect(descriptor.nodeAt('/list')!.type, equals('array'));
      expect(descriptor.nodeAt('/deep')!.type, equals('object'));
    });

    for (final scenario in scenarios) {
      test('${scenario.id} ${scenario.title}', () async {
        final pin = pins[scenario.id]!;
        final harness = await _Harness.open(scenario);
        addTearDown(harness.close);

        // What the pipeline reads is what the file holds: the source
        // traveled through the file system and came back identical, BOM included.
        expect(harness.fileText, equals(scenario.source),
            reason: '${scenario.id}: the harness must not normalize its input');

        // (a) committed.
        final outcome = await harness.apply(scenario.operations);
        expect(outcome.stored, isTrue,
            reason: '${scenario.id}: ${outcome.failure?.code} '
                '${outcome.issues.map((i) => '$i').toList()} — ${scenario.batchSummary}');
        expect(outcome.failure, isNull);
        expect(outcome.valid, isTrue, reason: scenario.id);
        expect(outcome.applicationState?.label, equals(pin.application),
            reason: '${scenario.id}: the declared apply policy decides the state');
        expect(outcome.changedPaths, equals(pin.changedPaths),
            reason: '${scenario.id}: changed paths of "${scenario.batchSummary}"');
        expect(outcome.issues, isEmpty, reason: scenario.id);
        expect(outcome.revision, equals(pin.revision), reason: scenario.id);
        expect(harness.revision, equals(pin.revision),
            reason: '${scenario.id}: the store holds the reported revision');

        // Write rule 1: the exact bytes, whole document.
        final stored = harness.storedText;
        expect(stored, equals(pin.resultText), reason: scenario.id);
        expect(utf8.encode(stored).length, equals(pin.resultBytes), reason: scenario.id);
        expect(harness.fileText, equals(pin.resultText),
            reason: '${scenario.id}: the bytes on disk are the committed bytes');

        // (b) the stored source re-parses, and the tree reads it back
        // byte-for-byte.
        final reparsed = parse(stored);
        expect(reparsed.toSource(), equals(stored),
            reason: '${scenario.id}: toSource() must reproduce the stored bytes');
        expect(reparsed.paths(), equals(pin.paths), reason: scenario.id);
        expect(reparsed.formatOf(reparsed.root), equals(pin.format), reason: scenario.id);

        // The untouched-region rule, in bytes: the head and the tail no
        // operation addressed are still the source's own bytes.
        final source = utf8.encode(scenario.source);
        final result = utf8.encode(stored);
        expect(_commonPrefix(source, result), equals(pin.commonPrefixBytes),
            reason: '${scenario.id}: identical head bytes');
        expect(_commonSuffix(source, result), equals(pin.commonSuffixBytes),
            reason: '${scenario.id}: identical tail bytes');

        // (c) comment survival, write rule 2: exact byte offset and exact
        // owner — not "the text occurs somewhere".
        expect(_triviaOf(reparsed), equals(_rowsOf(pin.resultTrivia)),
            reason: '${scenario.id}: text/role/owner/UTF-8 byte span of every '
                'comment in the result');
        expect(_triviaOf(parse(scenario.source)), equals(_rowsOf(pin.sourceTrivia)),
            reason: '${scenario.id}: the pinned source trivia table must describe '
                'the pinned source');
        expect(_surviving(parse(scenario.source), reparsed),
            equals([for (final t in pin.resultTrivia) t.text]),
            reason: '${scenario.id}: the surviving comment set, in result order');
        expect(_moved(parse(scenario.source), reparsed), equals(pin.movedTrivia),
            reason: '${scenario.id}: every comment that moved is pinned with both '
                'its old and its new byte span');
        expect(_disappeared(parse(scenario.source), reparsed), equals(pin.removedTrivia),
            reason: '${scenario.id}: only a comment owned by a removed node may leave');
        expect(_arrived(parse(scenario.source), reparsed), equals(pin.addedTrivia),
            reason: '${scenario.id}: only a submitted value may bring a new comment');

        // The containment spot-check, alongside the parse equality.
        for (final marker in pin.spotChecks) {
          expect(stored, contains(marker),
              reason: '${scenario.id}: "$marker" must still be there verbatim');
        }
      });
    }

    test('an edit never drops a byte order mark, a CR, or the line-ending shape',
        () async {
      // Line-ending integrity is a separate claim from byte equality, and it
      // is the one a reserializing "fix" breaks.
      var scenariosWithSingleQuotes = 0;
      for (final scenario in scenarios) {
        final harness = await _Harness.open(scenario);
        addTearDown(harness.close);
        final outcome = await harness.apply(scenario.operations);
        expect(outcome.stored, isTrue, reason: scenario.id);
        final stored = harness.storedText;
        expect(stored.startsWith('\u{FEFF}'), equals(scenario.source.startsWith('\u{FEFF}')),
            reason: '${scenario.id}: a byte order mark is content and stays put');
        expect(stored.contains('\u{FEFF}'), equals(scenario.source.contains('\u{FEFF}')),
            reason: '${scenario.id}: a byte order mark inside a string survives');
        expect('\r\n'.allMatches(stored).length,
            greaterThanOrEqualTo('\r\n'.allMatches(scenario.source).length),
            reason: '${scenario.id}: an edit may add lines, never strip a CR');
        expect(stored.endsWith('\n'), equals(scenario.source.endsWith('\n')),
            reason: '${scenario.id}: the missing-final-newline shape survives an edit');
        expect(stored.contains('\${'), equals(scenario.source.contains('\${')),
            reason: '${scenario.id}: a placeholder is never replaced by a resolved value');
        if (scenario.source.contains('\'')) {
          scenariosWithSingleQuotes++;
          expect(stored, contains('\''),
              reason: '${scenario.id}: a single-quoted value nobody edited is not '
                  'normalized away');
        }
      }
      expect(scenariosWithSingleQuotes, greaterThanOrEqualTo(1),
          reason: 'the quoting check above would otherwise be vacuous');
    });

    test('a value the batch does not address keeps its exact literal bytes',
        () async {
      // Write rule 1 where a formatter would break it: a hexadecimal
      // number and a single-quoted string, both untouched.
      const source = '{\n  // keep me\n  port: 0x10, host: \'h\', need: 7, tail: 1\n}\n';
      const batch = [
        AisetOperation(kind: AisetOperationKind.set, path: '/tail', valueText: '2'),
      ];
      final harness = await _Harness.withSource(source);
      addTearDown(harness.close);
      final outcome = await harness.apply(batch);
      expect(outcome.stored, isTrue, reason: '${outcome.failure?.code} ${outcome.issues}');
      expect(harness.storedText,
          equals('{\n  // keep me\n  port: 0x10, host: \'h\', need: 7, tail: 2\n}\n'),
          reason: 'the hex literal and the single quotes are untouched bytes');
      expect(parse(harness.storedText).toSource(), equals(harness.storedText));
    });

    test('F4 asserts the correction and keeps the baseline bytes as evidence', () {
      // `SPEC_.md` amendment 38: a wrong baseline output is corrected and
      // asserted, the baseline result is recorded next to it, and the case
      // is never skipped.
      final corrected = pins['F4']!.resultText;
      expect(corrected, contains('list: [1, 2, 3,]'),
          reason: 'the corrected append keeps the array\u0027s own trailing-comma style');
      expect(f4BaselineEvidence, contains('list: [1, 2,, 3]'),
          reason: 'the baseline emitted a doubled separator');
      expect(firstByteDifference(utf8.encode(corrected), utf8.encode(f4BaselineEvidence)),
          isNotNull,
          reason: 'the divergence is stale if the correction equals the baseline bytes');
      expect(parse(corrected).paths(), contains('/list/2'),
          reason: 'the corrected result is a document the engine reads');
      // The baseline result is not a document either engine can read.
      expect(
          () => parse(f4BaselineEvidence),
          throwsA(isA<Json5ParseException>()
              .having((e) => e.code, 'code', 'PARSE_ERROR')
              .having((e) => e.line, 'line', 8)
              .having((e) => e.column, 'column', 15)),
          reason: 'line 8 column 15 is the position the baseline itself reported');
    });
  });

  group('rejection: a refused batch leaves the document byte-for-byte unchanged', () {
    for (final scenario in scenarios) {
      final pin = pins[scenario.id]!;
      test('${scenario.id} refuses "${_refusalSummary(scenario)}" with ${pin.refusalCode}',
          () async {
        final harness = await _Harness.open(scenario);
        addTearDown(harness.close);
        final committed = await harness.apply(scenario.operations);
        expect(committed.stored, isTrue, reason: '${scenario.id}: the setup batch must commit');

        final bytesBefore = utf8.encode(harness.storedText);
        final hashBefore = sourceRevisionOfBytes(bytesBefore);
        final result =
            await harness.apply(pin.refusal, principal: refusalPrincipalOf(pin.refusalPrincipal));

        // The documented result class and stable code.
        expect(result.stored, isFalse, reason: scenario.id);
        expect(result.rejected, isTrue, reason: scenario.id);
        expect(result.failure, isA<AisetFailure>(), reason: scenario.id);
        expect(result.failure!.code, equals(pin.refusalCode), reason: scenario.id);
        expect(AisetErrorCode.all, contains(pin.refusalCode),
            reason: '${scenario.id}: a refusal names one of the 18 stable codes');
        expect(result.applicationState, isNull,
            reason: '${scenario.id}: nothing committed, so there is no application state');
        expect(result.changedPaths, isEmpty, reason: scenario.id);
        expect([for (final i in result.issues) '${i.rule}@${i.path}'], equals(pin.refusalRules),
            reason: scenario.id);
        expect(result.candidateText != null, equals(pin.refusalHasCandidate),
            reason: '${scenario.id}: a candidate is reported only where the '
                'pipeline actually built one');
        expect(result.revision, equals(pin.revision),
            reason: '${scenario.id}: a refusal reports the revision that is stored');

        // Write rule 7, in bytes: identical before and after, by hash and by
        // content, in the store, on disk, and in the service's own view.
        final bytesAfter = utf8.encode(harness.storedText);
        expect(sourceRevisionOfBytes(bytesAfter), equals(hashBefore), reason: scenario.id);
        expect(bytesAfter, equals(bytesBefore), reason: '${scenario.id}: byte-for-byte equal');
        expect(bytesAfter.length, equals(pin.resultBytes), reason: scenario.id);
        expect(harness.storedText, equals(pin.resultText), reason: scenario.id);
        expect(harness.fileBytes, equals(bytesBefore),
            reason: '${scenario.id}: the bytes on disk did not move either');
        final session = await harness.reload();
        expect(session.sourceText, equals(pin.resultText),
            reason: '${scenario.id}: the service session view is unchanged');
        expect(session.revisionPair.source, equals(pin.revision),
            reason: '${scenario.id}: the revision did not move either');
      });
    }

    test('a protection refusal never quotes a submitted or a stored value', () async {
      // `SPEC.md` amendment 26 / SEC-01: the reason channel names rules and
      // pointers, never values.
      final scenario = scenarios.firstWhere((s) => s.id == 'F5');
      final pin = pins['F5']!;
      final harness = await _Harness.open(scenario);
      addTearDown(harness.close);
      await harness.apply(scenario.operations);
      final result =
          await harness.apply(pin.refusal, principal: refusalPrincipalOf('noSecretEdit'));
      expect(result.failure!.code, equals('SECRET_ACCESS_DENIED'));
      final rendered = '${result.failure!.message} ${result.failure!.detail} '
          '${[for (final i in result.issues) '${i.rule}${i.path}${i.message}'].join()}';
      expect(rendered, isNot(contains('stolen')), reason: 'a refusal must not echo the submission');
      expect(rendered, isNot(contains('s3cr3t')), reason: 'a refusal must not echo a stored secret');
      expect(rendered, isNot(contains('\u{1F680}')),
          reason: 'a refusal must not echo a value from elsewhere in the document');
    });

    test('an absent revision pair is REVISION_REQUIRED and writes nothing', () async {
      final harness = await _Harness.open(scenarios.first);
      addTearDown(harness.close);
      final bytesBefore = utf8.encode(harness.storedText);
      final result = await harness.service.applyOperations(documentId,
          scenarios.first.operations,
          expected: const RevisionPair(), principal: Principal.demo());
      expect(result.stored, isFalse);
      expect(result.failure!.code, equals('REVISION_REQUIRED'));
      expect(utf8.encode(harness.storedText), equals(bytesBefore));
      expect(harness.fileBytes, equals(bytesBefore));
    });

    test('a stale source revision is REVISION_CONFLICT and writes nothing', () async {
      final harness = await _Harness.open(scenarios.first);
      addTearDown(harness.close);
      final bytesBefore = utf8.encode(harness.storedText);
      final pair = (await harness.reload()).revisionPair;
      final result = await harness.service.applyOperations(documentId,
          scenarios.first.operations,
          expected: RevisionPair(source: 'sha256:${'0' * 32}', descriptor: pair.descriptor),
          principal: Principal.demo());
      expect(result.stored, isFalse);
      expect(result.failure!.code, equals('REVISION_CONFLICT'));
      expect(utf8.encode(harness.storedText), equals(bytesBefore));
      expect(harness.fileBytes, equals(bytesBefore));
    });

    test('a write without the write permission is FORBIDDEN and writes nothing', () async {
      final harness = await _Harness.open(scenarios.first);
      addTearDown(harness.close);
      final bytesBefore = utf8.encode(harness.storedText);
      final pair = (await harness.reload()).revisionPair;
      final readOnly =
          Principal.demo(id: 'ro').withoutPermissions(const [AisetPermission.write]);
      final result = await harness.service.applyOperations(documentId,
          scenarios.first.operations,
          expected: pair, principal: readOnly);
      expect(result.stored, isFalse);
      expect(result.failure!.code, equals('FORBIDDEN'));
      expect(utf8.encode(harness.storedText), equals(bytesBefore));
      expect(harness.fileBytes, equals(bytesBefore));
    });
  });
}

/// The rejection batch of [scenario], as it appears in the test name.
String _refusalSummary(Scenario scenario) =>
    pins[scenario.id]!.refusal.map((o) => '${o.kind.label} ${o.path}').join('; ');

// -- the harness ---------------------------------------------------------

/// One scenario, registered and ready. Every committed write is mirrored into
/// a scratch file, and every read asserts that the file and the store agree,
/// so a preservation claim is made about bytes a host could read back and not
/// about a string a test double kept to itself.
///
/// The store itself is [AisetMemoryStorage], which implements the same
/// [AisetStorage] port as every real adapter and declares honest
/// capabilities (`persistent: false`, `conditionalWrite: true`), so the
/// compare-and-swap contract `SPEC.md` amendment 8 relies on is the one under test
/// rather than a stub. `Directory.systemTemp` is the only path this test
/// touches, and [close] removes it.
class _Harness {
  _Harness._({
    required this.service,
    required this.directory,
    required this.file,
    required this.storage,
  });

  /// Registers [scenario]'s source, read back from a scratch file so a
  /// byte-normalizing layer could never be blamed for a green result.
  static Future<_Harness> open(Scenario scenario) => withSource(scenario.source);

  /// Registers [source] verbatim under the shared document id.
  static Future<_Harness> withSource(String source) async {
    final directory = await Directory.systemTemp.createTemp('aiset_functional_');
    final file = File(join(directory.path, 'config.json5'))..writeAsBytesSync(utf8.encode(source));
    // `dart:convert` strips a leading BOM on decode, so the bytes on
    // disk come back through the preserving decoder.
    final storage = _FileMirrorStorage(
      file: file,
      inner: AisetMemoryStorage(initialText: decodeUtf8PreserveBom(file.readAsBytesSync())),
    );
    final service = AisetService()
      ..register(AisetDocumentRegistration(
        documentId: documentId,
        storage: storage,
        descriptorSource: scenariosDescriptor,
      ));
    final harness = _Harness._(
      service: service,
      directory: directory,
      file: file,
      storage: storage,
    );
    await harness.reload();
    return harness;
  }

  /// The service under test.
  final AisetService service;

  /// The scratch directory of this harness.
  final Directory directory;

  /// The scratch document.
  final File file;

  final _FileMirrorStorage storage;
  RevisionPair? _pair;

  /// The stored source text, verbatim, as the store holds it.
  String get storedText => storage.text;

  /// The stored text as it stands in the scratch file.
  String get fileText => decodeUtf8PreserveBom(file.readAsBytesSync());

  /// The stored bytes as they stand in the scratch file.
  List<int> get fileBytes => file.readAsBytesSync();

  /// The revision of the stored bytes.
  String get revision => storage.revision!;

  /// Re-reads the document and remembers the revision pair a write must present.
  Future<AisetSnapshot> reload() async {
    final snapshot = await service.load(documentId, principal: Principal.demo());
    _pair = snapshot.revisionPair;
    return snapshot;
  }

  /// Applies [operations] through the pipeline with the current pair.
  Future<AisetWriteResult> apply(List<AisetOperation> operations, {Principal? principal}) async {
    final pair = _pair ?? (await reload()).revisionPair;
    final result = await service.applyOperations(documentId, operations,
        expected: pair, principal: principal ?? Principal.demo());
    if (result.stored) await reload();
    return result;
  }

  /// Removes the scratch directory.
  void close() {
    if (directory.existsSync()) directory.deleteSync(recursive: true);
  }
}

/// The [AisetStorage] seam that mirrors every committed write into a
/// scratch file.
///
/// The point is that a preservation claim is made about bytes a host could
/// read back, not about a string a test double kept in memory: [read]
/// serves the memory store (which is what the pipeline's
/// compare-and-swap wrote) and asserts the file holds the same bytes.
final class _FileMirrorStorage implements AisetStorage {
  _FileMirrorStorage({required this.file, required this.inner});

  /// The scratch document.
  final File file;

  /// The store the pipeline actually commits through.
  final AisetMemoryStorage inner;

  @override
  AisetStorageCapabilities get capabilities => inner.capabilities;

  @override
  Future<AisetStoredDocument> read() async {
    final stored = await inner.read();
    final mirror = decodeUtf8PreserveBom(file.readAsBytesSync());
    if (mirror != stored.sourceText) {
      throw StateError('the scratch file and the store disagree: '
          '${utf8.encode(mirror).length} bytes on disk vs '
          '${utf8.encode(stored.sourceText).length} in the store');
    }
    return stored;
  }

  @override
  Future<AisetCommitResult> compareAndSwap(
      {required String expectedRevision, required String sourceText}) async {
    final result =
        await inner.compareAndSwap(expectedRevision: expectedRevision, sourceText: sourceText);
    if (result.isCommitted) file.writeAsBytesSync(utf8.encode(sourceText));
    return result;
  }

  @override
  Future<AisetCommitResult> createIfAbsent(String sourceText) async {
    final result = await inner.createIfAbsent(sourceText);
    if (result.isCommitted) file.writeAsBytesSync(utf8.encode(sourceText));
    return result;
  }

  /// The stored text.
  String get text => inner.text!;

  /// The stored revision.
  String? get revision => inner.revision;
}

// -- trivia comparison ---------------------------------------------------

/// One comment of [document] as a comparable row: verbatim text, the
/// ownership role the parser assigned, the pointer of its owner
/// (`<document>` for the document, the empty string for the root value), and
/// its span in **UTF-8 byte offsets**.
List<Object> _triviaRow(
        Json5Document document, CommentNode comment, Map<Object, String> owners) =>
    [
      comment.text,
      comment.role?.name ?? 'null',
      owners[comment.owner] ?? '<unknown>',
      document.offsets.byteOf(comment.span.startUnit),
      document.offsets.byteOf(comment.span.endUnit),
    ];

/// Every comment of [document], in source order.
List<List<Object>> _triviaOf(Json5Document document) {
  final owners = _ownerIndex(document);
  return [for (final c in document.comments) _triviaRow(document, c, owners)];
}

/// The pinned table in the same comparable shape.
List<List<Object>> _rowsOf(List<Trivia> rows) => [
      for (final r in rows) [r.text, r.role, r.owner, r.startByte, r.endByte],
    ];

/// Node identity to pointer, matching how the CST records comment ownership:
/// an entry node and the value node it holds share a pointer, and the
/// document itself is not a node.
Map<Object, String> _ownerIndex(Json5Document document) {
  final map = <Object, String>{document: '<document>', document.root: ''};
  void walk(ValueNode node, String pointer) {
    map[node] = pointer;
    if (node is ObjectNode) {
      for (final member in node.members) {
        final child = '$pointer${pointerOfTokens([member.label])}';
        map[member] = child;
        walk(member.value, child);
      }
    } else if (node is ArrayNode) {
      for (var index = 0; index < node.items.length; index++) {
        final child = '$pointer/$index';
        map[node.items[index]] = child;
        walk(node.items[index].value, child);
      }
    }
  }

  walk(document.root, '');
  return map;
}

/// The comments of [before] still present in [after], in the order [after]
/// lists them.
List<String> _surviving(Json5Document before, Json5Document after) {
  final texts = before.comments.map((c) => c.text).toSet();
  return [for (final c in after.comments) if (texts.contains(c.text)) c.text];
}

/// Comments of [before] whose byte span changed, mapped to
/// `[oldStart, oldEnd, newStart, newEnd]`.
Map<String, List<int>> _moved(Json5Document before, Json5Document after) {
  final old = <String, List<int>>{
    for (final c in before.comments)
      c.text: [before.offsets.byteOf(c.span.startUnit), before.offsets.byteOf(c.span.endUnit)],
  };
  final out = <String, List<int>>{};
  for (final c in after.comments) {
    final was = old[c.text];
    final now = [
      after.offsets.byteOf(c.span.startUnit),
      after.offsets.byteOf(c.span.endUnit),
    ];
    if (was != null && (was[0] != now[0] || was[1] != now[1])) {
      out[c.text] = [...was, ...now];
    }
  }
  return out;
}

/// Comments of [before] that [after] does not have at all: the ones the batch
/// destroyed. Only a comment owned by a removed node may appear here.
List<String> _disappeared(Json5Document before, Json5Document after) {
  final kept = after.comments.map((c) => c.text).toSet();
  return [for (final c in before.comments) if (!kept.contains(c.text)) c.text];
}

/// Comments [after] has that [before] did not: the ones a submitted value
/// brought in.
List<String> _arrived(Json5Document before, Json5Document after) {
  final had = before.comments.map((c) => c.text).toSet();
  return [for (final c in after.comments) if (!had.contains(c.text)) c.text];
}

/// How many bytes [a] and [b] share at the head.
int _commonPrefix(List<int> a, List<int> b) {
  var i = 0;
  while (i < a.length && i < b.length && a[i] == b[i]) {
    i++;
  }
  return i;
}

/// How many bytes [a] and [b] share at the tail, not counting the shared head.
int _commonSuffix(List<int> a, List<int> b) {
  final stop = _commonPrefix(a, b);
  var i = 0;
  while (i < a.length - stop &&
      i < b.length - stop &&
      a[a.length - 1 - i] == b[b.length - 1 - i]) {
    i++;
  }
  return i;
}
