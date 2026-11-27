/// Stage-4 slice 4c: the amendment-49 Layer-2 secret-preservation pass on the
/// merged Import (`SPEC_.md` amendment 49 §49.4; MRG-06, closing the
/// amendment-45 array limitation named by IO-07).
///
/// What is pinned here is the pass and nothing else:
///
/// * **The OFF default is byte-identical to slice 4a** (§49.5 "every
///   default reproduces today's exact behavior"). Every
///   overwrite case has an OFF twin first, so a pass that leaked
///   into the default path, or a no-op pass, fails a test.
/// * **The ON contract (§49.4).** An existing LOCAL secret is kept — the
///   `update`-wins overwrite of a secret node is undone and a secret object
///   node keeps its WHOLE local subtree (no deep-merge into it) — while a
///   secret the local document does not have IS imported.
/// * **The array hole (§49.4, amendment 45).** The local secret
///   content of an array is re-asserted through the §49.3 identity
///   union: a local secret element the element-wise merge dropped survives,
///   an import-only secret element is still added, and a local
///   element the merge left alone keeps its exact local order. The
///   amendment-45 limitation (IO-07: a secret-stripped copy
///   merged back with `preference: update` deletes the secret array element)
///   is pinned OFF and closed ON.
/// * **The permission gate (§49.4's "does not read secrets the principal
///   cannot see").** `preserveLocalSecrets: true` without
///   `settings_read_secret` is the established FORBIDDEN refusal value:
///   nothing is stored, nothing is echoed. Preservation is never
///   silently downgraded to a plain merge.
/// * **The secret-write gate (finding F-4C-01, amendment 12).** A real
///   commit whose MERGED candidate writes a secret — overwrite, fresh
///   insertion, or a changed secret subtree — needs `settings_edit_secret`,
///   exactly as a staged write does. Missing → the established
///   `SECRET_ACCESS_DENIED` value, pointer-only, nothing stored. An import
///   that only OMITS a secret (base-merge keeps it, unchanged) is not a
///   write and is never refused. The check runs AFTER Layer 2, so a
///   preserving import whose secret overwrite the pass undid holds no
///   secret change and correctly passes the gate.
/// * **Validation stays the authority for an incomplete copy (amendment 45).**
///   Importing a stripped copy whose ABSENT secret is `required` is
///   refused by the incoming-source validation (IO-04) before any
///   merge or pass runs, with and without the flag alike.
///
/// Hermetic: memory storage, no fixture, no baseline, no Python, no
/// `AISET_PYTHON_BASELINE`.
library;

import 'package:aiset_core/aiset_core.dart';
import 'package:test/test.dart';

/// The document id every case registers under.
const String doc = 'cfg';

/// The secret VALUES placed in the documents. No refusal,
/// diff, result summary or audit record may ever carry one of them (SEC-01,
/// §49.4 "never logs or echoes a secret value").
const List<String> secretMarkers = [
  'LOCAL-SECRET',
  'IMPORTED-SECRET',
  'FRESH-SECRET',
  'ROOTPASS',
  'GUESTPASS',
  'LOCALDB',
  'IMPORTEDDB',
];

/// A document with an open string, a top-level secret scalar, an array whose
/// every ITEM node is declared secret (with a secret child of
/// its own), an open array whose object ITEMS each hold a
/// secret child (the second shape the §49.4 re-assertion
/// walks), and a secret object node with a secret descendant whose open
/// child must therefore survive untouched inside the preserved subtree.
String descriptorSource({bool requiredToken = false}) => '''
{ descriptor_version: "1.0", root: { type: "object",
    children: { label: { type: "string", apply: "live" },
                token: { type: "string", secret: true, ${requiredToken ? 'required: true,' : ''} apply: "live" },
                hosts: { type: "array", apply: "live",
                         children: { type: "object", secret: true,
                                     children: { user: { type: "string" },
                                                 pass: { type: "string", secret: true } } } },
                servers: { type: "array", apply: "live",
                           children: { type: "object",
                                       children: { addr: { type: "string" },
                                                   pass: { type: "string", secret: true } } } },
                db: { type: "object", secret: true, apply: "live",
                      children: { host: { type: "string" },
                                  pass: { type: "string", secret: true } } } } } }
''';

/// The service over one memory store, plus the store it writes.
({AisetService service, AisetMemoryStorage storage}) harness({
  required String initialText,
  bool requiredToken = false,
  AuditSink? audit,
}) {
  final storage = AisetMemoryStorage(initialText: initialText);
  final service = AisetService(audit: audit)
    ..register(AisetDocumentRegistration(
      documentId: doc,
      storage: storage,
      descriptorSource: descriptorSource(requiredToken: requiredToken),
    ));
  return (service: service, storage: storage);
}

/// The fully-permitted principal every preserving case imports with.
final Principal actor = Principal.demo();

/// The stored tree of the document, read back after a commit.
Future<Object?> storedTreeOf(AisetService service) async =>
    (await service.load(doc, principal: actor)).storedTree;

/// The stored tree of a source text.
Map<Object?, Object?> tree(String source) =>
    Json5Document(source, origin: doc).storedValue()! as Map<Object?, Object?>;

/// The secret markers present in [text]; the empty list is the only
/// acceptable answer of every no-leak assertion.
List<String> leaked(String text) =>
    [for (final marker in secretMarkers) if (text.contains(marker)) marker];

/// A principal that may write (and preview a dry run) but may NOT read
/// a secret: the shape the Layer-2 permission gate answers. It holds
/// no `settings_edit_secret` either, so it is also the shape the
/// Import secret-write gate (F-4C-01) answers.
Principal writerWithoutSecretRead() => Principal(
      'writer',
      {AisetPermission.readEffective, AisetPermission.validate, AisetPermission.write},
    );

/// A principal that may write and READ but not EDIT a secret: the
/// shape the Layer-2 ordering is pinned with — asking for
/// preservation is allowed, the secret WRITE still is not.
Principal readerButNotSecretEditor() => Principal(
      'secret-reader',
      {
        AisetPermission.readEffective,
        AisetPermission.validate,
        AisetPermission.write,
        AisetPermission.readSecret,
      },
    );

void main() {
  group('the OFF default is the slice-4a merge (the §49.5 regression gate)', () {
    test('without the flag an update-preference import overwrites the local secret',
        () async {
      // The anti-vacuity partner of the ON guard below: Layer 2 is
      // inert unless it was asked for, and §49.5's "every default reproduces
      // today's exact behavior" means THIS outcome, not a secretly-
      // protecting one. (The flag is not passed at all: `false` is its
      // default and an explicit default is a lint here.)
      final h = harness(initialText: '{ label: "local", token: "LOCAL-SECRET" }');
      await h.service.load(doc, principal: actor);

      final result = await h.service.importDocument(
          doc, '{ label: "imported", token: "IMPORTED-SECRET" }',
          principal: actor, preference: MergePreference.update);

      expect(result.stored, isTrue, reason: '${result.failure}');
      final stored = (await storedTreeOf(h.service))! as Map<Object?, Object?>;
      expect(stored['token'], 'IMPORTED-SECRET',
          reason: 'with the pass off the update wins a secret collision, as in 4a');
      expect(stored['label'], 'imported');
    });

    test('without the flag the stripped copy merged back deletes the local secret array element',
        () async {
      // Amendment 45's acknowledged limitation, kept visible: omission
      // removes the secret ARRAY ELEMENTS (the item node is
      // the outermost secret), and under `replace` the update's
      // empty array wins, so the plain Layer-1 merge erases what omission
      // could not express. The scalar and object secrets survive here —
      // an absent key is not a write — the array element does not.
      // (The IO-07 non-array round trip itself is pinned
      // unchanged in `export_secret_omission_test.dart`; this is the array
      // hole MRG-06 exists to close.)
      final h = harness(initialText:
          '{ label: "local", token: "LOCAL-SECRET", hosts: [ { user: "root", pass: "ROOTPASS" } ] }');
      await h.service.load(doc, principal: actor);
      final export = await h.service.exportDocument(doc, principal: actor);
      expect(export.secretStripped, isTrue);
      final stripped = export.sourceText!;
      expect(tree(stripped)['hosts'], isEmpty,
          reason: 'sanity: the stripped copy carries the array with its secret elements cut: $stripped');

      final result =
          await h.service.importDocument(doc, stripped, principal: actor, preference: MergePreference.update);
      expect(result.stored, isTrue, reason: '${result.failure}');
      final stored = (await storedTreeOf(h.service))! as Map<Object?, Object?>;
      expect(stored['hosts'], isEmpty,
          reason: 'the limitation 4c exists to close: without the pass the element is gone');
      expect(stored['token'], 'LOCAL-SECRET',
          reason: 'the non-array omission was already safe under 45/IO-07');
    });
  });

  group('preserveLocalSecrets on: the existing local secret is kept', () {
    test('the overwrite of a local secret is undone and the open change survives', () async {
      // THE anti-vacuity pair of the OFF test above: same two
      // documents, same preference, the flag on. If the pass were a
      // no-op the `token` assertion fails; if it preserved
      // more than secrets the `label` assertion fails.
      final h = harness(initialText: '{ label: "local", token: "LOCAL-SECRET" }');
      await h.service.load(doc, principal: actor);

      final result = await h.service.importDocument(
        doc,
        '{ label: "imported", token: "IMPORTED-SECRET" }',
        principal: actor,
        preference: MergePreference.update,
        preserveLocalSecrets: true,
      );

      expect(result.stored, isTrue, reason: '${result.failure}');
      final stored = (await storedTreeOf(h.service))! as Map<Object?, Object?>;
      expect(stored['token'], 'LOCAL-SECRET',
          reason: '§49.4: the imported value does not overwrite an existing local secret');
      expect(stored['label'], 'imported',
          reason: 'the pass is scoped to secrets: an open changed field takes the import');
      expect(h.storage.text, isNot(contains('IMPORTED-SECRET')));
    });

    test('a secret object node keeps its WHOLE local subtree, not a deep merge', () async {
      // `/db` is itself declared secret, so everything under it is
      // preserved as the local subtree — including the
      // NON-secret `/db/host`, which the import changed. A deep merge
      // into the protected subtree would let `host` through and
      // fail this.
      final h = harness(initialText: '{ db: { host: "local-host", pass: "LOCALDB" } }');
      await h.service.load(doc, principal: actor);

      final result = await h.service.importDocument(
        doc,
        '{ db: { host: "imported-host", pass: "IMPORTEDDB" } }',
        principal: actor,
        preference: MergePreference.update,
        preserveLocalSecrets: true,
      );

      expect(result.stored, isTrue, reason: '${result.failure}');
      final stored = (await storedTreeOf(h.service))! as Map<Object?, Object?>;
      expect(stored['db'], {
        'host': 'local-host',
        'pass': 'LOCALDB',
      }, reason: 'the whole local subtree survives; nothing is merged into it');
      expect(h.storage.text, isNot(contains('imported-host')));
      expect(h.storage.text, isNot(contains('IMPORTEDDB')));
    });

    test('a secret the local document does not have IS imported', () async {
      // §49.4's fresh-secret rule (user 2026-11-19): preservation protects
      // an EXISTING local secret, it never blocks a legitimate one
      // arriving through the import. Local has no `token` and no `hosts`
      // array at all.
      final h = harness(initialText: '{ label: "local" }');
      await h.service.load(doc, principal: actor);

      final result = await h.service.importDocument(
        doc,
        '{ label: "local", token: "FRESH-SECRET", hosts: [ { user: "root", pass: "ROOTPASS" } ] }',
        principal: actor,
        preference: MergePreference.update,
        preserveLocalSecrets: true,
      );

      expect(result.stored, isTrue, reason: '${result.failure}');
      final stored = (await storedTreeOf(h.service))! as Map<Object?, Object?>;
      expect(stored['token'], 'FRESH-SECRET',
          reason: 'no local value at the secret pointer, so the imported secret is stored');
      expect(stored['hosts'], [
        {'user': 'root', 'pass': 'ROOTPASS'}
      ], reason: 'the same holds for a secret-bearing array the local document lacks entirely');
    });

    test('a dry run previews the preserved candidate and stores nothing', () async {
      // The pass runs on the merged tree BEFORE the candidate is
      // rendered, so the preview the user confirms already carries the
      // preserved secret — and no write happens.
      final h = harness(initialText: '{ label: "local", token: "LOCAL-SECRET" }');
      await h.service.load(doc, principal: actor);

      final preview = await h.service.importDocument(
        doc,
        '{ label: "imported", token: "IMPORTED-SECRET" }',
        principal: actor,
        preference: MergePreference.update,
        preserveLocalSecrets: true,
        dryRun: true,
      );

      expect(preview.stored, isFalse);
      expect(preview.failure, isNull, reason: '${preview.failure}');
      final candidate = tree(preview.candidateText!);
      expect(candidate['token'], 'LOCAL-SECRET', reason: 'the preview already reflects the pass');
      expect(candidate['label'], 'imported');
      expect(h.storage.text, '{ label: "local", token: "LOCAL-SECRET" }');
    });
  });

  group('the amendment-45 array hole closed by the pass (MRG-06)', () {
    test('the stripped copy merged back leaves every local secret intact', () async {
      // IO-07 + MRG-06 together: the merged-back stripped copy keeps the
      // secret scalar and object subtree as before, AND the
      // secret array element the replace merge dropped is
      // re-asserted — amendment 45's "absence is not a write" now holds for
      // array elements too. The OFF twin above shows the hole this closes.
      final h = harness(initialText:
          '{ label: "local", token: "LOCAL-SECRET", hosts: [ { user: "root", pass: "ROOTPASS" } ] }');
      await h.service.load(doc, principal: actor);
      final stripped = (await h.service.exportDocument(doc, principal: actor)).sourceText!;

      final result = await h.service.importDocument(doc, stripped,
          principal: actor, preference: MergePreference.update, preserveLocalSecrets: true);
      expect(result.stored, isTrue, reason: '${result.failure}');

      final stored = (await storedTreeOf(h.service))! as Map<Object?, Object?>;
      expect(stored['token'], 'LOCAL-SECRET');
      expect(stored['hosts'], [
        {'user': 'root', 'pass': 'ROOTPASS'}
      ], reason: 'the local secret element survives the round trip');
      expect(h.storage.text, contains('ROOTPASS'));
    });

    test('a local secret array element survives a conflicting import and the import adds its own',
        () async {
      // §49.4 via the §49.3 identity relation: the merged result
      // (replace, update-wins) holds only the import's element.
      // The pass re-asserts the LOCAL secret element through the
      // `both` union, so both survive — the local one unchanged
      // (its secret value byte-for-byte), the import's own secret
      // element kept as a fresh one. The survivor order is the §49.3
      // partition order of that union, which the pass reuses rather
      // than inventing; the OFF twin shows what the pass changes.
      final h = harness(initialText: '{ hosts: [ { user: "root", pass: "ROOTPASS" } ] }');
      await h.service.load(doc, principal: actor);

      final off = await h.service.importDocument(
        doc,
        '{ hosts: [ { user: "guest", pass: "GUESTPASS" } ] }',
        principal: actor,
        preference: MergePreference.update,
      );
      expect(off.stored, isTrue, reason: '${off.failure}');
      expect(((await storedTreeOf(h.service))! as Map<Object?, Object?>)['hosts'], [
        {'user': 'guest', 'pass': 'GUESTPASS'}
      ], reason: 'OFF twin: the whole array is the update\'s, the local secret element is gone');

      // Fresh document, same pair, flag ON.
      final on = harness(initialText: '{ hosts: [ { user: "root", pass: "ROOTPASS" } ] }');
      await on.service.load(doc, principal: actor);
      final result = await on.service.importDocument(
        doc,
        '{ hosts: [ { user: "guest", pass: "GUESTPASS" } ] }',
        principal: actor,
        preference: MergePreference.update,
        preserveLocalSecrets: true,
      );
      expect(result.stored, isTrue, reason: '${result.failure}');

      final stored = (await storedTreeOf(on.service))! as Map<Object?, Object?>;
      expect(stored['hosts'], [
        {'user': 'guest', 'pass': 'GUESTPASS'},
        {'user': 'root', 'pass': 'ROOTPASS'},
      ], reason: 'the local secret element is re-asserted by the §49.3 union, in its order');
      expect(on.storage.text, contains('ROOTPASS'));
    });

    test('an open array element holding a secret child keeps the local secret element', () async {
      // The second array shape §49.4's "and array elements under
      // Layer 1" walks: the ITEM node is open and only a descendant is
      // secret, so the pass descends into it and the whole
      // element is re-asserted through §49.3. The two
      // §49.3 outcomes are both pinned: an element the identity rule
      // matches survives with its LOCAL secret child unchanged
      // (no deep-merge into a protected secret descendant); an element
      // that is not identical is a different element, so
      // the local one survives next to the import's own rather
      // than being merged into it.
      final h = harness(initialText: '{ servers: [ { addr: "a", pass: "LOCALDB" } ] }');
      await h.service.load(doc, principal: actor);

      final sameIdentity = await h.service.importDocument(
        doc,
        '{ servers: [ { addr: "a", pass: "IMPORTEDDB" } ] }',
        principal: actor,
        preference: MergePreference.update,
        preserveLocalSecrets: true,
      );
      expect(sameIdentity.stored, isTrue, reason: '${sameIdentity.failure}');
      var stored = (await storedTreeOf(h.service))! as Map<Object?, Object?>;
      expect(stored['servers'], [
        {'addr': 'a', 'pass': 'IMPORTEDDB'},
        {'addr': 'a', 'pass': 'LOCALDB'},
      ], reason: 'a secret value makes the pair DIFFERENT §49.3 elements: the local '
          'secret element survives unchanged and the import keeps its own — '
          'the pass never deep-merges into a protected secret descendant');

      // An element matched identically by §49.3 is one
      // element: the union dedupes it, the LOCAL secret copy is
      // what survives, and the pair does not duplicate.
      final exact = harness(initialText: '{ servers: [ { addr: "a", pass: "LOCALDB" } ] }');
      await exact.service.load(doc, principal: actor);
      final identical = await exact.service.importDocument(
        doc,
        '{ servers: [ { addr: "a", pass: "LOCALDB" } ] }',
        principal: actor,
        preference: MergePreference.update,
        preserveLocalSecrets: true,
      );
      expect(identical.stored, isTrue, reason: '${identical.failure}');
      stored = (await storedTreeOf(exact.service))! as Map<Object?, Object?>;
      expect(stored['servers'], [
        {'addr': 'a', 'pass': 'LOCALDB'}
      ], reason: 'the §49.3-identical pair appears once, as the local element');
      expect(exact.storage.text, isNot(contains('IMPORTEDDB')));
    });

    test('an untouched local secret array keeps its exact local order', () async {
      // Provenance bound: when Layer 1 already left the array as
      // the local document held it, re-asserting through the `both`
      // union must not reshuffle or duplicate what the merge never
      // changed. Local order here is two objects already, so
      // the union of two identical arrays returns them
      // element-for-element.
      final h = harness(initialText:
          '{ hosts: [ { user: "root", pass: "ROOTPASS" }, { user: "ops", pass: "LOCALDB" } ] }');
      await h.service.load(doc, principal: actor);

      final result = await h.service.importDocument(doc, '{ label: "imported" }',
          principal: actor, preference: MergePreference.update, preserveLocalSecrets: true);
      expect(result.stored, isTrue, reason: '${result.failure}');

      final stored = (await storedTreeOf(h.service))! as Map<Object?, Object?>;
      expect(stored['hosts'], [
        {'user': 'root', 'pass': 'ROOTPASS'},
        {'user': 'ops', 'pass': 'LOCALDB'},
      ], reason: 'the import never touched the array; the pass must not reorder it');
      expect(stored['label'], 'imported');
    });
  });

  group('the pass is permission-gated security behavior (§49.4)', () {
    test(
        'preserveLocalSecrets without settings_read_secret is a FORBIDDEN value, '
        'not a downgrade', () async {
      // Preservation READS the local secret to keep it; a principal that may
      // not read a secret may not ask the service to read one on its
      // behalf. The honest answer is the established refusal — never the
      // silently-downgraded plain merge, which would change what is stored.
      final events = <(String, Map<String, Object?>)>[];
      final h = harness(
        initialText: '{ label: "local", token: "LOCAL-SECRET" }',
        audit: (name, payload) => events.add((name, payload)),
      );
      await h.service.load(doc, principal: actor);
      final writer = writerWithoutSecretRead();
      expect(writer.has(AisetPermission.write), isTrue,
          reason: 'sanity: the principal may write; only the secret read is missing');

      final before = h.storage.text;
      final result = await h.service.importDocument(doc, '{ label: "imported" }',
          principal: writer, preserveLocalSecrets: true);

      expect(result.stored, isFalse);
      expect(result.failure?.code, AisetErrorCode.forbidden, reason: '${result.failure}');
      expect(result.diff.isEmpty, isTrue);
      expect(h.storage.text, before, reason: 'the refusal touches no byte of the store');

      // No answer surface echoes a secret: the failure, the result summary,
      // the diff and the audit record are codes, pointers and
      // permission names only.
      final surfaces = [
        '${result.failure}',
        result.toString(),
        result.diff.toMap().toString(),
        for (final (_, payload) in events) payload.toString(),
      ];
      for (final surface in surfaces) {
        expect(leaked(surface), isEmpty, reason: surface);
      }
      expect([for (final (name, _) in events) name], contains('rejected'));

      // And the same principal keeps working on the plain path: the gate
      // binds the pass, not the import.
      final plain = await h.service.importDocument(doc, '{ label: "imported" }',
          principal: writer, preference: MergePreference.update);
      expect(plain.stored, isTrue, reason: '${plain.failure}');
    });
  });

  group('the Import secret-write gate (F-4C-01, amendment 12)', () {
    /// Asserts the shared shape of a gate refusal: the established
    /// FORBIDDEN-class `SECRET_ACCESS_DENIED` value, pointer-only detail,
    /// the store byte-for-byte untouched, and no secret on any answer
    /// surface. [pointer] is the outermost secret path the refusal
    /// names.
    void expectSecretWriteRefused(
      AisetImportResult result,
      String before,
      String? storeText,
      String pointer,
    ) {
      expect(result.stored, isFalse);
      expect(result.failure?.code, AisetErrorCode.secretAccessDenied,
          reason: '${result.failure}');
      expect(result.failure?.detail, contains(pointer),
          reason: 'the refusal names the outermost secret POINTER');
      expect(result.diff.isEmpty, isTrue);
      expect(result.candidateText, isNull);
      expect(storeText, before, reason: 'the refusal touches no byte of the store');
      final surfaces = [
        '${result.failure}',
        result.toString(),
        result.diff.toMap().toString(),
      ];
      for (final surface in surfaces) {
        expect(leaked(surface), isEmpty, reason: surface);
      }
    }

    test('overwriting a local secret without settings_edit_secret is refused (preserve off)',
        () async {
      // THE gap F-4C-01 records: the same two documents, the
      // same `update` preference, as the slice-4a OFF test above —
      // but the principal does NOT hold `settings_edit_secret`. Where
      // 4a silently stored the imported secret, the import now refuses.
      const before = '{ label: "local", token: "LOCAL-SECRET" }';
      final events = <(String, Map<String, Object?>)>[];
      final h = harness(initialText: before, audit: (name, payload) => events.add((name, payload)));
      await h.service.load(doc, principal: actor);
      final writer = writerWithoutSecretRead();

      final result = await h.service.importDocument(
          doc, '{ label: "imported", token: "IMPORTED-SECRET" }',
          principal: writer, preference: MergePreference.update);

      expectSecretWriteRefused(result, before, h.storage.text, '/token');
      expect([for (final (name, _) in events) name], contains('rejected'));
      for (final (_, payload) in events) {
        expect(leaked(payload.toString()), isEmpty,
            reason: 'the audit record carries the pointer, never a value: $payload');
      }

      // Anti-over-fire: the SAME principal importing a change that does
      // not touch a secret still commits.
      final openOnly = await h.service.importDocument(doc, '{ label: "imported" }',
          principal: writer, preference: MergePreference.update);
      expect(openOnly.stored, isTrue, reason: '${openOnly.failure}');
      expect(((await storedTreeOf(h.service))! as Map<Object?, Object?>)['token'],
          'LOCAL-SECRET');
    });

    test('inserting a fresh secret where the local document has none is refused', () async {
      // The gate is not only about overwrites: a new secret at a
      // secret-governed pointer the local tree lacks is a WRITE, and a
      // principal without `settings_edit_secret` may not land one through an
      // import any more than through `setValue`.
      const before = '{ label: "local" }';
      final h = harness(initialText: before);
      await h.service.load(doc, principal: actor);

      final result = await h.service.importDocument(
          doc, '{ label: "local", token: "FRESH-SECRET" }',
          principal: writerWithoutSecretRead(), preference: MergePreference.update);

      expectSecretWriteRefused(result, before, h.storage.text, '/token');
    });

    test('changing a secret subtree root is refused and names the subtree, not a leaf',
        () async {
      // `/db` is itself declared secret, so the outermost secret is the
      // subtree root and that is the pointer the refusal reports — the same
      // granularity the staged write uses for a secret subtree.
      const before = '{ db: { host: "local-host", pass: "LOCALDB" } }';
      final h = harness(initialText: before);
      await h.service.load(doc, principal: actor);

      final result = await h.service.importDocument(
          doc, '{ db: { host: "imported-host", pass: "IMPORTEDDB" } }',
          principal: writerWithoutSecretRead(), preference: MergePreference.update);

      expectSecretWriteRefused(result, before, h.storage.text, '/db');
    });

    test('an array replacement that drops the local secret element is refused; a base-wins '
        'import that keeps it is not', () async {
      // The amendment-45 hole at the GATE level: under
      // `preference: update` a replace-mode merge lets the
      // incoming (stripped) array win, and dropping the local
      // secret element IS a secret write a principal without
      // `settings_edit_secret` may not commit — the shape the
      // first OFF group above lets through only because its
      // principal HOLDS the permission. The base-wins direction of the
      // same pair keeps the local array identically, writes no
      // secret, and must NOT be refused.
      const before =
          '{ label: "local", token: "LOCAL-SECRET", hosts: [ { user: "root", pass: "ROOTPASS" } ] }';
      final h = harness(initialText: before);
      await h.service.load(doc, principal: actor);
      final stripped = (await h.service.exportDocument(doc, principal: actor)).sourceText!;
      final writer = writerWithoutSecretRead();

      // Anti-over-refire: the base-wins direction keeps the element.
      final kept = await h.service.importDocument(doc, stripped, principal: writer);
      expect(kept.failure, isNull, reason: '${kept.failure}');
      expect(kept.stored, isTrue);

      // Fresh document, the update-wins direction: the array
      // replacement drops the local secret element.
      const fresh =
          '{ label: "local", token: "LOCAL-SECRET", hosts: [ { user: "root", pass: "ROOTPASS" } ] }';
      final g = harness(initialText: fresh);
      await g.service.load(doc, principal: actor);
      final result = await g.service.importDocument(doc, stripped,
          principal: writer, preference: MergePreference.update);

      expectSecretWriteRefused(result, fresh, g.storage.text, '/hosts/0');
    });

    test('an import that only OMITS a secret is not a write and commits', () async {
      // Amendment 45 / §49.4, pinned against the gate: the
      // incoming copy carries no `token`, base-merge keeps the local
      // secret byte-identical, so NOTHING secret is written and
      // the gate must not fire. (The OFF twin at the top of this
      // file shows what a changed secret looks like.)
      const before = '{ label: "local", token: "LOCAL-SECRET" }';
      final h = harness(initialText: before);
      await h.service.load(doc, principal: actor);

      final result = await h.service.importDocument(doc, '{ label: "imported" }',
          principal: writerWithoutSecretRead(), preference: MergePreference.update);

      expect(result.failure, isNull, reason: '${result.failure}');
      expect(result.stored, isTrue);
      final stored = (await storedTreeOf(h.service))! as Map<Object?, Object?>;
      expect(stored['token'], 'LOCAL-SECRET',
          reason: 'the omitted secret survives unchanged; that is not a secret write');
      expect(stored['label'], 'imported');
    });

    test('re-importing the identical secret value is not a write and commits', () async {
      // The value at the secret pointer is unchanged, so
      // a principal without `settings_edit_secret` is not stopped: it is
      // not writing anything new under the secret.
      const before = '{ label: "local", token: "LOCAL-SECRET" }';
      final h = harness(initialText: before);
      await h.service.load(doc, principal: actor);

      final result = await h.service.importDocument(
          doc, '{ label: "imported", token: "LOCAL-SECRET" }',
          principal: writerWithoutSecretRead(), preference: MergePreference.update);

      expect(result.failure, isNull, reason: '${result.failure}');
      expect(result.stored, isTrue);
      expect(((await storedTreeOf(h.service))! as Map<Object?, Object?>)['token'],
          'LOCAL-SECRET');
    });

    test(
        'the gate runs AFTER Layer 2: a preserving import whose secret overwrite was '
        'unded is not refused, while a fresh secret the pass keeps still is', () async {
      // The ordering the brief demands be pinned explicitly.
      // `readerButNotSecretEditor` holds `settings_read_secret` (so the
      // Layer-2 pass is permitted) but NOT `settings_edit_secret`.
      //
      // (i) It imports an overwrite of a local secret with
      // `preserveLocalSecrets: true`. Layer 2 UNDOES the secret overwrite
      // before the gate looks, so the merged tree holds the LOCAL
      // secret unchanged — no secret is written — and the gate does NOT
      // refuse. The open change still lands.
      const before = '{ label: "local", token: "LOCAL-SECRET" }';
      final h = harness(initialText: before);
      await h.service.load(doc, principal: actor);
      final reader = readerButNotSecretEditor();

      final preserved = await h.service.importDocument(
        doc,
        '{ label: "imported", token: "IMPORTED-SECRET" }',
        principal: reader,
        preference: MergePreference.update,
        preserveLocalSecrets: true,
      );
      expect(preserved.failure, isNull,
          reason: 'Layer 2 undid the secret write, so the gate has nothing to refuse: '
              '${preserved.failure}');
      expect(preserved.stored, isTrue);
      final stored = (await storedTreeOf(h.service))! as Map<Object?, Object?>;
      expect(stored['token'], 'LOCAL-SECRET');
      expect(stored['label'], 'imported');
      expect(h.storage.text, isNot(contains('IMPORTED-SECRET')));

      // (ii) A gate ordering is only real if a preserving import that
      // DOES write a secret is still refused. Same principal, but
      // the local document has no `hosts` array, so the imported
      // secret-bearing array is a FRESH secret §49.4 keeps — a genuine
      // secret write the pass does not undo.
      const freshBefore = '{ label: "local" }';
      final g = harness(initialText: freshBefore);
      await g.service.load(doc, principal: actor);
      final refused = await g.service.importDocument(
        doc,
        '{ label: "local", hosts: [ { user: "root", pass: "ROOTPASS" } ] }',
        principal: reader,
        preference: MergePreference.update,
        preserveLocalSecrets: true,
      );
      expectSecretWriteRefused(refused, freshBefore, g.storage.text, '/hosts/0');
    });
  });

  group('validation stays the authority for an incomplete copy', () {
    test('a complete import into a required-secret document commits with the pass on',
        () async {
      // The pass adds no spurious validation failure: the local document
      // has the required secret, the merged tree therefore still
      // has it, and the commit succeeds with the local secret
      // preserved. This is the "required secret preserved ⇒ no validation
      // problem" behavior; what a stripped copy cannot get past is
      // the incoming-source check, pinned next.
      final h = harness(
          initialText: '{ label: "local", token: "LOCAL-SECRET" }', requiredToken: true);
      await h.service.load(doc, principal: actor);

      final result = await h.service.importDocument(
        doc,
        '{ label: "imported", token: "IMPORTED-SECRET" }',
        principal: actor,
        preference: MergePreference.update,
        preserveLocalSecrets: true,
      );

      expect(result.failure, isNull, reason: '${result.failure}');
      expect(result.stored, isTrue);
      final stored = (await storedTreeOf(h.service))! as Map<Object?, Object?>;
      expect(stored['token'], 'LOCAL-SECRET');
      expect(stored['label'], 'imported');
    });

    test(
        'a stripped copy with an absent REQUIRED secret is refused with the flag ON, exactly as OFF',
        () async {
      // Amendment 45: omission CAN make the copy honestly
      // incomplete, the copy is LABELED and deliberately NOT fixed
      // up, and validation remains the authority on that. So the
      // required-secret round trip stops at the incoming-source check (IO-04)
      // BEFORE any merge or pass — the local secret is safe either way.
      // The pass adds no route around that refusal. (The brief's
      // optimistic "commit still succeeds" wording is unreachable for
      // this shape: the refusal happens upstream of the
      // pass, byte-identically with and without the flag.)
      final h = harness(initialText: '{ label: "local", token: "LOCAL-SECRET" }', requiredToken: true);
      await h.service.load(doc, principal: actor);
      final stripped = (await h.service.exportDocument(doc, principal: actor)).sourceText!;
      expect(tree(stripped).containsKey('token'), isFalse, reason: stripped);

      final before = h.storage.text;
      for (final preserve in [true, false]) {
        final result = await h.service.importDocument(doc, stripped,
            principal: actor, preference: MergePreference.update, preserveLocalSecrets: preserve);
        expect(result.stored, isFalse, reason: 'preserve: $preserve');
        expect(result.failure?.code, AisetErrorCode.validationError,
            reason: 'preserve: $preserve -> ${result.failure}');
        expect([for (final issue in result.failure!.issues) issue.rule], contains('required'),
            reason: 'the refusal names the absent required secret by POINTER, never by value');
        expect(h.storage.text, before, reason: 'preserve: $preserve');
        expect(h.storage.text, contains('LOCAL-SECRET'));
        expect(leaked('${result.failure}'), isEmpty);
      }
    });
  });
}
