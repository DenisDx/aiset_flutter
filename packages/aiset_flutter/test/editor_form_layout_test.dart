// p1-visual-centered-form: the FIRST HALF of `proposal_1.md` VISUAL
// row 2 — "Use a centered, width-limited form with clear headings such
// as Player, Profile and Appearance."
//
// Two claims, read from PAINTED GEOMETRY and REAL SEMANTICS rather
// than from a widget-tree description:
//
//  * FORM-01 the form is centered and width-LIMITED (a maximum, not a
//    fixed width): on a desktop surface the tree stops at the cap and
//    sits in the middle of the viewport; on a surface narrower than the
//    cap it still fills the whole width, so the fluid reflow
//    `ui01_breakpoint_test` pins is not contradicted.
//  * FORM-02 every top-level container announces its OWN descriptor
//    `title` as a visible section heading above its first row — findable
//    by label AND by key, and a screen reader sees it as a header.
//  * FORM-03 the wrapper resets neither the draft nor the focus
//    (row 2's "changing density or opening details must not reset the
//    draft or focus" applied to THIS layout change).
//
// The headings carry NO new chrome string: the text is the descriptor's
// own `title` through the same `_resolvedTitle` the row uses, so the
// ARB table stays at its shipped key count.
//
// The suite's `kRenderDescriptor` fixture has FOUR top-level
// containers — `/ui`, `/api`, `/tags`,
// `/profiles` — NOT the literal Player/Profile/Appearance of the
// proposal's prose. The heading COUNT and ORDER are therefore
// derived from the descriptor itself (the expected section list is
// built from `controller.descriptor`), so this test proves
// the RULE and not one fixture's names.
import 'package:aiset_flutter/aiset_flutter.dart';
import 'package:aiset_flutter/src/widgets/theme_resolve.dart' show AisetPaint;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_utils/render_fixtures.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// MIRRORS `_kAisetFormMaxWidth` in `aiset_editor.dart` (a private
  /// layout constant, deliberately not a theme token). The
  /// "the tree is capped by exactly this value" test reads
  /// the REAL constraint off the rendered widget, so a drift between
  /// this number and the implementation fails loudly.
  const double kFormMaxWidth = 840;

  /// A surface WIDER than the cap.
  const double kDesktopWidth = 1600;

  /// A surface NARROWER than the cap.
  const double kNarrowWidth = 360;

  /// Tall enough that the whole tree lays out on one surface, so no
  /// part is offstage and no scroll offset can move a rect.
  const double kSurfaceHeight = 4000;

  Finder key(String keyName) =>
      find.byKey(ValueKey<String>(keyName), skipOffstage: false);

  Rect rectAt(WidgetTester tester, String keyName) =>
      tester.getRect(key(keyName));

  /// The top-level container pointers, in DOCUMENT order, read
  /// straight off the compiled descriptor root's declared
  /// children that are containers (object/array/union). This is the
  /// INDEPENDENT source of truth the heading count/order is checked
  /// against — it does not consult the rendered headings.
  List<String> expectedSections(AisetEditorController controller) {
    final root = controller.descriptor.root;
    final children = root.children;
    if (children == null) return const [];
    return [
      for (final entry in children.entries)
        if (!entry.value.isScalar) '/${entry.key}',
    ];
  }

  Future<AisetEditorController> pumpEditor(
    WidgetTester tester, {
    double width = kDesktopWidth,
    double height = kSurfaceHeight,
    String? locale,
  }) async {
    tester.view.physicalSize = Size(width, height);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final controller = await openRenderController(locale: locale);
    await tester.pumpWidget(AisetEditor(controller: controller));
    await tester.pump();
    return controller;
  }

  /// The heading keys currently rendered, in vertical (paint) order.
  List<String> renderedHeadingPaths(WidgetTester tester) {
    final finder = find.byWidgetPredicate(
      (w) =>
          w.key is ValueKey<String> &&
          (w.key as ValueKey<String>).value.startsWith('section-heading:'),
      description: 'section-heading widgets',
    );
    final entries = <String, double>{};
    for (final element in finder.evaluate()) {
      final value = (element.widget.key as ValueKey<String>).value;
      entries[value.substring('section-heading:'.length)] =
          tester.getRect(find.byWidget(element.widget)).top;
    }
    final ordered = entries.entries.toList()
      ..sort((a, b) => a.value.compareTo(b.value));
    return [for (final e in ordered) e.key];
  }

  // -- FORM-01: centered and width-limited --------------------------------

  group('FORM-01: a centered, width-limited form', () {
    testWidgets('a ConstrainedBox capping the tree at the form max width '
        'is an ancestor of the tree Column, and the cap is a MAXIMUM',
        (tester) async {
      await pumpEditor(tester);

      final caps = find
          .ancestor(
            of: key('aiset-editor-tree'),
            matching: find.byType(ConstrainedBox),
          )
          .evaluate()
          .map((e) => e.widget as ConstrainedBox)
          .where((box) => box.constraints.maxWidth == kFormMaxWidth)
          .toList();
      expect(caps, hasLength(1),
          reason: 'exactly one ConstrainedBox caps the tree at '
              '$kFormMaxWidth px (row 2: "width-limited")');
      expect(caps.single.constraints.maxWidth, kFormMaxWidth);
      expect(caps.single.constraints.minWidth, isNot(kFormMaxWidth),
          reason: 'the cap is a MAXIMUM, not a fixed width');
    });

    testWidgets('the tree Column also sits under a Center that spans the '
        'surface', (tester) async {
      await pumpEditor(tester);

      expect(
          find.ancestor(
              of: key('aiset-editor-tree'), matching: find.byType(Center)),
          findsWidgets);

      final centerElement = find
          .ancestor(
              of: key('aiset-editor-tree'), matching: find.byType(Center))
          .evaluate()
          .last;
      final center = centerElement.renderObject! as RenderBox;
      expect(center.size.width, closeTo(kDesktopWidth, 0.01),
          reason: 'the Center spans the surface; the inner content gets '
              'the constrained width');
    });

    testWidgets('at a desktop width the tree stops at the cap and is '
        'horizontally centered in the viewport', (tester) async {
      await pumpEditor(tester);

      final tree = rectAt(tester, 'aiset-editor-tree');
      expect(tree.width, closeTo(kFormMaxWidth, 0.01),
          reason: 'the controls and dividers no longer stretch across the '
              'whole viewport (row 2\'s measured defect)');
      final margin = (kDesktopWidth - kFormMaxWidth) / 2;
      expect(tree.left, closeTo(margin, 0.01));
      expect(tree.right, closeTo(kDesktopWidth - margin, 0.01),
          reason: 'equal margins on both sides: the form is CENTERED');
    });

    testWidgets('at a width below the cap the tree simply fills the surface '
        '(a maximum, not a fixed width; still centered)',
        (tester) async {
      await pumpEditor(tester, width: kNarrowWidth);

      final tree = rectAt(tester, 'aiset-editor-tree');
      expect(tree.width, closeTo(kNarrowWidth, 0.01),
          reason: 'the constraint is a MAXIMUM: a narrow surface keeps the '
              'full width, so the fluid reflow still holds');
      expect(tree.left, closeTo(0, 0.01),
          reason: 'centered in a surface it exactly fills');
    });

    testWidgets('the scroll view keeps its key and still scrolls under a '
        'drag once the wrapper is in place', (tester) async {
      // SHORT on purpose: panels + rows overflow ANY surface
      // this low, so the drag has real scroll extent to consume.
      await pumpEditor(tester, height: 300);

      expect(key('aiset-editor-scroll'), findsOneWidget);
      expect(key('aiset-editor-tree'), findsOneWidget);
      expect(key('aiset-editor-body'), findsOneWidget);
      expect(
          tester.widget<SingleChildScrollView>(key('aiset-editor-scroll')).scrollDirection,
          Axis.vertical);

      // Precondition: the content must really overflow
      // this surface, or a zero-movement drag would pass for the
      // wrong reason.
      expect(tester.getSize(key('aiset-editor-tree')).height,
          greaterThan(300),
          reason: 'the test surface must be shorter than the form so '
              'there is something to scroll');

      final before = rectAt(tester, 'aiset-editor-tree').top;
      await tester.drag(key('aiset-editor-scroll'), const Offset(0, -300));
      await tester.pump();
      final after = rectAt(tester, 'aiset-editor-tree').top;
      expect(after, lessThan(before),
          reason: 'the Center+ConstrainedBox wrapper must not break the '
              'scroll: the content moved under a drag');
    });

    testWidgets('every existing tree row is still present and addressable by '
        'its `node-row:<path>` key', (tester) async {
      await pumpEditor(tester, width: kNarrowWidth);

      // The fixture's rows, containers and leaves alike. `/extra`
      // is DECLARED-BUT-ABSENT and renders only in the
      // absent-keys view (`showAbsent`), so it is checked separately.
      const rows = [
        '', '/ui', '/ui/volume', '/ui/voice', '/ui/mode', '/ui/sound',
        '/api', '/api/token', '/api/host', '/pinned', '/locked', '/must',
        '/tags', '/tags/0', '/profiles', '/profiles/p1',
      ];
      for (final path in rows) {
        expect(key('node-row:$path'), findsOneWidget,
            reason: 'row $path survives the heading insertion');
      }
    });
  });

  // -- FORM-02: the section headings ----------------------------------------

  group('FORM-02: one heading per top-level container', () {
    testWidgets('the descriptor with N top-level containers renders EXACTLY '
        'N section headings, in the containers\' tree order', (tester) async {
      final controller = await pumpEditor(tester);

      final sections = expectedSections(controller);
      expect(sections, hasLength(4),
          reason: 'the fixture exercises grouping with '
              '${sections.length} containers: $sections');
      expect(sections, containsAll(<String>['/ui', '/api', '/tags', '/profiles']));

      final headings = renderedHeadingPaths(tester);
      expect(headings, hasLength(sections.length),
          reason: 'exactly one heading per top-level container: $headings');
      expect(headings, sections,
          reason: 'the headings appear in the SAME order as their containers '
              'appear in the tree');
    });

    testWidgets('a heading sits ABOVE its section and the NEXT heading '
        'comes after the section\'s last row', (tester) async {
      await pumpEditor(tester);

      final uiHeading = rectAt(tester, 'section-heading:/ui');
      final uiRow = rectAt(tester, 'node-row:/ui');
      // The LAST row of the /ui section, just before /api.
      final uiLastChild = rectAt(tester, 'node-row:/ui/sound');
      final apiHeading = rectAt(tester, 'section-heading:/api');

      expect(uiHeading.bottom, lessThanOrEqualTo(uiRow.top),
          reason: 'the heading precedes the first row of its section');
      expect(uiRow.top, lessThan(uiLastChild.bottom),
          reason: 'the section has rows below its heading');
      expect(apiHeading.top, greaterThan(uiLastChild.bottom),
          reason: 'the next section\'s heading follows this section\'s '
              'last row, so a heading really delimits a group');
    });

    testWidgets('the heading text is the descriptor `title` and its '
        'style is `paint.typography.sectionHeader` merged onto primaryText',
        (tester) async {
      final controller = await pumpEditor(tester);

      final paint = AisetPaint.of(tester.element(key('aiset-editor-tree')));
      const titled = {'/ui': 'Interface', '/api': 'Connection', '/tags': 'Tags'};
      for (final entry in titled.entries) {
        final heading = controller.descriptor.nodeAt(entry.key)!;
        final resolved = heading.title!
            .resolve(language: controller.locale, translator: controller.translator);
        expect(resolved, entry.value,
            reason: 'the fixture title, resolved from the descriptor');

        final text = tester.widget<Text>(find
            .descendant(
                of: key('section-heading:${entry.key}'),
                matching: find.byType(Text))
            .first);
        expect(text.data, entry.value,
            reason: 'the heading shows the container\'s own '
                'descriptor title');
        expect(text.style!.fontSize, paint.typography.sectionHeader.fontSize,
            reason: 'the shipped section-header size, no new token');
        expect(text.style!.fontWeight,
            paint.typography.sectionHeader.fontWeight);
        expect(text.style!.color, paint.primaryText,
            reason: 'a header is PRIMARY text, exactly like the '
                'Source/Descriptor panel titles');
      }

      // A container with NO declared title falls back to the pointer
      // token — the SAME resolution the row title uses, not a second rule.
      final profiles = tester.widget<Text>(find
          .descendant(
              of: key('section-heading:/profiles'), matching: find.byType(Text))
          .first);
      expect(profiles.data, 'profiles');
    });

    testWidgets('a screen-reader semantics pass sees each heading as a '
        '`header: true` node with the expected label text', (tester) async {
      await pumpEditor(tester);

      final handle = tester.ensureSemantics();
      const titled = {'/ui': 'Interface', '/api': 'Connection', '/tags': 'Tags', '/profiles': 'profiles'};
      for (final entry in titled.entries) {
        expect(
          tester.getSemantics(key('section-heading:${entry.key}')),
          matchesSemantics(
            isHeader: true,
            label: entry.value,
          ),
          reason: '${entry.key} announces itself as a header '
              'labelled "${entry.value}"',
        );
      }
      handle.dispose();
    });

    testWidgets('the heading is findable by label AND by key, and its row '
        'keeps both too (row 2\'s acceptance)', (tester) async {
      await pumpEditor(tester);

      // By key: the section heading and the container row.
      expect(key('section-heading:/ui'), findsOneWidget);
      expect(key('node-row:/ui'), findsOneWidget);
      expect(key('row-title:/ui'), findsOneWidget);
      // By label: the heading text and the row title text are the same
      // human name, so a label search reaches the section.
      expect(find.text('Interface'), findsNWidgets(2),
          reason: 'one heading + one row title; the section stays '
              'findable by its label');
    });

    testWidgets('collapsing a container keeps its heading, and a '
        'sibling section keeps its own', (tester) async {
      await pumpEditor(tester);

      expect(key('section-heading:/ui'), findsOneWidget);
      await tester.tap(key('row-toggle:/ui'), warnIfMissed: false);
      await tester.pump();

      // The heading is the section's NAME, so it stands
      // whether or not the subtree is open; the CHILDREN leave.
      expect(key('section-heading:/ui'), findsOneWidget);
      expect(key('node-row:/ui'), findsOneWidget);
      expect(key('node-row:/ui/volume'), findsNothing,
          reason: 'the collapsed subtree is gone');
      expect(key('section-heading:/api'), findsOneWidget,
          reason: 'a sibling section keeps its heading');

      await tester.tap(key('row-toggle:/ui'), warnIfMissed: false);
      await tester.pump();
      expect(key('node-row:/ui/volume'), findsOneWidget);
    });

    testWidgets('NO new chrome string: the heading reuses the descriptor '
        'title and the root gets no heading', (tester) async {
      await pumpEditor(tester);

      // The root row is present but has NO heading above it
      // (a "configuration" heading would just duplicate the
      // document label).
      expect(key('node-row:'), findsOneWidget);
      expect(key('section-heading:'), findsNothing);
      expect(renderedHeadingPaths(tester), isNot(contains('')));
      // A root-level LEAF gets no heading either — only containers.
      expect(key('section-heading:/pinned'), findsNothing);
    });
  });

  // -- FORM-03: the wrapper resets neither the draft nor the focus ---------

  group('FORM-03: the layout wrapper resets neither the draft nor the focus',
      () {
    testWidgets('a row\'s inline editor keeps REAL FOCUS and its typed '
        'buffer across a rebuild that changes the body row list',
        (tester) async {
      final controller = await pumpEditor(tester);

      await tester.tap(key('row-value:/ui/volume'), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(key('editor-field:/ui/volume'), findsOneWidget);

      await tester.enterText(key('editor-field:/ui/volume'), '7');
      await tester.pump();

      final editable = tester.widget<EditableText>(key('editor-field:/ui/volume'));
      expect(editable.focusNode.hasFocus, isTrue,
          reason: 'the field is really focused, not merely present');
      expect(editable.controller.text, '7');

      // Rebuild the editor subtree WHILE the row is being
      // edited. `showAbsent` is the honest trigger: it INSERTS the
      // declared-but-absent `/extra` row into the body
      // list, so the wrapped Center + ConstrainedBox and the
      // whole row list relayout with a NEW child — exactly the
      // condition the heading insertion must not break.
      controller.showAbsent = true;
      await tester.pump();
      expect(key('node-row:/extra'), findsOneWidget,
          reason: 'the rebuild really changed the body row list');

      expect(key('editor-field:/ui/volume'), findsOneWidget,
          reason: 'the same row keeps its editor across the rewrap');
      final after = tester.widget<EditableText>(key('editor-field:/ui/volume'));
      expect(after.controller.text, '7', reason: 'the draft buffer survives');
      expect(identical(after.controller, editable.controller), isTrue,
          reason: 'it is literally the same EditableTextState, so the row was '
              'not rebuilt into a new slot');
      expect(after.focusNode.hasFocus, isTrue,
          reason: 'the focus survived the rewrap too');
    });

    testWidgets('the body tap-outside Listener still closes the overflow '
        'after the centering wrapper', (tester) async {
      await pumpEditor(tester);

      await tester.tap(key('toolbar-operations'), warnIfMissed: false);
      await tester.pump();
      expect(key('operations-menu'), findsOneWidget,
          reason: 'the overflow list is open');

      // A tap on a row — inside the centered, capped form — closes it
      // exactly as it did at full width.
      await tester.tap(key('row-title:/ui/volume'), warnIfMissed: false);
      await tester.pump();
      expect(key('operations-menu'), findsNothing,
          reason: 'the tap-outside region tracks the wrapped form, so '
              'centering does not leave the overflow stuck open');
    });
  });
}
