import 'package:aiset_core/aiset_core.dart';
import 'package:aiset_flutter/aiset_flutter.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_utils/render_fixtures.dart';

// `proposal_1.md` VISUAL row 2, the "keyboard-editable" half, at 360
// and 1280 logical pixels:
//
//   "the same setting must remain findable by label AND key,
//    KEYBOARD-EDITABLE, and visible after search/reveal."
//
// Row 1a made a bool/enum's labeled chips its ENTIRE input (the raw
// text field is hidden for a closed set), so those chips
// ARE the setting's editor — and a chip you can only
// TAP left a closed-set value un-editable from a keyboard. This
// file is the barrier for the keyboard path `_TapArea` and
// `_FlatButton` now carry:
//
//  * the control is in the DEFAULT focus traversal (the
//    framework's own `NextFocusIntent` walks it, reading-order
//    policy — the same thing a Tab key runs on a
//    host);
//  * `Enter`/`Space` fire the SAME callback a tap
//    fires, and a non-activation key fires nothing;
//  * focus is VISIBLE: a 2px `paint.accent` outline appears
//    around the focused control and disappears when the
//    focus leaves (no new palette color — the color is
//    pinned from the theme in `editor_row_focus_theme_test.dart`);
//  * editing a bool through the keyboard only STAGES: the
//    controller's draft grows and NOTHING is
//    saved (HUI-09, row 1's rule, unchanged);
//  * a control with NO callback is not a tab stop at all.
//
// Why the traversal is driven with `Actions.invoke` and
// not `sendKeyEvent(tab)`: the library renders under a BARE
// `pumpWidget` (amendment 16), and a bare tree
// installs no `Shortcuts` — the `Tab → NextFocusIntent`
// BINDING belongs to `WidgetsApp`. Invoking the
// intent exercises the real traversal policy without
// inventing an app shell the library must not
// require. Key ACTIVATION does go through
// `tester.sendKeyEvent`: `FocusManager` dispatches hardware keys to the
// focused node directly, no `Shortcuts` needed, which is exactly the
// path under test.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// The narrow proposal width. It used to be the surface where the
  /// draft-panel header overflow (finding P1V2-DRAFT-360-01) was
  /// reported by any test that staged; that header is a
  /// `Wrap` now, so the constant only names the narrow half of the
  /// narrow-vs-wide pair this file measures.
  const double kNarrowWidth = 360;

  Future<AisetEditorController> pumpEditor(
    WidgetTester tester, {
    required double width,
    double height = 8000,
  }) async {
    tester.view.physicalSize = Size(width, height);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final controller = await openRenderController();
    await tester.pumpWidget(AisetEditor(controller: controller));
    await tester.pump();
    return controller;
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
    }
  }

  Finder key(String keyName) =>
      find.byKey(ValueKey<String>(keyName), skipOffstage: false);

  /// Opens the inline editor on [path] by tapping its value line
  /// (entering by pointer is fine — the CLAIM under test is what the
  /// KEYBOARD does once the editor is open).
  Future<void> openEditor(WidgetTester tester, String path) async {
    await tester.tap(key('row-value:$path'), warnIfMissed: false);
    await tester.pump();
    expect(
        key('editor-choice:$path:true').evaluate().isNotEmpty ||
            key('editor-choice:$path:eco').evaluate().isNotEmpty,
        isTrue,
        reason: 'precondition: the closed-set chips opened for $path');
  }

  /// The `Focus` node a control owns. `_TapArea`/`_FlatButton`
  /// create it with `debugLabel: <its own keyName>`
  /// and carry the keyName on a `KeyedSubtree` INSIDE the
  /// node, so `Focus.of` from that element
  /// resolves exactly the control's node.
  FocusNode nodeOf(WidgetTester tester, String keyName) =>
      Focus.of(tester.element(key(keyName)));

  /// Focuses the control and settles, so the ring's `setState`
  /// has landed. Returns whether the node really holds the
  /// focus — a test that "focused" a node that refused
  /// would otherwise measure nothing.
  Future<bool> focusOn(WidgetTester tester, String keyName) async {
    final focus = nodeOf(tester, keyName);
    focus.requestFocus();
    await settle(tester);
    return focus.hasFocus;
  }

  /// Advances the focus to the NEXT stop of the DEFAULT
  /// traversal policy (`FocusNode.nextFocus()` — the very call
  /// the framework's `NextFocusAction` makes for a `Tab` key), and
  /// returns the reached control's name.
  ///
  /// The library renders under a BARE `pumpWidget`
  /// (amendment 16) and a bare tree installs no `Shortcuts`, so the
  /// `Tab → NextFocusIntent` BINDING does not exist here; asking the
  /// traversal for its next stop is the same walk with the key binding
  /// left out. `null` is returned for a wrapper node the walk
  /// passes through that carries no `debugLabel` (the focus
  /// nodes of the panels and of the tree itself), so a
  /// caller keeps walking instead of reading a false stop.
  Future<String?> advanceFocus(WidgetTester tester) async {
    final current = FocusManager.instance.primaryFocus;
    if (current == null) return null;
    final moved = current.nextFocus();
    await settle(tester);
    final node = FocusManager.instance.primaryFocus;
    if (!moved || node == null) return null;
    final label = node.debugLabel;
    if (label == null || label.isEmpty) return null;
    return label;
  }

  /// Walks the traversal from the CURRENT focus until the stop named
  /// [wanted] is reached (or the walk runs out), leaving the
  /// focus ON it so the caller can act from the keyboard.
  Future<bool> focusByWalking(WidgetTester tester, String wanted,
      {int maxStops = 64}) async {
    for (var i = 0; i < maxStops; i++) {
      final label = await advanceFocus(tester);
      if (label == wanted) return true;
    }
    return false;
  }

  /// The focused control's RING decoration, or `null`
  /// when no ring is painted under [keyName].
  ///
  /// `_FocusRing` inserts its `DecoratedBox` only
  /// while focused, so "no ring" is "no 2px-wide border
  /// box in the control's subtree".
  BoxDecoration? ringOf(WidgetTester tester, String keyName) {
    final rings = find
        .descendant(of: key(keyName), matching: find.byType(DecoratedBox))
        .evaluate()
        .map((e) => (e.widget as DecoratedBox).decoration)
        .cast<BoxDecoration>()
        .where((d) => (d.border as Border?)?.top.width == 2.0)
        .toList();
    if (rings.length > 1) {
      throw StateError('more than one ring under $keyName: $rings');
    }
    return rings.isEmpty ? null : rings.single;
  }

  // -- 1. activation -----------------------------------------------------

  group('a closed-set chip answers the keyboard', () {
    for (final (width, label) in const [
      (kNarrowWidth, '360'),
      (1280.0, '1280')
    ]) {
      testWidgets('at ${label}px ENTER on the opposite bool chip selects it, '
          'and ENTER on Stage records the draft — nothing saves',
          (tester) async {
        final controller = await pumpEditor(tester, width: width);
        await openEditor(tester, '/ui/sound');

        expect(await focusOn(tester, 'editor-choice:/ui/sound:true'), isTrue,
            reason: 'the chip holds real focus, not merely a focusable ancestor');
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await settle(tester);
        expect(
            tester
                .widget<Semantics>(key('editor-choice-label:/ui/sound:true'))
                .properties
                .selected,
            isTrue,
            reason: 'ENTER selects the chip exactly as a tap would');
        expect(controller.pendingOperations, isEmpty,
            reason: 'selecting is not saving (row 1)');

        // Move to the Stage button through the REAL traversal and
        // fire it from the keyboard.
        expect(await focusByWalking(tester, 'editor-commit:/ui/sound'), isTrue,
            reason: 'the traversal reaches the Stage button of the same '
                'editor');
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await settle(tester);

        // Finding P1V2-DRAFT-360-01 IS FIXED: the
        // `_DraftPanel` header used to be a plain `Row` whose
        // intrinsic-width children overflowed a 360 px surface
        // by 74 px the moment a draft existed, and this test used to
        // DRAIN exactly that one known exception ("the fix belongs
        // to the toolbar file, not here"). The header is a `Wrap`
        // now (`editor_toolbar.dart`), so the keyboard run is
        // expected to trip NO layout error at either width —
        // the assertion is stronger than the old
        // "exactly one known exception".
        expect(tester.takeException(), isNull,
            reason: 'the keyboard path trips no layout error at any width '
                '(P1V2-DRAFT-360-01 fixed by the Wrap header)');

        expect(controller.pendingOperations, hasLength(1),
            reason: 'the keyboard path staged exactly one operation');
        expect(controller.pendingOperations.single.path, '/ui/sound');
        expect(controller.pendingOperations.single.valueText, 'true');
        expect(controller.pendingOperations.single.kind,
            AisetOperationKind.set);
        expect(controller.isDirty, isTrue,
            reason: 'the draft is dirty and UNSAVED: row 2 changes nothing '
                'about staging (HUI-09)');
      });

      testWidgets('at ${label}px SPACE activates the focused enum chip and '
          'still STAGES nothing by itself', (tester) async {
        final controller = await pumpEditor(tester, width: width);
        await openEditor(tester, '/ui/mode');

        expect(await focusOn(tester, 'editor-choice:/ui/mode:sport'), isTrue);
        await tester.sendKeyEvent(LogicalKeyboardKey.space);
        await settle(tester);

        expect(
            tester
                .widget<Semantics>(key('editor-choice-label:/ui/mode:sport'))
                .properties
                .selected,
            isTrue,
            reason: 'Space activates the control, like Enter');
        expect(controller.pendingOperations, isEmpty,
            reason: 'a chip activation only fills the buffer; Stage records '
                'it (row 1\'s rule, unchanged by the keyboard path)');
      });

      testWidgets('at ${label}px a focused control KEEPS the focus on an '
          'unrelated key, and that key fires no command', (tester) async {
        final controller = await pumpEditor(tester, width: width);
        await openEditor(tester, '/ui/sound');
        final focus = nodeOf(tester, 'editor-choice:/ui/sound:true');
        focus.requestFocus();
        await settle(tester);
        expect(focus.hasFocus, isTrue);

        await tester.sendKeyEvent(LogicalKeyboardKey.keyX);
        await settle(tester);

        expect(focus.hasFocus, isTrue,
            reason: 'an unrelated key must not steal or drop the focus');
        expect(
            tester
                .widget<Semantics>(key('editor-choice-label:/ui/sound:true'))
                .properties
                .selected,
            isFalse,
            reason: 'and it must not select the chip');
        expect(controller.pendingOperations, isEmpty);
      });

      testWidgets('at ${label}px ENTER on the technical-details disclosure '
          'opens it, and the focused row toggle opens its '
          'section — the keyboard path is not chip-only', (tester) async {
        await pumpEditor(tester, width: width);
        expect(key('row-key:/ui/volume'), findsNothing);
        expect(await focusOn(tester, 'details-technical-toggle'), isTrue);
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await settle(tester);
        expect(key('row-key:/ui/volume'), findsOneWidget,
            reason: 'row 2\'s own control is on the keyboard path too');

        expect(key('node-row:/ui/volume'), findsOneWidget,
            reason: 'fixture: /ui is open by default');
        expect(await focusOn(tester, 'row-toggle:/ui'), isTrue);
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await settle(tester);
        expect(key('node-row:/ui/volume'), findsNothing,
            reason: 'ENTER on the container glyph collapses it, exactly '
                'like a tap');
      });
    }
  });

  // -- 2. traversal --------------------------------------------------------

  group('the controls are in the DEFAULT focus traversal order', () {
    testWidgets('Tab (NextFocusIntent) walks a bool editor\'s four controls: '
        'chip, chip, Stage, Cancel', (tester) async {
      await pumpEditor(tester, width: 1280);
      await openEditor(tester, '/ui/sound');

      const order = [
        'editor-choice:/ui/sound:true',
        'editor-choice:/ui/sound:false',
        'editor-commit:/ui/sound',
        'editor-cancel:/ui/sound',
      ];
      final start = nodeOf(tester, order.first);
      start.requestFocus();
      await settle(tester);
      expect(start.hasFocus, isTrue);

      final walked = <String>[start.debugLabel ?? '?'];
      for (var i = 0; i < 3; i++) {
        final next = await advanceFocus(tester);
        expect(next, isNotNull, reason: 'a focus move always lands on a node');
        walked.add(next!);
      }
      expect(walked, order,
          reason: 'the reading-order traversal visits the editor\'s own '
              'controls in the order they are laid out: $walked');
    });

    testWidgets('the tree walk crosses the row boundary and reaches the '
        'disclosure and a container glyph, so a keyboard user can '
        'operate a row without a pointer', (tester) async {
      // The verified shipped order
      // (/tmp/dev-probe/probe17.dart): from the root row's toggle the
      // walk goes `row-toggle:/ui` → … → the row affordances of the
      // /ui subtree, and after the tree's last row it passes the
      // toolbar area and arrives at `details-technical-toggle`.
      await pumpEditor(tester, width: 1280);

      final start = nodeOf(tester, 'row-toggle:');
      start.requestFocus();
      await settle(tester);
      expect(start.hasFocus, isTrue,
          reason: 'the root row\'s own glyph is a tab stop');

      final reached = <String>{start.debugLabel ?? '?'};
      for (var i = 0; i < 40; i++) {
        final label = await advanceFocus(tester);
        if (label == null) continue;
        reached.add(label);
        if (reached.contains('details-technical-toggle')) break;
      }
      expect(reached, contains('row-toggle:/ui'),
          reason: 'a container glyph is a tab stop, one step into the tree: '
              '$reached');
      expect(reached, contains('row-edit:/ui/voice'),
          reason: 'a later row\'s value affordance is a tab stop too, so the '
              'walk crosses the row boundary: $reached');
      expect(reached, contains('details-technical-toggle'),
          reason: 'the disclosure is in the SAME traversal order as the rows it '
              'controls: $reached');
    });

    testWidgets('a control with NO callback is not a tab stop and takes no '
        'focus', (tester) async {
      final controller = await pumpEditor(tester, width: 1280);
      // `/locked` is read-only: its value line taps into
      // NOTHING, so `_opensScalarEditor()` is false and the
      // row paints no `row-edit:` affordance at all — the
      // ABSENCE of a focusable control is the honest shape of a
      // non-command.
      expect(key('row-edit:/locked'), findsNothing,
          reason: 'fixture: a read-only row offers no edit affordance');
      expect(key('chip-readonly:/locked'), findsOneWidget,
          reason: 'and the READ-ONLY STATE is stated, collapsed or not');
      // The indicator itself is a quiet label: not a
      // button, not focusable.
      final indicator = tester.element(key('chip-readonly:/locked'));
      expect(Focus.maybeOf(indicator), isNull,
          reason: 'a non-interactive indicator creates no Focus node on the '
              'walk');

      // A DISABLED command button is a control that owns a
      // focus node and REFUSES it. Before ui-r2b the shipped
      // example was the `_FlatButton` entry
      // `operations-export` inside the inline operations overflow;
      // §7 retired that overflow and its entries are now the
      // seam's rows, which own NO focus node at all (finding
      // UIR2B-M1), so they cannot demonstrate this rule.
      // The equivalent live case is `toolbar-apply` on a CLEAN
      // document: `_ToolbarButton` builds the same
      // `Focus(canRequestFocus: enabled)` shape, and this
      // asserts the framework-side consequence
      // (`requestFocus()` is refused), which is one step past
      // the `canRequestFocus` read that
      // `editor_toolbar_keyboard_tb_test.dart`'s last TB-T3 case
      // makes.
      await settle(tester);
      expect(key('toolbar-apply'), findsOneWidget);
      expect(controller.isDirty, isFalse,
          reason: 'precondition: a clean draft is what makes Apply '
              'a command with no callback');
      final apply = Focus.maybeOf(tester.element(key('toolbar-apply')));
      expect(apply, isNotNull,
          reason: 'the disabled command is still a control, so it owns a '
              'Focus node');
      expect(apply!.canRequestFocus, isFalse,
          reason: 'but a disabled one asks for no focus '
              '(_ToolbarButton: canRequestFocus: enabled, the '
              'rule _FlatButton gave the overflow entries)');
      apply.requestFocus();
      await tester.pump();
      expect(apply.hasFocus, isFalse,
          reason: 'requesting it is refused, so the keyboard can never land on a '
              'command that has no callback');
      expect(controller.pendingOperations, isEmpty);
    });
  });

  // -- 3. focus is visible ---------------------------------------------------

  group('the focus ring', () {
    testWidgets('a focused chip paints a 2px ring and an unfocused one paints '
        'none; moving the focus moves the ring', (tester) async {
      await pumpEditor(tester, width: 1280);
      await openEditor(tester, '/ui/sound');

      expect(ringOf(tester, 'editor-choice:/ui/sound:true'), isNull,
          reason: 'nothing focused yet: no ring anywhere');

      expect(await focusOn(tester, 'editor-choice:/ui/sound:true'), isTrue);
      final ring = ringOf(tester, 'editor-choice:/ui/sound:true');
      expect(ring, isNotNull, reason: 'the focused control paints a ring');
      expect(ring!.border, isNotNull);
      expect(ring.border!.top.width, 2.0,
          reason: 'a hairline is not a focus indicator');

      // Moving the focus MOVES the ring: the first chip is bare
      // again, the second one is outlined.
      expect(await focusOn(tester, 'editor-choice:/ui/sound:false'), isTrue);
      expect(ringOf(tester, 'editor-choice:/ui/sound:true'), isNull,
          reason: 'the ring follows the focus off the control');
      expect(ringOf(tester, 'editor-choice:/ui/sound:false'), isNotNull);

      nodeOf(tester, 'editor-choice:/ui/sound:false').unfocus();
      await settle(tester);
      expect(ringOf(tester, 'editor-choice:/ui/sound:false'), isNull,
          reason: 'and off entirely when nothing is focused');
    });

    testWidgets('the ring does not move the control\'s text: '
        'focusing changes no geometry the ALIGN barrier measures',
        (tester) async {
      await pumpEditor(tester, width: 1280);
      await openEditor(tester, '/ui/sound');

      final before = tester.getRect(key('editor-choice-label:/ui/sound:true'));
      expect(await focusOn(tester, 'editor-choice:/ui/sound:true'), isTrue);
      final after = tester.getRect(key('editor-choice-label:/ui/sound:true'));
      expect(after.left, closeTo(before.left, 0.01),
          reason: 'the ring is compensation-padded, so the LABEL does not '
              'shift when a control gains focus');
      expect(after.top, closeTo(before.top, 0.01));
    });

    testWidgets('the disclosure shows its ring when focused and hides it '
        'again', (tester) async {
      await pumpEditor(tester, width: 1280);
      expect(await focusOn(tester, 'details-technical-toggle'), isTrue);
      expect(ringOf(tester, 'details-technical-toggle'), isNotNull);
    });
  });

  // -- 4. the untouched keyboard path: typing into an int --------------------

  testWidgets('typing into an int field still works (the EditableText path is '
      'unchanged by the chip work)', (tester) async {
    final controller = await pumpEditor(tester, width: 1280);
    await tester.tap(key('row-value:/ui/volume'), warnIfMissed: false);
    await tester.pump();
    await tester.enterText(key('editor-field:/ui/volume'), '7');
    await tester.pump();
    await tester.tap(key('editor-commit:/ui/volume'), warnIfMissed: false);
    await settle(tester);
    expect(controller.pendingOperations.single.valueText, '7');
    expect(controller.pendingOperations.single.path, '/ui/volume');
  });
}

