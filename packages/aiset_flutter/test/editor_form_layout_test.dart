// p1-visual-centered-form: the FIRST HALF of `proposal_1.md` VISUAL
// row 2 — "Use a centered, width-limited form with clear headings such
// as Player, Profile and Appearance." — as amended by
// `proposal_ui_update1.md` §5 (the container's OWN row IS the
// heading: exactly one painted title per section).
//
// Two claims, read from PAINTED GEOMETRY and REAL SEMANTICS rather
// than from a widget-tree description:
//
//  * FORM-01 the form is centered and width-LIMITED (a maximum, not a
//    fixed width): on a desktop surface the tree stops at the cap and
//    sits in the middle of the viewport; on a surface narrower than the
//    cap it still fills the whole width, so the fluid reflow
//    `ui01_breakpoint_test` pins is not contradicted.
//  * FORM-02 every top-level container paints its OWN descriptor
//    `title` ONCE, on its own row, and that line is findable by label
//    AND by key and announces itself as a header. A root-level leaf and
//    the root row are not headers.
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
import 'test_utils/tools_menu.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// The key prefix of the heading widget `proposal_ui_update1.md` §5
  /// DELETED, spelled as a split concatenation so a grep for
  /// the retired name finds no trace of it in the repository while this
  /// test can still assert the key renders NOWHERE (the const is the
  /// real string at runtime; a re-added heading widget would use the
  /// same literal and fail here).
  const String kRetiredHeadingPrefix = 'section' '-heading:';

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

  /// The row-title key of a widget, or `null`.
  String? rowTitleKey(Widget w) {
    if (w is! Text) return null;
    final key = w.key;
    if (key is! ValueKey<String>) return null;
    return key.value.startsWith('row-title:')
        ? key.value.substring('row-title:'.length)
        : null;
  }

  /// The section headers currently rendered, in vertical (paint)
  /// order: every pointer whose OWN row title sits under a
  /// `Semantics(header: true)` landmark. Since
  /// `proposal_ui_update1.md` §5 the header is the container's row,
  /// so this reads the landmark the reader actually gets rather than a
  /// separate widget's key — and a mutation that marks the
  /// wrong row, or marks none, moves this list.
  List<String> renderedHeadingPaths(WidgetTester tester) {
    final landmarks = find.byWidgetPredicate(
      (w) => w is Semantics && w.properties.header == true,
      description: 'Semantics(header: true) landmarks',
    );
    final entries = <String, double>{};
    for (final element in landmarks.evaluate()) {
      final titles = find
          .descendant(
              of: find.byWidget(element.widget),
              matching: find.byWidgetPredicate(
                  (w) => rowTitleKey(w) != null, description: 'row-title text'))
          .evaluate();
      for (final title in titles) {
        final path = rowTitleKey(title.widget)!;
        entries[path] = tester.getRect(find.byWidget(title.widget)).top;
      }
    }
    final ordered = entries.entries.toList()
      ..sort((a, b) => a.value.compareTo(b.value));
    return [for (final e in ordered) e.key];
  }

  /// EVERY `ValueKey<String>` in the tree that starts with [prefix]:
  /// an exhaustive scan, so a retired key cannot survive on a
  /// widget this file never names.
  List<String> keysWithPrefix(WidgetTester tester, String prefix) => [
        for (final element in find
            .byWidgetPredicate((w) =>
                w.key is ValueKey<String> &&
                (w.key as ValueKey<String>).value.startsWith(prefix))
            .evaluate())
          (element.widget.key as ValueKey<String>).value,
      ];

  /// How many times [text] is PAINTED as a `Text` body in the tree.
  int paintedCount(WidgetTester tester, String text) => find
      .byWidgetPredicate((w) => w is Text && w.data == text,
          skipOffstage: false)
      .evaluate()
      .length;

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

  // -- FORM-02: one header row per top-level container ---------------

  group('FORM-02: one header per top-level container', () {
    testWidgets('the descriptor with N top-level containers marks EXACTLY '
        'N header rows, in the containers\' tree order', (tester) async {
      final controller = await pumpEditor(tester);

      final sections = expectedSections(controller);
      expect(sections, hasLength(4),
          reason: 'the fixture exercises grouping with '
              '${sections.length} containers: $sections');
      expect(sections, containsAll(<String>['/ui', '/api', '/tags', '/profiles']));

      final headings = renderedHeadingPaths(tester);
      expect(headings, hasLength(sections.length),
          reason: 'exactly one header per top-level container: $headings');
      expect(headings, sections,
          reason: 'the headers appear in the SAME order as their containers '
              'appear in the tree');
    });

    testWidgets('a container\'s header line sits at the top of its '
        'own row, ABOVE its subtree, and the NEXT header comes after '
        'this section\'s last row', (tester) async {
      await pumpEditor(tester);

      // The header IS the container's row title
      // (`proposal_ui_update1.md` §5), so "the heading precedes
      // the first row of its section" becomes "the header line
      // precedes the section's CHILDREN": it is the top of its own
      // row, and the first child row starts below it.
      final uiTitle = rectAt(tester, 'row-title:/ui');
      final uiRow = rectAt(tester, 'node-row:/ui');
      final uiFirstChild = rectAt(tester, 'node-row:/ui/volume');
      // The LAST row of the /ui section, just before /api.
      final uiLastChild = rectAt(tester, 'node-row:/ui/sound');
      final apiTitle = rectAt(tester, 'row-title:/api');

      expect(uiTitle.top, greaterThanOrEqualTo(uiRow.top),
          reason: 'the header line belongs to the container row itself, it '
              'is no longer a separate line above it');
      expect(uiTitle.bottom, lessThanOrEqualTo(uiFirstChild.top),
          reason: 'the header precedes the first row of its section');
      expect(uiRow.top, lessThan(uiLastChild.bottom),
          reason: 'the section has rows below its header');
      expect(apiTitle.top, greaterThan(uiLastChild.bottom),
          reason: 'the next section\'s header follows this section\'s '
              'last row, so a header really delimits a group');
    });

    testWidgets('the header line is the descriptor `title` at the row\'s own '
        '`title` shape merged onto primaryText (§5 keeps the '
        'body as it is: the row is not restyled)', (tester) async {
      final controller = await pumpEditor(tester);

      final paint = AisetPaint.of(tester.element(key('aiset-editor-tree')));
      const titled = {'/ui': 'Interface', '/api': 'Connection', '/tags': 'Tags'};
      for (final entry in titled.entries) {
        final heading = controller.descriptor.nodeAt(entry.key)!;
        final resolved = heading.title!
            .resolve(language: controller.locale, translator: controller.translator);
        expect(resolved, entry.value,
            reason: 'the fixture title, resolved from the descriptor');

        final text = tester.widget<Text>(key('row-title:${entry.key}'));
        expect(text.data, entry.value,
            reason: 'the header row shows the container\'s own '
                'descriptor title');
        expect(text.style!.fontSize, paint.typography.title.fontSize,
            reason: 'the container row keeps the shipped name shape: §5 '
                'removes the duplicate STRING, it does not restyle the row '
                'into the panel-header role');
        expect(text.style!.fontWeight, paint.typography.title.fontWeight);
        expect(text.style!.color, paint.primaryText,
            reason: 'a header is PRIMARY text');
      }

      // A container with NO declared title falls back to the pointer
      // token — the SAME resolution the row title uses, not a second rule.
      expect(tester.widget<Text>(key('row-title:/profiles')).data, 'profiles');
    });

    testWidgets('a screen-reader semantics pass sees each header row\'s title '
        'as a `header: true` node with the expected label text',
        (tester) async {
      await pumpEditor(tester);

      final handle = tester.ensureSemantics();
      const titled = {'/ui': 'Interface', '/api': 'Connection', '/tags': 'Tags', '/profiles': 'profiles'};
      for (final entry in titled.entries) {
        expect(
          tester.getSemantics(key('row-title:${entry.key}')),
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

    testWidgets('a NON-header row\'s title carries NO `header` flag: the '
        'landmark is the container\'s, not every row\'s', (tester) async {
      await pumpEditor(tester);

      final handle = tester.ensureSemantics();
      // A depth-1 leaf under a section, and a root-level leaf.
      for (final entry in const {
        '/ui/volume': 'Volume',
        '/pinned': 'Pinned',
      }.entries) {
        final node = tester.getSemantics(key('row-title:${entry.key}'));
        expect(node, isNot(matchesSemantics(isHeader: true)),
            reason: '${entry.key} is an ordinary row: a reader must not '
                'hear a section boundary at every setting');
        expect(node.label, entry.value,
            reason: 'and its accessible name is still its own title');
      }
      handle.dispose();
    });

    testWidgets('THE §5 DE-DUPLICATION: a container title is painted exactly '
        'ONCE, carries exactly ONE header landmark, and the retired heading '
        'key renders NOWHERE — while the section stays findable by label AND '
        'by key', (tester) async {
      await pumpEditor(tester);

      // THE INVARIANT: for every container of this
      // fixture the resolved title is painted by ONE
      // Text, not two. The defect §5 removes painted the same
      // string as a separate heading AND as the row title.
      const titles = {
        '/ui': 'Interface',
        '/api': 'Connection',
        '/tags': 'Tags',
        '/profiles': 'profiles',
      };
      for (final entry in titles.entries) {
        expect(paintedCount(tester, entry.value), 1,
            reason: '${entry.key}: its title is painted exactly once');
        expect(key('row-title:${entry.key}'), findsOneWidget,
            reason: 'the one painted title IS the container row\'s own title');
        expect(key('node-row:${entry.key}'), findsOneWidget);
      }

      // AND at the LANDMARK level, which a painted-string
      // count alone cannot see: a re-introduced second header widget
      // would also add a second `header: true` announcement for
      // the same section. Exactly one landmark per top-level
      // container, addressing four DISTINCT sections.
      final landmarks = find.byWidgetPredicate(
          (w) => w is Semantics && w.properties.header == true);
      expect(landmarks.evaluate(), hasLength(titles.length),
          reason: 'exactly one header landmark per top-level container; a '
              'second header line would read "Interface" twice to a '
              'screen reader');
      expect(renderedHeadingPaths(tester), hasLength(titles.length),
          reason: 'the landmarks address distinct sections, so the count above '
              'is not several flags on one row');

      // An ordinary row's title is likewise painted once (this is
      // what discriminates the count from "only headers dedupe").
      expect(paintedCount(tester, 'Volume'), 1);

      // Row 2's acceptance survives the removal: the section is still
      // findable BY LABEL and BY KEY, on the one line that is
      // now both the row title and the header.
      expect(find.text('Interface'), findsOneWidget,
          reason: 'a label search reaches the section exactly once');
      expect(key('row-title:/ui'), findsOneWidget,
          reason: 'and a key search reaches the same single line');

      // The duplicate is gone at the KEY level too: not one
      // heading widget exists anywhere in the tree.
      expect(keysWithPrefix(tester, kRetiredHeadingPrefix), isEmpty,
          reason: 'the separate heading widget was deleted, not hidden');
      expect(key('$kRetiredHeadingPrefix/ui'), findsNothing);
    });

    testWidgets('the header survives collapsing, and a '
        'sibling section keeps its own', (tester) async {
      await pumpEditor(tester);

      expect(renderedHeadingPaths(tester), contains('/ui'));
      await tester.tap(key('row-toggle:/ui'), warnIfMissed: false);
      await tester.pump();

      // The header is the section's NAME, so it stands
      // whether or not the subtree is open; the CHILDREN leave.
      expect(key('row-title:/ui'), findsOneWidget);
      expect(renderedHeadingPaths(tester), contains('/ui'),
          reason: 'collapsing does not drop the landmark either: the row is '
              'still a header while its children are gone');
      expect(key('node-row:/ui'), findsOneWidget);
      expect(key('node-row:/ui/volume'), findsNothing,
          reason: 'the collapsed subtree is gone');
      expect(key('row-title:/api'), findsOneWidget,
          reason: 'a sibling section keeps its header');

      await tester.tap(key('row-toggle:/ui'), warnIfMissed: false);
      await tester.pump();
      expect(key('node-row:/ui/volume'), findsOneWidget);
    });

    testWidgets('NO new chrome string: the header reuses the descriptor '
        'title and the root and root-level leaves are not headers',
        (tester) async {
      await pumpEditor(tester);

      // The root row is present but is NOT a header
      // (a "configuration" header would just duplicate the
      // document label).
      expect(key('node-row:'), findsOneWidget);
      expect(renderedHeadingPaths(tester), isNot(contains('')));
      // A root-level LEAF is not a header either — only containers.
      expect(renderedHeadingPaths(tester), isNot(contains('/pinned')));
      expect(key('row-title:/pinned'), findsOneWidget,
          reason: 'the non-header rows are still painted and '
              'addressable: excluding them from the landmark set is a '
              'flag decision, not a removal');
      // The header text is the descriptor title, so no
      // chrome string was invented for it: nothing beyond the tree's own
      // painted names carries a header flag.
      expect(renderedHeadingPaths(tester),
          unorderedEquals(const ['/ui', '/api', '/tags', '/profiles']));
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

    // FORM-03, ui-r2b retarget (`proposal_ui_update1.md` §7).
    // The claim this group makes about the centering wrapper
    // is unchanged: wrapping the form in `Center` +
    // `ConstrainedBox` must not break the OUTSIDE-tap
    // dismissal of an open overflow. What changed is the mechanism
    // that answers it: the retired inline lists were closed by the
    // body's tap-outside `Listener`, whereas §7
    // presents the single `toolbar-tools` menu through the §2
    // seam, whose floating modes own a MODAL scrim / route barrier.
    // The scrim is a strictly stronger guarantee — and it has to
    // track the wrapped form, because a
    // barrier that stopped at the form's edge would leave
    // taps outside the cap unhandled.
    testWidgets('the outside-tap dismissal still works after the centering '
        'wrapper: a tap aimed at a row inside the capped form closes the '
        'menu and reaches no row command', (tester) async {
      await pumpEditor(tester);

      await ToolsMenu.open(tester);
      await tester.pump();
      expect(ToolsMenu.list(), findsOneWidget,
          reason: 'the menu list is open');

      // A tap on a row — inside the centered, capped form — closes it
      // exactly as it did at full width.
      await tester.tap(key('row-title:/ui/volume'), warnIfMissed: false);
      await tester.pump();
      await ToolsMenu.settle(tester);
      expect(ToolsMenu.list(), findsNothing,
          reason: 'the dismissal tracks the wrapped form, so centering '
              'does not leave the menu stuck open');
      // NON-VACUITY: the press that dismissed is an OUTSIDE
      // press — it must not also reach the row beneath it. `row-title`
      // sits on the container row's own toggle path, so a
      // delivered tap would have folded `/ui` and removed its
      // child row; an absorbed one leaves it.
      expect(key('node-row:/ui/volume'), findsOneWidget,
          reason: 'the dismissing press was absorbed by the '
              'barrier and never reached the row under it');
      expect(ToolsMenu.key(ToolsMenu.scrimKey), findsNothing,
          reason: 'and the barrier itself left with the menu — no '
              'invisible scrim is left over the wrapped form');
    });
  });
}
