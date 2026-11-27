/// Stage-4 slice 4b: the core Export primitive `AisetService.exportDocument`
/// (`SPEC.md` amendment 12, `SPEC_.md` amendment 45; SEC-03, IO-07, IO-02).
///
/// What is pinned here is the primitive and nothing else:
///
/// * **The omission default (SEC-03).** `exportSecrets: false` removes every
///   node whose descriptor resolves `secret: true` — the same
///   descriptor-inherited rule the SEC-01 read surfaces use — together with
///   its whole subtree, and the key is ABSENT, never replaced by a
///   placeholder, star string or null (`SPEC_.md` amendment 45).
/// * **CST deletion, not re-encoding.** The stripped copy is pinned to
///   the exact bytes: the comments and formatting of every surviving line
///   stay where they were (amendment 12's "comments, placeholders and
///   formatting where the security policy allows"). A re-encode — what the
///   Import candidate produces — carries no comment and would fail this.
/// * **The separate permission.** `exportSecrets: true` returns the stored
///   text verbatim and requires BOTH the new `settings_export_secret`
///   and the existing `settings_read_secret`; either one missing is an
///   explicit FORBIDDEN refusal, never a silent downgrade to the omission
///   form (amendment 45 defines the include path as a distinct permissioned
///   operation).
/// * **Export is read-only.** Every form and every refusal leaves the stored
///   bytes and the revision pair untouched: no commit, no write gate. An
///   unknown document id is the `NOT_FOUND`-class value and never an
///   exception across this boundary. No answer surface carries a secret
///   value (SEC-01 "on every surface").
/// * **IO-07, the key anti-vacuity case.** The stripped copy is asserted
///   to carry NO secret key at all, and merged back over its own
///   document it leaves the local secret EXACTLY as it was — absent ≠ delete
///   under base-or-update merge. The placeholder/null degradation
///   fails the ABSENCE assertion before the merge could hide it. The
///   `required: true` variant is pinned too: the copy is honestly incomplete,
///   Import's own validation refuses it (IO-04), and nothing is stored.
///
/// Hermetic: memory storage, no fixture, no baseline, no Python, no
/// `AISET_PYTHON_BASELINE`.
library;

import 'package:aiset_core/aiset_core.dart';
import 'package:test/test.dart';

/// The document id every case registers under.
const String doc = 'cfg';

/// The secret VALUE markers the no-leak assertions scan for. The omission
/// path must never leave any of them in the exported text, and no refusal
/// answer may carry one either.
const List<String> secretMarkers = [
  'sekret-value',
  'hidden-value',
  'extra-value',
  'deep-value',
  'root-value',
];

/// A document with a plain open key, an open string, a top-level secret, and
/// an object holding a declared secret child, a dynamic secret child
/// and one open child whose leading comment must survive the two cuts above
/// it.
String exportSource() => '''
{
  // keep-me: the document's purpose comment
  a: 1, // keep-me-a
  label: "a-value",
  secret: "sekret-value",
  obj: {
    hide: "hidden-value",
    extra: "extra-value",
    // keep-me-obj
    keep: 2 } }
''';

/// The exact bytes the omission export of [exportSource] must produce: every
/// secret member gone (key ABSENT), every comment and
/// every byte of the open parts where they were.
const String exportStripped = '''
{
  // keep-me: the document's purpose comment
  a: 1, // keep-me-a
  label: "a-value",
  obj: {
    // keep-me-obj
    keep: 2 } }
''';

/// The descriptor for [exportSource]: `secret` is a top-level secret,
/// `obj.hide` a declared secret child, and `obj`'s dynamic children are
/// secret-governed (so `extra` is secret by inheritance, exactly as the
/// SEC-01 surfaces resolve it).
String get exportDescriptor => '''
{ descriptor_version: "1.0", root: { type: "object",
    children: { a: { type: "int", minimum: 0, maximum: 10, apply: "live" },
                label: { type: "string", apply: "live" },
                secret: { type: "string", secret: true, apply: "live" },
                obj: { type: "object", apply: "live",
                       additional_children: { type: "any", secret: true },
                       children: { keep: { type: "int" },
                                   hide: { type: "string", secret: true } } } } } }
''';

/// The service over one memory store, as the Import suite builds it: no state
/// is pre-loaded unless a test asks for it, so the default path also exercises
/// the lazy `_reload` read of the same bytes.
({AisetService service, AisetMemoryStorage storage}) harness({
  required String initialText,
  String? descriptorSource,
  AuditSink? audit,
}) {
  final storage = AisetMemoryStorage(initialText: initialText);
  final service = AisetService(audit: audit)
    ..register(AisetDocumentRegistration(
      documentId: doc,
      storage: storage,
      descriptorSource: descriptorSource ?? exportDescriptor,
    ));
  return (service: service, storage: storage);
}

/// The fully-permitted principal, [AisetPermission.exportSecret] included (it
/// is part of [AisetPermission.all]).
final Principal actor = Principal.demo();

/// The tree of an exported/candidate text, for structural assertions.
Map<Object?, Object?> tree(String candidate) =>
    Json5Document(candidate, origin: 'exported').storedValue()! as Map<Object?, Object?>;

/// The first [secretMarkers] value (or any prefix of it of length >= 3) that
/// appears in [text], or `null`. The prefix scan catches a value clipped into
/// a message, mirroring the SEC-01 helper in `secret_surfaces_test.dart`.
String? leaked(String text) {
  for (final value in secretMarkers) {
    for (var n = value.length; n >= 3; n--) {
      if (text.contains(value.substring(0, n))) return value;
    }
  }
  return null;
}

/// Asserts [result] is a successful export and returns its text.
String exportedText(AisetExportResult result) {
  expect(result.failure, isNull, reason: '${result.failure}');
  final text = result.sourceText;
  expect(text, isNotNull);
  return text!;
}

/// Asserts [result] is a refusal of Export: nothing was exported, the code is
/// [code], and no answer surface (`toString()`, the envelope, the failure)
/// carries a secret value.
void expectRefused(AisetExportResult result, String code) {
  expect(result.sourceText, isNull);
  expect(result.secretStripped, isFalse,
      reason: 'a refusal strips nothing and exports nothing');
  final failure = result.failure;
  expect(failure, isNotNull, reason: 'a refusal is a value: $result');
  expect(failure!.code, code);
  for (final surface in ['"$result"', '${result.toMap()}', '"$failure"']) {
    expect(leaked(surface), isNull,
        reason: 'a secret value reached a refusal surface: $surface');
  }
}

void main() {
  group('omission default (SEC-03): every secret subtree is ABSENT', () {
    test('the exact stripped bytes: keys deleted, open text untouched', () async {
      final h = harness(initialText: exportSource());

      final result = await h.service.exportDocument(doc, principal: actor);
      final text = exportedText(result);

      // The whole pinned copy: the secret members are gone and
      // nothing else moved. ANTI-VACUITY: a placeholder/null
      // degradation leaves a `secret`/`hide`/`extra` KEY behind and
      // fails the tree assertions; a re-encode fails the byte
      // equality and the comment assertions.
      final copy = tree(text);
      expect(copy.keys, orderedEquals(['a', 'label', 'obj']));
      expect(copy.containsKey('secret'), isFalse, reason: text);
      final obj = copy['obj']! as Map<Object?, Object?>;
      expect(obj.keys, orderedEquals(['keep']));
      expect(leaked(text), isNull, reason: 'a secret value survived the strip: $text');
      expect(text, equals(exportStripped));
      expect(result.secretStripped, isTrue,
          reason: 'the copy is a secret-stripped copy (amendment 45)');

      // The copy still parses, and the open shape is intact.
      expect(() => Json5Document(text), returnsNormally);

      // Export changes nothing on disk (amendment 12: a successful export
      // changes neither the revision, nor the active settings, nor the
      // authoritative source).
      expect(h.storage.text, equals(exportSource()));
    });

    test('a dynamic secret child of an open object goes too', () async {
      // `extra` is not declared by name; it is governed by
      // `obj`'s `additional_children`, whose node is secret. The ONE
      // resolution every SEC-01 surface uses (`_governingNode`) makes it a
      // secret here too, and its line goes with the same cut pass.
      final h = harness(initialText: exportSource());
      final result = await h.service.exportDocument(doc, principal: actor);
      final text = exportedText(result);
      expect(text, isNot(contains('extra')));
      expect((tree(text)['obj']! as Map<Object?, Object?>).containsKey('extra'), isFalse,
          reason: text);
    });

    test('nested secrets inherit: cutting the outermost drops the whole subtree',
        () async {
      // `nest` is declared secret; `deep` inherits secrecy through the
      // parent-governance rule. The outermost splice omits the
      // subtree including its ARRAY and every descendant; the
      // re-scan then terminates on the detached child instead of spinning
      // or refusing.
      final h = harness(
          initialText: '{ label: "a-value", obj: { keep: 2, '
              'nest: { deep: "deep-value", deeper: [1, 2] } } }',
          descriptorSource: '''
{ descriptor_version: "1.0", root: { type: "object",
    children: { label: { type: "string", apply: "live" },
                obj: { type: "object", apply: "live", children: {
                         keep: { type: "int" },
                         nest: { type: "object", secret: true, apply: "live",
                                 children: { deep: { type: "string", apply: "live" } } } } } } } }
''');

      final result = await h.service.exportDocument(doc, principal: actor);
      final text = exportedText(result);
      expect((tree(text)['obj']! as Map<Object?, Object?>).keys, orderedEquals(['keep']));
      expect(leaked(text), isNull, reason: text);
      expect(text, isNot(contains('deeper')));
      expect(text, contains('keep: 2'));
      expect(result.secretStripped, isTrue);
    });

    test('comments preserved: the surviving lines keep their comments verbatim',
        () async {
      // The proof of CST deletion rather than re-encode. The document
      // comment and the `a` line comment survive; the comment
      // LEADING the open `keep` member survives its two secret neighbours'
      // cuts; the copy is byte-for-byte [exportStripped].
      final h = harness(initialText: exportSource());
      final result = await h.service.exportDocument(doc, principal: actor);
      final text = exportedText(result);
      expect(text, contains('// keep-me: the document'), reason: text);
      expect(text, contains('// keep-me-a'), reason: text);
      expect(text, contains('// keep-me-obj'), reason: text);
      expect(leaked(text), isNull, reason: text);
      expect(result.secretStripped, isTrue);
    });

    test('no secrets present: byte-equal text, flag false', () async {
      // The no-op property of the safe path: a document whose every
      // position is open exports exactly the stored bytes — comment
      // included — and the caller is not told a strip happened.
      const stored = '{ // keep-me\n  a: 1, label: "a-value", obj: { keep: 2 } }';
      final h = harness(initialText: stored);

      final result = await h.service.exportDocument(doc, principal: actor);
      expect(exportedText(result), equals(stored));
      expect(result.secretStripped, isFalse);
    });

    test('export never commits: both forms leave revision and bytes alone',
        () async {
      final h = harness(initialText: exportSource());
      final before = await h.service.revisionPair(doc, principal: actor);

      final stripped = exportedText(await h.service.exportDocument(doc, principal: actor));
      expect(stripped, isNot(equals(exportSource())), reason: 'sanity: the strip did something');
      final full =
          exportedText(await h.service.exportDocument(doc, principal: actor, exportSecrets: true));
      expect(full, equals(exportSource()));

      final after = await h.service.revisionPair(doc, principal: actor);
      expect(after.source, before.source);
      expect(after.descriptor, before.descriptor);
      expect(h.storage.text, equals(exportSource()));
    });

    test('the cold and the warm service export the same text', () async {
      // Export reads through the existing load/reread snapshot mechanism; a
      // service that has not loaded the document yet and one whose state is
      // cached answer the same bytes, so the primitive never depends on the
      // caller having read first.
      final cold = harness(initialText: exportSource());
      final warm = harness(initialText: exportSource());
      await warm.service.load(doc, principal: actor);

      expect(exportedText(await cold.service.exportDocument(doc, principal: actor)),
          equals(exportedText(await warm.service.exportDocument(doc, principal: actor))));
    });
  });

  group('exportSecrets: true — the permissioned verbatim form', () {
    test('settings_export_secret AND settings_read_secret return the full source',
        () async {
      // The whole point of the permission: this branch returns every stored
      // byte, secret values included — it is the ONLY branch that does.
      final h = harness(initialText: exportSource());
      final result =
          await h.service.exportDocument(doc, principal: actor, exportSecrets: true);
      final text = exportedText(result);
      expect(text, equals(exportSource()));
      expect(text, contains('sekret-value'));
      expect(result.secretStripped, isFalse,
          reason: 'the verbatim form strips nothing, so it is not a secret-stripped copy');

      // The no-leak scan the omission group relies on is not vacuous: without
      // the strip the marker IS present.
      expect(leaked(text), isNotNull);
    });

    test('without settings_export_secret (readSecret held): refusal, no silent downgrade',
        () async {
      final h = harness(initialText: exportSource());
      final noExport =
          Principal.demo(id: 'reader').withoutPermissions([AisetPermission.exportSecret]);
      expect(noExport.has(AisetPermission.readSecret), isTrue,
          reason: 'sanity: only the export permission is missing');

      final result =
          await h.service.exportDocument(doc, principal: noExport, exportSecrets: true);

      // Amendment 45 defines the include path as a distinct permissioned
      // operation, so the honest answer is a refusal — NOT the safe omission
      // text the caller did not ask for.
      expectRefused(result, AisetErrorCode.forbidden);
      expect(result.sourceText, isNull,
          reason: 'a refusal does not hand out even the stripped copy');
      expect(h.storage.text, equals(exportSource()));
    });

    test('without settings_read_secret (exportSecret held): refusal', () async {
      // Reading a secret out of the store is the `readSecret` permission's
      // own subject; the export permission alone does not cover it.
      final h = harness(initialText: exportSource());
      final noRead =
          Principal.demo(id: 'exporter').withoutPermissions([AisetPermission.readSecret]);
      expect(noRead.has(AisetPermission.exportSecret), isTrue,
          reason: 'sanity: only the secret READ permission is missing');

      final result =
          await h.service.exportDocument(doc, principal: noRead, exportSecrets: true);
      expectRefused(result, AisetErrorCode.forbidden);
    });

    test('the omission default needs no secret permission at all', () async {
      // The value amendment 45 delivers: a principal who may not read a
      // secret can still produce a safe copy, because the strip removes every
      // secret position before the text is handed over.
      final h = harness(initialText: exportSource());
      final noSecrets = Principal.demo(id: 'plain')
          .withoutPermissions([AisetPermission.readSecret, AisetPermission.exportSecret]);
      expect(noSecrets.has(AisetPermission.readSource), isTrue);

      final result = await h.service.exportDocument(doc, principal: noSecrets);
      final text = exportedText(result);
      expect(leaked(text), isNull, reason: text);
      expect(result.secretStripped, isTrue);
    });

    test('without settings_read_source: refusal (the floor of every form)', () async {
      // Export reads the stored source, so `settings_read_source` binds both
      // forms. The refusal is a value; the exception the read surfaces throw
      // never crosses this boundary.
      final h = harness(initialText: exportSource());
      final reader = Principal('reader', {AisetPermission.readEffective});
      expectRefused(
          await h.service.exportDocument(doc, principal: reader), AisetErrorCode.forbidden);
      expect(h.storage.text, equals(exportSource()));
    });
  });

  group('refusals are values, and never carry a secret', () {
    test('an unknown document id is NOT_FOUND, not a throw', () async {
      final h = harness(initialText: exportSource());
      expectRefused(
          await h.service.exportDocument('nope', principal: actor), AisetErrorCode.notFound);
    });

    test('a root that is itself a secret refuses the omission form', () async {
      // Omission strips secret NODES; when the ROOT is one, nothing open
      // is left, and an empty document or a copy of the secret would both be
      // a lie about the shape. The refusal is the honest answer; the verbatim
      // form stays available to the principal who holds both secret
      // permissions.
      const rootSource = '{ token: "root-value" }';
      final h = harness(
        initialText: rootSource,
        descriptorSource: '''
{ descriptor_version: "1.0", root: { type: "object", secret: true, apply: "live",
    children: { token: { type: "string", secret: true, apply: "live" } } } }
''',
      );

      expectRefused(
          await h.service.exportDocument(doc, principal: actor), AisetErrorCode.secretAccessDenied);
      expect(h.storage.text, equals(rootSource));

      final full = await h.service.exportDocument(doc, principal: actor, exportSecrets: true);
      expect(exportedText(full), equals(rootSource));
    });
  });

  group('IO-07: the secret-stripped copy merged back preserves the local secret',
      () {
    test('omit-export then merged import leaves the stored secret unchanged', () async {
      // The requirement amendment 45 exists for: merging the exported copy
      // back MUST NOT read the absent secret as "delete my secret".
      const token = 'TOP-SECRET-77';
      const stored = '{ label: "a-value", token: "$token" }';
      final h = harness(
        initialText: stored,
        descriptorSource: '''
{ descriptor_version: "1.0", root: { type: "object",
    children: { label: { type: "string", apply: "live" },
                token: { type: "string", secret: true, apply: "live" } } } }
''',
      );
      final export = await h.service.exportDocument(doc, principal: actor);
      final stripped = exportedText(export);
      expect(export.secretStripped, isTrue);

      // THE anti-vacuity assertion: the copy carries NO `token` key AT ALL.
      // If omission ever wrote a placeholder, a star string or a null
      // instead of deleting the key, THIS fails — before the merge can hide
      // the difference (a base-or-update merge preserves the base against an
      // explicit null too, so the round trip alone cannot tell
      // "absent" from "overwritten with null").
      final copyTree = tree(stripped);
      expect(copyTree.containsKey('token'), isFalse,
          reason: 'the secret must be ABSENT in the copy, not replaced: $stripped');
      expect(stripped, isNot(contains(token)));
      expect(stripped, isNot(contains('*')));

      final revisionBefore = (await h.service.load(doc, principal: actor)).sourceRevision;
      final imported = await h.service.importDocument(doc, stripped, principal: actor);
      expect(imported.failure, isNull, reason: '${imported.failure}');
      expect(imported.stored, isTrue, reason: 'sanity: the merge really committed');

      // The stored secret SURVIVES unchanged, and it survived a WRITE: an
      // absent key in the update is not a write to that key.
      final after = await h.service.load(doc, principal: actor);
      expect((after.storedTree! as Map<Object?, Object?>)['token'], token);
      expect(h.storage.text, contains(token));
      // The revision moved on the import's COMMIT — never on the export.
      expect(after.sourceRevision, isNot(equals(revisionBefore)));
    });

    test('a required secret makes the copy honestly incomplete; Import validates',
        () async {
      // Amendment 45: omission CAN make the copy incomplete for the
      // descriptor, the copy is LABELED by `secretStripped`, and the export
      // does NOT fix the document up. What stops the round trip here is
      // therefore not the export and not the merge: it is Import's own
      // validation of the incoming source (IO-04), which refuses with the
      // `required` issue and stores nothing — so the local secret is
      // untouched either way.
      const token = 'TOP-SECRET-88';
      const stored = '{ label: "a-value", token: "$token" }';
      final h = harness(
        initialText: stored,
        descriptorSource: '''
{ descriptor_version: "1.0", root: { type: "object",
    children: { label: { type: "string", apply: "live" },
                token: { type: "string", secret: true, required: true, apply: "live" } } } }
''',
      );

      final export = await h.service.exportDocument(doc, principal: actor);
      final stripped = exportedText(export);
      expect(export.secretStripped, isTrue, reason: 'the copy is a secret-stripped copy');
      expect(tree(stripped).containsKey('token'), isFalse, reason: stripped);

      // Validation is the authority on the incompleteness, on the copy's own
      // bytes.
      final check = await h.service.validateDocumentSource(doc, stripped, principal: actor);
      expect(check.valid, isFalse);
      expect([for (final issue in check.issues) issue.rule], contains('required'));

      final imported = await h.service.importDocument(doc, stripped, principal: actor);
      expect(imported.stored, isFalse);
      expect(imported.failure?.code, AisetErrorCode.validationError);
      expect(h.storage.text, equals(stored), reason: 'the secret bytes are untouched');
      expect(h.storage.text, contains(token));
    });
  });

  group('no value in any answer surface (SEC-01 "on every surface")', () {
    test('a refusal audits the code and the document, never a value', () async {
      final events = <(String, Map<String, Object?>)>[];
      final h = harness(
          initialText: exportSource(),
          audit: (name, payload) => events.add((name, payload)));

      // Both refusals audit, and both name nothing but the code and the
      // document id.
      await h.service.exportDocument('nope', principal: actor);
      await h.service.exportDocument(
        doc,
        principal: Principal.demo(id: 'x').withoutPermissions([AisetPermission.exportSecret]),
        exportSecrets: true,
      );

      final rejected = events.where((e) => e.$1 == 'rejected').toList();
      expect(rejected.length, 2, reason: '$events');
      for (final event in rejected) {
        final rendered = '${event.$2}';
        expect(leaked(rendered), isNull, reason: 'a secret value reached the audit: $rendered');
      }
    });

    test('a stripped success reports pointers and flags only', () async {
      final h = harness(initialText: exportSource());
      final result = await h.service.exportDocument(doc, principal: actor);
      exportedText(result); // the text itself is pinned above
      expect(leaked('"$result"'), isNull, reason: '$result');
      expect(leaked('${result.toMap()}'), isNull);
    });
  });
}
