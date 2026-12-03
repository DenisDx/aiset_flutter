/// `proposal_2.md` P1/P2: the two OPTIONAL named parameters of
/// `AisetService.importDocument` — the `unknownNodes` policy for keys the
/// descriptor does not declare, and the `fillMissing` host map (plus its
/// declared-default pass) for declared nodes the candidate would otherwise
/// miss. Requirement text: `SPEC_.md` "Optional import policy: undeclared
/// keys may be dropped or kept by host choice" and "… host map fills missing
/// required and defaulted nodes".
///
/// What is pinned here, through the PUBLIC service API only:
///
///  * **COMPATIBILITY (the binding obligation).** With neither parameter
///    passed — and with the defaults passed EXPLICITLY, which the
///    `avoid_redundant_argument_values` lint forbids elsewhere and a
///    nullable-enum loop makes legal here — the answer, the stored bytes
///    and the refusal code are the shipped ones for a
///    merge/replace × clean/dirty/missing-required matrix, and the four
///    new pointer lists are empty.
///  * **drop** removes the undeclared subtree in BOTH modes. A replacement
///    splices it out of the incoming bytes, so every other
///    line's comment, indentation and CRLF survives byte-for-byte (pinned on
///    the full stored text, including the comment-before-comma,
///    own-line-comment, trailing-comma-before-EOF and
///    last-member edges). A merged import cleans the
///    incoming side through the same splice and the STORED side through the
///    candidate filter, and `droppedUndeclared` enumerates both.
///  * **keep** stores the undeclared nodes. Only the
///    `undeclared_field` issues leave the candidate failure set, and the
///    LATER ordinary commit refuses on the kept key — the documented
///    consequence, pinned below.
///  * **fill** writes a MISSING declared node from the host map, and a
///    declared-default pass materializes the `default` of every
///    declared node the CANDIDATE omits — the (post-drop) incoming
///    document of a replacement, the merged tree of a merge. The
///    host map OVERRIDES the default at the pointer it names and that
///    pointer is then reported in `filledFromHost` ONLY.
///  * the fill REFUSALS: an invalid pointer, a pointer the descriptor does
///    not declare, a host-map target the candidate already holds a value
///    at (creation-only: F-P2-01), a target whose parent object is absent
///    (fill is not recursive tree-building), an array index, and a value
///    text that is not one JSON5 value — each with its stable code and a
///    POINTER-ONLY detail.
///  * the §12 boundary trio at a fill target: `read_only`/`const` →
///    `FORBIDDEN`, `secret` → `SECRET_ACCESS_DENIED` without
///    `editSecret` and a real write with it.
///  * the review binding: `AisetImportReview.policyDigest`
///    agrees with the policy inputs, a preview under one policy is refused
///    under another, and a pre-feature token (no digest) still confirms
///    through the DEFAULT policy.
///  * a `dryRun` preview reports the prospective lists and writes nothing.
///
/// Hermetic: memory storage, no fixture, no baseline, no Python.
library;

import 'package:aiset_core/aiset_core.dart';
import 'package:test/test.dart';

/// The document id every case registers under.
const String doc = 'cfg';

/// A descriptor with:
///  * `a` — an open int (the control value),
///  * `req` — a REQUIRED open int (the missing-node case),
///  * `s` — an optional string WITH a declared default,
///  * `nodefault` — an optional string with no default,
///  * `ro` — a `read_only` string,
///  * `kon` — a `const` string,
///  * `tok` — a `secret` string,
///  * `obj` — an object with a defaulted child, so a
///    nested default and the parent-chain rule are both reachable.
const String descriptor = '''
{ descriptor_version: "1.0", root: { type: "object",
    children: {
      a: { type: "int", minimum: 0, maximum: 100, apply: "live" },
      req: { type: "int", required: true, apply: "live" },
      s: { type: "string", max_length: 32, apply: "live", default: "dflt" },
      nodefault: { type: "string", max_length: 32, apply: "live" },
      ro: { type: "string", read_only: true, max_length: 64, apply: "live" },
      kon: { type: "string", const: "fixed", apply: "live" },
      tok: { type: "string", secret: true, max_length: 64, apply: "live" },
      obj: { type: "object", apply: "live",
             children: { x: { type: "int", apply: "live", default: 5 } } },
      list: { type: "array", apply: "live", children: { type: "int" } } } } }
''';

/// The stored document: the protected positions hold their
/// required value, so an import changes nothing at them unless the
/// case says so.
const String stored = '{ a: 1, req: 7, ro: "RO-TOPSECRET", kon: "fixed" }';

/// The same document, as an incoming file: every stored value
/// is held identically, so the case only tests what it adds.
String incoming(String extra) =>
    '{ a: 1, req: 7, ro: "RO-TOPSECRET", kon: "fixed"$extra }';

/// The witness strings a refusal must never echo.
const List<String> secrets = ['RO-TOPSECRET', 'given', 'override', 'HOSTSECRET'];

/// The harness record: the service, its memory store, and the audit
/// records the service wrote.
typedef Harness = ({
  AisetService service,
  AisetMemoryStorage storage,
  List<Map<String, Object?>> audit,
});

/// The service over one memory store, plus the store and the audit names.
Harness harness({
  String initialText = stored,
  String descriptorSource = descriptor,
  Principal? actor,
}) {
  final storage = AisetMemoryStorage(initialText: initialText);
  final audit = <Map<String, Object?>>[];
  final service = AisetService(audit: (name, payload) => audit.add({'name': name, ...payload}))
    ..register(AisetDocumentRegistration(
      documentId: doc,
      storage: storage,
      descriptorSource: descriptorSource,
    ));
  return (service: service, storage: storage, audit: audit);
}

/// The fully-permitted principal.
final Principal actor = Principal.demo();

/// The bytes the store actually holds, escaped so a CRLF pin is readable.
String bytes(AisetMemoryStorage storage) =>
    (storage.text ?? '<absent>').replaceAll('\r', r'\r').replaceAll('\n', r'\n');

void main() {
  group('compatibility: no policy parameter is today\'s call', () {
    /// The representative matrix: both modes × clean / undeclared /
    /// missing-required incoming documents.
    final cases = <String, String>{
      'clean': '{ a: 2, req: 7, ro: "RO-TOPSECRET", kon: "fixed" }',
      'undeclared':
          '{ a: 2, req: 7, ro: "RO-TOPSECRET", kon: "fixed", extra: 5 }',
      'missing-required': '{ a: 2, ro: "RO-TOPSECRET", kon: "fixed" }',
      'wrong-type': '{ a: 999, req: 7, ro: "RO-TOPSECRET", kon: "fixed" }',
    };

    // `null` means "the parameter is omitted"; the other two
    // entries pass the DEFAULT value explicitly. Looping over a nullable list
    // and branching to the omitting call site is the repo's idiom for
    // pinning "explicit default == omitted" without tripping
    // `avoid_redundant_argument_values`.
    const shapes = <(ImportUnknownNodes?, Map<String, String>?)>[
      (null, null),
      (ImportUnknownNodes.reject, null),
    ];
    for (final mode in ImportMode.values) {
      for (final entry in cases.entries) {
        for (final shape in shapes) {
          test('${mode.label} × ${entry.key} × ${shape.$1?.label ?? 'omitted'}: '
              'the shipped outcome', () async {
          final a = harness();
          final first = shape.$1 == null
              ? await a.service.importDocument(doc, entry.value,
                  principal: actor, mode: mode)
              : await a.service.importDocument(doc, entry.value,
                  principal: actor,
                  mode: mode,
                  unknownNodes: shape.$1!,
                  fillMissing: shape.$2);
          // The four new lists are empty and the review carries no
          // policy digest — the pre-feature shape — on both call forms.
          expect(first.droppedUndeclared, isEmpty);
          expect(first.keptUndeclared, isEmpty);
          expect(first.filledFromHost, isEmpty);
          expect(first.filledFromDefault, isEmpty);
          expect(first.review?.policyDigest, isNull);
          // The result envelope grows no policy keys in the
          // default mode: the lists are empty and are
          // therefore omitted from the envelope.
          expect(first.toMap().keys, isNot(contains('droppedUndeclared')));
          expect(first.toMap().keys, isNot(contains('filledFromHost')));
          // The shipped outcome itself, pinned: a clean document
          // stores, every broken document refuses with the shipped code
          // and stores nothing.
          if (entry.key == 'clean') {
            expect(first.stored, isTrue, reason: '${first.failure?.code}');
            expect(first.failure, isNull);
            expect(first.review, isNotNull);
          } else {
            // Every broken document refuses with the shipped code and
            // stores NOTHING, and produces no review at all.
            expect(first.stored, isFalse, reason: entry.key);
            expect(first.failure?.code, AisetErrorCode.validationError);
            expect(a.storage.text, stored);
            expect(first.review, isNull);
            final expectedRule = switch (entry.key) {
              'undeclared' => 'undeclared_field',
              'missing-required' => 'required',
              _ => 'maximum',
            };
            expect(first.failure!.issues.any((i) => i.rule == expectedRule),
                isTrue,
                reason: '${mode.label} × ${entry.key}: ${first.failure!.issues}');
          }
        });
        }
      }
    }

    test('a refusal names no configured value (SEC-01)', () async {
      final a = harness();
      final r = await a.service.importDocument(doc, incoming(', extra: 5'),
          principal: actor, mode: ImportMode.replaceDocument);
      expect(r.stored, isFalse);
      final text = '${r.failure?.code} ${r.failure?.message} ${r.failure?.detail} '
          '${r.failure?.issues.map((i) => i.message)} ${r.toMap()}';
      for (final needle in secrets) {
        expect(text, isNot(contains(needle)), reason: needle);
      }
    });

    test('an explicit reject with an empty fill map is still a '
        'POLICY call and binds a digest', () async {
      // The boundary of the `null`-vs-`{}` distinction:
      // an empty map switches the default pass on, so the
      // review carries a digest and the declared defaults materialize.
      final a = harness();
      final r = await a.service.importDocument(doc, incoming(','),
          principal: actor,
          mode: ImportMode.replaceDocument,
          fillMissing: const <String, String>{});
      expect(r.stored, isTrue);
      expect(r.filledFromDefault, contains('/s'));
      expect(r.review?.policyDigest, isNotNull);
    });
  });

  group('unknownNodes: drop', () {
    test('a replacement splices the undeclared member out and keeps every '
        'other byte', () async {
      const source = '{\r\n'
          '  // header note\r\n'
          '  a: 1,\r\n'
          '  unknown: 3, // trailing note\r\n'
          '  req: 7,\r\n'
          '  ro: "RO-TOPSECRET",\r\n'
          '  kon: "fixed"\r\n'
          '}\r\n';
      final a = harness();
      final r = await a.service.importDocument(doc, source,
          principal: actor,
          mode: ImportMode.replaceDocument,
          unknownNodes: ImportUnknownNodes.drop);
      expect(r.stored, isTrue, reason: '${r.failure?.code} ${r.failure?.detail}');
      expect(r.droppedUndeclared, equals(['/unknown']));
      expect(r.keptUndeclared, isEmpty);
      // The full stored text, pinned. The CRLF endings survive
      // (a splice never re-renders the file), the document header
      // comment survives, every remaining MEMBER keeps its own bytes, and
      // the comment that trailed the REMOVED member is re-owned to the
      // next member instead of being deleted with it — the
      // comment-ownership rule the CST engine already ships and
      // the corpus pins, applied to a policy splice for free.
      expect(a.storage.text, equals('{\r\n'
          '  // header note\r\n'
          '  a: 1,\r\n'
          ' // trailing note\r\n'
          '  req: 7,\r\n'
          '  ro: "RO-TOPSECRET",\r\n'
          '  kon: "fixed"\r\n'
          '}\r\n'));
    });

    test('the comment/CRLF edges: an own-line comment goes with the member it '
        'belongs to, a neighbour\'s comment stays', () async {
      const source = '{\n'
          '  a: 1,\n'
          '  // owned by unknown\n'
          '  unknown: {\n'
          '    deep: [1, 2]\n'
          '  },\n'
          '  // owned by b\n'
          '  req: 7,\n'
          '  ro: "RO-TOPSECRET",\n'
          '  kon: "fixed"\n'
          '}\n';
      final a = harness();
      final r = await a.service.importDocument(doc, source,
          principal: actor,
          mode: ImportMode.replaceDocument,
          unknownNodes: ImportUnknownNodes.drop);
      expect(r.stored, isTrue, reason: '${r.failure?.code} ${r.failure?.detail}');
      // The whole undeclared subtree is gone, its OWN leading
      // comment went with it (that comment belongs to the removed
      // member), and the neighbour's comment stayed.
      expect(a.storage.text, isNot(contains('unknown')));
      expect(a.storage.text, isNot(contains('owned by unknown')));
      expect(a.storage.text, contains('// owned by b'));
      expect(a.storage.text, equals('{\n'
          '  a: 1,\n'
          '  // owned by b\n'
          '  req: 7,\n'
          '  ro: "RO-TOPSECRET",\n'
          '  kon: "fixed"\n'
          '}\n'));
      expect(r.droppedUndeclared,
          equals(['/unknown', '/unknown/deep', '/unknown/deep/0', '/unknown/deep/1']));
    });

    test('a trailing comma before the closing brace survives the removal of the '
        'last member', () async {
      const source = '{\r\n  a: 1,\r\n  req: 7,\r\n  ro: "RO-TOPSECRET",\r\n'
          '  kon: "fixed",\r\n  unknown: 9,\r\n}\r\n';
      final a = harness();
      final r = await a.service.importDocument(doc, source,
          principal: actor,
          mode: ImportMode.replaceDocument,
          unknownNodes: ImportUnknownNodes.drop);
      expect(r.stored, isTrue, reason: '${r.failure?.code} ${r.failure?.detail}');
      expect(a.storage.text, equals('{\r\n  a: 1,\r\n  req: 7,\r\n'
          '  ro: "RO-TOPSECRET",\r\n  kon: "fixed",\r\n}\r\n'));
      expect(r.droppedUndeclared, equals(['/unknown']));
    });

    test('a merged import drops the undeclared subtree from BOTH sides of '
        'the candidate', () async {
      final a = harness(
          initialText: '{ a: 1, req: 7, ro: "RO-TOPSECRET", kon: "fixed",\n'
              '  legacy: { deep: 1 } }');
      final r = await a.service.importDocument(
          doc, '{ a: 1, req: 7, ro: "RO-TOPSECRET", kon: "fixed", fresh: 9 }',
          principal: actor, unknownNodes: ImportUnknownNodes.drop);
      expect(r.stored, isTrue, reason: '${r.failure?.code} ${r.failure?.detail}');
      expect(r.droppedUndeclared, equals(['/fresh', '/legacy', '/legacy/deep']));
      expect(a.storage.text, isNot(contains('fresh')));
      expect(a.storage.text, isNot(contains('legacy')));
    });

    test('a merged drop refuses to remove a stored undeclared key under a '
        'read_only ancestor (§12 stays whole)', () async {
      final d = descriptor.replaceFirst(
          'list: { type: "array"',
          'roObj: { type: "object", read_only: true, apply: "live",\n'
              '             children: { keep: { type: "int" } } },\n'
              '      list: { type: "array"');
      for (final dryRun in const [false, true]) {
        final b = harness(
            initialText:
                '{ a: 1, req: 7, ro: "RO-TOPSECRET", kon: "fixed", roObj: { keep: 3, drift: 9 } }',
            descriptorSource: d);
        final r = await b.service.importDocument(
            doc, '{ a: 1, req: 7, ro: "RO-TOPSECRET", kon: "fixed" }',
            principal: actor, unknownNodes: ImportUnknownNodes.drop, dryRun: dryRun);
        expect(r.stored, isFalse);
        expect(r.failure?.code, AisetErrorCode.forbidden, reason: 'dryRun=$dryRun');
        // The refusal is the DROP POLICY's own boundary check and not the
        // shipped read_only gate: a `dryRun` preview runs no commit gate at
        // all, so only the policy can refuse it.
        expect(r.failure!.message, contains('drop policy'), reason: 'dryRun=$dryRun');
        // A `read_only` refusal STAYS precise: a read-only key name carries
        // no confidentiality claim (nothing hides behind it), and the host
        // needs to know which position to clean up.
        expect(r.failure!.detail, equals('Path \'/roObj/drift\' is read-only'),
            reason: 'dryRun=$dryRun');
        expect(b.storage.text, contains('drift'));
      }
    });

    test('a merged drop refuses to remove a stored undeclared key under a '
        'secret ancestor without editSecret, and names only the outermost '
        'secret position', () async {
      final d = descriptor.replaceFirst(
          'list: { type: "array"',
          'tokObj: { type: "object", secret: true, apply: "live",\n'
              '             children: { pin: { type: "int" } } },\n'
              '      list: { type: "array"');
      for (final dryRun in const [false, true]) {
        final b = harness(
            initialText: '{ a: 1, req: 7, ro: "RO-TOPSECRET", kon: "fixed",\n'
                '  tokObj: { pin: 1, note: "SECRET-DRIFT" } }',
            descriptorSource: d);
        final r = await b.service.importDocument(
            doc, '{ a: 1, req: 7, ro: "RO-TOPSECRET", kon: "fixed" }',
            principal: actor.withoutPermissions({AisetPermission.editSecret}),
            unknownNodes: ImportUnknownNodes.drop,
            dryRun: dryRun);
        expect(r.stored, isFalse);
        expect(r.failure?.code, AisetErrorCode.secretAccessDenied,
            reason: 'dryRun=$dryRun');
        // Again: the message names the DROP POLICY, and the preview form
        // proves it is not the shipped commit-only secret gate speaking.
        expect(r.failure!.message, contains('drop policy'), reason: 'dryRun=$dryRun');
        expect(b.storage.text, contains('note'));
        // SEC-01 (P2-02): the answer truncates at the OUTERMOST
        // secret-governed position. The drift KEY NAME is
        // itself inside the secret subtree, so naming it would tell a
        // principal who may not read the secret that the key exists
        // there — and this same failure object is copied into the audit
        // record and into toMap(), so it would leak in all three places.
        expect(r.failure!.detail, equals('Path \'/tokObj\' is a secret subtree'),
            reason: 'dryRun=$dryRun');
        expect(r.failure!.detail, isNot(contains('note')));
        expect(r.failure!.issues.map((i) => i.path), isNot(contains('/tokObj/note')));
        final text = '${r.failure?.message} ${r.failure?.detail} ${r.toMap()}';
        expect(text, isNot(contains('SECRET-DRIFT')));
        expect(text, isNot(contains('/tokObj/note')), reason: 'the envelope leaks no inner key');
        // And the audit record carries the same truncated answer.
        final rejected =
            b.audit.where((e) => e['name'] == 'rejected').toList();
        expect(rejected, hasLength(1), reason: 'dryRun=$dryRun');
        expect(rejected.single['detail'], equals('Path \'/tokObj\' is a secret subtree'));
        expect('${rejected.single}', isNot(contains('note')));
      }
    });

    test('a replacement that would splice an undeclared key OUT of a stored '
        'read_only subtree is refused by the shipped deletion gate', () async {
      // The stored document has the drift key inside the read_only
      // subtree; the incoming file holds the subtree WITHOUT
      // it, so the replacement deletes a protected position.
      final a = harness(initialText: '{ a: 1, req: 7, kon: "fixed", ro: { keep: 3, drift: 9 } }',
          descriptorSource: descriptor.replaceFirst(
              'ro: { type: "string", read_only: true, max_length: 64, apply: "live" },',
              'ro: { type: "object", read_only: true, apply: "live",\n'
              '             children: { keep: { type: "int" } } },'));
      final r = await a.service.importDocument(
          doc, '{ a: 1, req: 7, kon: "fixed", ro: { keep: 3 } }',
          principal: actor,
          mode: ImportMode.replaceDocument,
          unknownNodes: ImportUnknownNodes.drop);
      expect(r.stored, isFalse);
      expect(r.failure?.code, AisetErrorCode.forbidden);
      expect(r.failure?.detail, contains('/ro'));
    });

    test('a refusal stores nothing and is audited as a rejection', () async {
      final a = harness();
      final r = await a.service.importDocument(doc, incoming(', unknown: {@@} }'),
          principal: actor,
          mode: ImportMode.replaceDocument,
          unknownNodes: ImportUnknownNodes.drop);
      expect(r.stored, isFalse);
      expect(a.storage.text, equals(stored));
      expect(a.audit.map((e) => e['name']), contains('rejected'));
    });

    test('a preview reports the prospective drops and writes nothing', () async {
      final a = harness();
      final r = await a.service.importDocument(doc, incoming(', unknown: { deep: 1 }'),
          principal: actor,
          mode: ImportMode.replaceDocument,
          unknownNodes: ImportUnknownNodes.drop,
          dryRun: true);
      expect(r.stored, isFalse);
      expect(r.droppedUndeclared, equals(['/unknown', '/unknown/deep']));
      expect(a.storage.text, equals(stored));
      expect(a.audit.map((e) => e['name']), isNot(contains('rejected')));
      expect(a.audit.map((e) => e['name']), isNot(contains('operations')));
      // And the previewed candidate is the spliced text.
      expect(r.candidateText, isNot(contains('unknown')));
      expect(r.candidateText, contains('RO-TOPSECRET'));
    });
  });

  group('unknownNodes: keep', () {
    test('a replacement stores the undeclared subtree and reports every kept '
        'pointer', () async {
      final a = harness();
      final r = await a.service.importDocument(doc, incoming(', unknown: { deep: 1 }'),
          principal: actor,
          mode: ImportMode.replaceDocument,
          unknownNodes: ImportUnknownNodes.keep);
      expect(r.stored, isTrue, reason: '${r.failure?.code} ${r.failure?.detail}');
      expect(r.keptUndeclared, equals(['/unknown', '/unknown/deep']));
      expect(r.droppedUndeclared, isEmpty);
      expect(a.storage.text, equals(incoming(', unknown: { deep: 1 }')));
    });

    test('a merged import keeps both sides and reports both', () async {
      final a = harness(initialText: '{ a: 1, req: 7, legacy: 1 }', descriptorSource: '''
{ descriptor_version: "1.0", root: { type: "object",
    children: { a: { type: "int", minimum: 0, maximum: 100, apply: "live" },
                req: { type: "int", required: true, apply: "live" } } } }
''');
      final r = await a.service.importDocument(doc, '{ a: 2, req: 7, fresh: 9 }',
          principal: actor, unknownNodes: ImportUnknownNodes.keep);
      expect(r.stored, isTrue, reason: '${r.failure?.code} ${r.failure?.detail}');
      expect(r.keptUndeclared, equals(['/fresh', '/legacy']));
    });

    test('keep relaxes ONLY the undeclared rules: a type error still refuses',
        () async {
      final a = harness();
      final r = await a.service.importDocument(
          doc, incoming(', unknown: 1').replaceFirst('a: 1', 'a: 9999'),
          principal: actor,
          mode: ImportMode.replaceDocument,
          unknownNodes: ImportUnknownNodes.keep);
      expect(r.stored, isFalse);
      expect(r.failure?.code, AisetErrorCode.validationError);
      expect(r.failure!.issues.map((i) => i.rule), contains('maximum'));
      expect(a.storage.text, equals(stored));
    });

    test('CONSEQUENCE (pinned): a kept undeclared key makes the NEXT ordinary '
        'commit refuse, exactly as an externally edited file does', () async {
      // This is the documented cost of `keep`. The relaxation belongs
      // to the reviewed import that used it, not to the
      // document, so an ordinary batch over the stored file is
      // refused by the shipped strict check until
      // the key is dropped (Doctor's `drop_unknown`) or declared.
      final a = harness();
      final kept = await a.service.importDocument(doc, incoming(', unknown: 5'),
          principal: actor,
          mode: ImportMode.replaceDocument,
          unknownNodes: ImportUnknownNodes.keep);
      expect(kept.stored, isTrue);
      final pair = await a.service.revisionPair(doc, principal: actor);
      final later = await a.service.applyOperations(
        doc,
        [AisetOperation(kind: AisetOperationKind.set, path: '/a', valueText: '2')],
        expected: pair,
        principal: actor,
      );
      expect(later.stored, isFalse);
      expect(later.failure?.code, AisetErrorCode.validationError);
      expect(later.failure!.issues.map((i) => '${i.rule}@${i.path}'),
          contains('undeclared_field@/unknown'));
      // The document still holds the kept key: the refusal changed
      // nothing.
      expect(a.storage.text, contains('unknown'));
    });

    test('a preview reports the prospective keeps and writes nothing', () async {
      final a = harness();
      final r = await a.service.importDocument(doc, incoming(', unknown: 5'),
          principal: actor,
          mode: ImportMode.replaceDocument,
          unknownNodes: ImportUnknownNodes.keep,
          dryRun: true);
      expect(r.keptUndeclared, equals(['/unknown']));
      expect(a.storage.text, equals(stored));
      expect(a.audit.map((e) => e['name']), isNot(contains('operations')));
    });
  });

  group('fillMissing: the host map', () {
    test('a host value fills a MISSING declared node, and the write lands '
        'as a created member', () async {
      final a = harness();
      final r = await a.service.importDocument(doc, incoming(','),
          principal: actor,
          mode: ImportMode.replaceDocument,
          fillMissing: const {'/s': '"given"'});
      expect(r.stored, isTrue, reason: '${r.failure?.code} ${r.failure?.detail}');
      expect(r.filledFromHost, equals(['/s']));
      // The default pass ran too, and `/s` is NOT in its list: the
      // host map overrides the declared default at that pointer.
      expect(r.filledFromDefault, isNot(contains('/s')));
      expect(a.storage.text, allOf(contains('s: "given"'), isNot(contains('dflt'))));
    });

    test('a host value fills a missing REQUIRED node, which the same import '
        'without the parameter cannot do', () async {
      const source = '{ a: 2, ro: "RO-TOPSECRET", kon: "fixed" }';
      final strict = harness();
      final refused = await strict.service.importDocument(doc, source,
          principal: actor, mode: ImportMode.replaceDocument);
      expect(refused.stored, isFalse);
      expect(refused.failure!.issues.map((i) => i.rule), contains('required'));

      final a = harness();
      final filled = await a.service.importDocument(doc, source,
          principal: actor, mode: ImportMode.replaceDocument, fillMissing: const {'/req': '42'});
      expect(filled.stored, isTrue, reason: '${filled.failure?.code} ${filled.failure?.detail}');
      expect(filled.filledFromHost, contains('/req'));
      expect(a.storage.text, contains('req: 42'));
    });

    test('the default pass materializes the declared default of every '
        'omitted node whose parent object exists, and the host map takes '
        'precedence at the pointer it names', () async {
      // `/s` (default "dflt") and `/obj/x` (default 5) are both absent;
      // the incoming document holds the `/obj` container so
      // its child is reachable, and the map names only `/s`.
      final a = harness();
      final r = await a.service.importDocument(doc, incoming(', obj: {}'),
          principal: actor,
          mode: ImportMode.replaceDocument,
          fillMissing: const {'/s': '"override"'});
      expect(r.stored, isTrue, reason: '${r.failure?.code} ${r.failure?.detail}');
      expect(r.filledFromHost, equals(['/s']));
      expect(r.filledFromDefault, equals(['/obj/x']));
      expect(a.storage.text, allOf(contains('s: "override"'), contains('x: 5')));
    });

    test('a node with neither a host entry nor a declared default stays absent',
        () async {
      final a = harness();
      final r = await a.service.importDocument(doc, incoming(', obj: {}'),
          principal: actor,
          mode: ImportMode.replaceDocument,
          // ignore: avoid_redundant_argument_values
          fillMissing: const <String, String>{});
      expect(r.stored, isTrue, reason: '${r.failure?.code} ${r.failure?.detail}');
      expect(r.filledFromHost, isEmpty);
      expect(r.filledFromDefault, equals(['/obj/x', '/s']));
      expect(a.storage.text, isNot(contains('nodefault')));
    });

    test('the default pass does not build a tree: a node whose parent object is '
        'absent stays absent and is not reported', () async {
      // `/obj` itself is missing from the incoming document, so `/obj/x`
      // cannot be created; only the top-level `/s` materializes.
      final a = harness();
      final r = await a.service.importDocument(doc, incoming(','),
          principal: actor,
          mode: ImportMode.replaceDocument,
          fillMissing: const <String, String>{});
      expect(r.stored, isTrue, reason: '${r.failure?.code} ${r.failure?.detail}');
      expect(r.filledFromDefault, equals(['/s']));
      expect(a.storage.text, isNot(contains('obj')));
    });

    test('a merged import is judged against the merged CANDIDATE, not the '
        'incoming side, and the candidate carries the filled value',
        () async {
      final a = harness();
      final r = await a.service.importDocument(
          doc, '{ a: 2, req: 7, ro: "RO-TOPSECRET", kon: "fixed" }',
          principal: actor, fillMissing: const {'/s': '"merged"'});
      expect(r.stored, isTrue, reason: '${r.failure?.code} ${r.failure?.detail}');
      expect(r.filledFromHost, equals(['/s']));
      // The node is absent from BOTH sides of the merge, so the fill is a
      // real creation of the candidate and the value is stored.
      // `a` stays at the STORED 1: the default merge preference is
      // `base`, and the policy changes nothing about that.
      expect(Json5Document(a.storage.text!, origin: doc).storedValue(), equals({
        'a': 1,
        'req': 7,
        'ro': 'RO-TOPSECRET',
        'kon': 'fixed',
        's': 'merged',
      }));
    });

    test('P2-03: a merged host entry for a node the candidate already '
        'holds is refused — never a silently inert fill',
        () async {
      // `/s` is absent from the INCOMING file and present in the
      // STORED one. Judged against the incoming side the
      // fill looked creatable, so the call used to answer
      // `filledFromHost: [/s]` while the base-priority merge kept
      // `"USER"`: a report of a write that did not happen. Judged
      // against the MERGED CANDIDATE the node is already there, so
      // F-P2-01's creation-only rule refuses it and nothing is stored.
      final a = harness(
          initialText: '{ a: 1, req: 7, ro: "RO-TOPSECRET", kon: "fixed", s: "USER" }');
      final r = await a.service.importDocument(
          doc, '{ a: 1, req: 7, ro: "RO-TOPSECRET", kon: "fixed" }',
          principal: actor, fillMissing: const {'/s': '"HOST"'});
      expect(r.stored, isFalse);
      expect(r.failure?.code, AisetErrorCode.badRequest);
      expect(r.failure!.detail, contains('/s'));
      expect(r.failure!.detail, contains('already has a value'));
      // The message says WHICH document, because the two stages judge
      // different trees.
      expect(r.failure!.message, contains('merged candidate'));
      expect(r.filledFromHost, isEmpty, reason: 'a refused policy filled nothing');
      expect(a.storage.text, contains('USER'));
      expect(a.audit.map((e) => e['name']), isNot(contains('operations')));
      // Pinned (SEC-01): the refusal SURFACE stays pointer-only and
      // value-free — neither the host map's value text nor the stored
      // value it refused to overwrite may echo in the detail or the envelope.
      final witness = '${r.failure?.detail ?? '-'} ${r.toMap()}';
      expect(witness, isNot(contains('HOST')), reason: 'the fill value echoed');
      expect(witness, isNot(contains('USER')), reason: 'the stored value echoed');
    });

    test('P2-03: the merged refusal does not depend on the '
        'collision preference — the candidate holds the node either way',
        () async {
      // Under `update` the same fill would have been a silent
      // OVERWRITE of the stored value, which F-P2-01 forbids just as
      // loudly as the inert version of `base`.
      for (final preference in MergePreference.values) {
        final a = harness(
            initialText: '{ a: 1, req: 7, ro: "RO-TOPSECRET", kon: "fixed", s: "USER" }');
        final r = await a.service.importDocument(
            doc, '{ a: 1, req: 7, ro: "RO-TOPSECRET", kon: "fixed" }',
            principal: actor, preference: preference, fillMissing: const {'/s': '"HOST"'});
        expect(r.stored, isFalse, reason: preference.label);
        expect(r.failure?.code, AisetErrorCode.badRequest, reason: preference.label);
        expect(r.failure!.detail, contains('already has a value'),
            reason: preference.label);
        expect(a.storage.text, contains('USER'), reason: preference.label);
      }
    });

    test('P2-03: a node present on the STORED side is refused '
        'even when it is optional and the map value differs',
        () async {
      // `nodefault` has no declared default, so it is exactly the
      // "the host knows better" case a silent override would be
      // tempting for — and it is still F-P2-01's creation-only refusal.
      final a = harness(
          initialText: '{ a: 1, req: 7, ro: "RO-TOPSECRET", kon: "fixed", nodefault: "STORED" }');
      final r = await a.service.importDocument(
          doc, '{ a: 1, req: 7, ro: "RO-TOPSECRET", kon: "fixed" }',
          principal: actor, fillMissing: const {'/nodefault': '"HOST"'});
      expect(r.stored, isFalse);
      expect(r.failure?.code, AisetErrorCode.badRequest);
      expect(a.storage.text, contains('STORED'));
    });

    test('P2-03: the merged default pass materializes only what BOTH '
        'sides omit, and reports only what it wrote', () async {
      // The stored document holds `s` and the
      // `obj` container, and its `obj` has no `x`. So:
      //  * `/s` is in the candidate → not filled, not reported;
      //  * `/obj/x` is absent from both sides → filled and reported;
      //  * `/nodefault` has no default → stays absent.
      final a = harness(
          initialText: '{ a: 1, req: 7, ro: "RO-TOPSECRET", kon: "fixed", s: "USER", obj: {} }');
      final r = await a.service.importDocument(
          doc, '{ a: 1, req: 7, ro: "RO-TOPSECRET", kon: "fixed" }',
          principal: actor, fillMissing: const <String, String>{});
      expect(r.stored, isTrue, reason: '${r.failure?.code} ${r.failure?.detail}');
      expect(r.filledFromDefault, equals(['/obj/x']));
      expect(r.filledFromHost, isEmpty);
      expect(Json5Document(a.storage.text!, origin: doc).storedValue(), equals({
        'a': 1,
        'req': 7,
        'ro': 'RO-TOPSECRET',
        'kon': 'fixed',
        's': 'USER',
        'obj': {'x': 5},
      }));
    });

    test('P2-03: a fill whose PARENT exists only on the stored side is '
        'allowed — the candidate is the question, not the file',
        () async {
      // The incoming file omits `obj` entirely, so the
      // old incoming-side judgment refused `/obj/x` for having no
      // parent object. The base-priority merge RETAINS
      // the stored `obj`, so the candidate has the parent and the
      // child is genuinely created.
      final a = harness(
          initialText: '{ a: 1, req: 7, ro: "RO-TOPSECRET", kon: "fixed", obj: {} }');
      final r = await a.service.importDocument(
          doc, '{ a: 1, req: 7, ro: "RO-TOPSECRET", kon: "fixed" }',
          principal: actor, fillMissing: const {'/obj/x': '9'});
      expect(r.stored, isTrue, reason: '${r.failure?.code} ${r.failure?.detail}');
      expect(r.filledFromHost, equals(['/obj/x']));
      // Supplying the map switches the declared-default pass on too, and
      // `/s` is absent from BOTH sides, so it materializes as the
      // descriptor's own default. `nodefault` has no default and stays away.
      expect(r.filledFromDefault, equals(['/s']));
      expect(Json5Document(a.storage.text!, origin: doc).storedValue(), equals({
        'a': 1,
        'req': 7,
        'ro': 'RO-TOPSECRET',
        'kon': 'fixed',
        'obj': {'x': 9},
        's': 'dflt',
      }));
    });

    test('P2-03: a merged fill combines with the drop policy in one call',
        () async {
      // The drop runs on the candidate first, so the
      // fill is planned against the POST-DROP candidate: `/s`
      // is untouched by the drop and still absent from both sides.
      final a = harness(
          initialText: '{ a: 1, req: 7, ro: "RO-TOPSECRET", kon: "fixed", legacy: 4 }');
      final r = await a.service.importDocument(
          doc, '{ a: 1, req: 7, ro: "RO-TOPSECRET", kon: "fixed", junk: 9 }',
          principal: actor,
          unknownNodes: ImportUnknownNodes.drop,
          fillMissing: const {'/s': '"both"'});
      expect(r.stored, isTrue, reason: '${r.failure?.code} ${r.failure?.detail}');
      expect(r.droppedUndeclared, equals(['/junk', '/legacy']));
      expect(r.filledFromHost, equals(['/s']));
      expect(a.storage.text, isNot(contains('junk')));
      expect(a.storage.text, isNot(contains('legacy')));
      expect(a.storage.text, contains('both'));
    });

    test('P2-03: a merged preview reports the prospective fill and '
        'refuses the same way a commit does', () async {
      final a = harness(
          initialText: '{ a: 1, req: 7, ro: "RO-TOPSECRET", kon: "fixed", s: "USER" }');
      final refused = await a.service.importDocument(
          doc, '{ a: 1, req: 7, ro: "RO-TOPSECRET", kon: "fixed" }',
          principal: actor, fillMissing: const {'/s': '"HOST"'}, dryRun: true);
      expect(refused.stored, isFalse);
      expect(refused.failure?.code, AisetErrorCode.badRequest);
      expect(refused.filledFromHost, isEmpty);
      expect(a.storage.text, contains('USER'));

      final ok = await a.service.importDocument(
          doc, '{ a: 1, req: 7, ro: "RO-TOPSECRET", kon: "fixed" }',
          principal: actor, fillMissing: const {'/nodefault': '"NEW"'}, dryRun: true);
      expect(ok.failure, isNull, reason: '${ok.failure?.code} ${ok.failure?.detail}');
      expect(ok.filledFromHost, equals(['/nodefault']));
      // The previewed candidate already carries the value the commit will store.
      expect(ok.candidateText, contains('NEW'));
      // And a preview writes nothing.
      expect(a.storage.text, isNot(contains('NEW')));
    });

    test('P2-03: the §12 boundary trio guards a MERGED fill exactly as a '
        'replacement one, and names the merged stage', () async {
      final a = harness();
      final r = await a.service.importDocument(
          doc, '{ a: 1, req: 7, ro: "RO-TOPSECRET", kon: "fixed" }',
          principal: actor.withoutPermissions({AisetPermission.editSecret}),
          fillMissing: const {'/tok': '"HOSTSECRET"'});
      expect(r.stored, isFalse);
      expect(r.failure?.code, AisetErrorCode.secretAccessDenied);
      expect(r.failure!.message, contains('fill policy'));
      expect(a.storage.text, equals(stored));
      // Pinned (SEC-01): the boundary refusal stays pointer-only and
      // value-free — the secret fill target's value text must not
      // echo in the detail or the envelope it reaches the host through.
      final witness = '${r.failure?.detail ?? '-'} ${r.toMap()}';
      expect(witness, isNot(contains('HOSTSECRET')), reason: 'the fill value echoed');
    });

    test('P2-03: a merged fill value with no stored form refuses as a '
        'failure VALUE and never throws out of the pipeline', () async {
      // `1e999` parses as a JSON5 number, so the
      // plan accepts it, but the merged candidate
      // is re-ENCODED and the encoder has no
      // stored form for a non-finite double. The shipped
      // §12 pipeline answers every such case as a
      // value; a policy that turned it into a raw throw would be a
      // new failure mode of the import, so the encoder's own
      // INTERNAL_ERROR answer is what the call returns.
      final withFill = harness();
      final r = await withFill.service.importDocument(
          doc, '{ a: 1, req: 7, ro: "RO-TOPSECRET", kon: "fixed" }',
          principal: actor, fillMissing: const {'/nodefault': '1e999'});
      expect(r.stored, isFalse);
      expect(r.failure?.code, AisetErrorCode.internalError);
      expect(r.filledFromHost, isEmpty, reason: 'a refused policy filled nothing');
      expect(withFill.storage.text, equals(stored));
      expect(withFill.audit.map((e) => e['name']), isNot(contains('operations')));
      // The same value through the REPLACE stage
      // refuses too (there it is the strict candidate `finite`
      // check, which is the shipped answer) — so neither
      // mode can store a non-finite number via a fill.
      final replace = harness();
      final s = await replace.service.importDocument(
          doc, '{ a: 1, req: 7, ro: "RO-TOPSECRET", kon: "fixed" }',
          principal: actor,
          mode: ImportMode.replaceDocument,
          fillMissing: const {'/nodefault': '1e999'});
      expect(s.stored, isFalse);
      expect(s.failure, isNotNull);
      expect(replace.storage.text, equals(stored));
    });

    test('the reported lists are pointers only, never the host value',
        () async {
      final a = harness();
      final r = await a.service.importDocument(doc, incoming(','),
          principal: actor, mode: ImportMode.replaceDocument, fillMissing: const {'/s': '"given"'});
      final envelope = r.toMap().toString();
      expect(r.filledFromHost, equals(['/s']));
      expect(envelope, isNot(contains('given')));
    });
  });

  group('fillMissing: the refusals', () {
    late Harness box;

    setUp(() {
      box = harness();
    });

    /// One fill call against a fresh store of the group.
    Future<AisetImportResult> fill(
      Map<String, String> map, {
      String source = '',
      Principal? who,
      bool dryRun = false,
    }) =>
        box.service.importDocument(doc, source.isEmpty ? incoming(',') : source,
            principal: who ?? actor,
            mode: ImportMode.replaceDocument,
            fillMissing: map,
            dryRun: dryRun);

    test('an invalid pointer is a BAD_REQUEST naming the pointer text', () async {
      final r = await fill(const {'nope': '1'});
      expect(r.stored, isFalse);
      expect(r.failure?.code, AisetErrorCode.badRequest);
      expect(r.failure?.detail, contains('nope'));
    });

    test('the root and the array append marker address no node', () async {
      for (final pointer in const ['', '/-']) {
        final r = await fill({pointer: '1'});
        expect(r.failure?.code, AisetErrorCode.badRequest, reason: pointer);
        expect(r.failure?.detail, contains(pointer.isEmpty ? '\'\'' : pointer));
      }
    });

    test('a pointer the descriptor does not declare is a BAD_REQUEST (the fill '
        'shape cannot fill undeclared keys)', () async {
      final r = await fill(const {'/nope': '1'});
      expect(r.failure?.code, AisetErrorCode.badRequest);
      expect(r.failure?.detail, contains('/nope'));
    });

    test('a target the incoming document already holds is a BAD_REQUEST — a '
        'silent ignore would be worse', () async {
      final r = await fill(const {'/a': '2'});
      expect(r.failure?.code, AisetErrorCode.badRequest);
      expect(r.failure?.detail, contains('/a'));
      expect(r.failure!.detail, contains('already has a value'));
      expect(box.storage.text, equals(stored));
    });

    test('an explicit null in the document is a value, so a fill target there '
        'still refuses', () async {
      const nullable = '''
{ descriptor_version: "1.0", root: { type: "object",
    children: { a: { type: "int", minimum: 0, maximum: 100, apply: "live" },
                req: { type: "int", required: true, apply: "live" },
                s: { type: "string", nullable: true, max_length: 32, apply: "live" } } } }
''';
      final a = harness(initialText: '{ a: 1, req: 7 }', descriptorSource: nullable);
      final r = await a.service.importDocument(doc, '{ a: 1, req: 7, s: null }',
          principal: actor, mode: ImportMode.replaceDocument, fillMissing: const {'/s': '"x"'});
      expect(r.failure?.code, AisetErrorCode.badRequest);
      expect(r.failure?.detail, contains('already has a value'));
      expect(a.storage.text, equals('{ a: 1, req: 7 }'));
    });

    test('a target whose parent object is absent is a BAD_REQUEST (no recursive '
        'tree-building)', () async {
      final r = await fill(const {'/obj/x': '1'});
      expect(r.failure?.code, AisetErrorCode.badRequest);
      expect(r.failure?.detail, contains('parent object'));
    });

    test('an array index is not a fillable node', () async {
      final r = await fill(const {'/list/0': '1'});
      expect(r.failure?.code, AisetErrorCode.badRequest);
      // The ARRAY-INDEX rule refuses it, not the parent-chain rule
      // that would catch the same pointer for the wrong reason.
      expect(r.failure!.message, contains('array index'));
      expect(r.failure!.message, isNot(contains('parent object')));
      expect(r.failure!.detail, contains('/list/0'));
    });

    test('an array key itself IS fillable, so the rule is about the index '
        'token and not about arrays', () async {
      final a = harness();
      final r = await a.service.importDocument(doc, incoming(','),
          principal: actor,
          mode: ImportMode.replaceDocument,
          fillMissing: const {'/list': '[1, 2]'});
      expect(r.stored, isTrue, reason: '${r.failure?.code} ${r.failure?.detail}');
      expect(r.filledFromHost, equals(['/list']));
      expect(a.storage.text, contains('list: [1, 2]'));
    });

    test('a value text that is not one JSON5 value is a BAD_REQUEST, and never '
        'echoes the text', () async {
      final r = await fill(const {'/s': 'not a value !!'});
      expect(r.failure?.code, AisetErrorCode.badRequest);
      expect(r.failure?.detail, contains('/s'));
      final text = '${r.failure?.message} ${r.failure?.detail} '
          '${r.failure?.issues.map((i) => i.message)}';
      expect(text, isNot(contains('not a value')));
    });

    test('every pre-check runs before the first splice, so a refused '
        'policy leaves the document untouched', () async {
      final r = await fill(const {'/s': '"ok"', '/nodefault': 'oops !!'});
      expect(r.stored, isFalse);
      expect(box.storage.text, equals(stored));
    });

    test('a pointer refusal outranks a value refusal: the policy mistake is '
        'reported, not hidden', () async {
      final r = await fill(const {'/nope': 'oops !!', '/s': 'also bad !!'});
      expect(r.failure?.code, AisetErrorCode.badRequest);
      expect(r.failure?.detail, contains('/nope'));
    });

    test('the §12 boundary trio at a fill target: read_only', () async {
      final r = await fill(const {'/ro': '"x"'});
      expect(r.failure?.code, AisetErrorCode.forbidden);
      expect(r.failure?.detail, equals('Path \'/ro\' is read-only'));
      expect(box.storage.text, equals(stored));
    });

    test('the §12 boundary trio at a fill target: const', () async {
      final r = await fill(const {'/kon': '"y"'});
      expect(r.failure?.code, AisetErrorCode.forbidden);
      expect(r.failure?.detail, equals('Path \'/kon\' is const-declared'));
    });

    test('the §12 boundary trio at a fill target: secret without editSecret is '
        'SECRET_ACCESS_DENIED', () async {
      final r = await fill(const {'/tok': '"HOSTSECRET"'},
          who: actor.withoutPermissions({AisetPermission.editSecret}));
      expect(r.failure?.code, AisetErrorCode.secretAccessDenied);
      expect(r.failure?.detail, equals('Path \'/tok\' is a secret subtree'));
      expect(box.storage.text, equals(stored));
      final text = '${r.failure?.message} ${r.failure?.detail} ${r.toMap()}';
      expect(text, isNot(contains('HOSTSECRET')));
    });

    test('the fill target check is the PREVIEW\'s refusal too: a dry run '
        'is not gated by the commit-only secret write gate, so only the '
        'fill pre-check can refuse it', () async {
      final r = await fill(const {'/tok': '"HOSTSECRET"'},
          who: actor.withoutPermissions({AisetPermission.editSecret}), dryRun: true);
      expect(r.failure?.code, AisetErrorCode.secretAccessDenied);
      expect(r.failure!.message, contains('fill policy'));
      expect(r.filledFromHost, isEmpty, reason: 'a refused policy filled nothing');
      expect(box.storage.text, equals(stored));
    });

    test('a read_only fill target is refused on a dry run for the same '
        'reason', () async {
      final r = await fill(const {'/ro': '"x"'}, dryRun: true);
      expect(r.failure?.code, AisetErrorCode.forbidden);
      expect(r.failure!.message, contains('fill policy'));
    });

    test('the §12 boundary trio at a fill target: secret WITH editSecret stores, '
        'and the ordinary secret gate still guards the write', () async {
      final r = await fill(const {'/tok': '"HOSTSECRET"'});
      expect(r.stored, isTrue, reason: '${r.failure?.code} ${r.failure?.detail}');
      expect(r.filledFromHost, equals(['/tok']));
      expect(box.storage.text, contains('tok: "HOSTSECRET"'));
    });

    test('the boundary rules hold for the declared-default pass too, and the '
        'whole policy is refused rather than silently skipped', () async {
      // `ro` is `read_only` AND declares a default, and the incoming
      // document omits it. The pass may not materialize the value even
      // though it is the descriptor's own — a write into a
      // read_only position is FORBIDDEN whatever its source — and the
      // call refuses instead of quietly leaving the node absent.
      const roDefaulted = '''
{ descriptor_version: "1.0", root: { type: "object",
    children: { a: { type: "int", minimum: 0, maximum: 100, apply: "live" },
                req: { type: "int", required: true, apply: "live" },
                ro: { type: "string", read_only: true, max_length: 64,
                      apply: "live", default: "RO-TOPSECRET" } } } }
''';
      const clean = '{ a: 1, req: 7 }';
      final a = harness(initialText: clean, descriptorSource: roDefaulted);
      final r = await a.service.importDocument(doc, clean,
          principal: actor,
          mode: ImportMode.replaceDocument,
          fillMissing: const <String, String>{});
      expect(r.failure?.code, AisetErrorCode.forbidden);
      expect(r.failure?.detail, equals('Path \'/ro\' is read-only'));
      expect(a.storage.text, equals(clean));
      // The text-form refusal never names the default value.
      expect('${r.failure?.message} ${r.failure?.detail}', isNot(contains('RO-TOPSECRET')));
    });

    test('a refused fill is audited as one rejection and notifies nobody',
        () async {
      final r = await fill(const {'/ro': '"x"'});
      expect(r.stored, isFalse);
      final rejections = box.audit.where((e) => e['name'] == 'rejected').toList();
      expect(rejections, hasLength(1));
      expect(rejections.single['code'], AisetErrorCode.forbidden);
      expect(rejections.single['detail'], equals('Path \'/ro\' is read-only'));
      // The policy wrote nothing, so no write
      // was audited and no notification was prepared.
      expect(box.audit.map((e) => e['name']), isNot(contains('operations')));
    });

    test('a preview refuses the same way and writes nothing', () async {
      final r = await fill(const {'/ro': '"x"'}, dryRun: true);
      expect(r.failure?.code, AisetErrorCode.forbidden);
      expect(box.storage.text, equals(stored));
    });
  });

  group('review binding: the policy digest', () {
    test('a preview under one policy confirmed under another is refused and stores '
        'nothing', () async {
      final a = harness();
      final preview = await a.service.importDocument(doc, incoming(','),
          principal: actor,
          mode: ImportMode.replaceDocument,
          fillMissing: const {'/s': '"1"'},
          dryRun: true);
      expect(preview.review!.policyDigest, isNotNull);
      final moved = await a.service.importDocument(doc, incoming(','),
          principal: actor, mode: ImportMode.replaceDocument, review: preview.review);
      expect(moved.stored, isFalse);
      expect(moved.failure?.code, AisetErrorCode.badRequest);
      expect(moved.failure!.message, contains('policy'));
      expect(a.storage.text, equals(stored));
      // And the same under a DIFFERENT non-default policy.
      final other = await a.service.importDocument(doc, incoming(','),
          principal: actor,
          mode: ImportMode.replaceDocument,
          unknownNodes: ImportUnknownNodes.keep,
          review: preview.review);
      expect(other.stored, isFalse);
      expect(other.failure?.code, AisetErrorCode.badRequest);
      expect(a.storage.text, equals(stored));
    });

    test('a preview under the DEFAULT policy confirmed under a policy is refused',
        () async {
      final a = harness();
      final preview = await a.service.importDocument(doc, incoming(','),
          principal: actor, mode: ImportMode.replaceDocument, dryRun: true);
      expect(preview.review!.policyDigest, isNull, reason: 'no policy, no digest');
      final moved = await a.service.importDocument(doc, incoming(','),
          principal: actor,
          mode: ImportMode.replaceDocument,
          unknownNodes: ImportUnknownNodes.drop,
          review: preview.review);
      expect(moved.stored, isFalse);
      expect(moved.failure?.code, AisetErrorCode.badRequest);
      expect(a.storage.text, equals(stored));
    });

    test('a pre-feature token (no digest) still confirms through the default '
        'policy, and is refused against a policy confirmation', () async {
      final a = harness();
      // A document the DEFAULT policy accepts, so a pre-feature host
      // really did get a review to buffer.
      final source = incoming(',');
      final preview = await a.service.importDocument(doc, source,
          principal: actor, mode: ImportMode.replaceDocument, dryRun: true);
      expect(preview.review!.policyDigest, isNull);
      // The token a pre-feature host would have buffered: the same
      // base/incoming/candidate, no mode, no digest.
      final legacy = AisetImportReview(
          base: preview.review!.base,
          incomingSourceRevision: preview.review!.incomingSourceRevision,
          candidateDigest: preview.review!.candidateDigest);
      final ok = await a.service.importDocument(doc, source,
          principal: actor, mode: ImportMode.replaceDocument, review: legacy);
      expect(ok.stored, isTrue, reason: '${ok.failure?.code} ${ok.failure?.detail}');
      expect(ok.keptUndeclared, isEmpty);
      expect(ok.droppedUndeclared, isEmpty);

      // The same token presented to a confirmation that PASSED a policy is a
      // caller error: the review bound no policy, so this is not the
      // import the user reviewed.
      final b = harness();
      final refused = await b.service.importDocument(doc, source,
          principal: actor,
          mode: ImportMode.replaceDocument,
          unknownNodes: ImportUnknownNodes.keep,
          review: legacy);
      expect(refused.stored, isFalse);
      expect(refused.failure?.code, AisetErrorCode.badRequest);
      expect(refused.failure!.message, contains('policy'));
      expect(b.storage.text, equals(stored));
    });

    test('consistent digests commit normally, and the map content is '
        'bound pointer by pointer', () async {
      final a = harness();
      final preview = await a.service.importDocument(doc, incoming(','),
          principal: actor,
          mode: ImportMode.replaceDocument,
          fillMissing: const {'/s': '"1"', '/nodefault': '"n"'},
          dryRun: true);
      final same = await a.service.importDocument(doc, incoming(','),
          principal: actor,
          mode: ImportMode.replaceDocument,
          fillMissing: const {'/nodefault': '"n"', '/s': '"1"'},
          review: preview.review);
      expect(same.stored, isTrue, reason: '${same.failure?.code} ${same.failure?.detail}');
      expect(same.filledFromHost, equals(['/nodefault', '/s']));

      final b = harness();
      final changedValue = await b.service.importDocument(doc, incoming(','),
          principal: actor,
          mode: ImportMode.replaceDocument,
          fillMissing: const {'/s': '"2"', '/nodefault': '"n"'},
          review: preview.review);
      expect(changedValue.stored, isFalse);
      expect(changedValue.failure?.code, AisetErrorCode.badRequest);
      expect(b.storage.text, equals(stored));
    });

    test('the digest is deterministic and content-sensitive', () {
      final a = AisetImportPolicyDigest.of(
          unknownNodes: ImportUnknownNodes.reject, fillMissing: const {'/a': '1'});
      final b = AisetImportPolicyDigest.of(
          unknownNodes: ImportUnknownNodes.reject, fillMissing: const {'/a': '2'});
      final c = AisetImportPolicyDigest.of(unknownNodes: ImportUnknownNodes.drop);
      expect(a, isNotNull);
      expect(a, isNot(equals(b)), reason: 'a different value text is a different policy');
      expect(a, isNot(equals(c)));
      expect(
          AisetImportPolicyDigest.of(
              unknownNodes: ImportUnknownNodes.reject, fillMissing: const {'/a': '1', '/b': '2'}),
          equals(AisetImportPolicyDigest.of(
              unknownNodes: ImportUnknownNodes.reject, fillMissing: const {'/b': '2', '/a': '1'})),
          reason: 'insertion order must not move the digest');
    });

    test('INJECTIVITY (P2-01): the digest of every policy × '
        'map-presence combination is distinct, and only `reject` with no map '
        'is null', () {
      // A rendering of the map's ENTRIES alone cannot tell `{}` from
      // `null` — both render as no entries — yet `{}` switches the
      // declared-default pass ON and `null` leaves it OFF
      // (_ImportPolicyRun.inactive). The two calls therefore store
      // different bytes, so binding the map's PRESENCE explicitly is
      // what makes "commit what you reviewed" hold for the
      // map-vs-no-map boundary and not only for the map's content.
      final seen = <String, String>{};
      for (final unknownNodes in ImportUnknownNodes.values) {
        for (final map in <Map<String, String>?>[null, const <String, String>{}]) {
          final digest =
              AisetImportPolicyDigest.of(unknownNodes: unknownNodes, fillMissing: map);
          final label = '${unknownNodes.label} × ${map == null ? 'absent' : '{}'}';
          if (unknownNodes == ImportUnknownNodes.reject && map == null) {
            // The one intentional collision: the shipped call shape, so a
            // pre-feature token (which carries no digest) agrees with a default
            // confirmation.
            expect(digest, isNull, reason: label);
            continue;
          }
          expect(digest, isNotNull, reason: label);
          expect(seen[digest!], isNull,
              reason: '$label collides with ${seen[digest]}');
          seen[digest] = label;
        }
      }
      expect(seen, hasLength(5), reason: '3 modes × {absent, {}} minus the default shape');
    });

    test('a preview reviewed with an EMPTY fill map is refused when the '
        'confirmation omits the map (drop, replace): the default pass is '
        'not silently turned off', () async {
      // The two calls store DIFFERENT bytes: the previewed
      // one materializes the declared default of `/s`, the
      // map-less confirmation does not. A replay of the
      // preview token under the other presence would be
      // a write of bytes the review never saw.
      final src = '{ a: 1, req: 7, ro: "RO-TOPSECRET", kon: "fixed", junk: 1 }';
      final a = harness();
      final preview = await a.service.importDocument(doc, src,
          principal: actor,
          mode: ImportMode.replaceDocument,
          unknownNodes: ImportUnknownNodes.drop,
          fillMissing: const <String, String>{},
          dryRun: true);
      expect(preview.filledFromDefault, contains('/s'));
      expect(preview.review!.policyDigest, isNotNull);
      final moved = await a.service.importDocument(doc, src,
          principal: actor,
          mode: ImportMode.replaceDocument,
          unknownNodes: ImportUnknownNodes.drop,
          review: preview.review);
      expect(moved.stored, isFalse);
      expect(moved.failure?.code, AisetErrorCode.badRequest);
      expect(moved.failure!.message, contains('policy'));
      expect(a.storage.text, equals(stored));
      // The same token replayed with the map present commits, and
      // the stored bytes are the reviewed candidate.
      final same = await a.service.importDocument(doc, src,
          principal: actor,
          mode: ImportMode.replaceDocument,
          unknownNodes: ImportUnknownNodes.drop,
          fillMissing: const <String, String>{},
          review: preview.review);
      expect(same.stored, isTrue, reason: '${same.failure?.code} ${same.failure?.detail}');
      expect(same.filledFromDefault, contains('/s'));
      expect(a.storage.text, isNot(contains('junk')));
    });

    test('the REVERSE direction: a preview with no map is refused when the '
        'confirmation supplies one (drop, replace)', () async {
      final src = '{ a: 1, req: 7, ro: "RO-TOPSECRET", kon: "fixed", junk: 1 }';
      final a = harness();
      final preview = await a.service.importDocument(doc, src,
          principal: actor,
          mode: ImportMode.replaceDocument,
          unknownNodes: ImportUnknownNodes.drop,
          dryRun: true);
      expect(preview.filledFromDefault, isEmpty, reason: 'no map, no default pass');
      final moved = await a.service.importDocument(doc, src,
          principal: actor,
          mode: ImportMode.replaceDocument,
          unknownNodes: ImportUnknownNodes.drop,
          fillMissing: const <String, String>{},
          review: preview.review);
      expect(moved.stored, isFalse);
      expect(moved.failure?.code, AisetErrorCode.badRequest);
      expect(a.storage.text, equals(stored));
    });

    test('the empty-map binding also holds for `keep` and for `merge`',
        () async {
      final src = '{ a: 1, req: 7, ro: "RO-TOPSECRET", kon: "fixed", junk: 1 }';
      for (final mode in ImportMode.values) {
        final a = harness();
        final preview = await a.service.importDocument(doc, src,
            principal: actor,
            mode: mode,
            unknownNodes: ImportUnknownNodes.keep,
            fillMissing: const <String, String>{},
            dryRun: true);
        expect(preview.review!.policyDigest, isNotNull);
        final dropped = await a.service.importDocument(doc, src,
            principal: actor,
            mode: mode,
            unknownNodes: ImportUnknownNodes.keep,
            review: preview.review);
        expect(dropped.stored, isFalse, reason: '${mode.label}: {} → absent');
        expect(dropped.failure?.code, AisetErrorCode.badRequest, reason: mode.label);

        final other = harness();
        final absent = await other.service.importDocument(doc, src,
            principal: actor,
            mode: mode,
            unknownNodes: ImportUnknownNodes.keep,
            dryRun: true);
        final supplied = await other.service.importDocument(doc, src,
            principal: actor,
            mode: mode,
            unknownNodes: ImportUnknownNodes.keep,
            fillMissing: const <String, String>{},
            review: absent.review);
        expect(supplied.stored, isFalse, reason: '${mode.label}: absent → {}');
        expect(supplied.failure?.code, AisetErrorCode.badRequest, reason: mode.label);
        expect(other.storage.text, equals(stored));
      }
    });

    test('the token envelope carries the digest and no value', () async {
      final a = harness();
      final r = await a.service.importDocument(doc, incoming(','),
          principal: actor,
          mode: ImportMode.replaceDocument,
          fillMissing: const {'/s': '"given"'},
          dryRun: true);
      expect(r.review!.toMap()['policy'], r.review!.policyDigest);
      expect(r.review!.toMap().toString(), isNot(contains('given')));
    });
  });

  group('the policy parameters do not disturb the rest of §12', () {
    test('a `preserveLocalSecrets` replacement still refuses with BAD_REQUEST '
        'before any policy work (S-P1-06 holds)', () async {
      final a = harness();
      final r = await a.service.importDocument(doc, incoming(','),
          principal: actor,
          mode: ImportMode.replaceDocument,
          preserveLocalSecrets: true,
          unknownNodes: ImportUnknownNodes.drop,
          fillMissing: const {'/s': '"x"'});
      expect(r.stored, isFalse);
      expect(r.failure?.code, AisetErrorCode.badRequest);
      expect(r.failure!.message, contains('preserveLocalSecrets'));
    });

    test('the permission gate still comes first, and a policy adds no '
        'permission of its own', () async {
      // §12: "Import grants no additional permissions". A principal with
      // `write` and no `validate` still reaches the reused validation
      // primitive on a principal with `validate` ADDED — the shipped
      // behavior — and a principal without `write` is refused before any
      // policy work.
      final a = harness();
      final writer = await a.service.importDocument(doc, incoming(','),
          principal: Principal('x', {AisetPermission.write}),
          mode: ImportMode.replaceDocument,
          unknownNodes: ImportUnknownNodes.drop,
          fillMissing: const {'/s': '"x"'});
      expect(writer.stored, isTrue,
          reason: '${writer.failure?.code} ${writer.failure?.detail}');
      expect(writer.filledFromHost, equals(['/s']));

      final noWrite = await a.service.importDocument(doc, incoming(','),
          principal: Principal('y', {AisetPermission.validate}),
          unknownNodes: ImportUnknownNodes.drop);
      expect(noWrite.failure?.code, AisetErrorCode.forbidden);
      expect(noWrite.failure!.message, contains(AisetPermission.write));

      // A fill into a secret still needs `editSecret` on the CALLER;
      // holding `write` is not enough.
      final noSecret = await a.service.importDocument(doc, incoming(','),
          principal: Principal('z', {AisetPermission.write, AisetPermission.readSecret}),
          mode: ImportMode.replaceDocument,
          fillMissing: const {'/tok': '"HOSTSECRET"'});
      expect(noSecret.failure?.code, AisetErrorCode.secretAccessDenied);
    });

    test('the revision CAS still guards a policy commit', () async {
      final a = harness();
      final preview = await a.service.importDocument(doc, incoming(', unknown: 5'),
          principal: actor,
          mode: ImportMode.replaceDocument,
          unknownNodes: ImportUnknownNodes.drop,
          dryRun: true);
      // An ordinary write moves the store under the review.
      final pair = await a.service.revisionPair(doc, principal: actor);
      await a.service.applyOperations(
        doc,
        [AisetOperation(kind: AisetOperationKind.set, path: '/a', valueText: '3')],
        expected: pair,
        principal: actor,
      );
      final stale = await a.service.importDocument(doc, incoming(', unknown: 5'),
          principal: actor,
          mode: ImportMode.replaceDocument,
          unknownNodes: ImportUnknownNodes.drop,
          review: preview.review);
      expect(stale.stored, isFalse);
      expect(stale.failure?.code, AisetErrorCode.revisionConflict);
    });

    test('a merged drop names the removed stored key in the write\'s change '
        'paths, so its apply policy is asked about (the R2-04 rule)', () async {
      final a = harness(
          initialText: '{ a: 1, req: 7, legacy: 9, ro: "RO-TOPSECRET", kon: "fixed" }');
      final r = await a.service.importDocument(
          doc, '{ a: 1, req: 7, ro: "RO-TOPSECRET", kon: "fixed" }',
          principal: actor, unknownNodes: ImportUnknownNodes.drop);
      expect(r.stored, isTrue, reason: '${r.failure?.code} ${r.failure?.detail}');
      expect(r.droppedUndeclared, equals(['/legacy']));
      // The deleted position is a change path of the
      // commit, exactly as a replacement's omitted key is.
      expect(r.write!.changedPaths, contains('/legacy'));
    });

    test('the reported pointer lists are UNMODIFIABLE (parity with the '
        'import diff)', () async {
      final a = harness();
      final r = await a.service.importDocument(doc, incoming(', junk: 5'),
          principal: actor,
          mode: ImportMode.replaceDocument,
          unknownNodes: ImportUnknownNodes.keep);
      expect(r.stored, isTrue);
      for (final list in [
        r.droppedUndeclared,
        r.keptUndeclared,
        r.filledFromHost,
        r.filledFromDefault,
      ]) {
        expect(() => list.add('/x'), throwsUnsupportedError,
            reason: 'a result list a host can mutate is not '
                'a report');
      }
    });

    test('the drop keeps the undeclared key OUT of the candidate projection the '
        'host sees', () async {
      final a = harness();
      final r = await a.service.importDocument(doc, incoming(', unknown: 5'),
          principal: actor,
          mode: ImportMode.replaceDocument,
          unknownNodes: ImportUnknownNodes.drop,
          dryRun: true);
      expect(r.candidateText, isNot(contains('unknown')));
      expect(r.diff.added, isEmpty);
      expect(r.diff.removed, isEmpty);
    });
  });
}
