import 'package:aiset_flutter/aiset_flutter.dart';
import 'package:aiset_flutter/src/widgets/theme_resolve.dart'
    show AisetPaint;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_utils/render_fixtures.dart';

// Stage-4 slice T-91c2 (`SPEC_.md` amendment 48.1, coordinator ruling
// R5 of 2026-11-16): the widget paint resolver.
//
// R5 in one sentence: STANDARD color roles resolve from the ambient
// Material `ColorScheme`; the `AisetTheme` extension
// stays the source of the SHAPES and of the aiset-only semantics
// (reveal flash, page fill, geometry, motion). Under the shell
// default the two are EQUAL BY CONSTRUCTION (the scheme IS the token
// projection) — the equality the barrier relies on is pinned HERE by
// name, so a drift of either side fails a test instead of silently
// shipping the wrong color again.
//
// What each group proves:
//  1. the equality pin (light AND dark) — the load-bearing
//     premise, stated as data;
//  2. the bare tree: `ensureHostBasics` injects the shipped
//     fallback `Theme` SCOPED to the subtree (the editor
//     still creates no theme ABOVE itself),
//     the painted text answers the shipped `fieldText`, and nothing
//     throws — amendment 16's bare-render contract;
//  3. a HOST theme: its scheme drives the painted
//     standard roles (this is the amendment-48.1 host-driven
//     half, previously unreachable because widgets read the private
//     token layer), while the aiset-only semantics — the reveal
//     flash and the page fill — keep answering the EXTENSION so a
//     foreign scheme cannot break them; the host is never
//     double-wrapped with a fallback theme.
//
// The painted style is read the way the S4f barrier reads it:
// the EFFECTIVE `RenderParagraph.text.style`, never what a widget was
// handed.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // The custom host scheme — colors deliberately far from both
  // the shipped tokens and Material's own defaults, so a painted
  // line answering one of THESE is proof of the scheme path,
  // and one answering a token would be proof the conversion
  // missed a site.
  const hostOnSurface = Color(0xFFFF00FF); // bright magenta
  const hostOnSurfaceVariant = Color(0xFF008080); // teal
  const hostPrimary = Color(0xFFFF8000); // orange
  const hostError = Color(0xFF32CD32); // lime
  const hostOutline = Color(0xFF8B4513); // brown
  const hostOutlineVariant = Color(0xFFFFC0CB); // pink
  const hostSurface = Color(0xFF112233);

  final ColorScheme hostScheme = ColorScheme.light(
    primary: hostPrimary,
    onSurface: hostOnSurface,
    onSurfaceVariant: hostOnSurfaceVariant,
    error: hostError,
    outline: hostOutline,
    outlineVariant: hostOutlineVariant,
    surface: hostSurface,
  );

  void setStage(WidgetTester tester) {
    tester.view.physicalSize = const Size(1200, 4000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  Finder key(String keyName) =>
      find.byKey(ValueKey<String>(keyName), skipOffstage: false);

  /// The style the paragraph under [keyName] PAINTS with — the
  /// `theme_painted_text_test.dart` barrier pattern, restated so this
  /// file pins its own observations.
  TextStyle paintedStyle(WidgetTester tester, String keyName) {
    return tester.renderObject<RenderParagraph>(key(keyName)).text.style!;
  }

  /// The editor pumped BARE except for the given ancestor
  /// [wrap]ped around it (`null` = truly bare).
  Future<AisetEditorController> pumpEditor(
    WidgetTester tester, {
    Widget Function(Widget editor)? wrap,
  }) async {
    setStage(tester);
    final controller = await openRenderController();
    final editor = AisetEditor(controller: controller);
    await tester.pumpWidget(wrap?.call(editor) ?? editor);
    await tester.pump();
    return controller;
  }

  /// Opens the global technical-details disclosure
  /// (`proposal_1.md` VISUAL row 2 moved `row-key:`/`row-type:` behind
  /// it), so a test that measures the TYPE chip's paint has that
  /// chip on screen. The indicator chips need no such
  /// precondition and are measured collapsed elsewhere in this file.
  Future<void> showTechnicalDetails(WidgetTester tester) async {
    await tester.tap(
        key('details-technical-toggle'), warnIfMissed: false);
    await tester.pump();
    expect(key('row-type:/ui/volume'), findsOneWidget,
        reason: 'precondition: the disclosure opened');
  }

  /// The row expand-glyph's painted style (the
  /// `theme_painted_text_test.dart` affordance pattern).
  TextStyle paintedGlyph(WidgetTester tester, String keyName) {
    return tester
        .renderObject<RenderParagraph>(
            find.descendant(of: key(keyName), matching: find.byType(Text)))
        .text
        .style!;
  }

  // -- 1. the equality pin (ruling R5's premise) ---------------------------------

  group('the projected scheme EQUALS the token set it is built from',
      () {
    test('defaultLight: every standard role, pinned by name', () {
      // The equality the barrier and the shell default
      // rest on. If either side drifts, widget
      // colors drift away from the amendment-47 tokens with
      // nothing failing — until THIS test fails.
      final tokens = AisetTheme.defaultLight;
      final scheme = tokens.toThemeData().colorScheme;
      expect(scheme.onSurface, tokens.colors.fieldText);
      expect(scheme.onSurfaceVariant, tokens.colors.secondaryText);
      expect(scheme.error, tokens.colors.error);
      expect(scheme.primary, tokens.colors.accent);
      expect(scheme.outline, tokens.colors.border);
      expect(scheme.outlineVariant, tokens.colors.disabledText);
      expect(scheme.surface, tokens.colors.shellBackground);
      // And with the shipped literals, so a drift of BOTH
      // sides together still fails (the `theme_aiset_test.dart`
      // external-anchor convention).
      expect(scheme.onSurface, const Color(0xFF1F1E1D));
      expect(scheme.onSurfaceVariant, const Color(0xFF5E5B59));
      expect(scheme.primary, const Color(0xFF1B57A8));
    });

    test('defaultDark: the same equality on the night set', () {
      final tokens = AisetTheme.defaultDark;
      final scheme = tokens.toThemeData().colorScheme;
      expect(scheme.onSurface, tokens.colors.fieldText);
      expect(scheme.onSurfaceVariant, tokens.colors.secondaryText);
      expect(scheme.error, tokens.colors.error);
      expect(scheme.primary, tokens.colors.accent);
      expect(scheme.outline, tokens.colors.border);
      expect(scheme.outlineVariant, tokens.colors.disabledText);
      expect(scheme.surface, tokens.colors.shellBackground);
      expect(scheme.onSurface, const Color(0xFFEDEBE9));
    });
  });

  // -- 2. the bare tree: the injected fallback Theme ----------------------

  group('the bare tree paints the shipped tokens through the '
      'injected fallback theme', () {
    testWidgets('AisetEditor renders bare: no exception, and the row '
        'title paints the shipped fieldText (the resolver answers '
        'scheme.onSurface == the token)', (tester) async {
      await pumpEditor(tester);
      // Explicit throw-safety: a widget reading
      // `Theme.of` with no `Theme` ancestor must not fail the
      // bare-render contract. (Verified against the SDK:
      // `Theme.of` itself never throws, it answers Material's
      // private framework fallback — WHICH is exactly why
      // the injection exists: without it the bare tree would
      // silently paint Material's fallback colors, not the shipped
      // tokens.)
      expect(tester.takeException(), isNull);
      expect(key('row-title:/ui'), findsOneWidget);
      final style = paintedStyle(tester, 'row-title:/ui');
      expect(style.color, AisetTheme.defaultLight.colors.fieldText,
          reason: 'bare text paints the shipped primary role through the '
              'injected fallback theme, unchanged from '
              'the pre-R5 token path');
      expect(style.fontSize, AisetTheme.defaultLight.typography.title.fontSize,
          reason: 'the SHAPE still comes from the extension facet');
    });

    testWidgets('the fallback Theme is injected INSIDE the '
        'editor subtree (scoped, amendment-16-safe) and carries '
        'the projection', (tester) async {
      await pumpEditor(tester);
      // ABOVE the editor: nothing was created — the editor
      // itself installs no theme into the host tree.
      expect(
          find.ancestor(
              of: find.byType(AisetEditor), matching: find.byType(Theme)),
          findsNothing);
      // Inside the rendered rows: exactly the one
      // injected fallback theme.
      final rowContext = tester.element(key('row-title:/ui'));
      expect(
          find.ancestor(
              of: find.byType(Text), matching: find.byType(Theme)),
          findsWidgets);
      final data = Theme.of(rowContext);
      expect(data.colorScheme, AisetTheme.defaultLight.toColorScheme(),
          reason: 'the injected theme IS defaultLight.toThemeData() — '
              'the scheme path answers the projection, so bare and '
              'shell-default paint identically');
      expect(data.extension<AisetTheme>(), AisetTheme.defaultLight);
    });

    testWidgets('no-Theme throw safety, explicitly: Theme.of '
        'inside the injected subtree answers real data',
        (tester) async {
      await pumpEditor(tester);
      final context = tester.element(key('row-value:/ui/volume'));
      expect(() => Theme.of(context), returnsNormally);
      expect(Theme.of(context).colorScheme.onSurface,
          AisetTheme.defaultLight.colors.fieldText);
    });
  });

  // -- 3. a host theme: its scheme wins for standard roles ---------------------

  group('a HOST theme drives the painted standard roles, and the '
      'aiset-only semantics stay on the extension', () {
    testWidgets('painted row title == host onSurface, secondary line == '
        'host onSurfaceVariant, expand glyph (accent affordance) == '
        'host primary', (tester) async {
      await pumpEditor(
        tester,
        wrap: (editor) => Theme(data: ThemeData(colorScheme: hostScheme),
            child: editor),
      );
      expect(tester.takeException(), isNull);

      expect(paintedStyle(tester, 'row-title:/ui').color, hostOnSurface,
          reason: 'amendment 48.1: PRIMARY text takes its color from the '
              'host scheme — the host-driven half R5 settled');
      // /ui/voice is the explicit-null leaf: the secondary value
      // line (the barrier's own role example).
      expect(paintedStyle(tester, 'row-value:/ui/voice').color,
          hostOnSurfaceVariant);
      // The expand/collapse glyph is the accent affordance
      // (S4f's rule: accent marks affordances, never body text).
      expect(paintedGlyph(tester, 'row-toggle:/ui').color, hostPrimary);
    });

    testWidgets('a HOST theme is never double-wrapped: the injection '
        'sees the host Theme and stands down', (tester) async {
      await pumpEditor(
        tester,
        wrap: (editor) =>
            Theme(data: ThemeData(colorScheme: hostScheme), child: editor),
      );
      // Exactly ONE Theme above the rows: the host's. A second
      // (fallback) wrap would mean the detection failed and the
      // host theme was shadowed.
      expect(
          find.ancestor(
              of: key('row-title:/ui'), matching: find.byType(Theme)),
          findsNWidgets(1));
      expect(
          Theme.of(tester.element(key('row-title:/ui'))).colorScheme.primary,
          hostPrimary,
          reason: 'and the surviving theme IS the host\'s');
    });

    testWidgets('the reveal flash keeps the EXTENSION token: a foreign '
        'ColorScheme has no analogue for it and cannot break it',
        (tester) async {
      await pumpEditor(
        tester,
        wrap: (editor) =>
            Theme(data: ThemeData(colorScheme: hostScheme), child: editor),
      );
      // Create the real precondition (the barrier's arrange lesson):
      // the highlight exists only for ~200 ms after a
      // reveal — find /ui/volume by search and tap its result.
      await tester.enterText(key('search-field'), 'volume');
      await tester.pump();
      expect(key('search-row-tap:/ui/volume'), findsOneWidget);
      await tester.tap(key('search-row-tap:/ui/volume'), warnIfMissed: false);
      await tester.pump();

      // The row Container a found reveal briefly decorates.
      final row = tester.widget<Container>(find
          .ancestor(
              of: key('row-title:/ui/volume'), matching: find.byType(Container))
          .first);
      final flash = (row.decoration as BoxDecoration).color;
      expect(flash, AisetTheme.defaultLight.colors.revealHighlight,
          reason: 'revealHighlight is an aiset-only semantic: it '
              'resolves through AisetTheme.of, so a host that registers '
              'no extension still gets the shipped flash and '
              'no scheme color can stand in for it');
      // Drain the flash timer so the test ends with nothing pending.
      await tester.pump(const Duration(milliseconds: 250));
      expect(tester.takeException(), isNull);
    });

    testWidgets('the page fill keeps the extension shellBackground: a '
        'host scheme.surface does NOT paint the page '
        '(DECISION(page-fill-is-extension))', (tester) async {
      setStage(tester);
      final controller = await openRenderController();
      await tester.pumpWidget(Theme(
        data: ThemeData(colorScheme: hostScheme),
        child: AisetSettingsPage(controller: controller),
      ));
      await tester.pump();
      expect(tester.takeException(), isNull);
      final painted = tester.widget<DecoratedBox>(find
          .ancestor(
              of: key('aiset-settings-page'),
              matching: find.byType(DecoratedBox))
          .first);
      expect((painted.decoration as BoxDecoration).color,
          AisetTheme.defaultLight.colors.shellBackground);
      expect(hostSurface, isNot(AisetTheme.defaultLight.colors.shellBackground),
          reason: 'non-vacuity: the two really differ, so the pin above '
              'distinguishes the extension path from a scheme.surface path');
    });

    testWidgets('a host scheme also reaches the shell-default-free '
        'separator and disabled roles (the border ruling)',
        (tester) async {
      await pumpEditor(
        tester,
        wrap: (editor) =>
            Theme(data: ThemeData(colorScheme: hostScheme), child: editor),
      );
      // `proposal_1.md` VISUAL row 2 put the TYPE chip behind the
      // global technical-details disclosure. This test measures the
      // chip's paint, so it opens the disclosure first; the
      // assertions and the colors they read are UNCHANGED.
      await showTechnicalDetails(tester);
      // The row separator hairline: `scheme.outline` via the
      // resolver (equal to the token border under every projected or
      // default theme — see the pin group and the note in
      // theme_resolve.dart).
      //
      // TEST RETARGETED by `ui-2-layout` (report2/AISET-11): this read
      // the rule off the ROW BLOCK's `BoxDecoration.border.bottom`, i.e.
      // off the full-bleed box. The rule is no longer that box's border —
      // the box keeps only the reveal-highlight fill so its geometry
      // survives — it is the keyed `row-separator:<path>` box
      // inset to the content column. The COLOR CONTRACT asserted here
      // is unchanged: a host scheme drives it.
      final separator = tester.widget<ColoredBox>(
          find.descendant(
              of: key('row-separator:/ui/volume'),
              matching: find.byType(ColoredBox)));
      expect(separator.color, hostOutline,
          reason: 'the inset rule is still `paint.border` = '
              'scheme.outline, not a literal');
      // And the row block itself keeps NO border: the
      // highlight box is the row's full-bleed box, the rule is content.
      final row = tester.widget<Container>(find
          .ancestor(
              of: key('row-title:/ui/volume'), matching: find.byType(Container))
          .first);
      final decoration = row.decoration as BoxDecoration;
      expect(decoration.border, isNull,
          reason: 'the separator left the row decoration (AISET-11), so a '
              'host border here would be a second, full-bleed rule');
      final metadata = tester.widget<DecoratedBox>(find
          .ancestor(
              of: key('row-type:/ui/volume'),
              matching: find.byType(DecoratedBox))
          .first);
      expect((metadata.decoration as BoxDecoration).color, hostScheme.surfaceContainerHigh);
      expect(paintedGlyph(tester, 'row-type:/ui/volume').color,
          hostOnSurfaceVariant,
          reason: 'a chip is secondary text — the host scheme drives it');
      expect(paintedGlyph(tester, 'row-type:/ui/volume').color,
          isNot(hostOnSurface));
    });
  });

  // -- 4. the §11 factory changes no pixel --------------------------------------

  group('AisetTheme.fromColorScheme does not reroute the editor: '
      'AisetPaint still reads the AMBIENT scheme live', () {
    // The decoy: an extension whose `colors` facet is derived from a
    // DIFFERENT scheme than the ambient one. If any standard role ever
    // started resolving through `AisetTheme.of(context).colors`
    // (which is what the new factory makes scheme-derived), the painted
    // text would answer THESE values instead of the host's.
    const decoyPrimary = Color(0xFF00A66C);
    const decoyOnSurface = Color(0xFF0A0B0C);
    const decoyOnSurfaceVariant = Color(0xFF5D5A53);
    const decoyOutline = Color(0xFF8D8880);
    final ColorScheme decoyScheme = ColorScheme.light(
      primary: decoyPrimary,
      onSurface: decoyOnSurface,
      onSurfaceVariant: decoyOnSurfaceVariant,
      outline: decoyOutline,
      surface: const Color(0xFFFAF3E3),
    );

    testWidgets('a factory-built extension is overridden by the live '
        'scheme at every standard role', (tester) async {
      await pumpEditor(
        tester,
        wrap: (editor) => Theme(
            data: ThemeData(
              colorScheme: hostScheme,
              extensions: [AisetTheme.fromColorScheme(decoyScheme)],
            ),
            child: editor),
      );
      expect(tester.takeException(), isNull);

      // Precondition, so the pin below cannot pass vacuously: the decoy
      // extension really IS the ambient token set.
      final context = tester.element(key('row-title:/ui'));
      expect(AisetTheme.of(context).colors.fieldText, decoyOnSurface,
          reason: 'the factory put the decoy scheme into the extension '
              'facet — the paint must still ignore it');
      expect(AisetTheme.of(context).colors.accent, decoyPrimary);

      expect(paintedStyle(tester, 'row-title:/ui').color, hostOnSurface,
          reason: 'ui-r5 §11: the factory is additive data; the editor '
              'paints from Theme.of(context).colorScheme exactly as before');
      expect(paintedStyle(tester, 'row-title:/ui').color, isNot(decoyOnSurface));
      expect(paintedStyle(tester, 'row-value:/ui/voice').color,
          hostOnSurfaceVariant);
      expect(paintedGlyph(tester, 'row-toggle:/ui').color, hostPrimary);
      // And the aiset-only role of the factory's own palette: the
      // flash is extension-sourced, so it DOES follow the registered
      // theme — the split `theme_resolve.dart` documents.
      expect(AisetPaint.of(context).revealHighlight,
          const AisetColors().revealHighlight,
          reason: 'the decoy is a LIGHT scheme, so the factory shipped the '
              'light flash default and the resolver passes it through');
      expect(AisetPaint.of(context).primaryText, hostOnSurface,
          reason: 'AisetPaint.of is the resolver the widgets use: its '
              'standard-role getters read the scheme, not the facet');
    });

    testWidgets('registering a factory-built theme is paint-NEUTRAL: the '
        'same host scheme paints the same colors with and without it',
        (tester) async {
      // Without the extension: amendment 16's bare-extension path,
      // the shipped tokens plus the host scheme.
      await pumpEditor(
        tester,
        wrap: (editor) => Theme(
            data: ThemeData(colorScheme: hostScheme), child: editor),
      );
      final plainTitle = paintedStyle(tester, 'row-title:/ui').color;
      final plainSecondary =
          paintedStyle(tester, 'row-value:/ui/voice').color;
      final plainGlyph = paintedGlyph(tester, 'row-toggle:/ui').color;

      // With the factory's output registered — what §11
      // adds for direct `theme.colors.*` consumers.
      await pumpEditor(
        tester,
        wrap: (editor) => Theme(
            data: ThemeData(
              colorScheme: hostScheme,
              extensions: [AisetTheme.fromColorScheme(hostScheme)],
            ),
            child: editor),
      );
      expect(tester.takeException(), isNull);
      final context = tester.element(key('row-title:/ui'));
      expect(AisetTheme.of(context).colors.accent, hostPrimary,
          reason: 'precondition: the facet really is scheme-derived '
              'now, so equality below is a proof and not a tautology');
      expect(paintedStyle(tester, 'row-title:/ui').color, plainTitle);
      expect(paintedStyle(tester, 'row-value:/ui/voice').color,
          plainSecondary);
      expect(paintedGlyph(tester, 'row-toggle:/ui').color, plainGlyph);
    });
  });
}
