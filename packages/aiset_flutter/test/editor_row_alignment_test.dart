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

  /// The minimum HIT box of every row affordance, mirrored from
  /// `_kAisetMinTouchTarget` (`SPEC.md` §40 condition 3,
  /// report2/AISET-8). ALIGN-04 bounds a row's height by it: one line of
  /// content is the padding plus this floor, and
  /// the floor is NOT tradeable (T-124).
  const double kMinHit = 44;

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

  /// The row's FIRST LINE box: the DEEPEST `Row` that is an
  /// ancestor of BOTH the title and the cluster.
  ///
  /// Why this is the right subject for the height law
  /// (reviewer UI6-05, round ui-6b): the row block is
  /// `node-row:` — the padded `Container` — and its height is
  /// `2*rowVertical + firstLine + separator` (verified: 52.50
  /// = 2×4 + 44 + 0.5 on every `kChipRows` row). A description line
  /// or a validation chip is ANOTHER child of that `Column`, so
  /// a row that legitimately carries one makes the BLOCK taller while
  /// the first line is untouched. Measuring the
  /// height law on the block therefore bounds
  /// FIXTURE CONTENT, not the layout rule, and it
  /// breaks the day a cluster row gains a legal
  /// `description:`. The first line is what ui-6/D2
  /// actually changed and what the law is about.
  Rect firstLineBox(WidgetTester tester, String path) {
    final List<Element> titleRows = find
        .ancestor(of: key('row-title:$path'), matching: find.byType(Row))
        .evaluate()
        .toList();
    final List<Element> actionRows = find
        .ancestor(of: key('row-actions:$path'), matching: find.byType(Row))
        .evaluate()
        .toList();
    final List<Element> common =
        titleRows.where((Element e) => actionRows.contains(e)).toList();
    expect(common, isNotEmpty,
        reason: '$path: no `Row` is an ancestor of BOTH the title and the '
            'cluster, so the first line has no box to measure — the '
            'row shape this law is about is gone');
    // Deepest = the line itself, not an enclosing chrome row.
    common.sort((Element a, Element b) => b.depth.compareTo(a.depth));
    final RenderBox line = common.first.renderObject! as RenderBox;
    return line.localToGlobal(Offset.zero) & line.size;
  }

  /// True when [path] renders a line BELOW the first
  /// one (a descriptor or a staged validation error).
  ///
  /// The block-height bound stays in force ONLY where this is false,
  /// and this predicate makes that condition EXPLICIT instead of
  /// an accident of the fixture.
  bool hasExtraLines(WidgetTester tester, String path) =>
      key('row-description:$path').evaluate().isNotEmpty ||
      find
          .byWidgetPredicate((Widget w) =>
              w.key is ValueKey<String> &&
              (w.key as ValueKey<String>).value
                  .startsWith('row-error:$path:'))
          .evaluate()
          .isNotEmpty;

  /// Every `Semantics` LABEL published in the built tree.
  ///
  /// The ALIGN-04 census reads the WIDGET's `properties.label`, the
  /// shipped idiom of this package (`publishedHint` in
  /// `editor_chrome_tooltip_test.dart`, `entrySemantics` in
  /// `test_utils/tools_menu.dart`): it is the string the control
  /// declares, it survives merging and clipping differences, and
  /// it needs no deprecated API (`SemanticsData.hasFlag` and
  /// `RendererBinding.pipelineOwner` are both `@Deprecated`
  /// in this SDK and the 26-issue analyze budget has no room for
  /// either).
  List<String> publishedLabels(WidgetTester tester) {
    final labels = <String>[];
    for (final Element el in find.byType(Semantics).evaluate()) {
      final String? label = (el.widget as Semantics).properties.label;
      if (label != null && label.isNotEmpty) labels.add(label);
    }
    return labels;
  }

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

    // TEST RETARGETED TWICE, and the second retarget is the
    // user narrowing his own earlier ruling.
    //
    //  * ui-r1c (§4, 2026-12-08, "прижимаются направо, чтобы
    //    визуально не ломать дерево"): replaced the original
    //    LEFT-content-edge claim with "the cluster hugs
    //    the RIGHT edge of the content box", asserted as
    //    `row-actions:<path>.right == row-separator:<path>.right`.
    //  * ui-6/D2 (§15, the user on 2026-12-12, NARROWING §4): "надо
    //    переносить их вниз только если они не влезают, и без огромного
    //    отступа". The right-edge law is what MADE the defect: to
    //    satisfy it the cluster was an always-separate
    //    `Align(centerRight)` band, so one 44 px `add` chip sat 492 px
    //    to the right of the 64 px of text it acts on, on a second
    //    line, and the row measured 71 px for 16 px of content. The
    //    coordinator verified neither `SPEC.md` nor `SPEC_.md` fixes
    //    chip placement, so this is a proposal-level narrowing,
    //    not a specification change.
    //
    // WHAT THE CASE STILL WITNESSES, and it is not less
    // than before: (i) the cluster stays INSIDE the content column on
    // BOTH edges at every depth — the "nothing sticks past the
    // screen" half of §4, unchanged and still exact;
    // (ii) the chips of one cluster are contiguous at exactly one
    // `spacing.chipGap` and share one centre line, so the
    // cluster is one object and not scattered; and (iii) NEW, the
    // property whose absence let D1/D2 through 677 green cases: the
    // cluster's distance to the row's own text is the token
    // gap, and the row is one line tall. The retired right-edge
    // equality is deliberately NOT kept as a weakened
    // "somewhere on the right" assertion: it is false now,
    // and a false-but-loose expectation witnesses nothing.
    testWidgets("the affordance cluster trails the row content INSIDE the "
        "content column at every depth (§4 as narrowed by ui-6/D2)",
        (tester) async {
      await pumpEditor(tester);

      // /tags is the depth-1 array container; /tags/0 and
      // /profiles/p1 are depth-2 rows with remove/rename.
      const List<String> chipRows = <String>[
        '/tags',
        '/tags/0',
        '/profiles/p1',
      ];

      for (final path in chipRows) {
        final actions = tester.getRect(key('row-actions:$path'));
        final content = tester.getRect(key('row-separator:$path'));
        // (i) containment, at every depth. The old claim
        // (right edge == content right edge) implied this;
        // it has to be stated now that the right edge is
        // no longer pinned to anything.
        expect(actions.left, greaterThanOrEqualTo(content.left - 0.01),
            reason: '$path: the cluster escapes the content LEFT edge '
                '($actions vs $content)');
        expect(actions.right, lessThanOrEqualTo(content.right + 0.01),
            reason: '$path: the cluster escapes the content RIGHT edge — the '
                '"nothing sticks past the screen" half of §4 ($actions '
                'vs $content)');
        // (iii) INLINE: the cluster shares the title's line rather
        // than being a band below it. This is the exact
        // property the always-separate band destroyed, and it is
        // what the row-height bound below expresses too.
        final title = tester.getRect(key('row-title:$path'));
        expect(actions.top, lessThan(title.bottom),
            reason: '$path: the cluster is on a line of its own BELOW the '
                'title at a width where the line has room — the '
                'retired band shape. cluster $actions, title $title');
        expect(actions.bottom, greaterThan(title.top),
            reason: '$path: the cluster is ABOVE the title line. '
                'cluster $actions, title $title');
        // (iii) THE INSET IS THE TOKEN, not a fraction of the row: the
        // measured defect was 492 px of void here.
        final value = tester.getRect(key('row-value:$path'));
        final trailing = actions.left - value.right;
        expect(trailing, closeTo(spacing.chipGap, 0.01),
            reason: '$path: the content-to-cluster distance must be exactly one '
                '`spacing.chipGap` (${spacing.chipGap}). Measured '
                '${trailing.toStringAsFixed(2)} px (cluster $actions, value '
                '$value). ui-6/D2 measured 492 px here.');
        // (iii) ONE LINE TALL — measured on the FIRST
        // LINE (reviewer UI6-05). The row BLOCK may
        // legitimately grow for a description line or a staged
        // validation error, and that growth is not the defect
        // this law exists to exclude.
        final row = tester.getRect(key('node-row:$path'));
        final firstLine = firstLineBox(tester, path);
        expect(
            firstLine.height,
            lessThanOrEqualTo(kMinHit +
                AisetTheme.fallback.radii.borderWidth + 0.01),
            reason: '$path: the row’s FIRST LINE may take nothing more than the '
                'hit floor the chips bring (plus the separator hairline '
                'the box reports). Measured first line '
                '${firstLine.height.toStringAsFixed(2)} px against a bound of '
                '${kMinHit + AisetTheme.fallback.radii.borderWidth} '
                '(firstLine $firstLine, block $row). The retired '
                'shape measured 70.5 px of BLOCK for 16 px of text.');
        // The BLOCK bound is kept, not weakened — it is
        // simply now stated with the condition it silently relied
        // on. A cluster row with no extra lines must
        // still pay only padding + the line + the hairline.
        if (!hasExtraLines(tester, path)) {
          expect(
              row.height,
              lessThanOrEqualTo(2 * density.rowVertical + kMinHit +
                  AisetTheme.fallback.radii.borderWidth + 0.01),
              reason: '$path: ${row.height} px of row for one line of content is '
                  'the "tearing the element apart by height" the user '
                  'reported (row $row). Applies because this row carries '
                  'no description or error line (hasExtraLines is false).');
        }
      }

      // (ii) A multi-chip cluster keeps its chips on one
      // run (same center line, adjacent with the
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
      // And the cluster's centre line is the TITLE's centre line: the
      // 44 px hit box is centred against the 16 px of text, not hung
      // below it.
      final titleOfPair =
          tester.getRect(key('row-title:/profiles/p1'));
      expect(removeBox.center.dy, closeTo(titleOfPair.center.dy, 1),
          reason: 'the first line is ONE centre line for text and chips '
              '(chip $removeBox, title $titleOfPair)');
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

  // -- ALIGN-04 (round ui-6, defect D2): the affordance cluster is a TRAILING
  //    PART OF THE ROW'S FIRST LINE, and drops to a line of its own ONLY when
  //    it cannot fit.
  //
  // WHY THIS GROUP EXISTS. `_actionLine` was, until this round, one more child
  // of the row's `Column` wrapped in `Align(centerRight)`: an
  // ALWAYS-SEPARATE band. Measured by the coordinator on the shared
  // render fixture at 900 px, the `/tags` title sat at `[86,500-150,516]`
  // while its single `add` chip sat at `[818,518-862,562]` — 492 px of dead
  // space and a 71 px row for 16 px of text. No shipped case compared a
  // chip's rect with the text it acts on, so 677 green cases passed it.
  //
  // THE LAW, DERIVED BEFORE MEASURING (the anti-circularity rule of
  // `proposal_ui_update1.md` §15, the round ui-r2b ledger entry for
  // `chrome_contract` FO-01: an expectation read off a running build is a
  // screenshot and protects nothing). Authorities: the user's §4 ruling as he
  // NARROWED it
  // on 2026-12-12 ("надо переносить их вниз только если они не влезают, и
  // без огромного отступа"); `SPEC.md` §40 condition 3 / report2 AISET-8 (the
  // `_kAisetMinTouchTarget` hit floor, not tradeable — T-124); report2
  // AISET-10 A-II (one depth-independent value column x); report2 AISET-11
  // B (full-bleed reveal highlight, separator inside the content column, i.e.
  // the row's padding contract is untouched); `proposal_1.md` 106-115
  // (the content-aware flow rule this file already implements: a part that
  // does not fit moves to the next line WHOLE and controls are never shrunk).
  //
  // With `C` = the cluster box, `T`/`V` the row's title/value boxes, `g` =
  // `spacing.chipGap`, `hit` = `kMinHit`, `pad` = `density.rowVertical`,
  // `sep` = the row separator box (the content column), and `P` =
  // the value/metadata group's OUTER PAINTED BOX: `contentParts` reads
  // a metadata part at the pill it paints, NOT at its keyed `Text`, which
  // sits inside that pill (`label()` keys a `Semantics(container:)` around
  // the text). `P` is the box the value group's own `Wrap` lays out, so `P`
  // is the edge the token gap is measured to.
  //
  //  * INLINE WHEN IT FITS: `C` overlaps `T`'s band (`C.top < T.bottom`
  //    and `C.bottom > T.top`), and the nearest content edge to its LEFT is
  //    exactly `g` away. THE EDGE THIS LAW MEASURES IS `P` — never a keyed
  //    `Text` box, and never the title (reviewer UI6-03, round ui-6b:
  //    read off the keyed inner box the SAME gap is
  //    `chipGap + chipPadding − baseline` = 11.00 px against the 6.00 px
  //    token, and that is true of `row-type` with the technical details
  //    open just as much as of `chip-pending`). The inset is a token of
  //    the scale, never a fraction of the row width, so 492 px is not merely
  //    smaller now, it is unrepresentable. CHIP-08 pins `P` on a row that
  //    carries BOTH a cluster and a pending indicator, and asserts
  //    there that `P` and the keyed box really differ — or this law would
  //    pass just as vacuously on a row where the two coincide.
  //  * ONE CENTRE LINE: `C.center.dy == T.center.dy ± 1`, i.e. the 44 px hit
  //    box is centred against the 16 px text instead of hanging off it.
  //  * ONE LINE TALL: `L.height <= hit + borderWidth`, where
  //    `L` is the row's FIRST-LINE box (`firstLineBox`: the deepest
  //    `Row` that is an ancestor of both `T` and `C`).
  //    The BLOCK bound `row.height <= 2*pad + hit + borderWidth`
  //    is KEPT where it is valid, i.e. only while the row carries
  //    no description or error line (`hasExtraLines`): the
  //    block is `2*pad + L + separator + (any extra lines)`, so an
  //    unconditional block bound bounds FIXTURE CONTENT
  //    rather than the layout rule and breaks the day a cluster row
  //    gains a legal `description:` (reviewer UI6-05, AB-06;
  //    demonstrated on a copy fixture where `/tags`
  //    grew a description: block 52.50 -> 65.50, failing
  //    the old bound, while the first line stayed 44.00
  //    and the new bound held).
  //  * DROPS ONLY ON GENUINE NON-FIT: where the run cannot host the cluster,
  //    `C.top >= T.bottom` — below, never beside at a distance — with
  //    every chip still >= `hit` and inside `[sep.left, sep.right]`.
  //  * THE VALUE COLUMN DOES NOT MOVE: a row with a cluster and a
  //    cluster-less row share one `row-value` x.
  //
  // Deliberately NOT asserted: any chip width, a control count per line,
  // or an exact row height. The test font advances every glyph at exactly
  // `fontSize`, so those numbers would be test-font artifacts; every
  // bound above is a theme token or the §40 floor.
  group('ALIGN-04: the cluster trails the first line and drops only on non-fit '
      '(ui-6 D2)', () {
    final gap = spacing.chipGap;

    /// The fixture rows that carry affordances: two containers
    /// (`add`) and two items (`remove`, plus `rename` on the dynamic
    /// key).
    const List<String> kChipRows = <String>[
      '/tags',
      '/tags/0',
      '/profiles',
      '/profiles/p1',
    ];

    /// The pill that [_metadata()] paints around the whole
    /// indicator group: a `DecoratedBox` with a rounded `BoxDecoration`.
    ///
    /// This is the box the value group's outer `Wrap` lays out as ONE
    /// PART, so it — not the keyed `Text` inside it — is the edge the
    /// token gap is measured to (see [contentParts]).
    ///
    /// Identified by its ROUNDED decoration rather than by distance from
    /// the key, deliberately: the row's own `DecoratedBox` (the
    /// reveal-highlight box) carries a `BoxDecoration` with NO
    /// radius, and a `Container`'s decoration is not a
    /// `DecoratedBox` at all — measured, the row box spans the whole
    /// content column (`180..1020` at a 1200 px form), so a
    /// plain "nearest box of that type" climb that could reach it would
    /// report a NEGATIVE gap. The predicate cannot match it.
    Finder pillBox(String id, String path) => find.ancestor(
          of: key('$id:$path'),
          matching: find.byWidgetPredicate((Widget w) =>
              w is DecoratedBox &&
              w.decoration is BoxDecoration &&
              (w.decoration as BoxDecoration).borderRadius != null),
        );

    /// The row's content parts the cluster trails: its value group and
    /// its indicator group, each as the box the flow REALLY lays out.
    ///
    /// Deliberately NOT the title: in the wide two-column shape the name
    /// column is a separate box whose slack the value column
    /// is SUPPOSED to sit behind (report2/AISET-10 A-II, ALIGN-03),
    /// so measuring an inset against the title would fail the
    /// very alignment this round must preserve.
    ///
    /// THE REFERENCE IS THE OUTER PAINTED BOX, and that is
    /// the whole of reviewer finding UI6-03 (round ui-6b). A metadata
    /// part is keyed on its INNER `Text` (`label()` puts the
    /// `ValueKey` on a `Semantics(container:)` wrapping the text),
    /// and that text sits INSIDE the group's `chipPadding` inside its
    /// pill. So the inset law, read off the keyed box, measures
    /// `chipGap + chipPadding − baseline` instead of `chipGap`:
    /// measured **11.00 px against the 6.00 px token** on `/tags/0`.
    /// The outer pill box measures exactly 6.00.
    ///
    /// This is NOT confined to `chip-pending`, which is where the
    /// reviewer stopped: with the technical details OPEN the rightmost
    /// part of EVERY cluster row is `row-type`, and the same 11.00-vs-6.00
    /// error applies there (`/tags`, `/tags/0`,
    /// `/profiles`, `/profiles/p1` all measured 11.00). The
    /// indicator-less collapsed shape happens to read the same value
    /// either way, because `row-value`'s keyed `Text` carries no
    /// pill and IS its own part's painted edge.
    ///
    /// `row-value` is therefore NOT climbed: it has no
    /// pill, and climbing would aim at the row box, which
    /// `pillBox`'s rounded-decoration predicate already excludes.
    List<Rect> contentParts(WidgetTester tester, String path) {
      final ids = <String>[
        'row-value',
        'row-type',
        'chip-required',
        'chip-const',
        'chip-readonly',
        'chip-secret',
        'chip-noteditable',
        'chip-pending',
        'chip-invalid',
      ];
      return <Rect>[
        for (final id in ids)
          if (key('$id:$path').evaluate().isNotEmpty)
            id == 'row-value'
                ? tester.getRect(key('$id:$path'))
                : tester.getRect(pillBox(id, path).first),
      ];
    }

    /// The keyed (INNER) box of a metadata part — the reference
    /// this file used before ui-6b. Used only as a
    /// NON-VACUITY precondition in CHIP-08: it must
    /// demonstrably differ from the outer box on the row the law is
    /// measured on, or that law would pass just as well on a row where the
    /// two coincide and could not fail when the reference regresses.
    Rect innerPartBox(WidgetTester tester, String id, String path) =>
        tester.getRect(key('$id:$path'));

    /// Where the cluster sits RELATIVE TO ITS CONTENT, in one of the two
    /// shapes the ruling allows and no third.
    ///
    ///  * INLINE — some content part shares the cluster's run (its
    ///    centre line falls inside the cluster's vertical band and it ends at
    ///    or before the cluster's left edge). Then the gap
    ///    between them must be EXACTLY `spacing.chipGap`: a `Wrap`
    ///    charges its `spacing` once per adjacent pair on a
    ///    run, so the correct answer is the token itself. This
    ///    is the claim the 492 px void violated.
    ///  * DROPPED — no content part is on the cluster's run. Then the
    ///    cluster took a run of its own, and two things
    ///    must hold: it is BELOW the content it follows
    ///    (`cluster.top >= that part's bottom`), and it starts at
    ///    that run's LEFT edge, i.e. not further right than the content
    ///    above it (`cluster.left <= that part's left + gap`).
    ///    The right-shift bound is the decisive half: an
    ///    `Align(centerRight)` band ends up 500 px right of its own
    ///    content and fails here even though it is
    ///    legitimately "below".
    ///
    /// Returns the measured inset (INLINE) or the measured right-shift
    /// beyond the content edge (DROPPED), together with the branch taken, so
    /// the caller's failure text names the geometry it expected.
    ({bool inline, double delta, Rect reference}) clusterRelation(
        WidgetTester tester, String path, Rect cluster, double gap) {
      final parts = contentParts(tester, path);
      final onRun = <Rect>[
        for (final r in parts)
          if (r.center.dy >= cluster.top &&
              r.center.dy <= cluster.bottom &&
              r.right <= cluster.left + 0.01)
            r,
      ];
      if (onRun.isNotEmpty) {
        final right =
            onRun.map((Rect r) => r.right).reduce((a, b) => a > b ? a : b);
        return (
          inline: true,
          delta: cluster.left - right,
          reference: onRun.firstWhere((Rect r) => r.right == right)
        );
      }
      final above = <Rect>[
        for (final r in parts) //
          if (r.bottom <= cluster.top + 0.01) r
      ];
      expect(above, isNotEmpty,
          reason: '$path: the cluster is on a run of its own, so some content '
              'part must be ABOVE it — a cluster floating in an empty '
              'row witnesses nothing ($cluster, parts $parts)');
      final ref = above.reduce((a, b) => a.bottom >= b.bottom ? a : b);
      return (
        inline: false,
        delta: cluster.left - ref.left,
        reference: ref,
      );
    }

    testWidgets('CHIP-01 a wide form puts every cluster INLINE, one token gap '
        'from its own content, on the title’s centre line, in one line of '
        'row height', (tester) async {
      await pumpEditor(tester);
      final tree = tester.getRect(key('aiset-editor-tree'));
      expect(tree.width, closeTo(840, 0.01),
          reason: 'precondition: the capped wide form — exactly the shape where '
              'the retired band threw the chips to the far right');

      // A cluster-LESS row supplies the value-column x the
      // chips must not disturb (report2/AISET-10 A-II, §15 A4-a).
      expect(key('row-actions:/api'), findsNothing,
          reason: 'fixture: /api really carries no affordance, so the '
              'comparison below is chip-row vs cluster-less row');
      final valueXNoChips = leftOf(tester, 'row-value:/api');

      for (final path in kChipRows) {
        final actions = key('row-actions:$path');
        expect(actions, findsOneWidget, reason: '$path must render a cluster');
        final c = tester.getRect(actions);
        final t = tester.getRect(key('row-title:$path'));
        final row = tester.getRect(key('node-row:$path'));
        final sep = tester.getRect(key('row-separator:$path'));

        // INLINE: shares the title's band.
        expect(c.top, lessThan(t.bottom),
            reason: '$path: the cluster sits BELOW its title at a width where '
                'the line has room — the retired always-separate band. '
                'cluster $c, title $t');
        expect(c.bottom, greaterThan(t.top),
            reason: '$path: the cluster sits ABOVE the title line. $c / $t');

        // INLINE, AND THE INSET IS THE TOKEN.
        final rel = clusterRelation(tester, path, c, gap);
        expect(rel.inline, isTrue,
            reason: '$path: in the capped wide shape the cluster must '
                'share a run with the value group, not take a line of '
                'its own (cluster $c, reference ${rel.reference})');
        expect(rel.delta, closeTo(gap, 0.01),
            reason: '$path: the content-to-cluster distance must be exactly one '
                '`spacing.chipGap` ($gap); measured '
                '${rel.delta.toStringAsFixed(2)} px (cluster $c, content '
                'edge ${rel.reference.right}). ui-6/D2 measured 492 px '
                'here, so a width-driven inset fails this line.');

        // ONE CENTRE LINE for text and chips alike.
        expect(c.center.dy, closeTo(t.center.dy, 1),
            reason: '$path: the 44 px chip box and the 16 px title must share '
                'one centre line or the row is torn by height again '
                '($c / $t)');

        // ONE LINE TALL, measured on the FIRST LINE
        // (reviewer UI6-05, AB-06): the row BLOCK may
        // legitimately grow for a description or a staged error line,
        // and that growth is not the defect this law
        // excludes. The block bound is KEPT, not weakened, and is
        // now conditional on the thing it silently
        // assumed (no extra lines).
        expect(
            firstLineBox(tester, path).height,
            lessThanOrEqualTo(kMinHit +
                AisetTheme.fallback.radii.borderWidth + 0.01),
            reason: '$path: the row’s FIRST LINE may take nothing more than the '
                'hit floor the chips bring (plus the separator hairline '
                'its box reports). The shape the user reported as tearing '
                'the element apart measured 70.5 px of BLOCK for '
                '16 px of text.');
        if (!hasExtraLines(tester, path)) {
          expect(
              row.height,
              lessThanOrEqualTo(2 * density.rowVertical + kMinHit +
                  AisetTheme.fallback.radii.borderWidth + 0.01),
              reason: '$path: ${row.height} px of row for one line of content is '
                  'the shape the user reported as tearing the element apart '
                  '(the retired measurement was 70.5 px). Applies because '
                  'this row carries no description/error line.');
        }

        // INSIDE the content column on both edges (§4 unchanged, A4-c).
        expect(c.left, greaterThanOrEqualTo(sep.left - 0.01),
            reason: '$path: the cluster escapes the content LEFT edge');
        expect(c.right, lessThanOrEqualTo(sep.right + 0.01),
            reason: '$path: the cluster escapes the content RIGHT edge');

        // THE VALUE COLUMN DID NOT MOVE.
        expect(leftOf(tester, 'row-value:$path'),
            closeTo(valueXNoChips, 0.01),
            reason: '$path: a trailing cluster must not move the value column x '
                '(report2/AISET-10 A-II): got '
                '${leftOf(tester, 'row-value:$path')} against the '
                'cluster-less $valueXNoChips');
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('CHIP-02 the two-chip cluster is one contiguous inline run '
        'that ends at its own last chip, not at the row edge',
        (tester) async {
      await pumpEditor(tester);
      final cluster = tester.getRect(key('row-actions:/profiles/p1'));
      final remove = tester.getRect(key('row-action-remove:/profiles/p1'));
      final rename = tester.getRect(key('row-action-rename:/profiles/p1'));
      expect(remove.center.dy, closeTo(rename.center.dy, 1),
          reason: 'the two chips share one run: $remove / $rename');
      final earlier = remove.left <= rename.left ? remove : rename;
      final later = earlier == remove ? rename : remove;
      expect(later.left - earlier.right, closeTo(gap, 0.01),
          reason: 'adjacent chips are exactly one chip gap apart (the cluster '
              'is contiguous, not spread)');
      expect(cluster.left, closeTo(earlier.left, 0.01),
          reason: 'the keyed box IS the cluster: $cluster vs $earlier');
      expect(cluster.right, closeTo(later.right, 0.01),
          reason: 'and it ends at its last chip. Had the cluster still been an '
              '`Align`ed band it would end at the content right edge '
              '($cluster)');
      final title = tester.getRect(key('row-title:/profiles/p1'));
      expect(cluster.top, lessThan(title.bottom),
          reason: 'a two-chip cluster is inline at this width: $cluster / $title');
      expect(tester.takeException(), isNull);
    });

    testWidgets('CHIP-03 at 240 px the cluster that cannot fit goes '
        'BELOW its line, keeps every 44 px hit floor, and '
        'overflows nothing (§15 A4-c)', (tester) async {
      // The other half of the user's sentence. An
      // always-inline build fails the `dropped > 0` claim; an
      // always-band build fails the "never beside at a
      // distance" and token-inset claims. Both are asserted here on
      // the narrowest surface the brief names.
      tester.view.physicalSize = const Size(240, 4000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final reported = <String>[];
      final previous = FlutterError.onError;
      FlutterError.onError = (FlutterErrorDetails details) {
        reported.add(details.exceptionAsString());
        previous?.call(details);
      };
      addTearDown(() => FlutterError.onError = previous);

      final controller = await openRenderController();
      await tester.pumpWidget(AisetEditor(controller: controller));
      await tester.pump();
      expect(reported, isEmpty,
          reason: 'the fixture lays out at 240 px before this case asks '
              'anything of it: ${reported.join(' | ')}');

      var dropped = 0;
      for (final path in kChipRows) {
        final actions = key('row-actions:$path');
        expect(actions, findsOneWidget,
            reason: '$path must still render its cluster at 240 px');
        final c = tester.getRect(actions);
        final t = tester.getRect(key('row-title:$path'));
        final sep = tester.getRect(key('row-separator:$path'));

        final inline = c.top < t.bottom && c.bottom > t.top;
        if (!inline) {
          dropped++;
          expect(c.top, greaterThanOrEqualTo(t.bottom - 0.01),
              reason: '$path: a cluster that does not fit goes BELOW the '
                  'title line, as a whole part (A-III) — never beside it '
                  'at a distance. cluster $c, title $t');
        }
        // The floor survives in BOTH branches: no chip is squeezed to
        // make the run fit (T-124: the floor is not a tradeable option).
        for (final id in <String>['add', 'remove', 'rename', 'up', 'down']) {
          final chip = key('row-action-$id:$path');
          if (chip.evaluate().isEmpty) continue;
          final size = tester.getSize(chip);
          expect(size.width, greaterThanOrEqualTo(kMinHit),
              reason: '$path/$id hit width ${size.width} < $kMinHit at 240 px: '
                  'the floor was traded for the inline run');
          expect(size.height, greaterThanOrEqualTo(kMinHit),
              reason: '$path/$id hit height ${size.height} < $kMinHit at 240 px');
        }
        // Nothing escapes the content column, in either branch.
        expect(c.left, greaterThanOrEqualTo(sep.left - 0.01),
            reason: '$path: the cluster escapes the content LEFT edge at 240 px '
                '($c vs $sep)');
        expect(c.right, lessThanOrEqualTo(sep.right + 0.01),
            reason: '$path: the cluster escapes the content RIGHT edge at 240 px '
                '($c vs $sep)');
      }
      expect(dropped, greaterThan(0),
          reason: 'non-vacuity: at 240 px at least one cluster must genuinely '
              'not fit inline, or this case does not exercise the drop it '
              'exists for');
      expect(reported, isEmpty,
          reason: '0 layout/paint exceptions with clusters inline or dropped at '
              '240 px: ${reported.join(' | ')}');
    });

    for (final double w in <double>[240, 360, 500, 840, 1200]) {
      for (final double scale in <double>[1.0, 2.0, 4.0]) {
        testWidgets('CHIP-04 the grid with clusters present overflows nothing '
            'and never leaves a cluster beside its text at a distance: '
            '${w.toInt()} px / $scale×', (tester) async {
          // The absent-keys view is ON: it is what adds the
          // disabled `add` affordance, i.e. the widest
          // cluster this fixture can produce, so the sweep measures the
          // worst case of the new inline run.
          tester.view.physicalSize = Size(w, 4000);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          final reported = <String>[];
          final previous = FlutterError.onError;
          FlutterError.onError = (FlutterErrorDetails details) {
            reported.add(details.exceptionAsString());
            previous?.call(details);
          };
          addTearDown(() => FlutterError.onError = previous);

          final controller = await openRenderController();
          await tester.pumpWidget(MediaQuery(
            data: MediaQueryData.fromView(tester.view)
                .copyWith(textScaler: TextScaler.linear(scale)),
            child: AisetEditor(controller: controller),
          ));
          await tester.pump();
          controller.showAbsent = true;
          await tester.pump();

          var witnessed = 0;
          for (final path in kChipRows) {
            final actions = key('row-actions:$path');
            if (actions.evaluate().isEmpty) continue;
            witnessed++;
            final c = tester.getRect(actions);
            final sep = tester.getRect(key('row-separator:$path'));
            expect(c.left, greaterThanOrEqualTo(sep.left - 0.01),
                reason: '$path at ${w.toInt()} px/$scale×: the cluster escapes '
                    'the content LEFT edge ($c vs $sep)');
            expect(c.right, lessThanOrEqualTo(sep.right + 0.01),
                reason: '$path at ${w.toInt()} px/$scale×: the cluster escapes '
                    'the content RIGHT edge ($c vs $sep)');
            // THE RULING, in whichever branch the width forces
            // (the title is deliberately NOT the reference:
            // see `clusterRelation`).
            final rel = clusterRelation(tester, path, c, gap);
            if (rel.inline) {
              expect(rel.delta, closeTo(gap, 0.01),
                  reason: '$path at ${w.toInt()} px/$scale×: the cluster shares a '
                      'run with its content but sits '
                      '${rel.delta.toStringAsFixed(1)} px from it instead of '
                      'one chip gap — the huge inset again ($c, content edge '
                      '${rel.reference.right})');
            } else {
              // Dropped: below, and never shoved to the right.
              expect(c.top, greaterThanOrEqualTo(rel.reference.bottom - 0.01),
                  reason: '$path at ${w.toInt()} px/$scale×: a cluster on a run '
                      'of its own must be BELOW the content it follows '
                      '($c, ${rel.reference})');
              expect(rel.delta, lessThanOrEqualTo(gap + 0.01),
                  reason: '$path at ${w.toInt()} px/$scale×: a dropped cluster '
                      'starts at its run\'s LEFT edge, '
                      '${rel.delta.toStringAsFixed(1)} px right of the content '
                      'above it — an `Align(centerRight)` band is the '
                      'shape this excludes ($c, ${rel.reference})');
            }
            for (final id in <String>[
              'add',
              'remove',
              'rename',
              'up',
              'down'
            ]) {
              final chip = key('row-action-$id:$path');
              if (chip.evaluate().isEmpty) continue;
              final size = tester.getSize(chip);
              expect(size.width, greaterThanOrEqualTo(kMinHit),
                  reason: '$path/$id at ${w.toInt()} px/$scale×: hit width '
                      '${size.width} < $kMinHit');
              expect(size.height, greaterThanOrEqualTo(kMinHit),
                  reason: '$path/$id at ${w.toInt()} px/$scale×: hit height '
                      '${size.height} < $kMinHit');
            }
          }
          expect(witnessed, greaterThan(0),
              reason: 'non-vacuity at ${w.toInt()} px/$scale×: no cluster was '
                  'mounted, so the sweep measured nothing');
          expect(reported, isEmpty,
              reason: '0 layout/paint exceptions at ${w.toInt()} px / $scale× '
                  'with clusters present: ${reported.join(' | ')}');
        });
      }
    }

    testWidgets('CHIP-05 a row with an open form renders NO cluster, and the '
        'inline placement does not steal the tap (§15 A4-e)',
        (tester) async {
      await pumpEditor(tester);
      expect(key('row-actions:/profiles/p1'), findsOneWidget,
          reason: 'precondition: the row has a cluster to lose');
      expect(key('row-action-rename:/profiles/p1'), findsOneWidget);

      // The tap still reaches the chip now that it lives
      // inside the value flow: this is the hit-test half of the
      // relocation, and a cluster that had merely been painted
      // somewhere would pass a pure-geometry case.
      await tester.tap(key('row-action-rename:/profiles/p1'),
          warnIfMissed: false);
      await tester.pump();
      expect(key('form-key:/profiles/p1'), findsOneWidget,
          reason: 'precondition: the rename form really opened from the '
              'inline chip');
      expect(key('row-actions:/profiles/p1'), findsNothing,
          reason: 'one affordance in flight at a time: opening a form takes the '
              'WHOLE cluster down; the relocation must not change that');
      expect(key('row-action-remove:/profiles/p1'), findsNothing,
          reason: 'and the sibling chip of the same cluster is gone too');
      expect(tester.takeException(), isNull);
    });

    testWidgets('CHIP-06 the relocation adds no semantics node: every '
        'affordance publishes its hint exactly once per control (§15 A4-f)',
        (tester) async {
      // The ui-r2c harness fact this pins: re-parenting a
      // `Semantics` subtree CAN add a node, so the census is
      // compared, not assumed. The comparison is
      // STRUCTURAL rather than a flat count: for each hint
      // string, the number of `Semantics` labels published by the tree must
      // equal the number of affordance controls that
      // legitimately publish it. Two containers share
      // `hintAddChild`, so "exactly 1 per string" is simply
      // false; "exactly one publication per publishing control" is the
      // property, and it fails loudly the moment the new place in the tree
      // duplicates or drops a node.
      final handle = tester.ensureSemantics();
      await pumpEditor(tester);

      const List<String> chips = <String>[
        'row-action-add:/tags',
        'row-action-remove:/tags/0',
        'row-action-add:/profiles',
        'row-action-remove:/profiles/p1',
        'row-action-rename:/profiles/p1',
      ];
      final List<String> hints = <String>[];
      for (final chipKey in chips) {
        final chip = key(chipKey);
        expect(chip, findsOneWidget, reason: '$chipKey must render');
        final String hint = tester
            .widget<Semantics>(
                find.ancestor(of: chip, matching: find.byType(Semantics)).first)
            .properties
            .label!;
        expect(hint, isNotEmpty,
            reason: '$chipKey publishes its hint as its accessible name (§40)');
        hints.add(hint);
        // The chip's own TWO-node shape is the
        // shipped design and not something this round may
        // change: the outer `_TapArea` carries the
        // DESCRIPTIVE hint (asserted above) and the inner
        // `_ChipBox` carries its bare visible token — the pair the
        // T-110 entry (A11Y-LEAF-ICON-DUP-LABEL) of `TODO.md`'s stage-3
        // residuals records. So the witness
        // here is that the relocation neither added a third
        // labelled node under the control nor lost one.
        final inner = find.descendant(
            of: chip,
            matching: find.byWidgetPredicate((Widget w) =>
                w is Semantics && w.properties.label != null));
        expect(inner, findsOneWidget,
            reason: '$chipKey: exactly ONE labelled node below the affordance '
                '(the `_ChipBox` token). Two would mean moving the cluster '
                'into the value flow added a node; none would mean it lost '
                'one');
        expect(tester.widget<Semantics>(inner).properties.label,
            isNot(hint),
            reason: '$chipKey: the inner node is the bare action word, never a '
                "second copy of the wrapper's hint");
      }

      // THE CENSUS: every hint appears in the published
      // label set exactly as many times as there are affordances
      // that publish it — no more (a duplicated node), no
      // fewer (a dropped one).
      final published = publishedLabels(tester);
      for (final String hint in hints.toSet()) {
        final int expected = hints.where((String h) => h == hint).length;
        expect(published.where((String l) => l == hint).length, expected,
            reason: '“$hint” is published by $expected affordance control(s) of '
                'this tree; a different count means the relocated cluster '
                'duplicated or dropped a semantics node');
      }
      // Non-vacuity: three DISTINCT hints were witnessed (add,
      // remove, rename), so the loop above is not one string
      // compared with itself.
      expect(hints.toSet().length, 3, reason: 'add, remove, rename: $hints');

      // The row's OWN accessible name is untouched: the container row is
      // still the single §5 header, with a chip cluster riding its
      // line.
      expect(
          tester
              .widget<Semantics>(find
                  .ancestor(
                      of: key('row-title:/tags'),
                      matching: find.byType(Semantics))
                  .first)
              .properties
              .header,
          isTrue,
          reason: '§5 keeps the header landmark on the container row while '
              'ui-6/D2 moves its chips');
      handle.dispose();
      expect(tester.takeException(), isNull);
    });

    // CHIP-07 (round ui-6b, reviewer finding UI6-04 + the USER RULING of
    // 2026-12-13) — THE CENTRED CLUSTER ROW IS THE NORM, SO IT IS
    // PINNED POSITIVELY.
    //
    // THE RULING, VERBATIM IN INTENT: a cluster-bearing row CENTRES its name
    // column on the 44 px affordance band, and title and value MAY therefore
    // differ vertically on such a row. Option (b) — keep the first line
    // `start` and delete `_aisetFirstLineCross` — was REJECTED. This
    // is the intended reading of the row, not a compromise between
    // two older pins, and the case is written to say so: it
    // asserts the centring as a POSITIVE law rather than as the absence of the
    // old band.
    //
    // THE LAW, DERIVED FROM THE RULING BEFORE MEASURING. With `C` the
    // cluster box, `T` the title and `K` the stored-key line:
    //
    //  * THE NAME COLUMN IS CENTRED ON THE BAND. The column is
    //    the box from `T.top` to `K.bottom` (`K` = `T` when the
    //    technical details are collapsed), and the band is the cluster's own
    //    44 px hit box, so the law is
    //    `|nameColumnCentre − C.center.dy| <= 1`. That is the
    //    property `start` would break, and it is the one the user
    //    chose: the row reads as ONE line of text with
    //    affordances on it, not as two fragments sharing a box.
    //  * THE ALLOWED CONSEQUENCE. For a cluster row the title and
    //    the value need NOT share a centre line. The bound is half the
    //    hit floor: the name column can be pushed off the value's line by
    //    at most the amount the band absorbs, so
    //    `|T.center.dy − V.center.dy| <= hit/2`. The exact figure is
    //    deliberately NOT pinned: at 6.5 px today it is the
    //    product of the two-line column's Ahem metrics — `flutter test` forces
    //    the Ahem test font, whose every glyph is a square whose size equals
    //    `fontSize` (`flutter_test`'s own binding doc, binding.dart:2776-2780)
    //    — and a magic pixel there would be a test-font artifact wearing the
    //    costume of a design decision.
    //  * THE CLUSTER-LESS HALF IS NOT DUPLICATED HERE. A row with no cluster
    //    keeps `ui01_breakpoint_test.dart`'s one-centre-line property (title,
    //    value and type within 1 px) — pinned THERE, for the rows that
    //    pin it, and this case only asserts the DISJOINTNESS
    //    the rule depends on (a cluster row is not a cluster-less row), because
    //    a law about "cluster-bearing rows" is vacuous if no such row exists.
    //    Re-stating ui01's geometry here would add no witness and would put
    //    the same property under two owners.
    testWidgets('CHIP-07 a cluster-bearing row CENTRES its name column on the '
        '44 px affordance band, and title/value may differ vertically — '
        'the user-ruled norm (UI6-04, option (a))', (tester) async {
      // The TWO-LINE name column is the shape UI6-04 was escalated
      // on: title + stored key, i.e. the technical details OPEN. Without
      // it the name column is one line and centring/top-aligning it are
      // indistinguishable for that row, so the ruling would go
      // unwitnessed exactly where it bites.
      await pumpEditor(tester);
      await showTechnicalDetails(tester);

      // DISJOINTNESS PRECONDITION. The rule is a conditional on the
      // cluster's presence, so both halves of the conditional must be
      // inhabited by real rows, and the cluster-bearing one must really have
      // the two-line column the ruling is about.
      const List<String> clusterRows = <String>[
        '/tags', // depth 1 array: add + a stored key = TWO lines
        '/tags/0',
        '/profiles',
        '/profiles/p1',
      ];
      expect(key('row-actions:/tags'), findsOneWidget,
          reason: 'fixture: /tags must carry a cluster, or the centring law '
              'below has no subject');
      expect(key('row-key:/tags'), findsOneWidget,
          reason: 'fixture: /tags must show the stored key too, i.e. the '
              'TWO-LINE name column the ruling is about');
      expect(key('row-actions:/api'), findsNothing,
          reason: 'fixture: /api has no cluster — it is the cluster-less half, '
              'owned by ui01_breakpoint_test, not by this case');

      var twoLineWitnessed = 0;
      for (final path in clusterRows) {
        final cluster = tester.getRect(key('row-actions:$path'));
        final title = tester.getRect(key('row-title:$path'));
        // THE BAND IS THE CLUSTER'S OWN 44 px hit box (§40 condition 3).
        expect(cluster.height, greaterThanOrEqualTo(kMinHit - 0.01),
            reason: '$path: the band the column is centred on must really be '
                'the hit floor, not a text line ($cluster)');

        // The name column's own extent: title top to the LAST
        // line the column paints.
        final bool twoLine = key('row-key:$path').evaluate().isNotEmpty;
        final double colTop = title.top;
        final double colBottom =
            twoLine ? tester.getRect(key('row-key:$path')).bottom : title.bottom;
        if (twoLine) twoLineWitnessed++;
        final double colCentre = (colTop + colBottom) / 2;

        // -- THE NORM: the column is centred on the band.
        expect((colCentre - cluster.center.dy).abs(), lessThanOrEqualTo(1.0),
            reason: '$path: a cluster-bearing row centres its name column on the '
                'affordance band (user ruling 2026-12-13). Name column '
                '[$colTop..$colBottom] centre ${colCentre.toStringAsFixed(2)} '
                'vs cluster $cluster centre ${cluster.center.dy.toStringAsFixed(2)}. '
                'A ~7 px deficit here means the row regressed to '
                'top alignment (reviewer M-E / the rejected option (b)): the '
                'name paints at the top of the band while the chips sit in '
                'its middle, which is the "tearing the element apart" reading '
                'the user was shown and did NOT choose.');

        // -- THE ALLOWED CONSEQUENCE: title and value need not share a
        //    line on such a row. Bounded by half the band, not pinned.
        if (key('row-value:$path').evaluate().isNotEmpty) {
          final value = tester.getRect(key('row-value:$path'));
          final double off = (title.center.dy - value.center.dy).abs();
          expect(off, lessThanOrEqualTo(kMinHit / 2 + 0.01),
              reason: '$path: on a cluster row the title/value vertical difference is '
                  'PERMITTED (that is what the ruling accepts) but it is not '
                  'unbounded — it may not exceed half the '
                  'affordance band. Measured ${off.toStringAsFixed(2)} px against '
                  'a ${kMinHit / 2} px ceiling (title $title, value $value, '
                  'cluster $cluster).');
        }
      }
      expect(twoLineWitnessed, greaterThan(0),
          reason: 'non-vacuity: at least one cluster row must carry the '
              'TWO-LINE name column, or the centring law above is measured on '
              'single-line columns where `start` and `center` are much '
              'harder to tell apart');

      // The cluster-less half, as a BOUNDARY rather than a
      // duplicated pin: this row must not be swept into the
      // cluster rule by a future refactor that centres everything. Its
      // one-centre-line property belongs to ui01_breakpoint_test.
      // Measured 1.0 EXACTLY (a 16 px title box against a 14 px
      // value box on one line), so the tolerance is
      // not slack in the law — it keeps a knife-edge
      // float from failing the suite for nothing.
      final apiTitle = tester.getRect(key('row-title:/api'));
      final apiValue = tester.getRect(key('row-value:/api'));
      expect((apiTitle.center.dy - apiValue.center.dy).abs(),
          lessThanOrEqualTo(1.0 + 0.01),
          reason: 'the cluster-less /api is NOT centred on a band it does not '
              'have: it keeps the first-line-top reading, which is '
              'what leaves ui01\'s one-centre-line property intact '
              '(title $apiTitle, value $apiValue). This line is the boundary of '
              'the ruling, not a second copy of ui01.');
      expect(tester.takeException(), isNull);
    });
    // CHIP-08 (round ui-6b, reviewer finding UI6-03) — THE TOKEN-INSET
    // LAW IS MEASURED TO THE PART'S OUTER PAINTED BOX.
    //
    // THE DEFECT. `contentParts` used to return
    // `getRect(key('<part>:<path>'))` for every part. For a METADATA
    // part that key sits on the `Semantics(container:)` around the
    // `Text` — INSIDE the group's `chipPadding`, INSIDE its pill. So
    // the "gap" the law compared against `spacing.chipGap` was
    // actually `chipGap + chipPadding − baseline`: measured
    // 11.00 px against the 6.00 px token. The law
    // silently witnessed only the indicator-less subset of rows, and on
    // a row that DID carry an indicator it would have called a
    // correct 6 px layout an 11 px violation.
    //
    // BROADER THAN THE REPORTED CASE. The reviewer reached
    // this through `chip-pending`. The same reference error
    // applies to `row-type`, which with the technical details
    // OPEN is the RIGHTMOST part of every cluster row —
    // so the 11.00 px reading is reachable with nothing staged at all.
    // Measured on `/tags`, `/tags/0`,
    // `/profiles`, `/profiles/p1`: all 11.00.
    //
    // WHY NO PREVIOUS CASE CAUGHT IT, AND WHY THIS ONE
    // DOES. In the collapsed, nothing-staged state the only part on the
    // run is `row-value`, whose keyed box IS its painted edge, so
    // CHIP-01/CHIP-04 read 6.00 under either reference and
    // cannot distinguish them. Verified across the whole CHIP-04
    // grid plus 180/200 px (21 cells): inner and outer
    // agree on every row in every state those cases test — which is
    // also why correcting the helper breaks none of
    // them. A witness therefore has to put an INDICATOR on the run,
    // and must additionally SHOW the two references differ on that row,
    // or it passes vacuously wherever they coincide.
    testWidgets('CHIP-08 with a cluster AND a staged indicator, the inset law '
        'holds against the part OUTER painted box — the keyed inner '
        'text box is not the reference (UI6-03)', (tester) async {
      await pumpEditor(tester);

      // Stage a remove on /tags/0. `_submitRemove`
      // stages a `remove` operation directly (no form, no dialog), so
      // the row gains `chip-pending` while KEEPING its own
      // cluster — the coexistence the reviewer measured 11 px in,
      // reached through the production affordance rather than by
      // editing a fixture.
      const path = '/tags/0';
      const String indicator = 'chip-pending';
      final Rect before = tester.getRect(key('row-actions:$path'));
      await tester.tap(key('row-action-remove:$path'), warnIfMissed: false);
      await tester.pump();

      // Preconditions: the row carries BOTH a cluster and the
      // indicator, i.e. this really is the shape the finding is about.
      expect(key('$indicator:$path'), findsOneWidget,
          reason: 'fixture: staging a remove must mark the row pending, or '
              'this case measures a row with no indicator and witnesses '
              'nothing about the indicator reference');
      final Rect cluster = tester.getRect(key('row-actions:$path'));
      expect(cluster, isNot(before),
          reason: 'precondition: adding the pill changed the row flow '
              '(cluster $before -> $cluster); unchanged, the indicator would '
              'not be a part on the cluster run at all');

      // THE TWO REFERENCES, taken explicitly so the case states
      // which box each one is.
      final Rect inner = innerPartBox(tester, indicator, path);
      final Rect outer = tester.getRect(pillBox(indicator, path).first);

      // THE NON-VACUITY OF THE WHOLE CASE: the two references
      // must really differ on this row, or asserting the law against
      // `outer` is indistinguishable from the old code.
      expect(outer.right - inner.right, greaterThan(1.0),
          reason: 'precondition: the pill must extend right of its keyed '
              'text by more than rounding, or inner and outer are the same '
              'box and this case cannot tell the two references apart '
              '(inner $inner, outer $outer)');

      // THE LAW, against the outer box: the flow charges exactly one
      // `spacing.chipGap` between adjacent parts on a run, so the
      // cluster's left edge sits one gap from the OUTER edge of the
      // part it follows.
      final double outerGap = cluster.left - outer.right;
      expect(outerGap, closeTo(gap, 0.01),
          reason: '$path: the content-to-cluster inset must be exactly '
              'one `spacing.chipGap` ($gap) measured to the indicator '
              'group OUTER painted box. Measured '
              '${outerGap.toStringAsFixed(2)} px (cluster $cluster, outer '
              '$outer). Reaching 11.00 here means the reference slipped '
              'back to the keyed inner `Text`, which sits inside the '
              'pill chipPadding — reviewer UI6-03.');

      // AND THE OLD REFERENCE MUST NOT SATISFY THE LAW.
      // Asserted as a measured fact of this shape rather than left as a
      // comment: if the two boxes ever converge, this line says so
      // instead of the case becoming a silent non-witness.
      final double innerGap = cluster.left - inner.right;
      expect(innerGap, isNot(closeTo(gap, 0.01)),
          reason: '$path: the keyed inner text box is NOT a legal reference '
              'for this law — it measures '
              '${innerGap.toStringAsFixed(2)} px against a $gap token. If '
              'this line ever fails, the two boxes have converged and this '
              'case has stopped witnessing UI6-03 (report that rather than '
              'deleting the line).');

      // THE SHARED HELPER IS THE LOAD-BEARING PART: every
      // other ALIGN-04 case routes through it, so a regression here is
      // what would re-introduce the wrong law suite-wide.
      final rel = clusterRelation(tester, path, cluster, gap);
      expect(rel.inline, isTrue,
          reason: '$path: an indicator pill plus a cluster must not by itself '
              'force the cluster off the line in the capped wide form '
              '(cluster $cluster, reference ${rel.reference})');
      expect(rel.delta, closeTo(gap, 0.01),
          reason: '$path: `contentParts`/`clusterRelation` must measure the '
              'same outer edge the explicit assertion above '
              'did (delta ${rel.delta.toStringAsFixed(2)} px against '
              '$gap, outer right ${outer.right}). THIS is the line the '
              'inner-`Text` reference breaks.');
      expect(tester.takeException(), isNull);
    });

  });

}
