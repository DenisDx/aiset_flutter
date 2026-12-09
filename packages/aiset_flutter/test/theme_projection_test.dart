import 'dart:math' as math;

import 'package:aiset_flutter/aiset_flutter.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

// Stage-4 slice S4g / T-91a: the contract of the standard-Material
// projection of `SPEC_.md` amendment 48.1, `AisetTheme.toColorScheme()` and
// `AisetTheme.toTextTheme()`. Both are PURE derivations: they read the
// token facets, answer a new value object, take no BuildContext, install no
// theme and touch no shared state. Consuming the projection (the shell
// installing it, the widgets painting from `Theme.of`) is T-91b, so nothing
// here asserts anything about rendering.
//
// The color literals below are written INDEPENDENTLY of
// `lib/src/theme/aiset_theme.dart` (the same external-anchor convention
// `theme_aiset_test.dart` uses for the amendment-47 palette), so a
// restyle that forgets the projection fails here instead of quietly
// diverging. The typography assertions deliberately do NOT pin shipped
// pixel sizes: `theme_aiset_test.dart` already pins the
// shipped facet values, and this file is about the MAPPING, so
// it derives expectations from the facet objects themselves.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // -- helpers ---------------------------------------------------------------

  const shipped = AisetTheme.fallback;

  /// The WCAG contrast ratio between [a] and [b], written to the spec
  /// again in this file (see the note above) and independent of
  /// `_onColor` in the lib.
  double contrast(Color a, Color b) {
    return (math.max(luminance(a), luminance(b)) + 0.05) /
        (math.min(luminance(a), luminance(b)) + 0.05);
  }

  /// Every non-null style of [theme], keyed by slot name. A `TextTheme`
  /// has no generic accessor, so the list is written out.
  Map<String, TextStyle?> slots(TextTheme theme) {
    return <String, TextStyle?>{
      'displayLarge': theme.displayLarge,
      'displayMedium': theme.displayMedium,
      'displaySmall': theme.displaySmall,
      'headlineLarge': theme.headlineLarge,
      'headlineMedium': theme.headlineMedium,
      'headlineSmall': theme.headlineSmall,
      'titleLarge': theme.titleLarge,
      'titleMedium': theme.titleMedium,
      'titleSmall': theme.titleSmall,
      'bodyLarge': theme.bodyLarge,
      'bodyMedium': theme.bodyMedium,
      'bodySmall': theme.bodySmall,
      'labelLarge': theme.labelLarge,
      'labelMedium': theme.labelMedium,
      'labelSmall': theme.labelSmall,
    };
  }

  // -- 1. toColorScheme: the shipped palette -------------------------------

  group('toColorScheme projects the shared color roles', () {
    final scheme = shipped.toColorScheme();

    test('the shared roles carry the palette tokens verbatim', () {
      expect(scheme.primary, const Color(0xFF1B57A8),
          reason: 'accentColor is the brand role of amendment 47');
      expect(scheme.secondary, const Color(0xFF1B57A8),
          reason: 'the token set has ONE brand color, so Material\'s '
              'second brand role gets the same one');
      expect(scheme.error, const Color(0xFFB3261E));
      expect(scheme.surface, const Color(0xFFF6F5F4),
          reason: 'the page the shell paints');
      expect(scheme.onSurface, const Color(0xFF1F1E1D),
          reason: 'primary text is the on-surface role');
      expect(scheme.onSurfaceVariant, const Color(0xFF5E5B59),
          reason: 'secondary text is the lower-emphasis foreground');
      expect(scheme.outline, const Color(0xFF8B8886),
          reason: 'the AA-boundary hairline is `outline`, not the '
              'decorative `outlineVariant`');
      expect(scheme.outlineVariant, const Color(0xFFA6A3A0),
          reason: 'the deliberately faint disabled tone is the decorative '
              'boundary weight — the only home Material 3 offers it');
      expect(scheme.brightness, Brightness.light,
          reason: 'a very light page is a light scheme');
    });

    test('the derived on-roles are the accessible extreme', () {
      // The palette has no foreground-on-brand token, so the
      // projection DERIVES it; the shipped fills happen to answer white.
      expect(scheme.onPrimary, Colors.white);
      expect(scheme.onSecondary, Colors.white);
      expect(scheme.onError, Colors.white);
      final pairs = <List<Color>>[
        <Color>[scheme.primary, scheme.onPrimary],
        <Color>[scheme.secondary, scheme.onSecondary],
        <Color>[scheme.error, scheme.onError],
        <Color>[scheme.surface, scheme.onSurface],
        <Color>[scheme.surface, scheme.onSurfaceVariant],
      ];
      for (final pair in pairs) {
        expect(contrast(pair[0], pair[1]), greaterThanOrEqualTo(4.5),
            reason: '${_hex(pair[0])} / ${_hex(pair[1])}: an on-role '
                'below AA is not a foreground');
      }
    });

    test('a derived on-role follows an inverted brand color, not a '
        'hardcoded white', () {
      // The whole reason `onPrimary` is derived instead of shipped: a host
      // that declares a light brand color through the amendment-47 token
      // vocabulary must not get white-on-light-brand text.
      final lightBrand = shipped.copyWith(
        colors: shipped.colors.copyWith(accent: const Color(0xFFFFE082)),
      );
      final darkBrand = shipped.copyWith(
        colors: shipped.colors.copyWith(accent: const Color(0xFF0D1B2A)),
      );
      expect(lightBrand.toColorScheme().onPrimary, Colors.black);
      expect(darkBrand.toColorScheme().onPrimary, Colors.white);
      expect(contrast(Color(0xFFFFE082), Colors.black),
          greaterThan(contrast(Color(0xFFFFE082), Colors.white)),
          reason: 'the expectation itself is the AA-choice rule');
    });

    test('brightness follows the page token', () {
      final nightPage = shipped.copyWith(
        colors: shipped.colors.copyWith(shellBackground: const Color(0xFF121212)),
      );
      expect(nightPage.toColorScheme().brightness, Brightness.dark);
      expect(nightPage.toColorScheme().surface, const Color(0xFF121212));
      expect(nightPage.toColorScheme().onSurface, const Color(0xFF1F1E1D),
          reason: 'the projection maps roles and never invents a '
              'second text color — a dark page needs a dark-set '
              'AisetColors, which is T-91b/T-91c territory');
    });

    test('the roles the token set says nothing about keep '
        'Material\'s documented fallbacks', () {
      // Pinning the deliberate SPARSITY: the projection fills exactly
      // the roles it has evidence for, so a later change
      // that starts fabricating a container ladder is visible here.
      expect(scheme.surfaceDim, scheme.surface);
      expect(scheme.surfaceBright, scheme.surface);
      expect(scheme.surfaceContainerLowest, scheme.surface);
      expect(scheme.surfaceContainerLow, scheme.surface);
      expect(scheme.surfaceContainer, scheme.surface);
      expect(scheme.surfaceContainerHigh, scheme.surface);
      expect(scheme.surfaceContainerHighest, scheme.surface);
      expect(scheme.surfaceTint, scheme.primary);
      expect(scheme.tertiary, scheme.secondary);
      expect(scheme.primaryContainer, scheme.primary);
      expect(scheme.onPrimaryContainer, scheme.onPrimary);
      expect(scheme.errorContainer, scheme.error);
      expect(scheme.onErrorContainer, scheme.onError);
      expect(scheme.inversePrimary, scheme.onPrimary);
      expect(scheme.shadow, const Color(0xFF000000));
      expect(scheme.scrim, const Color(0xFF000000));
    });

    test('the reveal flash is NOT projected anywhere: no Material 3 role '
        'inherits it', () {
      // A transient alpha highlight has no Material analogue
      // (`secondaryContainer` is a permanent fill), and amendment 48.1
      // keeps exactly this kind of role in `AisetTheme`. A regression here
      // would be a UI bug no test would otherwise catch.
      final highlight = shipped.colors.revealHighlight;
      final fills = <Color>[
        scheme.primary,
        scheme.onPrimary,
        scheme.primaryContainer,
        scheme.onPrimaryContainer,
        scheme.secondary,
        scheme.onSecondary,
        scheme.secondaryContainer,
        scheme.onSecondaryContainer,
        scheme.tertiary,
        scheme.error,
        scheme.onError,
        scheme.errorContainer,
        scheme.onErrorContainer,
        scheme.surface,
        scheme.onSurface,
        scheme.onSurfaceVariant,
        scheme.outline,
        scheme.outlineVariant,
        scheme.surfaceTint,
        scheme.inversePrimary,
      ];
      expect(fills, isNot(contains(highlight)));
    });

    test('the projection follows a CUSTOM palette, role-for-role', () {
      final host = shipped.copyWith(
        colors: shipped.colors.copyWith(
          accent: const Color(0xFF123456),
          error: const Color(0xFF654321),
          shellBackground: const Color(0xFFEDF0F2),
          fieldText: const Color(0xFF101418),
          secondaryText: const Color(0xFF424A52),
          border: const Color(0xFF6E7780),
          disabledText: const Color(0xFFAAB2B9),
        ),
      );
      final c = host.colors;
      final s = host.toColorScheme();
      expect(s.primary, c.accent);
      expect(s.secondary, c.accent);
      expect(s.error, c.error);
      expect(s.surface, c.shellBackground);
      expect(s.onSurface, c.fieldText);
      expect(s.onSurfaceVariant, c.secondaryText);
      expect(s.outline, c.border);
      expect(s.outlineVariant, c.disabledText);
      expect(s.brightness, Brightness.light,
          reason: 'the host page is still a light surface');
    });
  });

  // -- 1b. fromColorScheme: the EXACT inverse of the mapping above ---------
  //
  // `proposal_ui_update1.md` §11 (user decision 2026-12-09): the reverse
  // factory exists so the extension's OWN `colors` facet can be
  // scheme-derived. Its contract is that it is the projection
  // run backwards, so these tests state the law in terms of
  // `toColorScheme()` rather than restating color literals.
  // Nothing here renders: like the rest of this file it is a
  // pure-value contract (the paint side is pinned in
  // `theme_resolver_test.dart`).

  // Foreign schemes whose seven mapped roles are pairwise
  // DISTINCT (and distinct from both shipped revealHighlight defaults):
  // one shared hue would let a cross-wired inverse
  // (e.g. `accent ← onSurface`) pass by accident. The light and dark
  // cases differ only in `surface`, so each asserts its own page color.
  const foreignPrimary = Color(0xFF00A66C);
  const foreignError = Color(0xFFD70040);
  const foreignSurfaceLight = Color(0xFFFAF3E3);
  const foreignOnSurface = Color(0xFF16120E);
  const foreignOnSurfaceVariant = Color(0xFF5D5A53);
  const foreignOutline = Color(0xFF8D8880);
  const foreignOutlineVariant = Color(0xFFC6C0B7);
  const foreignSurfaceDark = Color(0xFF101215);

  final ColorScheme foreignLight = ColorScheme.light(
    primary: foreignPrimary,
    error: foreignError,
    surface: foreignSurfaceLight,
    onSurface: foreignOnSurface,
    onSurfaceVariant: foreignOnSurfaceVariant,
    outline: foreignOutline,
    outlineVariant: foreignOutlineVariant,
  );

  final ColorScheme foreignDark = ColorScheme.dark(
    primary: foreignPrimary,
    error: foreignError,
    surface: foreignSurfaceDark,
    onSurface: foreignOnSurface,
    onSurfaceVariant: foreignOnSurfaceVariant,
    outline: foreignOutline,
    outlineVariant: foreignOutlineVariant,
  );

  group('fromColorScheme is the inverse of toColorScheme', () {
    test('the inverse law: a shipped theme round-trips EXACTLY', () {
      final back =
          AisetTheme.fromColorScheme(AisetTheme.defaultLight.toColorScheme());
      final origin = AisetTheme.defaultLight.colors;

      // The seven roles toColorScheme maps.
      expect(back.colors.accent, origin.accent);
      expect(back.colors.error, origin.error);
      expect(back.colors.shellBackground, origin.shellBackground);
      expect(back.colors.fieldText, origin.fieldText);
      expect(back.colors.secondaryText, origin.secondaryText);
      expect(back.colors.border, origin.border);
      expect(back.colors.disabledText, origin.disabledText);
      // The one-way gap closes here by itself: the brightness
      // toColorScheme derived from the page token selects the SAME shipped
      // revealHighlight default defaultLight ships.
      expect(back.colors.revealHighlight, origin.revealHighlight);
      // Stronger than the eight bullets: AisetColors.== is total over
      // the facet, so this IS "every color role came back".
      expect(back.colors, origin);
    });

    test('the inverse law holds for the shipped DARK palette too', () {
      final back =
          AisetTheme.fromColorScheme(AisetTheme.defaultDark.toColorScheme());
      expect(back.colors, AisetTheme.defaultDark.colors,
          reason: 'the dark page is dark, so the brightness pick '
              'answers AisetColors.dark() and even the unprojected '
              'revealHighlight survives the round trip');
    });

    test('a FOREIGN scheme maps role-for-role, light and dark', () {
      void expectRoles(AisetColors c) {
        expect(c.accent, foreignPrimary);
        expect(c.error, foreignError);
        expect(c.fieldText, foreignOnSurface);
        expect(c.secondaryText, foreignOnSurfaceVariant);
        expect(c.border, foreignOutline);
        expect(c.disabledText, foreignOutlineVariant);
      }

      final light = AisetTheme.fromColorScheme(foreignLight).colors;
      final dark = AisetTheme.fromColorScheme(foreignDark).colors;
      expectRoles(light);
      expectRoles(dark);
      expect(light.shellBackground, foreignSurfaceLight);
      expect(dark.shellBackground, foreignSurfaceDark,
          reason: 'each brightness case carries its own surface, so a '
              'cross-wired inverse could not pass both');
    });

    test('the unprojected roles are NOT invented from a container',
        () {
      // §11 forbids guessing revealHighlight from secondaryContainer
      // (or any other role): toColorScheme documents that ColorScheme
      // has no analogue for it, and the round-trip law above holds
      // exactly BECAUSE the default is honest rather than derived.
      final light = AisetTheme.fromColorScheme(foreignLight).colors;
      final dark = AisetTheme.fromColorScheme(foreignDark).colors;
      expect(light.revealHighlight, const AisetColors().revealHighlight);
      expect(dark.revealHighlight, const AisetColors.dark().revealHighlight);
      expect(light.revealHighlight,
          isNot(foreignLight.secondaryContainer),
          reason: 'non-vacuity: the shipped default and the container role '
              'really differ, so the pin above distinguishes them');
      expect(light.revealHighlight, isNot(dark.revealHighlight),
          reason: 'and the two brightness defaults differ, so the pick '
              'below cannot pass by ignoring brightness');
    });

    test('an explicit revealHighlight overrides either default', () {
      const explicit = Color(0xFF123456);
      for (final scheme in [foreignLight, foreignDark]) {
        final c = AisetTheme.fromColorScheme(scheme,
                revealHighlight: explicit)
            .colors;
        expect(c.revealHighlight, explicit,
            reason: 'the caller names the one role ColorScheme cannot carry');
        expect(c.revealHighlight,
            isNot(AisetTheme.fromColorScheme(scheme).colors.revealHighlight));
        // The override must not disturb the seven mapped roles.
        expect(c.accent, foreignPrimary);
        expect(c.fieldText, foreignOnSurface);
      }
    });

    test('the five non-color facets stay at the shipped fallbacks', () {
      // A ColorScheme carries no font, geometry, density or motion, so
      // fromColorScheme says nothing about them: customization remains
      // copyWith territory (documented on the factory).
      final back = AisetTheme.fromColorScheme(foreignDark);
      expect(back.typography, same(AisetTheme.fallbackTypography));
      expect(back.spacing, same(AisetTheme.fallbackSpacing));
      expect(back.radii, same(AisetTheme.fallbackRadii));
      expect(back.density, same(AisetTheme.fallbackDensity));
      expect(back.motion, same(AisetTheme.fallbackMotion));
      expect(back.colors, isNot(AisetTheme.fallbackColors),
          reason: 'non-vacuity: colors DID change, so the five pins above '
              'are "untouched", not "nothing happened"');
    });

    test('fromThemeData agrees with fromColorScheme(data.colorScheme)',
        () {
      final data = ThemeData(colorScheme: foreignLight);
      final viaData = AisetTheme.fromThemeData(data);
      final viaScheme =
          AisetTheme.fromColorScheme(data.colorScheme);
      expect(viaData, viaScheme);
      expect(viaData.colors, viaScheme.colors);
      // ThemeData's other fields are irrelevant to the factory: the
      // host's text theme and its own extensions neither enter nor are
      // touched by the result.
      final busy = ThemeData(
        colorScheme: foreignLight,
        textTheme: const TextTheme(titleLarge: TextStyle(fontSize: 99)),
        extensions: const [AisetTheme.defaultDark],
      );
      expect(AisetTheme.fromThemeData(busy), viaScheme);
      expect(
          AisetTheme.fromThemeData(data, revealHighlight: const Color(0x01FFFFFF))
              .colors
              .revealHighlight,
          const Color(0x01FFFFFF),
          reason: 'the sugar forwards the named argument');
    });

    test('the factory is pure: equal schemes answer equal themes and change '
        'nothing', () {
      final scheme = AisetTheme.defaultLight.toColorScheme();
      final before = AisetTheme.defaultLight.toColorScheme();
      final first = AisetTheme.fromColorScheme(scheme);
      final second = AisetTheme.fromColorScheme(scheme);
      expect(first, second);
      expect(first.colors, second.colors);
      expect(AisetTheme.defaultLight.toColorScheme(), before,
          reason: 'building a theme FROM a scheme must not bend the '
              'projection that produced it');
    });
  });

  // -- 2. toTextTheme: the typography facet --------------------------------

  group('toTextTheme projects the seven shapes onto the fifteen slots', () {
    final text = shipped.toTextTheme();
    const t = AisetTypography.fallback;

    test('every slot is answered, so a standard widget\'s '
        '`textTheme.X!` never throws', () {
      final filled = slots(text);
      expect(filled.keys, hasLength(15));
      for (final entry in filled.entries) {
        expect(entry.value, isNotNull, reason: '${entry.key} is left null');
      }
    });

    test('the role mapping is the documented one', () {
      expect(text.titleLarge, same(t.title));
      expect(text.titleMedium, same(t.sectionHeader));
      expect(text.titleSmall, same(t.captionEmphasized));
      expect(text.bodyLarge, same(t.field));
      expect(text.bodyMedium, same(t.caption));
      expect(text.bodySmall, same(t.label));
      expect(text.labelLarge, same(t.control));
      expect(text.labelMedium, same(t.caption));
      expect(text.labelSmall, same(t.label));
      for (final hero in <TextStyle?>[
        text.displayLarge,
        text.displayMedium,
        text.displaySmall,
        text.headlineLarge,
        text.headlineMedium,
        text.headlineSmall,
      ]) {
        expect(hero, same(t.title),
            reason: 'the token vocabulary stops at `title`: the display/'
                'headline tiers get the top token rather than an '
                'invented size');
      }
    });

    test('the projected shapes keep the shipped hierarchy sizes', () {
      // Sizes ARE derived from the facet here, not restated as
      // literals: what this pins is that the ORDER of roles
      // survives the projection (heading >= field >= control
      // >= caption >= label), which is the point of the mapping.
      double size(TextStyle? s) => s!.fontSize!;
      expect(size(text.titleLarge), greaterThan(size(text.bodyLarge)),
          reason: 'a row heading stands above a field');
      expect(size(text.bodyLarge), greaterThanOrEqualTo(size(text.titleMedium)),
          reason: 'the field size is the base of the scale');
      expect(size(text.titleMedium), greaterThanOrEqualTo(size(text.bodyMedium)),
          reason: 'a panel header is not smaller than a caption');
      expect(size(text.bodyMedium), greaterThan(size(text.bodySmall)));
      expect(size(text.labelLarge), greaterThanOrEqualTo(size(text.bodySmall)),
          reason: 'a button label is not smaller than the smallest line');
      expect(size(text.titleLarge), greaterThan(0),
          reason: 'every shape carries a size of its own (S4f): a '
              'size-less slot is what leaked the framework\'s 48 px error '
              'style into the UI');
      for (final entry in slots(text).entries) {
        expect(entry.value!.fontSize, isNotNull,
            reason: '${entry.key} ships no size');
      }
    });

    test('the projected styles stay color-less, as the facet rule says', () {
      for (final entry in slots(text).entries) {
        expect(entry.value!.color, isNull,
            reason: '${entry.key} bakes a foreground: the use site '
                'tints a shape with an AisetColors role, and a color here '
                'would outrank both that and the ambient DefaultTextStyle');
      }
    });

    test('the projection follows a CUSTOM typography facet', () {
      final host = shipped.copyWith(
        typography: t.copyWith(
          title: const TextStyle(fontSize: 33, fontWeight: FontWeight.w900),
          label: const TextStyle(fontSize: 7, letterSpacing: 2),
        ),
      );
      final projected = host.toTextTheme();
      expect(projected.titleLarge!.fontSize, 33);
      expect(projected.titleLarge!.fontWeight, FontWeight.w900);
      expect(projected.headlineSmall!.fontSize, 33,
          reason: 'the hero tiers follow the same token');
      expect(projected.bodySmall!.fontSize, 7);
      expect(projected.bodySmall!.letterSpacing, 2,
          reason: 'the projection carries the whole shape, not only size');
      expect(projected.labelSmall!.fontSize, 7);
      expect(projected.bodyLarge!.fontSize, t.field.fontSize,
          reason: 'untouched shapes keep the base facet');
    });
  });

  // -- 3. purity: no side effects -----------------------------------

  group('both projections are pure', () {
    test('repeated calls answer equal values and answer again after '
        'a theme differs', () {
      final first = shipped.toColorScheme();
      final again = shipped.toColorScheme();
      expect(again, equals(first));
      expect(identical(again, first), isFalse,
          reason: 'a fresh value object, not shared mutable state');

      final textFirst = shipped.toTextTheme();
      final textAgain = shipped.toTextTheme();
      expect(textAgain, equals(textFirst));
      expect(identical(textAgain, textFirst), isFalse);

      // Reading one theme does not bias the next: a hidden cache or
      // a mutated facet would show up here.
      expect(shipped.toColorScheme(), equals(first),
          reason: 'still equal after other calls interleaved');
      const other = AisetTheme();
      expect(other.toColorScheme(), equals(shipped.toColorScheme()),
          reason: 'the shipped default themes are the same tokens');
    });

    test('the theme object is untouched by projecting it', () {
      const before = AisetTheme();
      final colors = before.colors;
      final typography = before.typography;
      final scheme = before.toColorScheme();
      final text = before.toTextTheme();

      expect(before.colors, same(colors),
          reason: 'the facet instance is not replaced or copied');
      expect(before.typography, same(typography));
      expect(before, equals(AisetTheme.fallback),
          reason: 'the umbrella still equals the shipped default');
      expect(before.toColorScheme(), equals(scheme));
      expect(before.toTextTheme(), equals(text));
      expect(before.colors.shellBackground, before.toColorScheme().surface,
          reason: 'the scheme reads the token, it does not move it');
    });

    test('a projection of one theme is not affected by another '
        'theme\'s projection', () {
      final a = shipped.copyWith(
        colors: shipped.colors.copyWith(accent: const Color(0xFF0000FF)),
      );
      final b = shipped.copyWith(
        colors: shipped.colors.copyWith(accent: const Color(0xFF00FF00)),
      );
      final schemeA = a.toColorScheme();
      final schemeB = b.toColorScheme();
      expect(schemeA.primary, const Color(0xFF0000FF));
      expect(schemeB.primary, const Color(0xFF00FF00));
      expect(a.toColorScheme(), equals(schemeA),
          reason: 'interleaving the second call changed nothing');
      expect(
          a.toTextTheme(), equals(b.toTextTheme()),
          reason: 'the color-only variants share the shipped typography');
    });

    test('neither projection needs a BuildContext, a Theme or a '
        'MaterialApp ancestor', () {
      // Amendment 16\'s bare-render rule applies to the
      // projection too: it is plain data over plain data, so it is
      // callable before any widget tree exists — which
      // is exactly how T-91b will be able to feed it to `ThemeData`.
      const theme = AisetTheme();
      expect(() => theme.toColorScheme(), returnsNormally);
      expect(() => theme.toTextTheme(), returnsNormally);
      expect(theme.toColorScheme().surface, const Color(0xFFF6F5F4));
    });
  });
}

/// The WCAG 2.x relative luminance of [color]'s sRGB channels,
/// written to the spec here and independent of the lib.
double luminance(Color color) {
  double lin(double v) => v <= 0.04045
      ? v / 12.92
      : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
  return 0.2126 * lin(color.r) + 0.7152 * lin(color.g) + 0.0722 * lin(color.b);
}

/// `#RRGGBB`, for a readable failure reason.
String _hex(Color color) {
  String two(double channel) =>
      (channel * 255).round().clamp(0, 255).toRadixString(16).padLeft(2, '0');
  return '#${two(color.r)}${two(color.g)}${two(color.b)}';
}
