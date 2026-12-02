// The demo-config coverage test of `examples/basic_editor`
// (stage-4 slice S4m / T-91d2c). It proves the shipped demo config
// EXERCISES EVERY DATA CASE the amendment-2/5/15 grammar supports and
// that the real pipeline + editor handle each one, HONEST TO THE
// SHIPPED CODE (downgrades noted inline). It adds only NEW top-level
// `advanced` nodes to the descriptor + seed, so the pinned
// `theme`/`player`/`profile`/`api` shapes the other example tests bind
// to are untouched, and it re-pins none of them.
//
//  1. LOAD: the extended descriptor COMPILES, and the extended seed
//     validates against it through the REAL bootstrap (zero
//     error-severity issues). The "seed is valid" proof.
//  2. UNION (`children_options`): `layout` is a union of a string and
//     an object alternative; the core validator accepts a value fitting
//     EITHER and rejects one fitting NEITHER; the tree RENDERS the
//     union row. Downgrade: this slice routes a union to STRUCTURAL
//     editing, so tapping the union row opens NO inline scalar editor —
//     asserted as shipped. The ACTIVE object alternative's leaf
//     (`columns`) IS editable and round-trips a real `set`.
//  3. OPEN dynamic object (`key_pattern` + `additional_children`): a
//     pattern-matching key (`framerate`) applies and lands; a violating
//     key (`BadKey`) is REFUSED. `keyMatchesPattern` pins the
//     governance; the editor offers add on the dynamic container and
//     none on a fixed-declared one.
//  4. CLOSED dynamic object (`key_enum` + `additional_children`): a
//     listed key (`evening`) adds, an unlisted one (`night`) is refused.
//  5. REQUIRED: `displayName.required` is true; the editor shows the
//     `required` chip and offers NO remove (`canRemove` false); a
//     forced `remove` is REFUSED with the documented FORBIDDEN rule and
//     deletes nothing. A genuinely removable sibling proves the missing
//     affordance is the `required` rule, not a blanket no-remove.
//  6. NULLABLE + the SIX amendment-2 states: `notes` is `nullable` and
//     stored EXPLICIT NULL; the six states render pairwise-distinctly.
//  7. DEFAULT-APPLIED + ABSENT: `prefs.ui.lastTab` is declared with a
//     `default` and NOT stored (effective = default, stored = nothing,
//     provenance = defaultValue); the declared-but-absent `telemetryId`
//     row appears ONLY with `showAbsent` and is creatable.

import 'dart:io';

import 'package:aiset_core/aiset_core.dart';
import 'package:aiset_flutter/aiset_flutter.dart';
import 'package:basic_editor/main.dart';
import 'package:basic_editor/runtime_types.dart';
import 'package:basic_editor/settings_connection.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// One of the example's tracked assets, read byte-for-byte
/// like the other example tests (the files under `assets/` are what `rootBundle` ships).
String asset(String name) => File('assets/$name').readAsStringSync();

/// The demo descriptor + seed, loaded through the REAL bootstrap over an
/// in-memory store. The caller keeps the store to read the committed
/// bytes.
Future<({AisetMemoryStorage store, AisetBootstrapResult result})>
    loadDemo() async {
  final store = AisetMemoryStorage(absent: true);
  final result = await AisetBootstrap(
    source: AisetBootstrapSourceMemory(store),
    documentId: kSettingsDocumentId,
    principal: Principal.demo(),
    descriptorSource: asset('settings_descriptor.json5'),
    seedText: asset('settings.json5'),
  ).run();
  return (store: store, result: result);
}

/// The pointers the six amendment-2 leaf states live at in the demo seed.
const String _nullPointer = '/advanced/notes'; // explicit null
const String _zeroPointer = '/advanced/retries'; // stored 0
const String _emptyPointer = '/advanced/workspace'; // stored ""
const String _falsePointer = '/player/muted'; // stored false
const String _defaultPointer = '/advanced/prefs/ui/lastTab'; // default-applied
const String _absentPointer = '/advanced/telemetryId'; // declared, not stored

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// A stage big enough that the demo tree's rows are on-stage
  /// for taps; the row finders themselves use `skipOffstage:
  /// false`, so a collapsed/offstage row is still readable.
  void setStage(WidgetTester tester) {
    tester.view.physicalSize = const Size(1400, 9000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  Finder keyed(String name) =>
      find.byKey(ValueKey<String>(name), skipOffstage: false);

  /// The value-column text the editor renders at [path], or `null` when no such
  /// row is built.
  String? valueText(WidgetTester tester, String path) {
    final found = keyed('row-value:$path');
    if (found.evaluate().isEmpty) return null;
    return tester.widget<Text>(found).data;
  }

  /// The type-chip text the editor renders at [path].
  String typeText(WidgetTester tester, String path) {
    final chip = find
        .descendant(
            of: keyed('row-type:$path'),
            matching: find.byType(Text),
            matchRoot: true)
        .first;
    return tester.widget<Text>(chip).data!;
  }

  /// Opens the technical-details disclosure so `row-type:` and
  /// `row-key:` render. proposal_1 VISUAL row 2 moved
  /// those two chips behind the disclosure; a test that
  /// reads the type must first open it (the same adaptation
  /// pattern used by `ui01_breakpoint_test.dart` and
  /// `editor_tree_rendering_test.dart`).
  Future<void> showTechnicalDetails(WidgetTester tester) async {
    await tester.tap(keyed('details-technical-toggle'), warnIfMissed: false);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(keyed('details-technical-toggle'), findsOneWidget,
        reason: 'precondition: the technical-details toggle is present');
  }

  /// The app over the demo seed, settled past the host's theme animation;
  /// returns the controller the APP built for itself (the one whose writes the
  /// rendered tree reflects).
  Future<AisetEditorController> pumpDemo(WidgetTester tester) async {
    setStage(tester);
    final store = AisetMemoryStorage(absent: true);
    final bootstrap = await AisetBootstrap(
      source: AisetBootstrapSourceMemory(store),
      documentId: kSettingsDocumentId,
      principal: Principal.demo(),
      descriptorSource: asset('settings_descriptor.json5'),
      seedText: asset('settings.json5'),
    ).run();
    await tester.pumpWidget(BasicEditorApp(
      connection: RuntimeConnection.connected(
        bootstrap.session!,
        capabilities: bootstrap.capabilities,
        runtimeDescription: 'memory://coverage'),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    return tester.widget<AisetSettingsPage>(find.byType(AisetSettingsPage))
        .controller;
  }

  // -- 1. the extended descriptor + seed load cleanly through the pipeline --

  test('the extended descriptor compiles with no error', () {
    final compiled = compileDescriptor(asset('settings_descriptor.json5'));
    expect(compiled.root.type, 'object',
        reason: 'the union / key_pattern / key_enum nodes added for T-91d2c '
            'all sit inside a descriptor that still compiles clean');
  });

  test('the extended seed is VALID against the descriptor: it loads with '
      'zero error-severity issues', () async {
    final demo = await loadDemo();
    expect(demo.result.outcome, AisetBootstrapOutcome.seeded,
        reason: '${demo.result.summary} ${demo.result.failure ?? ''}');
    expect(demo.result.isUsable, isTrue);
    final snapshot = demo.result.session!.snapshot;
    expect(snapshot.invalidOnDisk, isFalse, reason: snapshot.invalidReason);
    final errors = snapshot.issues
        .where((issue) => issue.severity == AisetSeverity.error)
        .map((issue) => '${issue.rule} at ${issue.path}')
        .toList();
    expect(errors, isEmpty,
        reason: 'the seed carries a union value, pattern-governed and '
            'enum-governed dynamic keys, a required field, an '
            'explicit null and a 0/""/false leaf — '
            'every one must validate: $errors');
  });

  // -- 2. the union: both shapes valid, a third rejected, and the row renders --

  test('the union node declares two alternatives and accepts a '
      'value that fits either, refusing one that fits neither', () {
    final compiled = compileDescriptor(asset('settings_descriptor.json5'));
    final layout = compiled.nodeAt('/advanced/layout');
    expect(layout, isNotNull);
    expect(layout!.type, 'union');
    final optionTypes = [for (final o in layout.optionNodes!) o.type];
    expect(optionTypes, <String>['string', 'object'],
        reason: 'a layout is either a named preset (string) or a '
            'structured object');
    final preset = validateValue('modern', layout, '/advanced/layout');
    expect(preset, isEmpty, reason: 'the string alternative accepts a preset');
    final structured = validateValue(
        <String, Object?>{'columns': 2, 'theme': 'minimal'},
        layout,
        '/advanced/layout');
    expect(structured, isEmpty,
        reason: 'the object alternative accepts a structured layout');
    final neither = validateValue(42, layout, '/advanced/layout');
    expect(neither.map((i) => i.rule), contains('union'),
        reason: 'a value matching no alternative is the union rule');
  });

  testWidgets('the union renders as a container row, and its active '
      'object alternative exposes an editable child',
      (tester) async {
    final controller = await pumpDemo(tester);

    // The tree shows the union row; this slice renders a union as a
    // container (the `{…}` shape) and routes it to
    // structural editing, so it offers NO blind add and its own value is
    // NOT an inline scalar editor. That is the shipped behavior.
    // proposal_1 VISUAL row 2: the type chip sits behind the
    // technical-details disclosure, so open it first.
    await showTechnicalDetails(tester);
    expect(keyed('row-title:/advanced/layout'), findsOneWidget);
    expect(typeText(tester, '/advanced/layout'), 'union');
    expect(valueText(tester, '/advanced/layout'), '{…}');
    expect(keyed('row-action-add:/advanced/layout'), findsNothing,
        reason: 'a union is not a dynamic object: no blind key add');
    await tester.tap(keyed('row-value:/advanced/layout'), warnIfMissed: false);
    await tester.pump();
    expect(keyed('editor-field:/advanced/layout'), findsNothing,
        reason: 'a union row does not open a scalar editor this slice');

    // What IS editable is the active alternative's own leaf: the seed stores
    // the OBJECT alternative, so `columns` is a real int child the editor
    // renders — and a `set` of it round-trips through the service.
    expect(valueText(tester, '/advanced/layout/columns'), '3');
    await controller.stageOperation(const AisetOperation(
        kind: AisetOperationKind.set,
        path: '/advanced/layout/columns',
        valueText: '2'));
    final applied = await controller.applyPending();
    expect(applied.status, AisetApplyStatus.applied, reason: '${applied.failure}');
    await controller.reload();
    expect(controller.snapshot!.effectiveAtPointer('/advanced/layout/columns'), 2,
        reason: 'the structured union alternative is genuinely editable');
  });

  // -- 3. the open dynamic object: key_pattern governance on add --

  test('the key_pattern-governed object accepts a matching new key and '
      'refuses a key that violates the pattern', () async {
    final compiled = compileDescriptor(asset('settings_descriptor.json5'));
    final limits = compiled.nodeAt('/advanced/limits')!;
    expect(limits.keyPattern, r'^[a-z][a-z0-9_]*$',
        reason: 'the shipped governance is the lowercase-word pattern');
    expect(limits.additionalChildren!.type, 'int',
        reason: 'every governed value is an int');
    expect(keyMatchesPattern(limits.keyPattern!, 'framerate'), isTrue);
    expect(keyMatchesPattern(limits.keyPattern!, 'BadKey'), isFalse,
        reason: 'an uppercase key is outside the pattern');

    final demo = await loadDemo();
    final controller =
        AisetEditorController.fromBootstrap(demo.result.session!);
    addTearDown(controller.dispose);

    // The governed create lands: `framerate` is absent in the seed and
    // the add is the demo's "user types a new limit" path.
    await controller.stageOperation(const AisetOperation(
        kind: AisetOperationKind.add,
        path: '/advanced/limits/framerate',
        valueText: '60'));
    final applied = await controller.applyPending();
    expect(applied.status, AisetApplyStatus.applied, reason: '${applied.failure}');
    expect(controller.snapshot!.storedAt('/advanced/limits'),
        containsPair('framerate', 60),
        reason: 'the new key is in the stored object after Apply');

    // A pattern-violating key is REFUSED and nothing is written — the governance
    // is enforced by the pipeline, not merely suggested by the UI.
    controller.revert();
    await controller.stageOperation(const AisetOperation(
        kind: AisetOperationKind.add,
        path: '/advanced/limits/BadKey',
        valueText: '3'));
    final check = await controller.validatePending();
    expect(check.valid, isFalse,
        reason: 'the draft names a key the pattern rejects');
    final refused = await controller.applyPending();
    expect(refused.status, AisetApplyStatus.refused,
        reason: 'a key outside key_pattern must not commit');
    expect(refused.write?.failure?.code, AisetErrorCode.validationError,
        reason: 'the shipped pipeline reports the rejected create as an '
            'invalid batch (the authorization veto becomes an '
            '`operation` issue), not a silent accept');
    expect(controller.snapshot!.storedAt('/advanced/limits'),
        isNot(contains('BadKey')),
        reason: 'the refused write changed nothing');
  });

  testWidgets('the editor offers an add affordance on the dynamic '
      'object but none on a fixed-declared object', (tester) async {
    await pumpDemo(tester);
    expect(keyed('row-action-add:/advanced/limits'), findsOneWidget,
        reason: 'key_pattern + additional_children => the row can create a key');
    expect(keyed('row-action-add:/theme'), findsNothing,
        reason: 'theme declares a fixed child set with no '
            'additional_children, so the editor offers no create there');
  });

  // -- 4. the closed dynamic object: key_enum governance on add --

  test('the key_enum-governed object accepts a listed key and refuses an '
      'unlisted one', () async {
    final compiled = compileDescriptor(asset('settings_descriptor.json5'));
    final presets = compiled.nodeAt('/advanced/presets')!;
    expect(presets.keyEnum, containsAll(<String>['morning', 'evening']));

    final demo = await loadDemo();
    final controller =
        AisetEditorController.fromBootstrap(demo.result.session!);
    addTearDown(controller.dispose);

    // `evening` is in the enum but NOT stored, so this is the
    // "user fills a known preset slot" path.
    await controller.stageOperation(const AisetOperation(
        kind: AisetOperationKind.add,
        path: '/advanced/presets/evening',
        valueText: '"dusk"'));
    final applied = await controller.applyPending();
    expect(applied.status, AisetApplyStatus.applied, reason: '${applied.failure}');
    expect(controller.snapshot!.storedAt('/advanced/presets'),
        containsPair('evening', 'dusk'));

    // A key the closed vocabulary does not list is refused.
    controller.revert();
    await controller.stageOperation(const AisetOperation(
        kind: AisetOperationKind.add,
        path: '/advanced/presets/night',
        valueText: '"x"'));
    final refused = await controller.applyPending();
    expect(refused.status, AisetApplyStatus.refused);
    expect(refused.write?.failure?.code, AisetErrorCode.validationError);
    expect(controller.snapshot!.storedAt('/advanced/presets'),
        isNot(contains('night')));
  });

  // -- 5. the required field: chip shown, no remove offered, pipeline refuses --

  test('the required field is declared required, the controller offers no '
      'remove, and a forced remove is refused without deleting anything',
      () async {
    final compiled = compileDescriptor(asset('settings_descriptor.json5'));
    expect(compiled.nodeAt('/advanced/displayName')!.required, isTrue);

    final demo = await loadDemo();
    final controller =
        AisetEditorController.fromBootstrap(demo.result.session!);
    addTearDown(controller.dispose);
    expect(controller.canRemove('/advanced/displayName'), isFalse,
        reason: 'a required field has no remove affordance');
    // The contrast that makes the above non-vacuous: a governed dynamic
    // key the SAME descriptor holds IS removable.
    expect(controller.canRemove('/advanced/presets/morning'), isTrue);

    await controller.stageOperation(const AisetOperation(
        kind: AisetOperationKind.remove,
        path: '/advanced/displayName'));
    final refused = await controller.applyPending();
    expect(refused.status, AisetApplyStatus.refused);
    expect(refused.write?.failure?.code, AisetErrorCode.forbidden);
    expect(refused.write?.failure?.message, contains('required'));
    expect(demo.store.text, contains('Demo Machine'),
        reason: 'the refused remove left the value on disk');
  });

  testWidgets('the editor marks the required row and offers it no remove '
      'affordance', (tester) async {
    await pumpDemo(tester);
    expect(keyed('chip-required:/advanced/displayName'), findsOneWidget);
    expect(keyed('row-action-remove:/advanced/displayName'), findsNothing,
        reason: 'the row never offers a command the position does not take');
  });

  // -- 6. nullable + the six amendment-2 leaf states render DISTINCTLY --

  test('the nullable leaf stores an explicit null, distinct from absence',
      () async {
    final compiled = compileDescriptor(asset('settings_descriptor.json5'));
    expect(compiled.nodeAt(_nullPointer)!.nullable, isTrue,
        reason: 'notes is the nullable node and the seed stores null');
    final demo = await loadDemo();
    final snapshot = demo.result.session!.snapshot;
    expect(snapshot.storedAt(_nullPointer), isNull,
        reason: 'the stored tree holds an explicit null, not a gap');
    expect(snapshot.storedAt(_absentPointer), same(resolverMissing),
        reason: 'a stored null and an absent declared key are different '
            'objects (resolverMissing vs null) — the amendment-2 distinctness');
  });

  testWidgets('the six leaf states render pairwise-distinctly in the real tree',
      (tester) async {
    final controller = await pumpDemo(tester);
    controller.showAbsent = true; // the absent row needs the view hint
    await tester.pump();

    expect(valueText(tester, _nullPointer), 'explicit null');
    expect(valueText(tester, _zeroPointer), '0');
    expect(valueText(tester, _emptyPointer), '""');
    expect(valueText(tester, _falsePointer), 'false');
    expect(valueText(tester, _defaultPointer), '"home" (default)');
    expect(valueText(tester, _absentPointer), 'absent');

    final six = <String?>[
      valueText(tester, _nullPointer),
      valueText(tester, _zeroPointer),
      valueText(tester, _emptyPointer),
      valueText(tester, _falsePointer),
      valueText(tester, _defaultPointer),
      valueText(tester, _absentPointer),
    ];
    expect(six.toSet(), hasLength(6),
        reason: 'the editor never collapses two of the six states');
  });

  // -- 7. the default-applied leaf and the absent-key view --

  test('the default-applied leaf: the effective value is the default while the '
      'stored tree holds nothing here', () async {
    final compiled = compileDescriptor(asset('settings_descriptor.json5'));
    expect(compiled.nodeAt(_defaultPointer)!.hasDefault, isTrue);
    expect(compiled.nodeAt(_defaultPointer)!.defaultValue, 'home');

    final demo = await loadDemo();
    final snapshot = demo.result.session!.snapshot;
    expect(snapshot.effectiveAtPointer(_defaultPointer), 'home',
        reason: 'a read sees the materialized default');
    expect(snapshot.storedAt(_defaultPointer), same(resolverMissing),
        reason: '...but the stored tree does not carry the key');
    expect(snapshot.provenance[_defaultPointer]?.kind, ProvenanceKind.defaultValue,
        reason: 'the value is attributed to the descriptor default');
  });

  testWidgets('the declared-but-absent row appears only with showAbsent, and is '
      'creatable through the pipeline', (tester) async {
    final controller = await pumpDemo(tester);
    expect(controller.showAbsent, isFalse);
    expect(keyed('row-value:$_absentPointer'), findsNothing,
        reason: 'the absent key is hidden while showAbsent is off');

    controller.showAbsent = true;
    await tester.pump();
    expect(keyed('row-value:$_absentPointer'), findsOneWidget);
    expect(valueText(tester, _absentPointer), 'absent');
    // The closed dynamic-key set is enumerable, so its unstored `evening` slot is
    // an absent row too; the OPEN pattern object is not enumerable and adds
    // nothing.
    expect(keyed('row-value:/advanced/presets/evening'), findsOneWidget);

    // The absent row's create is the amendment-15 add at its own pointer; the
    // pipeline accepts it because `telemetryId` is a declared child.
    await controller.stageOperation(const AisetOperation(
        kind: AisetOperationKind.add,
        path: _absentPointer,
        valueText: '"t-1"'));
    final applied = await controller.applyPending();
    expect(applied.status, AisetApplyStatus.applied, reason: '${applied.failure}');
    await controller.reload();
    expect(controller.snapshot!.storedAt(_absentPointer), 't-1');
  });
}
