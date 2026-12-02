/// Finding R-P1-02 (HIGH): `proposal_1.md` item 1 asks the
/// whole-document replacement to go through "the same permission, PROBE
/// and CAS checks" as any other confirmed commit. The CAS and
/// permission checks already matched; the host pre-commit probe did
/// not — `importDocument` skipped `_runProbes` for BOTH modes, so a
/// replacement could store a candidate the host had vetoed.
///
/// What is pinned here:
///
///  * a probe that VETOES a `replaceDocument` candidate answers with
///    the probe's own failure, stores NOTHING, emits exactly one
///    `rejected` audit record (the existing refusal audit), and
///    notifies NO subscriber;
///  * a probe that COMPLETES lets the replacement commit;
///  * the probe sees the exact candidate's change paths (the same
///    `(before, after, changedPaths)` contract `applyOperations` gives it);
///  * the probe runs on the COMMIT only: a dry-run preview runs
///    nothing, exactly as `applyOperations` documents;
///  * a probe that THROWS is answered the established probe-failure way;
///  * the intentional asymmetry (finding R-P1-02,
///    DECISION(import-probe-parity)): a MERGE import does NOT run the
///    probe, so a veto that would stop a replacement (or
///    `applyOperations`) does not stop a merge. That preserves the
///    shipped ~53 headless merge callers byte-for-byte; extending the
///    probe to merge is a §12-level product decision, not this fix's.
///
/// Hermetic: memory storage, no fixture, no baseline, no Python.
library;

import 'package:aiset_core/aiset_core.dart';
import 'package:test/test.dart';

/// The document id every case registers under.
const String doc = 'cfg';

/// A descriptor with two writable live ints and one live string.
const String descriptor = '''
{ descriptor_version: "1.0", root: { type: "object",
    children: { a: { type: "int", minimum: 0, maximum: 100, apply: "live" },
                b: { type: "int", minimum: 0, maximum: 100, apply: "live" },
                c: { type: "string", max_length: 32, apply: "live" } } } }
''';

/// The stored document every case starts from.
const String stored = '{ a: 1, b: 1, c: "old" }';

/// A service over a fresh memory store, with the audit
/// event names collected and [probe] installed when given.
({AisetService service, AisetMemoryStorage storage, List<String> events, List<ChangeEvent> delivered})
    harness({ProbeCallback? probe}) {
  final storage = AisetMemoryStorage(initialText: stored);
  final events = <String>[];
  final delivered = <ChangeEvent>[];
  final service = AisetService(audit: (name, payload) => events.add(name))
    ..register(AisetDocumentRegistration(
        documentId: doc, storage: storage, descriptorSource: descriptor));
  if (probe != null) service.onProbeChanges(probe);
  service.subscribe(doc, const ['/a', '/b', '/c'], delivered.add, principal: Principal.demo());
  return (service: service, storage: storage, events: events, delivered: delivered);
}

/// Previews then confirms [source] under [mode]/[preference] and returns
/// the commit answer.
Future<AisetImportResult> commit(
  AisetService service,
  String source, {
  required ImportMode mode,
  MergePreference preference = MergePreference.base,
}) async {
  final review = await service.importDocument(doc, source,
      principal: Principal.demo(), mode: mode, preference: preference, dryRun: true);
  return service.importDocument(doc, source,
      principal: Principal.demo(), mode: mode, preference: preference, review: review.review);
}

void main() {
  group('R-P1-02: replaceDocument runs the host pre-commit probe', () {
    test('a probe that VETOES a replacement answers the probe failure, stores nothing, '
        'audits one `rejected` record and notifies nobody', () async {
      var calls = 0;
      List<String> probeSawPaths = const [];
      final h = harness(probe: (before, after, changedPaths) {
        calls++;
        probeSawPaths = [...changedPaths];
        return const Rejection([AisetIssue(rule: 'probe', path: '/a', message: 'no')],
            message: 'the host vetoes this candidate');
      });

      final result =
          await commit(h.service, '{ a: 7 }', mode: ImportMode.replaceDocument);

      expect(result.stored, isFalse);
      expect(result.write, isNull, reason: 'the pipeline never reached _commit');
      expect(calls, 1, reason: 'the probe ran once, on the commit');
      expect(result.failure?.code, AisetErrorCode.validationError,
          reason: 'the probe veto is reported with the probe\'s own code: ${result.failure}');
      expect(result.failure?.message, 'the host vetoes this candidate');
      expect(h.storage.text, stored, reason: 'the host veto stands: nothing was written');
      expect(h.delivered, isEmpty, reason: 'a refusal notifies nobody');
      expect(h.events.where((e) => e == 'rejected'), hasLength(1),
          reason: 'the established refusal audit ran exactly once: ${h.events}');
      expect(h.events.where((e) => e == 'operations'), isEmpty,
          reason: 'no commit happened, so no operations record: ${h.events}');
      expect(probeSawPaths, containsAllInOrder(['/a', '/b', '/c']),
          reason: 'the probe saw the replacement\'s change paths (both sides)');
    });

    test('a probe that COMPLETES lets the replacement commit normally', () async {
      var calls = 0;
      final h = harness(probe: (before, after, changedPaths) {
        calls++;
        return null; // completion without a veto
      });

      final result =
          await commit(h.service, '{ a: 7, b: 8 }', mode: ImportMode.replaceDocument);

      expect(result.failure, isNull, reason: '${result.failure}');
      expect(result.stored, isTrue);
      expect(calls, 1, reason: 'the probe ran exactly once, on the commit only');
      expect(h.storage.text, '{ a: 7, b: 8 }');
      expect(h.delivered, hasLength(1));
    });

    test('the preview (dryRun) runs NO probe, as every dry run of this service does',
        () async {
      var calls = 0;
      final h = harness(probe: (before, after, changedPaths) {
        calls++;
        return null;
      });

      await h.service.importDocument(doc, '{ a: 7 }',
          principal: Principal.demo(), mode: ImportMode.replaceDocument, dryRun: true);
      expect(calls, 0);
    });

    test('a probe that THROWS is answered the established probe-failure way '
        '(INTERNAL_ERROR), and nothing is stored', () async {
      final h = harness(probe: (before, after, changedPaths) => throw StateError('probe blew up'));

      final result = await commit(h.service, '{ a: 7 }', mode: ImportMode.replaceDocument);

      expect(result.stored, isFalse);
      expect(result.failure?.code, AisetErrorCode.internalError, reason: '${result.failure}');
      expect(h.storage.text, stored);
    });

    test('R-P1-02 INTENTIONAL ASYMMETRY: the same vetoing probe does NOT run for a MERGE '
        'import (DECISION(import-probe-parity); the shipped headless merge '
        'callers keep their probe-free behavior). Extending the probe to '
        'merge is a §12-level product decision, not this fix', () async {
      var calls = 0;
      final h = harness(probe: (before, after, changedPaths) {
        calls++;
        return const Rejection([AisetIssue(rule: 'probe', path: '/a', message: 'no')],
            message: 'the host vetoes this candidate');
      });

      final result = await commit(h.service, '{ a: 9 }',
          mode: ImportMode.merge, preference: MergePreference.update);

      expect(result.stored, isTrue, reason: '${result.failure}');
      expect(calls, 0, reason: 'merge imports do not run the probe (compat pin)');
    });

    test('control: the SAME probe that does not stop a merge DOES stop a '
        'replaceDocument, so the asymmetry is about the mode and not a broken probe',
        () async {
      var calls = 0;
      final h = harness(probe: (before, after, changedPaths) {
        calls++;
        return const Rejection([AisetIssue(rule: 'probe', path: '/a', message: 'no')],
            message: 'the host vetoes this candidate');
      });

      final merge = await commit(h.service, '{ a: 9 }',
          mode: ImportMode.merge, preference: MergePreference.update);
      final replace = await commit(h.service, '{ a: 9 }', mode: ImportMode.replaceDocument);

      expect(merge.stored, isTrue, reason: 'merge ignored the probe: ${merge.failure}');
      expect(replace.stored, isFalse, reason: 'replace honored the probe');
      expect(replace.failure?.code, AisetErrorCode.validationError);
      expect(calls, 1, reason: 'only the replacement committed a probe run');
    });
  });
}
