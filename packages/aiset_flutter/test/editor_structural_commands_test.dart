import 'package:aiset_core/aiset_core.dart';
import 'package:aiset_flutter/aiset_flutter.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_utils/l10n_goldens.dart';

// The slice-3c surface of the default editor: the draft/apply
// toolbar (enabled states + the dirty chip), the pending-draft
// panel (kind + path + draft text in batch order, per-row remove,
// clear-all), the structural affordances (add / remove /
// rename / move, the core `/list/-` append marker, the
// create-then-fill batch), the revision-conflict banner (Reload
// adopts and keeps the draft; dismissal is per conflict identity),
// the Revert semantics, the affordance gating, and HUI-09 end to
// end: every button calls a CONTROLLER command and the SERVICE
// stays the authority regardless of what a render hint allowed.
//
// The widget tests follow the 3b conventions: a memory-backed REAL
// service + bootstrap, the editor pumped BARE (no MaterialApp), the
// chrome strings asserted against the retired-interim golden
// constants (`test_utils/l10n_goldens.dart`) rather than retyped.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // -- fixtures ------------------------------------------------------------

  /// The structural-scenario descriptor: the indicator trio
  /// (`const` / `read_only` / `required`), a three-item string array
  /// (the move bounds observable), a dynamic-keyed object
  /// (`profiles`, `key_pattern ^p.*`), an ABSENT dynamic-keyed
  /// object (`boxes`) for the create-then-fill batch, a SECRET
  /// dynamic-keyed object (`vault`), a present secret
  /// (`api.token`), an absent declared secret (`net.pass`), absent
  /// read-only / const leaves, and `/ui/volume` with
  /// `minimum: 0, maximum: 10` so an over-range commit is a real
  /// service refusal.
  const String kStructuralDescriptor = '''
{
  descriptor_version: "1.0",
  project: "flutter-s3c",
  config_version: "1",
  root: {
    type: "object",
    children: {
      ui: { type: "object", title: "Interface", children: {
        volume: { type: "int", default: 5, minimum: 0, maximum: 10 },
        voice: { type: "string", nullable: true },
      } },
      api: { type: "object", title: "Connection", children: {
        token: { type: "string", secret: true },
        host: { type: "string" },
      } },
      pinned: { type: "string", const: "fixed", title: "Pinned" },
      locked: { type: "string", read_only: true, title: "Locked" },
      must: { type: "int", required: true, title: "Must" },
      tags: { type: "array", title: "Tags", children: { type: "string" } },
      profiles: { type: "object", key_pattern: "^p.*", additional_children: { type: "int" } },
      boxes: { type: "object", key_pattern: "^b.*", additional_children: { type: "int" } },
      vault: { type: "object", secret: true, key_pattern: "^v.*", additional_children: { type: "int" } },
      net: { type: "object", title: "Network", children: {
        host: { type: "string" },
        pass: { type: "string", secret: true },
      } },
      lockedMissing: { type: "string", read_only: true, title: "Locked missing" },
      constMissing: { type: "string", const: "fixed", title: "Const missing" },
      extra: { type: "string", title: "Extra" },
    },
  }
}
''';

  /// The document for [kStructuralDescriptor]: the array has
  /// THREE items so the bounded move pair is observable, `boxes`
  /// and `extra`/`lockedMissing`/`constMissing`/`net.pass`
  /// are absent, `vault` holds one dynamic secret key.
  const String kStructuralDocument = '''
{
  ui: { volume: 0, voice: null },
  api: { token: "VkkTopSecret9", host: "" },
  pinned: "fixed",
  locked: "as-shipped",
  must: 1,
  tags: ["alpha", "beta", "gamma"],
  profiles: { p1: 2 },
  vault: { v1: 7 },
  net: { host: "example" },
}
''';

  /// The secret value of [kStructuralDocument]; the hidden
  /// scenarios assert it never renders.
  const String kStructuralSecret = 'VkkTopSecret9';

  /// The controller over a FRESH memory store seeded with
  /// [kStructuralDocument], exactly the shape of the 3b
  /// `test_utils/render_fixtures.dart` helper. The caller's [store]
  /// is kept so a scenario can read or externally rewrite bytes.
  Future<AisetEditorController> openController({
    Principal? principal,
    AisetMemoryStorage? store,
  }) async {
    final storage = store ?? AisetMemoryStorage(initialText: kStructuralDocument);
    final result = await AisetBootstrap(
      source: AisetBootstrapSourceMemory(storage),
      documentId: 'cfg',
      principal: principal ?? Principal.demo(),
      descriptorSource: kStructuralDescriptor,
    ).run();
    final session = result.session;
    if (session == null) {
      throw StateError(
          'bootstrap failed: ${result.outcome.label} ${result.failure?.code ?? ''}');
    }
    return AisetEditorController.fromBootstrap(session);
  }

  // -- helpers ---------------------------------------------------------------

  /// The editor over a scenario store, pumped BARE; the surface is
  /// grown so every row of this tree is on-stage for taps.
  Future<AisetEditorController> pumpEditor(
    WidgetTester tester, {
    Principal? principal,
    AisetMemoryStorage? store,
    bool showAbsent = false,
  }) async {
    tester.view.physicalSize = const Size(1200, 8000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final controller = await openController(principal: principal, store: store);
    if (showAbsent) controller.showAbsent = true;
    await tester.pumpWidget(AisetEditor(controller: controller));
    await tester.pump();
    return controller;
  }

  /// A settled editor: the toolbar commands run async through the
  /// service; repeated pumps drain the microtasks and advance the
  /// cursor-blink timer without a full `pumpAndSettle` (a
  /// focused field would blink past any settle timeout).
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
    }
  }

  Finder key(String name) =>
      find.byKey(ValueKey<String>(name), skipOffstage: false);
  Finder rowValue(String path) => key('row-value:$path');
  Finder affordance(String keyName) => key(keyName);
  Finder draftRow(int index) => key('draft-row:$index');

  String valueText(WidgetTester tester, String path) =>
      tester.widget<Text>(rowValue(path)).data!;
  String draftRowText(WidgetTester tester, int index) =>
      tester.widget<Text>(draftRow(index)).data!;
  String statusText(WidgetTester tester) =>
      tester.widget<Text>(key('toolbar-status')).data!;

  /// The enabled state of a `_FlatButton` / `_ChipBox` control
  /// as the semantics tree publishes it. Returns `null` when
  /// [keyName] addresses a `_TapArea` (its key sits on a
  /// KeyedSubtree inside an always-enabled Semantics wrapper).
  bool? semanticsEnabled(WidgetTester tester, String keyName) {
    final widget = tester.widget(affordance(keyName));
    if (widget is! Semantics) return null;
    expect(widget.properties.button, isTrue, reason: '$keyName is a control');
    return widget.properties.enabled;
  }

  /// Whether the absent-row add affordance renders in its
  /// ENABLED form (the `_TapArea` + `row-add-label:` chip) rather
  /// than the disabled placeholder chip.
  bool addOfferIsEnabled(WidgetTester tester, String path) =>
      affordance('row-action-add:$path').evaluate().isNotEmpty ||
      affordance('row-add-label:$path').evaluate().isNotEmpty;

  Future<void> tap(WidgetTester tester, String keyName) async {
    await tester.tap(affordance(keyName), warnIfMissed: false);
    await settle(tester);
  }

  // `proposal_ui_update1.md` §6/§7 + round ui-r2b: the
  // `toolbar-document` overflow this helper pressed is retired. Reload is
  // a PRIMARY control of the command run (§6/R4 — Reload and
  // Discard are different operations), so reaching it is one press and
  // no menu at all. The helper is kept as the single place
  // that states this, and it asserts the retirement so
  // a regression that brought the overflow back cannot pass.
  Future<void> tapDocumentTool(WidgetTester tester, String keyName) async {
    expect(key('toolbar-document'), findsNothing,
        reason: 'the inline document-tools overflow is retired (§7)');
    expect(key('toolbar-reload'), findsOneWidget,
        reason: 'Reload is a visible primary control, not a menu entry');
    await tap(tester, keyName);
  }

  Future<void> typeInto(WidgetTester tester, String fieldKey, String text) async {
    await tester.enterText(key(fieldKey), text);
    await settle(tester);
  }

  /// Opens the inline add form of a container row and commits
  /// [keyText]/[value] through it (the array form asks no key).
  ///
  /// Each field is TAPPED before it is typed into — what a user does, and
  /// the shape the 3c suite pins. Historical note: an earlier
  /// revision gave the Key and Value [EditableText]s the SAME
  /// [FocusNode] (finding S3C-FOCUS-01 / T-77), which made bare
  /// `enterText` cross-deliver text between the two fields. That
  /// was fixed (each field now owns a distinct FocusNode,
  /// pinned by `editor_structural_form_a11y_test.dart`); the tap
  /// remains, but it is now belt-and-braces rather than load-bearing.
  Future<void> submitAddForm(
    WidgetTester tester,
    String path, {
    String keyText = '',
    String value = '',
  }) async {
    await tap(tester, 'row-action-add:$path');
    if (keyText.isNotEmpty) {
      await tap(tester, 'form-key:$path');
      await typeInto(tester, 'form-key:$path', keyText);
    }
    if (value.isNotEmpty) {
      await tap(tester, 'form-value:$path');
      await typeInto(tester, 'form-value:$path', value);
    }
    await tap(tester, 'form-commit:$path');
  }

  /// The stored list at [path] from the
  /// controller's current snapshot.
  List<String> storedList(AisetEditorController controller, String path) =>
      (controller.snapshot!.storedAt(path) as List).cast<String>();

  final noWrite = Principal.demo().withoutPermissions([AisetPermission.write]);
  final noValidate =
      Principal.demo().withoutPermissions([AisetPermission.validate]);
  final noSecretView = Principal.demo().withoutPermissions([
    AisetPermission.readSecret,
    AisetPermission.editSecret,
  ]);

  // -- 1. the toolbar ----------------------------------------------------------

  group('toolbar enabled states', () {
    testWidgets('a clean document renders Validate enabled, '
        'Apply/Discard disabled and no dirty chip (Reload '
        'lives in the document-tools overflow since VISUAL row 1)',
        (tester) async {
      final controller = await pumpEditor(tester);
      expect(affordance('toolbar-validate'), findsOneWidget);
      expect(affordance('toolbar-apply'), findsOneWidget);
      expect(affordance('toolbar-revert'), findsOneWidget);
      expect(controller.canValidate, isTrue);
      expect(controller.canWrite, isTrue);
      expect(controller.isDirty, isFalse);
      expect(semanticsEnabled(tester, 'toolbar-validate'), isTrue);
      expect(semanticsEnabled(tester, 'toolbar-apply'), isFalse,
          reason: 'Apply needs a non-empty draft');
      expect(semanticsEnabled(tester, 'toolbar-revert'), isFalse,
          reason: 'Discard needs a non-empty draft');
      // §6/R4: Reload left the retired document-tools
      // overflow and is a PRIMARY control of the run, so its enabled
      // state is read directly — no overflow to open.
      expect(affordance('toolbar-reload'), findsOneWidget,
          reason: 'Reload is a visible primary button (§7\'s row)');
      expect(semanticsEnabled(tester, 'toolbar-reload'), isTrue,
          reason: 'Reload is a read command: always enabled');
      expect(find.text(AisetEditorStrings.toolbarDirty), findsNothing);
      expect(affordance('draft-panel'), findsNothing);
    });

    testWidgets('a staged draft enables Apply/Revert and shows the dirty '
        'chip; the conjunctions honor canWrite/canValidate', (tester) async {
      final controller = await pumpEditor(tester);
      await controller.stageOperation(const AisetOperation(
          kind: AisetOperationKind.set, path: '/ui/volume', valueText: '4'));
      await settle(tester);

      expect(semanticsEnabled(tester, 'toolbar-apply'), isTrue);
      expect(semanticsEnabled(tester, 'toolbar-revert'), isTrue);
      expect(affordance('toolbar-dirty'), findsOneWidget);

      // Without `write` a draft may exist (staging is
      // local) but Apply stays a disabled hint.
      final readOnly = await pumpEditor(tester, principal: noWrite);
      await readOnly.stageOperation(const AisetOperation(
          kind: AisetOperationKind.set, path: '/ui/volume', valueText: '4'));
      await settle(tester);
      expect(readOnly.canWrite, isFalse);
      expect(semanticsEnabled(tester, 'toolbar-validate'), isTrue,
          reason: 'this principal still holds validate');
      expect(semanticsEnabled(tester, 'toolbar-apply'), isFalse);
      expect(semanticsEnabled(tester, 'toolbar-revert'), isTrue,
          reason: 'dropping a local draft needs no write permission');

      // Without `validate` the Validate button is disabled;
      // Apply is gated by canWrite + dirty, not by validate.
      final noValidator = await pumpEditor(tester, principal: noValidate);
      await noValidator.stageOperation(const AisetOperation(
          kind: AisetOperationKind.set, path: '/ui/volume', valueText: '4'));
      await settle(tester);
      expect(semanticsEnabled(tester, 'toolbar-validate'), isFalse);
      expect(semanticsEnabled(tester, 'toolbar-apply'), isTrue);
    });

    testWidgets('tapping Apply commits the whole draft through the '
        'service; the status line reports the outcome class', (tester) async {
      final store = AisetMemoryStorage(initialText: kStructuralDocument);
      final controller = await pumpEditor(tester, store: store);
      await controller.stageOperation(const AisetOperation(
          kind: AisetOperationKind.set, path: '/ui/volume', valueText: '4'));
      await settle(tester);

      await tap(tester, 'toolbar-apply');
      expect(statusText(tester), AisetEditorStrings.statusApplied);
      expect(controller.isDirty, isFalse);
      expect(store.text, contains('volume: 4'), reason: 'the batch committed');
      expect(valueText(tester, '/ui/volume'), '4', reason: 'the tree refreshed');
      expect(affordance('draft-panel'), findsNothing,
          reason: 'the draft panel rides the dirty flag');
      expect(semanticsEnabled(tester, 'toolbar-apply'), isFalse);
    });
  });

  // -- 2. the pending-draft panel -----------------------------------------------

  group('draft panel', () {
    testWidgets('a staged row shows kind + path + draft text; the row '
        'remove drops exactly that operation; Clear all empties the '
        'draft', (tester) async {
      final controller = await pumpEditor(tester);
      await controller.stageOperations(const [
        AisetOperation(kind: AisetOperationKind.set, path: '/ui/volume', valueText: '4'),
        AisetOperation(kind: AisetOperationKind.remove, path: '/profiles/p1'),
      ]);
      await settle(tester);

      expect(draftRowText(tester, 0),
          '0. ${AisetEditorStrings.opSet} /ui/volume = 4');
      expect(draftRowText(tester, 1),
          '1. ${AisetEditorStrings.opRemove} /profiles/p1',
          reason: 'the panel renders the list the service will receive, in BATCH ORDER');
      expect(find.textContaining('${AisetEditorStrings.draftTitle} (2)'), findsOneWidget);

      // The per-row remove addresses the position of THIS list.
      await tap(tester, 'draft-remove:0');
      expect(controller.pendingOperations.single.path, '/profiles/p1');
      expect(draftRowText(tester, 0),
          '0. ${AisetEditorStrings.opRemove} /profiles/p1',
          reason: 'the list reindexes after the removal');

      expect(affordance('draft-clear'), findsOneWidget);
      await tap(tester, 'draft-clear');
      expect(controller.isDirty, isFalse);
      expect(affordance('draft-panel'), findsNothing);
      expect(semanticsEnabled(tester, 'toolbar-apply'), isFalse);
    });

    testWidgets('the toggle collapses the row list but keeps the title; '
        'the second tap expands it back — the draft stands throughout',
        (tester) async {
      final controller = await pumpEditor(tester);
      await controller.stageOperation(const AisetOperation(
          kind: AisetOperationKind.set, path: '/ui/volume', valueText: '4'));
      await settle(tester);
      expect(draftRow(0), findsOneWidget);

      await tap(tester, 'draft-toggle');
      expect(draftRow(0), findsNothing, reason: 'collapsed: only the header stays');
      expect(affordance('draft-title'), findsOneWidget);

      await tap(tester, 'draft-toggle');
      expect(draftRow(0), findsOneWidget);
      expect(controller.pendingOperations.length, 1,
          reason: 'collapsing is presentation only');
    });
  });

  // -- 3. the structural commands through the UI -----------------------------------

  group('structural commands', () {
    testWidgets('add a dynamic-key member: the form stages the add, the '
        'draft panel shows it BEFORE any write, Apply persists it '
        'and the reload shows the value', (tester) async {
      final store = AisetMemoryStorage(initialText: kStructuralDocument);
      final controller = await pumpEditor(tester, store: store);

      await submitAddForm(tester, '/profiles', keyText: 'p2', value: '3');

      final op = controller.pendingOperations.single;
      expect(op.kind, AisetOperationKind.add);
      expect(op.path, '/profiles/p2');
      expect(op.valueText, '3');
      expect(draftRowText(tester, 0),
          '0. ${AisetEditorStrings.opAdd} /profiles/p2 = 3');
      expect(store.text, kStructuralDocument, reason: 'staging wrote nothing');
      // A create of a key that does not exist yet badges NO row: the
      // badge addresses the operation's own pointer, which has no
      // row until the batch lands (`bindings.dart` says so out loud),
      // so the draft-panel row above is the visible evidence.
      expect(affordance('chip-pending:/profiles'), findsNothing,
          reason: 'only the `/list/-` append form badges its container row');
      expect(find.byKey(const ValueKey<String>('node-row:/profiles/p2')), findsNothing,
          reason: 'the new member is NOT in the tree before Apply');


      await tap(tester, 'toolbar-apply');
      expect(statusText(tester), AisetEditorStrings.statusApplied);
      expect(store.text, contains('p2: 3'), reason: 'persisted through the batch apply');
      await controller.reload();
      await settle(tester);
      expect(controller.snapshot!.storedAt('/profiles/p2'), 3);
      expect(valueText(tester, '/profiles/p2'), '3', reason: 'the reload shows the value');
    });

    testWidgets('array append stages the core `/list/-` marker and the '
        'applied order puts the new item last', (tester) async {
      final store = AisetMemoryStorage(initialText: kStructuralDocument);
      final controller = await pumpEditor(tester, store: store);

      // The array form asks no key: the append token is the marker.
      await submitAddForm(tester, '/tags', value: 'delta');

      final op = controller.pendingOperations.single;
      expect(op.kind, AisetOperationKind.add);
      expect(op.path, '/tags/-', reason: 'the append marker, exactly as the core documents it');
      expect(op.valueText, '"delta"', reason: 'a string item submits JSON5-quoted text');
      expect(draftRowText(tester, 0), '0. ${AisetEditorStrings.opAdd} /tags/- = "delta"');
      expect(affordance('chip-pending:/tags'), findsOneWidget,
          reason: 'an append badges its CONTAINER row');

      await tap(tester, 'toolbar-apply');
      expect(store.text, contains('"delta"'));
      expect(storedList(controller, '/tags'), ['alpha', 'beta', 'gamma', 'delta'],
          reason: 'the marker appends AFTER the existing items');
      expect(valueText(tester, '/tags/3'), '"delta"');
    });

    testWidgets('remove: the row affordance stages it, Apply commits, '
        'the key is gone after the reload', (tester) async {
      final store = AisetMemoryStorage(initialText: kStructuralDocument);
      final controller = await pumpEditor(tester, store: store);

      await tap(tester, 'row-action-remove:/profiles/p1');
      expect(controller.pendingOperations.single.kind, AisetOperationKind.remove);
      expect(draftRowText(tester, 0), '0. ${AisetEditorStrings.opRemove} /profiles/p1');
      expect(affordance('chip-pending:/profiles/p1'), findsOneWidget);
      expect(store.text, contains('p1: 2'), reason: 'staging wrote nothing');

      await tap(tester, 'toolbar-apply');
      expect(statusText(tester), AisetEditorStrings.statusApplied);
      await controller.reload();
      await settle(tester);
      expect(store.text, isNot(contains('p1')), reason: 'the key left the source');
      expect(isMissing(controller.snapshot!.storedAt('/profiles/p1')), isTrue);
      expect(rowValue('/profiles/p1'), findsNothing, reason: 'the row is gone after reload');
    });

    testWidgets('rename: the inline form stages it; Apply removes the old '
        'key and keeps the value under the new one', (tester) async {
      final store = AisetMemoryStorage(initialText: kStructuralDocument);
      final controller = await pumpEditor(tester, store: store);

      await tap(tester, 'row-action-rename:/profiles/p1');
      expect(key('form-key:/profiles/p1'), findsOneWidget,
          reason: 'the rename form asks the new key only');
      await typeInto(tester, 'form-key:/profiles/p1', 'p9');
      await tap(tester, 'form-commit:/profiles/p1');

      final op = controller.pendingOperations.single;
      expect(op.kind, AisetOperationKind.rename);
      expect(op.path, '/profiles/p1');
      expect(op.to, 'p9');
      expect(draftRowText(tester, 0),
          '0. ${AisetEditorStrings.opRename} /profiles/p1 \u2192 p9');

      await tap(tester, 'toolbar-apply');
      expect(store.text, contains('p9: 2'));
      expect(store.text, isNot(contains('p1')), reason: 'the OLD key is gone');
      await controller.reload();
      await settle(tester);
      expect(controller.snapshot!.storedAt('/profiles/p9'), 2);
      expect(isMissing(controller.snapshot!.storedAt('/profiles/p1')), isTrue);
      expect(valueText(tester, '/profiles/p9'), '2', reason: 'the value survived the rename');
    });

    testWidgets('move up/down stage core `move` operations and one Apply '
        'reorders the stored array both ways', (tester) async {
      final store = AisetMemoryStorage(initialText: kStructuralDocument);
      final controller = await pumpEditor(tester, store: store);

      // The middle item one slot up.
      await tap(tester, 'row-action-up:/tags/1');
      final up = controller.pendingOperations.single;
      expect(up.kind, AisetOperationKind.move);
      expect(up.from, '/tags/1');
      expect(up.path, '/tags/0',
          reason: 'the move vocabulary: from = the source item, path = the TARGET INDEX');
      expect(draftRowText(tester, 0),
          '0. ${AisetEditorStrings.opMove} /tags/1 \u2192 /tags/0');
      expect(affordance('chip-pending:/tags/1'), findsOneWidget,
          reason: 'a move badges its SOURCE row');

      await tap(tester, 'toolbar-apply');
      expect(storedList(controller, '/tags'), ['beta', 'alpha', 'gamma']);
      expect(valueText(tester, '/tags/0'), '"beta"');

      // The middle item one slot down.
      await tap(tester, 'row-action-down:/tags/1');
      expect(controller.pendingOperations.single.path, '/tags/2');
      await tap(tester, 'toolbar-apply');
      expect(storedList(controller, '/tags'), ['beta', 'gamma', 'alpha']);
      expect(store.text, contains('["beta", "gamma", "alpha"]'),
          reason: 'the reorder reached the stored bytes');
    });

    testWidgets('create-then-fill is ATOMIC: the empty-buffer create plus '
        'the child fill land together in ONE Apply', (tester) async {
      final store = AisetMemoryStorage(initialText: kStructuralDocument);
      final controller = await pumpEditor(tester, store: store, showAbsent: true);

      // Half one through the real UI: the absent `boxes` row's add
      // form with an EMPTY value buffer creates the container literal.
      await tap(tester, 'row-action-add:/boxes');
      await tap(tester, 'form-commit:/boxes');
      expect(controller.pendingOperations.single.valueText, '{}',
          reason: 'the empty-buffer create stages the container literal');

      // Half two: the just-staged container has no row to tap yet
      // (the snapshot still misses it), so the batch continues
      // through the public controller — the amendment-18 seam.
      await controller.stageOperations(const [
        AisetOperation(kind: AisetOperationKind.add, path: '/boxes/b1', valueText: '4'),
      ]);
      await settle(tester);
      expect(draftRowText(tester, 0), '0. ${AisetEditorStrings.opAdd} /boxes = {}');
      expect(draftRowText(tester, 1), '1. ${AisetEditorStrings.opAdd} /boxes/b1 = 4',
          reason: 'the panel shows the batch create-then-fill order');
      expect(store.text, kStructuralDocument, reason: 'nothing written before Apply');

      await tap(tester, 'toolbar-apply');
      expect(statusText(tester), AisetEditorStrings.statusApplied);
      expect(controller.isDirty, isFalse);
      expect(store.text, contains('boxes'), reason: 'the container landed');
      expect(controller.snapshot!.storedAt('/boxes/b1'), 4,
          reason: 'the fill landed in the SAME batch');
      expect(valueText(tester, '/boxes/b1'), '4');
    });

    testWidgets('create-then-fill atomicity under failure: an invalid second '
        'operation makes ONE Apply refuse BOTH — nothing lands', (tester) async {
      final store = AisetMemoryStorage(initialText: kStructuralDocument);
      final controller = await pumpEditor(tester, store: store, showAbsent: true);
      final before = store.text;

      await controller.stageOperations(const [
        AisetOperation(kind: AisetOperationKind.add, path: '/boxes', valueText: '{}'),
        AisetOperation(kind: AisetOperationKind.add, path: '/boxes/b1', valueText: '"oops"'),
      ]);
      await settle(tester);
      expect(controller.pendingOperations.length, 2);

      await tap(tester, 'toolbar-apply');
      expect(statusText(tester),
          '${AisetEditorStrings.statusRefused} (${AisetErrorCode.validationError})',
          reason: 'the status reports the service refusal CLASS and stable code');
      expect(store.text, before, reason: 'NOTHING landed — the batch is one write or none');
      expect(controller.stagedOperations.length, 2, reason: 'the draft survives the refusal');

      await tapDocumentTool(tester, 'toolbar-reload');
      expect(isMissing(controller.snapshot!.storedAt('/boxes')), isTrue,
          reason: 'the reload shows the original state: no container was created');
    });
  });

  // -- 4. the revision-conflict banner -------------------------------------------

  group('conflict banner', () {
    /// Stages a draft, bumps the storage behind the editor's back, and
    /// fires Apply through the toolbar; answers the editor
    /// revision the draft was prepared against.
    Future<String> driveConflict(WidgetTester tester,
        AisetEditorController controller, AisetMemoryStorage store, String voice) async {
      final editorRevision = controller.snapshot!.sourceRevision;
      await controller.stageOperation(const AisetOperation(
          kind: AisetOperationKind.set, path: '/ui/volume', valueText: '4'));
      await settle(tester);
      store.writeExternally(kStructuralDocument.replaceFirst('voice: null', 'voice: "$voice"'));
      await tap(tester, 'toolbar-apply');
      return editorRevision;
    }

    testWidgets('Apply over an externally-bumped revision shows the banner '
        'with BOTH revisions; Reload adopts the source and clears the banner, '
        'keeping the draft for the user\u2019s own re-Apply', (tester) async {
      final store = AisetMemoryStorage(initialText: kStructuralDocument);
      final controller = await pumpEditor(tester, store: store);
      final editorRevision = await driveConflict(tester, controller, store, 'finn');

      expect(controller.conflict, isNotNull, reason: 'applyPending set the conflict state');
      expect(affordance('conflict-title'), findsOneWidget);
      expect(find.text(AisetEditorStrings.conflictTitle), findsOneWidget);
      final revisions = tester.widget<Text>(key('conflict-revisions')).data!;
      expect(revisions, contains('${AisetEditorStrings.conflictStoredLabel}: '));
      expect(
          revisions,
          contains('${AisetEditorStrings.conflictEditorLabel}: $editorRevision'),
          reason: 'the editor side is the revision the draft was prepared against');
      final storedToken =
          RegExp('${AisetEditorStrings.conflictStoredLabel}: (\\S+)').firstMatch(revisions)!.group(1)!;
      expect(storedToken, isNotEmpty);
      expect(storedToken, isNot(editorRevision),
          reason: 'the banner renders the stored-vs-editor pair as two DIFFERENT revisions');
      expect(statusText(tester),
          '${AisetEditorStrings.statusConflict} (${AisetErrorCode.revisionConflict})',
          reason: 'the status line carries the outcome class AND the stable code');

      expect(store.text, isNot(contains('volume: 4')), reason: 'the stale apply wrote nothing');
      expect(controller.stagedOperations.length, 1, reason: 'the draft survived the conflict');

      // Adopt: Reload through the banner.
      await tap(tester, 'conflict-adopt');
      expect(controller.conflict, isNull);
      expect(affordance('conflict-title'), findsNothing, reason: 'the banner is gone');
      expect(controller.snapshot!.storedAt('/ui/voice'), 'finn',
          reason: 'the external edit was adopted');
      expect(controller.stagedOperations.length, 1,
          reason: 'amendment 8: a reread never drops the user\u2019s work');
      expect(affordance('draft-panel'), findsOneWidget);
      expect(store.text, isNot(contains('volume: 4')),
          reason: 'adopting applied nothing by itself — no automatic retry');

      // The kept draft now applies against the fresh revision.
      await tap(tester, 'toolbar-apply');
      expect(statusText(tester), AisetEditorStrings.statusApplied);
      expect(store.text, contains('volume: 4'));
      expect(store.text, contains('"finn"'), reason: 'both edits stand, sequentially');
      expect(affordance('conflict-title'), findsNothing);
    });

    testWidgets('Keep draft dismisses THAT conflict only: the draft stays, '
        'the banner stays gone while the conflict keeps the SAME revision '
        'pair, and a NEW conflict after adopting re-surfaces it',
        (tester) async {
      final store = AisetMemoryStorage(initialText: kStructuralDocument);
      final controller = await pumpEditor(tester, store: store);
      await driveConflict(tester, controller, store, 'finn');
      expect(affordance('conflict-title'), findsOneWidget);

      await tap(tester, 'conflict-keep');
      expect(affordance('conflict-title'), findsNothing, reason: 'the notice is dismissed');
      expect(controller.conflict, isNotNull, reason: 'dismissal is presentation only');
      expect(controller.stagedOperations.length, 1, reason: 'the draft survives');
      expect(affordance('toolbar-dirty'), findsOneWidget);

      // The SAME conflict: the draft still sits on the old
      // editor revision, so re-Applying re-reports the same
      // (editor|stored) pair — the remembered dismissal keeps
      // the banner hidden, and NOTHING auto-retries.
      store.writeExternally(kStructuralDocument.replaceFirst('voice: null', 'voice: "zoe"'));
      await tap(tester, 'toolbar-apply');
      expect(controller.conflict, isNotNull);
      expect(affordance('conflict-title'), findsNothing,
          reason: 'the same conflict identity stays dismissed');

      // Adopt the fresh source. The banner is dismissed, so
      // the toolbar's own Reload is the reachable exit; it clears
      // both the conflict state and the remembered dismissal.
      await tapDocumentTool(tester, 'toolbar-reload');
      expect(controller.conflict, isNull);
      expect(affordance('conflict-title'), findsNothing);

      // A NEW conflict (a different revision pair now that
      // the editor sits on the adopted revision) re-surfaces it.
      store.writeExternally(kStructuralDocument.replaceFirst('voice: null', 'voice: "ivan"'));
      await tap(tester, 'toolbar-apply');
      expect(controller.conflict, isNotNull);
      expect(affordance('conflict-title'), findsOneWidget,
          reason: 'the dismissal was remembered per conflict identity, not forever');
    });

    testWidgets('the SAME banner rides the OTHER conflict path: '
        'an external writer through the service (not a raw byte swap) makes '
        'the editor\'s Apply refuse on the pre-pipeline revision check, and '
        'the banner still names both revisions', (tester) async {
      final store = AisetMemoryStorage(initialText: kStructuralDocument);
      final controller = await pumpEditor(tester, store: store);
      final editorRevision = controller.snapshot!.sourceRevision;
      await controller.stageOperation(const AisetOperation(
          kind: AisetOperationKind.set, path: '/ui/volume', valueText: '4'));
      await settle(tester);

      // The external commit: ANOTHER principal's
      // applyOperations through the same service. This bump is
      // visible to the editor's next Apply at the service's revision
      // PRECHECK, the `current=…` detail shape (the raw
      // `writeExternally` scenario above exercises the commit-time
      // recheck and its `stored=…` shape).
      final externalWriter = Principal.demo(id: 'external-writer');
      final external = await controller.service.applyOperations(
        controller.documentId,
        const [
          AisetOperation(kind: AisetOperationKind.set, path: '/ui/voice', valueText: '"finn"'),
        ],
        expected: controller.snapshot!.revisionPair,
        principal: externalWriter,
      );
      expect(external.stored, isTrue, reason: 'the external write itself landed');

      await tap(tester, 'toolbar-apply');
      expect(controller.conflict, isNotNull);
      expect(affordance('conflict-title'), findsOneWidget);
      final revisions = tester.widget<Text>(key('conflict-revisions')).data!;
      expect(revisions, contains('${AisetEditorStrings.conflictEditorLabel}: $editorRevision'));
      final storedToken =
          RegExp('${AisetEditorStrings.conflictStoredLabel}: (\\S+)').firstMatch(revisions)!.group(1)!;
      expect(storedToken, isNot(editorRevision),
          reason: 'the banner reports the revision the SOURCE now holds');
      expect(store.text, isNot(contains('volume: 4')), reason: 'the stale Apply wrote nothing');
      expect(controller.stagedOperations.length, 1, reason: 'the draft survives');

      // Adopting now sees the EXTERNAL value through the
      // same reload path.
      await tap(tester, 'conflict-adopt');
      expect(controller.conflict, isNull);
      expect(controller.snapshot!.storedAt('/ui/voice'), 'finn');
      expect(controller.stagedOperations.length, 1,
          reason: 'amendment 8: the reread keeps the draft for the user\'s own re-Apply');
    });
  });

  // -- 5. Revert and the affordance gating -----------------------------------------

  group('revert and gating', () {
    testWidgets('Revert clears the staged list, the dirty chip and the panel; '
        'the conflict NOTICE is document state and survives a '
        'revert until Reload or dismiss — asserted as implemented',
        (tester) async {
      final store = AisetMemoryStorage(initialText: kStructuralDocument);
      final controller = await pumpEditor(tester, store: store);
      await controller.stageOperation(const AisetOperation(
          kind: AisetOperationKind.set, path: '/ui/volume', valueText: '4'));
      await settle(tester);
      store.writeExternally(kStructuralDocument.replaceFirst('voice: null', 'voice: "finn"'));
      await tap(tester, 'toolbar-apply');
      expect(affordance('conflict-title'), findsOneWidget);

      await tap(tester, 'toolbar-revert');
      expect(controller.stagedOperations, isEmpty, reason: 'the staged list is cleared');
      expect(controller.isDirty, isFalse);
      expect(affordance('draft-panel'), findsNothing);
      expect(affordance('toolbar-dirty'), findsNothing);
      expect(semanticsEnabled(tester, 'toolbar-apply'), isFalse);
      // The implemented semantics: the banner keys on
      // the controller's CONFLICT state, which Revert does not touch —
      // the stale-source situation is a DOCUMENT fact, and the honest
      // exit is Reload (or an explicit dismissal), not
      // silently forgetting it because the draft went away.
      expect(affordance('conflict-title'), findsOneWidget);
      expect(controller.conflict, isNotNull);

      // The notice's own exit paths still work after a revert.
      await tap(tester, 'conflict-adopt');
      expect(affordance('conflict-title'), findsNothing);
      expect(controller.conflict, isNull);
      expect(controller.snapshot!.storedAt('/ui/voice'), 'finn');
    });

    testWidgets('read_only / const / required rows offer no '
        'remove/rename/move; the dynamic key offers remove+rename but '
        'never move; the move pair is bounded at the array ends',
        (tester) async {
      await pumpEditor(tester);

      for (final path in ['/locked', '/pinned', '/must']) {
        expect(affordance('row-action-remove:$path'), findsNothing, reason: path);
        expect(affordance('row-action-rename:$path'), findsNothing, reason: path);
        expect(affordance('row-action-up:$path'), findsNothing, reason: path);
        expect(affordance('row-action-down:$path'), findsNothing, reason: path);
      }
      // Positive control: the dynamic key really is offered.
      expect(affordance('row-action-remove:/profiles/p1'), findsOneWidget);
      expect(affordance('row-action-rename:/profiles/p1'), findsOneWidget);
      expect(affordance('row-action-up:/profiles/p1'), findsNothing,
          reason: 'only array items move');
      // The array's move pair is bounded: no up on the
      // first item, no down on the last.
      expect(affordance('row-action-up:/tags/0'), findsNothing);
      expect(affordance('row-action-down:/tags/0'), findsOneWidget);
      expect(affordance('row-action-up:/tags/1'), findsOneWidget);
      expect(affordance('row-action-down:/tags/1'), findsOneWidget);
      expect(affordance('row-action-up:/tags/2'), findsOneWidget);
      expect(affordance('row-action-down:/tags/2'), findsNothing);
      // Add is offered only where the container takes entries.
      expect(affordance('row-action-add:/tags'), findsOneWidget);
      expect(affordance('row-action-add:/profiles'), findsOneWidget);
      expect(affordance('row-action-add:/ui'), findsNothing,
          reason: 'a fixed-declared-child object takes no new keys');
      expect(affordance('row-action-add:/api'), findsNothing,
          reason: 'likewise for the fixed-children secret holder');
      // The root row offers nothing structural.
      expect(affordance('row-action-remove:'), findsNothing);
      expect(affordance('row-action-rename:'), findsNothing);
      expect(affordance('row-action-up:'), findsNothing);
    });

    testWidgets('under secretHiddenHere the row offers no structural '
        'affordance and the hidden secret object offers no add; '
        'the absent read-only/const rows keep only the DISABLED '
        'create placeholder', (tester) async {
      // Demo baseline: the secret dynamic object DOES offer
      // add and its dynamic key offers remove (edit_secret held).
      final demo = await pumpEditor(tester);
      expect(demo.canEdit('/vault'), isTrue,
          reason: 'a secret node IS editable for a principal holding edit_secret');
      expect(affordance('row-action-add:/vault'), findsOneWidget);
      expect(affordance('row-action-remove:/vault/v1'), findsOneWidget);

      // The same document without the secret permissions: the
      // hidden rows lose every structural affordance.
      await pumpEditor(tester, principal: noSecretView);
      expect(rowValue('/api/token'), findsOneWidget, reason: 'the pointer stays disclosed');
      expect(valueText(tester, '/api/token'), contains(AisetEditorStrings.reasonSecretHidden));
      expect(affordance('row-action-remove:/api/token'), findsNothing);
      expect(affordance('row-action-rename:/api/token'), findsNothing);
      expect(affordance('row-action-up:/api/token'), findsNothing);
      expect(affordance('row-action-down:/api/token'), findsNothing);
      expect(affordance('row-action-add:/vault'), findsNothing,
          reason: 'no add affordance under a hidden secret subtree');
      expect(affordance('row-action-remove:/vault/v1'), findsNothing,
          reason: 'the withheld subtree has no view position to act on');
      final rendered = StringBuffer();
      for (final element in find.byType(Text).evaluate()) {
        rendered.writeln((element.widget as Text).data ?? '');
      }
      expect(rendered.toString(), isNot(contains(kStructuralSecret)),
          reason: 'and the hidden value never renders');

      // The absent-keys view: an ordinary absent key gets the
      // ENABLED create affordance; an absent read-only or
      // const row gets only the DISABLED placeholder
      // (no real add command).
      await pumpEditor(tester, showAbsent: true);
      expect(affordance('row-add:/extra'), findsOneWidget);
      expect(addOfferIsEnabled(tester, '/extra'), isTrue);
      expect(affordance('row-add:/lockedMissing'), findsOneWidget,
          reason: 'the disabled placeholder chip is still mounted');
      expect(addOfferIsEnabled(tester, '/lockedMissing'), isFalse,
          reason: 'read_only never offers a real create');
      expect(addOfferIsEnabled(tester, '/constMissing'), isFalse,
          reason: 'const never offers a real create');
      await pumpEditor(tester, principal: noSecretView, showAbsent: true);
      expect(addOfferIsEnabled(tester, '/net/pass'), isFalse,
          reason: 'without edit_secret the absent declared secret offers no enabled add');
    });
  });

  // -- 6. HUI-09: the hint is a render hint, the service is the authority ----

  group('service authority over the hint (controller level)', () {
    test('the hint says NO for /locked, but a hostile caller can still '
        'stage + apply directly: the SERVICE refuses and storage is untouched',
        () async {
      final store = AisetMemoryStorage(initialText: kStructuralDocument);
      final controller = await openController(store: store);
      final storedBefore = store.text;
      expect(controller.canEdit('/locked'), isFalse,
          reason: 'the render hint withholds the control — it authorizes nothing either way');

      await controller.stageOperation(const AisetOperation(
          kind: AisetOperationKind.set, path: '/locked', valueText: '"x"'));
      final applied = await controller.applyPending();
      expect(applied.status, AisetApplyStatus.refused);
      expect(applied.write!.failure!.code, AisetErrorCode.forbidden);
      expect(store.text, storedBefore, reason: 'the bytes stand');
      expect(controller.stagedOperations.length, 1, reason: 'the draft survives the refusal');
    });

    test('the hint says YES for the /api container set but the service '
        're-checks the secret DESCENDANT: the sneak is refused and the '
        'protected value is untouched', () async {
      final store = AisetMemoryStorage(initialText: kStructuralDocument);
      final noSecretEdit =
          Principal.demo().withoutPermissions([AisetPermission.editSecret]);
      final controller = await openController(store: store, principal: noSecretEdit);
      final storedBefore = store.text;
      expect(controller.canEdit('/api'), isTrue,
          reason: 'the per-path hint cannot see the descendant rule');

      await controller.stageOperation(const AisetOperation(
        kind: AisetOperationKind.set,
        path: '/api',
        valueText: '{"token": "MKkSneak", "host": ""}',
      ));
      final applied = await controller.applyPending();
      expect(applied.status, AisetApplyStatus.refused);
      expect(applied.write!.failure!.code, AisetErrorCode.secretAccessDenied);
      expect(store.text, storedBefore, reason: 'the whole-batch refusal wrote nothing');
      expect(store.text, isNot(contains('MKkSneak')));
    });

    test('Validate is the SERVICE dry run: it reports the issue and '
        'writes nothing; the same batch Apply refuses with the validation code',
        () async {
      final store = AisetMemoryStorage(initialText: kStructuralDocument);
      final controller = await openController(store: store);
      await controller.stageOperation(const AisetOperation(
          kind: AisetOperationKind.set, path: '/ui/volume', valueText: '99'));

      final check = await controller.validatePending();
      expect(check.valid, isFalse);
      expect(check.issues.map((issue) => issue.rule), contains('maximum'));
      expect(check.failure, isNull, reason: 'a dry run REPORTS an invalid batch through issues');
      expect(store.text, kStructuralDocument, reason: 'the dry run wrote nothing');

      final applied = await controller.applyPending();
      expect(applied.status, AisetApplyStatus.refused);
      expect(applied.write!.failure!.code, AisetErrorCode.validationError);
      expect(store.text, kStructuralDocument);
    });
  });
}
