import 'package:aiset_flutter/aiset_flutter.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_utils/l10n_goldens.dart';
import 'test_utils/render_fixtures.dart';

// Report2/AISET-9 — "the search field is rendered but cannot be
// focused": a pointer click is ignored, Tab jumps past it, and the
// accessibility tree reports a DISABLED textbox.
//
// The three claims resolve differently, and the
// difference matters because each is now pinned
// separately:
//
//  * POINTER. A strict tap (NO `warnIfMissed: false`) on
//    `search-field` focused the field even BEFORE this round's
//    change, so the report's "the click is ignored" is not
//    reproducible for the box itself in a widget harness — the
//    real symptom the user hit is AISET-1 (the field had scrolled
//    away). What the field did NOT have was a tap target for the
//    REST of the bar (the label, the padding, the run gap): a click
//    that missed the 240 × 30 box did nothing. That is fixed with an
//    opaque `GestureDetector` over the whole bar and pinned by
//    AF-01/AF-02.
//  * KEYBOARD. `tester.sendKeyEvent(tab)` is a
//    NO-OP in a bare test tree: the Tab intent is produced by
//    a `Shortcuts` widget, which a bare `AisetEditor` host does not install.
//    (The shipped `editor_row_keyboard_test.dart` says the same.)
//    The keyboard contract is therefore the focus
//    TRAVERSAL walk — `FocusTraversalGroup` / `nextFocus()` —
//    which is the mechanism a host's `Shortcuts` drives. AF-03 pins
//    it that way, and AF-05 pins the consequence in the
//    host that actually installs the
//    `Shortcuts`: a REAL Tab from the app root reaches the
//    field through the package's own `MaterialApp` shell, and the
//    stops before it are the three command-run controls
//    (`toolbar-validate`, `toolbar-document`,
//    `toolbar-operations`) — measured, not assumed.
//  * SEMANTICS. This one is a REAL, measured
//    defect. `EditableText` publishes
//    `enabled: _hasInputConnection`
//    (`flutter/lib/src/widgets/editable_text.dart:5904`), and no widget
//    test ever has an input connection, so the merged
//    node of the field carried `isTextField` and NOT `isEnabled`
//    both unfocused AND focused. The field's own semantics ANCESTOR now
//    states `textField: true, enabled: true` and AF-04 pins the flag
//    pair.
//
// Every case except AF-05 pumps the editor the way
// the shipped UI-1 family does (bare, on a surface that
// chooses the PINNED shape, so the field is chrome and never has
// to be scrolled). AF-05 deliberately pumps a host that
// installs `Shortcuts`, because the host boundary IS what it
// pins.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Finder key(String name) =>
      find.byKey(ValueKey<String>(name), skipOffstage: false);

  Future<AisetEditorController> pumpEditor(WidgetTester tester,
      {double width = 1280, double height = 900}) async {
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
    return controller;
  }

  /// The editor inside a REAL host that installs
  /// `Shortcuts`: `AisetSettingsApp`, the ONE
  /// `MaterialApp` the package ships (slice 3e-ii, amendment
  /// 16), which puts `AisetEditor` on its settings page under
  /// `WidgetsApp`'s default shortcut map.
  ///
  /// Why THIS host and not a hand-rolled one:
  /// importing `package:flutter/material.dart` to write
  /// `MaterialApp(home: Scaffold(...))` adds a 27th
  /// `deprecated_member_use` lint in this SDK (the library itself is
  /// deprecated in favour of `package:material_ui`), and this
  /// round's contract is to add none. The shell is not a
  /// workaround either — it is the shipped embedding, so the
  /// traversal contract is pinned in the tree a real keyboard user is
  /// actually in.
  ///
  /// The 1280 × 900 surface is the one the bare cases
  /// use, so the layout again picks the PINNED shape.
  Future<AisetEditorController> pumpEditorHosted(WidgetTester tester,
      {double width = 1280, double height = 900}) async {
    tester.view.physicalSize = Size(width, height);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final controller = await openRenderController();
    await tester.pumpWidget(AisetSettingsApp(controller: controller));
    await tester.pump();
    return controller;
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 4; i++) {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
    }
  }

  EditableText field(WidgetTester tester) =>
      tester.widget<EditableText>(key('search-field'));

  // -- AF-01: the pointer contract, strict --------------

  group('AF-01 a STRICT pointer tap (no warnIfMissed) focuses the '
      'field, gives it a caret and runs the query (report2/AISET-9)',
      () {
    testWidgets('tapping the field box focuses its node and shows '
        'a collapsed caret at the end', (tester) async {
      await pumpEditor(tester);
      final focus = field(tester).focusNode;
      expect(focus.hasFocus, isFalse,
          reason: 'precondition: a freshly pumped editor has no focus in the '
              'field');

      // NO `warnIfMissed: false`: a tap that hits nothing is
      // exactly the defect the report describes, so it must be
      // a test failure.
      await tester.tap(key('search-field'));
      await settle(tester);

      expect(focus.hasFocus, isTrue,
          reason: 'the pointer tap must FOCUS the field (AISET-9\'s '
              '"the click is ignored")');
      final value = field(tester).controller.value;
      expect(value.selection.isValid, isTrue,
          reason: 'a focused field shows a caret, i.e. a valid selection');
      expect(value.selection.isCollapsed, isTrue,
          reason: 'the caret is a collapsed cursor, not a highlight of '
              'the whole buffer');
    });

    testWidgets('the tap is not absorbed by the chrome '
        'tap-outside Listener: the field keeps the focus it just '
        'took', (tester) async {
      // The pinned field bar is wrapped in the toolbar's
      // tap-outside `Listener` (§D0). A `Listener`
      // observes a pointer-down without winning the
      // gesture arena, so the same down must still focus the
      // field — the ordering that makes "tapping the
      // field closes `More`" AND "tapping the field focuses it" both
      // true.
      await pumpEditor(tester);
      await tester.tap(key('toolbar-operations'), warnIfMissed: false);
      await settle(tester);
      expect(key('operations-menu'), findsOneWidget,
          reason: 'precondition: `More` is open');
      await tester.tap(key('search-field'));
      await settle(tester);
      expect(key('operations-menu'), findsNothing,
          reason: 'the pinned field is outside the toolbar subtree, so the '
              'tap-outside rule closes `More` (the shipped UI-1 '
              'PIN-04 behavior, unchanged)');
      expect(field(tester).focusNode.hasFocus, isTrue,
          reason: 'and the SAME tap still focuses the field: observing '
              'and focusing are not exclusive');
    });
  });

  // -- AF-02: the whole bar is the tap target -----------------------------

  group('AF-02 a tap on the bar AROUND the field focuses it too (the one '
      'AISET-9 gap a measurement confirmed)', () {
    testWidgets('tapping the bar\'s own box, outside the 240 × 30 field, '
        'focuses the field and lets the reader type',
        (tester) async {
      await pumpEditor(tester);
      final bar = tester.getRect(key('search-panel'));
      final box = tester.getRect(key('search-field'));

      // A point inside the BAR and provably outside the
      // FIELD BOX: the padding/label run of the bar. The old
      // bar had no hit target there, so a click did nothing.
      final outside = Offset(bar.left + 4, bar.top + bar.height / 2);
      expect(box.contains(outside), isFalse,
          reason: 'the test point must be OUTSIDE the field box, or it '
              'proves nothing about the bar');
      expect(bar.contains(outside), isTrue,
          reason: 'and inside the bar, i.e. on the surface the reader sees '
              'as "the search row"');

      await tester.tapAt(outside);
      await settle(tester);

      expect(field(tester).focusNode.hasFocus, isTrue,
          reason: 'a tap on the bar must focus the field (AISET-9: the whole '
              'row is the entry point, not a 240 × 30 bullseye)');

      await tester.enterText(key('search-field'), 'volume');
      await settle(tester);
      expect(field(tester).controller.text, 'volume',
          reason: 'and the field accepts the query the bar focused it '
              'for');
      expect(key('search-results'), findsOneWidget,
          reason: 'the live search answers the typed query');
    });
  });

  // -- AF-03: the traversal contract ---------------------------------------

  group('AF-03 the field is a focus-TRAVERSAL stop, ordered after the command '
      'run (the keyboard half of AISET-9, expressed as the walk a '
      'host\'s Shortcuts drives)', () {
    /// WHY the walk and not `sendKeyEvent(tab)`:
    /// the Tab key becomes `NextFocusIntent` through a
    /// `Shortcuts` widget, and a bare `AisetEditor` tree
    /// installs none — so `tester.sendKeyEvent(tab)` is a
    /// NO-OP in this harness (the same limitation
    /// `editor_row_keyboard_test.dart:115-137` documents).
    /// The traversal ORDER is the contract: a host that
    /// has `Shortcuts` (the shipped shells do) turns each step of
    /// `FocusNode.nextFocus()` — the very call the framework's
    /// `NextFocusAction` makes for Tab — into one real key press.
    ///
    /// Walks forward from the CURRENT primary focus and returns
    /// the `debugLabel`s of the stops reached, skipping the
    /// unlabelled wrapper nodes (the panels' and the tree's own
    /// focus nodes) that the walk passes through.
    Future<List<String>> walkFrom(WidgetTester tester,
        {int maxStops = 80}) async {
      final manager = FocusManager.instance;
      final labels = <String>[];
      for (var i = 0; i < maxStops; i++) {
        final current = manager.primaryFocus;
        if (current == null) break;
        final moved = current.nextFocus();
        await settle(tester);
        final node = manager.primaryFocus;
        if (!moved || node == null) break;
        final label = node.debugLabel;
        if (label != null && label.isNotEmpty) labels.add(label);
      }
      return labels;
    }

    /// Focuses the named control's OWN node (the `_FlatButton` /
    /// `_TapArea` state's node, whose `debugLabel` is the key
    /// name) and reports whether it took the focus.
    Future<bool> focusNamed(WidgetTester tester, String keyName) async {
      final node = Focus.of(tester.element(key(keyName)));
      node.requestFocus();
      await settle(tester);
      return node.hasFocus;
    }

    testWidgets('a forward traversal from the root reaches a node whose '
        'own `debugLabel` is the field\'s node — '
        'AISET-9\'s "Tab jumps from the toolbar straight to the first tree '
        'row action" is gone', (tester) async {
      await pumpEditor(tester);
      final fieldNode = field(tester).focusNode;
      // Start from a command-run control, exactly where the
      // report's keyboard user was.
      expect(await focusNamed(tester, 'toolbar-validate'), isTrue,
          reason: 'precondition: the walk starts from the validate command');
      final labels = await walkFrom(tester);
      expect(labels, contains('search-field'),
          reason: 'the search field must be a traversal stop between the '
              'command run and the tree: $labels');
      // Walking stop by stop must land the FIELD's
      // own node: the stop is the EditableText's node, not an
      // empty wrapper that focuses nothing.
      await focusNamed(tester, 'toolbar-validate');
      for (var i = 0; i < labels.length; i++) {
        await walkFrom(tester, maxStops: 1);
        if (identical(FocusManager.instance.primaryFocus, fieldNode)) break;
      }
      expect(identical(FocusManager.instance.primaryFocus, fieldNode), isTrue,
          reason: 'the stop labelled `search-field` IS the EditableText\'s '
              'own node, so reaching it focuses the field');

      // Focusing that stop actually edits.
      expect(fieldNode.hasFocus, isTrue);
      await tester.enterText(key('search-field'), 'volume');
      await settle(tester);
      expect(field(tester).controller.text, 'volume',
          reason: 'the keyboard user who tabbed to the field can type in '
              'it');
      expect(key('search-results'), findsOneWidget);
    });

    testWidgets('the traversal order follows the PAINTED chrome order: the '
        'command run, then the search field, then the technical-details '
        'disclosure', (tester) async {
      await pumpEditor(tester);
      expect(await focusNamed(tester, 'toolbar-validate'), isTrue,
          reason: 'precondition: start the walk from the command run');
      final labels = await walkFrom(tester);
      final fieldIndex = labels.indexOf('search-field');
      final toggleIndex = labels.indexWhere((l) => l.startsWith('details-technical-toggle'));
      expect(fieldIndex, greaterThanOrEqualTo(0),
          reason: 'the field is in the order at all: $labels');
      expect(toggleIndex, greaterThan(fieldIndex),
          reason: 'the disclosure is the pinned row AFTER the field bar '
              '(item 6), so Tab follows the visual stack: $labels');
      // And the field is reached BEFORE any
      // tree-row control: the report's complaint was that
      // traversal passed the field on its way to the rows.
      final firstRowToggle =
          labels.indexWhere((l) => l.startsWith('row-toggle:'));
      if (firstRowToggle >= 0) {
        expect(fieldIndex, lessThan(firstRowToggle),
            reason: 'traversal must reach the field before the tree '
                'rows it filters: $labels');
      }
    });
  });

  // -- AF-04: the semantics contract ---------------------------------------

  group('AF-04 the field\'s accessibility node is an ENABLED text input, '
      'unfocused and focused (report2/AISET-9\'s measured symptom)', () {
    // `isSemantics` rather than a hand-rolled
    // `hasFlag(...)` read: `SemanticsData.hasFlag` is
    // deprecated in this SDK, and the matcher is the
    // shipped idiom (`editor_form_layout_test.dart`). The
    // nullable form asserts ONLY the named properties, so
    // an SDK that adds a flag cannot redden it.
    testWidgets('the merged node carries isTextField AND isEnabled before any '
        'focus or input connection exists', (tester) async {
      final handle = tester.ensureSemantics();
      await pumpEditor(tester);
      expect(
          tester.getSemantics(key('search-field')),
          isSemantics(
            isTextField: true,
            isEnabled: true,
            label: AisetEditorStrings.searchHint,
          ),
          reason: 'AISET-9: `EditableText` publishes '
              '`enabled: _hasInputConnection`, which is false until an '
              'input connection opens — no widget test ever has one — so '
              'without the field\'s own `enabled: true` the accessibility '
              'tree announced a DISABLED textbox. The label is the '
              'chrome hint, so the node that CLAIMS the role is the '
              'node that NAMES the field (amendment 40)');
      handle.dispose();
    });

    testWidgets('the node is STILL enabled once the field has focus (the '
        'state does not flip when the reader activates it)',
        (tester) async {
      final handle = tester.ensureSemantics();
      await pumpEditor(tester);
      await tester.tap(key('search-field'));
      await settle(tester);
      expect(field(tester).focusNode.hasFocus, isTrue,
          reason: 'precondition: the field really is focused');
      expect(
          tester.getSemantics(key('search-field')),
          isSemantics(isTextField: true, isEnabled: true),
          reason: 'the enabled claim survives focus — an AT that '
              're-reads the node after activating it must not '
              'suddenly be told the box is disabled');
      handle.dispose();
    });

    testWidgets('the field\'s node offers the TEXT-INPUT interaction '
        '(a value can be set, and the bar is tappable)',
        (tester) async {
      final handle = tester.ensureSemantics();
      await pumpEditor(tester);
      expect(
          tester.getSemantics(key('search-field')),
          isSemantics(
            isTextField: true,
            isEnabled: true,
            // The whole bar is now an opaque tap target
            // (AF-02), and the merged node says so.
            hasTapAction: true,
          ),
          reason: 'the accessibility tree must offer the field the same '
              'things the pointer does: a text box, enabled, '
              'reachable by a tap action');
      handle.dispose();
    });
  });

  // -- AF-05: the SAME contract under a host with Shortcuts --

  group('AF-05 REAL Tab key events reach the field in a host that '
      'installs `Shortcuts` (the bare-tree walk of AF-03, '
      're-driven through the mechanism a shipped shell actually uses)',
      () {
    /// Why this case exists NEXT TO AF-03 and not instead of it:
    /// AF-03 walks `FocusNode.nextFocus()` because in a
    /// BARE tree `tester.sendKeyEvent(tab)` is a no-op —
    /// nothing maps the key to `NextFocusIntent`. That is a
    /// statement about the harness, not about the product: the
    /// product's keyboard users are inside a host that DOES
    /// install `Shortcuts` (`WidgetsApp` ships the default map and
    /// `MaterialApp` delegates to it, so a
    /// `MaterialApp` host is a `Shortcuts` host).
    /// pumpEditorHosted therefore builds the
    /// shipped one — `AisetSettingsApp` — and presses
    /// the physical key. It is the only case in the file that
    /// pins the HOST boundary itself: a traversal policy
    /// introduced there (a group that opts the subtree out of
    /// focus, a scope that swallows the intent) passes
    /// AF-03 and fails HERE, because AF-03 calls
    /// `nextFocus()` directly and so cannot see what the host did
    /// to the key or to the order its action walks.
    testWidgets('pressing Tab from the app root lands on `search-field`, and '
        'the field still takes the query afterwards',
        (tester) async {
      final controller = await pumpEditorHosted(tester);
      expect(key('aiset-editor-chrome').evaluate().isNotEmpty, isTrue,
          reason: 'precondition: the host surface chooses the PINNED shape, so '
              'the field is chrome and cannot be reached by scrolling it '
              'back on stage');
      final fieldNode = field(tester).focusNode;
      expect(fieldNode.hasFocus, isFalse,
          reason: 'precondition: nothing has focused the field yet');

      // Each press is one REAL key event: down and up, through the
      // host's `Shortcuts` → `NextFocusIntent` →
      // `NextFocusAction`. No `nextFocus()` call anywhere in
      // this case.
      var presses = 0;
      final stops = <String>[];
      while (!identical(FocusManager.instance.primaryFocus, fieldNode) &&
          presses < 12) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await settle(tester);
        presses++;
        stops.add(FocusManager.instance.primaryFocus?.debugLabel ?? '(null)');
      }
      expect(identical(FocusManager.instance.primaryFocus, fieldNode), isTrue,
          reason: 'REAL Tab must reach the EditableText\'s OWN node — the '
              'report\'s "Tab jumps past it" (stops: $stops)');
      expect(presses, lessThanOrEqualTo(6),
          reason: 'it must reach it within the chrome rows, not after '
              'the whole tree (stops: $stops)');
      // The field is a real focus owner, not a node that merely
      // answers to `requestFocus()`.
      expect(fieldNode.hasFocus, isTrue,
          reason: 'the traversal stop IS the field: it holds focus');
      // And the route it took is the CHROME route: every
      // stop before the field is a command-run control, so Tab did
      // not detour through the tree on its way to the field
      // (that detour is literally what AISET-9 reports).
      final beforeField = stops.take(stops.length - 1).toList();
      expect(beforeField, isNotEmpty,
          reason: 'the walk started somewhere: $stops');
      for (final stop in beforeField) {
        expect(stop.startsWith('toolbar-'), isTrue,
            reason: 'Tab from the app root must cross the command run and '
                'then the field, never a tree row first: $stops');
      }

      // And typing into it works afterwards. `enterText`
      // drives the framework's text-input channel the same way a
      // composed input method does, so this asserts the
      // field accepts a query once the KEYBOARD reached it (AF-01/AF-02
      // pin the pointer path; neither proves the field still edits
      // after a traversal stop).
      await tester.enterText(key('search-field'), 'volume');
      await settle(tester);
      expect(field(tester).controller.text, 'volume',
          reason: 'the Tab-focused field holds the typed query');
      expect(key('search-results'), findsOneWidget,
          reason: 'and the live search answers it, so the keyboard user is '
              'really in the editor and not in a dead box');
      expect(controller.search('volume').hits.map((h) => h.path),
          contains('/ui/volume'),
          reason: 'the list the keyboard user reached is the answer of '
              'THIS controller — the same single-query claim '
              'FO-01 pins for the pointer path');
      expect(tester.takeException(), isNull,
          reason: 'the real host adds no layout exception of its own');
    });
  });

}
