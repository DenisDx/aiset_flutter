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

  /// The five VISUAL row 1b top-level commands.
  const List<String> kToolbarCommands = [
    'toolbar-validate',
    'toolbar-apply',
    'toolbar-revert',
    'toolbar-document',
    'toolbar-operations',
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
      final node = ownFocusNode(tester, 'toolbar-document');
      expect(node, isNotNull,
          reason: 'precondition: the Document tools command has a focus node');
      node!.requestFocus();
      await settle(tester);
      expect(node.hasFocus, isTrue);

      // The same ring shape `editor_rows.dart` uses: a
      // 2px DecoratedBox under the control, painted only while focused.
      final rings = find
          .descendant(of: key('toolbar-document'), matching: find.byType(DecoratedBox))
          .evaluate()
          .map((e) => (e.widget as DecoratedBox).decoration)
          .cast<BoxDecoration>()
          .where((d) => (d.border as Border?)?.top.width == 2.0)
          .toList();
      expect(rings, hasLength(1),
          reason: 'SPEC.md §20 operable + amendment 40 locatable: the '
              'focused command must be VISIBLE to a keyboard user, as every '
              'row control already is');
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

  group('TB-T3b the two overflows stay independent and keyboard-reachable',
      () {
    testWidgets('opening Document tools does NOT open the operations '
        'overflow, and vice versa', (tester) async {
      await pumpEditor(tester);
      expect(key('document-menu'), findsNothing);
      expect(key('operations-menu'), findsNothing);

      await tester.tap(key('toolbar-document'), warnIfMissed: false);
      await settle(tester);
      expect(key('document-menu'), findsOneWidget);
      expect(key('operations-menu'), findsNothing,
          reason: 'row 1b: the two overflows have separate open bits');

      await tester.tap(key('toolbar-operations'), warnIfMissed: false);
      await settle(tester);
      expect(key('document-menu'), findsOneWidget,
          reason: 'opening More does not close the document list; they are '
              'independent lists, not one exclusive menu');
      expect(key('operations-menu'), findsOneWidget);
    });

    testWidgets('the Source/Reload entries inside the document overflow '
        'ARE keyboard-operable (they are `_FlatButton`s)', (tester) async {
      await pumpEditor(tester);
      await tester.tap(key('toolbar-document'), warnIfMissed: false);
      await settle(tester);
      expect(key('toolbar-source'), findsOneWidget);

      final source = ownFocusNode(tester, 'toolbar-source');
      expect(source, isNotNull, reason: 'the entry has a focus node');
      source!.requestFocus();
      await settle(tester);
      expect(source.hasFocus, isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await settle(tester);
      expect(key('source-panel'), findsOneWidget,
          reason: 'ENTER on the entry opens the Source panel and the list '
              'closes with it (§D0)');
      expect(key('document-menu'), findsNothing);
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
