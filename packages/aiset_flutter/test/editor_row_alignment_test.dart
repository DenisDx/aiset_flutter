import 'package:aiset_flutter/aiset_flutter.dart';
import 'package:aiset_flutter/src/widgets/theme_resolve.dart' show AisetPaint;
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
  /// [keyName]'s rect, anchored on the form's own
  /// left edge, so a centered or capped surface shifts no
  /// measurement.
  Rect rectRel(WidgetTester tester, Rect tree, String keyName) {
    final r = tester.getRect(key(keyName));
    return Rect.fromLTWH(r.left - tree.left, r.top, r.width, r.height);
  }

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

    // TEST RETARGETED by `proposal_ui_update1.md` §4 (ui-r1c, user
    // decision 2026-12-08: "прижимаются направо, чтобы визуально не
    // ломать дерево"). The OLD case asserted that the action line
    // sat on the row's LEFT content edge (one indent step per depth).
    // The new contract moves the chip cluster to the RIGHT edge of
    // the content box, while the value column (ALIGN-03) keeps its
    // single depth-independent x. This is a deliberate design
    // change the user asked for, not an assertion loosened to pass: the
    // test still pins an EXACT geometric invariant (chips'
    // right edge == the row's content right edge, i.e. the
    // separator's right edge) at multiple depths, and the new
    // HT-01..03 in editor_row_hit_targets_test.dart still pin the
    // ≥44 hit floor on the same chips.
    testWidgets("the action line of every row with affordances hugs the "
        "RIGHT content edge at every depth (report §4)", (tester) async {
      await pumpEditor(tester);

      // The row content box's RIGHT edge == the inset hairline
      // separator's right edge (both sit inside the constant
      // `inset` the ui-2 grid applies to both sides). Depth must not
      // move the right edge — the depth indent lives on the
      // LEFT content lines only.
      double contentRight(String rowPath) =>
          tester.getRect(key('row-separator:$rowPath')).right;

      // /tags is the depth-1 array container (its ADD chip
      // was the old measured defect at the page edge); /tags/0 and
      // /profiles/p1 are depth-2 rows with remove/rename.
      for (final (path, rowPath) in <(String, String)>[
        ('/tags', '/tags'),
        ('/tags/0', '/tags/0'),
        ('/profiles/p1', '/profiles/p1'),
      ]) {
        final actions = tester.getRect(key('row-actions:$path'));
        expect(actions.right, closeTo(contentRight(rowPath), 0.01),
            reason: 'the chip cluster hugs the row content right edge '
                'for $path (deep rows are NOT shifted left by their '
                'depth indent)');
      }

      // The whole cluster stays INSIDE the content box on both
      // edges — the "nothing sticks past the screen" half
      // of §4. Under a naive fixed-`Row` the chips would push
      // past the right edge; under the old left-pinned
      // Wrap the right edge would sit far inside.
      final contentL = tester.getRect(key('row-separator:/profiles/p1')).left;
      final contentR = tester.getRect(key('row-separator:/profiles/p1')).right;
      for (final path in ['/tags', '/tags/0', '/profiles/p1']) {
        final a = tester.getRect(key('row-actions:$path'));
        expect(a.left, greaterThanOrEqualTo(contentL - 0.01),
            reason: '$path cluster does not escape the content LEFT edge');
        expect(a.right, lessThanOrEqualTo(contentR + 0.01),
            reason: '$path cluster does not escape the content RIGHT edge');
      }

      // A multi-chip cluster keeps its chips on one
      // right-biased run (same center line, adjacent with the
      // chip gap) rather than scattering.
      final removeBox =
          tester.getRect(key('row-action-remove:/profiles/p1'));
      final renameBox =
          tester.getRect(key('row-action-rename:/profiles/p1'));
      expect(removeBox.center.dy, closeTo(renameBox.center.dy, 1),
          reason: 'remove and rename share one run at a wide form');
      final earlier = removeBox.left <= renameBox.left ? removeBox : renameBox;
      final later = earlier == removeBox ? renameBox : removeBox;
      expect(later.left - earlier.right,
          closeTo(spacing.chipGap, 0.01),
          reason: 'adjacent chips in the run are separated by exactly one '
              'chip gap (the cluster is contiguous, not spread)');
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
    // TEST RETARGETED by `ui-2-layout` (report1/AISET-2 +
    // report2/AISET-10). This group used to pin the
    // RETIRED mechanism twice over: the value column at
    // `contentLeft(depth) + toggleSlot + 260 + gap`, i.e. BOTH a
    // FIXED 260 px name column (AISET-2's dead gutter) AND a value x
    // that moved by one `indent` per depth (AISET-10's measured
    // symptom: "x≈625 at depth 0 vs x≈664 at depth 1").
    // The contract it now pins is the one the two reports ask
    // for: ONE value column for the WHOLE tree, whatever
    // the depth, and a column width the painted
    // names actually need. The alignment assertion is not
    // weakened: it is the same equality over the same sibling sets,
    // now across depths as well as within one.
    testWidgets('sibling rows whose titles differ in width put '
        'their `row-value` at ONE left edge at the capped wide width, at '
        'EVERY depth and in both disclosure states — and the shared '
        'column is the widest painted name, not the retired '
        '260 px cap', (tester) async {
      await pumpEditor(tester);

      // The tree is the capped 840 form here (viewport
      // 1200), so every row really is in the TWO-COLUMN shape.
      final tree = tester.getRect(key('aiset-editor-tree'));
      expect(tree.width, closeTo(840, 0.01),
          reason: 'precondition: a capped, centered wide form');

      // Depth 0, 1 and 2 in one set: `/ui` and `/pinned`
      // are depth-1 siblings, `/ui/volume` a depth-2
      // child, the root row depth 0. Four different title
      // widths, THREE different depths, one expected value x.
      const depth1 = ['/ui', '/pinned', '/locked', '/must'];
      const depth2 = [
        '/ui/volume', '/ui/voice', '/ui/mode', '/ui/sound', //
        '/api/token', '/api/host', '/tags/0', '/profiles/p1',
      ];
      final all = <String>[
        '',
        ...depth1,
        ...depth2,
      ];

      // COLLAPSED (the shipped default) first: the name column holds
      // only the title.
      final xs = [for (final path in all) leftOf(tester, 'row-value:$path')];
      expect(xs.toSet().length, 1,
          reason: 'ONE value x across siblings AND across depths: $xs');

      // A-I: the shared column is the widest name the
      // tree paints, so a short title no longer opens a fixed
      // gutter. Derived INDEPENDENTLY of the implementation: the
      // painted `row-title:` texts, measured at the theme's own
      // `title` shape and the ambient text scale.
      final paint = AisetPaint.of(tester.element(key('aiset-editor-tree')));
      final scaler = MediaQuery.textScalerOf(
          tester.element(key('aiset-editor-tree')));
      double widest = 0;
      for (final path in all) {
        final text = tester
            .widget<Text>(key('row-title:$path'))
            .data!;
        final tp = TextPainter(
          text: TextSpan(text: text, style: paint.typography.title),
          textDirection: TextDirection.ltr,
          textScaler: scaler,
          maxLines: 1,
        )..layout();
        if (tp.width > widest) widest = tp.width;
        tp.dispose();
      }
      // value x = inset + toggleSlot + COLUMN + gap,
      // so the column is what is left after the three known terms.
      final column = xs.first -
          density.rowHorizontal -
          spacing.toggleSlot -
          kValueColumnGap;
      expect(column, closeTo(widest, 1.0),
          reason: 'the shared column IS the widest painted name '
              '($widest px), not a reserved constant');
      expect(column, lessThan(260),
          reason: 'non-vacuity: this fixture\u2019s names fit inside LESS than '
              'the retired 260 px column, so a re-hardcoded 260 fails here');

      // And the depth-1 / depth-2 rows really DO have
      // different content edges — the equality above is
      // therefore about the value column, not about a tree that
      // stopped indenting at all (report2/AISET-10:
      // "indentation applies to the name only").
      expect(leftOf(tester, 'row-title:/ui/volume'),
          greaterThan(leftOf(tester, 'row-title:/ui')),
          reason: 'the name still carries its depth indent');
      expect(leftOf(tester, 'row-title:/ui'),
          greaterThan(leftOf(tester, 'row-title:')));

      // EXPANDED: the key line joins the name column and
      // the type chip joins the value group; the COLUMNS
      // do not move.
      await showTechnicalDetails(tester);
      for (final path in all) {
        expect(leftOf(tester, 'row-value:$path'), closeTo(xs.first, 0.01),
            reason: 'opening the details must not move the value column '
                '($path)');
      }
    });

    testWidgets('the COMPACT flow shape survives at a narrow form: no '
        'row aligns to a shared column x, each value follows '
        'its own title, and nothing escapes the surface '
        '\u2014 report2/AISET-10, A-III', (tester) async {
      tester.view.physicalSize = const Size(360, 4000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final controller = await openRenderController();
      await tester.pumpWidget(AisetEditor(controller: controller));
      await tester.pump();

      final tree = tester.getRect(key('aiset-editor-tree'));
      expect(tree.width, closeTo(360, 0.01),
          reason: 'precondition: a genuinely narrow form');

      // Two depth-2 siblings whose titles differ by 16 px:
      // in the TWO-COLUMN shape both values sit at one shared x; in the
      // flow shape each value takes the place right after its own
      // title (or a run of its own, starting at the content edge).
      final volumeTitle = rectRel(tester, tree, 'row-title:/ui/volume');
      final volumeValue = rectRel(tester, tree, 'row-value:/ui/volume');
      final voiceTitle = rectRel(tester, tree, 'row-title:/ui/voice');
      final voiceValue = rectRel(tester, tree, 'row-value:/ui/voice');

      // The shape's own rule (A-III): a value never
      // is stranded past its title\u0027s line
      // without moving down instead.
      for (final (title, value) in [
        (volumeTitle, volumeValue),
        (voiceTitle, voiceValue),
      ]) {
        final followsOnTheLine = value.left >= title.right;
        final movedToItsOwnRun = value.top >= title.bottom;
        expect(followsOnTheLine || movedToItsOwnRun, isTrue,
            reason: 'a flow part either follows its title or takes a '
                'run of its own');
      }
      // Non-vacuity in the OTHER direction: a shared
      // column x at this width would mean the fixed
      // name column was forced where the two columns
      // cannot fit (the shape this test exists to distinguish).
      expect(volumeValue.left == voiceValue.left, isFalse,
          reason: 'two titles of two different widths put their values at '
              'two different x\u0027es in the flow shape');
      // Nothing is stranded past the surface, and the
      // compact content inset is the form gutter the
      // rows are padded by (report2/AISET-11).
      expect(volumeValue.right, lessThanOrEqualTo(tree.right + 0.01));
      expect(voiceValue.right, lessThanOrEqualTo(tree.right + 0.01));
      final contentEdge = AisetTheme.fallback.spacing.gutter +
          AisetTheme.fallback.spacing.indent * 2 +
          AisetTheme.fallback.spacing.toggleSlot;
      expect(voiceValue.left, closeTo(contentEdge, 0.01),
          reason: 'the value that had to wrap starts at its row\u0027s '
              'content edge, not behind the title');
      expect(tester.takeException(), isNull,
          reason: 'the compact stack overflows nothing at 360 px');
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
