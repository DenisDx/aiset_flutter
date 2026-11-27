/// SEC-01 at the service level: a secret subtree is unavailable
/// without the permission on every surface the core has today
/// (`SPEC.md` amendments 2, 9 and 26; acceptance SEC-01; the matrix
/// sentence of amendment 25: "a secret under a union, array or subtree does
/// not leak through an ancestor read, the search index, annotations,
/// diagnostics, AI tools or logs").
///
/// The corpus pins the views rule engine by engine
/// (`pipeline_corpus_test.dart`, `preservation_pipeline_test.dart`); this
/// file drives documents through `AisetService` the way a host would,
/// over the four descriptor shapes amendment 25 names (a
/// top-level secret, a secret inside an object, a secret inside an array of
/// objects, a secret under a union alternative) crossed with the four
/// principals (demo, no `settings_read_secret`, no `settings_edit_secret`,
/// no `settings_write`). Every no-leak assertion scans the serialized
/// surface for the full marker AND for its prefixes, so a value clipped
/// into a message still fails.
///
/// The last group is different in kind: rather than pinning one shape, it
/// enumerates every surface that returns document DATA (the service reads,
/// the write/validate `candidateText`s, `confirmApplied`, and the bootstrap
/// `loaded`/`recoveredFromLkg`/`startedEmpty` reports) against every secret
/// shape the file defines plus a secret declared on the ROOT and a secret
/// that reaches the caller only as a resolved DEFAULT, on the two
/// principals that must never receive a value. That is the structural
/// prevention for this file's whole defect family (stage-2 review finding
/// TESTGAP-1): every instance so far was one more data surface that skipped
/// the authorization gate, and a table over the surfaces fails on the next one
/// instead of waiting for someone to think of it.
///
/// The rules pinned here, each cited again at its assertion: the redacted
/// snapshot shape (amendment 2 with the A40 correction of `SPEC_.md`
/// 38), the `get` subtree refusal, the withheld `sourceText`, the
/// subscription filter (amendment 9) and the values-free reason channel
/// (amendment 26).
///
/// ## What is deliberately NOT tested here, and why
/// `export_secrets` (`SPEC_.md` amendment 45), the editor search surface
/// (`SPEC.md` amendments 15/16) and the doctor report (amendment 13)
/// have NO implementation in this tree — `grep` finds no
/// export/omission helper, no search entry point and no doctor
/// anywhere in `packages/*/lib`. Amendments 40 and 44 (masking)
/// are stage-5 presentation. Testing them now would test a fiction, so
/// they are reported as a coverage gap instead. What
/// amendment 45's promise RESTS on — under the base-or-update merge
/// of `SPEC.md` amendment 7 a key the update does not carry is not
/// written — IS production code, and is tested at the merge level below,
/// including the array limitation amendment 45 requires to stay visible.
///
/// ## Known defect this file reports (finding T2C-SECR-01, HIGH, OUR code) — FIXED
/// This is a defect in THIS implementation, not a Python parity
/// question, so it is NOT an entry for the Python handoff notes: the baseline
/// has no `candidateText` surface at all. The A40/A41 family is
/// named only because it is the same class of miss.
/// `AisetWriteResult.candidateText` and `AisetValidationResult.candidateText`
/// used to return the COMPLETE stored source — the verbatim secret values of a
/// document included — to a principal with no `settings_read_secret`, on the
/// dry run, on a successful write and on a `VALIDATION_ERROR`
/// refusal alike, while the parallel surface `AisetSnapshot.sourceText`
/// THROWS `SECRET_ACCESS_DENIED` for that principal over exactly those
/// bytes. One surface refusing and another handing out the same text is
/// the A40/A41 defect family, and SEC-01 says "on every surface". The last
/// group asserts the CORRECTED rule; `AisetService._candidateForPrincipal`
/// now implements it and the group is GREEN, pinned
/// as a regression rather than a report.
/// The same "every surface" miss existed on the VALUE views for a secret
/// declared on an ARRAY ITEM node; it is fixed and pinned by the
/// `SEC-01 array-item secret` group above.
///
/// ## Provenance (executed probes, 2026-11-14, 7a7d6ef + dirty 2E tree)
/// `/tmp/dev-probe/t2c/probe/bin/probe{1,3,6,7,11,13,15}.dart` — every
/// expected value is an executed outcome, never a reading of the
/// production source. Hermetic: no Python, no `AISET_PYTHON_BASELINE`,
/// in-memory storage only.
library;

import 'dart:convert';

import 'package:aiset_core/aiset_core.dart';
import 'package:test/test.dart';

import '../test_utils/scripted_storage.dart';

/// The document id every case registers under.
const String secDocument = 'cfg';

/// The descriptor with all four secret shapes.
///
/// `apply: "live"` on the writable fields keeps the application step out of
/// the way: the writes under test commit and apply, and no assertion about
/// the secret rule depends on the policy.
const String secDescriptor = '''
{ descriptor_version: "1.0", project: "sec-func", config_version: "1",
  root: { type: "object",
    children: {
      port:      { type: "int", minimum: 1, maximum: 65535, apply: "live" },
      label:     { type: "string", apply: "live" },
      api_token: { type: "string", secret: true, apply: "live" },
      vault:     { type: "object", children: {
                     title: { type: "string" },
                     passphrase: { type: "string", secret: true, apply: "live" } } },
      accounts:  { type: "array", children: { type: "object", children: {
                     user: { type: "string" },
                     tok:  { type: "string", secret: true, apply: "live" } } } },
      shape:     { type: "union", children_options: [
                     { type: "object", children: { plain: { type: "int" } } },
                     { type: "object", children: {
                         mode:   { type: "string" },
                         bearer: { type: "string", secret: true, apply: "live" } } } ] },
    } } }
''';

/// The stored document, valid as loaded.
const String secSource = '''
{
  port: 8443,
  label: "gateway",
  api_token: "MKkAlpha7",
  vault: { title: "main", passphrase: "MKkBeta7" },
  accounts: [ { user: "ann", tok: "MKkGamma7" }, { user: "bob", tok: "MKkDelta7" } ],
  shape: { mode: "hard", bearer: "MKkEps7" },
}
''';

/// The secret VALUES of [secSource].
///
/// Distinct strings sharing the `MKk` prefix, so a scan that finds no
/// marker also proves no value was echoed under another name.
const List<String> secretValues = [
  'MKkAlpha7',
  'MKkBeta7',
  'MKkGamma7',
  'MKkDelta7',
  'MKkEps7',
];

/// The value a case writes, so a refusal can be proven not to
/// have written the SUBMITTED value either.
const String submittedMarker = 'MKkSubmit';

// ---------------------------------------------------------------------------
// The array-item fixtures (`SEC-01`, amendment 25: "a secret
// under a union, ARRAY or subtree"). The main document above declares
// its secret on a MEMBER of each array item; these two fixtures declare it on
// the ITEM node itself, where no member lookup can find
// it. Distinct `Vkk` markers so a leak of one fixture cannot
// satisfy the other's no-leak scan.
// ---------------------------------------------------------------------------

/// A array whose every item is secret-governed by the array's `children`.
const String arrDescriptor = '''
{ descriptor_version: "1.0", project: "sec-func-array", config_version: "1",
  root: { type: "object",
    children: {
      list:  { type: "array", children: { type: "string", secret: true, apply: "live" } },
      label: { type: "string", apply: "live" },
    } } }
''';

/// The stored document of [arrDescriptor].
const String arrSource = '{ list: ["VkkArr1", "VkkArr2"], label: "ok" }';

/// The secret VALUES of [arrSource].
const List<String> arrSecretValues = ['VkkArr1', 'VkkArr2'];

/// A array whose item governor is POSITIONAL: only the item at index 1 is
/// secret, so the redaction is visible as one missing element.
const String mixDescriptor = '''
{ descriptor_version: "1.0", project: "sec-func-array", config_version: "1",
  root: { type: "object",
    children: {
      list:  { type: "array", children_options: [
                 { type: "string" },
                 { type: "string", secret: true },
                 { type: "string" } ] },
      label: { type: "string", apply: "live" },
    } } }
''';

/// The stored document of [mixDescriptor].
const String mixSource = '{ list: ["pub1", "VkkArr1", "pub2", "pub3"], label: "ok" }';

/// The outermost secret pointers the descriptor declares, sorted — exactly
/// what the redaction report names.
const List<String> secretPointers = [
  '/accounts/0/tok',
  '/accounts/1/tok',
  '/api_token',
  '/shape/bearer',
  '/vault/passphrase',
];

/// The pointers a principal without the secret read permission keeps: the
/// open members of the same subtrees, sorted.
const List<String> openPointers = [
  '/accounts/0/user',
  '/accounts/1/user',
  '/label',
  '/port',
  '/shape/mode',
  '/vault/title',
];

Principal get _demo => Principal.demo();

/// Demo minus the secret READ.
Principal get _noRead =>
    Principal('no-read-secret', AisetPermission.all.difference({AisetPermission.readSecret}));

/// Demo minus the secret EDIT.
Principal get _noEdit =>
    Principal('no-edit-secret', AisetPermission.all.difference({AisetPermission.editSecret}));

/// Demo minus WRITE.
Principal get _noWrite =>
    Principal('no-write', AisetPermission.all.difference({AisetPermission.write}));

/// No permissions at all: the shape of an anonymous or unrelated caller.
Principal get _zero => Principal('zero', const <String>{});

/// The service of the running case, rebuilt by [openSec].
late AisetService service;

/// The store behind [service], rebuilt by [openSec].
late AisetMemoryStorage store;

/// The running case's audit records.
final List<(String, Map<String, Object?>)> auditRecords =
    <(String, Map<String, Object?>)>[];

/// Builds a fresh store + service over [source] and loads it as [principal].
Future<void> openSec({String source = secSource, Principal? principal}) async {
  auditRecords.clear();
  final freshStore = AisetMemoryStorage(initialText: source);
  final freshService =
      AisetService(
          audit: (name, payload) => auditRecords.add((name, Map.of(payload))))
        ..register(AisetDocumentRegistration(
            documentId: secDocument,
            storage: freshStore,
            descriptorSource: secDescriptor));
  await freshService.load(secDocument, principal: principal ?? _demo);
  store = freshStore;
  service = freshService;
}

void main() {
  setUp(() => openSec());

  // ------------------------------------------------------- load surfaces --
  group('load: the value views drop every secret subtree', () {
    test('the demo principal sees the secrets verbatim (the control)', () async {
      final snapshot = await service.load(secDocument, principal: _demo);
      final rendered = jsonEncode(snapshot.effectiveTree);
      for (final value in secretValues) {
        expect(rendered, contains(value),
            reason: 'the permitted read MUST see the value, or every '
                'no-leak assertion below would pass vacuously');
      }
      expect(snapshot.sourceText, contains('MKkAlpha7'));
      expect(snapshot.rawSourceVisible, isTrue);
      final seen = snapshot.provenance.keys.toList()..sort();
      final declared = <String>[...openPointers, ...secretPointers]..sort();
      expect(seen, declared, reason: 'the permitted read names every path');
    });

    test('a principal without settings_read_secret gets no secret value and '
        'no prefix of one, on any surface of the snapshot', () async {
      final snapshot = await service.load(secDocument, principal: _noRead);
      final surfaces = <String, Object?>{
        'effectiveTree': snapshot.effectiveTree,
        'storedTree': snapshot.storedTree,
        'activeTree': snapshot.activeTree,
        'provenance': snapshot.provenance.map((k, v) => MapEntry(k, v.toMap())),
        'issues': [for (final i in snapshot.issues) i.toMap()],
        'revisions': snapshot.revisionPair.toString(),
        'identity': '${snapshot.documentId}|${snapshot.loadedFrom}|'
            '${snapshot.invalidReason}',
      };
      for (final entry in surfaces.entries) {
        final rendered = jsonEncode(entry.value);
        for (final value in secretValues) {
          expect(rendered, isNot(contains(value)),
              reason: '${entry.key}: a secret value reached an unauthorized view');
          for (final part in _prefixesOf(value)) {
            expect(rendered, isNot(contains(part)),
                reason: '${entry.key}: a prefix of the secret "$value" '
                    'reached an unauthorized view');
          }
        }
      }
    });

    test('the redaction removes the SHAPE: the secret key is gone, its '
        'siblings and the array items stay', () async {
      final snapshot = await service.load(secDocument, principal: _noRead);
      final effective = snapshot.effectiveTree! as Map<Object?, Object?>;
      expect(effective.keys.toList(), ['port', 'label', 'vault', 'accounts', 'shape']);
      expect((effective['vault']! as Map).keys.toList(), ['title'],
          reason: 'the secret child is ABSENT, not replaced by a '
              'placeholder — a placeholder would still disclose the key '
              'and invite a reader to guess');
      final accounts = effective['accounts']! as List;
      expect(accounts, hasLength(2), reason: 'the array keeps its items');
      for (final item in accounts.cast<Map<Object?, Object?>>()) {
        expect(item.keys.toList(), ['user']);
      }
      expect((effective['shape']! as Map).keys.toList(), ['mode'],
          reason: 'a secret under a UNION alternative follows the same rule');
      expect(snapshot.provenance.keys.toList()..sort(), openPointers,
          reason: 'provenance names only the paths this principal may see');
    });

    test('one secret_redacted warning per outermost secret pointer: '
        'the PATH is reported, the value is not', () async {
      final snapshot = await service.load(secDocument, principal: _noRead);
      final redacted = [
        for (final issue in snapshot.issues)
          if (issue.rule == 'secret_redacted') issue.path
      ]..sort();
      expect(redacted, secretPointers,
          reason: 'SPEC.md amendment 2 / SEC-01: the report says WHERE '
              'something is withheld and nothing else');
      for (final issue in snapshot.issues.where((i) => i.rule == 'secret_redacted')) {
        expect(issue.severity, AisetSeverity.warning, reason: issue.path);
        expectNoSecrets(issue.message, reason: 'the ${issue.path} report');
      }
      expect(snapshot.rawSourceVisible, isFalse);
      expect(
          () => snapshot.sourceText,
          throwsA(isA<AisetFailure>()
              .having((f) => f.code, 'code', AisetErrorCode.secretAccessDenied)),
          reason: 'the stored text holds every secret verbatim, so it is '
              'refused outright rather than redacted');
    });

    test('a principal missing only settings_edit_secret or '
        'settings_write still reads every secret: the read rule is exactly '
        'the read permission', () async {
      for (final principal in [_noEdit, _noWrite]) {
        final snapshot = await service.load(secDocument, principal: principal);
        expect(jsonEncode(snapshot.effectiveTree), contains('MKkAlpha7'),
            reason: principal.id);
        expect(snapshot.rawSourceVisible, isTrue, reason: principal.id);
        expect(snapshot.issues.where((i) => i.rule == 'secret_redacted'), isEmpty,
            reason: principal.id);
      }
    });

    test('the root pointer of a document that declares a secret '
        'is refused for the unauthorized principal — the '
        'whole-document read is an ancestor read (amendment 25)',
        () async {
      await expectLater(
          service.get(secDocument, '', principal: _noRead),
          throwsA(isA<AisetFailure>()
              .having((f) => f.code, 'code', AisetErrorCode.secretAccessDenied)),
          reason: 'the "does not leak through an ancestor read" case: '
              'root is every secret\'s ancestor');
    });
  });

  // ------------------------------------------------------------- get() --
  group('get: refused inside a secret subtree, answered outside it',
      () {
    test('every pointer at or under a secret subtree is '
        'SECRET_ACCESS_DENIED without the read permission', () async {
      const refused = [
        '/api_token',
        '/vault',
        '/vault/passphrase',
        '/accounts',
        '/accounts/0',
        '/accounts/0/tok',
        '/accounts/1',
        '/accounts/1/tok',
        '/shape',
        '/shape/bearer',
      ];
      for (final pointer in refused) {
        final failure =
            await captureFailure(() => service.get(secDocument, pointer, principal: _noRead));
        expect(failure, isNotNull, reason: pointer);
        expect(failure!.code, AisetErrorCode.secretAccessDenied, reason: pointer);
        expectNoSecrets(failure.message, reason: 'the $pointer refusal');
        expect(failure.message, contains(pointer), reason: pointer);
      }
    });

    test('the refusal says a redacted fragment is NOT returned', () async {
      final failure =
          await captureFailure(() => service.get(secDocument, '/vault', principal: _noRead));
      expect(failure!.message, contains('redacted fragment is not returned'),
          reason: 'the message states the rule the caller has to respect: '
              'there is no partial answer to ask for');
    });

    test('an open sibling IS answered, with the source slice withheld '
        'because the DOCUMENT holds an inaccessible secret', () async {
      const answered = ['/port', '/label', '/vault/title', '/accounts/0/user', '/shape/mode'];
      for (final pointer in answered) {
        final result = await service.get(secDocument, pointer, principal: _noRead);
        expect(result.exists, isTrue, reason: pointer);
        expect(result.secret, isFalse, reason: pointer);
        expect(result.effective, isNotNull, reason: pointer);
        expect(result.sourceText, isNull,
            reason: '$pointer: the exact slice comes from the raw source text, '
                'which this principal may not read — the value is answered '
                'and the text is not');
        expect(result.provenance, isNotNull, reason: pointer);
      }
      final shape = await service.get(secDocument, '/shape/mode', principal: _noRead);
      expect(shape.effective, 'hard',
          reason: 'the open member of a union alternative that also carries a '
              'secret stays readable');
    });

    test('the same pointers answer WITH the read permission, source slice '
        'included', () async {
      final result = await service.get(secDocument, '/api_token', principal: _demo);
      expect(result.secret, isTrue);
      expect(result.effective, 'MKkAlpha7');
      expect(result.sourceText, contains('MKkAlpha7'));
      expect(result.path, '/api_token');
    });

    test('an UNDECLARED pointer is a plain NOT_FOUND, not a secret answer in '
        'disguise, and it discloses nothing', () async {
      final failure =
          await captureFailure(() => service.get(secDocument, '/undeclared', principal: _noRead));
      expect(failure!.code, AisetErrorCode.notFound);
      expectNoSecrets(failure.message, reason: 'the NOT_FOUND message');
    });
  });

  // ------------------------------------------------------- subscriptions --
  group('events: the permission filter does not leak a secret subtree', () {
    test('a subscriber without the read permission gets NO event for a '
        'secret change, and the suppression is audited', () async {
      final delivered = <ChangeEvent>[];
      service.subscribe(secDocument, ['/api_token'], (event) => delivered.add(event),
          principal: _noRead);
      await writeSecret(_demo);
      expect(delivered, isEmpty,
          reason: 'amendment 9: the event is DROPPED rather than redacted, '
              'because a redacted fragment would still disclose the shape');
      expect(auditRecords.map((e) => e.$1), contains('subscription_suppressed'));
      final suppression = auditRecords.firstWhere((e) => e.$1 == 'subscription_suppressed');
      expect(suppression.$2['reason'], 'secret');
      expectNoValues(jsonEncode(suppression.$2), reason: 'the suppression record');
    });

    test('a subscriber WITH the read permission gets the event, and the '
        'event carries pointers and revisions only', () async {
      final delivered = <ChangeEvent>[];
      service.subscribe(secDocument, ['/api_token'], (event) => delivered.add(event),
          principal: _demo);
      await writeSecret(_demo);
      expect(delivered.single.changedPaths, ['/api_token']);
      expectNoValues(jsonEncode(delivered.single.toMap()),
          reason: 'the event names the path and the revisions; the new value '
              'is not part of it (ChangeEvent doc)');
    });

    test('a catch-all subscriber without the read permission is suppressed '
        'entirely, not handed a filtered path list', () async {
      final delivered = <List<String>>[];
      service.subscribe(secDocument, ['/'], (event) => delivered.add(event.changedPaths),
          principal: _noRead);
      await writeSecret(_demo);
      expect(delivered, isEmpty,
          reason: 'the implemented rule drops the whole event when any '
              'changed path is inaccessible; a filtered list would '
              'silently pretend nothing else happened');
    });

    test('PINNED BEHAVIOR (low-severity finding T2C-SECR-02): an event '
        'delivered to an open watch path still NAMES the '
        'secret path in changedPaths', () async {
      // The filter decides DELIVERY from the paths the SUBSCRIPTION matched
      // and then forwards the event unchanged, so a
      // subscriber watching only `/label` learns that `/api_token`
      // changed. This is the implemented behavior and the
      // assertions here document it rather than endorse it: what is
      // disclosed is the PATH, not the value, and the same pointers are
      // already disclosed to this principal by the `secret_redacted` report on
      // the snapshot (see the load group), so amendment 9's
      // "MUST NOT leak a secret subtree through events" is not
      // contradicted — a pointer is not a subtree. The asymmetry with the
      // catch-all case above IS worth a coordinator decision:
      // the same secret change is either fully suppressed or
      // fully announced, depending on what else the batch touched.
      final delivered = <List<String>>[];
      service.subscribe(secDocument, ['/label'], (event) => delivered.add(event.changedPaths),
          principal: _noRead);
      final pair = await service.revisionPair(secDocument, principal: _demo);
      final result = await service.applyOperations(secDocument, const [
        AisetOperation(kind: AisetOperationKind.set, path: '/label', valueText: '"open-edit"'),
        AisetOperation(
            kind: AisetOperationKind.set, path: '/api_token', valueText: '"$submittedMarker"'),
      ], expected: pair, principal: _demo);
      expect(result.stored, isTrue, reason: '${result.failure}');
      expect(delivered, [
        ['/api_token', '/label']
      ]);
      expectNoValues(jsonEncode(delivered), reason: 'the delivered payload');
    });

    test('a non-secret change is delivered to every principal alike',
        () async {
      final byWatcher = <String, List<List<String>>>{};
      service.subscribe(secDocument, ['/label'],
          (e) => byWatcher.putIfAbsent('demo', () => []).add(e.changedPaths),
          principal: _demo);
      service.subscribe(secDocument, ['/label'],
          (e) => byWatcher.putIfAbsent('no-read', () => []).add(e.changedPaths),
          principal: _noRead);
      final pair = await service.revisionPair(secDocument, principal: _demo);
      await service.applyOperations(secDocument,
          [AisetOperation(kind: AisetOperationKind.set, path: '/label', valueText: '"just-an-edit"')],
          expected: pair, principal: _demo);
      expect(byWatcher['demo'], [
        ['/label']
      ]);
      expect(byWatcher['no-read'], [
        ['/label']
      ], reason: 'nothing about a non-secret change is withheld');
    });
  });

  // ------------------------------------------------------ write refusals --
  group('apply: a secret write needs settings_edit_secret, and the refusal '
      'carries no value', () {
    test('every secret shape refuses the unauthorized write with '
        'SECRET_ACCESS_DENIED, before any candidate exists', () async {
      const pointers = ['/api_token', '/vault/passphrase', '/accounts/0/tok', '/shape/bearer'];
      for (final pointer in pointers) {
        final result = await service.applyOperations(secDocument, [
          AisetOperation(
              kind: AisetOperationKind.set, path: pointer, valueText: '"$submittedMarker"')
        ], expected: await service.revisionPair(secDocument, principal: _noEdit), principal: _noEdit);
        expect(result.stored, isFalse, reason: pointer);
        expect(result.failure!.code, AisetErrorCode.secretAccessDenied, reason: pointer);
        expect(result.failure!.message, contains(pointer),
            reason: '$pointer: the refusal names the PATH');
        expect(result.candidateText, isNull,
            reason: '$pointer: refused before a candidate existed, so the '
                'result hands back no text at all');
      }
      expect(store.text, secSource, reason: 'the stored document did not move');
    });

    test('a composite replace whose SUBMITTED value contains a secret '
        'descendant is refused the same way', () async {
      final result = await service.applyOperations(secDocument, const [
        AisetOperation(
            kind: AisetOperationKind.set,
            path: '/vault',
            valueText: '{ title: "x", passphrase: "MKkSubmit" }')
      ], expected: await service.revisionPair(secDocument, principal: _noEdit), principal: _noEdit);
      expect(result.stored, isFalse);
      expect(result.failure!.code, AisetErrorCode.secretAccessDenied);
      expect(result.failure!.message, contains('/vault/passphrase'),
          reason: 'the addressed node is open; the DESCENDANT is what the rule guards');
      expect(store.text, secSource);
    });

    test('the refusal audit and issue list name rules and pointers only',
        () async {
      await service.applyOperations(secDocument, [
        AisetOperation(
            kind: AisetOperationKind.set, path: '/api_token', valueText: '"$submittedMarker"')
      ], expected: await service.revisionPair(secDocument, principal: _noEdit), principal: _noEdit);
      expectNoSecrets(_renderAudit(), reason: 'the audit log of a refused secret write');
      expect(auditRecords.map((e) => e.$1), contains('rejected'));
      expect(auditRecords.firstWhere((e) => e.$1 == 'rejected').$2['code'],
          AisetErrorCode.secretAccessDenied);
    });

    test('no write permission is FORBIDDEN before any secret rule '
        'is reached, and a dry run only needs validate', () async {
      final result = await service.applyOperations(secDocument, [
        AisetOperation(kind: AisetOperationKind.set, path: '/label', valueText: '"$submittedMarker"')
      ], expected: await service.revisionPair(secDocument, principal: _noWrite), principal: _noWrite);
      expect(result.stored, isFalse);
      expect(result.failure!.code, AisetErrorCode.forbidden);
      expect(store.text, secSource);
      final dry = await service.applyOperations(secDocument, const [
        AisetOperation(kind: AisetOperationKind.set, path: '/label', valueText: '"preview-only"')
      ], expected: await service.revisionPair(secDocument, principal: _noWrite),
          principal: _noWrite, dryRun: true);
      expect(dry.failure, isNull, reason: 'a dry run asks for validate, not write');
      expect(store.text, secSource, reason: 'and it wrote nothing');
    });

    test('the authorized write of each secret shape lands', () async {
      const pointers = ['/api_token', '/vault/passphrase', '/accounts/0/tok', '/shape/bearer'];
      for (final pointer in pointers) {
        await openSec();
        final result = await service.applyOperations(secDocument, [
          AisetOperation(
              kind: AisetOperationKind.set, path: pointer, valueText: '"$submittedMarker"')
        ], expected: await service.revisionPair(secDocument, principal: _demo), principal: _demo);
        expect(result.stored, isTrue, reason: '$pointer: ${result.failure}');
        expect(store.text, contains(submittedMarker), reason: pointer);
        expect(result.changedPaths, [pointer], reason: pointer);
      }
    });
  });

  // ------------------------------------------------- amendment-45 merge --
  group('the amendment-45 promise that IS production code: an absent '
      'key is not a write', () {
    test('merging a secret-stripped copy over the current document with base '
        'precedence leaves every secret byte intact', () async {
      // The STRIP step is not implemented (amendment 45 is a confirmed
      // requirement, see the library doc), so the stripped copy below is a
      // FIXTURE. What this case puts under test is the half that
      // IS shipped: under the base-or-update merge of `SPEC.md` amendment 7 a
      // key the update does not carry is not written, so importing a stripped
      // copy cannot blank a local secret.
      const stripped = '''
{
  port: 9000,
  label: "renamed",
  vault: { title: "main" },
  accounts: [ { user: "ann" }, { user: "bob" } ],
  shape: { mode: "hard" },
}
''';
      final current = Json5Document(secSource).storedValue();
      final update = Json5Document(stripped).storedValue();
      // `MergePreference.base` is merge()'s default: the import policy of a
      // stripped copy is precisely the base-or-update choice.
      final merged = merge(current, update)! as Map<Object?, Object?>;
      expect(merged['port'], 8443,
          reason: 'base precedence: the local value wins a conflict');
      expect(merged['api_token'], 'MKkAlpha7',
          reason: 'the omitted secret is PRESERVED, not deleted — the whole '
              'point of omitting it instead of redacting it');
      for (final pointer in secretPointers) {
        expect(atPointer(merged, pointer), isNotNull, reason: pointer);
      }
      expect(jsonEncode(merged), isNot(contains('null')),
          reason: 'no placeholder or null was written into a secret slot');
    });

    test('the acknowledged limitation is real and stays documented: an '
        'update-precedence merge REPLACES an array wholesale, so a secret '
        'inside an array is lost', () async {
      // `SPEC_.md` amendment 45 records this caveat and requires that the
      // export warning SAY so rather than hide it: amendment 7 merges objects
      // recursively and replaces lists, so omission cannot express
      // "keep my array item". Pinned so that a future array-merge revision is a
      // deliberate change to this file, not a silent one.
      const stripped = '{ accounts: [ { user: "ann" }, { user: "bob" } ] }';
      final current = Json5Document(secSource).storedValue();
      final update = Json5Document(stripped).storedValue();
      final replaced = merge(current, update, preference: MergePreference.update)!
          as Map<Object?, Object?>;
      final items = replaced['accounts']! as List;
      expect(items.first, {'user': 'ann'},
          reason: 'the array came from the update, so every item\'s tok secret '
              'is GONE — the documented limitation');
      expect(jsonEncode(replaced), isNot(contains('MKkGamma7')));
      // Base precedence over the same update keeps the base array whole,
      // which is exactly why the import policy is an explicit user decision
      // (`SPEC.md` amendment 12).
      final kept = merge(current, update)! as Map<Object?, Object?>;
      final firstKept = (kept['accounts']! as List).first! as Map<Object?, Object?>;
      expect(firstKept['tok'], 'MKkGamma7');
    });

    test('the service validates a stripped candidate without reading a local '
        'secret into the answer', () async {
      const stripped = '{ port: 9000, label: "renamed" }';
      final result =
          await service.validateDocumentSource(secDocument, stripped, principal: _noRead);
      expect(result.valid, isTrue,
          reason: 'omission can leave a copy incomplete for the descriptor; this '
              'document declares no REQUIRED secret, so it validates');
      expectNoSecrets(jsonEncode([for (final i in result.issues) i.toMap()]),
          reason: 'the validation report of a stripped copy');
      expect(result.candidateText, stripped,
          reason: 'an external candidate is echoed verbatim; it never '
              'absorbs the stored secrets');
    });
  });

  // ------------------------------------------------------ reports & logs --
  group('the reason channel never carries a secret value', () {
    test('a descriptor-invalid document reports rules and pointers, not '
        'the stored secret', () async {
      const invalid = '{ port: 99999, api_token: "MKkHiddenCase" }';
      final badStore = AisetMemoryStorage(initialText: invalid);
      final records = <(String, Map<String, Object?>)>[];
      final bad = AisetService(audit: (n, p) => records.add((n, Map.of(p))))
        ..register(AisetDocumentRegistration(
            documentId: secDocument,
            storage: badStore,
            descriptorSource: secDescriptor));
      final snapshot = await bad.load(secDocument, principal: _noRead);
      expect(snapshot.invalidOnDisk, isTrue,
          reason: 'out of range AND an inaccessible secret on the same document');
      final rendered = jsonEncode([
        for (final issue in snapshot.issues) issue.toMap(),
        snapshot.invalidReason,
        for (final entry in records) [entry.$1, entry.$2],
      ]);
      expect(rendered, isNot(contains('MKkHiddenCase')),
          reason: 'a diagnostic channel must not echo a secret value '
              '(SPEC.md amendment 26, SEC-01)');
      expect(rendered, contains('maximum'), reason: 'the RULE is reported');
      expect(rendered, contains('/port'), reason: 'the POINTER is reported');
    });

    test('the change audit of an authorized secret write names the path, the '
        'revisions and the principal — never the value', () async {
      await writeSecret(_demo);
      final operations = auditRecords.firstWhere((e) => e.$1 == 'operations');
      expect(operations.$2['operations'], ['/api_token']);
      expectNoSecrets(jsonEncode(operations.$2), reason: 'the operations record');
      expectNoSecrets(_renderAudit(), reason: 'the whole audit log of this run');
    });
  });

  // --------------------------------------------- secret on an array item --
  group('SEC-01 array-item secret: the value views, the report and the '
      'candidate answer the same shape', () {
    test('a secret declared on the ARRAY ITEM node is dropped from every '
        'value view and reported, exactly like a secret object '
        'member', () async {
      // The descriptor governs every item of `list` with the array's
      // `children`, so NO member lookup finds the secret: the value-view
      // filter used to consult only object members and handed this shape
      // back verbatim while `get('/list/0') refused it — the leak
      // amendment 25 names ("a secret under a union, ARRAY or subtree").
      final service = arrayService(arrSource);
      final snapshot = await service.load(secDocument, principal: _noRead);
      final surfaces = <String, Object?>{
        'effectiveTree': snapshot.effectiveTree,
        'storedTree': snapshot.storedTree,
        'activeTree': snapshot.activeTree,
        'provenance': snapshot.provenance.map((k, v) => MapEntry(k, v.toMap())),
        'issues': [for (final i in snapshot.issues) i.toMap()],
        'revisions': snapshot.revisionPair.toString(),
        'identity': '${snapshot.documentId}|${snapshot.loadedFrom}|'
            '${snapshot.invalidReason}',
      };
      for (final entry in surfaces.entries) {
        final rendered = jsonEncode(entry.value);
        expectNoMarkers(rendered, reason: entry.key);
        for (final value in arrSecretValues) {
          for (final part in _prefixesOf(value)) {
            expect(rendered, isNot(contains(part)),
                reason: '${entry.key}: a prefix of the secret "$value" '
                    'reached an unauthorized view');
          }
        }
      }
      // The established value-view rule: the item is ABSENT, not
      // placeholdered — the same shape the candidate projection already
      // reports for this document, which removes the element with
      // `applyRemove`. A marker string would fabricate an element
      // and violate the item node's declared type for every typed consumer.
      final effective = snapshot.effectiveTree! as Map<Object?, Object?>;
      expect(effective.keys.toList(), ['list', 'label']);
      expect(effective['list'], <Object?>[],
          reason: 'every item of this array is secret-governed, so the '
              'redacted view holds an empty list');
      expect(effective['label'], 'ok',
          reason: 'the open member next to the array is untouched');
      expect(snapshot.provenance.keys.toList()..sort(), ['/label'],
          reason: 'provenance names only the paths this principal may see');

      // One report per redacted item: the PATH is disclosed,
      // the value is not. This channel is what makes the drop shape
      // acceptable under SEC-01: the withheld position stays discoverable
      // through the issue, not through the value view.
      final redacted = [
        for (final issue in snapshot.issues)
          if (issue.rule == 'secret_redacted') issue.path
      ]..sort();
      expect(redacted, ['/list/0', '/list/1'],
          reason: 'SPEC.md amendment 2 / SEC-01: the report says WHERE '
              'something is withheld and nothing else');
      for (final issue in snapshot.issues.where((i) => i.rule == 'secret_redacted')) {
        expect(issue.severity, AisetSeverity.warning, reason: issue.path);
        expectNoMarkers(issue.message, reason: 'the ${issue.path} report');
      }
      // The flag and the raw source follow the object behavior.
      expect(snapshot.rawSourceVisible, isFalse,
          reason: 'the stored text holds both secret items verbatim');
      expect(
          () => snapshot.sourceText,
          throwsA(isA<AisetFailure>()
              .having((f) => f.code, 'code', AisetErrorCode.secretAccessDenied)),
          reason: 'an array-item redaction withholds the raw source exactly '
              'as an object-member one does');

      // Control against the vacuity of every assertion above.
      final permitted = await service.load(secDocument, principal: _demo);
      expect(jsonEncode(permitted.effectiveTree), contains('VkkArr1'));
      expect(jsonEncode(permitted.effectiveTree), contains('VkkArr2'));
      expect(permitted.rawSourceVisible, isTrue);
      expect(permitted.issues.where((i) => i.rule == 'secret_redacted'), isEmpty);
    });

    test('the array-item surfaces cannot disagree: `get` refuses, the '
        'candidate reports the same dropped shape, and only the reported '
        'bytes are ever written', () async {
      final service = arrayService(arrSource);

      // (a) `get` consulted the item governor all along and refused this
      // shape while the value views leaked it; both surfaces now answer
      // from ONE resolution (`_governingNode`), and the refusal is
      // values-free.
      for (final pointer in ['/list', '/list/0', '/list/1']) {
        final failure =
            await captureFailure(() => service.get(secDocument, pointer, principal: _noRead));
        expect(failure, isNotNull, reason: pointer);
        expect(failure!.code, AisetErrorCode.secretAccessDenied, reason: pointer);
        expectNoMarkers(failure.message, reason: 'the $pointer refusal');
      }
      final label = await service.get(secDocument, '/label', principal: _noRead);
      expect(label.effective, 'ok');
      expect(label.sourceText, isNull,
          reason: 'the document holds an inaccessible secret, so the raw '
              'slice is withheld even on an open pointer');

      // (b) The candidate surfaces of the SAME document: the projection
      // drops the same elements the value view drops, so one shape is
      // reported on both.
      final dry = await service.applyOperations(secDocument, [
        AisetOperation(kind: AisetOperationKind.set, path: '/label', valueText: '"renamed"')
      ],
          expected: await service.revisionPair(secDocument, principal: _noRead),
          principal: _noRead,
          dryRun: true);
      expect(dry.failure, isNull, reason: '${dry.failure}');
      expect(dry.candidateText, isNotNull);
      expectNoMarkers(dry.candidateText!, reason: 'the dry-run candidate');
      expect(_listOf(dry.candidateText!), isEmpty,
          reason: 'the candidate drops the secret items just as the '
              'snapshot does');
      final validated = await service.validateValue(secDocument, '/label', '"probe"',
          expected: await service.revisionPair(secDocument, principal: _noRead),
          principal: _noRead);
      expectNoMarkers(validated.candidateText!, reason: 'the validateValue candidate');
      expect(_listOf(validated.candidateText!), isEmpty);

      // (c) The projection is REPORTED only: the write this same principal
      // makes keeps every stored secret byte.
      final committed = await service.applyOperations(secDocument, [
        AisetOperation(kind: AisetOperationKind.set, path: '/label', valueText: '"renamed"')
      ],
          expected: await service.revisionPair(secDocument, principal: _noRead),
          principal: _noRead);
      expect(committed.stored, isTrue, reason: '${committed.failure}');
      expectNoMarkers(committed.candidateText!, reason: 'the committed candidate');
      expect(_listOf(committed.candidateText!), isEmpty);
      expect(committed.changedPaths, ['/label']);
      final storedText = (await service.load(secDocument, principal: _demo)).sourceText;
      expect(storedText, contains('VkkArr1'),
          reason: 'the document on disk still holds both secrets');
      expect(storedText, contains('VkkArr2'));

      // (d) The POSITIONAL shape, which is what makes the drop
      // visible as a drop and not as an empty list: with `children_options`
      // only the governor of index 1 is secret, so exactly one
      // element leaves the view and the report names its ORIGINAL pointer.
      final mixed = arrayService(mixSource, descriptor: mixDescriptor);
      final mixedSnapshot = await mixed.load(secDocument, principal: _noRead);
      final mixedList =
          (mixedSnapshot.effectiveTree! as Map<Object?, Object?>)['list']! as List;
      expect(mixedList, ['pub1', 'pub2', 'pub3'],
          reason: 'the open items stay, in order, and only the '
              'secret-governed one is gone');
      expect(
          [
            for (final issue in mixedSnapshot.issues)
              if (issue.rule == 'secret_redacted') issue.path
          ],
          ['/list/1']);
      expectNoMarkers(jsonEncode(mixedSnapshot.effectiveTree), reason: 'the mixed view');
      expect(mixedSnapshot.rawSourceVisible, isFalse);
      // Consequence of the shift, pinned so a future change is
      // deliberate: `get` reads the redacted view, so the item stored at
      // index 3 answers at index 2, and index 3 answers absent even
      // though the stored document has an open item there. Only
      // positional governance can produce this, and the
      // `secret_redacted` report naming `/list/1` is what lets a caller
      // reconcile the two views.
      final shifted = await mixed.get(secDocument, '/list/2', principal: _noRead);
      expect(shifted.exists, isTrue);
      expect(shifted.effective, 'pub3');
      final past = await mixed.get(secDocument, '/list/3', principal: _noRead);
      expect(past.exists, isFalse, reason: 'nothing occupies index 3 of the view');
      expect(past.effective, isNull);
      expect(past.sourceText, isNull);
      // The candidate of the positional document withholds AT LEAST the
      // same secret: the projection re-scans the mutated text, and
      // each removal shifts the next open item into the
      // secret-governed position 1, so it reports fewer items than
      // the value view. Over-redaction on a positional
      // array is conservative (nothing is added and no secret is
      // shown) and is reported to the coordinator;
      // what this assertion pins is that the two surfaces never
      // disagree about a SECRET.
      final mixedDry = await mixed.applyOperations(secDocument, [
        AisetOperation(kind: AisetOperationKind.set, path: '/label', valueText: '"renamed"')
      ],
          expected: await mixed.revisionPair(secDocument, principal: _noRead),
          principal: _noRead,
          dryRun: true);
      expect(mixedDry.failure, isNull, reason: '${mixedDry.failure}');
      expectNoMarkers(mixedDry.candidateText!, reason: 'the mixed candidate');
      expect(_listOf(mixedDry.candidateText!), ['pub1']);
    });
  });

  // ---------------------------------------------------------------- DEFECT --
  // STATUS (T2C-SECR-01): FIXED — the candidate projection in
  // `AisetService._candidateForPrincipal` drops every inaccessible secret
  // subtree, so this group is GREEN. The library doc above describes the
  // defect as it was reported; the assertions are unchanged.
  group('SEC-01 candidateText regression (finding T2C-SECR-01, FIXED)', () {
    test('candidateText must not hand the whole source, secrets verbatim, to '
        'a principal without settings_read_secret', () async {
      // Every other read surface refuses this principal the raw source text:
      // AisetSnapshot.sourceText THROWS SECRET_ACCESS_DENIED and get()
      // refuses inside the subtree precisely "because a redacted
      // fragment is not returned". The candidate surfaces do not: they return
      // the COMPLETE stored source.
      //
      // The assertions below are the CORRECTED rule, per `SPEC.md`
      // amendment 26 with acceptance SEC-01 ("a secret subtree is
      // unavailable without permissions on every surface") and the
      // amendment 25 matrix line. They FAIL on the current implementation: the
      // pipeline has to redact the inaccessible secret subtrees out of
      // candidateText, or withhold it the way sourceText is withheld, before
      // this goes green. Reported as a finding rather than pinned as
      // behavior; the assertions are NOT weakened.
      final dry = await service.applyOperations(secDocument, [
        AisetOperation(kind: AisetOperationKind.set, path: '/label', valueText: '"$submittedMarker"')
      ],
          expected: await service.revisionPair(secDocument, principal: _noRead),
          principal: _noRead,
          dryRun: true);
      final committed = await service.applyOperations(secDocument, [
        AisetOperation(kind: AisetOperationKind.set, path: '/label', valueText: '"$submittedMarker"')
      ],
          expected: await service.revisionPair(secDocument, principal: _noRead),
          principal: _noRead);
      final validated = await service.validateValue(secDocument, '/label', '"preview"',
          expected: await service.revisionPair(secDocument, principal: _noRead),
          principal: _noRead);

      final surfaces = <String, String?>{
        'dry run': dry.candidateText,
        'committed write': committed.candidateText,
        'validateValue': validated.candidateText,
      };
      expect(surfaces.values.where((t) => t != null), hasLength(3),
          reason: 'sanity: all three surfaces DID answer with a candidate');
      for (final entry in surfaces.entries) {
        expectNoSecrets(entry.value ?? '',
            reason: '${entry.key} handed a candidate to principal '
                '"${_noRead.id}", on the surface where '
                'AisetSnapshot.sourceText is refused for the same bytes');
      }
    });
  });

  // ------------------------------------------------------- TESTGAP-1 matrix --
  // The structural prevention for this file's defect family. Every instance
  // found so far — `candidateText` (T2C-SECR-01), the array-item value views,
  // `confirmApplied` (R2-01), the secret ROOT (R2-02), the bootstrap LKG
  // report (R2-03) and the bootstrap empty placeholder (R2-03b) — is the
  // SAME mistake: a surface that returns document
  // DATA without going through the authorization gate. A per-defect test only
  // ever pins the defect someone happened to think of, so this table
  // enumerates the SURFACES instead: every `AisetService` method that hands
  // back document data and every snapshot-bearing bootstrap outcome, crossed
  // with the secret shapes (a member secret at several depths, a secret array
  // ITEM, a SCALAR secret ROOT, and a secret that arrives only as a
  // resolved DEFAULT) and with the two
  // principals that must never receive a value (no `settings_read_secret`,
  // and no permissions at all). A new surface that skips the gate turns
  // a cell red, which is the point (stage-2 review finding TESTGAP-1;
  // `SPEC.md` SEC-01 "on every surface").
  //
  // The `defaulted-secret` fixture is what makes the `bootstrap.startedEmpty`
  // cell mean anything: every other fixture carries its secret as a
  // stored VALUE, and the empty placeholder never reads a stored
  // value, so only a secret `default` — materialized by resolving `'{}'` —
  // can leak through a surface that projects nothing.
  group('SEC-01 surface matrix (TESTGAP-1): no secret value on any cell', () {
    test('every data-returning surface withholds every secret of every '
        'fixture shape from a principal without settings_read_secret, and '
        'refuses a principal with no permissions', () async {
      final problems = <String>[];
      var answered = 0;
      var cells = 0;
      for (final fixture in _matrixFixtures) {
        for (final (surface, call) in _matrixSurfaces) {
          // (a) The read axis: the surface may answer, but not with a secret.
          final readCell = await call(_MatrixHarness(fixture), _noRead);
          cells++;
          if (readCell.answered) answered++;
          _scanCell(readCell, fixture, '$surface / no-read-secret', problems);
          // (b) The permission axis: document data is not something a
          // stranger may call for at all.
          final zeroCell = await call(_MatrixHarness(fixture), _zero);
          cells++;
          if (zeroCell.answered) answered++;
          if (zeroCell.code != AisetErrorCode.forbidden) {
            problems.add('${fixture.label} / $surface / zero-permissions: the '
                'surface did not refuse FORBIDDEN (code=${zeroCell.code}, '
                'answered=${zeroCell.answered})');
          }
          _scanCell(zeroCell, fixture, '$surface / zero-permissions', problems);
        }
      }
      // Sanity of the enumeration: every fixture meets every surface on both
      // principals, and the matrix must exercise real DATA answers rather
      // than "passing" because nothing ever answered.
      expect(cells, _matrixFixtures.length * _matrixSurfaces.length * 2,
          reason: 'the matrix must cross every fixture with every surface');
      expect(answered, greaterThan(cells ~/ 3),
          reason: 'only $answered of $cells cells answered with data, so the '
              'no-leak scan would be nearly vacuous');
      expect(problems, isEmpty,
          reason: 'SEC-01: an unauthorized surface received a secret value, '
              'or answered where it must refuse:\n${problems.join('\n')}');
    });

    test('the matrix is not vacuous: the fully-permitted principal sees every '
        'fixture secret on the surfaces that answer data', () async {
      // The control for every no-leak assertion above. The same markers the
      // scan forbids MUST reach a principal that holds
      // `settings_read_secret`, or the matrix would pass on an
      // implementation that redacts for everyone.
      for (final fixture in _matrixFixtures) {
        final snapshot =
            await _MatrixHarness(fixture).service.load(secDocument, principal: _demo);
        final rendered = _render(snapshot);
        for (final value in fixture.markers) {
          expect(rendered, contains(value),
              reason: '${fixture.label}: the permitted read does not even see '
                  'this secret, so forbidding it to others would prove nothing');
        }
        expect(snapshot.rawSourceVisible, isTrue, reason: fixture.label);
        expect(_redactedPaths(snapshot), isEmpty, reason: fixture.label);
      }
    });

    test('all three findings answer through the ONE gate: the same '
        'withheld form on every snapshot surface, the '
        'confirmation side effect intact, and the permitted read '
        'unchanged', () async {
      // R2-02: a secret ROOT has no redactable form, so every snapshot surface
      // answers the one fully-withheld shape — an absent (`resolverMissing`)
      // tree, no provenance, `rawSourceVisible` false and exactly ONE
      // `secret_redacted` report at the root pointer — which is the answer
      // `get('')` already gave with `SECRET_ACCESS_DENIED` all along.
      final root = _matrixFixtures.firstWhere((fixture) => fixture.rootSecret);
      final rootHarness = _MatrixHarness(root);
      for (final snapshot in [
        await rootHarness.service.load(secDocument, principal: _noRead),
        await rootHarness.service.reread(secDocument, principal: _noRead),
      ]) {
        expect(isMissing(snapshot.effectiveTree), isTrue);
        expect(isMissing(snapshot.storedTree), isTrue);
        expect(isMissing(snapshot.activeTree), isTrue);
        expect(snapshot.provenance, isEmpty);
        expect(snapshot.rawSourceVisible, isFalse);
        expect(_redactedPaths(snapshot), [''],
            reason: 'one report at the root pointer for one secret root');
        expect(
            () => snapshot.sourceText,
            throwsA(isA<AisetFailure>()
                .having((f) => f.code, 'code', AisetErrorCode.secretAccessDenied)));
      }
      await expectLater(
        rootHarness.service.get(secDocument, '', principal: _noRead),
        throwsA(isA<AisetFailure>()
            .having((f) => f.code, 'code', AisetErrorCode.secretAccessDenied)),
        reason: 'the pointer surface and the snapshot surface must not give '
            'three different answers to one secret root',
      );
      // R2-01: `confirmApplied` on the same shape is the same answer,
      // and it needs the write permission to run at all.
      final writeOnly =
          Principal('write-only', {AisetPermission.write, AisetPermission.validate});
      final rootRevision =
          (await rootHarness.service.load(secDocument, principal: _demo)).sourceRevision;
      final rootConfirmed = await rootHarness.service
          .confirmApplied(secDocument, rootRevision, principal: writeOnly);
      expect(isMissing(rootConfirmed.effectiveTree), isTrue);
      expect(_redactedPaths(rootConfirmed), [''],
          reason: 'the confirmation and the load report the same one root '
              'withholding — one gate, not a second scan');
      await expectLater(
        rootHarness.service.confirmApplied(secDocument, rootRevision, principal: _noWrite),
        throwsA(isA<AisetFailure>()
            .having((f) => f.code, 'code', AisetErrorCode.forbidden)),
        reason: 'amendment 8 hands the confirmation to the host that WROTE; '
            'a principal that may not write may not decide a revision applied',
      );

      // The side effect vs the return separation: the confirmation still
      // moves the active state (on the FULL snapshot), it only reports the
      // projected one.
      final member = _matrixFixtures.first;
      final confirmHarness = _MatrixHarness(member);
      final before =
          await confirmHarness.service.load(secDocument, principal: _demo);
      final confirmed = await confirmHarness.service
          .confirmApplied(secDocument, before.sourceRevision, principal: writeOnly);
      expect(_redactedPaths(confirmed), secretPointers,
          reason: 'the confirmation reports exactly the pointers `load` '
              'reports for this document');
      expect(confirmed.rawSourceVisible, isFalse);
      expect(_render(confirmed), isNot(contains('MKk')),
          reason: 'not one secret value, nor even a prefix of one');
      final after =
          await confirmHarness.service.load(secDocument, principal: _demo);
      expect(after.activeRevision, after.sourceRevision,
          reason: 'the confirmation itself still happened: the active '
              'state moved to the confirmed revision');
      expect(after.sourceRevision, before.sourceRevision);
      expect(confirmHarness.store.text, member.source,
          reason: 'and it wrote nothing');
      for (final value in member.markers) {
        expect(_render(after), contains(value),
            reason: '$value: the permitted read is untouched by the '
                'projection a different principal received');
      }
      expect(_redactedPaths(after), isEmpty);
      // Idempotence: `confirmApplied` projects a state `load`
      // already projected, so the report must not accumulate.
      final recapplied = await confirmHarness.service
          .confirmApplied(secDocument, after.sourceRevision, principal: writeOnly);
      expect(_redactedPaths(recapplied), secretPointers,
          reason: 'projecting a projected snapshot does not report the same '
              'pointer twice');

      // R2-03: the bootstrap reports the last-known-good fallback
      // through the SAME projection its `loaded` path already uses.
      final recovered = await _MatrixHarness(member).bootstrapLkg(_noRead);
      expect(recovered.outcome, AisetBootstrapOutcome.recoveredFromLkg);
      expect(recovered.snapshot, isNotNull,
          reason: 'the fallback is still reported to the host to inspect');
      expect(recovered.snapshot!.loadedFrom, 'lkg');
      expect(_redactedPaths(recovered.snapshot!), secretPointers,
          reason: 'the recovery names the same pointers the service load does');
      expect(_render(recovered.snapshot!), isNot(contains('MKk')),
          reason: 'the recovery is document data like any other read');
      final recoveredPermitted =
          await _MatrixHarness(member).bootstrapLkg(_demo);
      for (final value in member.markers) {
        expect(_render(recoveredPermitted.snapshot!), contains(value),
            reason: '$value: the permitted recovery still gets the '
                'fallback verbatim');
      }
      // And the `loaded` bootstrap outcome, which already arrives
      // through `service.load`, stays projected: the recovery and
      // the ordinary read cannot answer this differently.
      final loaded = await _MatrixHarness(member).bootstrapLoaded(_noRead);
      expect(loaded.outcome, AisetBootstrapOutcome.loaded);
      expect(_redactedPaths(loaded.snapshot!), secretPointers);
      expect(_render(loaded.snapshot!), isNot(contains('MKk')));
    });

    test('R2-03b: the startedEmpty placeholder is a projection too — the '
        'secret DEFAULT it resolves is dropped for a principal without '
        'settings_read_secret, the open default survives, and nothing about '
        'the empty session changes', () async {
      // An empty document is NOT an empty snapshot: resolving `'{}'` fills
      // in the descriptor's defaults, so the placeholder the run builds for
      // itself carried the secret's default VALUE verbatim while `load` of the
      // same descriptor refused it (finding R2-03b, the last unprojected
      // `buildSnapshot` site; `SPEC.md` SEC-01 "on every surface"). The matrix
      // cell above forbids the value; this case pins the SHAPE the projection
      // answers with, so a future "fix" that withholds the whole placeholder
      // (or quietly stops resolving defaults) is caught too.
      final fixture =
          _matrixFixtures.firstWhere((f) => f.label == 'defaulted-secret');
      final harness = _MatrixHarness(fixture);

      // (a) The unauthorized empty session.
      final empty = await harness.bootstrapEmpty(_noRead);
      expect(empty.outcome, AisetBootstrapOutcome.startedEmpty);
      expect(empty.readOutcome, AisetStorageOutcome.absent);
      final snapshot = empty.snapshot!;
      expect(snapshot.loadedFrom, 'empty',
          reason: 'the placeholder is still the labeled in-memory copy');
      expect(snapshot.sourceRevision, isEmpty,
          reason: 'and it still carries NO token, so the pipeline\'s revision '
              'gate keeps refusing a blind write');
      expect(identical(empty.session!.snapshot, snapshot), isTrue,
          reason: 'the SESSION reports the projected copy too — one snapshot, '
              'not one answer per accessor');

      final effective = snapshot.effectiveTree! as Map<Object?, Object?>;
      expect(effective.keys.toList(), ['mode'],
          reason: 'the open default is resolved as before and only the '
              'inaccessible secret default is gone — the projection is a '
              'drop, not a wholesale withholding');
      expect(effective['mode'], 'PkkPlain9');
      expect(jsonEncode(snapshot.storedTree), '{}',
          reason: 'nothing was stored, so the stored view stays empty');
      expect(snapshot.provenance.keys.toList(), ['/mode'],
          reason: 'the provenance of the dropped default goes with it');
      expect(_redactedPaths(snapshot), ['/api_token'],
          reason: 'the secret position stays discoverable through the report, '
              'which names the path and nothing else. The nested secret default '
              '`/vault/passphrase` is NOT reported: an absent `vault` member '
              'materializes nothing under it, so there is no value to '
              'withhold there (executed)');
      expect(snapshot.rawSourceVisible, isFalse);
      expect(
          () => snapshot.sourceText,
          throwsA(isA<AisetFailure>()
              .having((f) => f.code, 'code', AisetErrorCode.secretAccessDenied)));

      // (b) The value-free proof, with the matrix's own prefix scanner.
      final problems = <String>[];
      for (final (surface, rendered) in [
        ('snapshot', _render(snapshot)),
        ('whole result', _render(empty)),
      ]) {
        _scanMarkers(rendered, fixture.markers,
            cell: 'startedEmpty / no-read-secret / $surface', problems: problems);
      }
      expect(problems, isEmpty,
          reason: 'R2-03b: the empty session handed a secret default to a '
              'principal that may not read it:\n${problems.join('\n')}');

      // (c) The empty session's OTHER promises are untouched: the outcome
      // class, its note, the revision report, and the write-NOTHING rule. The
      // store is built here because [harness] holds the
      // fixture's STORED document, and this branch needs a confirmed absence.
      final absent = AisetMemoryStorage(absent: true);
      final emptyNoRead = await AisetBootstrap(
        source: AisetBootstrapSourceMemory(absent),
        documentId: secDocument,
        principal: _noRead,
        descriptorSource: fixture.descriptor,
      ).run();
      expect(emptyNoRead.outcome, AisetBootstrapOutcome.startedEmpty);
      expect(emptyNoRead.notes, contains(AisetBootstrapNote.emptyNotStored));
      expect(emptyNoRead.revision, isNull,
          reason: 'the empty revision is still reported as null');
      expect(absent.revision, isNull,
          reason: 'a projection writes nothing: the source is still absent');
      await expectLater(
        emptyNoRead.session!.reread(),
        throwsA(isA<AisetFailure>()
            .having((f) => f.code, 'code', AisetErrorCode.notFound)),
        reason: 'the reread still reports honest absence (amendment 11)',
      );

      // (d) The anti-vacuity control: the permitted empty session still
      // resolves the secret default verbatim.
      final permitted = await harness.bootstrapEmpty(_demo);
      expect(permitted.outcome, AisetBootstrapOutcome.startedEmpty);
      expect(_render(permitted.snapshot!), contains('DkkDefault9'),
          reason: 'if the permitted placeholder did not even resolve the '
              'secret default, forbidding it above would prove nothing');
      // The NESTED secret default is materialized by neither placeholder:
      // an absent `vault` member resolves nothing under it (executed),
      // which is also why (a) reports exactly one pointer. A stored `vault`
      // DOES surface it, and that is the matrix's own
      // `defaulted-secret` job: its `load` markers forbid
      // `DkkNested9` on every surface that answers the real document.
      expect(_render(permitted.snapshot!), isNot(contains('DkkNested9')),
          reason: 'pinned as executed behavior, not assumed away');
      expect(_redactedPaths(permitted.snapshot!), isEmpty);
      expect(permitted.snapshot!.rawSourceVisible, isTrue);
      expect(permitted.snapshot!.sourceText, '{}',
          reason: 'the bytes the placeholder stands for are still the empty '
              'object for a principal that may read them');
    });
  });
}

// --------------------------------------------------------------------------
// Helpers.
// --------------------------------------------------------------------------

/// The audit records of the running case as text, for the leak scans.
String _renderAudit() => [
      for (final (name, payload) in auditRecords) '$name ${jsonEncode(payload)}',
    ].join('\n');

/// Fails when [haystack] carries any declared secret VALUE of [secSource].
///
/// Only the secrets: a caller that writes a value of its own legitimately
/// sees that value come back on its own candidate, so
/// [expectNoValues] is the stronger claim and is used only on the
/// channels that are value-free by contract.
void expectNoSecrets(String haystack, {required String reason}) {
  for (final value in secretValues) {
    expect(haystack, isNot(contains(value)),
        reason: '$reason: the secret value "$value" leaked');
  }
}

/// The same scan over BOTH secret vocabularies of this file — the main
/// document's and the array-item fixtures' — for the surfaces the
/// array-item cases exercise.
void expectNoMarkers(String haystack, {required String reason}) {
  expectNoSecrets(haystack, reason: reason);
  for (final value in arrSecretValues) {
    expect(haystack, isNot(contains(value)),
        reason: '$reason: the array-item secret "$value" leaked');
  }
}

/// Fails when [haystack] carries ANY value — a declared secret or the
/// submitted one — which is the rule for the reason, event and
/// audit channels (`SPEC.md` amendment 26, `ChangeEvent` doc).
void expectNoValues(String haystack, {required String reason}) {
  expectNoSecrets(haystack, reason: reason);
  expect(haystack, isNot(contains(submittedMarker)),
      reason: '$reason: the channel echoed a value');
}

/// The prefixes of [value] of length 3..n-1, so an echo that clips
/// either end still fails.
List<String> _prefixesOf(String value) => [
      for (var take = 3; take < value.length; take++) value.substring(0, take),
    ];

/// The [AisetFailure] a throwing [body] raises, `null` when it completes.
Future<AisetFailure?> captureFailure(Future<Object?> Function() body) async {
  try {
    await body();
    return null;
  } on AisetFailure catch (failure) {
    return failure;
  }
}

/// A service over [source] with the array-item fixture [arrDescriptor], or
/// with [mixDescriptor] when the case needs positional item governance.
AisetService arrayService(String source, {String descriptor = arrDescriptor}) =>
    AisetService()
      ..register(AisetDocumentRegistration(
          documentId: secDocument,
          storage: AisetMemoryStorage(initialText: source),
          descriptorSource: descriptor));

/// The `list` value of a projected candidate text, as the value view
/// answers it — the two surfaces have to agree element for element.
List<Object?> _listOf(String candidateText) =>
    (Json5Document(candidateText).storedValue()! as Map<Object?, Object?>)['list']! as List;

/// Writes the top-level secret field as [principal], as it must be writable.
Future<void> writeSecret(Principal principal) async {
  final result = await service.applyOperations(secDocument, [
    AisetOperation(
        kind: AisetOperationKind.set, path: '/api_token', valueText: '"$submittedMarker"')
  ], expected: await service.revisionPair(secDocument, principal: principal), principal: principal);
  expect(result.stored, isTrue, reason: '${result.failure}');
}

/// The value at JSON Pointer [pointer] inside a merged tree.
Object? atPointer(Object? tree, String pointer) {
  Object? node = tree;
  for (final token in pointer.split('/').skip(1)) {
    if (node is Map) {
      node = node[token];
    } else if (node is List) {
      node = node[int.parse(token)];
    } else {
      return null;
    }
  }
  return node;
}

// --------------------------------------------------------------------------
// TESTGAP-1 matrix fixtures and harnesses.
// --------------------------------------------------------------------------

/// The descriptor of the scalar-secret-root fixture (finding R2-02): the
/// governance is on the ROOT, and the root is not a container, so no
/// member or item lookup can ever find the secret.
const String _rootDescriptor =
    '{ descriptor_version: "1.0", project: "sec-func-root", config_version: "1", '
    'root: { type: "string", secret: true } }';

/// The document of [_rootDescriptor].
const String _rootSource = '"RkkSecretRoot"';

/// The secret VALUE of [_rootSource].
const List<String> _rootSecretValues = ['RkkSecretRoot'];

// --------------------------------------------------------------------------
// The DEFAULTED-secret fixture (finding R2-03b).
//
// Every fixture above carries its secret as a stored VALUE, so a
// surface that never reads the document — the bootstrap's
// `startedEmpty` placeholder over an ABSENT source — had nothing to leak.
// A secret member that declares a `default` is different: resolving even
// an EMPTY document materializes that default into the effective tree, so
// the placeholder built from `'{}'` hands the secret's default VALUE to
// the caller unless it goes through the authorization gate like every other
// snapshot surface. The document omits BOTH secrets on purpose: it also
// pins that the ordinary `load` projection covers a
// defaulted secret it never stored a byte of.
//
// `Dkk` markers, distinct from the `MKk`/`Vkk`/`Rkk` vocabularies, so a
// leak of one fixture cannot satisfy another's no-leak scan.
// --------------------------------------------------------------------------

/// The descriptor of the defaulted-secret fixture: a top-level secret and a
/// nested secret, each with a `default`, next to one open defaulted
/// member (the control that a drop is a targeted choice, not the
/// whole projection disappearing).
const String _defaultDescriptor = '''
{ descriptor_version: "1.0", project: "sec-func-default", config_version: "1",
  root: { type: "object",
    children: {
      label:     { type: "string", apply: "live" },
      mode:      { type: "string", default: "PkkPlain9" },
      api_token: { type: "string", secret: true, default: "DkkDefault9" },
      vault:     { type: "object", children: {
                     title: { type: "string" },
                     passphrase: { type: "string", secret: true,
                                   default: "DkkNested9" } } },
    } } }
''';

/// The stored document of [_defaultDescriptor]: the open defaulted member
/// is absent, so its default resolves, and BOTH secrets are absent from the
/// bytes too — the leak lives in the RESOLVED value, not in the source,
/// which keeps every raw-source scan of this fixture honest about the
/// default it must never carry.
const String _defaultSource = '{ label: "gateway", vault: { title: "main" } }';

/// The secret DEFAULT VALUES of [_defaultSource], never stored anywhere:
/// the defaults of the two secret members. The open default `PkkPlain9` is
/// deliberately NOT a marker and shares no prefix with one — it is what
/// proves the projection still resolves the defaults the principal MAY see
/// (and keeps the matrix's prefix scan from reporting the open value as a
/// leak).
const List<String> _defaultSecretValues = ['DkkDefault9', 'DkkNested9'];

/// One document of the SEC-01 surface matrix: a descriptor, a valid
/// source for it, a source that PARSES but fails
/// validation (the LKG branch's invalid current document), and the secret
/// VALUES no unauthorized surface may carry.
final class _MatrixFixture {
  const _MatrixFixture({
    required this.label,
    required this.rootSecret,
    required this.descriptor,
    required this.source,
    required this.invalidCurrent,
    required this.markers,
    required this.labelPointer,
    required this.secretPointer,
    required this.strippedSource,
  });

  /// The cell-naming label.
  final String label;

  /// Whether the descriptor declares its secret on the ROOT itself, which
  /// leaves no redactable form and so must be fully withheld.
  final bool rootSecret;

  /// The descriptor source.
  final String descriptor;

  /// The stored, valid document.
  final String source;

  /// A document that parses and is REJECTED by [descriptor] — the
  /// invalid current source the last-known-good branch recovers from.
  final String invalidCurrent;

  /// An open pointer of [descriptor], for the surfaces that
  /// read or edit a non-secret position.
  final String labelPointer;

  /// A pointer the descriptor declares secret (or governs as one).
  final String secretPointer;

  /// A valid external copy of [source] that carries NO secret:
  /// `validateDocumentSource` echoes the submitted text by design (it
  /// never reads the stored document), so the matrix hands it a stripped copy
  /// the way a real import preview does.
  final String strippedSource;

  /// The declared secret VALUES of [source] (or of its resolved view).
  final List<String> markers;
}

/// The matrix's secret shapes: a member secret at four depths (top-level,
/// object, array item, union), a secret declared on the ARRAY ITEM node, a
/// SCALAR secret ROOT, and a secret that reaches its caller only as a
/// resolved DEFAULT.
final List<_MatrixFixture> _matrixFixtures = [
  _MatrixFixture(
    label: 'member-secret',
    rootSecret: false,
    descriptor: secDescriptor,
    source: secSource,
    invalidCurrent: '{ port: 99999, label: "x" }',
    markers: secretValues,
    labelPointer: '/label',
    secretPointer: '/api_token',
    strippedSource: '{ port: 8443, label: "gateway", vault: { title: "main" }, '
        'accounts: [ { user: "ann" }, { user: "bob" } ], shape: { mode: "hard" } }',
  ),
  _MatrixFixture(
    label: 'array-item-secret',
    rootSecret: false,
    descriptor: arrDescriptor,
    source: arrSource,
    invalidCurrent: '{ list: 7, label: "x" }',
    markers: arrSecretValues,
    labelPointer: '/label',
    secretPointer: '/list/0',
    strippedSource: '{ label: "ok" }',
  ),
  _MatrixFixture(
    label: 'scalar-secret-root',
    rootSecret: true,
    descriptor: _rootDescriptor,
    source: _rootSource,
    invalidCurrent: '[1]',
    markers: _rootSecretValues,
    labelPointer: '',
    secretPointer: '',
    strippedSource: '"open"',
  ),
  _MatrixFixture(
    label: 'defaulted-secret',
    rootSecret: false,
    descriptor: _defaultDescriptor,
    source: _defaultSource,
    invalidCurrent: '{ label: 42 }',
    markers: _defaultSecretValues,
    labelPointer: '/label',
    secretPointer: '/api_token',
    strippedSource: '{ label: "imported", vault: { title: "shared" } }',
  ),
];

/// The outcome of one matrix cell: everything the surface handed
/// to the caller, rendered to text for the marker scan, plus the
/// stable code if the surface refused.
final class _MatrixCell {
  const _MatrixCell._(this.rendered, this.code, this.answered);

  /// The surface answered with document data.
  factory _MatrixCell.data(Object? value) =>
      _MatrixCell._(_render(value), _failureCodeOf(value), true);

  /// The surface refused with a stable code.
  factory _MatrixCell.refused(AisetFailure failure) =>
      _MatrixCell._(_render(failure), failure.code, false);

  /// Every piece of text the surface handed over, serialized.
  final String rendered;

  /// The stable code of the refusal, when the surface refused or its
  /// result reported one.
  final String? code;

  /// Whether the surface answered with document data rather than
  /// throwing a refusal.
  final bool answered;
}

/// Runs one surface body and classifies its answer or refusal.
Future<_MatrixCell> _cell(Future<_MatrixCell> Function() body) async {
  try {
    return await body();
  } on AisetFailure catch (failure) {
    return _MatrixCell.refused(failure);
  }
}

/// The whole document set of one matrix cell: a fresh service and
/// store over [fixture], plus the bootstrap variants the matrix enumerates.
final class _MatrixHarness {
  /// Builds a fresh store and service over [fixture].
  _MatrixHarness(this.fixture)
      : store = AisetMemoryStorage(initialText: fixture.source),
        service = AisetService() {
    service.register(AisetDocumentRegistration(
      documentId: secDocument,
      storage: store,
      descriptorSource: fixture.descriptor,
    ));
  }

  /// The document under test.
  final _MatrixFixture fixture;

  /// The store behind [service], exposed so a case can prove the bytes
  /// did not move.
  final AisetMemoryStorage store;

  /// The service under test.
  final AisetService service;

  /// The revision pair a write-bound surface presents.
  ///
  /// It is built from the STORE and the REGISTRATION rather than from
  /// `service.revisionPair`, because that read is itself gated: a
  /// matrix cell must fail inside the surface under test, not
  /// in the helper that prepares it.
  RevisionPair pair() => RevisionPair(
        source: store.revision,
        descriptor: service.descriptorOf(secDocument).revision,
      );

  /// The revision of the stored bytes, for the surfaces that
  /// take a bare revision token.
  String get storedRevision => store.revision ?? '';

  /// The `loaded` bootstrap run over the fixture's valid document.
  Future<AisetBootstrapResult> bootstrapLoaded(Principal principal) => AisetBootstrap(
        source: AisetBootstrapSourceMemory(AisetMemoryStorage(initialText: fixture.source)),
        documentId: secDocument,
        principal: principal,
        descriptorSource: fixture.descriptor,
      ).run();

  /// The `startedEmpty` bootstrap run: the document is confirmed
  /// absent, so the snapshot is the placeholder the run builds itself.
  Future<AisetBootstrapResult> bootstrapEmpty(Principal principal) => AisetBootstrap(
        source: AisetBootstrapSourceMemory(AisetMemoryStorage(absent: true)),
        documentId: secDocument,
        principal: principal,
        descriptorSource: fixture.descriptor,
      ).run();

  /// The `recoveredFromLkg` bootstrap run (finding R2-03): the current
  /// source is invalid and the adapter's own seam answers with [fixture]'s
  /// valid bytes, which the run reports WITHOUT a session.
  Future<AisetBootstrapResult> bootstrapLkg(Principal principal) {
    final storage = ScriptedStorage(capabilities: _lkgCaps, reads: [
      AisetStoredDocument(
          sourceText: fixture.invalidCurrent, revision: 'sha256:current', loadedFrom: 'scripted')
    ]);
    return AisetBootstrap(
      source: AisetBootstrapSourceMemory(storage),
      documentId: secDocument,
      principal: principal,
      descriptorSource: fixture.descriptor,
      lastKnownGood: () async => AisetStoredDocument(
          sourceText: fixture.source, revision: 'sha256:lkg', loadedFrom: 'lkg'),
    ).run();
  }
}

/// Every surface that returns document DATA, enumerated rather than
/// remembered: the name used in the cell report, and the call that
/// exercises it on a fresh harness.
///
/// What belongs here is any method that hands back a snapshot, a value, a
/// candidate text or a bootstrap snapshot. `revisionPair` and
/// `registrationOf` are excluded because they carry no
/// document value; `subscribe` is excluded because an event carries pointers
/// and revisions only, and the event filter has its own group above.
final List<(String, Future<_MatrixCell> Function(_MatrixHarness, Principal))>
    _matrixSurfaces = [
  (
    'load',
    (h, p) => _cell(() async => _MatrixCell.data(
        await h.service.load(secDocument, principal: p))),
  ),
  (
    'reread',
    (h, p) => _cell(() async => _MatrixCell.data(
        await h.service.reread(secDocument, principal: p))),
  ),
  (
    'get(open)',
    (h, p) => _cell(() async => _MatrixCell.data(await h.service
        .get(secDocument, h.fixture.labelPointer, principal: p))),
  ),
  (
    'get(root)',
    (h, p) =>
        _cell(() async => _MatrixCell
            .data(await h.service.get(secDocument, '', principal: p))),
  ),
  (
    'get(secret)',
    (h, p) => _cell(() async => _MatrixCell.data(await h.service
        .get(secDocument, h.fixture.secretPointer, principal: p))),
  ),
  (
    'getTree(source)',
    // The view is spelled out even though it is the parameter default: this
    // cell is NAMED for the source view, and a later default change must not
    // quietly turn it into a second copy of `getTree(effective)`.
    (h, p) => _cell(() async => _MatrixCell.data(await h.service.getTree(
        secDocument,
        principal: p,
        // ignore: avoid_redundant_argument_values
        view: AisetTreeView.source))),
  ),
  (
    'getTree(effective)',
    (h, p) => _cell(() async => _MatrixCell.data(await h.service.getTree(secDocument,
        principal: p, view: AisetTreeView.effective))),
  ),
  (
    'getTree(secret)',
    (h, p) => _cell(() async => _MatrixCell.data(await h.service.getTree(secDocument,
        path: h.fixture.secretPointer, principal: p))),
  ),
  (
    'listDocuments',
    (h, p) => _cell(() async =>
        _MatrixCell.data(h.service.listDocuments(principal: p))),
  ),
  (
    'confirmApplied',
    (h, p) => _cell(() async => _MatrixCell.data(await h.service
        .confirmApplied(secDocument, h.storedRevision, principal: p))),
  ),
  (
    'setValue.dryRun',
    (h, p) => _cell(() async => _MatrixCell.data(await h.service.setValue(
        secDocument, h.fixture.labelPointer, '"preview"',
        expected: h.pair(), principal: p, dryRun: true))),
  ),
  (
    'validateValue',
    (h, p) => _cell(() async => _MatrixCell.data(await h.service.validateValue(
        secDocument, h.fixture.labelPointer, '"preview"',
        expected: h.pair(), principal: p))),
  ),
  (
    'validateDocumentSource',
    (h, p) => _cell(() async => _MatrixCell.data(await h.service
        .validateDocumentSource(secDocument, h.fixture.strippedSource,
            principal: p))),
  ),
  (
    'applyOperations.dryRun',
    (h, p) => _cell(() async => _MatrixCell.data(
        await h.service.applyOperations(secDocument, [
          AisetOperation(
              kind: AisetOperationKind.set,
              path: h.fixture.labelPointer,
              valueText: '"preview"'),
        ], expected: h.pair(), principal: p, dryRun: true))),
  ),
  (
    'applyOperations.commit',
    (h, p) => _cell(() async => _MatrixCell.data(
        await h.service.applyOperations(secDocument, [
          AisetOperation(
              kind: AisetOperationKind.set,
              path: h.fixture.labelPointer,
              valueText: '"preview"'),
        ], expected: h.pair(), principal: p))),
  ),
  (
    'bootstrap.loaded',
    (h, p) =>
        _cell(() async => _MatrixCell.data(await h.bootstrapLoaded(p))),
  ),
  (
    'bootstrap.recoveredFromLkg',
    (h, p) =>
        _cell(() async => _MatrixCell.data(await h.bootstrapLkg(p))),
  ),
  (
    'bootstrap.startedEmpty',
    (h, p) =>
        _cell(() async => _MatrixCell.data(await h.bootstrapEmpty(p))),
  ),
];

/// The memory capabilities that promise a last-known-good seam,
/// copied from the bootstrap suite's own fixture so the matrix consults the
/// fallback the same way it is consulted in production tests.
const AisetStorageCapabilities _lkgCaps = AisetStorageCapabilities(
  mode: StorageMode.memory,
  persistent: false,
  conditionalWrite: true,
  crossContextConcurrency: false,
  sourcePreservation: true,
  backup: true,
  history: false,
  loadLkg: true,
  changeNotifications: false,
  note: 'matrix store with a backup chain',
);

/// The `secret_redacted` report paths of [snapshot], sorted.
List<String> _redactedPaths(AisetSnapshot snapshot) => [
      for (final issue in snapshot.issues)
        if (issue.rule == 'secret_redacted') issue.path,
    ]..sort();

/// Every byte of text [value] hands a caller, serialized for the scan.
///
/// The result types are enumerated one by one rather than stringified
/// blindly, so a field added to a result cannot silently leave the scan.
String _render(Object? value) => jsonEncode(_encodeSafe(_surfaceOf(value)));

/// The value-carrying parts of one surface answer, as plain JSON-safe
/// data.
Object? _surfaceOf(Object? value) => switch (value) {
      null => null,
      final AisetSnapshot snapshot => <Object?>[
          snapshot.effectiveTree,
          snapshot.storedTree,
          snapshot.activeTree,
          [
            for (final entry in snapshot.provenance.entries)
              [entry.key, entry.value.toMap()],
          ],
          [for (final issue in snapshot.issues) issue.toMap()],
          '${snapshot.documentId}|${snapshot.loadedFrom}|'
              '${snapshot.invalidReason}',
          snapshot.revisionPair.toString(),
          // The raw source joins the scan exactly when the snapshot exposes
          // it: a withheld copy throws on the getter, which is what a
          // consumer that respects [AisetSnapshot.rawSourceVisible] finds.
          if (snapshot.rawSourceVisible) snapshot.sourceText,
          snapshot.toString(),
        ],
      final AisetValueResult result => <Object?>[
          result.storedValue,
          result.effective,
          result.active,
          result.sourceText,
          result.path,
          if (result.provenance != null) result.provenance!.toMap(),
          result.revisionPair.toString(),
          result.toString(),
        ],
      // Every value-bearing part of a `getTree` fragment, recursively.
      // `field` and the two view texts MUST be here: the F1 leak class is a
      // secret's `default`/`description`/`enum`/`const` surviving the denial
      // strip, and a render that omitted the map would make the
      // matrix vacuous for exactly that defect.
      final AisetTreeNode node => <Object?>[
          node.path,
          node.view.label,
          node.exists,
          node.accessDenied,
          node.kind.label,
          node.type,
          node.apply,
          node.valueText,
          node.effectiveText,
          if (node.origin != null) node.origin!.toMap(),
          node.capabilities.toMap(),
          node.field,
          node.comments,
          if (node.matchedOption != null) node.matchedOption,
          if (node.template != null) node.template!.sourceText,
          node.additionalChild,
          if (node.children != null) [for (final child in node.children!) _surfaceOf(child)],
          if (node.items != null) [for (final item in node.items!) _surfaceOf(item)],
          node.toString(),
        ],
      final AisetWriteResult result => <Object?>[
          result.candidateText,
          [for (final issue in result.issues) issue.toMap()],
          if (result.failure != null) result.failure!.toEnvelope(),
          result.changedPaths,
          result.toString(),
        ],
      final AisetValidationResult result => <Object?>[
          result.candidateText,
          [for (final issue in result.issues) issue.toMap()],
          result.toString(),
        ],
      final AisetBootstrapResult result => <Object?>[
          if (result.snapshot != null) _surfaceOf(result.snapshot),
          if (result.session != null) _surfaceOf(result.session!.snapshot),
          if (result.failure != null) result.failure!.toEnvelope(),
          result.summary,
          result.revision,
          result.toString(),
        ],
      final AisetFailure failure => failure.toEnvelope(),
      final List<String> paths => paths,
      _ => throw StateError('the matrix renders no shape for '
          '${value.runtimeType}; add it to [_surfaceOf] rather than letting '
          'a surface leave the scan'),
    };

Object? _encodeSafe(Object? value) {
  if (value == null || value is bool || value is num || value is String) return value;
  if (isMissing(value)) return '<absent>';
  if (value is Map) {
    return {for (final entry in value.entries) '${entry.key}': _encodeSafe(entry.value)};
  }
  if (value is List) return [for (final item in value) _encodeSafe(item)];
  return value.toString();
}

/// The stable code a data answer carries, when it refused without throwing
/// (the write pipeline answers a refusal as a RESULT).
String? _failureCodeOf(Object? value) => switch (value) {
      final AisetWriteResult result => result.failure?.code,
      final AisetBootstrapResult result => result.failure?.code,
      _ => null,
    };

void _scanCell(_MatrixCell cell, _MatrixFixture fixture, String surface,
    List<String> problems) {
  _scanMarkers(cell.rendered, fixture.markers, cell: '${fixture.label} / $surface',
      problems: problems);
}

void _scanMarkers(String haystack, List<String> markers,
    {required String cell, required List<String> problems}) {
  for (final value in markers) {
    if (haystack.contains(value)) {
      problems.add('$cell: the secret value "$value" reached the surface');
    }
    for (final part in _prefixesOf(value)) {
      if (haystack.contains(part)) {
        problems.add('$cell: a prefix ("$part") of the secret "$value" '
            'reached the surface');
      }
    }
  }
}
