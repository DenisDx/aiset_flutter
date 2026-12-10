import 'package:aiset_core/aiset_core.dart';
import 'package:aiset_flutter/aiset_flutter.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_utils/render_fixtures.dart';

// Review findings UI1-01 / UI1-02 and the item-3 anti-mutation
// contract of the `ui-1-fixes` round.
//
// The pinned layout stacks the UNCAPPED rows (the command run and the
// search FIELD bar) above a CAPPED chrome band and an `Expanded` tree
// viewport, so the surface must hold `uncapped rows + band + tree
// strip`. Those rows are WRAPPED TEXT: their height is a staircase in
// the text scale, not a linear function of it, which is what both
// findings are about.
//
// ui-r2b RETARGET (`proposal_ui_update1.md` §7). This file measures
// the CHROME, and r2b changed the chrome, so two things here had to
// move and NEITHER is a weakened assertion:
//
//  * the worst in-flow state no longer contains an open overflow
//    LIST: the two inline lists (`toolbar-document`,
//    `toolbar-operations`) are retired and the single `toolbar-tools`
//    menu is presented through the §2 seam, so it FLOATS. The driver
//    still opens that menu and dismisses it through its own scrim, and
//    it ASSERTS with the surface mounted that the form's top and the
//    tree viewport's top did not move one pixel: the §7 promise,
//    measured inside the grid rather than only in
//    `editor_toolbar_tools_menu_test.dart`.
//  * the command run can now WRAP TO MORE RUNS (six equal-width
//    controls instead of five natural-width ones), which is this
//    round's UI1-02 risk: a taller toolbar over an unchanged reserve
//    is exactly what RS-03 exists to catch. The envelope was
//    re-measured over the whole rung × scalar grid; the rungs are
//    unchanged because the switching height is identical at every one
//    of the 63 cells (numbers in `_AisetChromeReserveTable`'s
//    doc and in the round report).
//
//  * UI1-01 — a reserve that OVER-states at low scalars capped the
//    band below the height of a status line, so the status line and
//    its chips were a clipped sliver.
//  * UI1-02 — the same linear model UNDER-states above ≈2.4× at
//    compact widths, so the predicate chose the pinned shape although
//    the rows did not fit and the root `Column` reported
//    `RenderFlex overflowed by 244 pixels on the bottom`.
//
// What this file pins is the OBSERVABLE geometry, so no mutated
// constant can pass it:
//
//  * SW-01 — the acceptance grid: widths {360, 1280} × text scalars
//    {1, 1.3, 2, 2.75, 3, 4} × heights {260, 480, 580, 760, 900,
//    1780} lay out with NO exception in either shape, and
//    the shape is self-consistent (one band iff pinned; the
//    disclosure rendered exactly once).
//  * SW-02 — the same grid in the WORST reachable chrome state.
//  * RS-03 — for every (width, scalar) the file
//    BISECTS the smallest surface that pins and drives the worst
//    state THERE. A reserve below the worst-state height
//    overflows exactly at that boundary; a reserve so large that
//    nothing pins fails the search.
//  * RS-04 — the UI1-01 guard, three ways at once: the band's
//    CEILING (`aiset-editor-chrome`'s own `maxHeight`), the painted
//    band with content taller than the ceiling (the Doctor report),
//    and the tree viewport's floor. Plus the band's inner scroll,
//    which is what keeps the status line REACHABLE rather than
//    merely tall enough.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Finder key(String name) =>
      find.byKey(ValueKey<String>(name), skipOffstage: false);

  Rect rect(WidgetTester tester, String name) => tester.getRect(key(name));

  bool onScreen(WidgetTester tester, String name, double surfaceHeight) {
    final r = rect(tester, name);
    return r.top >= -0.01 && r.bottom <= surfaceHeight + 0.01;
  }

  Future<AisetEditorController> pumpEditor(
    WidgetTester tester, {
    required double width,
    required double height,
    double scale = 1.0,
    bool reader = false,
    AisetMemoryStorage? store,
  }) async {
    tester.view.physicalSize = Size(width, height);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final controller = await openRenderController(
        store: store,
        principal: reader
            ? Principal.demo().withoutPermissions([AisetPermission.readSecret])
            : null);
    // `fromView` rather than a bare `MediaQueryData`: the bare
    // form REPLACES the scope, so `MediaQuery.size` becomes
    // `Size.zero` and `AisetEditorPanel.heightForViewport` caps every
    // operation panel to 0 px — a shape no host has. The
    // panels must size off the real viewport for the band tests below
    // to measure the layout and not the artifact.
    await tester.pumpWidget(MediaQuery(
      data: MediaQueryData.fromView(tester.view)
          .copyWith(textScaler: TextScaler.linear(scale)),
      child: AisetEditor(controller: controller),
    ));
    await tester.pump();
    return controller;
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 4; i++) {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
    }
  }

  bool pinned(WidgetTester tester) =>
      key('aiset-editor-chrome').evaluate().isNotEmpty;

  /// The current pixels of the viewport scrollable of the keyed
  /// widget: the drag-independent way to say "this
  /// surface scrolled and that one did not", because
  /// painted tops also move when the §D0 tap-outside closes a
  /// command list.
  double scrollPixels(WidgetTester tester, String name) => tester
      .state<ScrollableState>(find.descendant(
          of: key(name), matching: find.byType(Scrollable)))
      .position
      .pixels;

  /// Taps [name] when it exists, bringing it into its own
  /// scrollable first when it has one.
  ///
  /// The existence guard is what makes this usable across the
  /// whole grid: a `More` entry that a principal cannot see,
  /// or a diagnostics panel with no issue, simply is not there to
  /// open. Best-effort here is honest because SW-02 and RS-03
  /// ASSERT the resulting worst state (the status line, the hit
  /// rows and, for the reader, the reveal line) rather than trusting
  /// the taps.
  Future<void> tapPresent(WidgetTester tester, String name) async {
    final finder = key(name);
    if (finder.evaluate().isEmpty) return;
    await tester.ensureVisible(finder);
    await settle(tester);
    await tester.tap(finder, warnIfMissed: false);
    await settle(tester);
  }

  /// The worst reachable chrome state AS OF ui-r2b: the `Tools…` menu
  /// opened and dismissed again (it FLOATS, so this proves the open
  /// surface costs the pinned stack nothing), one staged operation
  /// (the dirty chip line, which IS in flow), a Validate status line,
  /// a typed query (so the clear command and the hit rows exist) and,
  /// for a principal without `readSecret`, the withheld-reveal feedback
  /// line under the field bar.
  ///
  /// [tag] labels the grid cell for the assertions this driver makes
  /// about the menu, so a failure names its cell.
  ///
  /// Pre-r2b this driver opened BOTH inline overflow lists at
  /// once (UI1-DOC-02 pinned that as legal). Those lists are gone:
  /// their height is no longer part of the measured envelope, and
  /// their entry POINTS are what `toolbar-tools` now holds.
  Future<void> driveWorstState(
    WidgetTester tester,
    AisetEditorController controller, {
    required bool withRevealLine,
    String tag = '',
  }) async {
    // Open the ONE overflow and dismiss it through its own scrim. The
    // surface must actually be MOUNTED for the check below to mean
    // anything, so that is asserted rather than assumed.
    // The witness is the tree VIEWPORT's top, and deliberately
    // NOT the form's top: in the FALLBACK shape the whole
    // chrome lives inside `aiset-editor-scroll`, so the
    // `ensureVisible` that `tapPresent` performs legitimately scrolls
    // the form itself. The viewport box is the thing
    // §7 must not move: an in-flow overflow used to
    // insert a list between the command run and the content, and
    // in the pinned shape that pushes `aiset-editor-scroll` down.
    final scrollTopBefore = tester.getRect(key('aiset-editor-scroll')).top;
    final scrollBottomBefore =
        tester.getRect(key('aiset-editor-scroll')).bottom;
    await tapPresent(tester, 'toolbar-tools');
    expect(key('chrome-menu:toolbar-tools'), findsOneWidget,
        reason: 'precondition: the Tools… menu is mounted, so the no-push '
            'assertions below are not reading a no-op tap ($tag)');
    expect(tester.getRect(key('aiset-editor-scroll')).top,
        closeTo(scrollTopBefore, 0.01),
        reason: '§7: a floating menu must not push the tree viewport down '
            '($tag)');
    expect(tester.getRect(key('aiset-editor-scroll')).bottom,
        closeTo(scrollBottomBefore, 0.01),
        reason: '§7: and it must not shrink it either ($tag)');
    // Dismiss through the scrim, at a point GUARANTEED outside the
    // anchored surface: the menu hangs below the
    // `Tools…` button, so the top edge of the scrim is always free of
    // it (tapping the scrim's CENTER would hit the panel
    // itself once the text scale makes it tall).
    final scrim = key('chrome-scrim:toolbar-tools');
    if (scrim.evaluate().isNotEmpty) {
      await tester.tapAt(Offset(tester.getRect(scrim).center.dx,
          tester.getRect(scrim).top + 2));
      await settle(tester);
    } else {
      // §2's inline path has no scrim: the list is in flow and the
      // button itself is the toggle.
      await tapPresent(tester, 'toolbar-tools');
    }
    expect(key('chrome-menu:toolbar-tools'), findsNothing,
        reason: 'the scrim dismissed the menu and its entries left with it — '
            'correct §7 behavior, asserted deliberately ($tag)');
    await tapPresent(tester, 'toolbar-validate');
    await controller.stageOperation(const AisetOperation(
        kind: AisetOperationKind.set, path: '/ui/volume', valueText: '4'));
    await settle(tester);
    await tester.enterText(key('search-field'), 'api');
    await settle(tester);
    if (withRevealLine && key('reveal-message').evaluate().isEmpty) {
      // The diagnostics panel is expanded by DEFAULT
      // (`_diagnosticsExpanded = true`), so its reveal affordance is
      // there without a tap — tapping the toggle
      // unconditionally would COLLAPSE the panel and remove it.
      if (key('diagnostics-reveal:doc:0').evaluate().isEmpty) {
        await tapPresent(tester, 'diagnostics-toggle');
      }
      await tapPresent(tester, 'diagnostics-reveal:doc:0');
    }
  }

  /// The smallest height in `[low, high]` that chooses the PINNED
  /// shape, or `null` when even [high] does not pin. `LayoutBuilder`
  /// constraints are exact, so a 1 px bisection is meaningful.
  Future<double?> switchingHeight(
    WidgetTester tester, {
    required double width,
    required double scale,
    double low = 120,
    double high = 12000,
  }) async {
    await pumpEditor(tester, width: width, height: high, scale: scale);
    if (!pinned(tester)) return null;
    await pumpEditor(tester, width: width, height: low, scale: scale);
    if (pinned(tester)) return low;
    var lo = low;
    var hi = high;
    while (hi - lo > 1) {
      final mid = (lo + hi) / 2;
      await pumpEditor(tester, width: width, height: mid, scale: scale);
      if (pinned(tester)) {
        hi = mid;
      } else {
        lo = mid;
      }
    }
    return hi;
  }

  /// Raises a REVISION_CONFLICT on top of the draft the caller
  /// already staged: an external write to the same document,
  /// then Apply — the service refuses and the conflict
  /// banner plus the conflict chip render.
  ///
  /// The banner is one of the item-4 band rows and it is tall,
  /// localized text: the honest way to over-fill the
  /// capped band without a host seam (the Doctor report
  /// needs the exported seam the panel tests wire
  /// explicitly, and a reader without `readSecret`
  /// cannot use it at all).
  Future<void> raiseConflict(
      WidgetTester tester, AisetMemoryStorage store) async {
    store.writeExternally(
        kSixLeafDocument.replaceFirst('voice: null', 'voice: "finn"'));
    await settle(tester);
    await tapPresent(tester, 'toolbar-apply');
    await tester.pump(const Duration(seconds: 1));
    await settle(tester);
  }

  const List<double> kGridWidths = <double>[360, 1280];
  const List<double> kGridScales = <double>[1.0, 1.3, 2.0, 2.75, 3.0, 4.0];
  const List<double> kGridHeights = <double>[260, 480, 580, 760, 900, 1780];

  // -- SW-01 / SW-02: the acceptance grid, no exceptions ------------

  testWidgets('SW-01 the acceptance grid lays out exception-free in BOTH '
      'shapes: widths {360,1280} × scales {1,1.3,2,2.75,3,4} × heights '
      '{260,480,580,760,900,1780}, and each shape is self-consistent',
      (tester) async {
    var pinnedSeen = 0;
    var fallbackSeen = 0;
    for (final width in kGridWidths) {
      for (final scale in kGridScales) {
        for (final height in kGridHeights) {
          await pumpEditor(tester, width: width, height: height, scale: scale);
          final isPinned = pinned(tester);
          isPinned ? pinnedSeen++ : fallbackSeen++;
          final tag = '${width.toInt()}×${height.toInt()} at $scale×';
          expect(tester.takeException(), isNull,
              reason: '$tag (${isPinned ? "PINNED" : "fallback"}) must lay '
                  'out without a layout error — this is the UI1-01/UI1-02 '
                  'acceptance sweep');
          expect(key('aiset-editor-chrome'),
              isPinned ? findsOneWidget : findsNothing,
              reason: 'the capped band is a pinned-layout-only surface: $tag');
          expect(key('aiset-editor-scroll'), findsOneWidget,
              reason: 'a scrolling tree exists in both shapes: $tag');
          expect(key('details-technical-toggle'), findsOneWidget,
              reason: 'the disclosure renders EXACTLY ONCE per shape — since '
                  '§7 it is a control of the command run, which is chrome in '
                  'BOTH shapes, and a leftover copy in the tree '
                  'body would be two boxes under one key: $tag');
        }
      }
    }
    // Non-vacuity: the grid must exercise BOTH arms,
    // otherwise "exception-free" would be a claim about
    // one shape only.
    expect(pinnedSeen, greaterThan(0),
        reason: 'the grid pins somewhere (otherwise the predicate is '
            'dead and UI1-02 cannot be judged)');
    expect(fallbackSeen, greaterThan(0),
        reason: 'the grid falls back somewhere (otherwise the predicate never '
            'refuses, which IS UI1-02)');
  });

  testWidgets('SW-02 the same grid in the WORST reachable chrome state is '
      'exception-free, and the worst state really was reached (a reserve '
      'that under-states any state fails here)', (tester) async {
    for (final width in kGridWidths) {
      for (final scale in kGridScales) {
        for (final height in kGridHeights) {
          final tag = '${width.toInt()}×${height.toInt()} at $scale×';
          final isReader = scale >= 2.0;
          final controller = await pumpEditor(tester,
              width: width, height: height, scale: scale, reader: isReader);
          await driveWorstState(tester, controller,
              withRevealLine: isReader, tag: tag);
          // The state is the worst one, not a silent
          // no-op: the command run shows its lists, the
          // status line exists, and a typed query answers with
          // the hit list.
          expect(key('toolbar-status'), findsOneWidget,
              reason: 'a Validate status line must exist in the worst '
                  'state: $tag');
          expect(key('toolbar-dirty'), findsOneWidget,
              reason: 'the staged operation must show the dirty chip: $tag');
          expect(key('search-results'), findsOneWidget,
              reason: 'the typed query must produce the hit list (the '
                  'scrolling half of the split): $tag');
          if (isReader) {
            expect(key('reveal-message'), findsOneWidget,
                reason: 'the withheld-reveal line is part of the measured '
                    'worst state and it grows the PINNED field bar: $tag');
          }
          expect(tester.takeException(), isNull,
              reason: 'the worst state (both command lists open, a staged '
                  'operation, a status line, a typed query'
                  '${isReader ? " and the reveal line" : ""}) on $tag '
                  '(${pinned(tester) ? "PINNED" : "fallback"}) must not '
                  'overflow the pinned stack');
        }
      }
    }
  });

  // -- RS-03: the switching height IS the measured envelope -----------

  testWidgets('RS-03 at the SMALLEST pinning height of every (width, scalar) '
      'the worst state still fits the pinned stack and every pinned row is on '
      'screen (UI1-02: the reserve is an upper envelope, not a growth guess)',
      (tester) async {
    for (final width in kGridWidths) {
      for (final scale in kGridScales) {
        final tag = '${width.toInt()} at $scale×';
        final boundary =
            await switchingHeight(tester, width: width, scale: scale);
        expect(boundary, isNotNull,
            reason: 'a 12 000 px surface must be able to pin; a reserve that '
                'over-states everything makes pinning unreachable ($tag)');
        expect(boundary, lessThan(12000),
            reason: 'the switching height is inside the searched range ($tag)');

        // One pixel below the boundary the editor must
        // REFUSE to pin — this is what makes the boundary the
        // predicate's own arithmetic (rows + minUsable band +
        // tree floor) rather than an arbitrarily tall surface.
        await pumpEditor(tester,
            width: width, height: boundary! - 1, scale: scale, reader: true);
        expect(pinned(tester), isFalse,
            reason: 'one pixel below the boundary the editor must fall back '
                '($tag)');

        // The boundary itself pins, and the worst state
        // fits there. The controller is the one THIS
        // editor is bound to: an earlier pump's
        // controller would stage into a widget that is
        // no longer mounted.
        final controller = await pumpEditor(tester,
            width: width, height: boundary, scale: scale, reader: true);
        expect(pinned(tester), isTrue,
            reason: 'precondition: the boundary surface is pinned ($tag)');
        await driveWorstState(tester, controller, withRevealLine: true,
            tag: tag);
        expect(tester.takeException(), isNull,
            reason: 'the worst state at the switching height '
                '(${boundary.toStringAsFixed(0)} px, $tag) must not overflow — '
                'exactly UI1-02, and a reserve below the worst-state height '
                'fails HERE');
        // §7's command run carries the disclosure, so the
        // on-screen obligation report2/AISET-5 puts on a view
        // command now covers all SIX primary controls plus the
        // field, at the smallest surface that still pins.
        for (final name in <String>[
          'toolbar-validate',
          'toolbar-apply',
          'toolbar-revert',
          'toolbar-reload',
          'details-technical-toggle',
          'toolbar-tools',
          'search-field',
        ]) {
          expect(onScreen(tester, name, boundary), isTrue,
              reason: '$name is pinned chrome, so it is on screen even at the '
                  'smallest surface that pins ($tag)');
        }
        // §7's other obligation is that the disclosure is still
        // a CONTROL of this row and not a caption: its
        // visible contract line is the row's own second line, present
        // exactly once, and it is what a reader sees before
        // opening the details (`editor_details_disclosure_test` and
        // `editor_toolbar_tools_menu_test` TT-07/TT-08 prove the
        // toggle itself opens the `row-key:` lines; measuring that
        // here would be a second copy of the same claim).
        expect(key('details-technical-hint'), findsOneWidget,
            reason: 'the disclosure hint line belongs to the command run now '
                '($tag)');
      }
    }
  });

  // -- RS-04: the UI1-01 band guard -----------------------------------

  testWidgets('RS-04 a PINNED band keeps the minimum usable CEILING, paints '
      'min(ceiling, content), shows the status line and chips inside it, '
      'keeps the tree floor, and scrolls its own overflow instead of '
      'clipping it (UI1-01)', (tester) async {
    for (final width in kGridWidths) {
      for (final scale in kGridScales) {
        final boundary =
            await switchingHeight(tester, width: width, scale: scale);
        expect(boundary, isNotNull, reason: 'must pin at a tall surface');
        for (final height in <double>[boundary!, 1780]) {
          final tag = '${width.toInt()}×${height.toInt()} at $scale×';
          final store = AisetMemoryStorage(initialText: kSixLeafDocument);
          final controller = await pumpEditor(tester,
              width: width, height: height, scale: scale, store: store);
          if (!pinned(tester)) continue;
          await driveWorstState(tester, controller, withRevealLine: false,
              tag: tag);
          // The tall band row: the conflict banner is the
          // over-fill, and `driveWorstState` has already staged
          // `/ui/volume`, so the external write + Apply below is
          // refused with a REVISION_CONFLICT.
          await raiseConflict(tester, store);
          expect(key('conflict-title'), findsOneWidget,
              reason: 'precondition: the banner is the tall band row these '
                  'assertions are about ($tag)');

          // (a) The CEILING the layout asked for. This is the direct
          // guard against the UI1-01 mutation "band cap = 0": the
          // band may be SHORTER than this (it shrink-wraps
          // when its content fits), it may never be capped below the
          // minimum usable height while pinned.
          final ceiling = tester
              .widget<ConstrainedBox>(key('aiset-editor-chrome'))
              .constraints
              .maxHeight;
          expect(ceiling, greaterThanOrEqualTo(60 - 0.01),
              reason: 'UI1-01: a pinned band capped under the minimum usable '
                  'height clips the status line and its chips ($tag)');

          // (b) `_ChromeBand`'s documented shape: the painted box is
          // `min(ceiling, content)`.
          final band = rect(tester, 'aiset-editor-chrome');
          final content = tester
              .getSize(find
                  .descendant(
                      of: key('aiset-editor-chrome-scroll'),
                      matching: find.byType(Column))
                  .first)
              .height;
          expect(band.height, closeTo(content < ceiling ? content : ceiling, 0.51),
              reason: 'the band shrink-wraps while its content fits and the '
                  'ceiling binds once it does not ($tag)');
          expect(band.height, lessThanOrEqualTo(ceiling + 0.51),
              reason: 'the band never exceeds its ceiling, which is what '
                  'keeps the tree its floor ($tag)');

          // (c) the status line (`toolbar-status`) and the chips —
          // the content the minimum exists FOR — are band rows
          // inside the band's box, and the banner the
          // band now clips is still REACHABLE through the
          // band's own viewport (clause (e)).
          final status = rect(tester, 'toolbar-status');
          expect(status.top, greaterThanOrEqualTo(band.top - 0.01),
              reason: 'the status line is band content and starts inside the '
                  'band box ($tag)');
          expect(status.left, greaterThanOrEqualTo(band.left - 0.01));
          expect(status.right, lessThanOrEqualTo(band.right + 0.01));
          expect(status.height, greaterThanOrEqualTo(1),
              reason: 'UI1-01: the status line has real height inside the '
                  'pinned band, it is not clipped to a sliver '
                  '($tag)');
          expect(key('status-note-loaded'), findsOneWidget,
              reason: 'the loaded-from chip is a fact the band must be able '
                  'to show ($tag)');
          expect(rect(tester, 'status-chips').top,
              greaterThanOrEqualTo(band.top - 0.01),
              reason: 'the chips are band content too, and they follow the '
                  'status line in the shipped order ($tag)');

          // (d) the tree keeps its floor, BELOW the band.
          final tree = rect(tester, 'aiset-editor-scroll');
          expect(tree.height, greaterThanOrEqualTo(120 - 0.01),
              reason: 'UI1-01: the pinned layout never leaves the tree a strip '
                  'smaller than its floor ($tag)');
          expect(tree.top, greaterThanOrEqualTo(band.bottom - 0.01),
              reason: 'the band is ABOVE the tree viewport — the boundary is '
                  'geometric, not a widget-tree claim ($tag)');

          // (e) when the content DOES exceed the ceiling the
          // overflow is REACHABLE through the band's OWN viewport, and
          // scrolling it leaves the tree's offset alone. The
          // assertion compares SCROLL OFFSETS rather than
          // painted tops on purpose: the pointer-down that starts
          // this drag is also the tap-outside that closes an
          // open command list, which shortens the toolbar and moves
          // everything below it — the shipped
          // §D0 rule, not a layout bug.
          if (content > ceiling + 10) {
            final bandBefore = scrollPixels(tester, 'aiset-editor-chrome-scroll');
            final treeBefore = scrollPixels(tester, 'aiset-editor-scroll');
            final bandHeightBefore = band.height;
            await tester.drag(key('aiset-editor-chrome-scroll'),
                const Offset(0, -40));
            await settle(tester);
            expect(scrollPixels(tester, 'aiset-editor-chrome-scroll'),
                greaterThan(bandBefore),
                reason: 'a drag inside the band scrolls the BAND, so a tall '
                    'conflict banner stays reachable ($tag)');
            expect(scrollPixels(tester, 'aiset-editor-scroll'),
                closeTo(treeBefore, 0.01),
                reason: 'the tree viewport does not scroll when the band '
                    'scrolls — they are two separate surfaces ($tag)');
            expect(rect(tester, 'aiset-editor-chrome').height,
                closeTo(bandHeightBefore, 0.51),
                reason: 'the band keeps its capped box while its content '
                    'scrolls inside it ($tag)');
          }
        }
      }
    }
  });
}
