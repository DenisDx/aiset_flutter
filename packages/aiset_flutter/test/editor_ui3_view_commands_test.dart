import 'package:aiset_core/aiset_core.dart';
import 'package:aiset_flutter/aiset_flutter.dart';
import 'package:aiset_flutter/l10n/app_localizations.dart'
    show AppLocalizations;
import 'package:aiset_flutter/src/widgets/aiset_host_basics.dart'
    show ensureHostBasics;
import 'package:aiset_flutter/src/widgets/chrome_tooltip.dart'
    show AisetChromeTip;
import 'package:flutter/gestures.dart'
    show kLongPressTimeout, PointerDeviceKind;
import 'package:flutter/rendering.dart' show PipelineOwner;
import 'package:flutter/semantics.dart'
    show SemanticsAction, SemanticsData, SemanticsNode, SemanticsProperties;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_utils/l10n_goldens.dart';
import 'test_utils/render_fixtures.dart';
import 'test_utils/tools_menu.dart';

// ui-3 (`proposal_ui_update1.md` §15's view-commands ruling, plus the
// `SPEC_.md` §40 "icon-only quick/tool buttons" amendment, entry 13):
// the FOUR controller view commands that were implemented and consumed
// by the tree but had NO affordance anywhere:
//
//   * `showAbsent`      — report1/AISET-3 (the absent-keys view);
//   * `expandAll()` /
//     `collapseAll()`   — report2/AISET-6 (one command for the whole tree);
//   * `valuesAsText`    — `SPEC.md` amendment 15's values-as-text view, which
//                        the coordinator found on disk in the SAME state as
//                        the two above (getter + setter + `_notify()`, and no
//                        widget ever writes it).
//
// THE PLACEMENT IS THE RULING, AND THE RULING IS THE AUTHORITY FOR EVERY
// ORDER AND MEMBERSHIP EXPECTATION BELOW (the anti-circularity rule of
// this suite family: the expectations were written from §15 + §7 + the §40
// amendment, and the build was then asked to agree — never the other way
// round). The ruling says:
//
//  (1) all FOUR live in `Tools…` as entries, growing §7's frozen five-entry
//      menu to NINE, in the order Expand all · Collapse all ·
//      Show/Hide absent keys · Show values as text/fields;
//  (2) Expand/Collapse are ADDITIONALLY duplicated as two small square glyph
//      buttons in the pinned toolbar chrome, driving the SAME
//      `controller.expandAll()`/`collapseAll()` "so they can never diverge in
//      state";
//  (3) the icons are ADAPTIVE and the shipped branch is a TEXT
//      glyph (⊞ / ⊟), never a Material `Icons.*` symbol —
//      §17 plus §15's verified technical constraint (the analyzer-26 budget);
//  (4) the two state toggles follow the `detailsTechnicalShow`/`Hide`
//      precedent: a label FLIP over ONE persistent hint resource.
//
// EVERY COMMAND CASE ASSERTS A RENDER WITNESS, NOT ONLY THE CONTROLLER BIT,
// because a toggle that flips a flag and changes nothing on screen is a
// finding, not a green test. Measured here: expand/collapse (U3-MNU-03/04,
// U3-EXP-01), `showAbsent` (U3-MNU-05) and `valuesAsText` (U3-TXT-02) all DO
// change the rendering. The one command that renders NOTHING DIFFERENT on the
// shipped fixture is `valuesAsText` — U3-TXT-01 pins that fact with its
// derivation (finding UI3-F2) instead of hiding it behind a flag-only
// assertion, and U3-TXT-02 shows the condition under which the view does
// change. U3-EXP-02 likewise pins the one boundary of the existing
// consumption model that a duplicate button makes user-visible
// (finding UI3-F1).
//
// THE §40 AMENDMENT'S THREE CONDITIONS FOR THE QUICK BUTTONS, and the case
// that pins each:
//  * condition 1 — the label text is ALWAYS reachable, without a
//    gesture, through accessibility, and through the tooltip on hover AND
//    on long press: U3-QB-05 (semantics label is the word, not the glyph),
//    U3-QB-06 (hover bubble), U3-QB-07 (held press bubble), and
//    U3-DUP-01 (all three surfaces are ONE string);
//  * condition 2 — adaptive, and the library never requires
//    Material to render the control: U3-QB-05 (the paint is a `Text`, with
//    no `Icon`/`Image`/`Material` anywhere in the control's subtree, on a
//    bare `AisetEditor` host that this file pumps in every case and
//    never imports `package:flutter/material.dart` in);
//  * condition 3 — ≥44 logical px hit floor and unchanged semantics:
//    U3-QB-01 (the in-flow box reaches 44 on both axes AND the painted
//    glyph stays smaller, so a margin tap is a real margin tap) and
//    U3-QB-02 (the margin tap fires THAT button's command), with U3-A11Y-02
//    pinning the semantics half (a tap action, no invented
//    long-press action, named at rest).
//
// THE PLACEMENT CONSTRAINT IS ALSO ENFORCED, NOT JUST DOCUMENTED:
// U3-ROW-01 measures the command `Wrap` at SIX children and asserts the pair
// is not among them and not at the shared width;
// `editor_toolbar_tools_menu_test` TT-02/TT-03 keep measuring the six
// equal widths. Appending the pair to `_ToolbarRow.controls` therefore makes
// those cases red, which is what turns §15's "their own row" from a comment
// into a contract.
//
// HARNESS NOTES (each learned the expensive way in this suite family):
// `ensureSemantics()` handles are disposed INLINE; at most ONE pointer
// gesture per case (the `_Hovers` idiom); a tap on an off-screen control is
// SILENTLY ABSORBED, so menu cases use the shared `ToolsMenu.tapEntry`, whose
// rows are inside the mounted surface, and the surface is anchored
// under a tall pump; `MediaQueryData.fromView(...).copyWith(...)`, never a
// bare `MediaQueryData`; and nothing here asserts a pixel WIDTH of a
// text run or claims "N labels on one line" (Ahem advances every glyph, spaces
// included, at the font size).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// The seam drain: one frame for the mount, then the 200 ms transition,
  /// without a `pumpAndSettle` timeout against a live overlay entry
  /// or route.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
    }
  }

  Finder key(String name) =>
      find.byKey(ValueKey<String>(name), skipOffstage: false);

  /// The §40 state (label / button / enabled) a QUICK BUTTON publishes.
  ///
  /// It reads the enclosing `Semantics` WIDGET rather than the keyed
  /// element, and that is a real asymmetry of the shipped classes,
  /// not a style choice: `_TapArea` puts its stable key on the
  /// `KeyedSubtree` INSIDE its `Semantics` (so the keyed box is the grown
  /// HIT box — the property HT-01/HT-03 measure), while
  /// `_FlatButton`/`_ToolbarButton` and the seam's rows put it ON the
  /// `Semantics`. `tester.widget<Semantics>(key('toolbar-expand-all'))`
  /// therefore throws a `_TypeError` on this control. `publishedHint` in
  /// `editor_chrome_tooltip_test.dart` makes the same ancestor hop for the
  /// same reason, and this file's own note on fact 12
  /// (`_ToolbarButton` reads the other way) is the trap being avoided.
  ///
  /// [label]/[button]/[enabled] are read off `properties`, never off
  /// `SemanticsNode` (the `hasFlag`/`.enabled` API trap this suite family
  /// already recorded).
  SemanticsProperties quickSemantics(WidgetTester tester, String keyName) {
    final Finder keyed = key(keyName);
    expect(keyed, findsOneWidget,
        reason: 'precondition: $keyName is addressed by its stable key');
    return tester
        .widget<Semantics>(
            find.ancestor(of: keyed, matching: find.byType(Semantics)).first)
        .properties;
  }

  /// The painted value column of [path], or `null` when no row renders
  /// value text there at all (a collapsed subtree, or a row the view
  /// does not include).
  String? valueText(WidgetTester tester, String path) {
    final finder = key('row-value:$path');
    if (finder.evaluate().isEmpty) return null;
    return tester.widget<Text>(finder).data;
  }

  /// The default editor over the shared two-level render fixture, on a surface
  /// tall enough that nine menu rows and the whole chrome are laid out.
  Future<AisetEditorController> pumpEditor(
    WidgetTester tester, {
    double width = 1280,
    double height = 1400,
  }) async {
    tester.view.physicalSize = Size(width, height);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final controller = await openRenderController();
    await tester.pumpWidget(MediaQuery(
      data: MediaQueryData.fromView(tester.view),
      child: AisetEditor(controller: controller),
    ));
    await tester.pump();
    await settle(tester);
    return controller;
  }

  /// The editor over a document with ONE leaf whose stored text is a `${VAR}`
  /// placeholder that the resolver ANSWERS, i.e. stored ≠ effective at a
  /// `storedValue` leaf.
  ///
  /// This fixture is not a convenience for one assertion: it is the answer to
  /// a reachability question this round had to settle before it could call the
  /// toggle working. The descriptor opts the leaf into placeholder
  /// substitution (`env: {allowed: true}`, the policy the compatibility corpus
  /// exercises at `fixtures/python_compat/descriptor_validate/env_policy_*.json`),
  /// so the row's EFFECTIVE text is the substituted string and its STORED text
  /// is the token. `_renderLeafValue` consults `valuesAsText` in exactly that
  /// one branch, and nowhere else.
  Future<AisetEditorController> pumpPlaceholderEditor(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final result = await AisetBootstrap(
      source: AisetBootstrapSourceMemory(AisetMemoryStorage(initialText: '''
{
  c: "prefix-\${PROBE_VAR}",
}
''')),
      documentId: 'cfg',
      principal: Principal.demo(),
      descriptorSource: '''
{
  descriptor_version: "1.0",
  project: "ui3-values-as-text",
  config_version: "1",
  root: {
    type: "object",
    children: {
      c: { type: "string", title: "Token", env: { allowed: true } },
    },
  }
}
''',
      resolver: const Resolver(overrides: {'PROBE_VAR': 'resolved-text'}),
    ).run();
    final session = result.session;
    if (session == null) {
      throw StateError('bootstrap failed: ${result.outcome.label} '
          '${result.failure?.code}');
    }
    final controller = AisetEditorController.fromBootstrap(session);
    await tester.pumpWidget(MediaQuery(
      data: MediaQueryData.fromView(tester.view),
      child: AisetEditor(controller: controller),
    ));
    await tester.pump();
    await settle(tester);
    return controller;
  }

  // The ONE ARB resource behind each duplicated command, named once so the
  // tooltip/announcement cases and the semantics cases all read the same
  // constant (`QuickRow.hintOf` is the shared address; nothing below
  // retypes a sentence).
  const String expandHint = AisetEditorStrings.hintExpandAll;
  const String collapseHint = AisetEditorStrings.hintCollapseAll;

  // -- U3-MNU: the nine-entry menu ------------------------------------------

  group('U3-MNU the four view commands are Tools… entries (§15)', () {
    testWidgets('U3-MNU-01 the menu holds §7\'s five then §15\'s four, IN THE '
        'RULING\'S ORDER, and each of the nine paints its own '
        'golden label and publishes its own golden hint', (tester) async {
      await pumpEditor(tester);
      ToolsMenu.expectClosed(tester);
      await ToolsMenu.open(tester);
      ToolsMenu.expectOpen(tester);

      // MEMBERSHIP AND SIZE. The census is over the seam's
      // POSITIONAL row keys (`chrome-menu-item:<menu>:<index>`), so a tenth
      // row would be counted even if every name-addressing assertion still
      // passed — which is what keeps "exactly nine" from being a
      // statement about the nine names only.
      final positions = <String>[
        for (var i = 0; i < 12; i++) 'chrome-menu-item:toolbar-tools:$i',
      ];
      final present =
          positions.where((String n) => key(n).evaluate().isNotEmpty).toList();
      expect(present.length, 9,
          reason: '§7\'s five document/diagnostic commands plus §15\'s four '
              'view commands: $present');
      expect(ToolsMenu.allEntryKeys, hasLength(9),
          reason: 'the shared address agrees with the rendered count');

      // ORDER. Asserted as positions, because "contains all nine" would
      // pass on any permutation while §15 names ONE order.
      for (var i = 0; i < ToolsMenu.allEntryKeys.length; i++) {
        expect(
            find
                .descendant(
                    of: key(positions[i]),
                    matching: ToolsMenu.entry(tester, ToolsMenu.allEntryKeys[i]))
                .evaluate()
                .length,
            1,
            reason: 'row $i is `${ToolsMenu.allEntryKeys[i]}`: §15 appends '
                'Expand all · Collapse all · absent keys · values as text '
                'after §7\'s Source · Export · Import · Doctor · LKG');
      }

      // LABELS, for all nine.
      for (final entryKey in ToolsMenu.allEntryKeys) {
        expect(ToolsMenu.entryLabel(tester, entryKey),
            ToolsMenu.labelOf(entryKey),
            reason: '$entryKey paints the ARB golden of its own command');
      }

      // HINTS, for the four this round added — and stated WHY
      // the loop is not over all nine. On a BARE `AisetEditor` pump
      // with no host seam, §7's Export/Import entries are legitimately
      // DISABLED and therefore publish `hint*Disabled`, not
      // `enabledHintOf` (§D0's honest reason; UI1-OVR-02 owns that
      // assertion and TT-05/TT-12 own §7's five). Asserting the
      // ENABLED hint for them here would be a wrong claim about the
      // fixture, not a stronger test, so §7's five hints are left to the
      // suite that pumps the seams they need.
      for (final entryKey in ToolsMenu.viewEntryKeys) {
        expect(ToolsMenu.entrySemantics(tester, entryKey),
            ToolsMenu.enabledHintOf(entryKey),
            reason: '$entryKey publishes its own golden hint to accessibility '
                '(amendment 40), and it is ALWAYS the enabled hint because a '
                'view command has no seam that could be missing');
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('U3-MNU-02 all four are ENABLED on a clean document, and the '
        'reader that reports them enabled also reports a button role '
        '(so `enabled` is a control state, not a label)', (tester) async {
      await pumpEditor(tester);
      await ToolsMenu.open(tester);
      for (final entryKey in ToolsMenu.viewEntryKeys) {
        final semantics =
            tester.widget<Semantics>(ToolsMenu.entry(tester, entryKey)).properties;
        expect(semantics.enabled, isTrue,
            reason: '$entryKey is a read-only VIEW command: it touches no '
                'stored data, so there is no permission for the chrome to gate '
                'and no host seam that could be missing (§15, mirroring '
                '`toolbar-source` and HUI-09)');
        expect(semantics.button, isTrue,
            reason: 'NON-VACUITY: the row announces as a BUTTON, so the '
                '`enabled` above is the state of a control — the same '
                'discriminator `editor_ui1_scaffold_test` UI1-OVR-02 uses to '
                'prove a §D0 entry can be read as disabled');
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('U3-MNU-03 expand-all: the tap opens the whole tree and closes '
        'the menu (§D0), with the render witness', (tester) async {
      final controller = await pumpEditor(tester);
      // Precondition: a FULLY COLLAPSED tree — the only state in which
      // "expand" has something to show. The consumption model leaves
      // exactly the root row (`_openContainerSet` under `allCollapsed` admits
      // only the explicitly opened pointers, and at rest there are none, so
      // `_visibleOrder` drops every child of the root).
      controller.collapseAll();
      await settle(tester);
      expect(controller.allCollapsed, isTrue);
      expect(key('node-row:'), findsOneWidget,
          reason: 'precondition: the root row is the one row left');
      expect(key('row-title:/ui/volume'), findsNothing,
          reason: 'precondition: a collapsed tree really hides the leaf rows, '
              'or the witness below proves nothing');

      await ToolsMenu.openAndTap(tester, 'view-expand-all');

      expect(controller.allExpanded, isTrue,
          reason: 'the entry drove `controller.expandAll` — the SAME command '
              'the quick button drives (§15: one controller path, so the '
              'duplicate pair cannot diverge)');
      expect(controller.allCollapsed, isFalse,
          reason: 'and the two hints are mutually exclusive in the controller');
      expect(key('row-title:/ui/volume'), findsOneWidget,
          reason: 'RENDER WITNESS: an open container shows its children, so '
              'the command is not a bit nothing consumes');
      expect(key('chrome-menu:toolbar-tools'), findsNothing,
          reason: 'an enabled entry closes the menu it came from (§D0, the rule '
              'every other Tools… entry follows, including now a view command)');
      expect(tester.takeException(), isNull);
    });

    testWidgets('U3-MNU-04 collapse-all: the tap closes the tree with its '
        'render witness, keeps the root row, and closes the menu too',
        (tester) async {
      final controller = await pumpEditor(tester);
      expect(controller.allCollapsed, isFalse);
      expect(key('row-title:/ui/volume'), findsOneWidget,
          reason: 'precondition: /ui is open at rest, its leaf rows render');

      await ToolsMenu.openAndTap(tester, 'view-collapse-all');

      expect(controller.allCollapsed, isTrue);
      expect(controller.allExpanded, isFalse,
          reason: 'the exclusive pair, seen from the other side');
      expect(key('row-title:/ui/volume'), findsNothing,
          reason: 'RENDER WITNESS: closing every container removes the leaf rows '
              'it was showing');
      expect(key('node-row:'), findsOneWidget,
          reason: 'the root row stays: the tree is collapsed, never emptied '
              '(`bindings.dart` `_visibleOrder` always admits the root)');
      expect(key('chrome-menu:toolbar-tools'), findsNothing,
          reason: '§D0 again, for the second entry');
      expect(tester.takeException(), isNull);
    });

    testWidgets('U3-MNU-05 show-absent: the label FLIPS, the absent rows APPEAR '
        'with the honest absent state, and the same entry removes them again '
        '(§15 + report1/AISET-3)', (tester) async {
      final controller = await pumpEditor(tester);
      // `/extra` is the fixture's declared-but-absent leaf (the same
      // pointer `editor_tree_rendering_test` uses for this mechanism).
      expect(controller.showAbsent, isFalse, reason: 'precondition: off');
      expect(key('row-title:/extra'), findsNothing,
          reason: 'precondition: an absent declared key has no row while the '
              'view hint is off');

      String absentLabel() => ToolsMenu.entryLabel(tester, 'view-show-absent');

      await ToolsMenu.open(tester);
      expect(absentLabel(), AisetEditorStrings.actionShowAbsent,
          reason: 'the OFF state offers the action — the shipped '
              'technical-details pair\'s rule that the label names what the '
              'NEXT press does');
      await ToolsMenu.tapEntry(tester, 'view-show-absent');

      expect(controller.showAbsent, isTrue, reason: 'the setter ran');
      expect(key('row-title:/extra'), findsOneWidget,
          reason: 'RENDER WITNESS (report1/AISET-3): the declared-but-absent '
              'key is now a row the reader can create by title');
      expect(valueText(tester, '/extra'), AisetEditorStrings.leafAbsent,
          reason: 'and it renders the honest ABSENT state, never a fabricated '
              'value (`_renderLeafValue`\'s `_LeafState.absent`)');
      expect(key('chrome-menu:toolbar-tools'), findsNothing,
          reason: 'the toggle is an enabled entry, so it closes the menu too');

      await ToolsMenu.open(tester);
      expect(absentLabel(), AisetEditorStrings.actionHideAbsent,
          reason: 'FLIP WITNESS: the label changed. A build that wired the '
              'entry to a READ of `showAbsent`, or that kept one '
              'constant label, dies HERE');
      expect(ToolsMenu.entrySemantics(tester, 'view-show-absent'),
          AisetEditorStrings.hintShowAbsent,
          reason: 'the hint is ONE persistent resource across both states '
              '(§15: a label flip over one hint, so the tooltip text cannot '
              'drift mid-toggle)');
      await ToolsMenu.tapEntry(tester, 'view-show-absent');

      expect(controller.showAbsent, isFalse);
      expect(key('row-title:/extra'), findsNothing,
          reason: 'the toggle is symmetric: the rows leave with the flag');
      await ToolsMenu.open(tester);
      expect(absentLabel(), AisetEditorStrings.actionShowAbsent,
          reason: 'and the label flips back, so the pair is not a one-way rename');
      await ToolsMenu.dismiss(tester);
      expect(key('row-title:/extra'), findsNothing,
          reason: 'the document state is unchanged by opening and '
              'closing the menu itself');
      expect(tester.takeException(), isNull);
    });

    testWidgets('U3-MNU-06 values-as-text: the label FLIPS and the hint stays '
        'the same resource in BOTH states (the visible effect '
        'is U3-TXT-01/-02\'s question, not this case\'s assumption)',
        (tester) async {
      final controller = await pumpEditor(tester);
      String label() => ToolsMenu.entryLabel(tester, 'view-values-as-text');

      await ToolsMenu.open(tester);
      expect(label(), AisetEditorStrings.actionValuesAsText);
      expect(ToolsMenu.entrySemantics(tester, 'view-values-as-text'),
          AisetEditorStrings.hintValuesAsText,
          reason: 'the hint in the OFF state…');
      await ToolsMenu.tapEntry(tester, 'view-values-as-text');

      expect(controller.valuesAsText, isTrue, reason: 'the setter ran');
      await ToolsMenu.open(tester);
      expect(label(), AisetEditorStrings.actionValuesAsTree,
          reason: 'FLIP WITNESS: `Show values as text` ⇄ `Show values as fields`');
      expect(ToolsMenu.entrySemantics(tester, 'view-values-as-text'),
          AisetEditorStrings.hintValuesAsText,
          reason: '…AND the IDENTICAL hint in the ON state: one persistent hint '
              'resource over a flipping label (§15). A build '
              'that gave the ON state its own hint string fails HERE');
      await ToolsMenu.tapEntry(tester, 'view-values-as-text');

      expect(controller.valuesAsText, isFalse);
      await ToolsMenu.open(tester);
      expect(label(), AisetEditorStrings.actionValuesAsText,
          reason: 'symmetric in the other direction too');
      expect(tester.takeException(), isNull);
    });
  });

  // -- U3-QB: the two quick buttons -----------------------------------------

  group('U3-QB the Expand/Collapse quick buttons (§15 + the §40 amendment)',
      () {
    testWidgets('U3-QB-01 the pair exists in the chrome, reaches the ≥44 floor '
        'IN FLOW on BOTH axes, and the paint stays SMALLER than '
        'the floor (condition 3; the HT-01 + HT-02 pair of '
        '`editor_row_hit_targets_test` restated for this control)',
        (tester) async {
      await pumpEditor(tester);
      expect(key(QuickRow.rowKey), findsOneWidget,
          reason: 'the pair has its own line in the toolbar chrome (§15)');

      for (final quickKey in QuickRow.keys) {
        final box = tester.getSize(key(quickKey));
        expect(box.width, greaterThanOrEqualTo(44),
            reason: '$quickKey hit width ${box.width} must reach the 44 px '
                'floor the amendment\'s condition 3 carries over from §40');
        expect(box.height, greaterThanOrEqualTo(44),
            reason: '$quickKey hit height ${box.height} must reach the floor');

        // THE NON-VACUITY HALF. `_MinHitTarget` grows the box IN FLOW;
        // a "44 px" that was only reported by `getSize`
        // (the OverflowBox / Stack-underlay shape ui-r1a rejected as
        // "a hit rect that exists on paper only") would pass the two
        // assertions above and fail U3-QB-02's margin tap. The paint
        // must stay smaller than the box, or the box would be
        // the paint and the margin tap would prove nothing.
        final painted = tester.getRect(find
            .descendant(of: key(quickKey), matching: find.byType(Text))
            .first);
        expect(painted.width, lessThan(box.width),
            reason: 'the glyph box is narrower than the hit box, so the '
                '$quickKey margin is genuinely transparent space');
        expect(painted.height, lessThan(box.height),
            reason: '…and shorter, on both axes (a chip resized to 44 would '
                'defeat AISET-8, which is HT-02\'s argument)');
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('U3-QB-02 DECISIVE: a tap in each button\'s TRANSPARENT MARGIN '
        'runs THAT button\'s command, and its render witness moves with it',
        (tester) async {
      final controller = await pumpEditor(tester);
      controller.collapseAll();
      await settle(tester);
      expect(key('row-title:/ui/volume'), findsNothing,
          reason: 'precondition: the tree is collapsed, so the expand '
              'witness below is a change and not a restatement');

      /// A point inside the hit box and OUTSIDE the paint,
      /// with the guard that makes the tap decisive: HT-03's
      /// precondition, restated. If the floor is removed the box
      /// collapses onto the glyph, `margin.dx < painted.left`
      /// stops being true, and the case fails for the right
      /// reason instead of tapping the ink and calling it a
      /// margin.
      Offset marginPoint(String quickKey) {
        final box = tester.getRect(key(quickKey));
        final painted = tester.getRect(find
            .descendant(of: key(quickKey), matching: find.byType(Text))
            .first);
        final point = Offset(box.left + 2, box.center.dy);
        expect(point.dx, lessThan(painted.left),
            reason: 'precondition: $quickKey\'s sample point is in the '
                'TRANSPARENT MARGIN, left of the painted glyph (box '
                'starts at ${box.left}, paint at ${painted.left}) — '
                'without this the tap would hit the ink and prove nothing '
                'about _MinHitTarget');
        return point;
      }

      await tester.tapAt(marginPoint('toolbar-expand-all'));
      await settle(tester);
      expect(controller.allExpanded, isTrue,
          reason: 'the MARGIN tap fired `expandAll` — the grown box is a live '
              'hit target, which is the one thing an OverflowBox fake '
              'cannot pass');
      expect(key('row-title:/ui/volume'), findsOneWidget,
          reason: 'and the tree really opened');

      await tester.tapAt(marginPoint('toolbar-collapse-all'));
      await settle(tester);
      expect(controller.allCollapsed, isTrue,
          reason: 'the second button\'s margin answers the same way');
      expect(key('row-title:/ui/volume'), findsNothing,
          reason: 'with its own render witness');
      expect(tester.takeException(), isNull);
    });

    testWidgets('U3-QB-03 the button and its menu twin leave the '
        'controller in the SAME state, for both commands (§15: "both pairs '
        'drive the SAME command, so they can never diverge")',
        (tester) async {
      final controller = await pumpEditor(tester);

      (bool, bool) state() =>
          (controller.allExpanded, controller.allCollapsed);

      // The button path, from a clean start.
      await tester.tap(key('toolbar-expand-all'), warnIfMissed: false);
      await settle(tester);
      final buttonExpand = state();
      await tester.tap(key('toolbar-collapse-all'), warnIfMissed: false);
      await settle(tester);
      final buttonCollapse = state();

      // The menu path, from the same starting state each time.
      controller.collapseAll();
      await settle(tester);
      await ToolsMenu.openAndTap(tester, 'view-expand-all');
      final menuExpand = state();
      await tester.tap(key('toolbar-expand-all'), warnIfMissed: false);
      await settle(tester);
      await ToolsMenu.openAndTap(tester, 'view-collapse-all');
      final menuCollapse = state();

      expect(buttonExpand, menuExpand,
          reason: 'expand: quick button and menu entry leave ONE state — both '
              'call `controller.expandAll()`, so no second copy of the logic '
              'exists to drift');
      expect(buttonCollapse, menuCollapse,
          reason: 'collapse: the same claim for the other pair');
      // NON-VACUITY: the shared values are the documented ones, so the two
      // comparisons above are not two equal-but-wrong pairs.
      expect(buttonExpand, (true, false), reason: 'expand-all leaves (true, false)');
      expect(buttonCollapse, (false, true),
          reason: 'collapse-all leaves (false, true)');
      expect(tester.takeException(), isNull);
    });

    testWidgets('U3-QB-04 both are keyboard tab stops and ENTER / SPACE '
        'activate them, with render witnesses (SPEC §20)', (tester) async {
      final controller = await pumpEditor(tester);

      /// The control's OWN focus node, read the way
      /// `editor_toolbar_keyboard_tb_test` reads it: `Focus.of` answers the
      /// nearest node EVEN FOR A POINTER-ONLY control, so a control with no
      /// keyboard path would look keyboard-operable. Walking to
      /// the first `Focus` ancestor INSIDE the control (stopping at the
      /// ambient `FocusScope`) is the honest predicate.
      FocusNode? ownNode(String keyName) {
        FocusNode? found;
        var insideControl = false;
        tester.element(key(keyName)).visitAncestorElements((Element ancestor) {
          final Widget widget = ancestor.widget;
          if (widget is FocusScope) return false;
          if (widget is Focus) {
            found = widget.focusNode;
            insideControl = true;
            return false;
          }
          return true;
        });
        return insideControl ? found : null;
      }

      for (final quickKey in QuickRow.keys) {
        final node = ownNode(quickKey);
        expect(node, isNotNull,
            reason: '$quickKey OWNS a Focus node (a `Focus` ancestor '
                'inside the control, not the ambient scope). Removing the '
                '`Focus` from the control dies HERE and in the ENTER/SPACE '
                'assertions below');
        expect(node!.canRequestFocus, isTrue, reason: '$quickKey accepts focus');
        expect(node.skipTraversal, isFalse,
            reason: '$quickKey is a member of the DEFAULT traversal, so Tab '
                'reaches a view command without a pointer');
        expect(node.debugLabel, quickKey,
            reason: 'the traversal stop NAMES its control — the property '
                'AF-03/AF-05 depend on for the chrome route');
      }

      ownNode('toolbar-expand-all')!.requestFocus();
      await settle(tester);
      expect(ownNode('toolbar-expand-all')!.hasFocus, isTrue,
          reason: 'precondition: the keyboard is really on the button');
      await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
      await settle(tester);
      expect(controller.allExpanded, isTrue,
          reason: 'ENTER fired `expandAll` with no pointer involved');
      expect(key('row-title:/ui/volume'), findsOneWidget,
          reason: 'and the keyboard path moved the render witness, so the '
              'assertion is not about a bit nobody reads');

      ownNode('toolbar-collapse-all')!.requestFocus();
      await settle(tester);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.space);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.space);
      await settle(tester);
      expect(controller.allCollapsed, isTrue, reason: 'SPACE fired `collapseAll`');
      expect(key('row-title:/ui/volume'), findsNothing,
          reason: 'the keyboard path is not cosmetic');
      expect(tester.takeException(), isNull);
    });

    testWidgets('U3-QB-05 the ONLY visible content is the localized TEXT '
        'glyph, the semantics name is the WORD (not the glyph), and no Material '
        'widget is involved (§40 amendment conditions 1 + 2)', (tester) async {
      await pumpEditor(tester);
      for (final quickKey in QuickRow.keys) {
        final texts =
            find.descendant(of: key(quickKey), matching: find.byType(Text));
        expect(texts, findsOneWidget,
            reason: '$quickKey paints exactly ONE visible thing: the glyph. An '
                'icon-only control with a hidden second word would '
                'be a different, unapproved shape');
        expect(tester.widget<Text>(texts.first).data,
            QuickRow.glyphOf(quickKey),
            reason: 'and it is the ARB TEXT glyph (`glyphExpandAll` / '
                '`glyphCollapseAll`): the shipped precedent of '
                '`glyphCopy` and the row `+`/`−`');

        // CONDITION 2, MEASURED AS AN ABSENCE: nothing in the control's
        // subtree can require Material or an icon font.
        expect(
            find
                .descendant(of: key(quickKey), matching: find.byWidgetPredicate(
                    (Widget widget) => widget.runtimeType.toString() == 'Icon' ||
                        widget.runtimeType.toString() == 'Image' ||
                        widget.runtimeType.toString() == 'Material'))
                .evaluate()
                .length,
            0,
            reason: 'no Icon/Image/Material widget renders $quickKey, so the '
                'library still renders bare (§17). This is the '
                'text-glyph branch the ruling chose; the amendment\'s icon '
                'branch stays unexercised on purpose');

        // The published NAME, read off the Semantics WIDGET (the
        // `publishedHint` idiom): `getSemantics` returns the
        // MERGED node, whose label also carries the descendant glyph text and
        // so could not distinguish "the hint" from "hint + glyph".
        final properties = quickSemantics(tester, quickKey);
        expect(properties.label, QuickRow.hintOf(quickKey),
            reason: 'the accessible name is the WORD. A screen-reader user gets '
                'the text with NO pointer gesture and NO hover '
                '(condition 1)');
        expect(properties.label, isNot(QuickRow.glyphOf(quickKey)),
            reason: 'NON-VACUITY: the name is not the glyph it paints, so the '
                'assertion above is about a genuinely separate surface');
        expect(properties.button, isTrue, reason: '$quickKey announces as a button');
        // 'ALWAYS ENABLED' (§15) IS A TYPE FACT HERE, AND THE CASE
        // SAYS SO HONESTLY: `_TapArea` takes a NON-NULLABLE `onTap`
        // and publishes `Semantics(button:, label:)` with no
        // `enabled:` at all, because the class has no disabled shape
        // (`_FlatButton`, `_ToolbarButton` and the seam's
        // rows are the ones that render `enabled: false` for a
        // `null` callback). So `properties.enabled` is null
        // BY DESIGN — asserting `isTrue` there would be a claim about
        // a flag the shipped control class never sets. The real
        // statement of availability is that the control carries a TAP
        // action and that pressing it works: U3-A11Y-02 reads
        // the tap action, and U3-QB-02/03/04 tap and key-activate both
        // buttons with the controller state as the witness.
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('U3-QB-06 HOVER shows the same resource the semantics label '
        'carries (§40 amendment condition 1, the pointer half)', (tester) async {
      await pumpEditor(tester);
      final hovers = _Hovers(tester);
      await hovers.at(key('toolbar-expand-all'));
      final bubble = key('chrome-tip');
      expect(bubble, findsOneWidget,
          reason: 'precondition: the bubble IS open, or a text comparison below '
              'would read an absence and pass vacuously');
      expect(
          tester
              .widget<Text>(
                  find.descendant(of: bubble, matching: find.byType(Text)).first)
              .data,
          expandHint,
          reason: 'the tooltip text IS `hintExpandAll` — the one resource the '
              'semantics label (U3-QB-05) and the menu hint (U3-DUP-01) publish, '
              'so "what a reader hears" and "what a hover shows" are the same '
              'string by construction');
      await hovers.away();
      expect(bubble, findsNothing, reason: 'the bubble leaves with the pointer');
      expect(tester.takeException(), isNull);
    });

    testWidgets('U3-QB-07 a HELD PRESS (long press) shows the same word '
        '(condition 1\'s touch half: the text is reachable on a device with no '
        'hover at all)', (tester) async {
      await pumpEditor(tester);
      final gesture =
          await tester.startGesture(tester.getCenter(key('toolbar-collapse-all')));
      await tester.pump(kLongPressTimeout + const Duration(milliseconds: 20));
      final bubble = key('chrome-tip');
      expect(bubble, findsOneWidget,
          reason: 'precondition: the press is held past the long-press deadline, '
              'so the bubble is mounted');
      expect(
          tester
              .widget<Text>(
                  find.descendant(of: bubble, matching: find.byType(Text)).first)
              .data,
          collapseHint,
          reason: 'and it shows `hintCollapseAll`, the same resource as the menu '
              'entry and the semantics node');
      await gesture.up();
      await gesture.removePointer();
      await settle(tester);
      expect(tester.takeException(), isNull);
    });
  });

  // -- U3-DUP: one resource, three surfaces ---------------------------------

  group('U3-DUP the duplicate surfaces cannot drift (§40 amendment, condition '
      '1\'s anti-drift duty)', () {
    testWidgets('U3-DUP-01 the menu entry\'s published hint, the quick button\'s '
        'published semantics label and the ARB golden are ONE string for each '
        'duplicated command — and the glyph is a DIFFERENT resource from '
        'that string', (tester) async {
      await pumpEditor(tester);
      await ToolsMenu.open(tester);
      ToolsMenu.expectOpen(tester);

      for (final quickKey in QuickRow.keys) {
        final menuEntry = QuickRow.menuEntryOf(quickKey);
        final menuHint = ToolsMenu.entrySemantics(tester, menuEntry);
        final buttonLabel = quickSemantics(tester, quickKey).label;
        final golden = QuickRow.hintOf(quickKey);

        expect(menuHint, golden, reason: '$menuEntry publishes the ARB resource');
        expect(buttonLabel, golden,
            reason: '$quickKey publishes the SAME resource');
        expect(menuHint, buttonLabel,
            reason: 'ONE resource, THREE surfaces (menu hint, button '
                'semantics, button tooltip — U3-QB-06/07): the amendment\'s '
                'anti-drift condition. Swapping the string on EITHER '
                'surface dies HERE');
      }

      // The three-way identity above is an identity over TWO DIFFERENT
      // strings: the word and the glyph. If a build made the
      // semantics label the glyph, every assertion above would still pass — so
      // this pins the distinction.
      expect(QuickRow.glyphOf('toolbar-expand-all'),
          isNot(QuickRow.hintOf('toolbar-expand-all')),
          reason: 'the glyph is not a second copy of the sentence');
      expect(ToolsMenu.labelOf('view-expand-all'),
          isNot(QuickRow.glyphOf('toolbar-expand-all')),
          reason: 'and the menu\'s WORD is not the button\'s glyph either: what '
              'is duplicated is the COMMAND, not the presentation');
      expect(tester.takeException(), isNull);
    });
  });

  // -- U3-DIRTY: view commands are not draft-gated --------------------------

  group('U3-DIRTY the four entries and both buttons work on a DIRTY draft (§15: '
      'read-only view commands)', () {
    testWidgets('U3-DIRTY-01 with a staged operation every one of the six stays '
        'ENABLED and FUNCTIONAL, the draft survives, and §8\'s raw-source EDIT '
        'guard still refuses (the contrast is asserted, not implied)',
        (tester) async {
      final controller = await pumpEditor(tester);
      await controller.stageOperation(const AisetOperation(
          kind: AisetOperationKind.set, path: '/ui/volume', valueText: '7'));
      await settle(tester);
      expect(controller.isDirty, isTrue, reason: 'precondition: a draft is staged');
      expect(key('toolbar-dirty'), findsOneWidget,
          reason: 'and the chrome shows it, so this is the state a user is '
              'really in');

      await ToolsMenu.open(tester);
      for (final entryKey in ToolsMenu.viewEntryKeys) {
        expect(ToolsMenu.entryEnabled(tester, entryKey), isTrue,
            reason: '$entryKey is not draft-gated: it changes how the document '
                'is SHOWN, never what is stored (unlike the §8 raw source '
                'EDITOR, which §8 refuses while a draft is staged)');
      }
      await ToolsMenu.tapEntry(tester, 'view-show-absent');
      expect(controller.showAbsent, isTrue,
          reason: '"enabled" means FUNCTIONAL: the tap landed and the '
              'command ran with the draft staged');
      expect(key('row-title:/extra'), findsOneWidget,
          reason: 'with its render witness, on the dirty document');

      // The buttons are ENABLED on a dirty draft —
      // proved the way this control class makes enablement
      // observable (see U3-QB-05's note: `_TapArea`
      // has no disabled shape and sets no `enabled` flag): the
      // announcement keeps its TAP action and the press
      // actually runs the command below.
      for (final quickKey in QuickRow.keys) {
        final data = tester.getSemantics(key(quickKey)).getSemanticsData();
        expect(data.actions & SemanticsAction.tap.index, isNot(0),
            reason: '$quickKey still offers its tap action with a '
                'staged draft: a view command is never dimmed by §15');
      }
      await tester.tap(key('toolbar-collapse-all'), warnIfMissed: false);
      await settle(tester);
      expect(controller.allCollapsed, isTrue,
          reason: 'the quick button runs its command with a draft staged');
      expect(controller.isDirty, isTrue,
          reason: 'AND THE DRAFT SURVIVED: a view command that silently discarded '
              'staged work would be the worst bug in this group, so it is '
              'asserted rather than assumed');
      expect(key('row-title:/ui/volume'), findsNothing,
          reason: 'and the collapse was visible even with the staged '
              '/ui/volume echo elsewhere in the tree');

      // THE CONTRASTING HALF: the one command in this
      // neighbourhood that WRITES the document keeps its §8 gate.
      // `editor_raw_source_test` R3-07 owns that contract in full (message +
      // read-only body + the refusal path); the claim here is only
      // that this round moved no gate, so the check is the observable
      // consequence on the same dirty document.
      await ToolsMenu.openAndTap(tester, 'toolbar-source');
      expect(key('source-panel'), findsOneWidget,
          reason: 'Source OPENS: reading the raw text is not gated '
              '(§8 guards only the EDIT path)');
      expect(tester.widget<EditableText>(key('source-body')).readOnly, isTrue,
          reason: 'and its body is STILL read-only with a staged draft — §8\'s '
              'guard is untouched by ui-3');
      expect(tester.takeException(), isNull);
    });
  });

  // -- U3-ROW: the placement ruling, enforced ----------------------------

  group('U3-ROW the pair has its OWN line and never joins §7\'s measured run',
      () {
    testWidgets('U3-ROW-01 the quick row is OUTSIDE the command `Wrap`, sits on '
        'its own line under the run, does NOT take the shared width, '
        'and §7\'s run still holds EXACTLY six measured controls (so §15\'s '
        'placement is a test-enforced contract)', (tester) async {
      await pumpEditor(tester, width: 1600);

      // THE RUN\'S MEMBERSHIP, measured from the widget the
      // equal-width arithmetic is performed over. This is the assertion that
      // turns red the moment anyone appends the pair to
      // `_ToolbarRow.controls` — which would either stretch two
      // glyphs to the group width (243 px at the shipped scale, finding
      // UIR4-M4) or re-measure all six and move TT-02/TT-03\'s numbers.
      final runWrap =
          find.ancestor(of: key('toolbar-tools'), matching: find.byType(Wrap));
      expect(runWrap, findsOneWidget,
          reason: 'precondition: §7\'s six controls share exactly one Wrap');
      expect(tester.widget<Wrap>(runWrap).children.length, 6,
          reason: 'SIX, not eight — the quick pair is not in the measured run');
      for (final name in ToolbarRow.keys) {
        expect(find.descendant(of: runWrap, matching: key(name)).evaluate().length,
            1,
            reason: 'the Wrap holds $name');
      }
      for (final quickKey in QuickRow.keys) {
        expect(find.descendant(of: runWrap, matching: key(quickKey)), findsNothing,
            reason: '$quickKey is NOT a child of the measured run, so it cannot '
                'enter the equal-width arithmetic at all');
      }

      // THE SIX ARE STILL ONE WIDTH, independently of the new line.
      final widths = <double>[
        for (final name in ToolbarRow.keys) tester.getSize(key(name)).width
      ];
      expect(widths.toSet(), hasLength(1),
          reason: 'TT-02/TT-03\'s equal-width law survives the new line: $widths');

      // AND THE PAIR ARE NOT AT THAT WIDTH: a quick command is a
      // density-token-sized square, not a stretched label box.
      for (final quickKey in QuickRow.keys) {
        expect(tester.getSize(key(quickKey)).width, lessThan(widths.first - 1.0),
            reason: '$quickKey is a SMALL square, i.e. the pair really bypassed '
                'the shared-width floor instead of riding it');
      }

      // ITS OWN LINE, UNDER THE RUN AND ABOVE THE FIELD BAR.
      final toolsBottom = tester.getRect(key('toolbar-tools')).bottom;
      final quickRect = tester.getRect(key(QuickRow.rowKey));
      expect(quickRect.top, greaterThanOrEqualTo(toolsBottom - 0.01),
          reason: 'the quick line is BELOW the command run it duplicates, not in '
              'the same measured group');
      expect(quickRect.bottom,
          lessThanOrEqualTo(tester.getRect(key('search-field')).top + 0.01),
          reason: 'and above the search field: the pair lives in the toolbar '
              'chrome (§15), which is exactly the reserve ladder\'s '
              'uncapped rows');

      // RIGHT-BIASED, the mechanism §7 chose for the run and §4 for the
      // row-action chips.
      final form = tester.getRect(key('aiset-editor-tree'));
      expect(quickRect.right, closeTo(form.right - 8.0, 0.01),
          reason: 'the line hugs the form\'s content right edge (spacing.edge = 8), '
              'mirroring the run above it');
      expect(tester.takeException(), isNull);
    });

    testWidgets('U3-ROW-02 the line costs EXACTLY 44 px of Wrap plus a 1 px '
        'micro offset — i.e. the 45 px per-cell chrome growth the 63-cell '
        'reserve ledger records — at every width and scalar measured there',
        (tester) async {
      for (final width in const <double>[360, 500, 840, 1280]) {
        for (final scale in const <double>[1.0, 2.0, 3.0]) {
          tester.view.physicalSize = Size(width, 12000);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          final controller = await openRenderController();
          await tester.pumpWidget(MediaQuery(
            data: MediaQueryData.fromView(tester.view)
                .copyWith(textScaler: TextScaler.linear(scale)),
            child: AisetEditor(controller: controller),
          ));
          await tester.pump();
          await settle(tester);
          final tag = '${width.toInt()} px at $scale×';

          // The row's own box. What the reserve budgets is the
          // toolbar Column plus the field bar, so the
          // figure this case pins is the constant the 63-cell ledger
          // reconciles against: 44 px of line plus the 1 px
          // `spacing.micro` the padding above it adds.
          final row = tester.getSize(key(QuickRow.rowKey));
          expect(row.height, 44.0,
              reason: 'the line itself is the 44 px hit floor: the 1 px '
                  '`spacing.micro` offset sits on the PADDING above it, so '
                  'the chrome the reserve sees grows by 45 px per cell '
                  '(the ledger\'s figure). $tag measured $row');
          for (final quickKey in QuickRow.keys) {
            expect(tester.getSize(key(quickKey)), const Size(44, 44),
                reason: '$quickKey stays a 44 px in-flow box at $tag: the floor '
                    'is an absolute touch floor, not a text-scalar proportion '
                    '(_MinHitTarget\'s ConstrainedBox), which is why the '
                    'growth is a constant and not a staircase');
          }
          expect(tester.takeException(), isNull, reason: 'on $tag');
        }
      }
    });
  });

  // -- U3-A11Y: the announcement contract -----------------------------------

  group('U3-A11Y the pair does not double-announce and is named at rest', () {
    testWidgets('U3-A11Y-01 each button announces its hint EXACTLY ONCE with the '
        'tip open (the HLP-05 idiom: the bubble must not add a second copy of a '
        'string the control already publishes)', (tester) async {
      final handle = tester.ensureSemantics();
      await pumpEditor(tester);
      final hovers = _Hovers(tester);
      final closed = _announcedTexts(tester);
      expect(_mentions(closed, expandHint), 1,
          reason: 'precondition: the hint is published ONCE at rest, so "still '
              'once" is a measurement and not a comparison of two zeroes');

      await hovers.at(key('toolbar-expand-all'));
      expect(key('chrome-tip'), findsOneWidget,
          reason: 'precondition: the bubble IS open while the set is re-read');
      final open = _announcedTexts(tester);
      expect(_mentions(open, expandHint), 1,
          reason: 'the bubble adds NO second announcement: §40\'s help reaches a '
              'reader once, through the control');
      expect(open.toSet(), closed.toSet(),
          reason: 'and nothing else appeared either — a tip leaking a semantics '
              'node into the tree would surface here');
      await hovers.away();
      handle.dispose();
      expect(tester.takeException(), isNull);
    });

    testWidgets('U3-A11Y-02 a screen-reader name exists with NO hover and no '
        'press at all (condition 1\'s "even when nothing is hovered or pressed"), '
        'the node offers a TAP, and no long-press interaction is invented',
        (tester) async {
      final handle = tester.ensureSemantics();
      await pumpEditor(tester);
      // NO pointer has ever entered this tree: every read below is the state
      // AT REST, which is exactly what the amendment's condition 1 requires.
      for (final quickKey in QuickRow.keys) {
        final data = tester.getSemantics(key(quickKey)).getSemanticsData();
        expect(data.label, contains(QuickRow.hintOf(quickKey)),
            reason: '$quickKey\'s merged announcement carries the WORD with no '
                'gesture at all — the difference between the amendment\'s narrow '
                'exception and a plain icon-only control that hides its meaning');
        expect(data.actions & SemanticsAction.tap.index, isNot(0),
            reason: 'and it is tappable through the accessibility tree '
                '(`SemanticsData.hasAction` is the shape; `hasFlag`/`hasTapAction` '
                'live on the node, not on the data — the API trap this '
                'suite family already recorded)');
        expect(data.actions & SemanticsAction.longPress.index, 0,
            reason: 'the tip mechanism must NOT add a long-press interaction to a '
                'button that has none: the `excludeFromSemantics` claim '
                '`editor_chrome_tooltip_test` HLP-05 makes for the shipped '
                'controls, restated for this pair. Without it a screen '
                'reader would offer a long press on a glyph '
                'button that only ever taps');
      }
      handle.dispose();
      expect(tester.takeException(), isNull);
    });
  });

  // -- U3-TXT: values-as-text, honestly -------------------------------------

  group('U3-TXT the values-as-text view (SPEC.md amendment 15)', () {
    testWidgets('U3-TXT-01 FINDING UI3-F2, PINNED AS A MEASURED FACT: on the '
        'shipped fixture the toggle changes NO painted value, because '
        '`_renderLeafValue` consults the flag only in the storedValue branch AND '
        'only where stored ≠ effective', (tester) async {
      final controller = await pumpEditor(tester);
      final before = _allValueTexts(tester);
      expect(before.length, greaterThan(6),
          reason: 'precondition: the tree paints value rows to compare '
              '(${before.length})');
      // ANTI-VACUITY: the census must hold READABLE TEXT on every
      // entry. Without this the equality below could be an
      // equality between two snapshots of nothing, which is the
      // failure mode the `?? ''` in this helper used to have.
      expect(_blankValueTexts(before), isEmpty,
          reason: 'precondition: every captured `row-value:` entry carries '
              'text, so `after == before` below is a statement about real '
              'painted values: ${_blankValueTexts(before)}');

      controller.valuesAsText = true;
      await tester.pump();
      final after = _allValueTexts(tester);

      // THE HONEST STATEMENT, NOT AN EXCUSE. The affordance works:
      // U3-TXT-02 renders the difference the moment the two value views
      // diverge, and U3-MNU-06 flips the label and the state. What
      // this case pins is the SCOPE of the visible effect, so no later
      // round can claim "the values-as-text view was verified on the default
      // document": on this fixture every leaf state (absent, explicit
      // null, false, 0, empty string, defaulted, template,
      // secret, container) returns from `_renderLeafValue` BEFORE the flag is
      // read, and the two `storedValue` rows that do reach it have
      // stored == effective, so the branch selects identical text.
      expect(after, before,
          reason: 'finding UI3-F2: identical rendering. Differences: '
              '${_diffs(before, after)}');
      // And the flag really flipped — so the equality
      // above is a statement about RENDERING reachability, not a test that
      // silently measured a setter nobody called.
      expect(controller.valuesAsText, isTrue);
      expect(tester.takeException(), isNull);
    });

    testWidgets('U3-TXT-02 WHERE stored ≠ effective the toggle REALLY changes the '
        'rendering: the value column shows the placeholder TOKEN instead of the '
        'resolved value (amendment 15\'s own wording), and flips back',
        (tester) async {
      final controller = await pumpPlaceholderEditor(tester);
      expect(controller.valuesAsText, isFalse);
      expect(valueText(tester, '/c'), '"prefix-resolved-text"',
          reason: 'precondition: the EFFECTIVE text — the substituted value — '
              'is what the field view renders');

      // THE ANTI-VACUITY PRECONDITION FOR THE DIFFERENCE ITSELF
      // (probe P5[a]'s witness, raised from one key to the whole census).
      // The clause below used to rest on `valueText(tester, '/c')` alone, so a
      // helper that captured nothing could still leave THIS case
      // green by accident elsewhere. Now the census must be non-blank and
      // the SET of keys the flag moves must be non-empty and must
      // contain the placeholder witness.
      final censusBefore = _allValueTexts(tester);
      expect(_blankValueTexts(censusBefore), isEmpty,
          reason: 'precondition: the placeholder fixture paints '
              'readable text on every captured row: ${_blankValueTexts(censusBefore)}');

      controller.valuesAsText = true;
      await tester.pump();
      expect(valueText(tester, '/c'), '"prefix-\${PROBE_VAR}"',
          reason: 'RENDER WITNESS: the column now shows the STORED token. '
              '`bindings.dart`\'s amendment-15 branch '
              '(`valuesAsText && row.inStored && !isMissing(row.stored)`) is '
              'reached and does what the specification says, so the toggle is '
              'not decorative');

      final censusAfter = _allValueTexts(tester);
      final moved = _diffKeys(censusBefore, censusAfter);
      expect(moved, isNotEmpty,
          reason: 'precondition: the flag moves at least one painted '
              'value on this fixture — an empty difference set here would '
              'make the whole case a measurement of nothing');
      expect(moved, contains('row-value:/c'),
          reason: 'and the one it moves IS the placeholder witness '
              '(stored token ≠ resolved value): $moved');

      controller.valuesAsText = false;
      await tester.pump();
      expect(valueText(tester, '/c'), '"prefix-resolved-text"',
          reason: 'and it is symmetric: the field view comes back');
      expect(tester.takeException(), isNull);
    });

    testWidgets('U3-TXT-03 the MENU ENTRY is a real path to that render '
        'effect, in both directions (the toggle is not wired to a flag nothing '
        'consumes)', (tester) async {
      final controller = await pumpPlaceholderEditor(tester);
      await ToolsMenu.openAndTap(tester, 'view-values-as-text');
      expect(controller.valuesAsText, isTrue);
      expect(valueText(tester, '/c'), '"prefix-\${PROBE_VAR}"',
          reason: 'the entry reaches the render effect, not only the bit');
      await ToolsMenu.openAndTap(tester, 'view-values-as-text');
      expect(controller.valuesAsText, isFalse);
      expect(valueText(tester, '/c'), '"prefix-resolved-text"',
          reason: 'and the way back through the same entry');
      expect(tester.takeException(), isNull);
    });

    // THIS CASE EXISTS BECAUSE A MUTATION EXPOSED THE GAP IT CLOSES. The
    // census helper used to write `widget.data ?? ''`, which cannot be
    // distinguished from "the row paints nothing". Proven on the pristine
    // file: mutation MUT-B01b replaced the captured value with a
    // constant `''` — exactly the collapse the `?? ''` performs
    // whenever an entry has no `data` — and U3-TXT-01 stayed GREEN
    // (flutter's own rc=0). That is a vacuous comparison, and the
    // assertions below are what make it impossible: they pin the
    // helper to the TEXT THE ROWS REALLY PAINT.
    testWidgets('U3-TXT-04 ANTI-VACUITY OF THE CENSUS ITSELF: the helper reports '
        'the text the value rows really paint (named rows against the golden '
        'resource), so U3-TXT-01\'s "nothing changed" is a '
        'statement about real values and not about an all-empty snapshot',
        (tester) async {
      await pumpEditor(tester);
      final census = _allValueTexts(tester);

      // The helper must see the whole painted value column, and no
      // entry of it may be blank — a blank entry is exactly the
      // shape the old `?? ''` produced for a row it could not read.
      expect(census.length, greaterThan(6),
          reason: 'the fixture paints a value row per leaf; a census '
              'that sees fewer has stopped measuring (${census.length})');
      expect(_blankValueTexts(census), isEmpty,
          reason: 'every captured row must carry text: '
              '${_blankValueTexts(census)}');

      // FIDELITY, read off the golden resource rather than a
      // retyped sentence: a helper that returned one constant string for
      // every row dies here, in both directions.
      expect(census['row-value:/ui/volume'], AisetEditorStrings.leafZero,
          reason: 'a zero leaf renders the zero caption, not the empty string');
      expect(census['row-value:/ui/voice'], AisetEditorStrings.leafExplicitNull,
          reason: 'an explicit-null leaf renders its own caption');
      expect(census['row-value:/ui/sound'], AisetEditorStrings.leafFalse,
          reason: 'a false leaf is distinguishable from absence');
      expect(census['row-value:/api/host'], AisetEditorStrings.leafEmptyString,
          reason: 'the REAL empty string renders as the quoted pair — '
              'which is precisely the value `?? \'\'` would have made '
              'indistinguishable from a row nobody read');
      expect(census['row-value:/pinned'], '"fixed"',
          reason: 'a stored string keeps its quotes: the census carries the '
              'painted text, not a normalisation of it');

      // DISTINCTNESS: six different leaf states on this fixture, so a
      // census that collapsed them to one token cannot hold six
      // different values.
      expect(census.values.whereType<String>().toSet().length,
          greaterThanOrEqualTo(6),
          reason: 'the fixture is chosen so the value column holds many '
              'distinct renderings; a collapsed census is the '
              'vacuity this case forbids');
      expect(tester.takeException(), isNull);
    });
  });

  // -- U3-EXP: the consumption model, stated rather than assumed -------------

  group('U3-EXP how the tree consumes the two hints (§15\'s one-command '
      'promise, and finding UI3-F1\'s boundary)', () {
    // BOTH PATHS ARE MEASURED FROM THEIR OWN FRESH PUMP, AND THAT IS A
    // DERIVATION, NOT STYLE: the tree consumes the hint on a
    // TRANSITION (`aiset_editor.dart` `_syncExpansionHints`), so a second
    // `expandAll` while `allExpanded` is ALREADY true re-opens nothing
    // (finding UI3-F1, pinned by U3-EXP-02). Reusing ONE editor for both
    // paths would therefore have made the second path measure UI3-F1
    // instead of the duplicate's equivalence — which is exactly what this
    // case did on its first run, and why it is two pumps now.
    testWidgets('U3-EXP-01 the quick button and the menu entry each re-open '
        'a container the user collapsed BY HAND, from the same '
        'starting state (one command, two affordances, §15)', (tester) async {
      /// The shared scenario: a freshly pumped editor whose `/ui`
      /// container has been collapsed BY HAND, i.e. the state a
      /// reader is in when they reach for "Expand all".
      Future<AisetEditorController> collapsedByHand(WidgetTester tester) async {
        final controller = await pumpEditor(tester);
        expect(controller.allExpanded, isFalse,
            reason: 'precondition: the hint starts unset, so either path '
                'produces the transition the tree consumes');
        expect(key('row-toggle:/ui'), findsOneWidget,
            reason: 'precondition: /ui is a container row with its shipped `+`/`−` '
                'toggle');
        await tester.tap(key('row-toggle:/ui'), warnIfMissed: false);
        await settle(tester);
        expect(key('row-title:/ui/volume'), findsNothing,
            reason: 'the manual collapse hid the children');
        return controller;
      }

      // Path 1: the quick button.
      final buttonController = await collapsedByHand(tester);
      await tester.tap(key('toolbar-expand-all'), warnIfMissed: false);
      await settle(tester);
      final byButton = (
        key('row-title:/ui/volume').evaluate().isNotEmpty,
        buttonController.allExpanded,
      );

      // Path 2: the menu entry, on its own fresh pump.
      final menuController = await collapsedByHand(tester);
      await ToolsMenu.openAndTap(tester, 'view-expand-all');
      await settle(tester);
      final byMenu = (
        key('row-title:/ui/volume').evaluate().isNotEmpty,
        menuController.allExpanded,
      );

      expect(byButton, (true, true),
          reason: 'report2/AISET-6\'s promise through the QUICK BUTTON: the '
              'manually collapsed container is open again and the hint is set');
      expect(byMenu, byButton,
          reason: 'the MENU ENTRY leaves the SAME rendered and controller state — '
              'the duplicate pair drives one command and cannot diverge (§15)');
      expect(tester.takeException(), isNull);
    });

    testWidgets('U3-EXP-02 FINDING UI3-F1, PINNED AS A MEASURED FACT: the '
        'consumption model is edge-triggered on a hint TRANSITION, so a repeat '
        '`expandAll` with no intervening `collapseAll` does NOT re-open a '
        'container the user closed afterwards', (tester) async {
      final controller = await pumpEditor(tester);
      controller.expandAll();
      await settle(tester);
      expect(key('row-title:/ui/volume'), findsOneWidget,
          reason: 'precondition: expanded');

      // A manual collapse while the hint is ALREADY `allExpanded`: the flag
      // cannot transition again, so `_syncExpansionHints` does not reset the
      // editor's `_collapsed` layer.
      await tester.tap(key('row-toggle:/ui'), warnIfMissed: false);
      await settle(tester);
      expect(key('row-title:/ui/volume'), findsNothing, reason: 'closed by hand');

      controller.expandAll();
      await settle(tester);
      expect(controller.allExpanded, isTrue,
          reason: 'the controller did its documented part');
      expect(key('row-title:/ui/volume'), findsNothing,
          reason: 'finding UI3-F1: the row STAYS closed, because a repeat '
              '`expandAll` is a no-op TRANSITION for '
              '`aiset_editor.dart`\'s `_syncExpansionHints`. '
              'The FIRST press after a collapse works (U3-EXP-01, U3-MNU-03), '
              'and Collapse all → Expand all recovers. This is the PRE-EXISTING '
              'consumption model, not the wiring this round added — the brief '
              'forbids extending the controller — so the round ships the '
              'affordance and pins exactly what it does. Reported with the file '
              'and mechanism named for the coordinator to decide');

      // The recovery path is real and is asserted, so the finding
      // above documents a boundary rather than a dead end.
      controller.collapseAll();
      await settle(tester);
      controller.expandAll();
      await settle(tester);
      expect(key('row-title:/ui/volume'), findsOneWidget,
          reason: 'collapse-all then expand-all DOES re-open: the transition '
              'fires, so a user is never stuck behind UI3-F1');
      expect(tester.takeException(), isNull);
    });
  });

  // -- U3-HOST: both seam paths ---------------------------------------------

  group('U3-HOST the nine entries and the pair work on the host-route path too '
      '(§2\'s other floating mode)', () {
    testWidgets('U3-HOST-01 under a Navigator host the menu is a ROUTE, all nine '
        'entries are present there, and a view command through it still renders; '
        'the quick line is chrome on this path as well', (tester) async {
      final controller = await pumpMaterialHost(tester);
      expect(key(QuickRow.rowKey), findsOneWidget,
          reason: 'the quick line is toolbar chrome, not an artifact of the '
              'theatre path: it is there under a Material host too');
      await ToolsMenu.open(tester);
      ToolsMenu.expectOpen(tester);
      expect(key('chrome-scrim:toolbar-tools'), findsNothing,
          reason: 'path 1 uses the ROUTE barrier the SDK owns (§7), so the nine '
              'rows asserted by `expectOpen` are mounted on a host route');
      await ToolsMenu.tapEntry(tester, 'view-collapse-all');
      expect(controller.allCollapsed, isTrue,
          reason: 'the command runs from a route-mounted menu as well as from '
              'the theatre');
      expect(key('row-title:/ui/volume'), findsNothing,
          reason: 'with its render witness on the host path');
      expect(tester.takeException(), isNull);
    });

    testWidgets('U3-HOST-02 the §40 amendment\'s condition 2 in its strict '
        'form: with NO Overlay theatre reachable at all, the '
        'controls still render as text, still work, and install no tip rather '
        'than throwing', (tester) async {
      tester.view.physicalSize = const Size(1280, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      // NOT the editor: `AisetEditor` always installs its own theatre via
      // `ensureHostBasics`, so only a hand-built theatre-less tree can
      // prove the GATE rather than the editor's accident. The control class
      // is `_TapArea` + a `Text` glyph, and that is what is pumped
      // here — the same composition the toolbar
      // uses, driven through `AisetChromeTip.attach`'s own entry point.
      var taps = 0;
      await tester.pumpWidget(Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
          child: Builder(
            builder: (BuildContext context) {
              expect(Overlay.maybeOf(context), isNull,
                  reason: 'precondition: this really is a theatre-less tree');
              return AisetChromeTip.attach(
                context,
                tip: expandHint,
                debugName: 'toolbar-expand-all',
                child: Semantics(
                  key: const ValueKey<String>('probe-expand-all'),
                  button: true,
                  enabled: true,
                  label: expandHint,
                  child: GestureDetector(
                    onTap: () => taps++,
                    child: const SizedBox(
                        width: 16, height: 16, child: Text('\u229e')),
                  ),
                ),
              );
            },
          ),
        ),
      ));
      await tester.pump();
      expect(key('probe-expand-all'), findsOneWidget,
          reason: 'the glyph control renders with no theatre: a text glyph '
              'needs no icon font and no Material (§17), which is what '
              'condition 2 actually protects');
      expect(find.byType(MouseRegion), findsNothing,
          reason: 'and `AisetChromeTip.attach` DECLINED to install anything — the '
              'documented degradation is "nothing", not a bubble that cannot '
              'paint');
      expect(key('chrome-tip'), findsNothing, reason: 'no bubble can appear');
      await tester.tap(key('probe-expand-all'));
      await settle(tester);
      expect(taps, 1, reason: 'the control still WORKS: the missing '
          'theatre costs the bubble and nothing else');

      // CONDITION 1 HOLDS EVEN WHEN THE TOOLTIP CANNOT. This is the
      // sharpest reading of the amendment and the only reason the
      // degradation above is acceptable rather than a §40 breach: with no
      // theatre there is NO bubble at all, so the word must
      // still reach a reader through the accessibility tree.
      final handle = tester.ensureSemantics();
      final data =
          tester.getSemantics(key('probe-expand-all')).getSemanticsData();
      expect(data.label, contains(expandHint),
          reason: 'with the tooltip mechanism entirely unavailable, '
              'the accessible name is still the word — so an icon-only control '
              'never depends on the pointer path to be legible');
      handle.dispose();
      expect(tester.takeException(), isNull,
          reason: 'the gate runs before any wrapper, so a bare host pays no '
              'recognizer, no timer and no throw');
    });
  });
}

// -- helpers -----------------------------------------------------------------

/// A Material-chrome host of the editor at ZERO deprecations: the idiom
/// `chrome_presentation_seam_test.dart` proves and
/// `editor_toolbar_tools_menu_test.dart` reuses, where
/// `GlobalMaterialLocalizations.delegate` carries the
/// `MaterialLocalizations`-TYPED chrome the seam probes for WITHOUT this file
/// importing `package:flutter/material.dart` (the baseline-26 rule).
Future<AisetEditorController> pumpMaterialHost(WidgetTester tester,
    {double width = 1280, double height = 1400}) async {
  tester.view.physicalSize = Size(width, height);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final controller = await openRenderController();
  await tester.pumpWidget(MediaQuery(
    data: MediaQueryData.fromView(tester.view),
    child: Localizations(
      locale: const Locale('en'),
      delegates: const <LocalizationsDelegate<dynamic>>[
        DefaultWidgetsLocalizations.delegate,
        ...AppLocalizations.localizationsDelegates,
      ],
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: Navigator(
          onGenerateRoute: (_) => PageRouteBuilder<void>(
            pageBuilder: (context, _, _) =>
                ensureHostBasics(AisetEditor(controller: controller)),
          ),
        ),
      ),
    ),
  ));
  await tester.pump();
  for (var i = 0; i < 6; i++) {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
  }
  return controller;
}

/// ONE pointer for the whole case (the harness rule: a second mouse in one
/// test fights the first over hover state), the
/// `editor_chrome_tooltip_test.dart` `_Hovers` idiom restated locally because
/// that suite's copy is private to it.
class _Hovers {
  _Hovers(this.tester);

  final WidgetTester tester;
  TestGesture? _pointer;

  Future<TestGesture> _acquire() async {
    if (_pointer != null) return _pointer!;
    final TestGesture g =
        await tester.createGesture(kind: PointerDeviceKind.mouse);
    _pointer = g;
    addTearDown(() async {
      await g.removePointer();
      await tester.pump();
    });
    await g.addPointer(location: const Offset(2, 2));
    await tester.pump();
    return g;
  }

  /// Park the pointer on [finder] and drain the dwell.
  Future<void> at(Finder finder,
      {Duration wait = const Duration(milliseconds: 300)}) async {
    final TestGesture g = await _acquire();
    await g.moveTo(tester.getCenter(finder));
    await tester.pump();
    await tester.pump(wait);
  }

  /// Move the pointer off every control and let the exit grace elapse.
  Future<void> away() async {
    final TestGesture g = _pointer!;
    await g.moveTo(const Offset(2, 2));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }
}

/// Every announced text of the live semantics trees (label, value and tooltip
/// of every node, including the tip's own Overlay owner) — the HLP-05 census.
List<String> _announcedTexts(WidgetTester tester) {
  final List<String> texts = <String>[];
  void collect(PipelineOwner owner) {
    final SemanticsNode? root = owner.semanticsOwner?.rootSemanticsNode;
    if (root != null) {
      void down(SemanticsNode node) {
        final SemanticsData data = node.getSemanticsData();
        for (final String s in <String>[data.label, data.value, data.tooltip]) {
          if (s.isNotEmpty) texts.add(s);
        }
        node.visitChildren((SemanticsNode child) {
          down(child);
          return true;
        });
      }

      down(root);
    }
    owner.visitChildren(collect);
  }

  collect(tester.binding.rootPipelineOwner);
  expect(texts, isNotEmpty,
      reason: 'a semantics handle must be active for this to measure anything — '
          'an empty set would make every comparison below vacuous');
  return texts;
}

int _mentions(List<String> texts, String needle) =>
    texts.where((String t) => t.contains(needle)).length;

/// The painted value column of every row, keyed by its `row-value:` key — the
/// census U3-TXT-01 compares before and after the flag.
///
/// THE VALUE CHANNEL IS `String?`, AND THAT IS THE ANTI-VACUITY FIX, NOT
/// TASTE. The previous version wrote `widget.data ?? ''`, so a row
/// that paints no direct text entered the snapshot as the EMPTY string —
/// indistinguishable from a row that genuinely renders `""`. A census
/// of all-`''` values therefore compares equal to itself
/// while having measured nothing, which is exactly the shape of the bug this
/// helper had. PROVEN, NOT THEORISED: mutation MUT-B01b replaced the value
/// with a constant `''` (precisely what the `?? ''` collapse produces when no
/// entry carries `data`) and U3-TXT-01 stayed GREEN with flutter's own
/// rc=0; U3-TXT-04 now kills that mutation.
///
/// `textSpan` is preferred over `data` because it is the text
/// the row composes (`editor_rows.dart`'s mask/reveal branches build from a
/// span); `null` now honestly means "this row renders no text at all", and
/// U3-TXT-01's precondition requires ZERO such entries.
Map<String, String?> _allValueTexts(WidgetTester tester) {
  final Map<String, String?> out = <String, String?>{};
  for (final Element element in find.byType(Text, skipOffstage: false).evaluate()) {
    final Widget widget = element.widget;
    final Object? widgetKey = widget.key;
    if (widget is Text &&
        widgetKey is ValueKey<String> &&
        widgetKey.value.startsWith('row-value:')) {
      out[widgetKey.value] = widget.data ?? widget.textSpan?.toPlainText();
    }
  }
  return out;
}

/// The entries of a census that carry no readable text: absent-as-`null`
/// or blank-as-`''`. U3-TXT-01 and U3-TXT-04 require this to be EMPTY,
/// which is what stops an all-empty snapshot from passing as "nothing changed".
List<String> _blankValueTexts(Map<String, String?> census) => <String>[
      for (final MapEntry<String, String?> e in census.entries)
        if (e.value == null || e.value!.isEmpty) '${e.key}=${e.value ?? "<null>"}',
    ];

/// The keys on which two [_allValueTexts] snapshots differ.
/// Distinct from [_diffs] (its job is the failure MESSAGE): the
/// valuesAsText cases assert on THIS set, so a census that
/// captures nothing can never satisfy the non-emptiness precondition.
List<String> _diffKeys(Map<String, String?> a, Map<String, String?> b) =>
    <String>[
      for (final String k in {...a.keys, ...b.keys})
        if (a[k] != b[k]) k,
    ];

/// The differing entries of two [_allValueTexts] snapshots, so a failure names
/// what changed instead of dumping two maps.
String _diffs(Map<String, String?> a, Map<String, String?> b) {
  final List<String> out = <String>[
    for (final String k in _diffKeys(a, b)) '$k: ${a[k]} -> ${b[k]}',
  ];
  return out.isEmpty ? 'none' : out.join(' ; ');
}
