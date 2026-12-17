/// Phase **P3**: the sensitive-source policy of
/// `spec_aiset_extensions.md` D4 — "Writes reject `REDACTED` in key fields".
///
/// This suite pins ONE authorization rung: a key an operation
/// CREATES must not be named the redaction marker. The library never
/// produces that text — it refuses an inaccessible raw source instead of
/// emitting a redacted copy — so the rung answers a HOSTILE
/// input: a caller that copied a redacted representation and submitted it
/// as real data would store a marker that looks like content and silently
/// corrupts the document. It is not a leak: the text is
/// already a placeholder.
///
/// Four properties are pinned, each by cases a mutation of the gate
/// alone turns RED:
///
/// 1. **Every key-creating route refuses the name**: `add` of
///    `/parent/REDACTED`, `set` where the object does not hold
///    the key yet, `rename` INTO the marker, and a nested marker key
///    inside a submitted container — on BOTH container-writing
///    routes, `set` and `add` (including `/arr/-`), so the same pasted
///    blob cannot enter through the door the other route refused.
/// 2. **Keys only, never values.** The marker as an appended array
///    ITEM and as an ordinary value stores: D4's reference
///    predicate reads KEY fields, and scanning every string
///    would invent a redaction feature this architecture
///    deliberately does not have. Case matters the same way: only the
///    exact spelling is reserved.
/// 3. **Overwriting is not creating.** A document that already carries a
///    marker key (a host's legacy row: the engine refuses to
///    create one, so only stored bytes can hold it)
///    stays editable under that name, a rename that keeps the name is not
///    a new key, and the name can be renamed away or removed — the
///    repair paths for a row this gate will never let you create.
/// 4. **The rung never outranks another answer.** A rights denial
///    (`FORBIDDEN`/`SECRET_ACCESS_DENIED`), a governance veto and a
///    malformed-input veto still decide first: making a hostile
///    NAME the loudest answer would hide WHO may write here, which
///    is the ordering rule this pipeline already follows for `rename`.
///
/// A fifth property belongs to the ROUTE rather than the rung, and
/// it is pinned by the `importDocument` group below: Import builds its
/// candidate from the incoming text without ever running a
/// staged operation, so the operation gate alone left a second door for the
/// same pasted blob. `service.dart`'s `_firstNewMarkerKey`
/// asks the identical question of the final candidate (finding R5-01), in
/// BOTH modes, and refuses with the FORBIDDEN class the
/// sibling import gates use.
///
/// The last group records the D4 **template fallback** half as
/// structurally absent: the reference refuses a `TemplateRef`
/// whose `default` is the marker, but this grammar has no
/// placeholder in an object-key position at all, so the rung needs no
/// fallback branch and this suite pins the absence rather than
/// pretending to cover it.
///
/// A refusal here is an `AisetVeto` shape: the batch answers
/// `VALIDATION_ERROR` with one `operation` issue and stores
/// nothing (`SPEC.md` amendment 8).
///
/// Hermetic: memory storage, no fixture file, no Python clone, no
/// `AISET_PYTHON_BASELINE`.
library;

import 'package:aiset_core/aiset_core.dart';
import 'package:test/test.dart';

/// The document id every case registers under.
const String doc = 'cfg';

/// The redaction marker D4 refuses as a key name. Written as adjacent
/// literals so a reader sees which sentinel is at issue.
const String marker = 'REDA' 'CTED';

/// The pointer of a marker key inside the open `box` object.
const String markerKeyPointer = '/box/$marker';

/// One object per shape the gate has to distinguish:
///
/// * `box` — an OPEN object (`additional_children`): the position where
///   a hostile key would land, and the reason no descriptor can
///   answer D4 by itself.
/// * `mark` — an open object whose document already
///   holds a marker key, so overwriting it can be told from creating it.
/// * `fixed` — a CLOSED object: the governance veto ("not permitted")
///   must stay the answer for an undeclared name.
/// * `roBox` / `secBox` — open objects whose dynamic child is
///   `read_only` / `secret`: the creation gate's rights
///   denial must outrank the marker veto.
/// * `arr` — an array with an `any` item: the append token creates
///   an item and never a key.
const String descriptorSource = '''
{ descriptor_version: "1.0", root: { type: "object", children: {
    box:   { type: "object", apply: "live", additional_children: { type: "any" } },
    mark:  { type: "object", apply: "live", additional_children: { type: "any" } },
    fixed: { type: "object", apply: "live", children: { open: { type: "int" } } },
    roBox: { type: "object", apply: "live", additional_children: { type: "int", read_only: true } },
    secBox:{ type: "object", apply: "live", additional_children: { type: "int", secret: true } },
    arr:   { type: "array", apply: "live", children: { type: "any" } } } } }
''';

/// The stored document. `mark` holds the marker key
/// QUOTED: a name the host wrote earlier. The engine refuses
/// to create one, so seeding the source is the only way to ask
/// the overwrite question, and the quotes keep the byte-level
/// assertions unambiguous.
String storedDoc({int n = 1}) =>
    '{ box: { keep: 1 }, mark: { "$marker": $n }, fixed: { open: 1 }, '
    'roBox: { }, secBox: { }, arr: [1] }';

/// The fully-permitted local principal.
Principal get actor => Principal.demo();

/// A writer that may not edit a `secret` subtree: the
/// principal the gate-precedence case answers to.
Principal get noSecrets => Principal(
      'w',
      AisetPermission.all.difference({AisetPermission.editSecret}),
    );

/// One case: a fresh service over its own memory store.
class Harness {
  /// Registers [doc] over [initial] under [descriptor].
  Harness({String? initial, String? descriptor}) {
    store = AisetMemoryStorage(initialText: initial ?? storedDoc());
    service = AisetService()
      ..register(AisetDocumentRegistration(
        documentId: doc,
        storage: store,
        descriptorSource: descriptor ?? descriptorSource,
      ));
  }

  late final AisetMemoryStorage store;
  late final AisetService service;
  late final Future<RevisionPair> pair = service.revisionPair(doc, principal: actor);

  /// Runs one batch and returns the answer.
  Future<AisetWriteResult> run(List<AisetOperation> ops,
      {Principal? principal, bool dryRun = false}) async {
    final expected = await pair;
    return service.applyOperations(doc, ops,
        expected: expected, principal: principal ?? actor, dryRun: dryRun);
  }

  /// The pointers `box` holds, in source order.
  List<String> boxKeys() => objectKeys('box');

  /// The keys of the top-level [name] object, in source order.
  List<String> objectKeys(String name) =>
      [for (final key in (storeValue()[name]! as Map).keys) key! as String];

  /// The stored text; every case starts from a document that exists.
  String get text => store.text!;

  /// The decoded stored tree of the document as it stands now.
  Map<Object?, Object?> storeValue() =>
      Json5Document(text).storedValue()! as Map<Object?, Object?>;
}

/// The `rule@path` spelling of every issue a result reported.
List<String> issuePaths(AisetWriteResult result) =>
    [for (final issue in result.issues) '${issue.rule}@${issue.path}'];

void main() {
  group('P3: a key an operation creates cannot be the marker', () {
    test('`add` of /box/REDACTED is refused and stores nothing', () async {
      final h = Harness();
      final before = h.text;

      final result = await h.run([
        AisetOperation(
            kind: AisetOperationKind.add, path: markerKeyPointer, valueText: '1'),
      ]);

      expect(result.stored, isFalse);
      expect(result.failure?.code, equals('VALIDATION_ERROR'));
      expect(issuePaths(result), equals(['operation@$markerKeyPointer']),
          reason: 'the refusal is the batch\'s one `operation` issue, naming '
              'the operation\'s own pointer (SPEC.md amendment 8)');
      expect(result.issues.single.message, contains(marker),
          reason: 'the message has to say which name is impossible: '
              '${result.issues.single.message}');
      expect(h.text, equals(before),
          reason: 'a pre-commit refusal leaves the source byte-identical');
    });

    test('`set` that would create the key is refused', () async {
      // `box` does not hold the name, so this `set` CREATES
      // it — the route an editor's new-field commit takes,
      // and the hole D4 closes.
      final h = Harness();
      final result = await h.run([
        AisetOperation(
            kind: AisetOperationKind.set, path: markerKeyPointer, valueText: '"x"'),
      ]);
      expect(result.stored, isFalse);
      expect(issuePaths(result), equals(['operation@$markerKeyPointer']));
      expect(h.boxKeys(), equals(['keep']), reason: h.text);
    });

    test('`rename` into the marker is refused', () async {
      final h = Harness();
      final result = await h.run([
        AisetOperation(kind: AisetOperationKind.rename, path: '/box/keep', to: marker),
      ]);
      expect(result.stored, isFalse);
      expect(issuePaths(result), equals(['operation@/box/keep']));
      expect(h.boxKeys(), equals(['keep']),
          reason: 'the rename must not have moved the name: ${h.text}');
    });

    test('a marker key nested inside a submitted container is refused', () async {
      // The whole-subtree form: the addressed pointer is an open
      // object that exists, so nothing about the
      // operation's own path names the marker, yet the
      // batch would persist the sentinel one level down. The
      // descendant walk the protections already make reaches it.
      final h = Harness();
      final result = await h.run([
        AisetOperation(
            kind: AisetOperationKind.set,
            path: '/box',
            valueText: '{ keep: 1, "$marker": 2 }'),
      ]);
      expect(result.stored, isFalse);
      expect(issuePaths(result), equals(['operation@/box']),
          reason: 'the issue names the operation, the detail names the key');
      expect(result.issues.single.message, contains('/box/$marker'),
          reason: 'the refusal points at the position that cannot be created: '
              '${result.issues.single.message}');
      expect(h.boxKeys(), equals(['keep']));
    });

    test('the dry run answers the same refusal', () async {
      // One engine, one stage: a preview that promised the write
      // would succeed would send the user to a failing commit.
      final h = Harness();
      final result = await h.run([
        AisetOperation(
            kind: AisetOperationKind.add, path: markerKeyPointer, valueText: '1'),
      ], dryRun: true);
      expect(result.stored, isFalse);
      expect(issuePaths(result), equals(['operation@$markerKeyPointer']));
      expect(h.text, equals(storedDoc()));
    });

    test('the refusal travels the named validation surface too', () async {
      final h = Harness();
      final result = await h.service.validateOperations(
        doc,
        [
          AisetOperation(
              kind: AisetOperationKind.add, path: markerKeyPointer, valueText: '1'),
        ],
        expected: await h.pair,
        principal: actor,
      );
      expect(issuePaths(result), equals(['operation@$markerKeyPointer']));
      expect(h.text, equals(storedDoc()));
    });
  });

  group('P3: the gate asks the key name and nothing else', () {
    test('the marker as an appended array item stores', () async {
      // `-` creates an ITEM, not a key. Treating every
      // string as suspect would turn an authorization rung into a
      // redaction feature — the surface D4's other clause says this
      // library deliberately does not have.
      final h = Harness();
      final result = await h.run([
        AisetOperation(
            kind: AisetOperationKind.add, path: '/arr/-', valueText: '"$marker"'),
      ]);
      expect(result.stored, isTrue, reason: '${result.failure} ${result.issues}');
      expect((h.storeValue()['arr']! as List).last, equals(marker),
          reason: 'the value is data, and data is not this gate\'s question');
    });

    test('the marker as an ordinary value stores', () async {
      final h = Harness();
      final result = await h.run([
        AisetOperation(
            kind: AisetOperationKind.set, path: '/box/keep', valueText: '"$marker"'),
      ]);
      expect(result.stored, isTrue, reason: '${result.failure} ${result.issues}');
      expect(h.storeValue()['box'], equals({'keep': marker}));
    });

    test('only the exact spelling is reserved', () async {
      // The marker is a literal, case-sensitive sentinel, exactly as in
      // the reference. A key that merely resembles
      // it is the user's data, and refusing it would turn the
      // reserved word into a naming policy.
      final h = Harness();
      final variants = ['redacted', 'Redacted', '${marker}_', 'X$marker'];
      final result = await h.run([
        for (final name in variants)
          AisetOperation(
              kind: AisetOperationKind.add, path: '/box/$name', valueText: '1'),
      ]);
      expect(result.stored, isTrue, reason: '${result.failure} ${result.issues}');
      expect(h.boxKeys(), equals(['keep', ...variants]), reason: h.text);
    });

    test('a marker key the descriptor DECLARES is still refused', () async {
      // A host could ship a descriptor naming the marker as an
      // ordinary child. The governance answer there is
      // "permitted", so only this rung refuses the name, and it
      // has to do so on both routes: `set` (which asks the
      // descriptor) and `add` (which asks the creation gate).
      const declared = '''
{ descriptor_version: "1.0", root: { type: "object", children: {
    box: { type: "object", apply: "live", additional_children: { type: "any" } },
    cfg: { type: "object", apply: "live", children: {
             "$marker": { type: "int" } } } } } }
''';
      final h = Harness(initial: '{ box: { }, cfg: { } }', descriptor: declared);

      final added = await h.run([
        AisetOperation(kind: AisetOperationKind.add, path: '/cfg/$marker', valueText: '1'),
      ]);
      expect(added.stored, isFalse);
      expect(issuePaths(added), equals(['operation@/cfg/$marker']));

      // The second route needs the FIRST batch to
      // have stored nothing, so this is the order the
      // two answers cannot be swapped in.
      final set = await h.run([
        AisetOperation(kind: AisetOperationKind.set, path: '/cfg/$marker', valueText: '1'),
      ]);
      expect(set.stored, isFalse, reason: 'the `set` route asks the same name');
      expect(set.issues.single.message, contains('/cfg/$marker'));
    });

    test('`add` of a value containing a marker key is refused', () async {
      // The route that the `set` case above does NOT
      // cover: `add /box/blob` and the append token
      // both write a whole submitted value, and
      // an `add` of an array item creates no
      // key of its own at all. Without the shared walk the same pasted
      // blob would store through `add` after `set` refused it.
      final h = Harness();
      final named = await h.run([
        AisetOperation(
            kind: AisetOperationKind.add,
            path: '/box/blob',
            valueText: '{ inner: 1, "$marker": 2 }'),
      ]);
      expect(named.stored, isFalse);
      expect(named.issues.single.message, contains('/box/blob/$marker'),
          reason: 'the refusal names the key inside the added value: '
              '${named.issues.single.message}');

      final appended = await h.run([
        AisetOperation(
            kind: AisetOperationKind.add,
            path: '/arr/-',
            valueText: '{ "$marker": 3 }'),
      ]);
      expect(appended.stored, isFalse,
          reason: 'an appended object still creates the name');
      expect(appended.issues.single.message, contains('/arr/1/$marker'),
          reason: 'the position is the item the append selected: '
              '${appended.issues.single.message}');
      expect(h.text, equals(storedDoc()), reason: 'both refusals store nothing');
    });
  });

  group('P3: overwriting a marker key that already exists is allowed', () {
    test('`set` on the existing key stores', () async {
      // The document came to us holding the name. The caller is changing
      // a VALUE and the key name survives untouched:
      // refusing here would make an existing bad row impossible to repair.
      final h = Harness();
      final result = await h.run([
        AisetOperation(
            kind: AisetOperationKind.set, path: '/mark/$marker', valueText: '"fixed"'),
      ]);
      expect(result.stored, isTrue, reason: '${result.failure} ${result.issues}');
      expect((h.storeValue()['mark']! as Map)[marker], equals('fixed'));
      expect(h.text, contains('"$marker"'),
          reason: 'the name stays: only its value moved');
    });

    test('`rename` that keeps the marker name is not a new key', () async {
      final h = Harness();
      final result = await h.run([
        AisetOperation(
            kind: AisetOperationKind.rename, path: '/mark/$marker', to: marker),
      ]);
      expect(result.stored, isTrue, reason: '${result.failure} ${result.issues}');
      expect(h.objectKeys('mark'), equals([marker]), reason: h.text);
    });

    test('a rename AWAY from the marker is allowed', () async {
      // The repair path: the engine refuses to create the
      // name, so getting rid of one a host already stored must work.
      final h = Harness();
      final result = await h.run([
        AisetOperation(
            kind: AisetOperationKind.rename, path: '/mark/$marker', to: 'realName'),
      ]);
      expect(result.stored, isTrue, reason: '${result.failure} ${result.issues}');
      expect(h.objectKeys('mark'), equals(['realName']), reason: h.text);
    });

    test('removing the existing marker key is allowed', () async {
      // `remove` deletes a name. This gate exists to stop a name
      // from being persisted, so a removal is never its question.
      final h = Harness();
      final result = await h.run([
        AisetOperation(kind: AisetOperationKind.remove, path: '/mark/$marker'),
      ]);
      expect(result.stored, isTrue, reason: '${result.failure} ${result.issues}');
      expect(h.objectKeys('mark'), isEmpty, reason: h.text);
    });

    test('`add` of the existing name is still refused', () async {
      // The one place the overwrite exception
      // does NOT apply, and the reason: `add`
      // is the CREATE operation, the object already
      // holds the name, and the splice would refuse it as a
      // duplicate anyway. The reserved-name answer is the earlier and
      // more useful one, so the case pins which of the
      // two vetoes the caller sees.
      final h = Harness();
      final result = await h.run([
        AisetOperation(kind: AisetOperationKind.add, path: '/mark/$marker', valueText: '2'),
      ]);
      expect(result.stored, isFalse);
      expect(issuePaths(result), equals(['operation@/mark/$marker']));
      expect(result.issues.single.message, contains('is reserved'),
          reason: 'not the duplicate-key veto: ${result.issues.single.message}');
      expect(h.text, equals(storedDoc()), reason: 'nothing moved');
    });
  });

  group('P3: importDocument cannot introduce the marker key either', () {
    // Import answers the D4 question of the FINAL
    // candidate (`service.dart`'s `_firstNewMarkerKey`), because a
    // merged or replaced tree is built from the incoming text without
    // ever running a staged operation. These cases pin that the
    // door the operation gate closed has no second opening, and that
    // the refusal is the FORBIDDEN class of the sibling import gates,
    // not an `operation` veto.
    const blob = '{ box: { keep: 1, "$marker": 2 } }';

    test('a merge that would create the key is refused and stores nothing',
        () async {
      final h = Harness();
      final before = h.text;
      final result = await h.service.importDocument(doc, blob, principal: actor);

      expect(result.stored, isFalse, reason: '${result.failure}');
      expect(result.failure?.code, equals('FORBIDDEN'),
          reason: 'an import refusal is the code-level class the read_only and '
              'const import gates use — there is no operation to blame: '
              '${result.failure}');
      expect(result.failure?.issues, isEmpty,
          reason: 'FORBIDDEN is the answer of the whole call, not a per-operation '
              'issue: ${result.failure?.issues}');
      expect(result.diff.isEmpty, isTrue,
          reason: 'a refusal reports no diff at all: ${result.diff}');
      expect(result.failure?.detail, contains('/box/$marker'),
          reason: 'the detail names the created position: '
              '${result.failure?.detail}');
      expect(h.text, equals(before),
          reason: 'a pre-commit refusal leaves the source byte-identical');
      expect(h.boxKeys(), equals(['keep']), reason: h.text);
    });

    test('`replaceDocument` refuses the same blob, which the merge case '
        'does not cover', () async {
      // The replacement's candidate is the incoming
      // source VERBATIM, so its tree is built on a
      // different line than a merge's. The same pasted blob must
      // not walk through the second door.
      final h = Harness();
      final before = h.text;
      final result = await h.service.importDocument(
        doc,
        blob,
        principal: actor,
        mode: ImportMode.replaceDocument,
      );

      expect(result.stored, isFalse, reason: '${result.failure}');
      expect(result.failure?.code, equals('FORBIDDEN'));
      expect(result.failure?.detail, contains('/box/$marker'));
      expect(h.text, equals(before), reason: 'nothing is stored: ${h.text}');
      expect(h.boxKeys(), equals(['keep']), reason: h.text);
    });

    test('a marker key the stored document already holds is re-written',
        () async {
      // The repair route, symmetric with the `set`-on-existing
      // case above. `mark` carries the name from its
      // initial text — the ONLY way it can get there, since no
      // write path creates it — and re-writing that
      // value changes a value, not a name.
      final h = Harness();
      final result = await h.service.importDocument(
        doc,
        '{ mark: { "$marker": 7 } }',
        principal: actor,
        preference: MergePreference.update,
      );

      expect(result.stored, isTrue, reason: '${result.failure}');
      expect((h.storeValue()['mark']! as Map)[marker], equals(7),
          reason: 'the existing row is repairable through import');
      expect(h.objectKeys('mark'), equals([marker]),
          reason: 'the name stands: only its value moved. The QUOTES are '
              'not asserted: a merged import re-encodes its candidate from '
              'the tree, and `REDACTED` is a legal unquoted JSON5 key, so '
              'the byte spelling legitimately differs from the source '
              '`set` route preserves. ${h.text}');
    });

    test('the same repair answer holds for a replacement', () async {
      // `replaceDocument` is the mode that genuinely
      // removes what the incoming file omits, so it needs the
      // "already held" exception for its own
      // reasons: an incoming file that carries the stored
      // marker row with a new value is a repair, not a creation.
      final h = Harness();
      final result = await h.service.importDocument(
        doc,
        '{ box: { keep: 1 }, mark: { "$marker": 9 } }',
        principal: actor,
        mode: ImportMode.replaceDocument,
      );

      expect(result.stored, isTrue, reason: '${result.failure}');
      expect((h.storeValue()['mark']! as Map)[marker], equals(9));
    });

    test('a normal import key is unaffected (regression guard)', () async {
      // The sweep asks the marker name and nothing
      // else: an ordinary new key in an open object is the
      // shipped import behaviour and must stay
      // storable.
      final h = Harness();
      final result = await h.service.importDocument(
          doc, '{ box: { fresh: 1 } }',
          principal: actor);

      expect(result.stored, isTrue, reason: '${result.failure}');
      expect(h.boxKeys(), equals(['keep', 'fresh']), reason: h.text);
    });

    test('the marker as an imported VALUE stores — keys only, as on the '
        'operation route', () async {
      // The scope guard of this phase: the new sweep is hostile-input
      // REJECTION, not a redaction feature. Refusing a marker-valued
      // import would turn an authorization rung into a content policy the
      // reference does not have either.
      final h = Harness();
      final result = await h.service.importDocument(
        doc,
        '{ box: { keep: "$marker" } }',
        principal: actor,
        preference: MergePreference.update,
      );

      expect(result.stored, isTrue, reason: '${result.failure}');
      expect((h.storeValue()['box']! as Map)['keep'], equals(marker));
    });

    test('a marker key nested inside a container the stored tree lacks is '
        'refused one level down', () async {
      // The top-level shape shows nothing: `inner` is the container
      // THIS import brings in, so every name inside it is a creation
      // one level below a pointer the document already holds.
      final h = Harness();
      final before = h.text;
      final result = await h.service.importDocument(
        doc,
        '{ box: { inner: { "$marker": 1 } } }',
        principal: actor,
      );

      expect(result.stored, isFalse, reason: '${result.failure}');
      expect(result.failure?.code, equals('FORBIDDEN'));
      expect(result.failure?.detail, contains('/box/inner/$marker'),
          reason: 'the OUTERMOST created name is the one inside the new '
              'subtree: ${result.failure?.detail}');
      expect(h.text, equals(before));
    });

    test('a dry-run preview of the marker blob is NOT gated (it stores '
        'nothing)', () async {
      // The condition of every sibling import gate: a
      // preview is not a write. Pinned because the
      // `!dryRun` guard is a decision, not an accident, and
      // because a preview that refused where the commit
      // succeeds would be the inverse defect.
      final h = Harness();
      final result = await h.service.importDocument(
        doc,
        blob,
        principal: actor,
        dryRun: true,
      );

      expect(result.failure, isNull, reason: '${result.failure}');
      expect(result.stored, isFalse, reason: 'a preview never stores');
      expect(h.text, equals(storedDoc()));
    });
  });

  group('P3: the gate never outranks another answer', () {
    test('an undeclared position keeps reporting the governance veto', () async {
      // `fixed` is CLOSED, so the marker is not permitted there
      // for a reason that has nothing to do with redaction. Both answers
      // are `operation` vetoes, so only the detail distinguishes them, and
      // the descriptor's is the one that must survive.
      final h = Harness();
      final result = await h.run([
        AisetOperation(
            kind: AisetOperationKind.add, path: '/fixed/$marker', valueText: '1'),
      ]);
      expect(result.stored, isFalse);
      expect(result.issues.single.message, contains('is not permitted at'),
          reason: 'expected the governance veto, got: ${result.issues.single.message}');
    });

    test('a read-only dynamic child keeps its FORBIDDEN answer', () async {
      final h = Harness();
      final result = await h.run([
        AisetOperation(
            kind: AisetOperationKind.add, path: '/roBox/$marker', valueText: '1'),
      ]);
      expect(result.stored, isFalse);
      expect(result.failure?.code, equals('FORBIDDEN'),
          reason: 'creating a read-only value is a rights denial, not an '
              'operation veto: ${result.failure} ${result.issues}');
    });

    test('a secret dynamic child keeps its SECRET_ACCESS_DENIED answer', () async {
      // The existing `editSecret` rungs of this file and this new one
      // can answer at the same position. A principal that may not create
      // a secret must still get the whole-batch redacted denial
      // (`SPEC.md` amendments 6 and 26) rather than a per-operation
      // veto about a name.
      final h = Harness();
      final result = await h.run([
        AisetOperation(
            kind: AisetOperationKind.add, path: '/secBox/$marker', valueText: '1'),
      ], principal: noSecrets);
      expect(result.stored, isFalse);
      expect(result.failure?.code, equals('SECRET_ACCESS_DENIED'),
          reason: '${result.failure} ${result.issues}');
    });

    test('a `set` of a marker key under a secret dynamic child keeps the '
        'SECRET_ACCESS_DENIED answer', () async {
      // The same precedence on the `set` route: that gate's own
      // `editSecret` rung already answers here, and a
      // dry run would otherwise report a per-operation veto where the
      // whole-batch redacted denial is the honest answer.
      final h = Harness();
      final result = await h.run([
        AisetOperation(
            kind: AisetOperationKind.set, path: '/secBox/$marker', valueText: '1'),
      ], principal: noSecrets);
      expect(result.stored, isFalse);
      expect(result.failure?.code, equals('SECRET_ACCESS_DENIED'),
          reason: '${result.failure} ${result.issues}');
    });

    test('a rename of a protected key keeps its rights answer even into the marker',
        () async {
      // The rename's own ordering rule: the node protections are
      // answered BEFORE the argument check, so the value of the
      // rename never hides who is not allowed to do it. `fixed.open`
      // is a fixed declared child, so `FORBIDDEN` stands even
      // though `to` is a name this gate also refuses.
      final h = Harness();
      final result = await h.run([
        AisetOperation(
            kind: AisetOperationKind.rename, path: '/fixed/open', to: marker),
      ]);
      expect(result.failure?.code, equals('FORBIDDEN'),
          reason: '${result.failure} ${result.issues}');
      expect(result.issues, isEmpty,
          reason: 'a rights denial is the answer of the whole call, reported '
              'without an operation issue that would name the submitted key');
    });

    test('a missing value_text is refused before the key name is asked', () async {
      final h = Harness();
      final result = await h.run([
        AisetOperation(kind: AisetOperationKind.set, path: markerKeyPointer),
      ]);
      expect(result.stored, isFalse);
      expect(result.issues.single.message, contains('value_text is required'),
          reason: 'the malformed-input answer precedes the gate: '
              '${result.issues.single.message}');
    });

    test('a path the descriptor does not govern is refused before the name',
        () async {
      // The root declares no `REDACTED` child and no
      // `additional_children`, so "not declared by the descriptor" is the
      // existing answer at the top of the walk and the new
      // rung never gets the question.
      final h = Harness();
      final result = await h.run([
        AisetOperation(kind: AisetOperationKind.set, path: '/$marker', valueText: '1'),
      ]);
      expect(result.stored, isFalse);
      expect(result.issues.single.message, contains('not declared by the descriptor'),
          reason: result.issues.single.message);
    });
  });

  group('P3: a template fallback cannot be a key name in this grammar', () {
    test('a quoted key holding a placeholder is a plain label', () {
      // D4's fallback clause has no Dart surface to bite on. The
      // reference's marker predicate reads a
      // `TemplateRef`'s `default` because that
      // predicate is applied to the VALUES under the host's
      // registered key paths; a key name there is
      // never a `TemplateRef` either. Here
      // `_parseKey` yields a `KeyNode` whose label is the decoded
      // characters, so a placeholder-shaped key is just an ordinary
      // name and only the exact marker is refused.
      final placeholderKey = '\${$marker:-$marker}';
      final stored = Json5Document('{ "$placeholderKey": 1 }').storedValue()! as Map;
      expect(stored.keys.single, isA<String>(),
          reason: 'the key is text, never a TemplateRef');
      expect(stored.keys.single, equals(placeholderKey));
      expect(stored.keys.single == marker, isFalse,
          reason: 'so a placeholder key is a DIFFERENT name, not the sentinel');
    });

    test('a bare placeholder is refused in key position, never stored as one', () {
      // The companion half: the grammar admits no
      // `${VAR}` token as an object key at all, so an
      // unresolved token can never be persisted as a name and no
      // authorization rung is needed for that path.
      expect(() => Json5Document('{ $marker: 2 }'), returnsNormally,
          reason: 'the plain marker as an UNQUOTED key is exactly the name '
              'the write gate refuses');
      expect(() => Json5Document('{ \${VAR}: 2 }'),
          throwsA(isA<Json5ParseException>()));
      expect(() => Json5Document('{ \${VAR:-$marker}: 2 }'),
          throwsA(isA<Json5ParseException>()));
    });

    test('the marker is reachable as a fallback VALUE, never '
        'as a key', () {
      // The resolver half of the same claim. The BARE
      // `${VAR:-REDACTED}` token is the `TemplateRef`
      // form the reference's predicate reads, and an unanswered
      // one resolves to the marker AT A VALUE; the
      // QUOTED form is never a `TemplateRef` at all.
      // Neither can name a key: the bare token is not accepted in key
      // position, the quoted one is a plain label. So the D4 fallback has
      // no key position in this grammar, and a marker-valued field
      // stays data the gate leaves alone.
      const envDescriptor = '''
{ descriptor_version: "1.0", root: { type: "object", children: {
    box: { type: "object", apply: "live", additional_children: {
             type: "string", env: { allowed: true } } } } } }
''';
      const source = '{ box: { keep: \${MISSING:-$marker} } }';
      final stored = Json5Document(source).storedValue()! as Map;
      final value = (stored['box']! as Map)['keep'];
      expect(value, isA<TemplateRef>(),
          reason: 'the stored tree keeps the bare reference unresolved');
      expect((value! as TemplateRef).defaultText, equals(marker),
          reason: 'the fallback text is the marker — a VALUE, under a key '
              'named `keep`');

      final resolved = buildEffective(
          stored, compileDescriptor(envDescriptor).root, const Resolver());
      final box = resolved.value! as Map;
      expect((box['box']! as Map).keys, equals(['keep']),
          reason: 'resolution names no new key');
      expect((box['box']! as Map)['keep'], equals(marker),
          reason: 'the unanswered fallback resolves to the marker as '
              'data, which this gate must not scan');
    });
  });

  group('P3: the capability probe answers what the write answers', () {
    test('a container whose only creatable name is the marker is not '
        'offered for adding', () async {
      // The getTree `add_child` hint routes through the same
      // `_authorizeAdd` the operation runs, so the rung cannot drift
      // from the hint: an editor that showed this container as
      // addable would offer exactly the write that refuses.
      const declaredOnly = '''
{ descriptor_version: "1.0", root: { type: "object", children: {
    cfg: { type: "object", apply: "live", children: { "$marker": { type: "int" } } } } } }
''';
      final h = Harness(initial: '{ cfg: { } }', descriptor: declaredOnly);
      final root = await h.service.getTree(doc, principal: actor);
      final row = _descend(root, '/cfg');
      expect(row, isNotNull, reason: 'the probe needs the row it is about');
      expect(row!.capabilities.addChild, isFalse,
          reason: 'the descriptor DECLARES the marker child, so only the '
              'D4 rung can refuse it: ${row.capabilities}');
      expect(row.children == null ? <String>[] : [for (final c in row.children!) c.path],
          equals(['/cfg/$marker']),
          reason: 'the declared-but-absent child is still listed as a row');
    });
  });
}

/// The row [path] of a tree, searching children and items.
AisetTreeNode? _descend(AisetTreeNode node, String path) {
  if (node.path == path) return node;
  for (final child in [...?node.children, ...?node.items]) {
    final found = _descend(child, path);
    if (found != null) return found;
  }
  return null;
}
