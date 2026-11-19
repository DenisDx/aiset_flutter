// UI-01 (`proposal_stage3_editor_vertical_slice.md`: "editor driven purely
// by public controller API; layout adapts narrow vs wide (widget tests at 2
// breakpoints)"): the automated half of the claim the manual Playwright
// width sweep only covered by eye.
//
// The editor has NO width constant and no `LayoutBuilder`; it is FLUID.
// Each line is a `Wrap` and the tree is a stretched `Column` inside a
// vertical `SingleChildScrollView`, so what the two breakpoints prove is
// that the SAME controller, descriptor and snapshot re-flow to the
// surface instead of clipping:
//
//  * WIDE (1600 px, the desktop web window): a rows type chip, title, key
//    and value share ONE horizontal line, and the four toolbar commands share
//    one run.
//  * NARROW (360 px, mobile-ish): the same row keeps the type/title/key
//    line and pushes the VALUE to the next run; the toolbar drops its last
//    command to a second run. The row block pays for it in HEIGHT.
//
// The description line is pinned as a stable INVARIANT instead of a
// wrap: it is a `Column` child of the row block, so it sits below the first
// line at BOTH widths (measured, 1600 and 360). Saying so
// explicitly is honest about the shipped shape; the fluid reflow
// UI-01 asks for is carried by the value chip and by the toolbar.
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

  /// The "adapts, never clips" guard: the tree takes the SURFACE
  /// width and every named part stays inside it horizontally.
  void expectInsideTree(WidgetTester tester, List<String> keyNames) {
    final tree = rectAt(tester, 'aiset-editor-tree');
    expect(tree.width, closeTo(tester.view.physicalSize.width, 0.01),
        reason: 'the tree fills the available width; a fixed layout '
            'would not');
    for (final name in keyNames) {
      final part = rectAt(tester, name);
      expect(part.left, greaterThanOrEqualTo(tree.left),
          reason: '$name escapes the tree on the left');
      expect(part.right, lessThanOrEqualTo(tree.right),
          reason: '$name is clipped horizontally at ${tree.width}px');
    }
  }

  // -- the row line ---------------------------------------------------------

  // `/ui/voice` is the fixture row with EVERY part: a type chip, a title,
  // a key caption, a value and a description.
  const String row = '/ui/voice';

  group('UI-01 breakpoint: a settings row reflows its value line', () {
    testWidgets('1600 px: type chip, title, key and value share one '
        'horizontal line', (tester) async {
      final controller = await openRenderController();
      final reported = await pumpEditor(tester, controller, kWideWidth);
      expectNoOverflow(reported, kWideWidth);

      final title = rectAt(tester, 'row-title:$row');
      expect(dyBetween(tester, 'row-type:$row', 'row-title:$row'),
          lessThanOrEqualTo(1));
      expect(dyBetween(tester, 'row-key:$row', 'row-title:$row'),
          lessThanOrEqualTo(1));
      expect(dyBetween(tester, 'row-value:$row', 'row-title:$row'),
          lessThanOrEqualTo(1),
          reason: 'a wide surface gives the value its place on the first '
              'line instead of a run of its own');
      // They also genuinely FLOW left to right: sharing a center alone
      // would also be true of a stack.
      expect(rectAt(tester, 'row-type:$row').right, lessThan(title.left));
      expect(title.right, lessThan(rectAt(tester, 'row-key:$row').left));
      expect(rectAt(tester, 'row-key:$row').right,
          lessThan(rectAt(tester, 'row-value:$row').left));
      expectInsideTree(tester, [
        'row-type:$row',
        'row-title:$row',
        'row-key:$row',
        'row-value:$row',
        'row-description:$row',
      ]);
    });

    testWidgets('360 px: the same value drops to the NEXT line while the '
        'type/title/key line survives', (tester) async {
      final controller = await openRenderController();
      final reported = await pumpEditor(tester, controller, kNarrowWidth);
      expectNoOverflow(reported, kNarrowWidth);

      final title = rectAt(tester, 'row-title:$row');
      expect(dyBetween(tester, 'row-type:$row', 'row-title:$row'),
          lessThanOrEqualTo(1));
      expect(dyBetween(tester, 'row-key:$row', 'row-title:$row'),
          lessThanOrEqualTo(1));
      expect(rectAt(tester, 'row-value:$row').top, greaterThan(title.bottom),
          reason: 'the narrow layout must wrap the value below the first '
              'line, not squeeze or clip it: value='
              '${rectAt(tester, 'row-value:$row')} title=$title');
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
        'and the row pays for the wrap in height, not width',
        (tester) async {
      final controller = await openRenderController();

      final wideReported = await pumpEditor(tester, controller, kWideWidth);
      final wideRow = rectAt(tester, 'node-row:$row');
      final wideTitle = rectAt(tester, 'row-title:$row');
      final wideDescription = rectAt(tester, 'row-description:$row');
      final narrowReported = await pumpEditor(tester, controller, kNarrowWidth);
      final narrowRow = rectAt(tester, 'node-row:$row');
      final narrowTitle = rectAt(tester, 'row-title:$row');
      final narrowDescription = rectAt(tester, 'row-description:$row');

      expectNoOverflow(wideReported, kWideWidth);
      expectNoOverflow(narrowReported, kNarrowWidth);

      // Stable shape: the description is the row block's own line BELOW the
      // first line at either width.
      expect(wideDescription.top, greaterThan(wideTitle.bottom));
      expect(narrowDescription.top, greaterThan(narrowTitle.bottom));
      // Adaptivity: the block tracks the surface and grows taller
      // when the content needs another run. A fixed-width layout would
      // instead clip (guarded by `expectInsideTree`).
      expect(wideRow.width, closeTo(kWideWidth, 0.01));
      expect(narrowRow.width, closeTo(kNarrowWidth, 0.01));
      expect(narrowRow.height, greaterThan(wideRow.height),
          reason: 'the wrapped value adds a run to the same row');
      expect(narrowDescription.left, closeTo(wideDescription.left, 0.01),
          reason: 'wrapping must not move the depth indent of the '
              'description line');
    });
  });

  // -- the toolbar line -----------------------------------------------------

  group('UI-01 breakpoint: the toolbar reflows its command run', () {
    const List<String> buttons = [
      'toolbar-validate',
      'toolbar-apply',
      'toolbar-revert',
      'toolbar-reload',
    ];

    testWidgets('one run at 1600 px', (tester) async {
      final controller = await openRenderController();
      final reported = await pumpEditor(tester, controller, kWideWidth);
      for (final name in buttons.skip(1)) {
        expect(dyBetween(tester, name, buttons.first), lessThanOrEqualTo(1),
            reason: 'a wide toolbar fits every command on one line');
      }
      expectInsideTree(tester, buttons);
      expectNoOverflow(reported, kWideWidth);
    });

    testWidgets('two runs at 360 px, and the wrapped command stays inside '
        'the surface', (tester) async {
      final controller = await openRenderController();
      final reported = await pumpEditor(tester, controller, kNarrowWidth);
      final firstRun = rectAt(tester, buttons.first);
      expect(centerY(tester, 'toolbar-reload'), greaterThan(firstRun.bottom),
          reason: 'the command that does not fit must wrap BELOW the run '
              'instead of being clipped at the surface edge');
      expectInsideTree(tester, buttons);
      expectNoOverflow(reported, kNarrowWidth);
    });
  });
}
