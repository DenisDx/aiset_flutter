import 'package:aiset_flutter/aiset_flutter.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_utils/render_fixtures.dart';
import 'test_utils/wcag_contrast.dart';

// Stage-4 slice T-91c1 (coordinator rulings R2/R6 of 2026-11-16,
// `SPEC_.md` amendment 48): the shell-default theme synthesis and the
// shipped DARK token set.
//
//  1. `AisetTheme.toThemeData()` is the shell's default builder: a
//     standard Material 3 `ThemeData` whose `colorScheme` IS the
//     `toColorScheme()` projection (ThemeData passes a given scheme
//     through untouched) and whose `textTheme` carries the
//     `toTextTheme()` projection merged over the base geometry (the
//     documented `ThemeData` behavior: the projection's
//     non-null size/weight win, the base supplies the rest),
//     plus the `AisetTheme` extension and its six facets.
//     The pins below are role-for-role against the facet objects, so
//     the projection and the shell theme can never drift apart
//     silently (ruling R5's equality-by-construction premise).
//  2. `AisetTheme.defaultDark` is a REAL dark token set (R6): the same
//     WCAG battery the light palette passes in `theme_aiset_test.dart`
//     — run here through the shared `test_utils/wcag_contrast.dart`
//     helpers — plus the non-color invariants that make it a dark
//     VARIANT and not a redesign.
//  3. The shell: with no `theme` argument the visible tokens are
//     UNCHANGED from the pre-R2 `themeDataWith(ThemeData.fallback())`
//     default (the painted-text proof reusing the
//     `theme_painted_text_test.dart` pattern), and the synthesized
//     scheme really is installed; with a HOST theme the host's
//     `colorScheme` survives into `Theme.of` untouched — the
//     `DECISION(theme-projection-precedence)` rule that amendment 48's
//     host-respect obligation now applies to the scheme too, because
//     synthesis happens only when `theme` is null.
//
// The color literals below are written INDEPENDENTLY of
// `lib/src/theme/aiset_theme.dart` (the same external-anchor convention
// `theme_aiset_test.dart` uses), so moving a shipped token without
// re-deriving its contrast fails here.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // -- helpers (the 3b/3c/3d conventions) --------------------------------------

  void setStage(WidgetTester tester) {
    tester.view.physicalSize = const Size(1200, 4000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  Finder key(String keyName) =>
      find.byKey(ValueKey<String>(keyName), skipOffstage: false);

  /// The style the paragraph under [keyName] PAINTS with — the
  /// `theme_painted_text_test.dart` pattern, restated here so this file
  /// pins its own barrier.
  TextStyle paintedStyle(WidgetTester tester, String keyName) {
    return tester.renderObject<RenderParagraph>(key(keyName)).text.style!;
  }

  /// The standalone shell over a fresh render controller, with the
  /// `AnimatedTheme` fade settled (a theme change animates, so an
  /// installed value needs pumps before it is read).
  Future<void> pumpApp(WidgetTester tester, {ThemeData? theme}) async {
    setStage(tester);
    final controller = await openRenderController();
    await tester.pumpWidget(
        AisetSettingsApp(controller: controller, theme: theme));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  // -- 1. toThemeData: the shell-default builder --------------------------------

  group('toThemeData builds a Material 3 theme FROM the projection', () {
    final light = AisetTheme.defaultLight;
    final data = light.toThemeData();

    test('it is a Material 3 theme carrying the projected scheme verbatim',
        () {
      expect(data.useMaterial3, isTrue);
      // Equality-by-construction (ruling R5): the ThemeData's scheme
      // IS the projection of the SAME token set, so the standard
      // `Theme.of` path and the extension path cannot disagree under the
      // shell default.
      expect(data.colorScheme, light.toColorScheme());
    });

    test('the scheme carries the shared token roles, pinned '
        'independently of the projection code', () {
      // Restated against the FACETS with the shipped literals, so a
      // projection that moved a role fails here even if `toColorScheme`
      // were changed to match it.
      expect(data.colorScheme.primary, light.colors.accent);
      expect(data.colorScheme.primary, const Color(0xFF1B57A8));
      expect(data.colorScheme.onSurface, light.colors.fieldText);
      expect(data.colorScheme.onSurface, const Color(0xFF1F1E1D));
      expect(data.colorScheme.onSurfaceVariant, light.colors.secondaryText);
      expect(data.colorScheme.surface, light.colors.shellBackground);
      expect(data.colorScheme.surface, const Color(0xFFF6F5F4));
      expect(data.colorScheme.outline, light.colors.border);
      expect(data.colorScheme.outlineVariant, light.colors.disabledText);
      expect(data.colorScheme.error, light.colors.error);
      expect(data.colorScheme.brightness, Brightness.light);
      expect(data.brightness, Brightness.light);
    });

    test('the text theme carries the projected sizes and weights', () {
      // The task's pins, and the general rule underneath them:
      // every projected shape names its own size (S4f), and a
      // `ThemeData` merge never drops a non-null property, so the
      // shell's `textTheme` answers exactly the facet's scale.
      expect(data.textTheme.bodyLarge!.fontSize,
          light.typography.field.fontSize);
      expect(data.textTheme.bodyLarge!.fontSize, 14.0);
      expect(data.textTheme.titleLarge!.fontWeight, FontWeight.w700);
      expect(data.textTheme.titleLarge!.fontSize, 16.0);
      expect(data.textTheme.titleMedium!.fontWeight,
          light.typography.sectionHeader.fontWeight);
      expect(data.textTheme.labelLarge!.fontSize,
          light.typography.control.fontSize);
      expect(data.textTheme.bodySmall!.fontSize,
          light.typography.label.fontSize);
    });

    test('the ThemeData ALSO exposes the AisetTheme extension and all '
        'six facets', () {
      // The shell default registers the SAME instance the widgets fall
      // back to, so `AisetTheme.of` and `Theme.of` answer one look (R5).
      expect(data.extensions[AisetTheme], light);
      expect(data.extensions[AisetColors], light.colors);
      expect(data.extensions[AisetTypography], light.typography);
      expect(data.extensions[AisetSpacing], light.spacing);
      expect(data.extensions[AisetRadii], light.radii);
      expect(data.extensions[AisetDensity], light.density);
      expect(data.extensions[AisetMotion], light.motion);
    });

    test('it derives from whichever theme it is called on — the dark set '
        'projects a dark Material 3 theme', () {
      final darkData = AisetTheme.defaultDark.toThemeData();
      expect(darkData.colorScheme.brightness, Brightness.dark,
          reason: 'the scheme brightness follows the page token, so the '
              'same builder serves day and night (T-91d)');
      expect(darkData.useMaterial3, isTrue);
      expect(darkData.extensions[AisetTheme], AisetTheme.defaultDark);
      expect(darkData.colorScheme.surface, const Color(0xFF171412));
      expect(darkData.colorScheme.onSurface, const Color(0xFFEDEBE9));
      expect(darkData.colorScheme.primary, const Color(0xFF6FD0BE));
    });
  });

  // -- 2. defaultDark: a real dark token set ------------------------------------

  group('the shipped dark palette meets the same WCAG bars as the '
      'light one', () {
    const dark = AisetTheme.defaultDark;
    // The two backgrounds the R6 design names: the deep night PAGE the
    // shell paints (`shellBackground`, the #171412 family), and the
    // slightly lifted panel SURFACE a chip or field reads against.
    // Written independently of the lib, as the light group in
    // `theme_aiset_test.dart` writes page and white.
    const page = Color(0xFF171412);
    const liftedSurface = Color(0xFF1E1B19);
    const backgrounds = <Color>[page, liftedSurface];

    test('defaultDark is a dark VARIANT: same shapes, only '
        'colors differ', () {
      expect(dark.colors.shellBackground, page,
          reason: 'a deep neutral page, not Material\'s grey');
      expect(dark.colors.shellBackground.computeLuminance(), lessThan(0.05),
          reason: 'the page really is dark');
      expect(dark.typography, AisetTheme.defaultLight.typography,
          reason: 'R6: typography is the SAME shape, only colors move');
      expect(dark.spacing, AisetTheme.defaultLight.spacing);
      expect(dark.radii, AisetTheme.defaultLight.radii);
      expect(dark.density, AisetTheme.defaultLight.density);
      expect(dark.motion, AisetTheme.defaultLight.motion);
      expect(dark, isNot(equals(AisetTheme.defaultLight)),
          reason: 'non-vacuity: the palettes genuinely differ');
    });

    test('text roles clear 4.5:1 on every dark background', () {
      for (final role in <String, Color>{
        'fieldText': dark.colors.fieldText,
        'secondaryText': dark.colors.secondaryText,
        'accent': dark.colors.accent,
        'error': dark.colors.error,
      }.entries) {
        for (final bg in backgrounds) {
          expect(contrastRatio(role.value, bg), greaterThanOrEqualTo(4.5),
              reason: '${role.key} on ${hexColor(bg)} must be readable at '
                  'WCAG AA on the dark set (R6)');
        }
      }
    });

    test('the accent is lightened for dark AND keeps a hue family '
        'distinct from the default blue', () {
      // The light brand blue #1B57A8 measures 2.4:1 on the dark surface,
      // so R6 says LIGHTEN the accent until AA; the distinct-family rule says
      // the dark accent is not the same blue turned up.
      const lightBlue = Color(0xFF1B57A8); // the shipped light accent, restated
      expect(lightBlue, AisetTheme.defaultLight.colors.accent,
          reason: 'the restated anchor follows the token');
      expect(contrastRatio(lightBlue, page), lessThan(4.5),
          reason: 'non-vacuity: the light accent genuinely fails on '
              'the dark page, so the dark set must move it');
      expect(contrastRatio(dark.colors.accent, liftedSurface),
          greaterThanOrEqualTo(4.5));
      expect(contrastRatio(dark.colors.accent, page),
          greaterThanOrEqualTo(4.5));
      final lightHue = HSLColor.fromColor(lightBlue).hue;
      final darkHue = HSLColor.fromColor(dark.colors.accent).hue;
      expect((lightHue - darkHue).abs(), greaterThan(30.0),
          reason: 'a hue shift of < 30 degrees is the same family, not a '
              'distinct dark accent');
    });

    test('the border is a visible boundary: >= 3:1 on every dark '
        'background', () {
      for (final bg in backgrounds) {
        expect(contrastRatio(dark.colors.border, bg),
            greaterThanOrEqualTo(3.0),
            reason: 'the night hairline must read as an edge too');
      }
    });

    test('the reveal flash is visible against the dark surface: >= 1.5:1 '
        'once composited, and the text over it stays AA', () {
      for (final bg in backgrounds) {
        final flash = compositeOverlay(dark.colors.revealHighlight, bg);
        expect(contrastRatio(flash, bg), greaterThanOrEqualTo(1.5),
            reason: 'a warm translucent flash the eye cannot follow on a '
                'dark page is not an affordance (R6); the dark set ships a '
                'lighter amber base that reads as a bright band on '
                'the night surface, not a smudge');
        expect(contrastRatio(dark.colors.fieldText, flash),
            greaterThanOrEqualTo(4.5),
            reason: 'the flash must never wash out the value it points at');
      }
    });

    test('`disabledText` is the deliberate AA exception on dark too', () {
      // WCAG 1.4.3 exempts inactive components; the dark set keeps the
      // same documented exemption, bounded the same way.
      for (final bg in backgrounds) {
        final ratio = contrastRatio(dark.colors.disabledText, bg);
        expect(ratio, lessThan(4.5),
            reason: '${hexColor(bg)}: at or above the text bar the role '
                'would no longer read as disabled');
        expect(ratio, greaterThanOrEqualTo(2.0),
            reason: '${hexColor(bg)}: still perceivable');
      }
    });

    test('the dark palette keeps the lightness ladder, inverted for a '
        'dark page', () {
      // On the light page a fainter role is BRIGHTER; on a dark page a
      // fainter role is DARKER (closer to the page). The hierarchy
      // survives: text strongest, then secondary, then border, then
      // disabled. Luminance DESCENDS down the ladder here.
      final text = relativeLuminance(dark.colors.fieldText);
      final secondary = relativeLuminance(dark.colors.secondaryText);
      final border = relativeLuminance(dark.colors.border);
      final disabled = relativeLuminance(dark.colors.disabledText);
      expect(text, greaterThan(secondary),
          reason: 'primary text is the strongest role on a dark page');
      expect(secondary, greaterThan(border),
          reason: 'secondary text still beats a hairline');
      expect(border, greaterThan(disabled),
          reason: 'a disabled affordance is the faintest thing on screen');
    });
  });

  // -- 3. the shell under ruling R2 ------------------------------------------------

  group('the shell default synthesizes the projected theme and '
      'still paints the shipped tokens', () {
    testWidgets('with no theme argument the visible tokens are unchanged: '
        'a row title still paints fieldText at the title size',
        (tester) async {
      // The R2 regression proof: the shell now hands down a
      // projection-derived Material 3 theme instead of
      // `themeDataWith(ThemeData.fallback())`, and the rendered text is
      // IDENTICAL under defaultLight — the widgets read the extension
      // tokens (until c2), and those tokens equal the scheme by
      // construction.
      await pumpApp(tester);
      expect(tester.takeException(), isNull);
      final theme = AisetTheme.defaultLight;
      expect(key('row-title:/ui'), findsOneWidget);
      final style = paintedStyle(tester, 'row-title:/ui');
      expect(style.color, theme.colors.fieldText);
      expect(style.fontSize, theme.typography.title.fontSize);
      expect(style.fontSize, 16.0);
    });

    testWidgets('the installed default theme really is the synthesized '
        'one: colorScheme + extension inside the app', (tester) async {
      await pumpApp(tester);
      final inside = tester.element(key('aiset-settings-page-title'));
      final data = Theme.of(inside);
      expect(data.useMaterial3, isTrue,
          reason: 'R2: the shell default is a Material 3 theme, not the '
              'bare framework fallback');
      expect(data.colorScheme.primary, const Color(0xFF1B57A8),
          reason: 'the projected scheme is installed, so a standard '
              'Material widget inside the shell picks the tokens up');
      expect(data.colorScheme.surface, const Color(0xFFF6F5F4));
      expect(data.extension<AisetTheme>(), AisetTheme.defaultLight,
          reason: 'the extension stays registered on the synthesized theme');
    });

    testWidgets('a HOST theme wins wholesale: its colorScheme survives '
        'into Theme.of inside the app', (tester) async {
      // `DECISION(theme-projection-precedence)` / amendment 48
      // host-respect: when `theme` is passed the shell does NOT
      // synthesize, so the host's own scheme reaches the tree
      // untouched — the same rule `theme_aiset_test.dart` pins for
      // `themeDataWith`, now shown at the shell.
      const hostPrimary = Color(0xFF00AAC0);
      const hostSurface = Color(0xFF102030);
      await pumpApp(
        tester,
        theme: ThemeData(
          brightness: Brightness.dark,
          colorScheme: const ColorScheme.dark(
            primary: hostPrimary,
            surface: hostSurface,
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      final inside = tester.element(key('aiset-settings-page-title'));
      final data = Theme.of(inside);
      expect(data.colorScheme.primary, hostPrimary,
          reason: 'the shell must NOT overwrite the host scheme with the '
              'token projection');
      expect(data.colorScheme.surface, hostSurface);
      expect(data.colorScheme, isNot(AisetTheme.defaultLight.toColorScheme()),
          reason: 'and the synthesized default is genuinely absent here');
      expect(data.brightness, Brightness.dark);
    });
  });
}
