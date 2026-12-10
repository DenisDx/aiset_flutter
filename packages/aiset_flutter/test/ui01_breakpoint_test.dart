// UI-01 (`proposal_stage3_editor_vertical_slice.md`: "editor driven purely
// by public controller API; layout adapts narrow vs wide (widget tests at 2
// breakpoints)"): the automated half of the claim the manual Playwright
// width sweep only covered by eye.
//
// THE SHIPPED SHAPE (`proposal_1.md` VISUAL row 2, all three sub-clauses):
//
//  * The form is CENTERED and capped: the tree is
//    `min(surface, 840)` wide (`_kAisetFormMaxWidth`), so
//    dividers stop stretching across a desktop viewport.
//  * A row's content is RESPONSIVE, and this file is where
//    both halves of that are pinned. The row reads its own
//    available width out of a `LayoutBuilder`:
//      - WIDE (at least two name columns plus their gaps fit): a
//        TWO-COLUMN row — the fixed-width name column
//        (`kAisetNameColumnWidth`, title plus, while the technical
//        details are open, the stored key underneath it) and the
//        value group (value + indicator chips) in
//        the remaining space. Every sibling therefore starts its
//        value at the SAME x; that is "align names and values across
//        siblings", pinned by `editor_row_alignment_test.dart`.
//      - COMPACT (360 px): the content-aware `Wrap` flow —
//        each part at its natural width, a part that does not fit moving
//        to the next run. NOT a blanket stack: a short value
//        still shares the title's line at 360 px (asserted
//        below), and no control is ever shrunk.
//  * The technical key/type text lives behind the global
//    `details-technical-toggle` disclosure, so these
//    row-level tests EXPAND it when they measure
//    `row-key:`/`row-type:`. Collapsed (the shipped default) a row's
//    first line is title + value + the security/state indicators, and
//    `row-key:`/`row-type:` are ABSENT — pinned by
//    `editor_details_disclosure_test.dart`.
//
// So the honest statement of the old "no width constant, no
// `LayoutBuilder`, purely fluid" claim is now: the
// form caps its width at 840 and centers, and a row switches
// between a columnar and a wrapping shape from the width it
// actually got. Nothing here clips, and the
// description line stays a stable `Column` child of
// the row block, below the first line at BOTH widths.
//
// Assertions read PAINTED GEOMETRY of the real rendered parts keyed by
// their own `ValueKey` (the `editor_row_alignment_test.dart` pattern) and are
// expressed RELATIVELY: same line, next line, inside the tree. Nothing here
// depends on the fallback font metrics, and a regression to a single
// fixed width contradicts one of the two directions.
// "Same line" compares vertical CENTERS within 1 px because
// `Wrap(crossAxisAlignment: WrapCrossAlignment.center)` centers the mixed
// caption/title/field sizes, so their TOPS legitimately differ by ~2 px.
import 'package:aiset_flutter/aiset_flutter.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_utils/render_fixtures.dart';
import 'test_utils/tools_menu.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// The two swept breakpoints, in logical px.
  const double kNarrowWidth = 360;
  const double kWideWidth = 1600;

  /// Tall enough that the WHOLE tree lays out on one surface (the narrow
  /// layout measures ~811 px of content), so no part is offstage
  /// and no scroll offset can move a rect.
  const double kSurfaceHeight = 2000;

  Finder key(String keyName) =>
      find.byKey(ValueKey<String>(keyName), skipOffstage: false);

  Rect rectAt(WidgetTester tester, String keyName) =>
      tester.getRect(key(keyName));

  double centerY(WidgetTester tester, String keyName) =>
      rectAt(tester, keyName).center.dy;

  double dyBetween(WidgetTester tester, String a, String b) =>
      (centerY(tester, a) - centerY(tester, b)).abs();

  /// Pumps [controller]'s editor on a [width]-wide surface and returns every
  /// overflow complaint reported while laying out and painting.
  ///
  /// A `RenderFlex` overflow cannot be missed by accident:
  /// `debug_overflow_indicator.dart` reports it through
  /// `FlutterError.reportError` (and the message reaches the console via
  /// `debugPrint`), so both channels are captured here. The
  /// original handlers are restored immediately, and the binding
  /// still receives the error, so an overflow fails the run twice over.
  Future<List<String>> pumpEditor(
    WidgetTester tester,
    AisetEditorController controller,
    double width,
  ) async {
    final reported = <String>[];
    final previousError = FlutterError.onError;
    final previousPrint = debugPrint;
    void capture(Object? message) => reported.add('$message');
    FlutterError.onError = (FlutterErrorDetails details) {
      capture(details.exception);
      previousError?.call(details);
    };
    debugPrint = (String? message, {int? wrapWidth}) => capture(message);
    addTearDown(() {
      FlutterError.onError = previousError;
      debugPrint = previousPrint;
    });
    tester.view.physicalSize = Size(width, kSurfaceHeight);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(AisetEditor(controller: controller));
    await tester.pump();
    FlutterError.onError = previousError;
    debugPrint = previousPrint;
    return reported.where((m) => m.contains('overflowed')).toList();
  }

  void expectNoOverflow(List<String> reported, double width) {
    expect(reported, isEmpty,
        reason: 'content that overflows at ${width}px cannot be seen: $reported');
  }

  /// proposal_1 VISUAL row 2 caps the form at a fixed
  /// maximum width and centers it, so at a wide viewport the
  /// tree is NO LONGER the full surface width — it is
  /// `min(surface, cap)`. This mirrors the private
  /// `_kAisetFormMaxWidth` in `aiset_editor.dart`; if the
  /// cap changes there, this constant changes too.
  const double kFormCap = 840;

  /// The "adapts, never clips" guard: the tree takes the SURFACE
  /// width up to the form cap, and every named part stays inside it
  /// horizontally.
  void expectInsideTree(WidgetTester tester, List<String> keyNames) {
    final tree = rectAt(tester, 'aiset-editor-tree');
    expect(tree.width,
        closeTo(
            tester.view.physicalSize.width < kFormCap
                ? tester.view.physicalSize.width
                : kFormCap,
            0.01),
        reason: 'the tree fills the available width up to the form cap; a '
            'fixed layout that ignores the surface would not');
    for (final name in keyNames) {
      final part = rectAt(tester, name);
      expect(part.left, greaterThanOrEqualTo(tree.left),
          reason: '$name escapes the tree on the left');
      expect(part.right, lessThanOrEqualTo(tree.right),
          reason: '$name is clipped horizontally at ${tree.width}px');
    }
  }

  // `/ui/voice` is the fixture row with EVERY part: a type chip, a title,
  // a key caption, a value and a description. It is also the row the
  // disclosure probe reads (`row-key:` exists only while the
  // details are open).
  const String row = '/ui/voice';

  // `/api/token` is the row whose VALUE group cannot fit beside its title at
  // 360 px: the secret value plus the `secret` indicator
  // group is the widest trailing content in the fixture.
  const String longGroupRow = '/api/token';

  /// Drives the global technical-details disclosure to [open] and settles.
  ///
  /// Needed because the editor's own `State` SURVIVES a `pumpWidget` of a
  /// new `AisetEditor` (same widget type and key → `Widget.canUpdate`), which
  /// is exactly why `proposal_1.md` 119-121's "opening details must not
  /// reset the draft or focus" holds. A test that pumps more than once
  /// therefore cannot assume the disclosure starts closed: it names the
  /// state it wants and this makes it so, then verifies the observable
  /// consequence (`row-key:` on screen or not).
  Future<void> setDetails(WidgetTester tester, {required bool open}) async {
    final isExpanded = key('row-key:$row').evaluate().isNotEmpty;
    if (isExpanded != open) {
      await tester.tap(key('details-technical-toggle'), warnIfMissed: false);
      await tester.pump();
    }
    expect(key('row-key:$row').evaluate().isNotEmpty, open,
        reason: 'the disclosure is now ${open ? "OPEN" : "CLOSED"} for the '
            'measurements below');
  }

  group('UI-01 breakpoint: a settings row reflows its value line', () {
    testWidgets('1600 px with the details open: title, value and '
        'type share ONE horizontal line, and the key sits under the '
        'title inside the fixed name column (VISUAL row 2: the technical '
        'text is available, the value column is aligned)',
        (tester) async {
      final controller = await openRenderController();
      final reported = await pumpEditor(tester, controller, kWideWidth);
      expectNoOverflow(reported, kWideWidth);
      await setDetails(tester, open: true);
      expect(tester.takeException(), isNull,
          reason: 'expanding the details must not overflow anything at '
              '${kWideWidth}px');

      final title = rectAt(tester, 'row-title:$row');
      expect(dyBetween(tester, 'row-type:$row', 'row-title:$row'),
          lessThanOrEqualTo(1));
      expect(dyBetween(tester, 'row-value:$row', 'row-title:$row'),
          lessThanOrEqualTo(1),
          reason: 'a wide surface gives the value its place on the first '
              'line instead of a run of its own');
      // They also genuinely FLOW left to right: sharing a center alone
      // would also be true of a stack.
      expect(title.right, lessThan(rectAt(tester, 'row-value:$row').left));
      expect(rectAt(tester, 'row-type:$row').left,
          greaterThan(rectAt(tester, 'row-value:$row').right));
      // The stored key is the SECOND line of the name column, not a
      // competitor for the value's line (row 2's "repeated keys such as
      // `Volume volume` compete with the human label" defect).
      final keyRect = rectAt(tester, 'row-key:$row');
      expect(keyRect.top, greaterThanOrEqualTo(title.bottom),
          reason: 'the key sits below the title, so the title keeps its '
              'own line');
      expect(keyRect.left, closeTo(title.left, 0.01),
          reason: 'title and key share the name column\'s left edge');
      expect(keyRect.right, lessThan(rectAt(tester, 'row-value:$row').left));
      expectInsideTree(tester, [
        'row-type:$row',
        'row-title:$row',
        'row-key:$row',
        'row-value:$row',
        'row-description:$row',
      ]);
    });

    testWidgets('360 px with the details open: title and key stay together and '
        'the value group moves to a run of its own (compact stacking happens '
        'INSIDE the row, and the two-column threshold really '
        'flips)', (tester) async {
      final controller = await openRenderController();
      final reported = await pumpEditor(tester, controller, kNarrowWidth);
      expectNoOverflow(reported, kNarrowWidth);
      await setDetails(tester, open: true);
      expect(tester.takeException(), isNull);

      final title = rectAt(tester, 'row-title:$row');
      expect(dyBetween(tester, 'row-key:$row', 'row-title:$row'),
          lessThanOrEqualTo(1));
      expect(rectAt(tester, 'row-type:$row').top, greaterThan(title.bottom),
          reason: 'the trailing metadata wraps rather than clipping the row');
      // The compact shape starts the value back at the row's
      // CONTENT edge (the token indent, not a name column), so no
      // part is stranded past the surface.
      //
      // TEST RETARGETED by `ui-2-layout` (report2/AISET-11): the content
      // edge used to be `density.rowHorizontal + indent * depth`
      // because the row block padded itself by the density token
      // plus the depth. The depth is now a slot INSIDE a
      // constant content inset, and that inset is the
      // form's `gutter` (16) while the form is a compact
      // one — which is the defect AISET-11 reports (row text at
      // 8 px next to a host card inset by 16). The DEPTH term and the
      // toggle slot are unchanged, so the invariant this
      // test is about (the compact value sits at the row's
      // content edge, not at the wide column's x) still
      // discriminates.
      final tree = rectAt(tester, 'aiset-editor-tree');
      final fallback = AisetTheme.fallback;
      final contentEdge = fallback.spacing.gutter +
          fallback.spacing.indent * 2 +
          fallback.spacing.toggleSlot;
      expect(rectAt(tester, 'row-value:$row').left - tree.left,
          closeTo(contentEdge, 0.01),
          reason: 'at a compact width the value flows after the title '
              'instead of being pinned to the wide name column');
      expect(rectAt(tester, 'row-value:$row').left,
          lessThan(rectAt(tester, 'row-title:$row').right + 200),
          reason: 'non-vacuity: the value is NOT at the wide '
              'layout\'s fixed 260px column x');
      expectInsideTree(tester, [
        'row-type:$row',
        'row-title:$row',
        'row-key:$row',
        'row-value:$row',
        'row-description:$row',
      ]);
    });

    testWidgets('a short value stays on the first line at BOTH widths: the '
        'reflow is content-aware, not a blanket stack', (tester) async {
      const String shortRow = '/ui/volume'; // title + a 1-char value
      final controller = await openRenderController();

      final wideReported = await pumpEditor(tester, controller, kWideWidth);
      final wideDy = dyBetween(tester, 'row-value:$shortRow', 'row-title:$shortRow');
      final narrowReported = await pumpEditor(tester, controller, kNarrowWidth);
      final narrowDy = dyBetween(tester, 'row-value:$shortRow', 'row-title:$shortRow');

      expectNoOverflow(wideReported, kWideWidth);
      expectNoOverflow(narrowReported, kNarrowWidth);
      expect(wideDy, lessThanOrEqualTo(1));
      expect(narrowDy, lessThanOrEqualTo(1),
          reason: 'the short value still fits at 360px; wrapping it anyway '
              'would mean the layout stopped measuring its content');
    });

    testWidgets('the description stays below the first line at both widths, '
        'and opening the technical details is paid for in HEIGHT, not width '
        '(VISUAL row 2: compact screens stack within a section instead of '
        'shrinking the controls)', (tester) async {
      final controller = await openRenderController();

      // COLLAPSED (the shipped default) at both widths.
      final wideReported = await pumpEditor(tester, controller, kWideWidth);
      final wideCollapsed = rectAt(tester, 'node-row:$row');
      final wideTitle = rectAt(tester, 'row-title:$row');
      final wideDescription = rectAt(tester, 'row-description:$row');
      final narrowReported = await pumpEditor(tester, controller, kNarrowWidth);
      final narrowCollapsed = rectAt(tester, 'node-row:$row');
      final narrowTitle = rectAt(tester, 'row-title:$row');
      final narrowDescription = rectAt(tester, 'row-description:$row');

      expectNoOverflow(wideReported, kWideWidth);
      expectNoOverflow(narrowReported, kNarrowWidth);

      // Stable shape: the description is the row block's own line BELOW the
      // first line at either width.
      expect(wideDescription.top, greaterThan(wideTitle.bottom));
      expect(narrowDescription.top, greaterThan(narrowTitle.bottom));
      // Adaptivity: the block tracks the surface up to the
      // form cap. A fixed-width layout would instead clip (guarded
      // by `expectInsideTree`). proposal_1 VISUAL row 2: at the
      // WIDE viewport the row is now the capped, centered width
      // (840), not the full surface; at the NARROW viewport the cap
      // is not reached, so the row still tracks the surface.
      expect(wideCollapsed.width, closeTo(kFormCap, 0.01));
      expect(narrowCollapsed.width, closeTo(kNarrowWidth, 0.01));
      // proposal_1 VISUAL row 2 centers the form, so at the
      // wide (capped) viewport every row's absolute page-x is
      // offset by (surface − cap)/2. The claim here is that
      // the shape does not move the description's DEPTH INDENT —
      // a within-tree relationship — so each side is anchored on
      // its own row box (which stays full-bleed to the tree).
      //
      // TEST RETARGETED by `ui-2-layout` (report2/AISET-11): the two
      // sides used to be equal absolutely, because the row
      // block's inset was the SAME `density.rowHorizontal` at
      // every width. The compact form now insets its content
      // column by the form `gutter` (the defect AISET-11
      // reports: 8 px of text against a host's 16 px cards), so the
      // invariant is the DEPTH INDENT, measured from each side's own
      // content inset — which is exactly what this test
      // discriminates: any shape change that moved the
      // description relative to its row's content edge still fails.
      final fallback = AisetTheme.fallback;
      expect(
          narrowDescription.left -
              narrowCollapsed.left -
              fallback.spacing.gutter,
          closeTo(
              wideDescription.left -
                  wideCollapsed.left -
                  fallback.density.rowHorizontal,
              0.01),
          reason: 'the layout shape must not move the depth indent of the '
              'description line (each side measured from its own '
              'content inset)');

      // -- the same two surfaces, details OPEN --
      // The key/type text has to go SOMEWHERE; row 2's rule is that a
      // compact screen pays for it in another run and never
      // shrinks or widens a control.
      await setDetails(tester, open: true);
      final narrowExpanded = rectAt(tester, 'node-row:$row');
      expect(tester.takeException(), isNull,
          reason: 'expanding the details at ${kNarrowWidth}px overflows nothing');
      expect(narrowExpanded.width, closeTo(narrowCollapsed.width, 0.01),
          reason: 'the row is the same width either way: the added '
              'technical text never widens the block');
      expect(narrowExpanded.height, greaterThan(narrowCollapsed.height),
          reason: 'the key and the type add a run to the same row, '
              'so the row grows DOWNWARD at a compact width');

      await pumpEditor(tester, await openRenderController(), kWideWidth);
      await setDetails(tester, open: true);
      final wideExpanded = rectAt(tester, 'node-row:$row');
      expect(tester.takeException(), isNull);
      expect(wideExpanded.width, closeTo(kFormCap, 0.01),
          reason: 'and the capped wide row keeps its width too');
      expect(wideExpanded.height, greaterThan(wideCollapsed.height),
          reason: 'the key line lands inside the fixed name column, so '
              'the wide row also pays in height');
      expect(wideExpanded.height, lessThan(narrowExpanded.height),
          reason: 'the same content costs the narrow surface MORE '
              'height, which is exactly what "stack within the '
              'section instead of shrinking the controls" means');
    });

    testWidgets('a value group that does not fit at 360 px moves to runs of '
        'its OWN and keeps every control\'s intrinsic width '
        '(VISUAL row 2: "stack within a section instead of shrinking the '
        'controls"; no blanket stack — see the short-value test above)',
        (tester) async {
      // `/api/token` is the fixture's widest trailing content: a masked
      // secret value, its `Reveal` affordance, the
      // type chip (details open) and the `secret`
      // indicator. At 360 px none of that fits beside the
      // title, and the row must grow DOWNWARD rather
      // than squeeze a control.
      final controller = await openRenderController();
      final reported = await pumpEditor(tester, controller, kWideWidth);
      expectNoOverflow(reported, kWideWidth);
      await setDetails(tester, open: true);
      // The SAME parts at the capped wide layout, as
      // the reference for "intrinsic width did not change".
      final wideChip = rectAt(tester, 'chip-secret:$longGroupRow');
      final wideValue = rectAt(tester, 'row-value:$longGroupRow');

      final narrowReported = await pumpEditor(tester, controller, kNarrowWidth);
      expectNoOverflow(narrowReported, kNarrowWidth);
      await setDetails(tester, open: true);
      expect(tester.takeException(), isNull,
          reason: 'stacking at ${kNarrowWidth}px overflows nothing');

      final tree = rectAt(tester, 'aiset-editor-tree');
      final fallback = AisetTheme.fallback;
      final title = rectAt(tester, 'row-title:$longGroupRow');
      final value = rectAt(tester, 'row-value:$longGroupRow');
      final chip = rectAt(tester, 'chip-secret:$longGroupRow');

      // The value group is on a run BELOW the title…
      expect(value.top, greaterThan(title.bottom),
          reason: 'the group that does not fit moved down instead of being '
              'squeezed onto the title\'s line');
      // …and it starts at the row's CONTENT edge, i.e. a wrapped
      // run is not indented behind the title.
      //
      // TEST RETARGETED by `ui-2-layout` (report2/AISET-11): the content
      // edge of a COMPACT form is the form's `gutter`
      // (16), not the `density.rowHorizontal` token (8) —
      // that inset change IS the fix, and the depth slot
      // plus the toggle slot it also names are unchanged.
      final contentEdge = fallback.spacing.gutter +
          fallback.spacing.indent * 2 +
          fallback.spacing.toggleSlot;
      expect(value.left - tree.left, closeTo(contentEdge, 0.01),
          reason: 'the wrapped run starts at the depth-2 content edge: '
              'nothing is pushed or shrunk to make room');
      // The controls kept their intrinsic size: the mask line
      // and the `secret` indicator are exactly as
      // wide as they are on the wide layout, where they had
      // room. A layout that "shrank the controls" to
      // fit the line would change one of these two.
      expect(value.width, closeTo(wideValue.width, 0.01),
          reason: 'the value line did not shrink to fit the title');
      expect(chip.width, closeTo(wideChip.width, 0.01),
          reason: 'the security indicator keeps its own width either way');
      // The security indicator is STILL on screen with the details
      // open, i.e. stacking never hid it.
      expect(chip.top, greaterThan(value.bottom),
          reason: 'the flag group took a third run below the value '
              'instead of overlapping it');
      expectInsideTree(tester, [
        'row-title:$longGroupRow',
        'row-key:$longGroupRow',
        'row-value:$longGroupRow',
        'row-type:$longGroupRow',
        'chip-secret:$longGroupRow',
        'row-reveal:$longGroupRow',
      ]);
    });
  });

  // -- the toolbar line -----------------------------------------------------

  group('UI-01 breakpoint: the toolbar reflows its command run', () {
    // §7's TOP-LEVEL command run: six equal-width controls —
    // Validate, Apply changes (N), Discard, Reload, Details and the one
    // remaining overflow, `Tools…`. The two inline overflow
    // buttons this list used to name (`toolbar-document`,
    // `toolbar-operations`) are retired, and Reload plus the
    // technical-details disclosure joined the row (§6/R4, §7).
    const List<String> buttons = ToolbarRow.keys;

    /// How many painted runs (horizontal lines) the command run
    /// occupies: §7's fallback is a WRAP, so "the row fits" and
    /// "the row is on one line" are different claims and this file
    /// must not confuse them.
    int runCount(WidgetTester tester) =>
        <double>{for (final name in buttons) centerY(tester, name)}.length;

    /// The controls that share the TOPMOST run.
    int firstRunCount(WidgetTester tester) {
      final top = <double>{for (final name in buttons) centerY(tester, name)}
          .reduce((a, b) => a < b ? a : b);
      return buttons
          .where((name) => (centerY(tester, name) - top).abs() < 1.0)
          .length;
    }

    testWidgets('at 1600 px the run packs several controls on one line, '
        'keeps §7\'s order, and stays inside the capped form',
        (tester) async {
      final controller = await openRenderController();
      final reported = await pumpEditor(tester, controller, kWideWidth);
      // ui-r2b restatement of the old "one run at 1600 px".
      // §7 sizes EVERY control to the widest label of the group and
      // VISUAL row 2 caps the form at 840 px, so the six cannot
      // share one line at any shipped width: the row takes the
      // compact-width fallback the user chose (2026-12-09).
      // What the old case really protected is that a
      // WIDE surface does not fragment the command run — that is
      // pinned below, against the narrow breakpoint's behavior
      // rather than against a pixel count.
      expect(firstRunCount(tester), greaterThanOrEqualTo(2),
          reason: 'a wide surface puts as many of the equal-width controls '
              'on one line as the 840-capped form holds; one per line at '
              '1600 px would mean the row ignores its width');
      expect(runCount(tester), lessThan(buttons.length),
          reason: 'and the run is NOT a one-control-per-line cascade '
              'at the wide breakpoint');
      // §7's order survives the wrap: reading the
      // controls by (top, then left) must give the declared order.
      final ordered = <String>[...buttons]
        ..sort((a, b) {
          final ra = rectAt(tester, a);
          final rb = rectAt(tester, b);
          return (ra.top - rb.top).abs() > 1.0
              ? ra.top.compareTo(rb.top)
              : ra.left.compareTo(rb.left);
        });
      expect(ordered, buttons,
          reason: 'wrapping re-flows the command run, it does not '
              're-order it');
      expectInsideTree(tester, buttons);
      expectNoOverflow(reported, kWideWidth);
    });

    testWidgets('the commands wrap below the first run at 360 px, and '
        'the wrapped command stays inside the surface', (tester) async {
      final controller = await openRenderController();
      final reported = await pumpEditor(tester, controller, kNarrowWidth);
      final firstRun = rectAt(tester, buttons.first);
      // §7: the overflow is the LAST control of the run, so
      // it is the one that wraps below the first when the row is
      // narrow (the retired `toolbar-operations` held that place).
      expect(centerY(tester, 'toolbar-tools'), greaterThan(firstRun.bottom),
          reason: 'the command that does not fit must wrap BELOW the run '
              'instead of being clipped at the surface edge');
      expect(runCount(tester), greaterThan(1),
          reason: 'the narrow surface really does force more than one run');
      expectInsideTree(tester, buttons);
      expectNoOverflow(reported, kNarrowWidth);
    });
  });
}
