import 'package:aiset_core/aiset_core.dart';
import 'package:aiset_flutter/aiset_flutter.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_utils/l10n_goldens.dart';
import 'test_utils/render_fixtures.dart';

// The slice-3b default tree rendering: the snapshot + descriptor →
// row widgets, the six leaf states of `SPEC.md` amendment 2
// distinct at display level (DAT-01), the minimal editable
// scalar path through the CONTROLLER (HUI-09: stage →
// validate → apply; no widget touches storage), the indicator
// set, the `SPEC_.md` amendment 44 secret read gate
// (SEC-01 at the widget level), and the amendment-16
// minimal-embedding rule (no MaterialApp required — asserted
// BOTH ways).
//
// The production widgets never create a
// MaterialApp; these tests pump the editor BARE for that
// reason, and exactly once inside a MaterialApp host to pin
// that embedding in a shell works too.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final noSecretRead =
      Principal.demo().withoutPermissions([AisetPermission.readSecret]);
  final noWrite = Principal.demo().withoutPermissions([AisetPermission.write]);

  // -- helpers ---------------------------------------------------------------

  /// The editor over a render fixture, pumped
  /// BARE (no MaterialApp) unless [wrapMaterial].
  /// The test surface is grown so every row of this
  /// small tree is on-stage for taps.
  Future<AisetEditorController> pumpEditor(
    WidgetTester tester, {
    Principal? principal,
    AisetMemoryStorage? store,
    bool wrapMaterial = false,
    Widget Function(BuildContext, String, Widget)? rowDecorator,
  }) async {
    tester.view.physicalSize = const Size(1200, 4000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final controller = await openRenderController(
      principal: principal ?? Principal.demo(),
      store: store,
    );
    final editor = AisetEditor(controller: controller, rowDecorator: rowDecorator);
    await tester.pumpWidget(wrapMaterial ? MaterialApp(home: editor) : editor);
    // The bootstrap snapshot exists from the first build; one
    // pump settles the frame.
    await tester.pump();
    return controller;
  }

  Finder rowValue(String path) =>
      find.byKey(ValueKey<String>('row-value:$path'), skipOffstage: false);
  // proposal_1 VISUAL row 2 as amended by
  // `proposal_ui_update1.md` §5: a top-level container's human
  // title renders ONCE — as the container row's own
  // `row-title` text, which is also the section's
  // `header` landmark. The retired separate heading
  // widget used to paint the same string a second
  // time; the header/landmark assertions are
  // `editor_form_layout_test.dart` and
  // `editor_form_layout_tb_test.dart`.
  Finder nodeRow(String path) =>
      find.byKey(ValueKey<String>('node-row:$path'), skipOffstage: false);
  Finder rowTitle(String path) =>
      find.byKey(ValueKey<String>('row-title:$path'), skipOffstage: false);
  Finder rowToggle(String path) =>
      find.byKey(ValueKey<String>('row-toggle:$path'), skipOffstage: false);
  Finder rowStaged(String path) =>
      find.byKey(ValueKey<String>('row-staged:$path'), skipOffstage: false);
  Finder chip(String name, String path) =>
      find.byKey(ValueKey<String>('chip-$name:$path'), skipOffstage: false);
  Finder errorChip(String path, String rule) =>
      find.byKey(ValueKey<String>('row-error:$path:$rule'), skipOffstage: false);
  Finder editorField(String path) =>
      find.byKey(ValueKey<String>('editor-field:$path'), skipOffstage: false);
  Finder editorButton(String action, String path) =>
      find.byKey(ValueKey<String>('editor-$action:$path'), skipOffstage: false);
  Finder affordance(String keyName) =>
      find.byKey(ValueKey<String>(keyName), skipOffstage: false);

  String valueText(WidgetTester tester, String path) =>
      tester.widget<Text>(rowValue(path)).data!;

  Future<void> tapToggle(WidgetTester tester, String path) async {
    await tester.tap(rowToggle(path), warnIfMissed: false);
    await tester.pump();
  }

  /// Focuses the inline field and types [text]
  /// through the IME path, formatters included.
  Future<void> typeInto(WidgetTester tester, String path, String text) async {
    await tester.tap(editorField(path), warnIfMissed: false);
    await tester.pump();
    await tester.enterText(editorField(path), text);
    await tester.pump();
  }

  /// Opens the inline editor on [path] by tapping its value.
  Future<void> openEditor(WidgetTester tester, String path) async {
    await tester.tap(rowValue(path), warnIfMissed: false);
    await tester.pump();
  }

  /// Opens the global technical-details disclosure
  /// (`proposal_1.md` VISUAL row 2 moved the stored `row-key:` text
  /// and the `row-type:` chip behind it). Only the tests that
  /// assert on a KEY or a TYPE need this; every indicator chip is
  /// asserted in its shipped (collapsed) state.
  Future<void> showTechnicalDetails(WidgetTester tester) async {
    await tester.tap(
        affordance('details-technical-toggle'), warnIfMissed: false);
    await tester.pump();
    expect(affordance('row-key:/ui/volume'), findsOneWidget,
        reason: 'precondition: the disclosure really opened');
  }

  /// Every rendered Text in the tree (offstage included) —
  /// the surface the SEC-01 scan reads.
  String renderedText(WidgetTester tester) {
    final buffer = StringBuffer();
    for (final element in find.byType(Text).evaluate()) {
      buffer.writeln((element.widget as Text).data ?? '');
    }
    return buffer.toString();
  }

  // -- 1. tree rendering and expansion -----------------------------------------

  group('tree rendering', () {
    testWidgets('titles and descriptions of a two-level descriptor render',
        (tester) async {
      await pumpEditor(tester);
      expect(find.text(AisetEditorStrings.labelRoot), findsOneWidget,
          reason: 'the root row');
      // proposal_1 VISUAL row 2 as amended by
      // `proposal_ui_update1.md` §5: the container's human
      // title appears exactly ONCE — as this row's own
      // `row-title:/ui` text. Before §5 the same
      // string was ALSO painted by a separate heading
      // widget, so an UNSCOPED
      // `find.text` saw two; asserting one here without the
      // scope is the §5 regression barrier.
      expect(find.text('Interface'), findsOneWidget,
          reason: 'the object section renders its title once');
      expect(
          find.descendant(
              of: nodeRow('/ui'), matching: find.text('Interface')),
          findsOneWidget,
          reason: 'and the one painted title IS the row\'s own');
      expect(find.text('Volume'), findsOneWidget);
      expect(find.text('Connection'), findsOneWidget,
          reason: 'the same for a sibling section');
      expect(
          find.descendant(
              of: nodeRow('/api'), matching: find.text('Connection')),
          findsOneWidget,
          reason: 'and it too is the ROW\'s own title');
      expect(find.text('Host'), findsOneWidget);
      expect(find.text('Which voice speaks'), findsOneWidget,
          reason: 'the descriptor description renders as contextual mini-help');
      // The pointer token shows UNDER a titled row when the
      // technical details are open (`proposal_1.md` VISUAL row 2:
      // the key is available in details, and the disclosure is
      // what keeps it off the ordinary line). Collapsed it is not
      // painted at all — pinned by
      // `editor_details_disclosure_test.dart`.
      await showTechnicalDetails(tester);
      expect(find.text('volume'), findsOneWidget);
      expect(rowTitle('/ui/volume'), findsOneWidget,
          reason: 'and the title keeps its own line in the name column');
    });

    testWidgets('a titled object row collapses and reopens on tap',
        (tester) async {
      await pumpEditor(tester);
      expect(find.text('Volume'), findsOneWidget, reason: 'open by default');
      await tapToggle(tester, '/ui');
      expect(find.text('Volume'), findsNothing, reason: 'the subtree is hidden');
      expect(find.text('Sound'), findsNothing);
      expect(
          find.descendant(
              of: nodeRow('/api'), matching: find.text('Connection')),
          findsOneWidget,
          reason: 'a sibling stays open');
      await tapToggle(tester, '/ui');
      expect(find.text('Volume'), findsOneWidget, reason: 'the tap reopens it');
    });

    testWidgets('the controller collapseAll/expandAll view hints drive the tree',
        (tester) async {
      final controller = await pumpEditor(tester);
      controller.collapseAll();
      await tester.pump();
      expect(find.text('Interface'), findsNothing);
      expect(rowTitle(''), findsOneWidget, reason: 'the root row always shows');
      // One tap in a collapsed tree reveals the tapped node AND
      // its ancestor chain, level by level.
      await tapToggle(tester, '');
      // proposal_1 VISUAL row 2 as amended by
      // `proposal_ui_update1.md` §5: revealing the level renders the
      // container's title ONCE — as `row-title:/ui` — so the
      // unscoped count is one and that one is the row's own text.
      expect(find.text('Interface'), findsOneWidget);
      expect(
          find.descendant(
              of: nodeRow('/ui'), matching: find.text('Interface')),
          findsOneWidget);
      expect(find.text('Volume'), findsNothing,
          reason: 'the first level opens without auto-expanding everything');
      await tapToggle(tester, '/ui');
      expect(find.text('Volume'), findsOneWidget);
      controller.expandAll();
      await tester.pump();
      expect(find.text('Sound'), findsOneWidget);
      expect(find.text('"alpha"'), findsOneWidget,
          reason: 'string leaves render JSON5-quoted');
    });

    testWidgets('an undeclared key renders as a row and is never descended into',
        (tester) async {
      final store = AisetMemoryStorage(initialText: kSixLeafDocument);
      final controller = await openRenderController(store: store);
      store.writeExternally(
          kSixLeafDocument.replaceFirst('must: 1,', 'must: 1,\n  ghost: 5,'));
      await controller.reload();
      tester.view.physicalSize = const Size(1200, 4000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(AisetEditor(controller: controller));
      await tester.pump();
      expect(rowTitle('/ghost'), findsOneWidget, reason: 'document truth is a row');
      expect(valueText(tester, '/ghost'), '5');
    });
  });

  // -- 2. the six leaf states (DAT-01 at display level) --------------------------

  group('six leaf states (amendment 2)', () {
    testWidgets('absent, null, false, 0, "" and default-applied render '
        'DISTINCTLY', (tester) async {
      final controller = await pumpEditor(tester);
      // The absent row needs the showAbsent view hint; the other
      // five states are in the authorized view already.
      controller.showAbsent = true;
      await tester.pump();

      expect(valueText(tester, '/ui/volume'), AisetEditorStrings.leafZero,
          reason: 'stored 0 is its own state');
      expect(valueText(tester, '/ui/voice'), AisetEditorStrings.leafExplicitNull,
          reason: 'a stored null is not absence');
      expect(valueText(tester, '/ui/sound'), AisetEditorStrings.leafFalse,
          reason: 'a stored false is not absence');
      expect(valueText(tester, '/api/host'), AisetEditorStrings.leafEmptyString,
          reason: 'a stored "" is quoted, not absence');
      expect(valueText(tester, '/ui/mode'),
          '"eco" (${AisetEditorStrings.indicatorDefaultApplied})',
          reason: 'the materialized default carries its marker');
      expect(valueText(tester, '/extra'), AisetEditorStrings.leafAbsent,
          reason: 'the absent declared key says absent');

      // The six renderings are pairwise distinct — no collapsing.
      final six = [
        '/ui/volume', '/ui/voice', '/ui/sound', '/api/host', '/ui/mode', '/extra',
      ].map((p) => valueText(tester, p)).toList();
      expect(six.toSet().length, 6);
    });

    testWidgets('the absent rows appear only with showAbsent, and carry the '
        'DISABLED add placeholder', (tester) async {
      final controller = await pumpEditor(tester);
      expect(rowValue('/extra'), findsNothing, reason: 'hidden while showAbsent is off');
      controller.showAbsent = true;
      await tester.pump();
      expect(rowValue('/extra'), findsOneWidget);
      expect(affordance('row-add:/extra'), findsOneWidget);
      expect(find.text(AisetEditorStrings.actionAddDisabled), findsWidgets,
          reason: 'the 3c add command mounts here; 3b shows a placeholder');
      controller.showAbsent = false;
      await tester.pump();
      expect(rowValue('/extra'), findsNothing);
    });
  });

  // -- 3. the scalar edit loop --------------------------------------------------

  group('scalar edit loop', () {
    testWidgets('type → commit → badge + error chip → fix → apply renders the '
        'new value and clears the badge', (tester) async {
      final store = AisetMemoryStorage(initialText: kSixLeafDocument);
      final controller = await pumpEditor(tester, store: store);

      // Open the inline editor by tapping the value text; it
      // seeds from the STORED value.
      await openEditor(tester, '/ui/volume');
      expect(editorField('/ui/volume'), findsOneWidget);
      expect(tester.widget<EditableText>(editorField('/ui/volume')).controller.text, '0');

      // Stage an invalid value: volume's maximum is 10.
      await typeInto(tester, '/ui/volume', '99');
      await tester.tap(editorButton('commit', '/ui/volume'), warnIfMissed: false);
      await tester.pump();

      expect(controller.pendingOperations.length, 1, reason: 'staged, not applied');
      expect(store.text, kSixLeafDocument, reason: 'nothing reached storage');
      expect(chip('pending', '/ui/volume'), findsOneWidget, reason: 'the badge shows');
      expect(errorChip('/ui/volume', 'maximum'), findsOneWidget,
          reason: 'the validatePending answer renders per path');
      // The row echoes the draft until the batch is applied.
      expect(rowValue('/ui/volume'), findsNothing);
      expect(rowStaged('/ui/volume'), findsOneWidget);

      // Fix it in place: the staged echo reopens the editor
      // seeded with the DRAFT text.
      await tester.tap(rowStaged('/ui/volume'), warnIfMissed: false);
      await tester.pump();
      expect(tester.widget<EditableText>(editorField('/ui/volume')).controller.text, '99',
          reason: 'the buffer re-seeds from the staged draft');
      await typeInto(tester, '/ui/volume', '7');
      await tester.tap(editorButton('commit', '/ui/volume'), warnIfMissed: false);
      await tester.pump();

      expect(errorChip('/ui/volume', 'maximum'), findsNothing,
          reason: 'the sequential batch 99→7 validates clean');
      expect(controller.pendingOperations.length, 2);

      // Apply through the CONTROLLER pipeline (the Apply BUTTON is 3c).
      final applied = await controller.applyPending();
      expect(applied.status, AisetApplyStatus.applied);
      await tester.pump();
      expect(controller.isDirty, isFalse);
      expect(chip('pending', '/ui/volume'), findsNothing, reason: 'badge cleared');
      expect(rowValue('/ui/volume'), findsOneWidget);
      expect(valueText(tester, '/ui/volume'), '7', reason: 'the new value renders');
      expect(store.text, contains('volume: 7'));
    });

    testWidgets('cancel closes the editor and stages nothing', (tester) async {
      final controller = await pumpEditor(tester);
      await openEditor(tester, '/ui/voice');
      await typeInto(tester, '/ui/voice', 'sue');
      await tester.tap(editorButton('cancel', '/ui/voice'), warnIfMissed: false);
      await tester.pump();
      expect(controller.pendingOperations, isEmpty);
      expect(editorField('/ui/voice'), findsNothing);
      expect(rowValue('/ui/voice'), findsOneWidget);
    });

    testWidgets('a string commit stages a JSON5-quoted value; the enum leaf '
        'offers its choices', (tester) async {
      final store = AisetMemoryStorage(initialText: kSixLeafDocument);
      final controller = await pumpEditor(tester, store: store);

      await openEditor(tester, '/ui/voice');
      await typeInto(tester, '/ui/voice', 'amy smith');
      await tester.tap(editorButton('commit', '/ui/voice'), warnIfMissed: false);
      await tester.pump();
      expect(controller.pendingOperations.single.valueText, '"amy smith"');
      final applied = await controller.applyPending();
      expect(applied.status, AisetApplyStatus.applied);
      await tester.pump();
      expect(store.text, contains('"amy smith"'));
      expect(valueText(tester, '/ui/voice'), '"amy smith"');

      // The enum leaf: its declared values render as
      // labeled selector chips (proposal_1 row 1) and the
      // raw text field is NOT offered — the chip set is the
      // closed vocabulary. Tapping a chip SELECTS it (the
      // `selected` semantics flag, so the state is not
      // color-only) and the commit stages the chosen
      // literal (quoted for a string node).
      // The `enum` TYPE label is technical data, so this
      // assertion opens the disclosure first (row 2); the chip
      // and commit behavior below it are unchanged.
      await showTechnicalDetails(tester);
      await openEditor(tester, '/ui/mode');
      expect(find.text(AisetEditorStrings.typeEnum), findsWidgets);
      expect(affordance('editor-choice:/ui/mode:sport'), findsOneWidget);
      expect(editorField('/ui/mode'), findsNothing,
          reason: 'a closed enum set hides the raw text input');
      await tester.tap(affordance('editor-choice:/ui/mode:sport'), warnIfMissed: false);
      await tester.pump();
      expect(
          tester
              .widget<Semantics>(
                  affordance('editor-choice-label:/ui/mode:sport'))
              .properties
              .selected,
          isTrue,
          reason: 'the tapped chip is now the selected state');
      await tester.tap(editorButton('commit', '/ui/mode'), warnIfMissed: false);
      await tester.pump();
      expect(controller.pendingOperations.single.valueText, '"sport"');
    });

    testWidgets('an incomplete number buffer stays uncommitted — the commit '
        'does nothing and the editor stays open', (tester) async {
      final controller = await pumpEditor(tester);
      await openEditor(tester, '/ui/volume');
      await typeInto(tester, '/ui/volume', '-');
      expect(tester.widget<EditableText>(editorField('/ui/volume')).controller.text, '-',
          reason: 'amendment 17: a lone minus is kept as the editing buffer');
      await tester.tap(editorButton('commit', '/ui/volume'), warnIfMissed: false);
      await tester.pump();
      expect(controller.pendingOperations, isEmpty, reason: 'nothing staged');
      expect(editorField('/ui/volume'), findsOneWidget, reason: 'editor stays open');
    });

    testWidgets('a bool leaf offers true/false choices and stages '
        'the bare literal', (tester) async {
      final controller = await pumpEditor(tester);
      await openEditor(tester, '/ui/sound');
      expect(affordance('editor-choice:/ui/sound:true'), findsOneWidget);
      await tester.tap(affordance('editor-choice:/ui/sound:true'), warnIfMissed: false);
      await tester.pump();
      await tester.tap(editorButton('commit', '/ui/sound'), warnIfMissed: false);
      await tester.pump();
      expect(controller.pendingOperations.single.valueText, 'true');
    });
  });

  // -- 4. indicators and the secret gate ------------------------------

  group('indicators and the SEC-01 gate', () {
    testWidgets('required / const / read-only / secret markers render on their '
        'rows', (tester) async {
      await pumpEditor(tester);
      expect(chip('required', '/must'), findsOneWidget);
      expect(chip('const', '/pinned'), findsOneWidget);
      expect(chip('readonly', '/locked'), findsOneWidget);
      expect(chip('secret', '/api/token'), findsOneWidget);
    });

    testWidgets('read-only and const rows tap into NOTHING and carry their '
        'reason', (tester) async {
      final controller = await pumpEditor(tester);
      expect(controller.canEdit('/locked'), isFalse);
      expect(controller.canEdit('/pinned'), isFalse);
      await tester.tap(rowValue('/locked'), warnIfMissed: false);
      await tester.pump();
      expect(editorField('/locked'), findsNothing);
      await tester.tap(rowValue('/pinned'), warnIfMissed: false);
      await tester.pump();
      expect(editorField('/pinned'), findsNothing);
      expect(chip('readonly', '/locked'), findsOneWidget,
          reason: 'the marker is the visible reason');
      expect(chip('const', '/pinned'), findsOneWidget);
    });

    testWidgets('a no-readSecret principal: hidden value + label + reason, '
        'NEVER the secret or a prefix of it', (tester) async {
      await pumpEditor(tester, principal: noSecretRead);
      final rendered = renderedText(tester);
      // The marker AND every 3..n-character prefix must be
      // absent from the whole rendered surface (SEC-01 at widget level).
      for (final needle in [kRenderSecretMarker, ...markerPrefixes(kRenderSecretMarker)]) {
        expect(rendered, isNot(contains(needle)),
            reason: 'the secret value or a prefix of it rendered: $needle');
      }
      // The pointer IS disclosed — by the snapshot's own
      // secret_redacted report (the accepted T2C-SECR-02
      // reading: a pointer is not a value) — and the row says so.
      expect(rowValue('/api/token'), findsOneWidget);
      final hidden = valueText(tester, '/api/token');
      expect(hidden, contains(AisetEditorStrings.indicatorSecret));
      expect(hidden, contains(AisetEditorStrings.reasonSecretHidden));
      expect(hidden, contains(AisetEditorStrings.hiddenSecretMask));
      // No reveal affordance on a hidden row (a value that is not
      // here cannot be revealed by a button).
      expect(affordance('row-reveal:/api/token'), findsNothing);
      // Non-vacuity: the OPEN values of the same document still render.
      expect(rendered, contains('as-shipped'));
      expect(rendered, contains('alpha'));
    });

    testWidgets('a secret READER sees the fixed mask by default and reveals '
        'explicitly — the mask never shows the value length', (tester) async {
      await pumpEditor(tester);
      expect(valueText(tester, '/api/token'), AisetEditorStrings.hiddenSecretMask);
      expect(AisetEditorStrings.hiddenSecretMask.length,
          lessThan(kRenderSecretMarker.length),
          reason: 'the fixed mask is shorter than the value: no length leak');
      // Reveal is an explicit user action (never the default).
      await tester.tap(affordance('row-reveal:/api/token'), warnIfMissed: false);
      await tester.pump();
      expect(valueText(tester, '/api/token'), '"$kRenderSecretMarker"');
      // And hide again.
      await tester.tap(affordance('row-reveal:/api/token'), warnIfMissed: false);
      await tester.pump();
      expect(valueText(tester, '/api/token'), AisetEditorStrings.hiddenSecretMask);
    });

    testWidgets('the invalid-on-disk marker renders from the snapshot issues '
        '(rule + pointer, never a value)', (tester) async {
      // The bootstrap refuses invalid bytes by design, so the
      // marker scenario comes through the public
      // `register → load → controller` wiring of amendment 14.
      final store =
          AisetMemoryStorage(initialText: kSixLeafDocument.replaceFirst('must: 1,', ''));
      final service = AisetService();
      service.register(AisetDocumentRegistration(
        documentId: 'cfg',
        storage: store,
        descriptorSource: kRenderDescriptor,
      ));
      final controller = AisetEditorController(
        service: service,
        documentId: 'cfg',
        principal: Principal.demo(),
        snapshot: await service.load('cfg', principal: Principal.demo()),
      );
      expect(controller.snapshot!.invalidOnDisk, isTrue);
      tester.view.physicalSize = const Size(1200, 4000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(AisetEditor(controller: controller));
      await tester.pump();
      controller.showAbsent = true; // the /must row is the absent one
      await tester.pump();
      expect(affordance('aiset-editor-banner'), findsOneWidget);
      final rendered = renderedText(tester);
      expect(rendered, contains('required'),
          reason: 'the banner text is the core issue summary (rule + pointer)');
      expect(rendered, contains('/must'));
      expect(chip('invalid', '/must'), findsOneWidget,
          reason: 'the per-row marker on the offending pointer');
    });

    testWidgets('a no-write principal: no editor anywhere, and the '
        'not-editable reason shows', (tester) async {
      final controller = await pumpEditor(tester, principal: noWrite);
      expect(controller.canEdit('/ui/voice'), isFalse);
      await tester.tap(rowValue('/ui/voice'), warnIfMissed: false);
      await tester.pump();
      expect(editorField('/ui/voice'), findsNothing);
      expect(chip('noteditable', '/ui/voice'), findsOneWidget);
      expect(rowValue('/ui/voice'), findsOneWidget, reason: 'the row stays readable');
    });
  });

  // -- 5. validation chips ---------------------------------------------------------

  group('validation chips', () {
    testWidgets('a staged invalid int shows the PATH-CORRECT chip; '
        'reverting clears badge and chip', (tester) async {
      final controller = await pumpEditor(tester);
      await controller.stageOperation(const AisetOperation(
          kind: AisetOperationKind.set, path: '/ui/volume', valueText: '-5'));
      final check = await controller.validatePending();
      expect(check.valid, isFalse);
      await tester.pump();
      expect(errorChip('/ui/volume', 'minimum'), findsOneWidget);
      expect(errorChip('/ui/mode', 'minimum'), findsNothing,
          reason: 'the chip rides the reported path only');
      // The message is the CORE's text (rule-named, value-free).
      expect(renderedText(tester), contains('minimum'));

      controller.revert();
      await tester.pump();
      expect(errorChip('/ui/volume', 'minimum'), findsNothing);
      expect(chip('pending', '/ui/volume'), findsNothing);
    });
  });

  // -- 6. the embedding contract ----------------------------------------------------

  group('embedding contract', () {
    testWidgets('AisetEditor renders BARE: no MaterialApp anywhere and '
        'no exception', (tester) async {
      final controller = await pumpEditor(tester);
      expect(tester.takeException(), isNull);
      expect(find.byType(AisetEditor), findsOneWidget);
      expect(
          find.ancestor(of: find.byType(AisetEditor), matching: find.byType(MaterialApp)),
          findsNothing,
          reason: 'the editor created no app shell');
      // The host supplied nothing — prove the
      // editor handled it: the rows render and
      // the editor context itself has no host Directionality
      // (the widget adds its own minimum internally).
      final context = tester.element(find.byType(AisetEditor));
      expect(Directionality.maybeOf(context), isNull);
      expect(rowTitle(''), findsOneWidget);
      expect(rowValue('/ui/volume'), findsOneWidget);
      expect(controller.isDisposed, isFalse,
          reason: 'the editor never disposes a controller it was handed');
    });

    testWidgets('AisetEditor embeds into a MaterialApp host unchanged',
        (tester) async {
      await pumpEditor(tester, wrapMaterial: true);
      expect(tester.takeException(), isNull);
      expect(find.byType(AisetEditor), findsOneWidget);
      expect(rowTitle(''), findsOneWidget);
      expect(nodeRow('/ui'), findsOneWidget);
      expect(find.descendant(of: nodeRow('/ui'), matching: find.text('Interface')),
          findsOneWidget);
    });

    testWidgets('the rowDecorator slot wraps the default content', (tester) async {
      await pumpEditor(
        tester,
        rowDecorator: (context, path, content) => path == '/ui'
            ? KeyedSubtree(key: const ValueKey('decorated-ui'), child: content)
            : content,
      );
      expect(affordance('decorated-ui'), findsOneWidget);
      expect(
          find.descendant(of: nodeRow('/ui'), matching: find.text('Interface')),
          findsOneWidget,
          reason: 'the default content still renders inside the decorator');
    });
  });

  // -- 7. controller notifications rebuild ----------------------------------------

  group('notifications', () {
    testWidgets('an external stageOperation rebuilds the tree: the badge '
        'appears and removal clears it', (tester) async {
      final controller = await pumpEditor(tester);
      expect(chip('pending', '/ui/volume'), findsNothing);
      await controller.stageOperation(const AisetOperation(
          kind: AisetOperationKind.set, path: '/ui/volume', valueText: '4'));
      await tester.pump();
      expect(chip('pending', '/ui/volume'), findsOneWidget,
          reason: 'the ChangeNotifier path, not polling');
      controller.removeStaged(0);
      await tester.pump();
      expect(chip('pending', '/ui/volume'), findsNothing);
    });

    testWidgets('a locale change re-resolves the descriptor titles',
        (tester) async {
      final controller = await pumpEditor(tester);
      expect(find.text('Volume'), findsOneWidget);
      controller.locale = 'ru';
      await tester.pump();
      expect(find.text('Gromkost'), findsOneWidget,
          reason: 'the localized title follows the controller locale');
    });
  });
}
