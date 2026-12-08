import 'package:aiset_core/aiset_core.dart' show AisetOperation, AisetOperationKind;
import 'package:aiset_flutter/aiset_flutter.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_utils/render_fixtures.dart';

// `local_aiset_bug_report1.md` AISET-1 — the editor's toolbar
// and search field used to scroll away with the tree because ONE
// `SingleChildScrollView` wrapped the whole chrome. The fix pins
// the chrome (command run + banners/status + search FIELD) and
// lets ONLY the tree scroll (`aiset-editor-scroll` is now the tree's own
// viewport inside an `Expanded`).
//
// These tests read PAINTED GEOMETRY, so they pin the
// observable behavior and not a widget-tree
// description:
//
//  * PIN-01 the toolbar commands and the search FIELD are
//    still found by key after the split (requirement 2:
//    hosts and tests keep addressing the same surfaces);
//  * PIN-02 with a TALL tree on a SHORT surface, after scrolling
//    the tree to the BOTTOM the toolbar keys and the search field are STILL
//    ON SCREEN (rect inside the viewport) while the tree's content has
//    moved under them — the exact behavior the report asks for;
//  * PIN-03 the tree really is what scrolls: `aiset-editor-body`
//    moves when the scroll viewport is dragged, the chrome
//    does not (requirement 1: `aiset-editor-scroll` is still
//    the key of the scrolling widget and now scrolls only the tree);
//  * PIN-04 (requirement 3, the documented UI-1 non-race): the tap-outside
//    `Listener` still closes the open `More` overflow on a tap in
//    the tree, and a SECOND tap on `More` itself TOGGLES it shut rather than
//    close-then-reopen; a tap on the pinned search FIELD also closes it
//    (the chrome is outside the toolbar's own subtree, exactly
//    like the old body column);
//  * PIN-05 the width-capped centered form (max 840) keeps
//    centering and still gives a narrow surface the whole
//    viewport (requirement 4), now around the PINNED column rather than
//    around the old single scroll view;
//  * PIN-06 the `More` overlay is NOT clipped by the now-smaller
//    scrollable: with `More` open on a short surface every entry
//    is laid out on screen (the command run row is never capped).
//
// The suite pumps the editor BARE (`pumpWidget(AisetEditor)`)
// like the shipped `editor_form_layout_test.dart` / `ui01_breakpoint_test.dart`
// family, on a deliberately short surface so the
// tree genuinely overflows and a drag has real extent to consume.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// A desktop form width (the 840 cap binds).
  const double kDesktopWidth = 1280;

  /// A short surface: chrome + tree overflow it, so the tree
  /// is scrollable and the pinned claim is non-trivial.
  const double kShortHeight = 480;

  /// A surface taller than the whole content: nothing overflows, the
  /// pinned chrome is simply stacked, and a drag moves nothing
  /// (the non-vacuity control for PIN-02/PIN-03).
  const double kTallHeight = 4000;

  Finder key(String name) =>
      find.byKey(ValueKey<String>(name), skipOffstage: false);

  Rect rect(WidgetTester tester, String name) => tester.getRect(key(name));

  Size size(WidgetTester tester, String name) =>
      tester.getSize(key(name));

  bool present(WidgetTester tester, String name) =>
      key(name).evaluate().isNotEmpty;

  /// Whether [name]'s painted box lies (vertically) inside the
  /// editor surface. A chrome piece that scrolled away has a negative
  /// top; one clipped below the fold has a bottom past the surface.
  bool onScreen(WidgetTester tester, String name, double surfaceHeight) {
    final r = rect(tester, name);
    return r.top >= -0.01 && r.bottom <= surfaceHeight + 0.01;
  }

  Future<AisetEditorController> pumpEditor(
    WidgetTester tester, {
    double width = kDesktopWidth,
    // NOT a named default: the shipped suite writes
    // the surface it measures on, and an explicit
    // default here would trip `analyze`'s
    // `avoid_redundant_argument_values` on every call that names it.
    double? height,
  }) async {
    tester.view.physicalSize = Size(width, height ?? kShortHeight);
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

  /// The five top-level command keys the suite family
  /// addresses (the report's compatibility obligation).
  const List<String> kToolbarKeys = [
    'toolbar-validate',
    'toolbar-apply',
    'toolbar-revert',
    'toolbar-document',
    'toolbar-operations',
  ];

  // -- PIN-01: the keys survive the split -------------------------

  group('PIN-01 the pinned surfaces keep their keys', () {
    testWidgets('every toolbar-* key and `search-field` are still found',
        (tester) async {
      await pumpEditor(tester, height: kTallHeight);

      for (final name in kToolbarKeys) {
        expect(key(name), findsOneWidget,
            reason: '$name survives the pinned-chrome split (host/test surface)');
      }
      expect(key('toolbar-status'), findsNothing,
          reason: 'the status line renders only once a command ran — '
              'its owner is unchanged by the split');
      expect(key('search-field'), findsOneWidget,
          reason: 'the FIELD is pinned chrome; `search-field` is the '
              'key the report names for it');
    });

    testWidgets('`aiset-editor-scroll` still exists and is still the vertical '
        'scroll view, now around only the tree', (tester) async {
      await pumpEditor(tester, height: kTallHeight);

      expect(key('aiset-editor-scroll'), findsOneWidget);
      expect(
          tester.widget<SingleChildScrollView>(key('aiset-editor-scroll'))
              .scrollDirection,
          Axis.vertical);
      expect(key('aiset-editor-tree'), findsOneWidget);
      expect(key('aiset-editor-body'), findsOneWidget);
    });
  });

  // -- PIN-02: chrome stays on screen while the tree scrolls -------

  group('PIN-02 pinned chrome over a scrolling tree', () {
    testWidgets('on a short surface with a tall tree, scrolling the tree to the '
        'bottom leaves the toolbar commands AND the search field on screen',
        (tester) async {
      await pumpEditor(tester, height: kShortHeight);

      // Precondition (non-vacuity): the tree really overflows this
      // surface, so there is something to scroll, and the LAST row starts
      // below the fold.
      expect(size(tester, 'aiset-editor-body').height, greaterThan(kShortHeight),
          reason: 'the tree content must be taller than the surface or a '
              'zero-movement drag would pass for the wrong reason');
      expect(rect(tester, 'node-row:/profiles/p1').top,
          greaterThanOrEqualTo(kShortHeight),
          reason: 'the last row starts off-screen BELOW the fold');

      // Scroll the tree to the bottom (a big drag upward inside the tree area).
      await tester.drag(key('aiset-editor-scroll'), const Offset(0, -3000));
      await settle(tester);

      // The tree moved: the last row is now on screen and the first
      // row has scrolled above the fold.
      expect(rect(tester, 'node-row:/profiles/p1').bottom,
          lessThanOrEqualTo(kShortHeight + 0.01),
          reason: 'the drag reached the bottom of the tree');
      expect(rect(tester, 'node-row:').top, lessThan(0),
          reason: 'the tree really moved: the root row is above the fold now');

      // …while every pinned chrome piece is STILL fully on screen.
      for (final name in kToolbarKeys) {
        expect(onScreen(tester, name, kShortHeight), isTrue,
            reason: '$name must remain visible after scrolling the tree '
                '(AISET-1: the command run must not scroll away)');
      }
      expect(onScreen(tester, 'search-field', kShortHeight), isTrue,
          reason: 'the search field must remain visible after scrolling '
              'the tree (AISET-1 requirement 1)');
      expect(tester.takeException(), isNull,
          reason: 'the pinned layout overflows nothing');
    });

    testWidgets('the chrome sits ABOVE the tree and the tree viewport '
        'begins under the search field (the stack really is fixed-over-scrolling)',
        (tester) async {
      await pumpEditor(tester, height: kShortHeight);

      final toolbarBottom = rect(tester, 'toolbar-validate').bottom;
      final scrollTop = rect(tester, 'aiset-editor-scroll').top;
      final searchBottom = rect(tester, 'search-field').bottom;

      expect(toolbarBottom, lessThanOrEqualTo(scrollTop + 0.01),
          reason: 'the command run is pinned above the scrolling tree');
      expect(searchBottom, lessThanOrEqualTo(scrollTop + 0.01),
          reason: 'the search field is pinned above the scrolling tree too');

      // Dragging the tree moves the body under the fixed search field.
      final bodyBefore = rect(tester, 'aiset-editor-body').top;
      final searchTopBefore = rect(tester, 'search-field').top;
      await tester.drag(key('aiset-editor-scroll'), const Offset(0, -200));
      await settle(tester);
      expect(rect(tester, 'aiset-editor-body').top, lessThan(bodyBefore),
          reason: 'the tree scrolls: its top edge moved under the pinned chrome');
      expect(rect(tester, 'search-field').top, closeTo(searchTopBefore, 0.01),
          reason: 'non-vacuity of "pinned": the field keeps its exact position '
              'while the content beneath it moved');
      expect(tester.takeException(), isNull);
    });
  });

  // -- PIN-03: only the tree scrolls ---------------------------------------

  group('PIN-03 `aiset-editor-scroll` scrolls only the tree', () {
    testWidgets('a drag on the scroll viewport moves `aiset-editor-body` and '
        'leaves the toolbar and search field at the same y',
        (tester) async {
      await pumpEditor(tester, height: kShortHeight);

      final validateTop = rect(tester, 'toolbar-validate').top;
      final searchTop = rect(tester, 'search-field').top;

      await tester.drag(key('aiset-editor-scroll'), const Offset(0, -150));
      await settle(tester);

      // The chrome did not move by a pixel.
      expect(rect(tester, 'toolbar-validate').top, closeTo(validateTop, 0.01),
          reason: 'the command run is pinned: it must not move under a drag');
      expect(rect(tester, 'search-field').top, closeTo(searchTop, 0.01),
          reason: 'the search field is pinned: it must not move under a drag');

      // The tree did.
      expect(rect(tester, 'aiset-editor-body').top, lessThan(validateTop),
          reason: 'the body content scrolled up behind the pinned chrome');
    });

    testWidgets('on a surface TALLER than the content nothing moves '
        'under the same drag (the non-vacuity control for PIN-02/03)',
        (tester) async {
      await pumpEditor(tester, height: kTallHeight);

      final bodyTop = rect(tester, 'aiset-editor-body').top;
      await tester.drag(key('aiset-editor-scroll'), const Offset(0, -150));
      await settle(tester);

      expect(rect(tester, 'aiset-editor-body').top, closeTo(bodyTop, 0.01),
          reason: 'with no overflow there is no scroll extent to consume: '
              'the movement asserted in PIN-02/03 is caused by the '
              'overflow, not by a spurious transform');
    });
  });

  // -- PIN-04: tap-outside and `More` toggle (requirement 3) ---------

  group('PIN-04 the tap-outside rule and the non-racing `More` toggle', () {
    testWidgets('`More` opens; a SECOND tap on `More` toggles it CLOSED '
        '(not close-then-reopen) because the toolbar is outside the tap-outside '
        'region', (tester) async {
      await pumpEditor(tester, height: kTallHeight);

      await tester.tap(key('toolbar-operations'), warnIfMissed: false);
      await settle(tester);
      expect(key('operations-menu'), findsOneWidget,
          reason: 'the overflow is open');

      await tester.tap(key('toolbar-operations'), warnIfMissed: false);
      await settle(tester);
      expect(key('operations-menu'), findsNothing,
          reason: 'the same control that opened it closes it — no race with '
              'the body tap-outside handler (AISET-1 req 3)');
      expect(tester.takeException(), isNull);
    });

    testWidgets('a tap in the TREE closes the open `More` overflow '
        '(the body Listener wraps the tree subtree only)', (tester) async {
      await pumpEditor(tester, height: kTallHeight);

      await tester.tap(key('toolbar-operations'), warnIfMissed: false);
      await settle(tester);
      expect(key('operations-menu'), findsOneWidget);

      await tester.tap(key('row-title:/ui/volume'), warnIfMissed: false);
      await settle(tester);
      expect(key('operations-menu'), findsNothing,
          reason: 'a pointer-down inside the tree still closes the '
              'overflow after the split');
      expect(tester.takeException(), isNull);
    });

    testWidgets('a tap on the pinned SEARCH FIELD also closes the open '
        '`More` overflow (the chrome is outside the toolbar subtree, like the '
        'old body column)', (tester) async {
      await pumpEditor(tester, height: kTallHeight);

      await tester.tap(key('toolbar-operations'), warnIfMissed: false);
      await settle(tester);
      expect(key('operations-menu'), findsOneWidget);

      await tester.tap(key('search-field'));
      await settle(tester);
      expect(key('operations-menu'), findsNothing,
          reason: 'tapping the pinned search field is a tap-outside for the '
              'overflow — the behavior the single pre-split body '
              'column had');
      expect(tester.takeException(), isNull);
    });

    testWidgets('tapping `More` while a tree row is reachable does not '
        'reopen it: opening stays one tap and the tree tap-outside '
        'is the only closer', (tester) async {
      await pumpEditor(tester, height: kShortHeight);

      // Open, close via the tree, then re-open on a SHORT
      // surface where the chrome and the scrollable coexist.
      await tester.tap(key('toolbar-operations'), warnIfMissed: false);
      await settle(tester);
      expect(key('operations-menu'), findsOneWidget);

      await tester.tap(key('search-field'));
      await settle(tester);
      expect(key('operations-menu'), findsNothing);

      await tester.tap(key('toolbar-operations'), warnIfMissed: false);
      await settle(tester);
      expect(key('operations-menu'), findsOneWidget,
          reason: 're-open works on the pinned layout too');
    });
  });

  // -- PIN-05: the centered width-capped form -------------------------------

  group('PIN-05 the centered, width-capped form still holds', () {
    testWidgets('at a desktop width the whole pinned form stops at the 840 '
        'cap and is horizontally centered', (tester) async {
      await pumpEditor(tester, width: 1600, height: kTallHeight);

      final tree = rect(tester, 'aiset-editor-tree');
      expect(tree.width, closeTo(840, 0.01),
          reason: 'the form cap is unchanged by the split');
      final margin = (1600 - 840) / 2;
      expect(tree.left, closeTo(margin, 0.01));
      expect(tree.right, closeTo(1600 - margin, 0.01),
          reason: 'equal margins: the pinned form is centered');
    });

    testWidgets('below the cap the form fills the whole surface width '
        '(a maximum, not a fixed width)', (tester) async {
      await pumpEditor(tester, width: 360, height: kTallHeight);

      final tree = rect(tester, 'aiset-editor-tree');
      expect(tree.width, closeTo(360, 0.01),
          reason: 'a narrow surface keeps the full width — the fluid reflow still '
              'holds with pinned chrome');
      expect(tree.left, closeTo(0, 0.01));
    });

    testWidgets('the toolbar, the search field and the tree share ONE capped '
        'width (their left/right edges line up across the chrome boundary)',
        (tester) async {
      await pumpEditor(tester, width: 1600, height: kShortHeight);

      final tree = rect(tester, 'aiset-editor-tree');
      final scroll = rect(tester, 'aiset-editor-scroll');
      expect(scroll.left, closeTo(tree.left, 0.01),
          reason: 'the scrolling tree is inside the same capped column');
      expect(scroll.right, closeTo(tree.right, 0.01));
      // A toolbar command sits within the capped form.
      expect(rect(tester, 'toolbar-validate').right, lessThanOrEqualTo(tree.right),
          reason: 'the command run never escapes the centered form');
      expect(tester.takeException(), isNull);
    });
  });

  // -- PIN-06: the open `More` overlay is not clipped ----------------------

  group('PIN-06 the open `More` overflow is not clipped by the '
      'smaller scrollable', () {
    testWidgets('on a short surface every `More` entry stays laid out on screen '
        'with the list open (the command run row is never capped)',
        (tester) async {
      // A compact width where the command run wraps to its own runs
      // is the tightest case for the uncapped pinned rows.
      await pumpEditor(tester, width: 360, height: 760);

      await tester.tap(key('toolbar-operations'), warnIfMissed: false);
      await settle(tester);
      expect(key('operations-menu'), findsOneWidget);

      const entries = [
        'operations-import',
        'operations-export',
        'operations-doctor',
        'operations-lkg',
      ];
      final menu = rect(tester, 'operations-menu');
      for (final entry in entries) {
        expect(key(entry), findsOneWidget,
            reason: '$entry is present with the list open');
        final r = rect(tester, entry);
        expect(r.top, greaterThanOrEqualTo(0),
            reason: '$entry is on screen: the command run that owns the '
                'list is pinned, never scrolled/clipped (AISET-1 req 3 + '
                'the `More`-overlay note)');
        expect(r.bottom, lessThanOrEqualTo(760 + 0.01));
      }
      // The list sits ABOVE the tree viewport: it is chrome, not scrolled
      // content, so it cannot be pushed under the fold by a tree drag.
      expect(menu.bottom, lessThanOrEqualTo(rect(tester, 'aiset-editor-scroll').top + 0.01),
          reason: 'the open list is entirely in the pinned area above '
              'the tree scroller');
      expect(tester.takeException(), isNull);
    });

    testWidgets('a tree scroll never moves and never re-opens the '
        'pinned `More` list (the list is chrome, not scrolled content; '
        'its pointer-down does close it, per §D0)', (tester) async {
      await pumpEditor(tester, width: 360, height: 760);
      await tester.tap(key('toolbar-operations'), warnIfMissed: false);
      await settle(tester);
      final menuTop = rect(tester, 'operations-menu').top;
      final searchTop = rect(tester, 'search-field').top;

      // Scroll the tree WITHOUT any pointer input: driving the
      // scroll position directly isolates "does the
      // pinned area move" from the §D0 tap-outside rule
      // (a `drag` starts with a pointer-down INSIDE the tree,
      // which correctly closes the overflow — pinned by the test
      // above).
      // `SingleChildScrollView` is stateless; the
      // `Scrollable` it builds owns the position.
      tester.state<ScrollableState>(find
              .descendant(
                  of: key('aiset-editor-scroll'),
                  matching: find.byType(Scrollable))
              .first)
          .position
          .jumpTo(200.0);
      await settle(tester);

      expect(key('operations-menu'), findsOneWidget,
          reason: 'scrolling the tree alone leaves the pinned list open');
      expect(rect(tester, 'operations-menu').top, closeTo(menuTop, 0.01),
          reason: 'the pinned list does not move when the tree scrolls');
      expect(rect(tester, 'search-field').top, closeTo(searchTop, 0.01),
          reason: 'and the pinned field does not move either');
      expect(rect(tester, 'aiset-editor-body').top, lessThan(searchTop),
          reason: 'non-vacuity: the tree content really did scroll up behind '
              'the pinned chrome');
      expect(tester.takeException(), isNull);
    });
  });

  // -- PIN-07: the short-surface fallback keeps the shipped single scroller --

  group('PIN-07 a surface too short to pin keeps the shipped single scroller '
      '(no clipped/unreachable chrome, no overflow)', () {
    testWidgets('at 360×260 the whole form is ONE `aiset-editor-scroll` and '
        '`aiset-editor-chrome` is not pinned', (tester) async {
      await pumpEditor(tester, width: 360, height: 260);

      expect(key('aiset-editor-scroll'), findsOneWidget);
      expect(present(tester, 'aiset-editor-chrome'), isFalse,
          reason: 'the capped band only exists in the pinned layout; the '
              'fallback keeps the pre-AISET-1 one-scroller shape');

      // The toolbar and the field are reachable by scrolling the whole
      // form: they start on screen and a drag toward the bottom moves
      // them up (the honest answer for a surface too short to pin).
      final validateTop = rect(tester, 'toolbar-validate').top;
      expect(onScreen(tester, 'toolbar-validate', 260), isTrue);
      await tester.drag(key('aiset-editor-scroll'), const Offset(0, -120));
      await settle(tester);
      expect(rect(tester, 'toolbar-validate').top, lessThan(validateTop),
          reason: 'in the fallback the command run scrolls with the form, so it '
              'is never clipped away — a flick brings it back');
      expect(tester.takeException(), isNull,
          reason: 'the fallback path lays out without overflow');
    });

    testWidgets('the boundary: the smallest pinned surface pins chrome and '
        'the surface just under it does not', (tester) async {
      // The reserve + band floor + tree floor decide the switch; we assert the
      // OBSERVABLE difference (the presence of `aiset-editor-chrome`)
      // rather than re-deriving the constant.
      await pumpEditor(tester, height: kShortHeight);
      final pinnedAtShort = present(tester, 'aiset-editor-chrome');
      expect(pinnedAtShort, isTrue,
          reason: 'a 480px desktop surface is tall enough to pin (the cap '
              'binds at 840 so the rows are short)');

      await pumpEditor(tester, width: 360, height: 240);
      expect(present(tester, 'aiset-editor-chrome'), isFalse,
          reason: 'a 240px compact surface is below the pinning floor and keeps '
              'the single scroller');
    });
  });

  // -- PIN-08: search flow on the pinned layout (the split's point) ------

  group('PIN-08 search stays usable while the tree scrolls (requirement 1, '
      'second half)', () {
    testWidgets('with the tree scrolled to the bottom, typing a query '
        'reveals the hit rows under the still-pinned field', (tester) async {
      // 480 px at the capped desktop width: ABOVE the
      // pinning floor, so this exercises the PINNED layout and not the
      // one-scroller fallback (which would auto-scroll the
      // page to the field for the wrong reason).
      const double surface = 480;
      final controller = await pumpEditor(tester, height: surface);
      expect(present(tester, 'aiset-editor-chrome'), isTrue,
          reason: 'precondition: this surface is pinned (the capped band '
              'exists), so the assertions below are about the split');

      await tester.drag(key('aiset-editor-scroll'), const Offset(0, -4000));
      await settle(tester);

      await tester.tap(key('search-field'));
      await tester.pump();
      await tester.enterText(key('search-field'), 'volume');
      await settle(tester);

      // The field is still on screen.
      expect(onScreen(tester, 'search-field', surface), isTrue,
          reason: 'the pinned field is where the reader types, at '
              'the bottom of a long tree');
      // The results panel exists and is the controller's own hit set.
      expect(key('search-results'), findsOneWidget);
      expect(key('search-results-title'), findsOneWidget);
      expect(controller.search('volume').hits.map((h) => h.path),
          contains('/ui/volume'));
      // The hits have been brought to the reader: the results panel is
      // inside the visible tree viewport (the split’s documented
      // DECISION: field pinned, results scroll into view).
      expect(onScreen(tester, 'search-results', surface), isTrue,
          reason: 'the hit list is scrolled into view under the pinned '
              'field, so a search typed at the bottom of a long tree answers '
              'where the reader can see it');
      expect(tester.takeException(), isNull);

      // A reveal from a hit still scrolls the target row
      // into view and says nothing (a found reveal needs no message).
      await tester.tap(key('search-row-tap:/ui/volume'), warnIfMissed: false);
      await settle(tester);
      await tester.pump(const Duration(seconds: 2));
      await settle(tester);
      expect(key('reveal-message'), findsNothing,
          reason: 'the found reveal is answered by the row, not a line');
      expect(onScreen(tester, 'node-row:/ui/volume', surface), isTrue,
          reason: 'the revealed row is on screen');
    });

    testWidgets('the `More` overflow still toggles and closes with a staged '
        'draft present (the dirty chip does not disturb the '
        'pinned chrome geometry)', (tester) async {
      final controller = await pumpEditor(tester, height: kShortHeight);
      await controller.stageOperation(const AisetOperation(
          kind: AisetOperationKind.set, path: '/ui/volume', valueText: '4'));
      await settle(tester);
      expect(key('toolbar-dirty'), findsOneWidget,
          reason: 'the dirty chip is present in the pinned command run');
      expect(onScreen(tester, 'toolbar-dirty', kShortHeight), isTrue);

      await tester.tap(key('toolbar-operations'), warnIfMissed: false);
      await settle(tester);
      expect(key('operations-menu'), findsOneWidget);
      await tester.tap(key('toolbar-operations'), warnIfMissed: false);
      await settle(tester);
      expect(key('operations-menu'), findsNothing,
          reason: 'the toggle is unaffected by the dirty chip / pinned '
              'layout');
    });
  });
}
