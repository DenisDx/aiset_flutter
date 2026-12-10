import 'package:aiset_core/aiset_core.dart';
import 'package:aiset_flutter/aiset_flutter.dart';
import 'package:aiset_flutter/src/widgets/theme_resolve.dart' show AisetPaint;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_utils/render_fixtures.dart';

// `proposal_1.md` VISUAL row 2's verification rule (lines 123-125):
//
//   "Use the host's existing theme, typography and accessibility
//    semantics rather than a new palette or icon-only controls.
//    Verify the proposed layouts in light/dark and at increased
//    text scale; changing density or opening details must not reset
//    the draft or focus."
//
// Every part row 2 adds resolves through the SAME seam the rest of
// the editor uses (`AisetPaint.of`: the ambient `ColorScheme` for
// the standard roles, the `AisetTheme` extension for shapes), and
// NONE of them introduces a color literal:
//
//  * the NAME column's title is `primaryText` at the `title` shape and
//    the key line is `secondaryText` at `caption`;
//  * the value line keeps its `field` shape + primary/secondary role;
//  * the technical-details label is `primaryText` at the `label` shape
//    and its hint line `secondaryText` at `caption`;
//  * the focus ring is `paint.accent` (`scheme.primary`), the role
//    amendment 47 reserves for interactive affordances.
//
// A HOST scheme (deliberately NOT the shipped projection) is the
// honest probe: a hard-coded literal would keep painting the
// shipped color while the scheme says something else. The
// 2× text-scale run then proves the capped form and the columnar
// rows still lay out with zero overflow — a 260px name
// column at 2× text is exactly where a fixed layout would break.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const hostOnSurface = Color(0xFFFF00FF); // bright magenta
  const hostOnSurfaceVariant = Color(0xFF008080); // teal
  const hostPrimary = Color(0xFFFF8000); // orange

  final ColorScheme hostLight = ColorScheme.light(
    primary: hostPrimary,
    onSurface: hostOnSurface,
    onSurfaceVariant: hostOnSurfaceVariant,
  );
  final ColorScheme hostDark = ColorScheme.dark(
    primary: hostPrimary,
    onSurface: hostOnSurface,
    onSurfaceVariant: hostOnSurfaceVariant,
  );

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
    }
  }

  Finder key(String keyName) =>
      find.byKey(ValueKey<String>(keyName), skipOffstage: false);

  /// The editor under a host [scheme] at [scale].
  ///
  /// Overflow capture, the `ui01_breakpoint_test` pattern: a
  /// `RenderFlex` overflow reports through `FlutterError.reportError`,
  /// so a scaled / dark layout that stops fitting fails HERE
  /// instead of shipping yellow-stripe screenshots.
  Future<AisetEditorController> pumpEditor(
    WidgetTester tester, {
    required ColorScheme scheme,
    required double scale,
    required double width,
    bool detailsOpen = false,
  }) async {
    final reported = <String>[];
    final previousError = FlutterError.onError;
    FlutterError.onError = (FlutterErrorDetails details) {
      reported.add('${details.exception}');
      previousError?.call(details);
    };
    addTearDown(() => FlutterError.onError = previousError);

    tester.view.physicalSize = Size(width, 8000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final controller = await openRenderController();
    await tester.pumpWidget(Theme(
      data: ThemeData(colorScheme: scheme),
      child: MediaQuery(
        data: MediaQueryData(textScaler: TextScaler.linear(scale)),
        child: AisetEditor(controller: controller),
      ),
    ));
    await tester.pump();
    if (detailsOpen) {
      await tester.tap(key('details-technical-toggle'), warnIfMissed: false);
      await tester.pump();
    }
    FlutterError.onError = previousError;
    final overflowed =
        reported.where((m) => m.contains('overflowed')).toList();
    expect(overflowed, isEmpty,
        reason: 'a layout that cannot hold its content at ${scale}x / '
            '${width}px is not a shipped layout: $overflowed');
    return controller;
  }

  /// The `TextStyle` of the `Text` under [keyName] — the same reader
  /// `theme_painted_text_test.dart` uses for the widget-side
  /// style. (The text SCALE is applied when the paragraph
  /// paints, so the size claim is made on the painted rect below, not
  /// on this style.)
  TextStyle styleOfText(WidgetTester tester, String keyName) {
    final finder = find.byKey(ValueKey<String>(keyName));
    if (finder.evaluate().isNotEmpty &&
        tester.widget(finder) is Text) {
      return (tester.widget(finder) as Text).style!;
    }
    return tester
        .widget<Text>(find.descendant(of: finder, matching: find.byType(Text)))
        .style!;
  }

  /// The `TextScaler` the element under [keyName] resolves — proof
  /// the ambient 2× actually reached this subtree.
  double scalerOf(WidgetTester tester, String keyName) =>
      MediaQuery.textScalerOf(tester.element(key(keyName))).scale(10) / 10;

  BoxDecoration? ringOf(WidgetTester tester, String keyName) {
    final rings = find
        .descendant(of: key(keyName), matching: find.byType(DecoratedBox))
        .evaluate()
        .map((e) => (e.widget as DecoratedBox).decoration)
        .cast<BoxDecoration>()
        .where((d) => d.border != null && d.border!.top.width == 2.0)
        .toList();
    expect(rings.length, lessThanOrEqualTo(1),
        reason: 'at most one 2px ring under $keyName');
    return rings.isEmpty ? null : rings.single;
  }

  for (final (String name, ColorScheme scheme) in <(String, ColorScheme)>[
    ('light', hostLight),
    ('dark', hostDark),
  ]) {
    group('row 2 parts under a host $name scheme', () {
      testWidgets('the name column (title + key) and the value line resolve '
          'to the HOST scheme roles, not to a literal', (tester) async {
        await pumpEditor(tester,
            scheme: scheme, scale: 1.0, width: 1280, detailsOpen: true);

        final paint =
            AisetPaint.of(tester.element(key('aiset-editor-tree')));
        expect(paint.scheme.onSurface, hostOnSurface,
            reason: 'precondition: the host theme — not the fallback — is what '
                'the tree resolves');
        expect(styleOfText(tester, 'row-title:/ui/volume').color,
            paint.primaryText,
            reason: 'the name column title is PRIMARY text of the host scheme');
        expect(styleOfText(tester, 'row-key:/ui/volume').color,
            paint.secondaryText,
            reason: 'the key line is the scheme’s secondary role');
        expect(styleOfText(tester, 'row-value:/ui/volume').color,
            paint.primaryText);

        // Shapes come from the shipped typography facet, so row 2
        // invented no new text style.
        expect(styleOfText(tester, 'row-title:/ui/volume').fontSize,
            paint.typography.title.fontSize);
        expect(styleOfText(tester, 'row-key:/ui/volume').fontSize,
            paint.typography.caption.fontSize);
        expect(styleOfText(tester, 'row-value:/ui/volume').fontSize,
            paint.typography.field.fontSize);
      });

      testWidgets('the technical-details toggle and its hint line are host '
          'token text, labelled by TEXT (no icon-only control)',
          (tester) async {
        await pumpEditor(tester, scheme: scheme, scale: 1.0, width: 1280);

        final paint = AisetPaint.of(
            tester.element(key('details-technical-toggle')));
        expect(styleOfText(tester, 'details-technical-toggle-label').color,
            paint.primaryText,
            reason: 'the disclosure label is primary text, from the scheme');
        expect(styleOfText(tester, 'details-technical-hint').color,
            paint.secondaryText);
        expect(
            find
                .descendant(
                    of: key('details-technical-toggle'),
                    matching: find.byType(Text))
                .evaluate()
                .length,
            1,
            reason: 'the control carries real TEXT, not a glyph '
                '(proposal_1 119-120)');
        // ui-r2b: §7 moved the disclosure onto the toolbar's
        // `_ToolbarButton`, which puts its stable key ON the
        // `Semantics` node itself (the retired
        // `_TechnicalDetailsToggle` carried it on a `KeyedSubtree`
        // INSIDE the semantics). So the announcement is
        // read from the keyed node rather than from an
        // ancestor of it — the same claim, one level
        // closer to the widget that makes it.
        expect(
            tester
                .widget<Semantics>(key('details-technical-toggle'))
                .properties
                .button,
            isTrue,
            reason: 'and it announces as a button');
      });

      testWidgets('the focus ring paints the HOST accent role',
          (tester) async {
        await pumpEditor(tester, scheme: scheme, scale: 1.0, width: 1280);
        await tester.tap(key('row-value:/ui/sound'), warnIfMissed: false);
        await settle(tester);

        final paint =
            AisetPaint.of(tester.element(key('aiset-editor-tree')));
        expect(paint.accent, hostPrimary,
            reason: 'the ring color comes from the scheme primary, so the '
                'assertion below cannot pass on a literal');
        expect(ringOf(tester, 'editor-choice:/ui/sound:true'), isNull,
            reason: 'nothing focused yet: no ring');

        Focus.of(tester.element(key('editor-choice:/ui/sound:true')))
            .requestFocus();
        await settle(tester);
        final ring = ringOf(tester, 'editor-choice:/ui/sound:true');
        expect(ring, isNotNull, reason: 'the focused chip is ringed');
        expect(ring!.border!.top.color, paint.accent,
            reason: 'the ring is the accent ROLE, resolved through the host '
                'scheme — not a hard-coded color');
        expect(ring.border!.top.color, isNot(hostOnSurface),
            reason: 'non-vacuity: not merely "some host color"');
      });

      testWidgets('at 2× text scale the columnar form still holds: zero '
          'overflow, values aligned across siblings, nothing outside the '
          'capped form', (tester) async {
        await pumpEditor(tester,
            scheme: scheme, scale: 2.0, width: 1280, detailsOpen: true);

        expect(scalerOf(tester, 'row-title:/ui/volume'), 2.0,
            reason: 'precondition: the 2× scaler really reaches the tree '
                '(otherwise this test measures 1×)');
        final tree = tester.getRect(key('aiset-editor-tree'));
        expect(tree.width, closeTo(840, 0.01),
            reason: 'the form cap is a LAYOUT constant and does not scale with '
                'the text, so 2× is exactly the stress case');
        final valueXs = [
          for (final path in ['/ui', '/pinned', '/locked', '/must'])
            tester.getRect(key('row-value:$path')).left,
        ];
        expect(valueXs.toSet().length, 1,
            reason: 'values stay aligned across siblings at 2×: $valueXs');
        for (final path in ['/ui/volume', '/ui/voice', '/api/token']) {
          final part = tester.getRect(key('row-title:$path'));
          expect(part.left, greaterThanOrEqualTo(tree.left),
              reason: '$path title escapes the form on the left at 2×');
          expect(part.right, lessThanOrEqualTo(tree.right),
              reason: '$path title escapes the form on the right at 2× — a long '
                  'title must wrap inside the name column');
        }
        // At 2× a 16px title becomes 32px tall, so the
        // row is unmistakably taller than at 1× —
        // the scaled run is not secretly rendering the
        // unscaled layout.
        final tall = tester.getRect(key('node-row:/ui/volume')).height;
        await pumpEditor(tester,
            scheme: scheme, scale: 1.0, width: 1280, detailsOpen: true);
        final short = tester.getRect(key('node-row:/ui/volume')).height;
        expect(tall, greaterThan(short),
            reason: 'the same row grows with the text scale');
        expect(tester.takeException(), isNull);
      });

      testWidgets('the disclosure at 2× still opens, and the key line paints '
          'inside the name column rather than clipping',
          (tester) async {
        await pumpEditor(tester, scheme: scheme, scale: 2.0, width: 1280);
        expect(key('row-key:/ui/volume'), findsNothing);
        await tester.tap(key('details-technical-toggle'), warnIfMissed: false);
        await tester.pump();
        expect(key('row-key:/ui/volume'), findsOneWidget);
        final tree = tester.getRect(key('aiset-editor-tree'));
        final keyRect = tester.getRect(key('row-key:/ui/volume'));
        expect(keyRect.left, greaterThanOrEqualTo(tree.left));
        expect(keyRect.right, lessThanOrEqualTo(tree.right));
        expect(tester.takeException(), isNull,
            reason: 'expanding the details at 2× overflows nothing');
      });
    });
  }

  testWidgets('the SHIPPED fallback theme keeps the same role assignments (row '
      '2 did not lean on the projection)', (tester) async {
    tester.view.physicalSize = const Size(1280, 8000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final controller = await openRenderController();
    await tester.pumpWidget(AisetEditor(controller: controller));
    await tester.pump();
    await tester.tap(key('details-technical-toggle'), warnIfMissed: false);
    await tester.pump();

    final paint =
        AisetPaint.of(tester.element(key('aiset-editor-tree')));
    // Under the shell default the scheme IS the projection
    // (`theme_resolver_test.dart` pins that equality); what this test
    // adds is that row 2's parts read THOSE roles rather than
    // literals.
    expect(styleOfText(tester, 'row-title:/ui/volume').color,
        paint.primaryText);
    expect(styleOfText(tester, 'row-key:/ui/volume').color, paint.secondaryText);
    expect(styleOfText(tester, 'details-technical-toggle-label').color,
        paint.primaryText);
    expect(styleOfText(tester, 'details-technical-hint').color,
        paint.secondaryText);

    Focus.of(tester.element(key('row-toggle:/ui'))).requestFocus();
    await settle(tester);
    final ring = ringOf(tester, 'row-toggle:/ui');
    expect(ring, isNotNull, reason: 'the glyph takes a ring on focus');
    expect(ring!.border!.top.color, paint.accent,
        reason: 'the ring resolves to the accent role under the shipped theme '
            'too');
  });

  testWidgets('a text field stays keyboard-EDITABLE under a host theme at 2× '
      '(the row-2 acceptance sentence, theme leg)', (tester) async {
    final controller =
        await pumpEditor(tester, scheme: hostDark, scale: 2.0, width: 1280);
    await tester.tap(key('row-value:/ui/volume'), warnIfMissed: false);
    await tester.pump();
    await tester.enterText(key('editor-field:/ui/volume'), '7');
    await tester.pump();
    await tester.tap(key('editor-commit:/ui/volume'),
        warnIfMissed: false);
    await settle(tester);
    expect(controller.pendingOperations.single.valueText, '7');
    expect(controller.pendingOperations.single.kind, AisetOperationKind.set);
    expect(controller.isDirty, isTrue, reason: 'staged, not saved');
    expect(tester.takeException(), isNull);
  });
}
