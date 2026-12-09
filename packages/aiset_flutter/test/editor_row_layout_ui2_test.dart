// ui-2-layout: the three row-grid defects of
// `local_aiset_bug_report1.md` AISET-2 and
// `local_aiset_bug_report2.md` AISET-10 + AISET-11, pinned on PAINTED
// GEOMETRY (`getRect`), not on widget existence.
//
//  * UI2-AI   (report1/AISET-2) the shared name column is CONTENT-SIZED:
//    `min(260, widest visible name)`. A short title no longer opens the
//    measured ~180-210 px of dead space, AND the 260 cap still binds for
//    a tree that needs it — so A-I is the report's formula, not a smaller
//    constant.
//  * UI2-AII  (report2/AISET-10) ONE value column across depths: the value
//    x is identical for a depth-1, depth-2 and depth-3 sibling while the
//    NAME still carries its depth indent.
//  * UI2-AIII/AIV the compact `Wrap` flow shape survives for genuinely
//    narrow rows, and the wide/compact gate reads the SAME
//    content-sized column the rows align to (a tree with wider names gives
//    up the two-column shape EARLIER, on the same surface).
//  * UI2-B    (report2/AISET-11) at a 390 px surface the row text, the
//    section header ROWS and the separators start at the tree's CONTENT inset
//    instead of the physical form edge, while the row box and the
//    reveal-highlight fill keep the full-bleed geometry the report requires
//    to be preserved. (`proposal_ui_update1.md` §5 retired the
//    separate heading widget: the section header is the
//    container's own row, so its inset is that row's inset.)
//
// THE SHAPE DISCRIMINATOR used throughout is observable rather than
// arithmetic: a rendering is COLUMNAR exactly when every row's value shares
// ONE x (that is what the shared column means), and FLOW
// exactly when the values sit at as many x-es as there are title widths. No
// test here can therefore pass because a constant was copied
// from the implementation.
//
// THE FIXTURE is its own descriptor, not `render_fixtures`: the defects need
// a SHORT title and a long one at SEVERAL DEPTHS inside one tree, so that the
// retired fixed column and the retired per-depth value x are both visible to
// an assertion. [kDescriptorWith] parameterizes the widest name, which is
// what A-I and A-IV are measured against.
import 'package:aiset_core/aiset_core.dart';
import 'package:aiset_flutter/aiset_flutter.dart';
import 'package:aiset_flutter/src/widgets/theme_resolve.dart' show AisetPaint;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// A tree with rows at depth 1, 2 and 3, one very short title (`Id`),
/// and a name column the caller picks: [longTitle] is the widest descriptor
/// title, or `null` for a tree of short names only.
String kDescriptorWith(String? longTitle) => '''
{
  descriptor_version: "1.0",
  project: "ui2-layout",
  config_version: "1",
  root: {
    type: "object",
    children: {
      ui: {
        type: "object",
        title: "Interface",
        children: {
          volume: { type: "int", default: 5, title: "Volume" },
          deep: {
            type: "object",
            title: "Sub",
            children: {
              id: { type: "string", title: "Id" },
              ${longTitle == null ? '' : 'wide: { type: "string", title: "$longTitle" },'}
            },
          },
        },
      },
      mode: { type: "string", title: "Mode" },
    },
  }
}
''';

/// The document of [kDescriptorWith]. It stores EVERY declared key:
/// a declared-but-absent row renders only in the `showAbsent`
/// view, so a document that left the long title out would silently
/// drop the very row the column is measured from.
String kDocumentWith(String? longTitle) => longTitle == null
    ? '''
{
  ui: { volume: 0, deep: { id: "x" } },
  mode: "eco",
}
'''
    : '''
{
  ui: { volume: 0, deep: { id: "x", wide: "y" } },
  mode: "eco",
}
''';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// The retired mechanism, as a number, so every assertion can name what the
  /// defect measured and prove itself non-vacuous.
  const double kRetiredNameColumn = 260;

  /// The inter-column gap (`_kAisetValueColumnGap`), mirrored the way
  /// `editor_row_alignment_test.dart` mirrors a private layout constant: a
  /// drift between this number and the implementation fails loudly here.
  const double kValueColumnGap = 12;

  /// The width at or below which the tree takes its compact content inset
  /// (`_kAisetCompactFormWidth`).
  const double kCompactFormWidth = 480;

  /// The fixture's rows, one per depth: 1 (`/mode`, `/ui`), 2
  /// (`/ui/volume`, `/ui/deep`), 3 (`/ui/deep/id`).
  const List<String> kRowsByDepth = [
    '/mode',
    '/ui',
    '/ui/volume',
    '/ui/deep',
    '/ui/deep/id',
  ];

  final spacing = AisetTheme.fallback.spacing;
  final density = AisetTheme.fallback.density;

  Finder key(String name) =>
      find.byKey(ValueKey<String>(name), skipOffstage: false);

  Rect rect(WidgetTester tester, Object nameOrFinder,
          [String? first]) =>
      tester.getRect(nameOrFinder is Finder
          ? (first == null ? nameOrFinder : nameOrFinder.first)
          : (first == null
              ? key(nameOrFinder as String)
              : key(nameOrFinder as String).first));

  /// [name]'s left edge relative to the FORM's left edge, so a centered or
  /// capped surface shifts no measurement.
  double leftInForm(WidgetTester tester, String name) =>
      rect(tester, name).left - rect(tester, 'aiset-editor-tree').left;

  /// The distinct value x-es of [rows], rounded: 1 means the rows share
  /// ONE value column (the two-column shape), N means each value follows its
  /// own title (the compact flow shape).
  int distinctValueXs(WidgetTester tester, List<String> rows) => {
        for (final path in rows) leftInForm(tester, 'row-value:$path').round(),
      }.length;

  /// The tree's content inset at [formWidth] (`_AisetRowGrid.insetFor`),
  /// restated from the theme tokens so each assertion is arithmetic a reader
  /// can check rather than a number copied out of a run.
  double insetFor(double formWidth) => formWidth <= kCompactFormWidth
      ? (density.rowHorizontal > spacing.gutter
          ? density.rowHorizontal
          : spacing.gutter)
      : density.rowHorizontal;

  /// The single-line width [text] has at [style] under the ambient text
  /// scale: an INDEPENDENT re-derivation of the metric the shared column is
  /// measured from (the same `TextPainter.layout()` shape `Text` uses to lay
  /// out that very line), so mutating the column arithmetic cannot move
  /// this number along with it.
  double paintWidth(WidgetTester tester, String text, TextStyle style) {
    final element = tester.element(key('aiset-editor-tree'));
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: Directionality.of(element),
      textScaler: MediaQuery.textScalerOf(element),
      maxLines: 1,
    )..layout();
    final width = painter.width;
    painter.dispose();
    return width;
  }

  /// The resolved title of a row, read off the PAINTED text.
  String titleOf(WidgetTester tester, String path) =>
      tester.widget<Text>(key('row-title:$path')).data!;

  /// The widest name the tree paints: every visible row's title at the
  /// `title` shape, the root row included (its name is the chrome
  /// "configuration" label and it is painted inside the same column).
  double widestPaintedName(WidgetTester tester, List<String> paths) {
    final paint = AisetPaint.of(tester.element(key('aiset-editor-tree')));
    var widest = 0.0;
    for (final path in <String>['', ...paths]) {
      final w =
          paintWidth(tester, titleOf(tester, path), paint.typography.title);
      if (w > widest) widest = w;
    }
    return widest;
  }

  /// The column the rows align to, re-derived from the painted names:
  /// `min(260, widest visible name)` — the report's own formula.
  double paintedColumn(WidgetTester tester, List<String> paths) {
    final widest = widestPaintedName(tester, paths);
    return widest > kRetiredNameColumn ? kRetiredNameColumn : widest;
  }

  Future<AisetEditorController> openController(String? longTitle) async {
    final result = await AisetBootstrap(
      source: AisetBootstrapSourceMemory(
          AisetMemoryStorage(initialText: kDocumentWith(longTitle))),
      documentId: 'cfg',
      principal: Principal.demo(),
      descriptorSource: kDescriptorWith(longTitle),
    ).run();
    final session = result.session;
    if (session == null) {
      throw StateError('bootstrap failed: ${result.outcome.label}');
    }
    return AisetEditorController.fromBootstrap(session);
  }

  /// A surface tall enough that the whole tree lays out on it: nothing
  /// offstage, no scroll offset that could move a rect.
  Future<void> pumpEditor(WidgetTester tester,
      {required double width, double height = 4000, String? longTitle}) async {
    tester.view.physicalSize = Size(width, height);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final controller = await openController(longTitle);
    await tester.pumpWidget(AisetEditor(controller: controller));
    await tester.pump();
    expect(tester.takeException(), isNull,
        reason: 'the fixture lays out at ${width.toInt()} px');
  }

  /// Whether [path]'s value sits at the columnar x for the shared
  /// column [shared]: `inset + toggleSlot + shared + gap`.
  /// [shared] is re-derived from the PAINTED names by
  /// [paintedColumn], so this predicate is a claim about the
  /// rendered geometry, not a copy of a private constant.
  bool isColumnarRow(WidgetTester tester, String path,
      {required double shared, required double inset}) {
    final expected = inset + spacing.toggleSlot + shared + kValueColumnGap;
    return (leftInForm(tester, 'row-value:$path') - expected).abs() < 0.5;
  }

  /// [pumpEditor] at [width], then the number of distinct value x-es of the
  /// fixture's rows: 1 is the two-column shape, >1 the compact flow shape.
  Future<int> distinctValueXsAfter(WidgetTester tester, double width,
      {required String? longTitle}) async {
    await pumpEditor(tester, width: width, longTitle: longTitle);
    return distinctValueXs(tester, kRowsByDepth);
  }

  // -- UI2-AI + UI2-AII: one content-sized value column ---------------------

  group('UI2-AI/AII: one content-sized value column at every depth', () {
    testWidgets('the value column starts at ONE x for rows at depth 1, 2 and 3 '
        'while the NAME still carries its depth indent (report2/AISET-10: '
        'the x moved by ~22 px per level)', (tester) async {
      await pumpEditor(tester, width: 1600);

      // Precondition: the capped, centered wide form, so every row really is
      // in the two-column shape, and the deepest row is on screen.
      expect(rect(tester, 'aiset-editor-tree').width, closeTo(840, 0.01));
      expect(key('row-value:/ui/deep/id'), findsOneWidget);
      expect(distinctValueXs(tester, kRowsByDepth), 1,
          reason: 'ONE value x across siblings AND across depths');

      // A-II, stated the other way round: the depth indent did NOT
      // disappear, it simply stopped moving the VALUE column.
      expect(leftInForm(tester, 'row-title:/ui') -
              leftInForm(tester, 'row-title:/mode'),
          closeTo(0, 0.01),
          reason: 'depth-1 siblings share one name edge');
      expect(leftInForm(tester, 'row-title:/ui/volume') -
              leftInForm(tester, 'row-title:/ui'),
          closeTo(spacing.indent, 0.01),
          reason: 'one depth step still moves the NAME by one `indent` token');
      expect(leftInForm(tester, 'row-title:/ui/deep/id') -
              leftInForm(tester, 'row-title:/ui'),
          closeTo(spacing.indent * 2, 0.01),
          reason: 'and the depth-3 name sits two steps deeper');

      // Non-vacuity against the retired shape, as a number: a depth-1 row's
      // value used to sit at `inset + indent*1 + toggleSlot + 260 + gap`, and
      // its depth-3 child `indent*2` further right. The measured x is neither.
      final valueX = leftInForm(tester, 'row-value:/mode');
      final retiredDepth1 = insetFor(840) +
          spacing.indent +
          spacing.toggleSlot +
          kRetiredNameColumn +
          kValueColumnGap;
      expect((valueX - retiredDepth1).abs(), greaterThan(20),
          reason: 'the measured value x ($valueX) is NOT the retired '
              'fixed-column x of a depth-1 row ($retiredDepth1)');
      expect(valueX, lessThan(retiredDepth1 + spacing.indent * 2),
          reason: 'and the deep row no longer pays `indent * depth` for its '
              'value ($retiredDepth1 + ${spacing.indent * 2})');
    });

    testWidgets('the shared column IS `min(260, widest painted name)` in BOTH '
        'directions — it tracks content, it is not a smaller constant '
        '(report1/AISET-2)', (tester) async {
      // Three states of the formula, separated by where the
      // widest name falls against the 260 cap (the test font lays a
      // `title` glyph out at 16 px, so the widths below are
      // 13 / 15 / 18 glyphs against the root label's 13):
      //  * null            → widest is the chrome root label (208 px);
      //  * 'Playback device' → 240 px, still BELOW the cap;
      //  * 'Subtitle languages' → 288 px, OVER the cap, so the column clamps
      //    to 260 and the title soft-wraps: the row pays in height, never in
      //    width.
      for (final longTitle in <String?>[
        null,
        'Playback device',
        'Subtitle languages',
      ]) {
        await pumpEditor(tester, width: 1600, longTitle: longTitle);
        final paths = <String>[
          ...kRowsByDepth,
          if (longTitle != null) '/ui/deep/wide',
        ];
        final widest = widestPaintedName(tester, paths);
        final valueX = leftInForm(tester, 'row-value:/ui/deep/id');
        final column =
            valueX - insetFor(840) - spacing.toggleSlot - kValueColumnGap;

        expect(column, lessThanOrEqualTo(kRetiredNameColumn + 0.01),
            reason: 'the cap never binds looser than the retired column '
                '("$longTitle")');
        expect(column, closeTo(widest < kRetiredNameColumn ? widest : kRetiredNameColumn, 1.0),
            reason: 'the shared column IS `min(260, widest painted name)` = '
                'min(260, $widest) for "$longTitle"');
        if (widest >= kRetiredNameColumn) {
          expect(column, closeTo(kRetiredNameColumn, 0.01),
              reason: 'a name wider than the cap takes the cap, so A-I is the '
                  'report\'s formula and not a narrower constant '
                  '("$longTitle")');
        } else {
          expect(column, lessThan(kRetiredNameColumn),
              reason: 'non-vacuity: this tree needs LESS than the retired '
                  'fixed column, so a re-hardcoded 260 fails here '
                  '("$longTitle")');
        }
      }
    });

    testWidgets('a short title pays no dead gutter: the gap between a '
        'short name and its value is the column slack, not the '
        'retired 180-210 px of empty space (report1/AISET-2)', (tester) async {
      await pumpEditor(tester, width: 1600);

      final paint = AisetPaint.of(tester.element(key('aiset-editor-tree')));
      final widest = widestPaintedName(tester, kRowsByDepth);
      expect(widest, lessThan(kRetiredNameColumn),
          reason: 'precondition: this fixture needs less than the retired '
              'fixed column ($widest px)');

      // A SHORT one-word title at the SHALLOWEST level: exactly the
      // row the report names ("a row with a short title, e.g. `Density`
      // (Interface section) or any one-word title"), measured before
      // its value can be rescued by a deep row's narrow cell.
      const path = '/mode';
      final title = rect(tester, 'row-title:$path');
      final value = rect(tester, 'row-value:$path');
      final gap = value.left - title.right;
      final nameWidth =
          paintWidth(tester, titleOf(tester, path), paint.typography.title);
      final slot = spacing.indent * 1; // `/mode` is depth 1

      // The retired shape: the value began `260 - nameWidth + gap` past
      // the name, at EVERY depth, because the row block carried the
      // indent and the cell was the constant.
      final retiredGap = kRetiredNameColumn - nameWidth + kValueColumnGap;
      expect(gap, lessThan(retiredGap - 40),
          reason: 'the short title `${titleOf(tester, path)}` opens $gap px '
              'to its value where the fixed column opened $retiredGap px: '
              'the dead space is gone');
      // And the gap IS the slack of the ONE content-sized column, less
      // this row's own depth slot (A-II): predicted from the PAINTED
      // names, so a re-frozen or re-tuned constant misses it.
      expect(gap, closeTo(widest - slot - nameWidth + kValueColumnGap, 1.0),
          reason: 'value x = inset + toggleSlot + (shared - slot) + gap');
      // The alignment the column exists for, restated without
      // any constant: the shallow row and the deepest row share one edge.
      expect(value.left,
          closeTo(rect(tester, 'row-value:/ui/deep/id').left, 0.01));
    });
  });

  // -- UI2-AIII / A-IV: the compact flow shape and its gate ------------------

  group('UI2-AIII/AIV: the compact flow shape, and a gate that reads the column',
      () {
    testWidgets('at 390 px the value flows after its own title instead of '
        'aligning to a column the surface cannot host, and nothing escapes '
        'the form (A-III)', (tester) async {
      await pumpEditor(tester, width: 390, longTitle: 'Subtitle languages');

      final tree = rect(tester, 'aiset-editor-tree');
      expect(tree.width, closeTo(390, 0.01));

      final idTitle = rect(tester, 'row-title:/ui/deep/id');
      final idValue = rect(tester, 'row-value:/ui/deep/id');
      final wideTitle = rect(tester, 'row-title:/ui/deep/wide');
      final wideValue = rect(tester, 'row-value:/ui/deep/wide');

      // The flow shape's rule: a part either follows its title on the line or
      // takes a run of its own WHOLE (no control is squeezed).
      for (final (title, value) in [
        (idTitle, idValue),
        (wideTitle, wideValue),
      ]) {
        expect(value.left >= title.right || value.top >= title.bottom, isTrue,
            reason: 'a part that does not fit moves down instead of being '
                'shrunk');
      }
      // Non-vacuity: in the two-column shape BOTH values would sit at ONE
      // shared x whatever their titles.
      expect(distinctValueXs(tester, kRowsByDepth), greaterThan(1),
          reason: 'the compact form does NOT force an aligned column '
              'the surface cannot host');
      expect(idValue.right, lessThanOrEqualTo(tree.right + 0.01));
      expect(wideValue.right, lessThanOrEqualTo(tree.right + 0.01));
      expect(tester.takeException(), isNull,
          reason: 'stacking at 390 px overflows nothing');
    });

    testWidgets('the wide/compact gate reads the SAME content-sized column the '
        'rows align to (A-IV): two trees on ONE surface, and the '
        'wider-named one gives up the two-column shape first',
        (tester) async {
      // The gate the row applies is `flow >= cell + gap + valueFloor`
      // with `flow = form - 2*inset - indent*depth - toggleSlot` and
      // `cell = shared - indent*depth`. The depth term
      // CANCELS, leaving `shared <= form - 2*inset - toggleSlot - gap -
      // valueFloor`: the width at which a tree switches shape is a function of
      // its CONTENT-SIZED column, which is exactly what A-IV asks for
      // ("a threshold that no longer matches the column it gates is a new
      // defect"). 520 px is the discriminating surface: 226 px of column
      // budget, so the narrow-named tree (column 208 px) stays columnar while
      // the tree that needs the full 260 px cap does not. A gate frozen at the
      // retired `2 * 260 + ...` arithmetic would answer FLOW for BOTH trees.
      //
      // The discriminating PAIR is two trees that are BOTH
      // content-sized and NEITHER clamped (208 px vs 240 px): the
      // 520 px surface leaves 226 px of column budget, so the
      // gate must answer COLUMNAR for one and FLOW for the
      // other. A threshold frozen at any constant — the retired
      // 260 included — gives one answer to both trees and fails here.
      expect(await distinctValueXsAfter(tester, 520, longTitle: null), 1,
          reason: 'the 208 px column keeps its value column at 520 px');
      expect(await distinctValueXsAfter(tester, 520, longTitle: 'Playback device'),
          greaterThan(1),
          reason: 'a 240 px column does NOT fit the same 520 px surface, '
              'so the gate followed the measured column, not a constant');

      // Both trees agree where the arithmetic says they must, so the pair
      // above is a GATE result and not an accident of one fixture: 700 px
      // leaves 406 px of budget (both columnar), 470 px leaves 160 px
      // (both flow).
      for (final (width, columnar) in <(double, bool)>[
        (700, true),
        (470, false),
      ]) {
        for (final longTitle in <String?>[null, 'Playback device']) {
          final distinct =
              await distinctValueXsAfter(tester, width, longTitle: longTitle);
          expect(distinct == 1, columnar,
              reason: 'at ${width.toInt()} px a ${longTitle == null ? "narrow" : "wide"}'
                  '-named tree is ${columnar ? "columnar" : "flow"} as the '
                  'budget says (distinct value x-es: $distinct)');
        }
      }
    });

    testWidgets('one rendering, one shape: EVERY row of the tree is columnar '
        'or NO row is, at any depth (A-II and A-IV together: because the '
        'cell absorbs the depth slot, the gate cannot split one section into '
        'a columnar row and a stacked one)', (tester) async {
      // 640 px is the width the RETIRED fixed threshold split
      /// (its `2 * 260 + gap` arithmetic is depth-DEPENDENT because the
      // cell was not): the deep row stacks while its
      // shallow siblings stay columnar. The content-sized gate has
      // no depth term to cancel it, so it stays uniform here.
      for (final width in <double>[840, 640, 520, 390]) {
        await pumpEditor(tester,
            width: width,
            longTitle: 'Playback device');
        final shared = paintedColumn(tester, [
          ...kRowsByDepth,
          '/ui/deep/wide',
        ]);
        final columnar = <String, bool>{
          for (final path in kRowsByDepth)
            path: isColumnarRow(tester, path,
                shared: shared, inset: insetFor(width)),
        };
        expect(columnar.values.toSet().length, 1,
            reason: 'at ${width.toInt()} px the shape is one decision for '
                'the whole rendering: $columnar');
      }
    });
  });

  // -- UI2-B: the content inset and the inset separator ----------------------

  group('UI2-B: the tree content column and the inset rule', () {
    testWidgets('at 390 px the row text, the section header rows and the separators '
        'start at the content inset, not at the physical form edge '
        '(report2/AISET-11: text at 8 px, a depth-0 heading at 0 px, rules '
        'edge-to-edge)', (tester) async {
      await pumpEditor(tester, width: 390);

      final tree = rect(tester, 'aiset-editor-tree');
      expect(tree.left, closeTo(0, 0.01),
          reason: 'precondition: the form IS the viewport width at 390 px, '
              'so an inset of 0 would be a full-bleed tree');
      final inset = insetFor(390);
      expect(inset, greaterThan(density.rowHorizontal),
          reason: 'precondition: the compact inset is WIDER than the density '
              'token the tree used to own — that difference is what the '
              'assertions below discriminate');

      // A depth-0 row's content: the toggle slot is the first
      // thing in it, so the row's content edge is exactly the content inset.
      expect(leftInForm(tester, 'row-toggle:'), closeTo(inset, 0.01),
          reason: 'the depth-0 row content starts at the content inset '
              '($inset px), like the host\'s cards');
      expect(leftInForm(tester, 'row-title:'),
          closeTo(inset + spacing.toggleSlot, 0.01),
          reason: 'its title is one leading slot further in');
      // `proposal_ui_update1.md` §5: the section header IS the
      // container's own row, so AISET-11's "a depth-0 heading starts at
      // the content inset, not at the form edge" reads on that
      // ROW: its leading toggle slot — the first thing in the row's
      // content — is inset by the content column plus the row's own
      // depth, and strictly inside the physical form edge (the
      // measured defect was 0).
      expect(leftInForm(tester, 'row-toggle:/ui'), greaterThan(0),
          reason: 'the header row does not start at the form edge');
      expect(leftInForm(tester, 'row-toggle:/ui'),
          closeTo(inset + spacing.indent, 0.01),
          reason: 'its content column is the tree inset plus the '
              'depth-1 indent (§5 moved the heading onto the row, so the row '
              'inset is the heading inset)');
      expect(leftInForm(tester, 'row-title:/ui'),
          closeTo(inset + spacing.indent + spacing.toggleSlot, 0.01),
          reason: 'and the header LINE is one leading slot further in, exactly '
              'like every other row of the tree');

      // A deep row's text is inset by its depth slot ON TOP of the content
      // column: ALIGN-01's indent survives.
      expect(leftInForm(tester, 'row-title:/ui/deep/id'),
          closeTo(inset + spacing.indent * 3 + spacing.toggleSlot, 0.01),
          reason: 'the depth indent belongs to the NAME');

      // THE SEPARATOR: inset to the content column at BOTH edges, at every
      // depth.
      for (final path in <String>['', '/ui', '/ui/deep/id']) {
        final rule = rect(tester, 'row-separator:$path');
        // The PAINTED hairline, not just the keyed box:
        // a rule that keeps its inset box and overflows its
        // colour into the padding (an `OverflowBox`-style
        // regression) still reads as full-bleed here.
        final painted = rect(
            tester,
            find.descendant(
                of: key('row-separator:$path'),
                matching: find.byType(ColoredBox)));
        expect(rule.left - tree.left, closeTo(inset, 0.01),
            reason: 'the rule of $path starts at the content column, not at '
                'the viewport edge');
        expect(tree.right - rule.right, closeTo(inset, 0.01),
            reason: 'and ends there: a separator must not span the physical '
                'width ($path)');
        expect(painted.left - tree.left, closeTo(inset, 0.01),
            reason: 'the PAINTED ink of $path is inset too');
        expect(tree.right - painted.right, closeTo(inset, 0.01),
            reason: 'and stops at the content column on the right ($path)');
        expect(rule.height,
            closeTo(AisetTheme.fallback.radii.borderWidth, 0.01),
            reason: '$path keeps the hairline it always painted');
      }
      final ruleLefts = {
        for (final path in <String>['', '/ui', '/ui/deep/id'])
          rect(tester, 'row-separator:$path').left,
      };
      expect(ruleLefts.length, 1,
          reason: 'every rule draws on one x whatever the depth: $ruleLefts');
    });

    testWidgets('the row box and the reveal highlight keep their geometry: the '
        'highlight box is still the row\'s full width at every depth '
        '(report2/AISET-11: "keep the reveal highlight and row decoration '
        'geometry intact")', (tester) async {
      await pumpEditor(tester, width: 390, height: 900);

      // Put the highlight on the deepest row through the search affordance,
      // the same path `theme_resolver_test` uses to make the flash real.
      await tester.enterText(key('search-field'), 'id');
      await tester.pump();
      expect(key('search-row-tap:/ui/deep/id'), findsOneWidget,
          reason: 'precondition: the query answers with the target row');
      await tester.tap(key('search-row-tap:/ui/deep/id'), warnIfMissed: false);
      await tester.pump();

      final row = tester.widget<Container>(find
          .ancestor(
              of: key('row-title:/ui/deep/id'), matching: find.byType(Container))
          .first);
      expect((row.decoration as BoxDecoration).color,
          AisetTheme.defaultLight.colors.revealHighlight,
          reason: 'a found reveal still paints the extension highlight on the '
              'row box');
      // And the box it PAINTS — the decorated row block itself,
      // not the row widget's outer box — is full form
      // width at every depth: NOT the narrower content
      // column. Reading the DECORATION's box is the whole point: a
      // change that keeps the row widget full width and
      // slides only the highlighted box inside the
      // inset would leave the flash visibly narrower than the row, and an
      // assertion on `node-row:` alone cannot see it.
      final tree = rect(tester, 'aiset-editor-tree');
      Rect highlightedBox(String path) => tester
          .getRect(find
              .ancestor(
                  of: key('row-title:$path'), matching: find.byType(Container))
              .first)
          .shift(Offset.zero);
      final rowBox = highlightedBox('/ui/deep/id');
      expect(rowBox.left, closeTo(tree.left, 0.01),
          reason: 'the highlight box still spans the row full-bleed');
      expect(rowBox.width, closeTo(tree.width, 0.01));
      expect(highlightedBox('/mode').width, closeTo(tree.width, 0.01),
          reason: 'at a depth-1 row too');
      expect(rect(tester, 'node-row:').width, closeTo(tree.width, 0.01),
          reason: 'and the row widget box itself, at depth 0');
      // The rule is strictly INSIDE that box: the two are genuinely different
      // surfaces now, which is the whole of AISET-11.
      final rule = rect(tester, 'row-separator:/ui/deep/id');
      expect(rule.left, greaterThan(rowBox.left),
          reason: 'non-vacuity: the inset rule is not painted on the '
              'full-bleed box it used to be');
      expect(rule.right, lessThan(rowBox.right));
    });

    testWidgets('the wide form keeps the density token as its inset and draws '
        'its rules inside it: a host restyles the tree with one token at every '
        'width class', (tester) async {
      await pumpEditor(tester, width: 1600);

      final tree = rect(tester, 'aiset-editor-tree');
      expect(tree.width, closeTo(840, 0.01),
          reason: 'precondition: the capped wide form');
      expect(leftInForm(tester, 'row-toggle:'),
          closeTo(density.rowHorizontal, 0.01),
          reason: 'above the compact breakpoint the row keeps its '
              '`density.rowHorizontal` token: one knob, no breakpoint surprise');
      // `proposal_ui_update1.md` §5: the section header is the container's
      // OWN row, so the wide form's heading inset is that row's
      // content edge: the density token plus the row's depth
      // indent. The knob stays one — `density.rowHorizontal`.
      expect(leftInForm(tester, 'row-toggle:/ui'),
          closeTo(density.rowHorizontal + spacing.indent, 0.01),
          reason: 'the header row keeps the token inset plus its own '
              'depth slot — no second heading inset to drift');
      final rule = rect(tester, 'row-separator:/ui');
      expect(rule.left - tree.left, closeTo(density.rowHorizontal, 0.01));
      expect(tree.right - rule.right, closeTo(density.rowHorizontal, 0.01));
      expect(insetFor(840), lessThan(insetFor(390)),
          reason: 'non-vacuity: the two width classes really differ, so the '
              'compact assertions above cannot pass by coincidence');
    });
  });
}
