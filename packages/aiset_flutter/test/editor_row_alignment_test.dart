import 'package:aiset_flutter/aiset_flutter.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_utils/render_fixtures.dart';

// s4p-align: the geometry barrier for the two row-alignment defects
// measured in `qa_evidence/u1_web1600_coords.txt`.
//
//  * ALIGN-01: the tree-depth indent must apply to the WHOLE row block
//    (first line + action line + description line + indicator chips),
//    not only to the row's first line;
//  * ALIGN-02: the leading slot must have ONE width for a container row
//    (expand/collapse glyph) and a leaf row (spacer) alike, so every row
//    at a given depth starts its chip/title/value columns at the
//    same x.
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
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final spacing = AisetTheme.fallback.spacing;
  final density = AisetTheme.fallback.density;

  /// The x a row's CONTENT starts at: the row's own horizontal
  /// padding plus one `indent` step per tree depth, applied ONCE.
  double contentLeft(int depth) =>
      density.rowHorizontal + spacing.indent * depth;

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

  double leftOf(WidgetTester tester, String keyName) =>
      tester.getTopLeft(key(keyName)).dx;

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
      final removeBox = tester.getRect(key('row-action-remove:/profiles/p1'));
      expect(leftOf(tester, 'row-action-rename:/profiles/p1'),
          closeTo(removeBox.right + spacing.chipGap, 0.01));
    });

    testWidgets('types and constraints form one non-interactive group after the value',
        (tester) async {
      await pumpEditor(tester);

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
      final valueLeft = tester.getRect(key('row-value:/ui/volume')).left;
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
