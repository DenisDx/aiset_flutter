/// Stage-4 slice 4e-core-views V1: the subtree snapshot
/// `AisetService.getTree` (`SPEC.md` amendment 14's mandatory operation;
/// the `proposal_stage4_service_operations.md` §4e design A1/A2;
/// acceptance UI-02 + SEC-01).
///
/// What is pinned here, and nothing else (the corpus is V3):
///
/// * **The tree shape the editor needs** (UI-02): the entry keys the
///   executed baseline reports, the child ORDER the baseline
///   produces (file order, then the declared-absent children in
///   declaration order at the end), `exists` for the
///   declared-absent state, and the source view's exact value text.
/// * **The view gate is exactly two permissions** (design A2):
///   `source` asks `settings_read_source`, `effective` asks
///   `settings_read_effective`; the other view's permission is not
///   consulted and a missing one is the `FORBIDDEN` throw.
/// * **The corrected secret rule (F1, SEC-01)**: a fragment governed by
///   a secret without `settings_read_secret` reports
///   `accessDenied: true`, no value text in either view,
///   all-false capabilities, and a `field` projection STRIPPED of the
///   secret-VALUE-BEARING members (`default`, `enum`, `const`,
///   `description`, `title`) - the executed baseline leaks
///   `"SUP3R-SECRET-DEFAULT"` and `"the real password"` on exactly such a
///   denied node, and this surface must not. The strip is
///   denial-scoped: the permitted read keeps the full metadata.
/// * **Denied is not hidden**: a denied fragment keeps its pointer, type,
///   `secret` flag and declared child paths.
/// * **The capability matrix (slices V2b + V2c, UI-02)**: every capability key
///   of design A1 - the six always-present and the conditional
///   `key_options`/`key_pattern`/`unsupported` - for a closed object, an
///   array with items, a dynamic-key object, a `hooks` subtree, a denied
///   secret fragment, an open secret, a union, a scalar root,
///   a scalar leaf and a scalar leaf inside a secret subtree. Each row pins
///   BOTH a true and a false flag, so a regression that flips every
///   flag cannot pass (the two document-root rows are the
///   documented exception: this surface refuses `edit` at the root pointer,
///   see finding F-V2B-7 in the V2b block).
/// * **Write-path consistency (slice V2c)**: every `add_child`,
///   `remove_child`, `remove` and `add` a row PROMISES is attested by an
///   `applyOperations(dryRun: true)` batch the pipeline ACCEPTS, and every
///   refusal it states by a batch the pipeline REFUSES (test 18) - a
///   map that drifts from `authorization.dart` turns this file red.
/// * **Read-only**: both views leave the revision pair and the
///   subsequent `load` byte-identical.
///
/// Hermetic: memory storage, no fixture file, no baseline, no
/// `AISET_PYTHON_BASELINE`.
library;

import 'package:aiset_core/aiset_core.dart';
import 'package:test/test.dart';

/// The document id the shape/effective cases register under.
const String doc = 'cfg';

/// The document id the secret cases register under.
const String secretDoc = 'sec';

/// The variable the injected environment layer answers in the effective cases.
const String testVar = 'AISET_TEST_VOICE';

/// Shape fixture: declaration order `zebra, alpha, middle, plain` so the
/// executed baseline order - file order, then the
/// declared-absent tail - is observable.
const String shapeDescriptor = '''
{ descriptor_version: "1.0", root: { type: "object", children: {
    zebra: { type: "int", apply: "live" },
    alpha: { type: "int", apply: "live" },
    middle: { type: "int", apply: "live" },
    plain: { type: "string", apply: "live" } } } }
''';

/// Stored file order `plain, middle, zebra`; `alpha` is declared-absent.
const String shapeSource = '{ plain: "visible", middle: 2, zebra: 1 }';

/// Effective fixture: one stored value, one placeholder the injected
/// layer resolves, one materialized default, one absent
/// position with no default.
const String effectiveDescriptor = '''
{ descriptor_version: "1.0", root: { type: "object", children: {
    port: { type: "int", apply: "live" },
    voice: { type: "string", env: { allowed: true }, apply: "live" },
    fallback: { type: "string", default: "dflt", apply: "live" },
    gone: { type: "string", apply: "live" } } } }
''';

const String effectiveSource = '{ port: 80, voice: \${$testVar} }';

/// The F1 leak fixture: a secret leaf carrying exactly the declaration
/// pair the executed baseline leaks on a denied node - the secret's
/// declared DEFAULT and its DESCRIPTION - plus a secret OBJECT whose whole
/// subtree the compiler inherits into.
const String secretDescriptor = '''
{ descriptor_version: "1.0", root: { type: "object", children: {
    plain: { type: "string", apply: "live" },
    tok: { type: "string", secret: true, default: "SUP3R-SECRET-DEFAULT",
           description: "the real password", apply: "restart" },
    credentials: { type: "object", secret: true, apply: "restart", children: {
        user: { type: "string" }, token: { type: "string" } } } } } }
''';

const String secretSource =
    '{ plain: "visible", tok: "DkkTok9", credentials: { user: "DkkUser1", token: "DkkKey2" } }';

/// The literals the denied tree must never carry, in either
/// view: the secret's declared default, its description, and
/// the stored secret values themselves.
const List<String> secretMarkers = [
  'SUP3R-SECRET-DEFAULT',
  'the real password',
  'DkkTok9',
  'DkkUser1',
  'DkkKey2',
];

// --------------------------------------------------------------------- V2b --
// The capability-matrix fixtures. One descriptor holds every shape the
// design's A1 capability table names, so each row is one `entryAt`
// away, and the shared secret markers stay the V1 set (the
// capability rows must not invent a second secret vocabulary).
//
// The rows were produced by EXECUTING the baseline `tree.py` on a
// mirror of this fixture (the file's own hermeticity
// rule: the baseline is the evidence, never a test dependency).
// Where our core's rule is stricter than the baseline - a DECLARED child of a
// closed object is a fixed member and so never removable - the
// Dart expectation below is stated and the baseline value
// recorded, because slice V3 re-baselines the executed bytes.

/// The document id every capability-matrix case registers under.
const String capDoc = 'caps';

/// The document id of the secret-SCALAR-root fixture.
const String rootSecretDoc = 'rootsec';

/// Capability fixture: every A1 shape nested under one `box`
/// (so the parent-governed rules are exercised the way the design's
/// executed nested rows are) — a CLOSED object with one fillable and
/// one `read_only` child, an array of objects, one dynamic-key object
/// per conditional key (`levels` = `key_enum`, `sinks` =
/// `key_pattern`), a `hooks` subtree three levels deep (`hk`), a
/// union (`shape`), a secret leaf (`tok`) and a secret object
/// (`credentials`). `root` itself is a closed object, and
/// [secretDescriptor]'s top-level `/credentials` is the design's
/// executed top-level row.
const String capDescriptor = '''
{ descriptor_version: "1.0", root: { type: "object", children: {
    open: { type: "string", apply: "live" },
    box: { type: "object", apply: "live", children: {
        fixed: { type: "object", apply: "live", children: {
            keep: { type: "string", apply: "live" },
            optional: { type: "string", apply: "live" } } },
        locked: { type: "object", apply: "live", children: {
            ro: { type: "string", read_only: true, apply: "live" } } },
        list: { type: "array", apply: "live", children: { type: "object", children: {
            id: { type: "string", apply: "live" },
            tag: { type: "string", apply: "live" } } } },
        levels: { type: "object", apply: "live", key_enum: ["workers", "http"],
            additional_children: { type: "string", apply: "live",
                                   enum: ["info", "debug"] } },
        sinks: { type: "object", apply: "live", key_pattern: "^[a-z]+\$",
            additional_children: { type: "object", apply: "live", children: {
                target: { type: "string", apply: "live" } } } },
        shape: { type: "union", apply: "live", children_options: [
            { type: "object", children: { mode: { type: "string", apply: "live" } } },
            { type: "object", children: { other: { type: "string", apply: "live" } } } ] },
        tok: { type: "string", secret: true, apply: "restart",
            default: "SUP3R-SECRET-DEFAULT", description: "the real password",
            enum: ["DkkTok9", "SUP3R-SECRET-DEFAULT"] },
        credentials: { type: "object", secret: true, apply: "restart", children: {
            user: { type: "string" }, token: { type: "string" } } } } },
    hk: { type: "object", apply: "live", hooks: { after_update: [{ tag: "audit" }] },
        children: { val: { type: "object", apply: "live", children: {
            inner: { type: "string", apply: "live" } } } } } } } }
''';

const String capSource = '''
{ open: "visible",
  box: { fixed: { keep: "k" }, locked: { ro: "r" },
         list: [ { id: "a", tag: "t" }, { id: "b", tag: "u" } ],
         levels: { http: "debug" }, sinks: { main: { target: "/tmp/log" } },
         shape: { mode: "hard" }, tok: "DkkTok9",
         credentials: { user: "DkkUser1", token: "DkkKey2" } },
  hk: { val: { inner: "v" } } }
''';

/// A SCALAR secret root: the denial has no container to keep
/// structure under, so the root entry itself is the whole claim.
const String rootSecretDescriptor =
    '{ descriptor_version: "1.0", root: { type: "string", secret: true, apply: "live" } }';

const String rootSecretSource = '"RkkSecretRoot"';

/// A document whose ROOT is a plain non-secret scalar: the
/// scalar-leaf row at the top position, where no
/// container can carry a child affordance in either reading.
const String scalarLeafDoc = 'scalarleaf';

const String scalarLeafDescriptor =
    '{ descriptor_version: "1.0", root: { type: "string", apply: "live" } }';

const String scalarLeafSource = '"just-a-string"';

/// The document id of the V2c union-shape fixture.
const String unionDoc = 'unions';

/// The union rows slice V2c needs and [capDescriptor] cannot host:
/// a NON-FIRST alternative that matches, a value no
/// alternative matches (which makes this document deliberately
/// invalid on disk - the snapshot still renders, and
/// an unmatchable value is exactly what `matchedOption:
/// null` is for), an absent union, a union whose matched alternative
/// is an ARRAY, and a SECRET union whose denial must
/// leak neither the match nor the alternative's keys.
const String unionDescriptor = '''
{ descriptor_version: "1.0", root: { type: "object", children: {
    pick: { type: "union", apply: "live", children_options: [
        { type: "int", minimum: 100 }, { type: "int", minimum: 0, maximum: 50 } ] },
    stuck: { type: "union", apply: "live", children_options: [
        { type: "bool" }, { type: "int", minimum: 100 } ] },
    ghost: { type: "union", apply: "live", children_options: [
        { type: "object", children: { z: { type: "string", apply: "live" } } },
        { type: "int" } ] },
    rows: { type: "union", apply: "live", children_options: [
        { type: "array", children: { type: "string", apply: "live" } },
        { type: "int" } ] },
    secShape: { type: "union", secret: true, apply: "restart", children_options: [
        { type: "object", children: { deep: { type: "string", apply: "live" } } },
        { type: "int" } ] } } } }
''';

const String unionSource =
    '{ pick: 42, stuck: "neither", rows: ["x"], secShape: { deep: "DkkUnionDeep" } }';

/// The secret value the union fixture stores, kept out of
/// [secretMarkers] because those literals belong to the
/// OTHER fixture and the matrix scans them
/// document-wide.
const String unionSecretMarker = 'DkkUnionDeep';

/// The capability keys [AisetNodeCapabilities.toMap] always emits, in
/// the baseline's order (design A1).
const List<String> alwaysKeys = [
  'edit',
  'add',
  'remove',
  'reorder',
  'add_child',
  'remove_child',
];

/// The baseline's six always-present keys as one all-false map.
Map<String, Object?> get allFalse => {
      for (final key in alwaysKeys) key: false,
    };

/// Every path [node] reports, the node itself first, children and
/// items in their emitted order.
List<String> allPaths(AisetTreeNode node) => [
      node.path,
      for (final child in node.children ?? const <AisetTreeNode>[]) ...allPaths(child),
      for (final item in node.items ?? const <AisetTreeNode>[]) ...allPaths(item),
    ];

/// The fully-permitted principal.
Principal get actor => Principal.demo();

/// Reads both views but NOT secrets: the SEC-01 case.
Principal get noSecrets =>
    Principal('reader', {AisetPermission.readSource, AisetPermission.readEffective});

/// Reads the effective view only: the source-view `FORBIDDEN` case.
Principal get effectiveOnly => Principal('eff', {AisetPermission.readEffective});

/// May write but may NOT read or edit a secret: the principal the V2b
/// denied rows compare against, so that an all-false capability map
/// demonstrates the DENIAL and not a missing `settings_write`
/// (the distinction test 12b pins).
Principal get writerNoSecret =>
    actor.withoutPermissions([AisetPermission.readSecret, AisetPermission.editSecret]);

/// The service with the shape/effective documents registered, the second
/// over an injected environment layer answering [testVar].
AisetService shapeService() => AisetService()
  ..register(AisetDocumentRegistration(
    documentId: doc,
    storage: AisetMemoryStorage(initialText: shapeSource),
    descriptorSource: shapeDescriptor,
  ))
  ..register(AisetDocumentRegistration(
    documentId: secretDoc,
    storage: AisetMemoryStorage(initialText: secretSource),
    descriptorSource: secretDescriptor,
  ));

AisetService effectiveService() => AisetService()
  ..register(AisetDocumentRegistration(
    documentId: doc,
    storage: AisetMemoryStorage(initialText: effectiveSource),
    descriptorSource: effectiveDescriptor,
    resolver: const Resolver(environment: {testVar: 'bo-from-env'}),
  ));

/// The capability-matrix service: every V2b shape in one document, plus
/// the scalar-root fixtures.
AisetService capabilityService() => AisetService()
  ..register(AisetDocumentRegistration(
    documentId: capDoc,
    storage: AisetMemoryStorage(initialText: capSource),
    descriptorSource: capDescriptor,
  ))
  ..register(AisetDocumentRegistration(
    documentId: rootSecretDoc,
    storage: AisetMemoryStorage(initialText: rootSecretSource),
    descriptorSource: rootSecretDescriptor,
  ))
  ..register(AisetDocumentRegistration(
    documentId: scalarLeafDoc,
    storage: AisetMemoryStorage(initialText: scalarLeafSource),
    descriptorSource: scalarLeafDescriptor,
  ))
  ..register(AisetDocumentRegistration(
    documentId: unionDoc,
    storage: AisetMemoryStorage(initialText: unionSource),
    descriptorSource: unionDescriptor,
  ));

/// The entry at [path] in a fragment tree, by its textual pointer.
AisetTreeNode? entryAt(AisetTreeNode node, String path) {
  if (node.path == path) return node;
  for (final child in node.children ?? const <AisetTreeNode>[]) {
    final found = entryAt(child, path);
    if (found != null) return found;
  }
  for (final item in node.items ?? const <AisetTreeNode>[]) {
    final found = entryAt(item, path);
    if (found != null) return found;
  }
  return null;
}

/// A full recursive dump of the RETURNED tree: every map, list and
/// field the fragment carries. The local dump walks `toMap`
/// projections (which inline the whole subtree), never the
/// snapshot - the leak scan must see exactly what a wire client of
/// THIS surface would see.
String dumpTree(AisetTreeNode node) => node.toMap().toString();

/// The whole-document snapshot for [principal] in [view].
Future<AisetTreeNode> tree(
  AisetService service,
  String id, {
  required Principal principal,
  AisetTreeView view = AisetTreeView.source,
}) =>
    service.getTree(id, principal: principal, view: view);

void main() {
  test('1. source view: the leaf text and the baseline shape/order, '
      'declared-absent child last', () async {
    final root = await tree(shapeService(), doc, principal: actor);

    // The executed child order: file order
    // (`plain, middle, zebra` as stored), then the declared-absent
    // tail in declaration order (`alpha`).
    expect([for (final c in root.children!) c.path],
        ['/plain', '/middle', '/zebra', '/alpha']);
    expect([for (final c in root.children!) c.exists],
        [isTrue, isTrue, isTrue, isFalse]);
    expect(root.kind, AisetTreeKind.objectNode);
    expect(root.exists, isTrue);
    expect(root.accessDenied, isFalse);

    // A plain non-secret leaf shows its exact source text; the
    // absent-without-default leaf shows none and stays
    // addressable.
    final plain = entryAt(root, '/plain')!;
    expect(plain.kind, AisetTreeKind.leaf);
    expect(plain.type, 'string');
    expect(plain.apply, 'live');
    expect(plain.valueText, '"visible"');
    expect(plain.origin?.kind, 'file');
    final alpha = entryAt(root, '/alpha')!;
    expect(alpha.valueText, isNull);
    expect(alpha.exists, isFalse);

    // The design's executed source-entry key list, in order:
    // the one view member is `value_text` and no `effective`
    // key exists in the source view.
    expect(plain.toMap().keys.toList(), [
      'path',
      'exists',
      'access_denied',
      'origin',
      'kind',
      'capabilities',
      'value_text',
      'field',
      'apply',
      'type',
      'children',
      'items',
    ]);
    expect(plain.toMap(), isNot(contains('effective')));
  });

  test('2. effective view: resolved values with origin kinds; the source '
      'view asks readSource alone', () async {
    final service = effectiveService();
    final root =
        await tree(service, doc, principal: actor, view: AisetTreeView.effective);

    expect(entryAt(root, '/port')!.effectiveText, '80');
    expect(entryAt(root, '/port')!.origin?.kind, 'file');
    expect(entryAt(root, '/voice')!.effectiveText, 'bo-from-env');
    expect(entryAt(root, '/voice')!.origin?.kind, 'environment');
    expect(entryAt(root, '/voice')!.origin?.variable, testVar);
    expect(entryAt(root, '/fallback')!.effectiveText, 'dflt');
    expect(entryAt(root, '/fallback')!.origin?.kind, 'default');
    expect(entryAt(root, '/fallback')!.exists, isFalse,
        reason: 'a materialized default is not a stored value');
    expect(entryAt(root, '/gone')!.effectiveText, isNull);
    expect(entryAt(root, '/gone')!.origin?.kind, 'absent');
    // The effective entry carries no `value_text` key.
    expect(root.toMap(), isNot(contains('value_text')));

    // The source view does NOT resolve: the placeholder travels verbatim.
    final sourceRoot = await tree(service, doc, principal: actor);
    expect(entryAt(sourceRoot, '/voice')!.valueText, '\${$testVar}');

    // A principal WITHOUT readSource, WITH readEffective, requesting the
    // source view: the FORBIDDEN throw. (The effective view for the
    // same principal works: the gate is the view's own permission.)
    await expectLater(
      service.getTree(doc, principal: effectiveOnly),
      throwsA(isA<AisetFailure>()
          .having((f) => f.code, 'code', AisetErrorCode.forbidden)
          .having((f) => f.message, 'message', contains(AisetPermission.readSource))),
    );
    final permitted =
        await tree(service, doc, principal: effectiveOnly, view: AisetTreeView.effective);
    expect(entryAt(permitted, '/port')!.effectiveText, '80');
  });

  test('3. F1 leak test: a denied fragment carries neither the '
      'secret value nor the leaked descriptor default/description, in '
      'either view', () async {
    for (final view in AisetTreeView.values) {
      final root = await tree(shapeService(), secretDoc, principal: noSecrets, view: view);
      final tok = entryAt(root, '/tok')!;
      expect(tok.accessDenied, isTrue, reason: 'view: $view');
      expect(tok.valueText, isNull);
      expect(tok.effectiveText, isNull);
      expect(tok.origin, isNull);

      final dump = dumpTree(root);
      for (final marker in secretMarkers) {
        expect(dump, isNot(contains(marker)),
            reason: 'SEC-01/F1: "$marker" leaked through the $view tree '
                '(the executed baseline ships exactly this on the '
                'access_denied node)');
      }
      // The tree is REAL, not empty: the denied position stays
      // addressable (denied is not hidden).
      expect(dump, contains('/tok'));
      expect(dump, contains('/credentials'));
    }
    // The anti-vacuity control for the SAME dump+scan: the
    // permitted read carries every marker, so the scan
    // above would fail on a real leak.
    final permitted = dumpTree(await tree(shapeService(), secretDoc, principal: actor));
    for (final marker in secretMarkers) {
      expect(permitted, contains(marker),
          reason: 'the permitted read must see "$marker", or the '
              'no-leak scan passes vacuously');
    }
  });

  test('4. the same fixture WITH readSecret: open, valued, and the field '
      'keeps default/description - the strip is denial-scoped',
      () async {
    final root = await tree(shapeService(), secretDoc, principal: actor);
    final tok = entryAt(root, '/tok')!;
    expect(tok.accessDenied, isFalse);
    expect(tok.valueText, '"DkkTok9"');
    expect(tok.field!['default'], 'SUP3R-SECRET-DEFAULT');
    expect(tok.field!['description'], 'the real password');
    expect(tok.field!['secret'], isTrue);
    final root1 = await tree(shapeService(), secretDoc, principal: actor,
        view: AisetTreeView.effective);
    expect(entryAt(root1, '/tok')!.effectiveText, 'DkkTok9');
  });

  test('5. a denied fragment keeps its STRUCTURE: type, secret flag and '
      'declared child paths visible (denied is not hidden), capabilities '
      'all false', () async {
    final root = await tree(shapeService(), secretDoc, principal: noSecrets);

    final credentials = entryAt(root, '/credentials')!;
    expect(credentials.accessDenied, isTrue);
    expect(credentials.path, '/credentials');
    expect(credentials.kind, AisetTreeKind.objectNode);
    expect(credentials.type, 'object');
    expect(credentials.field, {'type': 'object', 'secret': true, 'apply': 'restart'},
        reason: 'the structural keys stay; the value-bearing '
            'keys are stripped');
    expect([for (final c in credentials.children!) c.path],
        ['/credentials/user', '/credentials/token']);
    for (final child in credentials.children!) {
      expect(child.accessDenied, isTrue,
          reason: 'the compiler inherits `secret`: the whole subtree denies');
      expect(child.valueText, isNull);
    }

    for (final denied in [credentials, entryAt(root, '/tok')!]) {
      expect(denied.capabilities.toMap(), {
        'edit': false,
        'add': false,
        'remove': false,
        'reorder': false,
        'add_child': false,
        'remove_child': false,
      }, reason: 'a denied fragment reports no affordance at all (${denied.path})');
    }
  });

  test('6. read-only invariant: both views leave the revision pair and the '
      'subsequent load byte-identical', () async {
    final storage = AisetMemoryStorage(initialText: secretSource);
    final service = AisetService()
      ..register(AisetDocumentRegistration(
        documentId: secretDoc,
        storage: storage,
        descriptorSource: secretDescriptor,
      ));
    final before = await service.load(secretDoc, principal: actor);
    final pairBefore = await service.revisionPair(secretDoc, principal: actor);

    await tree(service, secretDoc, principal: actor);
    await tree(service, secretDoc, principal: actor, view: AisetTreeView.effective);
    await tree(service, secretDoc, principal: noSecrets);
    await tree(service, secretDoc, principal: noSecrets, view: AisetTreeView.effective);

    final after = await service.load(secretDoc, principal: actor);
    final pairAfter = await service.revisionPair(secretDoc, principal: actor);
    expect(pairAfter.source, pairBefore.source);
    expect(pairAfter.descriptor, pairBefore.descriptor);
    expect(after.sourceRevision, before.sourceRevision);
    expect(after.activeRevision, before.activeRevision);
    expect(after.descriptorRevision, before.descriptorRevision);
    expect(after.sourceText, before.sourceText, reason: 'byte-identical');
    expect(after.sourceText, secretSource);
    expect(sameTreeValue(after.storedTree, before.storedTree), isTrue);
    expect(sameTreeValue(after.effectiveTree, before.effectiveTree), isTrue);
    expect(storage.text, secretSource);
    expect(storage.revision, before.sourceRevision);
  });

  test('7. unknown documentId → NOT_FOUND; an undeclared child path → the '
      'family\'s NotFound, mirroring the baseline message',
      () async {
    final service = shapeService();
    await expectLater(
      service.getTree('nope', principal: actor),
      throwsA(isA<AisetFailure>()
          .having((f) => f.code, 'code', AisetErrorCode.notFound)),
    );
    // NOT_FOUND keeps its caller-error precedence even before the
    // permission check (the loadLkg/exportDocument rule).
    await expectLater(
      service.getTree('nope', principal: Principal.none('anon')),
      throwsA(isA<AisetFailure>()
          .having((f) => f.code, 'code', AisetErrorCode.notFound)),
    );
    await expectLater(
      service.getTree(secretDoc, principal: actor, path: '/no_such_node'),
      throwsA(isA<AisetFailure>()
          .having((f) => f.code, 'code', AisetErrorCode.notFound)
          .having((f) => f.message, 'message',
              'Path \'/no_such_node\' is not declared by the descriptor')),
    );
  });

  // ------------------------------------------------------------ V2b: the
  // capability matrix. One test per design-A1 shape row, over the
  // nested [capDescriptor] fixture (nesting matters: the baseline
  // addresses a container's removability through its PARENT, and the
  // design's executed rows are nested shapes like `/logging/levels`).
  // Every row pins at least one TRUE and one FALSE flag so a
  // regression that flips every flag cannot pass, and names the
  // conditional keys the row does or does not carry.
  //
  // Where the V2b row disagreed with the design's EXECUTED A1 table or
  // with the write path, the row pinned the IMPLEMENTATION's value and the
  // reason named the disagreement. Slice V2c fixed the ones the coordinator
  // disposition named, and the rows below pin the CORRECTED values:
  // the container and removal affordances are now produced by
  // asking `authorization.dart`'s own seams, so they cannot
  // drift from `applyOperations` again. Every baseline value quoted
  // in a reason was obtained by EXECUTING `tree.py` on a mirror of this
  // fixture, not by guessing. The ids:
  //
  //   F-V2B-1 FIXED: a closed object's `remove_child` is false - the write
  //           path refuses a declared child of a closed object as a fixed
  //           member (tests 8, 18);
  //   F-V2B-2 FIXED BY THE WRITE PATH: `add_child` is true only for a key the
  //           `add` operation would CREATE - a stored name is a duplicate and
  //           a new name needs the container's governance (tests 8, 18).
  //           The design's table text is the baseline rule
  //           (`children != null`), which the coordinator is correcting;
  //   F-V2B-3a FIXED: an array item's / a dynamic OBJECT entry's
  //           container affordances are its OWN children's answers, so a
  //           closed item with stored children is false/false (tests 9, 10);
  //   F-V2B-3b DECIDED FOR THE WRITE PATH: an array container's own
  //           `remove` asks whether the ARRAY node is removable from its
  //           PARENT, which is the parent's removal rule; `/box/list` is a
  //           declared child of the closed object `/box`, so it stays false
  //           and the baseline's `true` is its tree skipping the
  //           fixed-declared-child rule for arrays (test 9, attested by 18);
  //   F-V2B-4 FIXED: the `dynamic_key` KIND is the baseline's partition - the
  //           dynamically-governed CONTAINER and an OBJECT entry under it;
  //           a scalar entry is `leaf` and the root needs no special
  //           case (test 10);
  //   F-V2B-6a FIXED: a `union` reports `matchedOption`, resolved by the ONE
  //           validator the write pipeline's validate stage uses (test 14);
  //   F-V2B-6b FIXED for the removal half: the matched alternative's stored key
  //           passes the write path's removal rule (`remove /box/shape/mode`
  //           is ACCEPTED), so `remove_child` is true. The creation
  //           half stays false because the write path's own
  //           `add` refuses `Cannot add to union` for every
  //           key, INCLUDING an absent key the matched alternative
  //           declares - reported as F-V2C-2 (tests 14, 18b);
  //   F-V2B-5 OPEN (structure, not a capability): a `key_enum` container lists
  //           only stored keys, never its declared-absent enum keys; V3
  //           pins the executed shape (test 10);
  //   F-V2B-7 OPEN, KEPT DELIBERATELY: the root pointer reports
  //           `edit:false` because a whole-document replacement is
  //           amendment 12's separate warned operation (tests 15, 16);
  //   F-V2C-1 REPORTED: `rename` refuses a declared child of a
  //           closed object exactly as `remove` does, so the two
  //           vocabularies agree - but neither offers any key of a
  //           closed object, which is the shape the design's
  //           UI rows assumed; the UI slice owns it
  //           (ESCALATE-1);
  //   F-V2C-3 REPORTED: a `union` whose matched alternative is an
  //           ARRAY still reports `kind: object` and no `items`,
  //           because the entry's shape members are decided
  //           from the DECLARED type. The baseline's `_kind_of` has no
  //           union branch at all (a union is `leaf`, overridden
  //           by the alternative's type). Aligning the label without
  //           aligning the shape would produce an
  //           `array` row with no items, so both move
  //           together in V3.

  test('8. closed object: add_child only for a key the write path would CREATE, '
      'remove_child only for a key it can REMOVE, never add or reorder',
      () async {
    final root = await tree(capabilityService(), capDoc, principal: actor);

    // Positive half: `optional` is declared, ABSENT and creatable, so
    // the container opens `add_child`; every declared child of the
    // container is a fixed member, so `remove_child` is false
    // (F-V2B-1), and the container's own value is editable.
    final fixed = entryAt(root, '/box/fixed')!;
    expect(fixed.kind, AisetTreeKind.objectNode);
    expect(fixed.capabilities.addChild, isTrue);
    expect(fixed.capabilities.edit, isTrue);
    expect(fixed.capabilities.toMap(), {
      'edit': true,
      'add': false,
      'remove': false,
      'reorder': false,
      'add_child': true,
      'remove_child': false,
    }, reason: 'F-V2B-1 FIXED: the V2b row pinned `remove_child:true`, '
        'which promised a `remove` of `/box/fixed/keep` that '
        '`applyOperations` refuses FORBIDDEN "is a fixed declared child". '
        'The container affordances are now produced by asking '
        'the write path its own seams, so the promise and the '
        'operation cannot drift apart again.');

    // Negative half: a closed object whose only declared child is
    // `read_only` and is already stored. Neither `add_child`
    // flag is a guess any more: `add /box/locked/ro` is refused and
    // `add /box/locked/anything-else` is refused, so there is no key the
    // write path would create here (F-V2B-2).
    final locked = entryAt(root, '/box/locked')!;
    expect(locked.capabilities.addChild, isFalse,
        reason: 'the declared child is stored (a duplicate) and no other key is '
            'permitted at a closed object');
    expect(locked.capabilities.removeChild, isFalse,
        reason: 'its one stored key is read-only AND a fixed declared child');
    expect(locked.capabilities.edit, isTrue);
    expect(locked.capabilities.toMap(), {
      'edit': true,
      'add': false,
      'remove': false,
      'reorder': false,
      'add_child': false,
      'remove_child': false,
    }, reason: 'and a closed object carries exactly the six keys. '
        'F-V2B-2 is resolved by WRITE-PATH truth rather than by '
        'either prose: ours was already false here, and the design '
        'table (the baseline rule `children != null`) said true; '
        'the write path agrees with US, and with the false answer for '
        'the stored-key rows below.');

    // The design's executed `/credentials` row is
    // `add_child:true, remove_child:false`, and our write path says exactly the
    // same for `/box/credentials`: both declared children
    // are stored (a duplicate refusal), no new key is
    // permitted (a closed object), and every stored key is a
    // fixed declared child.
    final boxCredentials = entryAt(root, '/box/credentials')!;
    expect(boxCredentials.capabilities.toMap(), {
      'edit': true,
      'add': false,
      'remove': false,
      'reorder': false,
      'add_child': false,
      'remove_child': false,
    }, reason: 'F-V2B-1 + F-V2B-2: the V2b row promised both. '
        'The `add_child:false` also corrects the V2b '
        'note - it is not a secret-object rule, it is that this closed '
        'object has nothing left to create (test 18 attests both '
        'refusals and the accepted `add` on `/box/fixed/optional`)');

    // The document root is a CLOSED object too:
    // every declared child (`open`, `box`, `hk`) is stored, so the
    // root's own `add_child`/`remove_child` are false,
    // and `edit:false` is the KEPT F-V2B-7 divergence (a
    // whole-document replacement is amendment 12's separate warned
    // operation, so it is not an edit of this row).
    expect(root.capabilities.toMap(), {
      'edit': false,
      'add': false,
      'remove': false,
      'reorder': false,
      'add_child': false,
      'remove_child': false,
    }, reason: 'the executed baseline document root answers '
        '`edit:true, add_child:true, remove_child:false`; ours refuses '
        '`edit` at the root POINTER by design (F-V2B-7, kept), '
        'and answers `add_child:false` because `add /newKey` is refused '
        '("Key is not permitted") and `remove /open` is refused '
        '("is a fixed declared child") - test 18');

    // And the same for the secret fixture's top-level `/credentials`,
    // the declaration the design EXECUTED as `remove_child:false`:
    // `add_child:true` there was the baseline asking only
    // "does this object declare children", never whether one can still
    // be created.
    final secretRoot = await tree(shapeService(), secretDoc, principal: actor);
    expect(entryAt(secretRoot, '/credentials')!.capabilities.toMap(), {
      'edit': true,
      'add': false,
      'remove': false,
      'reorder': false,
      'add_child': false,
      'remove_child': false,
    }, reason: 'F-V2B-1 matched, F-V2B-2 corrected: `remove_child:false` is '
        'the design\'s executed value, and `add_child:false` is '
        'what the write path supports (test 18: `add /credentials/extra` is '
        'refused, `add /credentials/user` is a duplicate). The '
        'V2b row here said add_child:true/remove_child:true');

    expect(entryAt(root, '/box/fixed/keep')!.capabilities.remove, isFalse,
        reason: 'and no child of a closed object is individually removable '
            'either - the container flag and the row flag now agree '
            'about the same refusal');
  });

  test('9. array: append on the CONTAINER, remove/reorder on the ITEM, '
      'no key metadata, and NO child affordance the write path refuses',
      () async {
    final root = await tree(capabilityService(), capDoc, principal: actor);

    // The design's executed `/resources/0` row, now pinned on the
    // same shape: the ITEM's `add_child`/`remove_child`
    // describe the ITEM VALUE's children, and every one
    // of them (`id`, `tag`) is a declared child of a CLOSED
    // object item, so the write path refuses to remove any of them and
    // refuses to create any other key.
    final item = entryAt(root, '/box/list/0')!;
    expect(item.kind, AisetTreeKind.arrayItem);
    expect(item.capabilities.remove, isTrue,
        reason: 'an item removal answers to the ARRAY\'s writability, not the '
            'item\'s own flags');
    expect(item.capabilities.reorder, isTrue, reason: 'only an item reorders');
    expect(item.capabilities.add, isFalse,
        reason: '`add` is the container\'s append affordance');
    expect(item.capabilities.toMap(), {
      'edit': true,
      'add': false,
      'remove': true,
      'reorder': true,
      'add_child': false,
      'remove_child': false,
    }, reason: 'F-V2B-3a FIXED: the V2b row pinned add_child:true/'
        'remove_child:true, which promised `remove /box/list/0/id` '
        'while `applyOperations` refuses it FORBIDDEN "is a fixed '
        'declared child" (test 18 attests both halves). The corrected row is '
        'the executed `/resources/0` row key for key.');

    final array = entryAt(root, '/box/list')!;
    expect(array.kind, AisetTreeKind.array);
    expect(array.capabilities.add, isTrue, reason: 'the container appends');
    expect(array.capabilities.addChild, isFalse,
        reason: '`add_child` is an object affordance and never duplicates `add`');
    expect(array.capabilities.reorder, isFalse,
        reason: 'the ARRAY does not reorder, its items do');
    expect(array.capabilities.keyPattern, isNull);
    expect(array.capabilities.keyOptions, isNull,
        reason: 'the conditional keys belong to an object that '
            'governs keys, never to an array');
    expect(array.capabilities.edit, isTrue);
    expect(array.capabilities.toMap(), {
      'edit': true,
      'add': true,
      'remove': false,
      'reorder': false,
      'add_child': false,
      'remove_child': false,
    }, reason: 'F-V2B-3b, RESOLVED FOR THE WRITE PATH AND NOT FOR THE '
        'BASELINE\'S VALUE: the array container\'s own `remove` answers whether '
        'THIS node is removable from its PARENT, which is the parent\'s '
        'removal rule - `/box/list` is a declared child of the CLOSED object '
        '`/box`, so `_authorizeRemoval` refuses it FORBIDDEN "is a fixed '
        'declared child" (attested in test 18) and the capability '
        'stays false. The executed baseline answers `remove:true` here only '
        'because its tree asks a different question for arrays '
        '(`_array_item_removable`: just the parent\'s own `read_only`/'
        '`required`) and never runs the fixed-declared-child rule; that is '
        'the quirk the standing rule forbids reproducing.');

    // A leaf inside an array item is an ordinary leaf:
    // the item's `remove`/`reorder` do not leak down.
    final inner = entryAt(root, '/box/list/0/id')!;
    expect(inner.kind, AisetTreeKind.leaf);
    expect(inner.capabilities.remove, isFalse);
    expect(inner.capabilities.reorder, isFalse,
        reason: 'a leaf under an array item is not an item itself '
            '(the index token is its only parent-array child)');
    expect(inner.capabilities.edit, isTrue);
  });

  test('10. dynamic-key object: key_options / key_pattern per the A1 '
      'table, add_child true, and the dynamic ENTRY removable', () async {
    final root = await tree(capabilityService(), capDoc, principal: actor);

    // The design's executed `/logging/levels` row, verbatim,
    // and now with the executed `dynamic_key` KIND (F-V2B-4 FIXED: the
    // baseline `_kind_of` names the dynamically-governed CONTAINER and any
    // OBJECT entry under it, and leaves a scalar entry `leaf`).
    final levels = entryAt(root, '/box/levels')!;
    expect(levels.kind, AisetTreeKind.dynamicKey,
        reason: 'the executed row is `dynamic_key`: `_kind_of` labels '
            'a container that governs keys dynamically');
    expect(levels.capabilities.keyOptions, ['workers', 'http'],
        reason: 'the enum list in declaration order');
    expect(levels.capabilities.keyPattern, isNull,
        reason: '`key_options` and `key_pattern` are the two different rows '
            'and this container declares only the enum');
    expect(levels.capabilities.addChild, isTrue,
        reason: '`additional_children` is declared and the enum still has an '
            'unnamed key: `add /box/levels/workers` is ACCEPTED (test 18)');
    expect(levels.capabilities.remove, isFalse,
        reason: 'the container itself is not removable by its own '
            '`add_child`/`remove_child` row');
    expect(levels.capabilities.toMap(), {
      'edit': true,
      'add': false,
      'remove': false,
      'reorder': false,
      'add_child': true,
      'remove_child': true,
      'key_options': ['workers', 'http'],
    }, reason: 'the A1 `/logging/levels` row, key for key (the '
        '`key_options` content is this fixture\'s own enum), with '
        '`remove_child:true` from the DYNAMIC governance - the one '
        'row where the F-V2B-1 disagreement disappears because '
        'dynamic keys really are removable (test 18 '
        'attests `remove /box/levels/http`)');

    // The design's executed `/logging/sinks` row: the pattern travels as
    // the regex TEXT and no enum list accompanies it.
    final sinks = entryAt(root, '/box/sinks')!;
    expect(sinks.kind, AisetTreeKind.dynamicKey, reason: 'F-V2B-4 FIXED');
    expect(sinks.capabilities.keyPattern, r'^[a-z]+$',
        reason: 'the declared regex text, not a compiled pattern');
    expect(sinks.capabilities.keyOptions, isNull);
    expect(sinks.capabilities.addChild, isTrue,
        reason: 'a `key_pattern` container has no closed name list: the '
            'open-ended dynamic branch answers it, and '
            '`add /box/sinks/console` is ACCEPTED (test 18)');
    expect(sinks.capabilities.toMap(), {
      'edit': true,
      'add': false,
      'remove': false,
      'reorder': false,
      'add_child': true,
      'remove_child': true,
      'key_pattern': r'^[a-z]+$',
    }, reason: 'the A1 `/logging/sinks` row, key for key');

    // The dynamic ENTRY - a stored key the container governs through
    // `additional_children` - is addressed by its own path, like an array
    // item, so it is removable directly, whatever its value type; a
    // declared key of a CLOSED object never is (test 8).
    final entry = entryAt(root, '/box/levels/http')!;
    expect(entry.kind, AisetTreeKind.leaf,
        reason: 'F-V2B-4 FIXED: the baseline `_kind_of` returns `leaf` for a '
            'SCALAR entry (its `dynamic_key` branch requires the '
            'entry itself to be an object), and `dynamic_key` is the '
            'CONTAINER\'s label - tier-1 parity asks for '
            'the same partition a remote `/tree` client sees');
    expect(entry.capabilities.remove, isTrue, reason: 'a dynamic key is not a '
        'fixed declared member');
    expect(entry.capabilities.edit, isTrue);
    expect(entry.capabilities.reorder, isFalse,
        reason: '`reorder` belongs to array items alone');
    expect(entry.capabilities.addChild, isFalse, reason: 'a scalar entry has no '
        'child affordance');
    expect(entry.capabilities.keyOptions, isNull,
        reason: 'the key metadata is the CONTAINER\'s row, never the entry\'s');
    expect(entry.capabilities.toMap(), {
      'edit': true,
      'add': false,
      'remove': true,
      'reorder': false,
      'add_child': false,
      'remove_child': false,
    }, reason: 'the same map the baseline answers for this entry, '
        'write-path attested in test 18');

    // An OBJECT entry under the pattern-governed container is dynamic in
    // both readings, and does not inherit the container's
    // `key_pattern`.
    final main = entryAt(root, '/box/sinks/main')!;
    expect(main.kind, AisetTreeKind.dynamicKey,
        reason: 'the second half of the baseline partition: an OBJECT entry '
            'under a dynamic parent is `dynamic_key`');
    expect(main.capabilities.keyPattern, isNull);
    expect(main.capabilities.remove, isTrue);
    expect(main.capabilities.addChild, isFalse,
        reason: 'F-V2B-3a applied to a dynamic OBJECT entry: its only '
            'declared child `target` is stored, so `add` of it is a '
            'duplicate and no other key is permitted (it is a CLOSED '
            'object), and `remove /box/sinks/main/target` is refused as a fixed '
            'declared child - test 18');
    expect(main.capabilities.toMap(), {
      'edit': true,
      'add': false,
      'remove': true,
      'reorder': false,
      'add_child': false,
      'remove_child': false,
    });

    // Only STORED keys travel a dynamic container's child sequence: the
    // declared-absent `workers` enum key never becomes a row, so an editor
    // cannot offer it from the snapshot. F-V2B-5: the design's A1
    // child-order rule ("file order, then declared-absent in
    // declaration order") is implemented only for DECLARED
    // children, so a `key_enum` container hides its own closed key set from
    // the walk even though `key_options` names it.
    expect([for (final c in levels.children!) c.path], ['/box/levels/http']);
  });

  test('11. hooks node: all six capabilities false with the reason "hooks" '
      'through the whole subtree, and no reason anywhere else',
      () async {
    final root = await tree(capabilityService(), capDoc, principal: actor);

    final bound = allPaths(root).where((p) => p.startsWith('/hk')).toList();
    expect(bound, ['/hk', '/hk/val', '/hk/val/inner'],
        reason: 'one binding on /hk governs the bound object, the object under '
            'it and the leaf three levels down');
    for (final path in bound) {
      final node = entryAt(root, path)!;
      expect(node.capabilities.toMap(), {...allFalse, 'unsupported': 'hooks'},
          reason: 'the design\'s executed `/hk` answer: every flag false plus '
              'exactly one reason ($path)');
      expect(node.capabilities.edit, isFalse, reason: path);
      expect(node.capabilities.addChild, isFalse,
          reason: '$path declares fillable children and still offers nothing');
      expect(node.capabilities.unsupported, 'hooks', reason: path);
      expect(node.exists, isTrue, reason: '$path is real structure, not a phantom row');
    }

    // The control that keeps this from being a general write refusal: the
    // SAME principal on the SAME document sees the full affordance set next
    // door, and no `unsupported` key leaks outside the bound subtree.
    expect(entryAt(root, '/open')!.capabilities.edit, isTrue);
    expect(entryAt(root, '/box/list')!.capabilities.add, isTrue);
    for (final path in allPaths(root)) {
      if (path.startsWith('/hk')) continue;
      expect(entryAt(root, path)!.capabilities.toMap(),
          isNot(contains('unsupported')),
          reason: '$path is outside the hooks subtree');
    }
  });

  test('12. denied fragment for a no-readSecret principal: accessDenied, all '
      'capabilities false where the same principal sees them TRUE, field '
      'reduced to {type, secret, apply}, and no secret marker anywhere in '
      'that node\'s recursive subtree', () async {
    // A principal that MAY write but may NOT read secrets: the
    // open rows of the same snapshot then carry TRUE flags, so the
    // denied rows' all-false map is demonstrably a DENIAL and not
    // an artifact of a missing write permission (cf. test 12b).
    final writerNoSecret =
        actor.withoutPermissions([AisetPermission.readSecret, AisetPermission.editSecret]);

    for (final view in AisetTreeView.values) {
      final root =
          await tree(capabilityService(), capDoc, principal: writerNoSecret, view: view);
      final where = 'view: $view';

      // (a) The denial is per-fragment: a non-secret sibling of the same
      // container stays open and keeps a TRUE capability.
      final open = entryAt(root, '/open')!;
      expect(open.accessDenied, isFalse, reason: where);
      expect(open.capabilities.edit, isTrue, reason: 'the same principal on '
          'an open row ($where), so the all-false maps below are the DENIAL');
      expect(open.valueText, isNull,
          reason: '$where: a principal whose projection redacts ANYTHING loses '
              'every source text, open rows included — the `get` '
              'rawSourceVisible rule the V1 header documents. This is why '
              'the capability flags, not the text, '
              'carry the open/denied contrast here');
      expect(open.effectiveText, view == AisetTreeView.effective ? 'visible' : isNull,
          reason: where);
      expect(open.origin?.kind, 'file', reason: where);

      // (b) The denied CONTAINER fragment: no affordance at all.
      final credentials = entryAt(root, '/box/credentials')!;
      expect(credentials.accessDenied, isTrue, reason: where);
      expect(credentials.capabilities.toMap(), allFalse,
          reason: 'a denied fragment reports no affordance — the executed '
              'no-secret-reader row ($where)');
      expect(credentials.capabilities.addChild, isFalse,
          reason: 'the same declaration for a reader WITH '
              'readSecret reports it false too, and the reader '
              'WITH readSecret still sees a TRUE capability on the '
              'sibling row (test 13, $where), so the all-false map '
              'below is the DENIAL and not a permission artifact');
      expect(credentials.capabilities.edit, isFalse, reason: where);
      expect(credentials.capabilities.keyOptions, isNull, reason: where);
      expect(credentials.capabilities.keyPattern, isNull, reason: where);
      expect(credentials.capabilities.unsupported, isNull, reason: where);

      // (c) The STRUCTURAL subset ONLY: no `default`, no `description`, no
      // `enum`, no `const` — and the sibling descriptor flags are stripped
      // with them. `/box/tok` declares all four leak shapes.
      final token = entryAt(root, '/box/tok')!;
      expect(token.accessDenied, isTrue, reason: where);
      expect(token.capabilities.toMap(), allFalse, reason: where);
      expect(token.field, {'type': 'string', 'secret': true, 'apply': 'restart'},
          reason: '$where — exactly the three keys the F1 rule keeps');
      expect(token.field!.keys, isNot(contains('required')),
          reason: '$where: the strip keeps THREE keys, not "the structural ones"');
      expect(token.valueText, isNull, reason: where);
      expect(token.effectiveText, isNull, reason: where);
      expect(token.origin, isNull, reason: 'not even a provenance name ($where)');
      expect(token.comments, isNull, reason: where);

      // (d) The fragment-local no-leak claim over the WHOLE recursive
      // subtree (V2a pins the same rule document-wide; this is what a
      // `path: '/box/credentials'` request answers). The declared child
      // structure stays visible, so the scan has real bytes.
      final fragment = dumpTree(credentials);
      for (final marker in secretMarkers) {
        expect(fragment, isNot(contains(marker)),
            reason: 'SEC-01/F1: "$marker" leaked through the $view '
                '/box/credentials subtree');
      }
      expect(allPaths(credentials),
          ['/box/credentials', '/box/credentials/user', '/box/credentials/token'],
          reason: 'denied is not hidden: the declared child sequence survives');
      for (final child in credentials.children!) {
        expect(child.accessDenied, isTrue, reason: child.path);
        expect(child.capabilities.toMap(), allFalse, reason: child.path);
        expect(child.field, {'type': 'string', 'secret': true, 'apply': 'restart'},
            reason: 'the inherited flags are the structural subset ($child)');
      }
      // The secret leaf's own subtree, including its declared
      // default/enum/description.
      final tokenFragment = dumpTree(token);
      for (final marker in secretMarkers) {
        expect(tokenFragment, isNot(contains(marker)),
            reason: 'SEC-01/F1: "$marker" leaked through the $view /box/tok '
                'fragment — the executed baseline ships exactly this');
      }
    }

    // The ANTI-VACUITY control for every scan above: the same document
    // through the same serializer for the permitted principal, with every
    // marker present.
    final permitted = dumpTree(await tree(capabilityService(), capDoc, principal: actor));
    for (final marker in secretMarkers) {
      expect(permitted, contains(marker),
          reason: 'the permitted read must see "$marker", or every no-leak '
              'assertion above passes vacuously');
    }
  });

  test('12b. a reader without settings_write: no capability true on ANY open '
      'row (so "all false" is not a denial signature), while the conditional '
      'shape keys survive', () async {
    final readOnly = Principal('ro', {
      AisetPermission.readSource,
      AisetPermission.readEffective,
      AisetPermission.validate,
    });
    final root = await tree(capabilityService(), capDoc, principal: readOnly);

    final paths = allPaths(root);
    expect(paths.length, greaterThan(25), reason: 'a real walk, not an empty sweep');
    for (final path in paths) {
      final node = entryAt(root, path)!;
      final flags = node.capabilities.toMap().values.whereType<bool>().toList();
      if (node.accessDenied) {
        expect(flags, everyElement(isFalse), reason: path);
        continue;
      }
      expect(flags, everyElement(isFalse),
          reason: '$path: no capability is true without settings_write, so an '
              'all-false map alone cannot prove a DENIAL (test 12 '
              'therefore uses a writer)');
    }

    // The shape metadata is descriptor data, not an affordance, and stays.
    expect(entryAt(root, '/box/levels')!.capabilities.keyOptions, ['workers', 'http']);
    expect(entryAt(root, '/box/sinks')!.capabilities.keyPattern, r'^[a-z]+$');
    expect(entryAt(root, '/hk')!.capabilities.unsupported, 'hooks');

    // This reader also has no readSecret, so the secret rows deny for
    // the SAME reason as test 12 — and the open rows still answer their
    // structure.
    expect(entryAt(root, '/box/tok')!.accessDenied, isTrue);
    expect(entryAt(root, '/box/fixed')!.exists, isTrue);

    // Anti-vacuity of the sweep itself: the fixture answers data, and
    // the ONLY reason no open row has a true flag is the
    // missing write permission — the same principal with
    // `settings_write` sees them true (tests 8/13).
    expect(entryAt(root, '/open')!.valueText, isNull,
        reason: 'no raw source for a caller whose projection redacts '
            'anything (the `get` rule)');
    expect(entryAt(root, '/open')!.origin?.kind, 'file');
    expect(
        entryAt(
                await tree(capabilityService(), capDoc, principal: writerNoSecret),
                '/open')!
            .capabilities
            .edit,
        isTrue,
        reason: 'the all-false sweep above is a PERMISSION answer, not a dead '
            'serializer');
  });

  test('13. a secret node the principal HAS readSecret for: not denied, the '
      'FULL field projection including default/description/enum, and the '
      'marker in the value and effective text', () async {
    final service = capabilityService();
    final sourceRoot = await tree(service, capDoc, principal: actor);
    final effectiveRoot =
        await tree(service, capDoc, principal: actor, view: AisetTreeView.effective);

    final token = entryAt(sourceRoot, '/box/tok')!;
    expect(token.accessDenied, isFalse);
    expect(token.valueText, '"DkkTok9"', reason: 'the stored secret itself');
    expect(token.capabilities.edit, isTrue,
        reason: 'the reader holds write and editSecret');
    expect(token.capabilities.toMap().keys.length, 6,
        reason: 'and no conditional key on a secret leaf');
    expect(token.capabilities.remove, isFalse,
        reason: 'a declared child of the closed object /box is a fixed member');
    expect(token.capabilities.addChild, isFalse, reason: 'a leaf has no child affordance');
    // The exact inverse of test 12(c): every value-bearing member present.
    expect(token.field!['default'], 'SUP3R-SECRET-DEFAULT');
    expect(token.field!['description'], 'the real password');
    expect(token.field!['enum'], ['DkkTok9', 'SUP3R-SECRET-DEFAULT']);
    expect(token.field!['secret'], isTrue,
        reason: 'the flag is REPORTED, so test 12\'s strip is a denial effect and '
            'not a policy of hiding that a position is secret');
    expect(entryAt(effectiveRoot, '/box/tok')!.effectiveText, 'DkkTok9');

    // V1's dedicated leak fixture, opened: the same full projection.
    final leaky =
        entryAt(await tree(shapeService(), secretDoc, principal: actor), '/tok')!;
    expect(leaky.accessDenied, isFalse);
    expect(leaky.field!.keys,
        containsAll(['default', 'description', 'type', 'secret', 'apply']),
        reason: 'the full projection, not the three-key structural subset');
    expect(leaky.valueText, '"DkkTok9"');

    // `enum` on an OPEN dynamic entry, so test 12's absence of it is a
    // real strip and not a map that never carried the key.
    expect(entryAt(sourceRoot, '/box/levels/http')!.field!['enum'], ['info', 'debug']);

    // A secret OBJECT the reader may open: full map, open subtree, the marker
    // in the child's text, and the child affordances TRUE.
    final credentials = entryAt(sourceRoot, '/box/credentials')!;
    expect(credentials.accessDenied, isFalse);
    expect(credentials.field!.keys, containsAll(['required', 'nullable', 'read_only']));
    expect(credentials.field!.keys, isNot(contains('default')),
        reason: 'the container declares no default — the strip is only about '
            'members that were there');
    expect(credentials.capabilities.addChild, isFalse,
        reason: 'the CLOSED secret object has nothing left to create: both '
            'declared children are stored and no other key is '
            'permitted (F-V2B-2, write-path truth; test 18 attests the '
            'refusals). `edit` is the row\'s TRUE flag, so the '
            'denied row in test 12 still contrasts against it');
    expect(credentials.capabilities.edit, isTrue);
    expect(entryAt(credentials, '/box/credentials/user')!.accessDenied, isFalse);
    expect(entryAt(credentials, '/box/credentials/user')!.valueText, '"DkkUser1"');
    expect(entryAt(credentials, '/box/credentials/user')!.capabilities.edit, isTrue);
    expect(dumpTree(credentials), contains('DkkUser1'));
  });

  test('14. union node: the matched alternative is REPORTED and owns the '
      'child sequence, the key metadata and the removable-child '
      'answer; the container creation answer is the write path\'s own',
      () async {
    final root = await tree(capabilityService(), capDoc, principal: actor);

    final shape = entryAt(root, '/box/shape')!;
    expect(shape.type, 'union', reason: 'the DECLARED type stays the union');
    expect(shape.kind, AisetTreeKind.objectNode,
        reason: 'the MATCHED alternative is an object, and the baseline '
            'overrides the kind with the active alternative\'s shape '
            '(`tree.py:161-163`); a union whose alternative is a scalar '
            'answers `leaf` instead (test 18b)');
    expect(shape.exists, isTrue);
    expect([for (final c in shape.children!) c.path], ['/box/shape/mode'],
        reason: 'the alternative that MATCHED owns the child sequence - the other '
            'alternative\'s `other` key is not offered, so the walk '
            'does resolve the alternative for STRUCTURE');
    expect(entryAt(root, '/box/shape/mode')!.capabilities.edit, isTrue,
        reason: 'and the matched child edits normally');

    // F-V2B-6a FIXED: the union reports the alternative its stored value
    // validated against. The index comes from the ONE validator the
    // write pipeline\'s validate stage uses (`validateValue`), which is exactly
    // how the baseline resolves the active alternative
    // (`tree.py:154-159` + `_matched_option`, `tree.py:425`).
    expect(shape.matchedOption, 0,
        reason: 'the executed baseline answers matched_option:0 on this shape');
    expect(shape.toMap()['matched_option'], 0,
        reason: 'and the wire key is EMITTED, so the remote `GET /tree` '
            'client of design A5 gets the union-shape signal');

    // F-V2B-6b FIXED on the removal half: the container affordances are
    // no longer structurally false for every union. `remove_child:true` is
    // write-path truth - `_authorizeRemoval`\'s fixed-declared-child
    // rule addresses an OBJECT parent and a union\'s type is `union`, so
    // `remove /box/shape/mode` is ACCEPTED (test 18). The child sequence
    // lists `mode`, and the row now offers the operation on it
    // that the write path allows, which is what unblocks UI-02.
    //
    // The creation half is NOT promised, and that is
    // also write-path truth rather than a baseline match: the one
    // `_authorizeAdd` entry point refuses `Cannot add to union at
    // '/box/shape'` for EVERY key, including an absent key
    // the matched alternative declares, so `add_child:true` there
    // would be exactly the kind of promise F-V2B-1 was raised against. The
    // design\'s EXECUTED union row says `add_child:true`; the
    // baseline\'s tree asks the alternative while its own write path
    // refuses the operation (reported as F-V2C-2, with
    // test 18b pinning the refusal).
    expect(shape.capabilities.toMap(), {
      'edit': true,
      'add': false,
      'remove': false,
      'reorder': false,
      'add_child': false,
      'remove_child': true,
    }, reason: '`edit:true` is the union node\'s own rewrite '
        'right and `remove:false` is the fixed-declared-child rule of the '
        'closed object `/box` (F-V2B-3b\'s reasoning, unchanged); '
        '`remove_child:true` is F-V2B-6b fixed and `add_child:false` is '
        'the write path\'s answer');
  });

  test('18. every capability the map PROMISES is an operation '
      '`applyOperations` accepts, and every one it WITHHOLDS is an operation it '
      'refuses (slice V2c: the map is derived from the write '
      'path, so the two cannot drift)', () async {
    // Each expectation below is the write path\'s OWN answer for the
    // pointer the flag names: an ACCEPTED refusal would be the
    // F-V2B-1/F-V2B-3a class of bug, and a REFUSED acceptance would be
    // a capability the map withholds (F-V2B-6b\'s `remove_child`).
    final service = capabilityService();
    final pair = await service.revisionPair(capDoc, principal: actor);

    Future<void> accepted(String label, List<AisetOperation> operations) async {
      final result = await service.applyOperations(capDoc, operations,
          expected: pair, principal: actor, dryRun: true);
      expect(result.failure, isNull, reason: '$label: ${result.failure?.message}');
      expect(result.issues, isEmpty, reason: label);
      expect(result.stored, isFalse, reason: 'a dry run writes nothing');
    }

    Future<void> refused(String label, List<AisetOperation> operations,
        {String? reason}) async {
      final result = await service.applyOperations(capDoc, operations,
          expected: pair, principal: actor, dryRun: true);
      final vetoed = result.issues.any((issue) => issue.rule == 'operation')
          ? result.issues.first.message
          : result.failure?.message ?? '';
      expect(result.failure != null || result.issues.isNotEmpty, isTrue,
          reason: '$label: the write path ACCEPTED an operation the map withholds');
      if (reason != null) {
        expect(vetoed, contains(reason), reason: label);
      }
    }

    const add = AisetOperationKind.add;
    const remove = AisetOperationKind.remove;

    // `add_child:true` on `/box/fixed` (test 8) promises a creation,
    // and the creation is accepted.
    await accepted('add /box/fixed/optional',
        [AisetOperation(kind: add, path: '/box/fixed/optional', valueText: '"x"')]);
    // `add_child:true` on the dynamic containers (test 10) promises an
    // enum name and a pattern name respectively.
    await accepted('add /box/levels/workers',
        [AisetOperation(kind: add, path: '/box/levels/workers', valueText: '"info"')]);
    await accepted('add /box/sinks/console',
        [AisetOperation(kind: add, path: '/box/sinks/console', valueText: '{ target: "t" }')]);
    // `add_child:false` on the closed containers is a real
    // refusal, not an artifact of the probe: a new name is
    // not permitted and a stored name is a duplicate.
    await refused('add /box/newKey',
        [AisetOperation(kind: add, path: '/box/newKey', valueText: '"x"')],
        reason: 'is not permitted');
    await refused('add /box/locked/newKey',
        [AisetOperation(kind: add, path: '/box/locked/newKey', valueText: '"x"')],
        reason: 'is not permitted');
    await refused('add /box/fixed/keep (stored)',
        [AisetOperation(kind: add, path: '/box/fixed/keep', valueText: '"x"')],
        reason: 'Duplicate object key');
    await refused('add /box/locked/ro (stored)',
        [AisetOperation(kind: add, path: '/box/locked/ro', valueText: '"x"')],
        reason: 'declares read-only children');
    await refused('add /box/levels/http (stored dynamic key)',
        [AisetOperation(kind: add, path: '/box/levels/http', valueText: '"info"')],
        reason: 'Duplicate object key');
    await refused('add /box/levels/zzz (not in key_enum)',
        [AisetOperation(kind: add, path: '/box/levels/zzz', valueText: '"info"')],
        reason: 'is not in key_enum');
    // `remove_child:false` on a closed object is
    // FORBIDDEN with the fixed-declared-child reason (F-V2B-1),
    // and `remove_child:true` on the dynamic and union rows is
    // genuinely accepted (F-V2B-6b).
    await refused('remove /box/fixed/keep', [AisetOperation(kind: remove, path: '/box/fixed/keep')],
        reason: 'is a fixed declared child');
    await refused('remove /open', [AisetOperation(kind: remove, path: '/open')],
        reason: 'is a fixed declared child');
    await refused('remove /box/list/0/id', [AisetOperation(kind: remove, path: '/box/list/0/id')],
        reason: 'is a fixed declared child');
    await refused('remove /box/sinks/main/target',
        [AisetOperation(kind: remove, path: '/box/sinks/main/target')],
        reason: 'is a fixed declared child');
    await accepted('remove /box/levels/http',
        [AisetOperation(kind: remove, path: '/box/levels/http')]);
    await accepted('remove /box/sinks/main',
        [AisetOperation(kind: remove, path: '/box/sinks/main')]);
    await accepted('remove /box/shape/mode',
        [AisetOperation(kind: remove, path: '/box/shape/mode')]);
    // The rows\' own `remove`: true for the item and the
    // dynamic entries, false for the fixed members - including the
    // ARRAY container whose baseline row said true (F-V2B-3b).
    await accepted('remove /box/list/0', [AisetOperation(kind: remove, path: '/box/list/0')]);
    await refused('remove /box/list', [AisetOperation(kind: remove, path: '/box/list')],
        reason: 'is a fixed declared child');
    await refused('remove /box/shape', [AisetOperation(kind: remove, path: '/box/shape')],
        reason: 'is a fixed declared child');
    await refused('remove /box/credentials',
        [AisetOperation(kind: remove, path: '/box/credentials')],
        reason: 'is a fixed declared child');
    // `add:true` on `/box/list` is the append the
    // write path accepts, and a key pointer at an array is the refusal
    // `add` states.
    await accepted('add /box/list/-',
        [AisetOperation(kind: add, path: '/box/list/-', valueText: '{ id: "c", tag: "d" }')]);
    await refused('add /box/list/2',
        [AisetOperation(kind: add, path: '/box/list/2', valueText: '{ id: "c" }')],
        reason: 'use the \'-\' append token');
  });

  test('18b. the union rows: the matched alternative is the one that '
      'VALIDATES (not the first), a non-matching or absent value has no match, '
      'the array alternative does not smuggle items into a container row, and '
      'a denied union leaks neither the match nor its alternative '
      '(F-V2C-2, F-V2C-3)', () async {
    final root = await tree(capabilityService(), unionDoc, principal: actor);
    final denied = await tree(capabilityService(), unionDoc, principal: writerNoSecret);

    // A NON-FIRST alternative matches: alternative 0 demands
    // `minimum: 100` and the stored value is 42, so `1` is the only
    // answer consistent with a real validation pass
    // rather than a constant 0.
    final pick = entryAt(root, '/pick')!;
    expect(pick.matchedOption, 1);
    expect(pick.toMap()['matched_option'], 1);
    expect(pick.capabilities.toMap(), {...allFalse, 'edit': true});

    // No alternative accepts the value: no match, and the
    // wire key stays absent like the baseline\'s `None`.
    // (This fixture is deliberately INVALID ON DISK for that
    // reason; the snapshot still answers, which is what the
    // `invalidOnDisk` state is for.)
    final stuck = entryAt(root, '/stuck')!;
    expect(stuck.matchedOption, isNull, reason: 'neither alternative validates');
    expect(stuck.toMap(), isNot(contains('matched_option')));
    expect(stuck.capabilities.toMap(), {...allFalse, 'edit': true});

    // An absent union has nothing to match (the baseline asks
    // only when `stored is not MISSING`).
    final ghost = entryAt(root, '/ghost')!;
    expect(ghost.exists, isFalse);
    expect(ghost.matchedOption, isNull);
    expect([for (final c in ghost.children!) c.path], isEmpty,
        reason: 'with no match there is no alternative to take declared keys from');

    // The ARRAY alternative of a union matches, and the row keeps the
    // V1 CONTAINER shape instead of pretending to be an array
    // with no `items`: reported as F-V2C-3, to move with the shape in V3.
    final rows = entryAt(root, '/rows')!;
    expect(rows.matchedOption, 0, reason: 'the array alternative validates');
    expect(rows.kind, AisetTreeKind.objectNode, reason: 'F-V2C-3');
    expect(rows.items, isNull, reason: 'the V1 shape keys off the DECLARED type');
    expect(rows.capabilities.toMap(), {...allFalse, 'edit': true});

    // The secret union: an open read reports the match, and the
    // DENIED fragment reports none - which alternative a
    // withheld value fits is itself a fact about that value, so the
    // SEC-01 F1 posture covers `matched_option` too.
    final secShape = entryAt(root, '/secShape')!;
    expect(secShape.accessDenied, isFalse);
    expect(secShape.matchedOption, 0);
    expect(secShape.capabilities.removeChild, isTrue);
    expect(entryAt(secShape, '/secShape/deep')!.valueText, '"$unionSecretMarker"');
    final deniedShape = entryAt(denied, '/secShape')!;
    expect(deniedShape.accessDenied, isTrue);
    expect(deniedShape.matchedOption, isNull, reason: 'the denial reveals no match');
    expect(deniedShape.toMap(), isNot(contains('matched_option')));
    expect(deniedShape.capabilities.toMap(), allFalse);
    expect(deniedShape.field, {'type': 'union', 'secret': true, 'apply': 'restart'},
        reason: 'the F1 strip rule is intact on a union too');
    expect([for (final c in deniedShape.children!) c.path], isEmpty,
        reason: 'F-V2C-1, REPORTED: the "denied is not hidden" structure a '
            'DENIED OBJECT keeps is unavailable for a union, because '
            'the declared key set lives in the alternative the denial '
            'withholds. The path and shape stay visible');
    final fragment = dumpTree(deniedShape);
    expect(fragment, isNot(contains(unionSecretMarker)));
    expect(fragment, contains('/secShape'));
    // Anti-vacuity: the SAME subtree for the permitted
    // reader carries the marker, so the scan above is not vacuous.
    expect(dumpTree(secShape), contains(unionSecretMarker));

    // F-V2C-2: the union\'s `add_child:false` is the write path\'s
    // own answer, and it holds for a key the matched alternative
    // DECLARES and leaves ABSENT - exactly the promise the design\'s
    // executed union table row makes. `/box/shape`\'s alternative 1
    // declares `other`, which the stored value does not have.
    final service = capabilityService();
    final pair = await service.revisionPair(capDoc, principal: actor);
    final result = await service.applyOperations(capDoc, [
      AisetOperation(kind: AisetOperationKind.add, path: '/box/shape/other', valueText: '"x"')
    ], expected: pair, principal: actor, dryRun: true);
    expect(result.issues.map((issue) => issue.message).join('; '),
        contains('Cannot add to union'),
        reason: 'the write path refuses the creation the baseline table '
            'promises, so our `add_child:false` is the '
            'write-path-consistent answer');
    final shape = entryAt(await tree(service, capDoc, principal: actor), '/box/shape')!;
    expect(shape.capabilities.addChild, isFalse);
    expect(shape.capabilities.removeChild, isTrue);
  });

  test('19. the parity sweep: on EVERY row of the capability fixture, '
      'each `remove`, `remove_child` and `add_child` flag equals the write '
      'path\'s own answer for that pointer, so the map cannot drift from '
      '`applyOperations` again (slice V2c)', () async {
    final service = capabilityService();
    final pair = await service.revisionPair(capDoc, principal: actor);
    const remove = AisetOperationKind.remove;
    const add = AisetOperationKind.add;

    /// The write path\'s answer for one staged `remove`.
    Future<bool> removalAccepted(String path) async {
      final result = await service.applyOperations(capDoc, [
        AisetOperation(kind: remove, path: path)
      ], expected: pair, principal: actor, dryRun: true);
      return result.failure == null && result.issues.isEmpty;
    }

    /// Whether the write path accepts an `add` of [name] under
    /// [container] with SOME value - the question `add_child` answers
    /// is "could a key be created here", not "with this submitted text", so
    /// the sweep tries one text per declared shape
    /// instead of pinning the fixture\'s constraints into the test.
    Future<bool> addAccepted(String container, String name) async {
      for (final value in const ['"x"', '"info"', '1', 'true', '{}', '{ target: "t" }']) {
        final result = await service.applyOperations(capDoc, [
          AisetOperation(kind: add, path: '$container/$name', valueText: value)
        ], expected: pair, principal: actor, dryRun: true);
        if (result.failure == null && result.issues.isEmpty) return true;
      }
      return false;
    }

    final root = await tree(service, capDoc, principal: actor);
    final rows = [for (final path in allPaths(root)) entryAt(root, path)!];
    expect(rows.length, greaterThan(25), reason: 'the sweep covers the real walk');
    var removalChecks = 0;
    var containerChecks = 0;
    for (final node in rows) {
      final caps = node.capabilities;
      if (node.accessDenied || caps.unsupported != null) {
        // A denied or `hooks` row promises nothing at all, which is
        // the SEC-01 and amendment-9 posture rather than a parity case.
        expect(caps.toMap().values.whereType<bool>(), everyElement(isFalse),
            reason: node.path);
        continue;
      }
      // `remove` is this position\'s removability out of its parent.
      // The root pointer has no parent and is refused separately
      // (`AisetNodeCapabilities.remove` documents it).
      if (node.path.isNotEmpty) {
        expect(caps.remove, await removalAccepted(node.path),
            reason: '${node.path}: `remove` is not the write path\'s answer '
                'for a `remove` of this pointer');
        removalChecks++;
      }
      // `toMap` emits the six keys on EVERY row, so the container rows
      // are the ones with a child sequence, and the sweep
      // re-states the invariant that only a container row may
      // ever answer them true.
      if (node.children != null) {
        // `remove_child` is the OR over the keys this row LISTS.
        var removable = false;
        for (final child in node.children!) {
          if (!child.exists) continue;
          if (await removalAccepted(child.path)) removable = true;
        }
        expect(caps.removeChild, removable,
            reason: '${node.path}: `remove_child` is not the write path\'s answer '
                'for the keys this row lists');
        // `add_child` is "some key could be CREATED here". The candidates the
        // snapshot itself exposes are the declared-absent children plus the
        // `key_options` names it does not list (F-V2B-5); a row with
        // `key_pattern` and no closed name list is probed with one
        // matching name, which is the open-ended branch the map asks.
        var creatable = false;
        for (final child in node.children!) {
          if (child.exists) continue;
          if (await addAccepted(node.path, child.path.split('/').last)) creatable = true;
        }
        for (final option in caps.keyOptions ?? const <String>[]) {
          if ([for (final c in node.children!) c.path.split('/').last].contains(option)) continue;
          if (await addAccepted(node.path, option)) creatable = true;
        }
        final pattern = caps.keyPattern;
        if (!creatable && pattern != null && pattern.contains('[a-z]')) {
          creatable = await addAccepted(node.path, 'zzprobe');
        }
        expect(caps.addChild, creatable,
            reason: '${node.path}: `add_child` is not the write path\'s answer for '
                'the keys that could be created here');
        containerChecks++;
      }
    }
    expect(removalChecks, greaterThan(20), reason: 'the sweep is not vacuous');
    expect(containerChecks, greaterThan(6), reason: 'the sweep is not vacuous');
    for (final node in rows) {
      if (node.children == null && !node.accessDenied && node.capabilities.unsupported == null) {
        expect(node.capabilities.addChild, isFalse,
            reason: '${node.path}: a non-container row promises no child');
        expect(node.capabilities.removeChild, isFalse,
            reason: '${node.path}: a non-container row promises no child');
      }
    }

    // The same fixture for a principal that may not write: every
    // flag is false, and the reason is the write
    // permission the SERVICE asks before it ever reaches
    // `authorization.dart` (a dry run asks only `validate`,
    // which is why the parity probes above run for the writer). The
    // reader is refused FORBIDDEN for the very pointers the writer
    // may remove, so the all-false map withholds nothing the
    // write path would accept from HER.
    final readOnly = Principal('ro', {
      AisetPermission.readSource,
      AisetPermission.readEffective,
      AisetPermission.validate,
    });
    final roRoot = await tree(service, capDoc, principal: readOnly);
    for (final path in allPaths(roRoot)) {
      expect(entryAt(roRoot, path)!.capabilities.toMap().values.whereType<bool>(),
          everyElement(isFalse), reason: path);
    }
    for (final path in ['/box/list/0', '/box/shape/mode', '/box/levels/http']) {
      expect(await removalAccepted(path), isTrue,
          reason: '$path: the writer may remove it, so the reader\'s '
              'all-false row must be a PERMISSION answer');
      final refused = await service.applyOperations(capDoc, [
        AisetOperation(kind: remove, path: path)
      ], expected: pair, principal: readOnly);
      expect(refused.failure?.code, AisetErrorCode.forbidden,
          reason: '$path: the reader is refused the write itself');
      expect(refused.stored, isFalse);
    }
    expect((await service.revisionPair(capDoc, principal: actor)).source,
        pair.source,
        reason: 'the refused commits wrote nothing');
  });

  test('15. SCALAR root document: the denied-keeps-structure rule on the root '
      'entry itself (three-key field, no children or items), and the open root '
      'as a valued non-denied leaf', () async {
    final service = capabilityService();

    // The per-node positive half of the matrix's `rootSecret` fixture:
    // V2a asserts the document-wide no-leak, this asserts what the single root
    // ENTRY answers when there is no container to keep structure under.
    final denied = await tree(service, rootSecretDoc, principal: writerNoSecret);
    expect(denied.path, '');
    expect(denied.kind, AisetTreeKind.leaf);
    expect(denied.type, 'string');
    expect(denied.accessDenied, isTrue);
    expect(denied.exists, isTrue,
        reason: 'a value IS stored there: DENIED withholds it and does not '
            'pretend the document is empty');
    expect(denied.valueText, isNull);
    expect(denied.effectiveText, isNull);
    expect(denied.origin, isNull);
    expect(denied.children, isNull);
    expect(denied.items, isNull);
    expect(denied.capabilities.toMap(), allFalse,
        reason: 'the root of a secret document denies its own row, and it has no '
            'child entry to hide the value in');
    expect(denied.field, {'type': 'string', 'secret': true, 'apply': 'live'},
        reason: 'the structural subset at the document root too');
    final dump = dumpTree(denied);
    for (final marker in [...secretMarkers, 'RkkSecretRoot']) {
      expect(dump, isNot(contains(marker)), reason: marker);
    }

    // The permitted read of the same document: an ordinary valued,
    // non-denied leaf with real provenance, so the scan above is not
    // passing on an implementation that hides the root from everyone.
    final open = await tree(service, rootSecretDoc, principal: actor);
    expect(open.accessDenied, isFalse);
    expect(open.valueText, '"RkkSecretRoot"');
    expect(open.origin?.kind, 'file');
    expect(open.field!['secret'], isTrue);
    expect(open.field!['type'], 'string');
    // F-V2B-7: this row carries NO true capability, because the surface
    // refuses `edit` at the root POINTER ("a whole-document replacement is
    // the separate `replace` operation", the `AisetNodeCapabilities.edit` doc)
    // while the
    // executed baseline answers `edit:true` on a scalar root (and `edit:true`
    // on the OBJECT root of the demo document too). It is a deliberate
    // Dart-side rule, so the positive half of THIS row is pinned as
    // value/origin/field rather than as a capability flag — every other
    // capability row above keeps both a true and a false flag.
    expect(open.capabilities.toMap(), allFalse,
        reason: 'all six false at a scalar root (our rule) vs the baseline\'s '
            'edit:true');
    expect(open.capabilities.addChild, isFalse,
        reason: 'and a scalar has no children to add to in either reading');
  });

  test('16. scalar leaf rows: an open leaf edits and offers nothing else; a '
      'leaf inside a secret subtree denies all six and carries no marker',
      () async {
    final service = capabilityService();
    final permitted = await tree(service, capDoc, principal: actor);
    final withheld = await tree(service, capDoc, principal: writerNoSecret);

    // An open leaf under a closed object: the pair the amendment-15 editor
    // reads.
    final open = entryAt(permitted, '/open')!;
    expect(open.kind, AisetTreeKind.leaf);
    expect(open.accessDenied, isFalse);
    expect(open.capabilities.edit, isTrue);
    expect(open.capabilities.add, isFalse);
    expect(open.capabilities.addChild, isFalse);
    expect(open.capabilities.removeChild, isFalse);
    expect(open.capabilities.reorder, isFalse);
    expect(open.capabilities.remove, isFalse,
        reason: '`open` is a declared child of the CLOSED root: a fixed member, '
            'never removable — the `remove:false` half of the design\'s '
            'closed-object row, which the write path agrees with');
    expect(open.capabilities.toMap().keys.length, 6,
        reason: 'a leaf carries no conditional key at all');
    expect(open.field!['secret'], isFalse);

    // A SCALAR leaf inside a SECRET subtree, for a principal without
    // readSecret: the denial reaches the leaf's OWN capabilities and
    // projection, not only its parent's value.
    final leaf = entryAt(withheld, '/box/credentials/user')!;
    expect(leaf.kind, AisetTreeKind.leaf);
    expect(leaf.accessDenied, isTrue);
    expect(leaf.capabilities.toMap(), allFalse);
    expect(leaf.capabilities.edit, isFalse,
        reason: 'the compiler inherits `secret`, so the leaf\'s own row denies and '
            'not merely the container\'s');
    expect(leaf.field, {'type': 'string', 'secret': true, 'apply': 'restart'},
        reason: 'the INHERITED `apply` is structural and stays');
    expect(leaf.valueText, isNull);
    expect(leaf.origin, isNull);
    expect(dumpTree(leaf), isNot(contains('DkkUser1')));

    // The permitted read of the SAME leaf: valued, and the same
    // all-false-but-`edit` shape, so the denial above is a real capability
    // change and not an artifact of the leaf shape.
    final seen = entryAt(permitted, '/box/credentials/user')!;
    expect(seen.accessDenied, isFalse);
    expect(seen.valueText, '"DkkUser1"');
    expect(seen.capabilities.toMap(), {...allFalse, 'edit': true});
    expect(seen.capabilities.removeChild, isFalse);
    expect(seen.capabilities.remove, isFalse,
        reason: 'the secret object is itself closed, so its declared child is a '
            'fixed member');

    // A document whose ROOT is a plain non-secret scalar: the leaf row at the
    // top position, where no container can carry an affordance.
    final scalar = await tree(service, scalarLeafDoc, principal: actor);
    expect(scalar.kind, AisetTreeKind.leaf);
    expect(scalar.accessDenied, isFalse);
    expect(scalar.valueText, '"just-a-string"');
    expect(scalar.capabilities.toMap(), allFalse,
        reason: 'the root rule refuses `edit` here too (test 15, F-V2B-7)');
    expect(scalar.field!['secret'], isFalse);
    expect(scalar.origin?.kind, 'file');
  });

  test('17. the six always-present keys in the baseline order on every row of '
      'the fixture, and the conditional keys ONLY on the rows the A1 table puts '
      'them on', () async {
    final service = capabilityService();
    final open = await tree(service, capDoc, principal: actor);
    final denied = await tree(service, capDoc, principal: writerNoSecret);

    final rows = [
      for (final path in allPaths(open)) entryAt(open, path)!,
      for (final path in allPaths(denied)) entryAt(denied, path)!,
    ];
    expect(rows.length, greaterThan(50),
        reason: 'the sweep must cover real rows, not an empty walk');
    for (final node in rows) {
      final keys = node.capabilities.toMap().keys.toList();
      expect(keys.take(alwaysKeys.length).toList(), alwaysKeys,
          reason: '${node.path}: the baseline emits the six, in order, always');
      for (final conditional in keys.skip(alwaysKeys.length)) {
        expect(const ['key_options', 'key_pattern', 'unsupported'],
            contains(conditional),
            reason: '${node.path}: there is no fourth conditional key');
      }
    }

    // The conditional keys appear on exactly the rows that declare them, which
    // the emission rule alone cannot show: an all-false map simply
    // carries no conditional key.
    Map<String, Object?> caps(String path) => entryAt(open, path)!.capabilities.toMap();
    expect(caps('/box/levels').keys, contains('key_options'));
    expect(caps('/box/sinks').keys, contains('key_pattern'));
    expect(caps('/hk').keys, contains('unsupported'));
    for (final path in allPaths(open)) {
      if (path == '/box/levels' || path == '/box/sinks' || path.startsWith('/hk')) {
        continue;
      }
      expect(caps(path).keys.toSet().difference(alwaysKeys.toSet()), isEmpty,
          reason: '$path carries no conditional capability key');
    }

    // The union over the whole matrix is exactly the baseline's nine keys in
    // the baseline's first-seen order (design A1).
    final seenOrder = <String>[];
    for (final node in rows) {
      for (final key in node.capabilities.toMap().keys) {
        if (!seenOrder.contains(key)) seenOrder.add(key);
      }
    }
    expect(seenOrder, [
      'edit',
      'add',
      'remove',
      'reorder',
      'add_child',
      'remove_child',
      'key_options',
      'key_pattern',
      'unsupported',
    ]);
  });
}
