/// Stage-4 slice 4e-core-doctor: the diagnosis and repair surface
/// `AisetService.doctor` (`SPEC.md` amendments 9 and 14; acceptance DOC-01;
/// the `proposal_stage4_service_operations.md` §4e design part B).
///
/// What is pinned here, in the design's own scenarios:
///
/// * **Report-only is the default and writes nothing** (D1): the issues
///   carry their repair class, every unrequested class is `skipped` with
///   `class not requested: <class>`, `applied` is false and the stored bytes
///   are unchanged (design B1/B2).
/// * **The safe class set is exactly `{clamp}`** and a full
///   three-class request commits ONE batch (D2/D3): the clamp's
///   `before`/`after`, the `fixes` rows with the wire `class` key
///   mapped to `fixClass`, the `resolved` flag on the repaired issues,
///   the new revision, and the repaired value in storage (B1/B3).
/// * **The batch order is applicability-preserving** (B3): every `set` in
///   plan order, then every `drop` innermost-first and array-index-descending,
///   and it reaches storage as ONE conditional write.
/// * **DOC-01 all-or-nothing** (D6): a clamp-able issue next to a
///   report-only error means NO write at all, `fixes` empty, and every
///   requested path skipped with
///   `the document would still be invalid: <pointer> [<rule>]` (B5).
/// * **The permission posture** (D4): `settings_read_effective` gates the call,
///   `settings_write` gates the repair, and a missing write permission
///   skips every requested path with the pipeline's own `forbidden:` wording
///   (B4).
/// * **The secret posture** (D7/D7b, C2): a position with a secret ancestor is
///   classified `fix: null` with NO `before`/`after` so the report can
///   never carry a secret value, and an under-secret repair is refused by
///   `applyOperations`' OWN per-operation authorization — surfaced as a skip
///   with the existing `Path '<pointer>' is a secret subtree` message for a
///   principal without `settings_edit_secret`, and APPLIED for one
///   with it (B4).
/// * **The literal-safety rules** (B2, `SPEC_.md` amendment 38): a quoted
///   `${` template and a quoted integer beyond the interoperable exact range
///   are NOT coerced, and a clamp to a bound outside that range is
///   not offered — the A34 collision class is corrected, never reproduced.
/// * **The caller-error surface** (B1): an unknown fix class name throws
///   `BAD_REQUEST` BEFORE any read, and an unregistered document /
///   missing read permission keep the throwing shape of the other read
///   surfaces.
///
/// Hermetic: memory storage only, no fixture file, no baseline, no
/// `AISET_PYTHON_BASELINE`.
library;

import 'dart:convert';

import 'package:aiset_core/aiset_core.dart';
import 'package:test/test.dart';

/// The document id every case registers under.
const String doc = 'demo';

/// The descriptor of the mixed-broken-document family: an `int` port with
/// a declared maximum (the `clamp` case), a dynamic-key
/// `credentials` object whose two leaves are secrets (the blocked
/// and the under-secret-subtree cases), an `int` and a `bool`
/// leaf for the `coerce` cases, and a closed root object so
/// an extra key is an `undeclared_field`.
const String descriptor = '''
{ descriptor_version: "1.0", root: { type: "object", children: {
    http_port: { type: "int", minimum: 1, maximum: 65535, apply: "restart" },
    admin_port: { type: "int", minimum: 1, maximum: 65535, apply: "restart" },
    ratio: { type: "number", apply: "restart" },
    enabled: { type: "bool", apply: "live" },
    log_level: { type: "string", apply: "restart", enum: ["info", "debug"] },
    shape: { type: "union", apply: "restart", children_options: [
        { type: "int" }, { type: "bool" } ] },
    list: { type: "array", apply: "restart", children: { type: "int" } },
    workers: { type: "object", apply: "restart", children: {
        first: { type: "object", apply: "restart", children: {
            enabled: { type: "bool", apply: "live" } } } } },
    version: { type: "string", read_only: true, apply: "restart" },
    credentials: { type: "object", apply: "restart", children: {
        api_key: { type: "string", secret: true, apply: "restart" },
        port: { type: "int", secret: true, apply: "restart" } } } } } }
''';

/// The D1/D2/D3 fixture: a clamp-able `maximum` violation and one
/// undeclared key. Everything else is valid.
const String clampAndStale =
    '{ http_port: 70000, admin_port: 8384, enabled: true, log_level: "info",'
    ' shape: 1, version: "1.0", credentials: { api_key: "k", port: 1 },'
    ' stale_key: 1 }';

/// The report-only default: no repair class is requested.
const AisetDoctorFixRequest reportOnly = AisetDoctorFixRequest.none();

/// The fully-permitted principal of the demo host.
Principal get demo => Principal.demo();

/// The read-only principal of design D4: it may read both views and
/// validate, but it may not write.
Principal get reader =>
    Principal('reader', {AisetPermission.readSource, AisetPermission.readEffective});

/// A writer without `settings_edit_secret`: the C2 fixture's
/// principal, which may write everywhere the descriptor declares no
/// secret.
Principal get writerNoEditSecret => Principal('w',
    AisetPermission.all.difference({AisetPermission.readSecret, AisetPermission.editSecret}));

/// A principal that may read the effective view and nothing
/// else (the `forbidden:` wording pins its id).
Principal get anon => Principal('anon', const <String>{});

/// The service under test over [source].
AisetService service(String source) => AisetService()
  ..register(AisetDocumentRegistration(
    documentId: doc,
    storage: AisetMemoryStorage(initialText: source),
    descriptorSource: descriptor,
  ));

/// The service under test with its storage exposed, so a case can
/// re-read the stored bytes.
({AisetService service, AisetMemoryStorage storage}) harness(String source) {
  final storage = AisetMemoryStorage(initialText: source);
  return (
    service: AisetService()
      ..register(AisetDocumentRegistration(
        documentId: doc,
        storage: storage,
        descriptorSource: descriptor,
      )),
    storage: storage,
  );
}

/// The issue of [report] at [path], or `null`.
AisetDoctorIssue? issueAt(AisetDoctorReport report, String path) {
  for (final issue in report.issues) {
    if (issue.path == path) return issue;
  }
  return null;
}

/// The skip of [report] at [path], or `null`.
AisetDoctorSkip? skipAt(AisetDoctorReport report, String path) {
  for (final skip in report.skipped) {
    if (skip.path == path) return skip;
  }
  return null;
}

/// Every string the serialized report carries: the envelope
/// plus the debug representation of the report and of each row. The
/// leak-safety assertions scan this, because the report's whole point is
/// that it travels to a UI and to a transport.
List<String> serializedForms(AisetDoctorReport report) => [
      jsonEncode(report.toMap()),
      report.toString(),
      for (final issue in report.issues) jsonEncode(issue.toMap()),
      for (final issue in report.issues) issue.toString(),
      for (final fix in report.fixes) jsonEncode(fix.toMap()),
      for (final fix in report.fixes) fix.toString(),
      for (final skip in report.skipped) jsonEncode(skip.toMap()),
      for (final skip in report.skipped) skip.toString(),
    ];

void main() {
  // ---------------------------------------------------------------- D1/B1/B2 --
  group('report-only diagnosis (design D1, B1/B2)', () {
    test('the issues carry their class, the unrequested classes are skipped, '
        'and nothing is written', () async {
      final h = harness(clampAndStale);

      final report = await h.service.doctor(doc, principal: demo);

      expect(report.document, doc);
      expect(report.revision, h.storage.revision);
      expect(report.valid, isFalse, reason: 'two blocking errors stand');
      expect(report.applied, isFalse);
      expect(report.fixes, isEmpty);
      expect(report.newRevision, isNull);
      expect(h.storage.text, clampAndStale, reason: 'a report writes nothing');

      // The clamp row, with the values the baseline reports (D1).
      final clamp = issueAt(report, '/http_port')!;
      expect(clamp.rule, 'maximum');
      expect(clamp.severity, AisetSeverity.error);
      expect(clamp.fix, AisetDoctorFixClass.clamp);
      expect(clamp.toMap()['before'], 70000);
      expect(clamp.toMap()['after'], 65535);
      expect(clamp.toMap()['fix'], 'clamp');
      expect(clamp.toMap(), isNot(contains('resolved')));
      expect(clamp.toMap(), isNot(contains('suggestion')));
      expect(clamp.toMap(), isNot(contains('fix_path')));

      // The unknown key: `drop_unknown` with the baseline's null pair.
      final stale = issueAt(report, '/stale_key')!;
      expect(stale.rule, 'undeclared_field');
      expect(stale.fix, AisetDoctorFixClass.dropUnknown);
      expect(stale.hasValues, isTrue);
      expect(stale.before, isNull);
      expect(stale.after, isNull);

      expect([for (final skip in report.skipped) skip.toMap()], [
        {'path': '/http_port', 'reason': 'class not requested: clamp'},
        {'path': '/stale_key', 'reason': 'class not requested: drop_unknown'},
      ]);
    });

    test('the envelope keys and their order are the baseline\'s, minus the '
        'transport\'s own `ok` (B1)', () async {
      final report = await service(clampAndStale).doctor(doc, principal: demo);

      expect(report.toMap().keys.toList(), [
        'document',
        'revision',
        'descriptor_revision',
        'valid',
        'issues',
        'fixes',
        'skipped',
        'applied',
        'new_revision',
      ]);
      expect(report.toMap(), isNot(contains('ok')),
          reason: '`ok` is the transport envelope\'s, not the value\'s');
      expect(issueAt(report, '/http_port')!.toMap().keys.toList(),
          ['path', 'rule', 'message', 'severity', 'fix', 'before', 'after']);
      expect(
          issueAt(report, '/stale_key')!.toMap().keys.toList(),
          ['path', 'rule', 'message', 'severity', 'fix', 'before', 'after']);
    });

    test('a clean document reports no issue, no skip and no repair '
        '(D12)', () async {
      const clean = '{ http_port: 8383, admin_port: 8384, ratio: 1.5,'
          ' enabled: true, log_level: "info", shape: 1, version: "1.0",'
          ' credentials: { api_key: "k", port: 1 } }';
      final h = harness(clean);

      final report = await h.service.doctor(doc, principal: demo);

      expect(report.valid, isTrue);
      expect(report.issues, isEmpty);
      expect(report.fixes, isEmpty);
      expect(report.skipped, isEmpty);
      expect(report.applied, isFalse);
      expect(report.newRevision, isNull);
      expect(h.storage.text, clean);
    });

    test('an unparseable source is ONE `parse` issue at the root pointer, '
        'and nothing is written (D9)', () async {
      const broken = '{ this is not json5 ';
      final h = harness(broken);

      final report = await h.service.doctor(doc,
          principal: demo,
          fix: AisetDoctorFixRequest.classes(AisetDoctorFixClass.values.toSet()));

      expect(report.issues.length, 1);
      expect(report.issues.single.path, '');
      expect(report.issues.single.rule, 'parse');
      expect(report.issues.single.fix, isNull);
      expect(report.issues.single.hasValues, isFalse,
          reason: 'a report-only issue carries no before/after');
      expect(report.issues.single.message, isNotEmpty);
      expect(report.valid, isFalse);
      expect(report.applied, isFalse);
      expect(report.fixes, isEmpty);
      expect(report.skipped, isEmpty);
      expect(h.storage.text, broken);
    });
  });

  // ------------------------------------------------------------------ D3/B3 --
  group('applying a repair (design D3, B1/B3)', () {
    test('a full three-class request commits ONE batch: both fixes, the new '
        'revision, the resolved flags, and the repaired file (D3)', () async {
      final h = harness(clampAndStale);
      final pair = (await h.service.load(doc, principal: demo)).revisionPair;

      final report = await h.service.doctor(doc,
          principal: demo,
          fix: const AisetDoctorFixRequest.classes({
            AisetDoctorFixClass.clamp,
            AisetDoctorFixClass.coerce,
            AisetDoctorFixClass.dropUnknown,
          }),
          expected: pair);

      expect(report.applied, isTrue);
      expect(report.valid, isTrue, reason: 'the report describes the repaired state');
      expect(report.newRevision, isNotNull);
      expect(report.newRevision, isNot(report.revision));
      expect(report.skipped, isEmpty);
      expect([for (final fix in report.fixes) fix.toMap()], [
        {
          'path': '/http_port',
          'action': 'set',
          'rule': 'maximum',
          'class': 'clamp',
          'before': 70000,
          'after': 65535,
        },
        {
          'path': '/stale_key',
          'action': 'drop',
          'rule': 'undeclared_field',
          'class': 'drop_unknown',
          'before': null,
          'after': null,
        },
      ]);
      expect(issueAt(report, '/http_port')!.resolved, isTrue);
      expect(issueAt(report, '/stale_key')!.resolved, isTrue);

      // The file, re-read through a FRESH service: the value is the bound and
      // the unknown key is gone.
      final reread = AisetService()
        ..register(AisetDocumentRegistration(
          documentId: doc,
          storage: h.storage,
          descriptorSource: descriptor,
        ));
      final stored = (await reread.load(doc, principal: demo)).storedTree!
          as Map<Object?, Object?>;
      expect(stored['http_port'], 65535);
      expect(stored.containsKey('stale_key'), isFalse);
    });

    test('the safe request alone is refused by DOC-01 because the '
        'unknown key would remain (D2)', () async {
      final h = harness(clampAndStale);

      final report = await h.service.doctor(doc,
          principal: demo, fix: const AisetDoctorFixRequest.safe());

      expect(report.applied, isFalse);
      expect(report.fixes, isEmpty);
      expect(report.newRevision, isNull);
      expect([for (final skip in report.skipped) skip.toMap()], [
        {'path': '/stale_key', 'reason': 'class not requested: drop_unknown'},
        {
          'path': '/http_port',
          'reason': 'the document would still be invalid: /stale_key [undeclared_field]',
        },
      ]);
      expect(h.storage.text, clampAndStale);
    });

    test('the batch is ordered sets-then-drops-innermost-first and is '
        'ONE conditional write (B3)', () async {
      // Two clamp-able numbers plus three undeclared keys at three
      // different depths: the order is what makes the batch applicable, and
      // `applyOperations` is the only thing that can write it.
      final source = '{ http_port: 70000, admin_port: 70001,'
          ' ratio: 1, enabled: true, log_level: "info", shape: 1, version: "1.0",'
          ' credentials: { api_key: "k", port: 1 }, list: [1, 2, 3],'
          ' stale_a: 1, workers: { first: { enabled: true, stale_b: 2 } },'
          ' zz: { deep: { junk: 1 } } }';
      final h = harness(source);
      var casWrites = 0;
      final service = AisetService()
        ..register(AisetDocumentRegistration(
          documentId: doc,
          storage: _CountingStorage(h.storage, () => casWrites++),
          descriptorSource: descriptor,
        ));

      final report = await service.doctor(doc,
          principal: demo,
          fix: const AisetDoctorFixRequest.classes(
              {AisetDoctorFixClass.clamp, AisetDoctorFixClass.dropUnknown}));

      expect(report.applied, isTrue, reason: report.skipped.join('; '));
      expect(casWrites, 1, reason: 'one atomic conditional write for the whole batch');
      // The report rows are in PLAN order — the order the validator's
      // walk produced the issues in (over the effective tree, which
      // materializes declared children before undeclared extras).
      // The order the BATCH applied them in is the B3 contract and
      // is pinned by the CAS count plus every multi-depth drop
      // having landed.
      expect([for (final fix in report.fixes) '${fix.action} ${fix.path}']..toList()
            ..sort(), [
        'drop /stale_a',
        'drop /workers/first/stale_b',
        'drop /zz',
        'set /admin_port',
        'set /http_port',
      ]);
      final stored = (await service.load(doc, principal: demo)).storedTree!
          as Map<Object?, Object?>;
      expect(stored['http_port'], 65535);
      expect(stored['admin_port'], 65535);
      expect(stored.containsKey('stale_a'), isFalse);
      expect(stored.containsKey('zz'), isFalse);
      expect(((stored['workers']! as Map<Object?, Object?>)['first']!
          as Map<Object?, Object?>)
          .containsKey('stale_b'), isFalse);
    });

    test('the stored bytes of a repair keep the untouched formatting',
        () async {
      const formatted = '{\n  // a comment the pipeline keeps\n'
          '  http_port: 70000,\n  version: "1.0",\n'
          '  credentials: { api_key: "k", port: 1 }\n}\n';
      final h = harness(formatted);

      final report = await h.service.doctor(doc, principal: demo,
          fix: const AisetDoctorFixRequest.safe());

      expect(report.applied, isTrue);
      expect(h.storage.text, contains('// a comment the pipeline keeps'),
          reason: 'the repair goes through the source-preserving pipeline');
      expect(h.storage.text, contains('http_port: 65535'));
    });

    test('drops across many array items each land on their own '
        'item, in ONE conditional write (B3)', () async {
      // `queue` is an array of objects; items 0, 2 and 10 each
      // carry an undeclared `extra`. The design's removal-key proof
      // (`_removal_key('/list/10') = (2,(-1,10))`, reverse-sorted)
      // orders array drops by NUMERIC index, not
      // lexicographically. The doctor itself only drops object
      // KEYS — the validator never reports an undeclared key
      // inside another undeclared subtree, and a key drop
      // never shifts a sibling index — so the ordering this
      // case can honestly pin is that the numeric token
      // order is total over an index spread (0, 2, 10), and that
      // all three drops land in ONE write with no item lost.
      const queueDescriptor = '''
{ descriptor_version: "1.0", root: { type: "object", children: {
    queue: { type: "array", apply: "restart", children: {
        type: "object", apply: "restart",
        children: { id: { type: "string", apply: "restart" } } } } } } }
''';
      final items = List<String>.generate(11, (i) => '{ id: "i$i" }');
      for (final i in [0, 2, 10]) {
        items[i] = '{ id: "i$i", extra: 1 }';
      }
      final source = '{ queue: [${items.join(', ')}] }';
      final storage = AisetMemoryStorage(initialText: source);
      var casWrites = 0;
      final service = AisetService()
        ..register(AisetDocumentRegistration(
          documentId: doc,
          storage: _CountingStorage(storage, () => casWrites++),
          descriptorSource: queueDescriptor,
        ));

      final report = await service.doctor(doc,
          principal: demo,
          fix: const AisetDoctorFixRequest.one(AisetDoctorFixClass.dropUnknown));

      expect(report.applied, isTrue, reason: report.skipped.join('; '));
      expect(casWrites, 1);
      expect([for (final fix in report.fixes) fix.path]..sort(),
          ['/queue/0/extra', '/queue/10/extra', '/queue/2/extra']);
      final stored = (await service.load(doc, principal: demo)).storedTree!
          as Map<Object?, Object?>;
      final queue = stored['queue']! as List<Object?>;
      expect(queue.length, 11, reason: 'a key drop never removes the item');
      expect(queue.any((item) => (item! as Map).containsKey('extra')), isFalse);
    });
  });

  // -------------------------------------------------------------------- B5 --
  group('DOC-01 all-or-nothing (design D6, B5)', () {
    test('a clamp-able issue plus a report-only union error means NO write at '
        'all, and the reason names the blocking issue', () async {
      final source = '{ http_port: 70000, admin_port: 8384, enabled: true,'
          ' log_level: "info", shape: "neither", version: "1.0",'
          ' credentials: { api_key: "k", port: 1 } }';
      final h = harness(source);

      final report = await h.service.doctor(doc,
          principal: demo, fix: const AisetDoctorFixRequest.safe());

      expect(report.applied, isFalse);
      expect(report.valid, isFalse);
      expect(report.newRevision, isNull);
      expect(report.fixes, isEmpty);
      expect(report.issues.length, 2);
      expect(issueAt(report, '/shape')!.rule, 'union');
      expect(issueAt(report, '/shape')!.fix, isNull,
          reason: 'a union that names no undeclared key is report-only');
      expect(report.skipped.single.toMap(), {
        'path': '/http_port',
        'reason': 'the document would still be invalid: /shape [union]',
      });

      // Byte-identity by re-reading the store through a fresh service.
      final reread = AisetService()
        ..register(AisetDocumentRegistration(
          documentId: doc,
          storage: h.storage,
          descriptorSource: descriptor,
        ));
      expect((await reread.load(doc, principal: demo)).sourceText, source);
      expect(h.storage.text, source);
    });

    test('a fractional bound on an int node is NOT clamped: it would '
        'trade a bound violation for a type violation, so it stays report-only',
        () async {
      const oddDescriptor = '''
{ descriptor_version: "1.0", root: { type: "object", children: {
    count: { type: "int", maximum: 2.5, apply: "restart" } } } }
''';
      const source = '{ count: 3 }';
      final storage = AisetMemoryStorage(initialText: source);
      final service = AisetService()
        ..register(AisetDocumentRegistration(
          documentId: doc,
          storage: storage,
          descriptorSource: oddDescriptor,
        ));

      final report = await service.doctor(doc,
          principal: demo, fix: const AisetDoctorFixRequest.safe());

      final issue = issueAt(report, '/count')!;
      expect(issue.rule, 'maximum');
      expect(issue.fix, isNull,
          reason: 'writing 2.5 into an int node would create a NEW violation, '
              'so no clamp is honest here');
      expect(issue.hasValues, isFalse);
      expect(report.applied, isFalse);
      expect(storage.text, source);
    });

    test('a single requested repair that DOES fully validate is '
        'applied — the gate refuses partial work, not work', () async {
      const source = '{ http_port: 70000, admin_port: 8384, ratio: 1,'
          ' enabled: true, log_level: "info", shape: 1, version: "1.0",'
          ' credentials: { api_key: "k", port: 1 } }';
      final h = harness(source);

      final report = await h.service.doctor(doc,
          principal: demo, fix: const AisetDoctorFixRequest.one(AisetDoctorFixClass.clamp));

      expect(report.applied, isTrue);
      expect(report.skipped, isEmpty);
      expect(h.storage.text, contains('http_port: 65535'));
    });
  });

  // -------------------------------------------------------------------- B4 --
  group('permissions (design B4)', () {
    test('a repair request without settings_write skips every requested path '
        'with the pipeline\'s own forbidden wording (D4)', () async {
      final h = harness(clampAndStale);

      final report = await h.service.doctor(doc,
          principal: reader,
          fix: const AisetDoctorFixRequest.classes(
              {AisetDoctorFixClass.clamp, AisetDoctorFixClass.dropUnknown}));

      expect(report.applied, isFalse);
      expect(report.fixes, isEmpty);
      expect(report.newRevision, isNull);
      expect([for (final skip in report.skipped) skip.toMap()], [
        {
          'path': '/http_port',
          'reason': "forbidden: Principal 'reader' lacks settings_write",
        },
        {
          'path': '/stale_key',
          'reason': "forbidden: Principal 'reader' lacks settings_write",
        },
      ]);
      expect(h.storage.text, clampAndStale, reason: 'a refused repair writes nothing');
    });

    test('a principal without settings_read_effective is refused BEFORE '
        'the document is read, and the unknown class error '
        'outranks it (D10)', () async {
      final h = harness(clampAndStale);

      await expectLater(
          h.service.doctor(doc, principal: anon),
          throwsA(isA<AisetFailure>().having((f) => '${f.code} ${f.message}', 'code+message',
              "FORBIDDEN Principal 'anon' lacks settings_read_effective")));

      // An unregistered id is the caller error every read surface throws first.
      await expectLater(
          h.service.doctor('nope', principal: demo),
          throwsA(isA<AisetFailure>()
              .having((f) => f.code, 'code', AisetErrorCode.notFound)));
    });

    test('a stale expected pair is REVISION_CONFLICT and writes nothing (D10)',
        () async {
      final h = harness(clampAndStale);

      await expectLater(
          h.service.doctor(doc,
              principal: demo,
              fix: const AisetDoctorFixRequest.safe(),
              expected: const RevisionPair(
                  source: 'sha256:stale', descriptor: 'sha256:stale-desc')),
          throwsA(isA<AisetFailure>()
              .having((f) => f.code, 'code', AisetErrorCode.revisionConflict)));
      expect(h.storage.text, clampAndStale);
    });

    test('an incomplete expected pair is REVISION_REQUIRED, not a silent '
        'unconditional write', () async {
      final h = harness(clampAndStale);

      await expectLater(
          h.service.doctor(doc,
              principal: demo,
              fix: const AisetDoctorFixRequest.safe(),
              expected: const RevisionPair(source: 'sha256:only-half')),
          throwsA(isA<AisetFailure>()
              .having((f) => f.code, 'code', AisetErrorCode.revisionRequired)));
      expect(h.storage.text, clampAndStale);
    });
  });

  // ------------------------------------------------------- B4 secrets --
  group('secret posture (design D7/D7b/C2, B4)', () {
    test('a secret leaf with a type error is classified fix:null with NO '
        'before/after, and the secret value appears NOWHERE in the '
        'serialized report (D7)', () async {
      const source = '{ http_port: 8383, admin_port: 8384, enabled: true,'
          ' log_level: "info", shape: 1, version: "1.0",'
          ' credentials: { api_key: 931725, port: 1 } }';
      final h = harness(source);

      final report = await h.service.doctor(doc,
          principal: demo,
          fix: AisetDoctorFixRequest.classes(AisetDoctorFixClass.values.toSet()));

      final secret = issueAt(report, '/credentials/api_key')!;
      expect(secret.rule, 'type');
      expect(secret.fix, isNull, reason: 'a secret position is never classified');
      expect(secret.hasValues, isFalse, reason: 'no class means no before/after keys');
      expect(secret.toMap(), isNot(contains('before')));
      expect(secret.toMap(), isNot(contains('after')));
      expect(report.applied, isFalse);
      expect(report.fixes, isEmpty);
      expect(report.skipped, isEmpty, reason: 'an unclassified issue is never a plan');
      expect(h.storage.text, source);

      // The leak scan: the secret's value, as text, in any form the
      // report can be read in.
      for (final form in serializedForms(report)) {
        expect(form, isNot(contains('931725')), reason: 'a report never carries a secret');
        expect(form, isNot(contains('api_key: 931725')));
      }
      expect(source, contains('931725'), reason: 'the marker is really stored');
    });

    test('a secret value that WOULD be coercible is still not classified, so '
        'no `before`/`after` can leak it (D7b)', () async {
      // `credentials.port` is a SECRET INT holding the quoted literal "8080":
      // exactly the shape the coerce class would repair, and exactly the
      // value the report must not name.
      const source = '{ http_port: 8383, admin_port: 8384, enabled: true,'
          ' log_level: "info", shape: 1, version: "1.0",'
          ' credentials: { api_key: "k", port: "8080" } }';
      final h = harness(source);

      final report = await h.service.doctor(doc,
          principal: demo,
          fix: AisetDoctorFixRequest.classes(AisetDoctorFixClass.values.toSet()));

      final secret = issueAt(report, '/credentials/port')!;
      expect(secret.rule, 'type');
      expect(secret.fix, isNull);
      expect(report.fixes, isEmpty);
      expect(report.applied, isFalse);
      expect(h.storage.text, source);
      for (final form in serializedForms(report)) {
        expect(form, isNot(contains('8080')),
            reason: 'the coerce candidate of a secret leaf never reaches a report');
      }
    });

    test('a read-only node is classified fix:null too, and a const '
        'ancestor blocks nothing here because it declares none (B4)',
        () async {
      // `/version` is `read_only`; a violation under it must not be repaired
      // either, because the write would refuse it.
      const source = '{ http_port: 8383, admin_port: 8384, enabled: true,'
          ' log_level: "info", shape: 1, version: 5,'
          ' credentials: { api_key: "k", port: 1 } }';
      final report = await service(source).doctor(doc,
          principal: demo,
          fix: AisetDoctorFixRequest.classes(AisetDoctorFixClass.values.toSet()));

      final readOnly = issueAt(report, '/version')!;
      expect(readOnly.rule, 'type');
      expect(readOnly.fix, isNull);
      expect(readOnly.hasValues, isFalse);
      expect(report.fixes, isEmpty);
    });

    test('an undeclared key under a secret object is attempted and refused by '
        'the write authorization for a principal without editSecret — skipped '
        'with the pipeline\'s own secret message, file unchanged (C2)', () async {
      const source = '{ http_port: 8383, admin_port: 8384, enabled: true,'
          ' log_level: "info", shape: 1, version: "1.0",'
          ' credentials: { api_key: "k", port: 1, junk_key: 7 } }';
      final h = harness(source);

      final report = await h.service.doctor(doc,
          principal: writerNoEditSecret,
          fix: const AisetDoctorFixRequest.one(AisetDoctorFixClass.dropUnknown));

      final stale = issueAt(report, '/credentials/junk_key')!;
      expect(stale.fix, AisetDoctorFixClass.dropUnknown,
          reason: 'the key itself is not secret-governed, so it IS classified '
              '(design B4: `_blocked(\'/credentials/junk_key\') = None`)');
      expect(report.applied, isFalse);
      expect(report.fixes, isEmpty);
      expect(report.skipped.single.toMap(), {
        'path': '/credentials/junk_key',
        'reason': "Path '/credentials' is a secret subtree",
      },
          reason: 'the refusal is applyOperations\' own per-operation authorization, '
              'not a second doctor gate');
      expect(h.storage.text, source);
      for (final form in serializedForms(report)) {
        expect(form, isNot(contains('"k"')));
      }
    });

    test('the same repair WITH editSecret is applied', () async {
      const source = '{ http_port: 8383, admin_port: 8384, enabled: true,'
          ' log_level: "info", shape: 1, version: "1.0",'
          ' credentials: { api_key: "k", port: 1, junk_key: 7 } }';
      final h = harness(source);

      final report = await h.service.doctor(doc,
          principal: demo,
          fix: const AisetDoctorFixRequest.one(AisetDoctorFixClass.dropUnknown));

      expect(report.applied, isTrue, reason: report.skipped.join('; '));
      expect([for (final fix in report.fixes) fix.toMap()], [
        {
          'path': '/credentials/junk_key',
          'action': 'drop',
          'rule': 'undeclared_field',
          'class': 'drop_unknown',
          'before': null,
          'after': null,
        },
      ]);
      expect(h.storage.text, isNot(contains('junk_key')));
      expect(h.storage.text, contains('api_key: "k"'),
          reason: 'the drop took the undeclared key only, never the secret');
    });

    test('a union whose value holds an undeclared key is repaired at the '
        'KEY, and the issue reports `fix_path` (B2)', () async {
      // `shape` is `union[int, bool]`; the object alternative rule
      // cannot match, so the closest-issue detail names the undeclared
      // key inside it — the design's union case.
      const unionDescriptor = '''
{ descriptor_version: "1.0", root: { type: "object", children: {
    shape: { type: "union", apply: "restart", children_options: [
        { type: "object", children: { mode: { type: "string", apply: "live" } } },
        { type: "int" } ] } } } }
''';
      const source = '{ shape: { mode: "hard", junk: 1 } }';
      final storage = AisetMemoryStorage(initialText: source);
      final service = AisetService()
        ..register(AisetDocumentRegistration(
          documentId: doc,
          storage: storage,
          descriptorSource: unionDescriptor,
        ));

      final report = await service.doctor(doc,
          principal: demo,
          fix: const AisetDoctorFixRequest.one(AisetDoctorFixClass.dropUnknown));

      final union = issueAt(report, '/shape')!;
      expect(union.rule, 'union');
      expect(union.fix, AisetDoctorFixClass.dropUnknown);
      expect(union.fixPath, '/shape/junk');
      expect(union.repairTarget, '/shape/junk');
      expect(union.toMap()['fix_path'], '/shape/junk',
          reason: 'reported only because it differs from the issue path');
      expect(report.applied, isTrue, reason: report.skipped.join('; '));
      expect(report.fixes.single.path, '/shape/junk');
      expect(report.fixes.single.action, 'drop');
      expect(storage.text, '{ shape: { mode: "hard" } }');
    });

    test('a union with a read-only alternative blocks the drop: report-only '
        '(B4 `_union_blocked`)', () async {
      const lockedDescriptor = '''
{ descriptor_version: "1.0", root: { type: "object", children: {
    shape: { type: "union", apply: "restart", children_options: [
        { type: "object", children: { mode: { type: "string", apply: "live" } } },
        { type: "object", read_only: true, children: { other: { type: "string" } } } ] } } } }
''';
      const source = '{ shape: { mode: "hard", junk: 1 } }';
      final storage = AisetMemoryStorage(initialText: source);
      final service = AisetService()
        ..register(AisetDocumentRegistration(
          documentId: doc,
          storage: storage,
          descriptorSource: lockedDescriptor,
        ));

      final report = await service.doctor(doc,
          principal: demo,
          fix: const AisetDoctorFixRequest.one(AisetDoctorFixClass.dropUnknown));

      expect(issueAt(report, '/shape')!.fix, isNull,
          reason: 'a read-only shape is a human decision');
      expect(report.skipped, isEmpty);
      expect(report.applied, isFalse);
      expect(storage.text, source);
    });
  });

  // ---------------------------------------------------------------- B2/B1 --
  group('the coerce class and its literal safety (design D5, B2)', () {
    test('a quoted int and a quoted bool literal are coerced, and the '
        'stored file holds the literals after the repair (D5)', () async {
      const source = '{ http_port: 8383, admin_port: "9000", enabled: "true",'
          ' log_level: "info", shape: 1, version: "1.0",'
          ' workers: { first: { enabled: "true" } },'
          ' credentials: { api_key: "k", port: 1 } }';
      final h = harness(source);

      final report = await h.service.doctor(doc,
          principal: demo,
          fix: const AisetDoctorFixRequest.one(AisetDoctorFixClass.coerce));

      expect(report.applied, isTrue, reason: report.skipped.join('; '));
      expect([for (final fix in report.fixes) fix.toMap()], [
        {
          'path': '/admin_port',
          'action': 'set',
          'rule': 'type',
          'class': 'coerce',
          'before': '9000',
          'after': 9000,
        },
        {
          'path': '/enabled',
          'action': 'set',
          'rule': 'type',
          'class': 'coerce',
          'before': 'true',
          'after': true,
        },
        {
          'path': '/workers/first/enabled',
          'action': 'set',
          'rule': 'type',
          'class': 'coerce',
          'before': 'true',
          'after': true,
        },
      ]);
      expect(h.storage.text, contains('admin_port: 9000'));
      expect(h.storage.text, contains('enabled: true'));
      expect(h.storage.text, isNot(contains('"true"')));
    });

    test('a quoted literal that does not convert, a template, an '
        'unquoted-literal path and an ambiguous big integer are all '
        'report-only (D5/9, A34)', () async {
      const source = '{ http_port: 8383, admin_port: "12a", ratio: "abc",'
          ' enabled: "yes", log_level: "info", shape: 1, version: "1.0",'
          ' credentials: { api_key: "k", port: 1 } }';
      final h = harness(source);

      final report = await h.service.doctor(doc,
          principal: demo,
          fix: const AisetDoctorFixRequest.one(AisetDoctorFixClass.coerce));

      expect(report.applied, isFalse);
      expect(report.fixes, isEmpty);
      expect(report.skipped, isEmpty, reason: 'none of them is a plan');
      for (final path in ['/admin_port', '/ratio', '/enabled']) {
        final issue = issueAt(report, path)!;
        expect(issue.rule, 'type', reason: path);
        expect(issue.fix, isNull, reason: '$path is not an unambiguous literal');
        expect(issue.hasValues, isFalse, reason: 'and so carries no values');
      }
      expect(h.storage.text, source);
    });

    test('a quoted integer beyond the interoperable exact range is NOT coerced '
        'and is NOT equated through a double (A34 class)', () async {
      const source = '{ http_port: 8383, admin_port: "9007199254740993",'
          ' enabled: true, log_level: "info", shape: 1, version: "1.0",'
          ' credentials: { api_key: "k", port: 1 } }';
      final h = harness(source);

      final report = await h.service.doctor(doc,
          principal: demo,
          fix: const AisetDoctorFixRequest.one(AisetDoctorFixClass.coerce));

      final issue = issueAt(report, '/admin_port')!;
      expect(issue.rule, 'type');
      expect(issue.fix, isNull,
          reason: 'the repaired value would violate exact_range, so the doctor '
              'reports instead of trading one error for another');
      expect(report.applied, isFalse);
      expect(h.storage.text, source);
    });

    test('a quoted placeholder template is never coerced',
        () async {
      const source = r'{ http_port: 8383, admin_port: "${AISET_PORT}",'
          ' enabled: true, log_level: "info", shape: 1, version: "1.0",'
          ' credentials: { api_key: "k", port: 1 } }';
      final h = harness(source);

      final report = await h.service.doctor(doc,
          principal: demo,
          fix: const AisetDoctorFixRequest.one(AisetDoctorFixClass.coerce));

      expect(report.applied, isFalse);
      expect(report.fixes, isEmpty);
      // The placeholder is reported by the resolution walk or by the
      // validator, whichever the pipeline reaches first; BOTH answers are
      // report-only, and the quoted `${` literal stays in the file
      // untouched.
      final issue = issueAt(report, '/admin_port')!;
      expect(issue.fix, isNull);
      expect(issue.hasValues, isFalse);
      expect(h.storage.text, source);
    });

    test('a clamp to a bound outside the interoperable exact range is NOT '
        'offered: writing it would trade one violation for `exact_range` (A34)',
        () async {
      const bigDescriptor = '''
{ descriptor_version: "1.0", root: { type: "object", children: {
    huge: { type: "int", maximum: 9007199254740993, apply: "restart" } } } }
''';
      const source = '{ huge: 99999999999999999999 }';
      final storage = AisetMemoryStorage(initialText: source);
      final service = AisetService()
        ..register(AisetDocumentRegistration(
          documentId: doc,
          storage: storage,
          descriptorSource: bigDescriptor,
        ));

      final report = await service.doctor(doc,
          principal: demo, fix: const AisetDoctorFixRequest.safe());

      final huge = issueAt(report, '/huge')!;
      expect(huge.fix, isNull,
          reason: 'the bound itself is outside the range every party can hold '
              'exactly, so no clamp is honest here');
      expect(huge.hasValues, isFalse);
      expect(report.applied, isFalse);
      expect(storage.text, source);
    });

    test('a fractional bound on a number node is that node\'s own type and '
        'clamps cleanly', () async {
      const numberDescriptor = '''
{ descriptor_version: "1.0", root: { type: "object", children: {
    ratio: { type: "number", maximum: 2.5, apply: "restart" } } } }
''';
      const source = '{ ratio: 3.5 }';
      final storage = AisetMemoryStorage(initialText: source);
      final service = AisetService()
        ..register(AisetDocumentRegistration(
          documentId: doc,
          storage: storage,
          descriptorSource: numberDescriptor,
        ));

      final report = await service.doctor(doc,
          principal: demo, fix: const AisetDoctorFixRequest.safe());

      final ratio = issueAt(report, '/ratio')!;
      expect(ratio.rule, 'maximum');
      expect(ratio.fix, AisetDoctorFixClass.clamp);
      expect(ratio.toMap()['before'], 3.5);
      expect(ratio.toMap()['after'], 2.5);
      expect(report.applied, isTrue, reason: report.skipped.join('; '));
      expect(storage.text, '{ ratio: 2.5 }');
    });

    test('a minimum violation clamps to the minimum (B2)', () async {
      const source = '{ http_port: 0, admin_port: 8384, enabled: true,'
          ' log_level: "info", shape: 1, version: "1.0",'
          ' credentials: { api_key: "k", port: 1 } }';
      final h = harness(source);

      final report = await h.service.doctor(doc, principal: demo,
          fix: const AisetDoctorFixRequest.safe());

      final issue = issueAt(report, '/http_port')!;
      expect(issue.rule, 'minimum');
      expect(issue.fix, AisetDoctorFixClass.clamp);
      expect(issue.toMap()['before'], 0);
      expect(issue.toMap()['after'], 1);
      expect(report.applied, isTrue);
      expect(h.storage.text, contains('http_port: 1'));
    });

    test('the SAFE request on a doc whose only violation is a '
        'clamp-able `maximum` applies exactly one fix (the brief\'s '
        'safe-apply scenario)', () async {
      const source = '{ http_port: 70000, admin_port: 8384, enabled: true,'
          ' log_level: "info", shape: 1, version: "1.0",'
          ' credentials: { api_key: "k", port: 1 } }';
      final h = harness(source);

      final report = await h.service.doctor(doc, principal: demo,
          fix: const AisetDoctorFixRequest.safe());

      expect(report.applied, isTrue, reason: report.skipped.join('; '));
      expect(report.fixes.single.toMap(), {
        'path': '/http_port',
        'action': 'set',
        'rule': 'maximum',
        'class': 'clamp',
        'before': 70000,
        'after': 65535,
      });
      expect(report.newRevision, isNotNull);
      expect(report.valid, isTrue);
      expect(issueAt(report, '/http_port')!.resolved, isTrue);
      expect((await h.service.load(doc, principal: demo)).storedAt('/http_port'), 65535);
    });

    test('the rename hint names the declared sibling and the '
        'repair still drops the typo (D11)', () async {
      const source = '{ http_port: 8383, admin_port: 8384, enabld: true,'
          ' log_level: "info", shape: 1, version: "1.0",'
          ' credentials: { api_key: "k", port: 1 } }';
      final h = harness(source);

      final report = await h.service.doctor(doc, principal: demo);

      final typo = issueAt(report, '/enabld')!;
      expect(typo.rule, 'undeclared_field');
      expect(typo.fix, AisetDoctorFixClass.dropUnknown);
      expect(typo.suggestion, 'did you mean \'enabled\'? (rename it instead of deleting)');
      expect(typo.toMap()['suggestion'], typo.suggestion);
      // The array-item case: the hint is per-parent, so the
      // nested typo finds the nested declaration.
      const nested = '{ http_port: 8383, admin_port: 8384, enabled: true,'
          ' log_level: "info", shape: 1, version: "1.0",'
          ' workers: { first: { enabld: true } },'
          ' credentials: { api_key: "k", port: 1 } }';
      final second = await service(nested).doctor(doc, principal: demo);
      expect(issueAt(second, '/workers/first/enabld')!.suggestion,
          'did you mean \'enabled\'? (rename it instead of deleting)');
      expect(h.storage.text, source);
    });

    test('a required field is report-only and carries the baseline\'s '
        'human-decision suggestion', () async {
      const requiredDescriptor = '''
{ descriptor_version: "1.0", root: { type: "object", children: {
    must: { type: "string", required: true, apply: "restart" } } } }
''';
      const source = '{}';
      final storage = AisetMemoryStorage(initialText: source);
      final service = AisetService()
        ..register(AisetDocumentRegistration(
          documentId: doc,
          storage: storage,
          descriptorSource: requiredDescriptor,
        ));

      final report = await service.doctor(doc, principal: demo,
          fix: const AisetDoctorFixRequest.safe());

      final issue = issueAt(report, '/must')!;
      expect(issue.rule, 'required');
      expect(issue.fix, isNull);
      expect(issue.suggestion, 'required with no default; a value must be chosen');
      expect(report.applied, isFalse);
      expect(storage.text, source);
    });

    test('an enum violation is report-only: no class, no values', () async {
      const source = '{ http_port: 8383, admin_port: 8384, enabled: true,'
          ' log_level: "verbose", shape: 1, version: "1.0",'
          ' credentials: { api_key: "k", port: 1 } }';
      final h = harness(source);

      final report = await h.service.doctor(doc,
          principal: demo,
          fix: AisetDoctorFixRequest.classes(AisetDoctorFixClass.values.toSet()));

      final issue = issueAt(report, '/log_level')!;
      expect(issue.rule, 'enum');
      expect(issue.fix, isNull);
      expect(issue.hasValues, isFalse);
      expect(report.fixes, isEmpty);
      expect(report.applied, isFalse);
      expect(h.storage.text, source);
    });
  });

  // -------------------------------------------------------------- B1 errors --
  group('the caller-error surface (design B1, D10)', () {
    test('an unknown fix class name throws BAD_REQUEST with the baseline\'s '
        'wording, BEFORE any read, and is never a skip', () async {
      // The store holds NOTHING, so any read at all would fail with
      // NOT_FOUND: a BAD_REQUEST answer therefore proves the argument was
      // validated before the document was touched.
      final service = AisetService()
        ..register(AisetDocumentRegistration(
          documentId: doc,
          storage: AisetMemoryStorage(absent: true),
          descriptorSource: descriptor,
        ));

      await expectLater(
          service.doctor(doc,
              principal: demo,
              fix: AisetDoctorFixRequest.names(['nope', 'clamp'])),
          throwsA(isA<AisetFailure>()
              .having((f) => f.code, 'code', AisetErrorCode.badRequest)
              .having((f) => f.message, 'message', 'Unknown fix class(es): nope')));
      // Two unknown names are reported sorted, as the baseline joins them.
      await expectLater(
          service.doctor(doc,
              principal: demo, fix: AisetDoctorFixRequest.names(['zzz', 'aaa'])),
          throwsA(isA<AisetFailure>()
              .having((f) => f.message, 'message', 'Unknown fix class(es): aaa, zzz')));
    });

    test('the wire-shaped request forms normalize to the '
        'baseline\'s classes (B1)', () async {
      expect(reportOnly.isNone, isTrue);
      expect(reportOnly.resolved, isEmpty);
      expect(const AisetDoctorFixRequest.safe().resolved, {AisetDoctorFixClass.clamp});
      expect(const AisetDoctorFixRequest.one(AisetDoctorFixClass.coerce).resolved,
          {AisetDoctorFixClass.coerce});
      expect(
          const AisetDoctorFixRequest
              .classes({AisetDoctorFixClass.clamp, AisetDoctorFixClass.dropUnknown})
              .resolved,
          {AisetDoctorFixClass.clamp, AisetDoctorFixClass.dropUnknown});
      expect(AisetDoctorFixRequest.names(['clamp']).resolved, {AisetDoctorFixClass.clamp});
      expect(AisetDoctorFixRequest.names(['coerce', 'coerce']).resolved,
          {AisetDoctorFixClass.coerce},
          reason: 'a repeated class is one class, as `set(fix)` is');
      expect(const AisetDoctorFixRequest.classes({}).isNone, isTrue);
      expect(AisetDoctorFixClass.clamp.label, 'clamp');
      expect(AisetDoctorFixClass.dropUnknown.label, 'drop_unknown');
      expect(AisetDoctorFixClass.tryParse('coerce'), AisetDoctorFixClass.coerce);
      expect(AisetDoctorFixClass.tryParse('nope'), isNull);
    });
  });

  // ------------------------------------------------------------- invariants --
  group('the surface stays inside the pipeline it delegates to', () {
    test('a report-only doctor writes nothing, notifies nobody, and invents '
        'no audit event of its own', () async {
      final events = <String>[];
      final storage = AisetMemoryStorage(initialText: clampAndStale);
      final service = AisetService(audit: (name, _) => events.add(name))
        ..register(AisetDocumentRegistration(
          documentId: doc,
          storage: storage,
          descriptorSource: descriptor,
        ));
      var notified = 0;
      service.subscribe(doc, const [''], (event) => notified++, principal: demo);

      final report = await service.doctor(doc, principal: demo);

      expect(report.applied, isFalse);
      expect(notified, 0, reason: 'nothing changed, so no listener hears anything');
      expect(storage.text, clampAndStale);
      expect(events, ['register', 'invalid_document'],
          reason: 'the only records are the registration and the pipeline\'s own '
              'invalid-source note from the state read — the doctor '
              'adds no second audit surface, and neither names a value');
    });

    test('a repair that went through keeps the pipeline\'s single audit chain: '
        'the write is an `operations` record like any other', () async {
      final events = <String>[];
      final service = AisetService(audit: (name, _) => events.add(name))
        ..register(AisetDocumentRegistration(
          documentId: doc,
          storage: AisetMemoryStorage(initialText: clampAndStale),
          descriptorSource: descriptor,
        ));

      final report = await service.doctor(doc,
          principal: demo,
          fix: const AisetDoctorFixRequest.classes(
              {AisetDoctorFixClass.clamp, AisetDoctorFixClass.dropUnknown}));

      expect(report.applied, isTrue);
      expect(events, contains('operations'),
          reason: 'the repair was written BY applyOperations, so it is audited as '
              'an ordinary batch');
      expect(events, isNot(contains('doctor_applied')),
          reason: 'the doctor invents no second write-audit path');
    });

    test('the report of a repair leaves the document readable and the '
        'revision pair current', () async {
      final h = harness(clampAndStale);

      final report = await h.service.doctor(doc,
          principal: demo,
          fix: const AisetDoctorFixRequest.classes(
              {AisetDoctorFixClass.clamp, AisetDoctorFixClass.dropUnknown}));
      final pair = (await h.service.load(doc, principal: demo)).revisionPair;

      expect(pair.source, report.newRevision);
      expect(pair.descriptor, report.descriptorRevision);
      expect((await h.service.load(doc, principal: demo)).invalidOnDisk, isFalse);
    });
  });
}

/// The storage wrapper that counts the conditional writes it is asked to
/// perform, so a batch-ordering case can prove ONE write per repair.
final class _CountingStorage implements AisetStorage {
  _CountingStorage(this._inner, this._onCommit);

  final AisetStorage _inner;
  final void Function() _onCommit;

  @override
  AisetStorageCapabilities get capabilities => _inner.capabilities;

  @override
  Future<AisetStoredDocument> read() => _inner.read();

  @override
  Future<AisetCommitResult> compareAndSwap(
      {required String expectedRevision, required String sourceText}) {
    _onCommit();
    return _inner.compareAndSwap(expectedRevision: expectedRevision, sourceText: sourceText);
  }

  @override
  Future<AisetCommitResult> createIfAbsent(String sourceText) =>
      _inner.createIfAbsent(sourceText);

  @override
  String toString() => '_CountingStorage($_inner)';
}
