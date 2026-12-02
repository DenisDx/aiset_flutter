import 'package:aiset_flutter/aiset_flutter.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_utils/render_fixtures.dart';

// s4p-align: the geometry barrier for the two row-alignment defects
// measured in `qa_evidence/u1_web1600_coords.txt`, EXTENDED by
// `proposal_1.md` VISUAL row 2's cross-sibling value alignment.
//
//  * ALIGN-01: the tree-depth indent must apply to the WHOLE row block
//    (first line + action line + description line + indicator chips),
//    not only to the row's first line;
//  * ALIGN-02: the leading slot must have ONE width for a container row
//    (expand/collapse glyph) and a leaf row (spacer) alike, so every row
//    at a given depth starts its chip/title/value columns at the
//    same x;
//  * ALIGN-03 (row 2 "align names and values across siblings"): at a wide
//    (capped 840) surface every row puts its VALUE group at one
//    x — the fixed-width name column in front of it is what makes
//    the columns line up. The alignment is the whole point of
//    the name column, so it is measured across siblings
//    with DIFFERENT title widths and at DIFFERENT depths.
//
// The assertions read PAINTED GEOMETRY (`getTopLeft` /
// `getRect`) of the real rendered row parts, keyed by the row's own
// ValueKeys, and express the expected edges through
// the theme tokens (`indent`, `toggleSlot`, `rowHorizontal`) rather
// than restating magic pixels: the requirement IS "one indent step
// per depth, applied exactly once, plus one shared leading slot".
// The row's decoration box (the separator hairline and
// the reveal highlight) is asserted to stay full-bleed, because hoisting
// the indent must not move it.
//
// Row 2 moved the technical `row-key:`/`row-type:` text behind the global
// `details-technical-toggle` disclosure, so this file OPENS it before
// measuring a type chip or a key line. The
// SECURITY/STATE chips (`chip-*`) are asserted to be there
// either way by `editor_details_disclosure_test.dart`, never here: those
// assertions would pass collapsed and so prove nothing about the disclosure.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final spacing = AisetTheme.fallback.spacing;
  final density = AisetTheme.fallback.density;

  /// The x a row's CONTENT starts at: the row's own horizontal
  /// padding plus one `indent` step per tree depth, applied ONCE.
  double contentLeft(int depth) =>
      density.rowHorizontal + spacing.indent * depth;

  /// The name column's fixed width, mirrored from the private
  /// `_kAisetNameColumnWidth` in `editor_rows.dart`. A layout
  /// constant, not a theme token (see the doc there).
  const double kNameColumnWidth = 260;

  /// The gap between the name column and the value group, mirrored
  /// from `_kAisetValueColumnGap`.
  const double kValueColumnGap = 12;

  Future<void> pumpEditor(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1200, 4000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final controller = await openRenderController();
    await tester.pumpWidget(AisetEditor(controller: controller));
    await tester.pump();
  }

  Finder key(String keyName) =>
      find.byKey(ValueKey<String>(keyName), skipOffstage: false);

  /// Opens the global technical-details disclosure so `row-key:`/`row-type:`
  /// exist for the measurements that name them.
  Future<void> showTechnicalDetails(WidgetTester tester) async {
    await tester.tap(
        key('details-technical-toggle'), warnIfMissed: false);
    await tester.pump();
    expect(key('row-type:/ui/volume'), findsOneWidget,
        reason: 'precondition: the details really opened');
  }

  // proposal_1 VISUAL row 2 centers the form in a capped-width
  // box, so the absolute page-x of every row shifts by
  // (viewport − cap)/2. The ALIGN-01/02 contract is about the
  // RELATIVE indentation of rows within the tree, so the
  // measurement is anchored on the tree itself, not on the
  // viewport. A centered form preserves every
  // depth-indent and title/value/toggle-slot relationship inside the
  // tree — that is exactly what these assertions are for.
  double leftOf(WidgetTester tester, String keyName) =>
      tester.getTopLeft(key(keyName)).dx -
      tester.getTopLeft(key('aiset-editor-tree')).dx;

  // -- ALIGN-01: one depth indent for the whole row block ---------------------

  group('ALIGN-01: the depth indent covers every line of the row', () {
    testWidgets('the description line of a depth-2 leaf shares the content '
        'left edge of its row', (tester) async {
      await pumpEditor(tester);

      // /ui/voice is the fixture's depth-2 leaf WITH a description.
      expect(leftOf(tester, 'row-description:/ui/voice'),
          closeTo(contentLeft(2), 0.01),
          reason: 'the description line must carry the row depth indent');
      expect(
          leftOf(tester, 'row-description:/ui/voice'),
          closeTo(
              leftOf(tester, 'row-title:/ui/voice') - spacing.toggleSlot, 0.01),
          reason: 'the description and the first line must sit on '
              'one left edge, the title one leading slot further right');

      // The first line itself stays exactly one indent deep
      // (proof the hoisted indent is applied ONCE, not twice).
      expect(leftOf(tester, 'row-title:/ui/voice'),
          closeTo(contentLeft(2) + spacing.toggleSlot, 0.01));
    });

    testWidgets("the action line of every row with affordances sits on that "
        "row's content edge", (tester) async {
      await pumpEditor(tester);

      // /tags is the depth-1 array container: its ADD chip is the
      // measured defect (it collapsed to the page edge).
      expect(leftOf(tester, 'row-actions:/tags'), closeTo(contentLeft(1), 0.01));
      expect(leftOf(tester, 'row-action-add:/tags'), closeTo(contentLeft(1), 0.01),
          reason: 'the container add affordance belongs to its row');
      // /tags/0 (depth 2, an array item) and /profiles/p1 (depth 2, a
      // dynamic key) are the rows that really render
      // remove/rename; a FIXED declared child (e.g. /ui/voice)
      // offers none, so it asserts nothing here.
      expect(leftOf(tester, 'row-actions:/tags/0'),
          closeTo(contentLeft(2), 0.01));
      expect(leftOf(tester, 'row-action-remove:/tags/0'),
          closeTo(contentLeft(2), 0.01));
      expect(leftOf(tester, 'row-action-remove:/profiles/p1'),
          closeTo(contentLeft(2), 0.01));
      // The SECOND affordance of the same line flows inside the
      // Wrap: it proves the action line is one indented row,
      // not one chip pinned to the page edge.
      final removeBox =
          tester.getRect(key('row-action-remove:/profiles/p1'));
      expect(leftOf(tester, 'row-action-rename:/profiles/p1'),
          closeTo(removeBox.right - tester.getRect(key('aiset-editor-tree')).left +
              spacing.chipGap,
              0.01));
    });

    testWidgets('types and constraints form one non-interactive group after the value',
        (tester) async {
      await pumpEditor(tester);
      // The TYPE is technical data (`proposal_1.md` VISUAL
      // row 2), so this group measures the disclosure OPEN.
      // The flag chips need no such precondition —
      // `editor_details_disclosure_test.dart` pins that they
      // render either way.
      await showTechnicalDetails(tester);

      for (final (path, flag) in [
        ('/pinned', 'const'), ('/api/token', 'secret'),
        ('/locked', 'readonly'), ('/must', 'required'),
      ]) {
        final type = tester.getRect(key('row-type:$path'));
        final status = tester.getRect(key('chip-$flag:$path'));
        expect(type.left, greaterThan(tester.getRect(key('row-value:$path')).right));
        expect(status.left, closeTo(type.right + spacing.chipGap, 0.01));
        expect(status.center.dy, closeTo(type.center.dy, 0.01));
        for (final id in ['row-type:$path', 'chip-$flag:$path']) {
          expect(tester.widget<Semantics>(key(id)).properties.button, isNot(true));
        }
      }
    });

    testWidgets('the indent grows by exactly one step per depth, and the row '
        'decoration box stays full-bleed', (tester) async {
      await pumpEditor(tester);

      // The leading glyph slot of a container row marks its
      // content edge at every depth.
      expect(leftOf(tester, 'row-toggle:'), closeTo(contentLeft(0), 0.01),
          reason: 'the root row is depth 0');
      expect(leftOf(tester, 'row-toggle:/ui'), closeTo(contentLeft(1), 0.01));
      expect(leftOf(tester, 'row-toggle:/tags'), closeTo(contentLeft(1), 0.01));
      expect(
          leftOf(tester, 'row-title:/ui/volume') -
              leftOf(tester, 'row-title:/ui'),
          closeTo(spacing.indent, 0.01),
          reason: 'one depth step = exactly one `indent` token, so a '
              'hoisted indent never double-counts');

      // Hoisting the padding must NOT indent the separator/highlight box:
      // the row's own box keeps spanning the tree width.
      final tree = tester.getRect(key('aiset-editor-tree'));
      final row = tester.getRect(key('node-row:/ui/volume'));
      expect(row.left, closeTo(tree.left, 0.01),
          reason: 'the row decoration stays full-bleed');
      expect(row.width, closeTo(tree.width, 0.01));
    });
  });

  // -- ALIGN-03: values align across siblings (row 2) ----------------------

  group('ALIGN-03: the value column starts at one x across siblings', () {
    testWidgets('sibling rows whose titles differ in width put '
        'their `row-value` at the SAME left edge at the capped '
        'wide width — in both disclosure states', (tester) async {
      await pumpEditor(tester);

      // The tree is the capped 840 form here (viewport
      // 1200), so every row really is in the TWO-COLUMN shape:
      // the content box is 840 - 2 * rowHorizontal =
      // 824 wide, and after the toggle slot it hands the flow
      // 824 - toggleSlot = 798 >= 2 * 260 + 6 + 2 * 12 =
      // 550, which is the threshold.
      final tree = tester.getRect(key('aiset-editor-tree'));
      expect(tree.width, closeTo(840, 0.01),
          reason: 'precondition: a capped, centered wide form');

      // `/ui` is the depth-1 CONTAINER sibling (its value
      // is the `{…}` marker); `/pinned`, `/locked` and `/must`
      // are the depth-1 LEAF siblings. Four different title
      // widths, one expected value x.
      //
      // COLLAPSED (the shipped default) first: the name column holds
      // only the title, and the value group still starts
      // at the same fixed x.
      for (final path in ['/ui', '/pinned', '/locked', '/must']) {
        expect(leftOf(tester, 'row-value:$path'),
            closeTo(contentLeft(1) + spacing.toggleSlot + kNameColumnWidth + kValueColumnGap, 0.01),
            reason: 'every sibling\'s value column starts at the name '
                'column edge + the fixed name column + the '
                'inter-column gap, whatever the title width '
                '($path)');
      }
      // The point of the whole exercise, stated WITHOUT
      // reference to the constant: the four values share one x.
      final collapsedXs = [
        for (final path in ['/ui', '/pinned', '/locked', '/must'])
          leftOf(tester, 'row-value:$path'),
      ];
      expect(collapsedXs.toSet().length, 1,
          reason: 'identical value x across siblings: $collapsedXs');

      // EXPANDED: the key line joins the name column and
      // the type chip joins the value group; the COLUMNS
      // do not move.
      await showTechnicalDetails(tester);
      for (final path in ['/ui', '/pinned', '/locked', '/must']) {
        expect(leftOf(tester, 'row-value:$path'),
            closeTo(collapsedXs.first, 0.01),
            reason: 'opening the details must not move the value column '
                '($path)');
      }

      // Depth 2 is its own aligned set: the children of `/ui`
      // and `/api` plus the array item all share one x that
      // is exactly one `indent` step right of the depth-1 x.
      final depth2 = [
        '/ui/volume',
        '/ui/voice',
        '/ui/mode',
        '/ui/sound',
        '/api/token',
        '/api/host',
        '/tags/0',
        '/profiles/p1',
      ];
      for (final path in depth2) {
        expect(leftOf(tester, 'row-value:$path'),
            closeTo(collapsedXs.first + spacing.indent, 0.01),
            reason: 'a depth-2 sibling aligns one indent step from the '
                'depth-1 column ($path)');
      }
    });

  });

  // -- ALIGN-02: one leading slot for container AND leaf rows -------------

  group('ALIGN-02: the leading slot is one width for both row kinds', () {
    testWidgets('a container row and a leaf row at the same depth start '
        'their title column at the same x', (tester) async {
      await pumpEditor(tester);

      // Depth 1: /ui (container) vs /pinned (leaf).
      expect(leftOf(tester, 'row-title:/pinned'),
          closeTo(leftOf(tester, 'row-title:/ui'), 0.01),
          reason: 'measured defect: the container glyph+gap slot is '
              'narrower than the leaf spacer, so the two drift');
      // Depth 2: /ui (container's) leaf /ui/volume vs the array-item
      // leaf /tags/0 and the container-less /api/token.
      expect(leftOf(tester, 'row-title:/ui/volume'),
          closeTo(leftOf(tester, 'row-title:/api/token'), 0.01));
      expect(leftOf(tester, 'row-title:/tags/0'),
          closeTo(leftOf(tester, 'row-title:/ui/volume'), 0.01));

      // And the shared width is the `toggleSlot` token for BOTH kinds,
      // derived from one token rather than a second magic number.
      expect(leftOf(tester, 'row-title:/ui') - leftOf(tester, 'row-toggle:/ui'),
          closeTo(spacing.toggleSlot, 0.01),
          reason: 'a container row reserves the token slot, not glyph+gap');
      expect(leftOf(tester, 'row-title:/pinned') - contentLeft(1),
          closeTo(spacing.toggleSlot, 0.01),
          reason: 'a leaf row reserves the very same slot');
    });

    testWidgets('the inline scalar editor opens exactly where the value line '
        'of its row was', (tester) async {
      await pumpEditor(tester);

      // ALIGN-02 guard (not a defect assertion): the inline editor mounts
      // in the FIRST LINE's value slot, so its own hint line — the first
      // child of the editor column — begins exactly where the value text
      // was, and the field box adds only its own inner padding.
      final valueLeft = tester.getRect(key('row-value:/ui/volume')).left -
          tester.getRect(key('aiset-editor-tree')).left;
      expect(leftOf(tester, 'row-title:/ui/volume'),
          closeTo(contentLeft(2) + spacing.toggleSlot, 0.01),
          reason: 'a leaf row reserves the token slot at its depth');

      await tester.tap(key('row-value:/ui/volume'), warnIfMissed: false);
      await tester.pump();
      expect(key('editor-hint:/ui/volume'), findsOneWidget);
      expect(key('editor-field:/ui/volume'), findsOneWidget);
      expect(leftOf(tester, 'editor-hint:/ui/volume'), closeTo(valueLeft, 0.01),
          reason: 'the leading slot of a leaf row is unchanged, so the '
              'inline editor opens exactly where the value line was');
      expect(
          leftOf(tester, 'editor-field:/ui/volume') -
              leftOf(tester, 'editor-hint:/ui/volume'),
          closeTo(spacing.fieldPadding, 0.01),
          reason: 'the field sits at the same edge, inset only by its own '
              'inner padding token');
    });
  });
}
