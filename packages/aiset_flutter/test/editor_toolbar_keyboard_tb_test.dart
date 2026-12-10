import 'dart:async';

import 'package:aiset_core/aiset_core.dart';
import 'package:aiset_flutter/aiset_flutter.dart';
import 'package:aiset_flutter/src/widgets/aiset_host_basics.dart'
    show ensureHostBasics;
import 'package:flutter/material.dart' show Theme, ThemeData;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_utils/l10n_goldens.dart';
import 'test_utils/render_fixtures.dart';
import 'test_utils/tools_menu.dart';

// `proposal_1.md` VISUAL row 1b (the toolbar) and the row-2
// keyboard clause, at the TOOLBAR.
//
// Row 2b gave EVERY row control in `editor_rows.dart` a
// keyboard path — `_TapArea` and `_FlatButton` are now stateful,
// own a `FocusNode`, paint `paint.accent` while focused,
// and fire on Enter/NumpadEnter/Space. The inline
// document-menu and operations-menu entries are `_FlatButton`s,
// so they inherited it.
//
// THE TOP-LEVEL TOOLBAR RUN DID NOT. Row 1b replaced the six
// `_FlatButton` commands with the NEW `_ToolbarButton`, and
// `_ToolbarButton` (editor_toolbar.dart:339-421) is a
// `MouseRegion + GestureDetector + Semantics` with
// NO `Focus` widget and NO ring anywhere in its
// subtree or file (`grep -n "Focus(" editor_toolbar.dart`
// returns nothing). So the five commands row 1b put on the
// top level — Validate, APPLY CHANGES (N), DISCARD, Document
// tools, More — are the only pointer-only controls
// left in the editor, and they are precisely the two
// actions row 1's acceptance sentence is about: "identify the
// unsaved state, then APPLY or DISCARD".
//
// `SPEC.md` §20 (line 564) is the governing
// contract: "The Flutter UI MUST be adaptive for compact, medium
// and expanded widths and usable with mouse, KEYBOARD and touch."
// Row 2's "keyboard-editable" clause names a SETTING,
// so the chips case is satisfied; the toolbar gap
// is a §20 gap, not a row-2 gap. The shipped
// suite has zero `sendKeyEvent` outside
// `editor_row_keyboard_test.dart`, so nothing probed it.
//
// These tests are the barrier: they pass
// ONLY if the toolbar commands take part in the focus
// traversal and fire on Enter/Space, exactly as the
// row controls already do.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const double kWide = 1600;

  Finder key(String keyName) =>
      find.byKey(ValueKey<String>(keyName), skipOffstage: false);

  // ui-r2b (`proposal_ui_update1.md` §7): the top-level run is SIX
  // equal-width controls — the two inline overflow BUTTONS
  // (`toolbar-document`, `toolbar-operations`) collapsed into one
  // `toolbar-tools`, and Reload and the technical-details
  // disclosure joined the row. Every one of them must be a
  // keyboard stop, so the set below grew rather than shrank.
  const List<String> kToolbarCommands = [
    'toolbar-validate',
    'toolbar-apply',
    'toolbar-revert',
    'toolbar-reload',
    'details-technical-toggle',
    'toolbar-tools',
  ];

  Future<AisetEditorController> pumpEditor(
    WidgetTester tester, {
    double width = kWide,
    double height = 8000,
    ThemeData? theme,
  }) async {
    tester.view.physicalSize = Size(width, height);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final controller = await openRenderController();
    final editor = AisetEditor(controller: controller);
    await tester.pumpWidget(theme == null
        ? editor
        : Theme(data: theme, child: ensureHostBasics(editor)));
    await tester.pump();
    return controller;
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
    }
  }

  /// The control's OWN focus node: the nearest `Focus` widget
  /// ancestor of the keyed element whose subtree the control sits
  /// in, stopping at a `FocusScope` (the ambient
  /// scope is NOT the control's node).
  ///
  /// Deliberately reads the widget tree rather than
  /// `Focus.of`: `Focus.of` answers the NEAREST node whether or
  /// not the control participates, so a pointer-only
  /// control would report the ambient scope and look
  /// keyboard-operable when it is not. `_TapArea`/`_FlatButton`
  /// both pass an explicit `focusNode:`, so the
  /// widget's own field is exactly the node the row-control
  /// tests drive.
  FocusNode? ownFocusNode(WidgetTester tester, String keyName) {
    final element = tester.element(key(keyName));
    FocusNode? found;
    var insideControl = false;
    element.visitAncestorElements((ancestor) {
      final widget = ancestor.widget;
      if (widget is FocusScope) return false; // the ambient scope, not ours
      if (widget is Focus) {
        found = widget.focusNode;
        insideControl = true;
        return false;
      }
      return true;
    });
    return insideControl ? found : null;
  }

  /// Whether the control at [keyName] is a member of
  /// the DEFAULT focus traversal: it owns a focus
  /// node, that node accepts focus, and it is not skipped.
  bool isTabStop(WidgetTester tester, String keyName) {
    final node = ownFocusNode(tester, keyName);
    if (node == null) return false;
    return node.canRequestFocus && !node.skipTraversal;
  }

  group('TB-T3 toolbar commands take part in the keyboard path (SPEC §20)', () {
    for (final keyName in kToolbarCommands) {
      testWidgets('$keyName owns a focusable node in the traversal',
          (tester) async {
        if (keyName == 'toolbar-apply' || keyName == 'toolbar-revert') {
          final controller = await pumpEditor(tester);
          await controller.stageOperation(const AisetOperation(
              kind: AisetOperationKind.set, path: '/ui/volume', valueText: '7'));
          await settle(tester);
        } else {
          await pumpEditor(tester);
        }
        // The reference: a row control that DOES have the
        // path, so the measurement itself is proven to work.
        expect(isTabStop(tester, 'details-technical-toggle'), isTrue,
            reason: 'control: `_TapArea` carries a Focus node');

        expect(isTabStop(tester, keyName), isTrue,
            reason: 'SPEC.md §20: the top-level toolbar command '
                '$keyName must be usable with the keyboard, exactly as '
                'the row controls row 2b made keyboard-operable');
      });
    }

    testWidgets('ENTER on the primary action applies the draft, with no '
        'pointer involved (row 1 acceptance: "then apply or discard")',
        (tester) async {
      final controller = await pumpEditor(tester);
      await controller.stageOperation(const AisetOperation(
          kind: AisetOperationKind.set, path: '/ui/volume', valueText: '7'));
      await settle(tester);
      expect(controller.isDirty, isTrue);

      final node = ownFocusNode(tester, 'toolbar-apply');
      expect(node, isNotNull,
          reason: 'precondition: the primary action has a focus node to drive');
      node!.requestFocus();
      await settle(tester);
      expect(node.hasFocus, isTrue,
          reason: 'the primary action really accepts focus');

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await settle(tester);

      expect(controller.isDirty, isFalse,
          reason: 'ENTER fired Apply exactly as a tap fires it');
      expect(controller.stagedOperations, isEmpty);
      expect(tester.takeException(), isNull);
    });

    testWidgets('SPACE on Discard drops the draft', (tester) async {
      final controller = await pumpEditor(tester);
      await controller.stageOperation(const AisetOperation(
          kind: AisetOperationKind.set, path: '/ui/volume', valueText: '7'));
      await settle(tester);

      final node = ownFocusNode(tester, 'toolbar-revert');
      expect(node, isNotNull, reason: 'precondition: Discard has a focus node');
      node!.requestFocus();
      await settle(tester);
      expect(node.hasFocus, isTrue);

      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await settle(tester);
      expect(controller.isDirty, isFalse,
          reason: 'row 1: Discard is the secondary escape from the '
              'unsaved state, so it must be reachable without a '
              'pointer too');
      expect(controller.stagedOperations, isEmpty);
    });

    testWidgets('a focused toolbar command shows a visible focus ring',
        (tester) async {
      await pumpEditor(tester);
      // ui-r2b: `toolbar-document` no longer exists; `toolbar-tools`
      // is its successor in the run, so the ring is pinned on the
      // control that took the overflow buttons' place.
      final node = ownFocusNode(tester, 'toolbar-tools');
      expect(node, isNotNull,
          reason: 'precondition: the Tools… command has a focus node');
      node!.requestFocus();
      await settle(tester);
      expect(node.hasFocus, isTrue);

      // The same ring shape `editor_rows.dart` uses: a
      // 2px DecoratedBox under the control, painted only while focused.
      final rings = find
          .descendant(of: key('toolbar-tools'), matching: find.byType(DecoratedBox))
          .evaluate()
          .map((e) => (e.widget as DecoratedBox).decoration)
          .cast<BoxDecoration>()
          .where((d) => (d.border as Border?)?.top.width == 2.0)
          .toList();
      expect(rings, hasLength(1),
          reason: 'SPEC.md §20 operable + amendment 40 locatable: the '
              'focused command must be VISIBLE to a keyboard user, as every '
              'row control already is');
      // NON-VACUITY: the same census on an UNFOCUSED command finds no
      // ring, so the assertion above really is about focus.
      final plain = find
          .descendant(
              of: key('toolbar-reload'), matching: find.byType(DecoratedBox))
          .evaluate()
          .map((e) => (e.widget as DecoratedBox).decoration)
          .cast<BoxDecoration>()
          .where((d) => (d.border as Border?)?.top.width == 2.0)
          .toList();
      expect(plain, isEmpty,
          reason: 'a 2px outline appears because the control is focused, '
              'not because every button has one');
    });

    testWidgets('a DISABLED toolbar command is not a tab stop at all '
        '(the same rule `_FlatButton` implements for the menus)',
        (tester) async {
      await pumpEditor(tester); // clean document: Apply/Discard are disabled
      final apply = ownFocusNode(tester, 'toolbar-apply');
      expect(apply, isNotNull, reason: 'the command has a node');
      expect(apply!.canRequestFocus, isFalse,
          reason: 'the keyboard must never land on a command with no '
              'callback, exactly the disabled rule '
              'editor_rows.dart:1590 states');
    });
  });

  // TB-T3b (`proposal_ui_update1.md` §7): the contract this group
  // used to pin — "the two overflows are independent lists" —
  // NO LONGER EXISTS, because §7 removed one of the two
  // overflows. What SURVIVES, and what is asserted below, is the
  // invariant that independence was a way of stating:
  //
  //  * the toolbar has EXACTLY ONE overflow presentation (so
  //    "independent" is now "exclusive": opening it cannot
  //    silently coexist with a second list);
  //  * opening `Tools…` neither runs nor leaves behind any other
  //    chrome — no operation panel is mounted by the act of opening,
  //    and a dismissal tears the whole surface down (no stale list
  //    that a later press would inherit);
  //  * the NEW command run is keyboard-reachable, which is the §20 half
  //    of the old group's name.
  //
  // The old group's SECOND case ("the Source/Reload entries
  // inside the document overflow ARE keyboard-operable") was NOT
  // restatable in this file during ui-r2b: the seam's rows were
  // `Semantics` + `GestureDetector` and owned no `Focus` node, so an open
  // menu was not traversable. That was finding **UIR2B-M1**, and
  // it is CLOSED by `ui-r2b-c1`: `_AisetChromeAction` is now a
  // focusable control and the positive contract is pinned where it
  // belongs, in `chrome_presentation_seam_test.dart` KB-01..KB-12 (tab stops,
  // ENTER/SPACE activating the FOCUSED row's own command, Escape dismissing,
  // focus returned to the opener, a disabled row refusing focus).
  // Deliberately NOT re-asserted here: a §20 property pinned in two
  // suites drifts, and the seam suite is the closer to the
  // mechanism. The semantics shape that DOES reach an
  // assistive technology is pinned in its place.
  group('TB-T3b the single Tools… menu is exclusive, leaves no stale '
      'chrome, and is keyboard-reachable', () {
    /// Every menu surface the seam has mounted anywhere in the tree.
    ///
    /// A census rather than a lookup by name: "exactly one overflow" is
    /// a statement about there being no SECOND list, which is what the
    /// retired two-overflow independence pinned.
    List<String> mountedMenus(WidgetTester tester) => find
        .byWidgetPredicate((w) =>
            w.key is ValueKey<String> &&
            (w.key as ValueKey<String>).value.startsWith('chrome-menu:'))
        .evaluate()
        .map((e) => (e.widget.key as ValueKey<String>).value)
        .toList();

    /// The operation panels a command could have left open.
    List<String> mountedPanels(WidgetTester tester) => const [
          'source-panel',
          'doctor-panel',
          'export-panel',
          'import-panel',
          'lkg-panel',
        ].where((n) => key(n).evaluate().isNotEmpty).toList();

    testWidgets('opening Tools… mounts EXACTLY ONE menu, opens no panel, '
        'and a second press and a dismissal each leave NOTHING '
        'behind', (tester) async {
      await pumpEditor(tester);
      // The retired affordances render nothing at all, so a second list
      // cannot come back beside the new one (§7).
      expect(key('toolbar-document'), findsNothing,
          reason: 'the inline document-tools overflow is retired (§7)');
      expect(key('toolbar-operations'), findsNothing,
          reason: 'the inline operations overflow is retired (§7)');
      expect(mountedMenus(tester), isEmpty, reason: 'no menu is open');
      expect(mountedPanels(tester), isEmpty,
          reason: 'precondition: a fresh editor has no panel open, so the '
              'census below cannot pass by accident');

      await ToolsMenu.open(tester);
      expect(mountedMenus(tester), <String>[ToolsMenu.menuKey],
          reason: 'exactly one overflow presentation — the successor of '
              '"the two overflows have separate open bits"');
      expect(mountedPanels(tester), isEmpty,
          reason: 'opening a LIST runs no command: no panel may be '
              'mounted by the press itself');
      ToolsMenu.expectOpen(tester);

      // The same button closes it (it is a toggle, not a
      // one-way opener), and nothing stale survives.
      await tester.tap(ToolsMenu.button(), warnIfMissed: false);
      await settle(tester);
      expect(mountedMenus(tester), isEmpty,
          reason: 'the toggle tore the surface down');
      ToolsMenu.expectClosed(tester);

      // Re-open and dismiss through the SCRIM (the user's dismissal
      // path), then check the census again: a dismissal must not
      // leave a hidden list, a mounted panel, or an open command.
      await ToolsMenu.open(tester);
      expect(mountedMenus(tester), <String>[ToolsMenu.menuKey]);
      await ToolsMenu.dismiss(tester);
      expect(mountedMenus(tester), isEmpty,
          reason: 'no stale menu state for the next press to inherit');
      expect(mountedPanels(tester), isEmpty,
          reason: 'dismissing a list is not a command and must not open '
              'one either');
      expect(tester.takeException(), isNull);
    });

    testWidgets('the NEW command run is keyboard-reachable: ENTER on the '
        'focused Tools… opens the menu with no pointer, and the open '
        'entries publish their §D0 enablement to semantics',
        (tester) async {
      await pumpEditor(tester);
      final tools = ownFocusNode(tester, 'toolbar-tools');
      expect(tools, isNotNull,
          reason: 'the overflow is a command of §7\'s run, so it owns a '
              'Focus node like every other control there');
      tools!.requestFocus();
      await settle(tester);
      expect(tools.hasFocus, isTrue);

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await settle(tester);
      expect(ToolsMenu.list(), findsOneWidget,
          reason: 'SPEC.md §20: the single overflow §7 introduced must be '
              'reachable with the KEYBOARD — ENTER on the focused control '
              'opens it exactly as a tap does');
      ToolsMenu.expectOpen(tester);

      // What an assistive technology sees of the open menu. The seam
      // rows are `Semantics(button:, enabled:, label:)`, so the
      // §D0 enablement of every entry — which is the whole point of
      // the retired inline `_FlatButton` list — is still
      // published, and it is published PER COMMAND.
      //
      // The rows own no Focus node, so this is NOT the
      // traversal path the retired entries had: finding UIR2B-M1.
      expect(ToolsMenu.entryEnabled(tester, 'toolbar-source'), isTrue,
          reason: 'Source is a read command with no host seam');
      expect(ToolsMenu.entryEnabled(tester, 'operations-doctor'), isTrue,
          reason: 'UI-2a wired the Doctor seam');
      for (final unwired in const ['operations-export', 'operations-import']) {
        expect(ToolsMenu.entryEnabled(tester, unwired), isFalse,
            reason: '$unwired stays a disabled command until its host seam '
                'is wired (§D0) — and it is still announced, never hidden');
      }
      expect(ToolsMenu.entrySemantics(tester, 'operations-export'),
          AisetEditorStrings.hintExportDisabled,
          reason: 'the disabled entry names the missing seam, which '
              'is amendment 40\'s honest-disabled contract');
      expect(
          tester
              .widget<Semantics>(ToolsMenu.entry(tester, 'toolbar-source'))
              .properties
              .button,
          isTrue,
          reason: 'each row announces as a control, not as text');
      expect(tester.takeException(), isNull);
    });
  });

  group('TB-T1 the (N) count tracks the draft across an Apply', () {
    testWidgets('after an Apply completes, a newly staged '
        'edit re-arms the primary action with "(1)" live', (tester) async {
      final controller = await pumpEditor(tester);
      String applyText() => tester
          .widget<Text>(find.descendant(
              of: key('toolbar-apply'), matching: find.byType(Text)))
          .data!;

      expect(applyText(), '${AisetEditorStrings.actionApplyChanges} (0)');
      await controller.stageOperation(const AisetOperation(
          kind: AisetOperationKind.set, path: '/ui/volume', valueText: '7'));
      await settle(tester);
      expect(applyText(), '${AisetEditorStrings.actionApplyChanges} (1)');

      await tester.tap(key('toolbar-apply'), warnIfMissed: false);
      await settle(tester);
      expect(controller.isDirty, isFalse, reason: 'the apply landed');
      expect(applyText(), '${AisetEditorStrings.actionApplyChanges} (0)',
          reason: 'the count returns to zero with the retired draft');

      // THE LIVE-UPDATE PROBE: staging after the
      // finished Apply must repaint the label, not require a
      // page change.
      await controller.stageOperation(const AisetOperation(
          kind: AisetOperationKind.set, path: '/ui/mode', valueText: '"sport"'));
      await settle(tester);
      expect(applyText(), '${AisetEditorStrings.actionApplyChanges} (1)',
          reason: 'row 1: the user identifies the unsaved state through '
              'this count, so it must follow the draft continuously');
      expect(key('toolbar-dirty'), findsOneWidget);
    });

    testWidgets('an edit staged WHILE the Apply is in flight keeps the '
        'primary action armed when the write settles (widget-level '
        'view of proposal_1 item #2)', (tester) async {
      final controller = await pumpEditor(tester);
      // The service the controller runs on is the
      // bootstrap's; reach it to hold the write open.
      final gate = Completer<void>();
      var arrivals = 0;
      controller.service.onProbeChanges((before, after, paths) async {
        arrivals++;
        await gate.future;
        return null;
      });

      await controller.stageOperation(const AisetOperation(
          kind: AisetOperationKind.set, path: '/ui/volume', valueText: '7'));
      await settle(tester);
      await tester.tap(key('toolbar-apply'), warnIfMissed: false);
      await settle(tester);
      expect(arrivals, 1, reason: 'the write is in flight');

      // Staging during the flight is still possible and still visible.
      await controller.stageOperation(const AisetOperation(
          kind: AisetOperationKind.set, path: '/ui/mode', valueText: '"sport"'));
      await settle(tester);
      expect(controller.stagedOperations, hasLength(2));

      gate.complete();
      await settle(tester);
      expect(controller.isDirty, isTrue,
          reason: 'item #2: the never-submitted edit survives the finished '
              'Apply instead of being wiped');
      expect(
          tester
              .widget<Text>(find.descendant(
                  of: key('toolbar-apply'), matching: find.byType(Text)))
              .data,
          '${AisetEditorStrings.actionApplyChanges} (1)',
          reason: 'and the toolbar tells the user so — the count is '
              'the only signal that work remains');
    });
  });
}
