import 'dart:math' as math;

import 'package:aiset_core/aiset_core.dart' show AisetOperation, AisetOperationKind;
import 'package:aiset_flutter/aiset_flutter.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_utils/render_fixtures.dart';

// The two backgrounds a default-palette token has to survive:
// the shipped page, and white — what shows through an
// UNFILLED field or chip when a host puts the editor on a white
// `Scaffold`/`Material`. Written independently of the lib, as
// an external anchor for the contrast group.
const Color _fallbackPage = Color(0xFFF6F5F4);
const Color _whiteSurface = Color(0xFFFFFFFF);

// Stage-3 slice 3e-ii, the `AisetTheme` token layer (`SPEC.md`
// amendment 20) on its own terms. The 85 migrated widget tests
// already prove the widgets read the tokens faithfully; what they
// cannot pin is the contract of the token API:
//
//  1. `AisetTheme.of` on a bare context (no MaterialApp, no Theme —
//     amendment 16) answers the shipped defaults, and those defaults
//     ARE the redesigned `SPEC_.md` amendment 47 literal set of
//     `src/theme/aiset_theme.dart`. (They used to be the CLOSED
//     `DECISION(interim-palette)` literals of
//     `src/widgets/editor_rows.dart`; amendment 47's "the default
//     style must actually look designed" replaced those
//     VALUES, roles and structure intact.) The theme
//     file's "the shipped values" block names and justifies
//     every value; the literals below are written independently
//     here, so a future restyle fails this test instead of silently
//     re-tinting the editor — and the contrast group at the end
//     is what says a restyle may not quietly drop below WCAG AA;
//  2. a host-registered custom token reaches the rendered pixels;
//  3. the merge precedence of `of`: a directly registered facet
//     REPLACES the umbrella's member of that category wholesale (the
//     merge is per-FACET, not per-token); untouched categories keep
//     the umbrella;
//  4. `themeDataWith` changes ONLY the extension map of the host's
//     own ThemeData (amendment 20: integrate, never overwrite);
//  5. a theme swap is pure presentation: the SAME controller object
//     keeps the SAME staged operation instance (amendment 18).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // -- helpers (the 3b/3c/3d conventions) --------------------------------------

  void setStage(WidgetTester tester) {
    tester.view.physicalSize = const Size(1200, 4000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  /// The bare-context fixture: a [Builder] pumped with NO ancestor at
  /// all — the exact amendment-16 bare tree (no MaterialApp, no
  /// Theme, no router).
  Future<BuildContext> pumpBareContext(WidgetTester tester) async {
    setStage(tester);
    late BuildContext context;
    await tester.pumpWidget(Builder(builder: (c) {
      context = c;
      return const SizedBox.shrink();
    }));
    return context;
  }

  // -- 1. the bare tree answers the shipped defaults ----------------------------

  testWidgets('AisetTheme.of on a bare context returns the fallback set — '
      'every token equals the redesigned literal it ships',
      (tester) async {
    final context = await pumpBareContext(tester);
    final theme = AisetTheme.of(context);
    expect(tester.takeException(), isNull,
        reason: 'the bare lookup must never throw');

    // The umbrella fallback; defaultLight IS that same set today.
    expect(theme, equals(AisetTheme.fallback));
    expect(AisetTheme.defaultLight, equals(AisetTheme.fallback));

    // Colors: the amendment-47 redesign of the
    // `DECISION(interim-palette)` roles of editor_rows. The
    // reasons quote the interim value each role replaced;
    // `lib/src/theme/aiset_theme.dart` states why the new
    // one ships.
    expect(theme.colors, equals(AisetColors.fallback));
    expect(theme.colors.error, const Color(0xFFB3261E),
        reason: 'was interim `_kError` 0xFFB00020');
    expect(theme.colors.secondaryText, const Color(0xFF5E5B59),
        reason: 'was interim `_kDim` 0xFF797775');
    expect(theme.colors.disabledText, const Color(0xFFA6A3A0),
        reason: 'was interim `_kFaint` 0xFFA19F9D');
    expect(theme.colors.border, const Color(0xFF8B8886),
        reason: 'was interim `_kBorder` 0xFFC8C6C5');
    expect(theme.colors.fieldText, const Color(0xFF1F1E1D),
        reason: 'was interim `_kFieldText` 0xFF323130');
    expect(theme.colors.revealHighlight, const Color(0x80D97C06),
        reason: 'was interim `_kHighlight` 0x33F2C200');
    expect(theme.colors.shellBackground, const Color(0xFFF6F5F4),
        reason: 'was white: the shell page background added by 3e-ii');
    // S4a added the role; the redesign gave it its value.
    expect(theme.colors.accent, const Color(0xFF1B57A8),
        reason: 'the amendment-47 accent role, no paint site yet');

    // Typography: the shipped shapes; a shape carries NO color.
    // The redesign moved exactly one size-free knob, the title
    // weight; every other shape is byte-identical to the
    // interim one.
    expect(theme.typography, equals(AisetTypography.fallback));
    // S4f: `title` gained an explicit `fontSize: 16` (shape-only
    // re-pin). A size-less shape inherits the tree
    // default, and under `MaterialApp` that default is Flutter's
    // private `_errorTextStyle` at 48 px — amendment 48.1 rules the
    // fallback out, so every shape now names its own size.
    expect(theme.typography.title,
        const TextStyle(fontSize: 16, fontWeight: FontWeight.w700));
    expect(theme.typography.title.color, isNull,
        reason: 'a shape carries NO color; the use site tints it '
            '(since S4f the use sites name `fieldText` explicitly '
            'instead of inheriting the host DefaultTextStyle)');
    expect(theme.typography.caption, const TextStyle(fontSize: 12));
    expect(theme.typography.captionEmphasized,
        const TextStyle(fontSize: 12, fontWeight: FontWeight.w600));
    expect(theme.typography.label, const TextStyle(fontSize: 11));
    expect(theme.typography.field, const TextStyle(fontSize: 14));
    expect(theme.typography.control, const TextStyle(fontSize: 13));
    expect(theme.typography.sectionHeader,
        const TextStyle(fontWeight: FontWeight.w600, fontSize: 13));

    // Spacing: the interim paddings, gaps and box sizes — the
    // redesign moved no spacing at all.
    expect(theme.spacing, equals(AisetSpacing.fallback));
    expect(theme.spacing.indent, 22.0, reason: 'interim `22.0 * depth`');
    expect(theme.spacing.edge, 8.0);
    expect(theme.spacing.inset, 12.0);
    expect(theme.spacing.gutter, 16.0);
    expect(theme.spacing.fieldWidth, 240.0);
    expect(theme.spacing.fieldHeight, 30.0);
    expect(theme.spacing.toggleSlot, 26.0);

    // Radii (redesigned), density (unchanged), motion (flash
    // redesigned).
    expect(theme.radii, equals(AisetRadii.fallback));
    expect(theme.radii.chip, 4.0, reason: 'was `BorderRadius.circular(3)`');
    expect(theme.radii.button, 8.0, reason: 'was `BorderRadius.circular(4)`');
    expect(theme.radii.borderWidth, 0.5, reason: 'the amendment-20 hairline');
    expect(theme.density, equals(AisetDensity.fallback));
    expect(theme.density.rowVertical, 4.0,
        reason: 'comfortable stays, and `AisetDensityLevel` expresses it');
    expect(theme.density.rowHorizontal, 8.0);
    expect(theme.motion, equals(AisetMotion.fallback));
    expect(theme.motion.revealHighlight, const Duration(milliseconds: 200),
        reason: 'the redesigned flash; the interim `_reveal` used 1200 ms');
    expect(theme.motion.themeFade, kThemeAnimationDuration);
  });

  // -- 2. a registered custom token reaches the rendered pixels ------------------

  testWidgets('a Theme registering a custom AisetTheme changes the '
      'rendered page background', (tester) async {
    setStage(tester);
    final controller = await openRenderController();
    const customPage = Color(0xFF102030);
    await tester.pumpWidget(Theme(
      data: AisetTheme.themeDataWith(
        ThemeData.fallback(),
        theme: AisetTheme(
            colors: AisetColors.fallback
                .copyWith(shellBackground: customPage)),
      ),
      child: AisetSettingsPage(controller: controller),
    ));
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(_pageBackground(tester), customPage,
        reason: 'the shell paints the registered shellBackground token');

    // The SAME tree without the registration keeps the shipped
    // page: the override is opt-in per scope.
    await tester.pumpWidget(AisetSettingsPage(controller: controller));
    await tester.pump();
    expect(_pageBackground(tester), const Color(0xFFF6F5F4));
  });

  // -- 3. the merge precedence of `of` --------------------------------------------

  testWidgets('of merges per-facet: a directly registered facet replaces '
      'the umbrella member of that category; untouched categories keep the '
      'umbrella', (tester) async {
    setStage(tester);
    const customBorder = Color(0xFF010203); // in the direct facet
    const customField = Color(0xFF040506); // in the umbrella's colors
    late BuildContext context;
    await tester.pumpWidget(Theme(
      data: ThemeData(
        extensions: <ThemeExtension<dynamic>>[
          AisetTheme(
              colors:
                  AisetColors.fallback.copyWith(fieldText: customField)),
          AisetColors.fallback.copyWith(border: customBorder),
        ],
      ),
      child: Builder(builder: (c) {
        context = c;
        return const SizedBox.shrink();
      }),
    ));
    final merged = AisetTheme.of(context);
    expect(merged.colors.border, customBorder,
        reason: 'the directly registered facet wins over the umbrella');
    expect(merged.colors.fieldText, const Color(0xFF1F1E1D),
        reason: 'the facet-to-facet replacement is WHOLESALE: the winning '
            'AisetColors replaces the umbrella colors entirely, so the '
            'fieldText the umbrella carried never shows (the pin is the '
            'shipped redesign default)');
    expect(merged.spacing, AisetSpacing.fallback,
        reason: 'the untouched categories still come from the umbrella');
    expect(merged.typography, AisetTypography.fallback);
    expect(merged.density, AisetDensity.fallback);
  });

  // -- 4. themeDataWith changes nothing but the extension map ---------------------

  testWidgets('themeDataWith registers the umbrella and all six facets and '
      'leaves the host ThemeData otherwise untouched', (tester) async {
    final host = ThemeData(
      brightness: Brightness.dark,
      primaryColor: Colors.teal,
      extensions: const <ThemeExtension<dynamic>>[_HostMarker()],
    );
    final custom = AisetTheme(
        colors: AisetColors.fallback
            .copyWith(border: const Color(0xFF424242)));
    final derived = AisetTheme.themeDataWith(host, theme: custom);

    // Only the extension map moved.
    expect(derived.brightness, Brightness.dark);
    expect(derived.primaryColor, Colors.teal);
    expect(derived.textTheme, host.textTheme);
    expect(derived.extensions[_HostMarker], isNotNull,
        reason: 'the host extension survives');

    // Umbrella + every facet of the given theme are registered.
    expect(derived.extensions[AisetTheme], custom);
    expect(derived.extensions[AisetColors], custom.colors);
    expect(derived.extensions[AisetTypography], AisetTypography.fallback);
    expect(derived.extensions[AisetSpacing], AisetSpacing.fallback);
    expect(derived.extensions[AisetRadii], AisetRadii.fallback);
    expect(derived.extensions[AisetDensity], AisetDensity.fallback);
    expect(derived.extensions[AisetMotion], AisetMotion.fallback);

    // The default theme is the shipped light set.
    expect(AisetTheme.themeDataWith(host).extensions[AisetTheme],
        AisetTheme.defaultLight);
  });

  // -- 5. a theme swap is pure presentation ----------------------------------------

  testWidgets('swapping the theme does not touch the controller: the same '
      'instance keeps the same staged draft', (tester) async {
    setStage(tester);
    final controller = await openRenderController();
    const op = AisetOperation(
        kind: AisetOperationKind.set, path: '/ui/volume', valueText: '7');
    await controller.stageOperation(op);

    await tester.pumpWidget(AisetSettingsPage(controller: controller));
    await tester.pump();
    expect(
        tester.widget<AisetSettingsPage>(find.byType(AisetSettingsPage)).controller,
        same(controller),
        reason: 'the page renders the host-owned controller, never its own '
            '(amendment 18)');

    // Swap the appearance mid-session.
    await tester.pumpWidget(Theme(
      data: AisetTheme.themeDataWith(
        ThemeData.fallback(),
        theme: AisetTheme(
            colors: AisetColors.fallback
                .copyWith(shellBackground: const Color(0xFFABCDEF))),
      ),
      child: AisetSettingsPage(controller: controller),
    ));
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(_pageBackground(tester), const Color(0xFFABCDEF),
        reason: 'the swap actually re-rendered');
    expect(
        tester.widget<AisetSettingsPage>(find.byType(AisetSettingsPage)).controller,
        same(controller));
    expect(controller.stagedOperations.single, same(op),
        reason: 'the staged list still holds the SAME operation object');
    expect(controller.stagedOperations.single.valueText, '7');
    expect(controller.isDirty, isTrue);
    expect(controller.isDisposed, isFalse);
  });

  // -- 6. value semantics of the facets ---------------------------------------------

  test('facets are value objects: partial copyWith, per-facet equality, '
      'snapping duration lerp, the ready compact density', () {
    const a = AisetColors();
    expect(a, equals(const AisetColors()));
    expect(a.copyWith(border: const Color(0xFF111111)).border,
        const Color(0xFF111111));
    expect(a.copyWith(border: const Color(0xFF111111)).error, a.error,
        reason: 'copyWith is partial');
    expect(a.copyWith(border: const Color(0xFF111111)), isNot(equals(a)));

    const t = AisetTheme();
    expect(t.lerp(null, 0.5), same(t));
    expect(t.copyWith(spacing: AisetSpacing.fallback), equals(t),
        reason: 'a same-valued facet keeps equality');
    expect(t.copyWith(density: const AisetDensity.compact()), isNot(equals(t)));
    expect(t.copyWith(density: const AisetDensity.compact()).hashCode,
        isNot(equals(t.hashCode)),
        reason: 'the umbrella hash covers every facet');
    expect(t.colors.lerp(null, 0.3), same(t.colors));

    final faded = AisetColors.fallback
        .copyWith(shellBackground: const Color(0xFF000000));
    expect(faded.lerp(AisetColors.fallback, 0.0).shellBackground,
        const Color(0xFF000000), reason: 't == 0 keeps `this`');
    expect(AisetColors.fallback.lerp(faded, 1.0).shellBackground,
        const Color(0xFF000000), reason: 't == 1 reaches the other set');

    // Durations do not interpolate: the midpoint flips (AisetMotion.lerp).
    final slower = AisetMotion.fallback
        .copyWith(revealHighlight: const Duration(seconds: 9));
    expect(AisetMotion.fallback.lerp(slower, 0.25).revealHighlight,
        const Duration(milliseconds: 200),
        reason: 'the shipped flash length, pinned against a 9 s '
            'variant that is distinguishably different either way');
    expect(AisetMotion.fallback.lerp(slower, 0.75).revealHighlight,
        const Duration(seconds: 9));

    expect(const AisetDensity.compact().rowVertical, 2.0);
    expect(const AisetDensity.compact().rowHorizontal, 8.0);
  });

  // -- 7. the default palette's contrast ------------------------------------

  group('the shipped palette meets WCAG AA', () {
    const shipped = AisetTheme.fallback;
    // The amendment-47 requirement: "the default style
    // must actually look designed" and "contrast ratios meet
    // WCAG AA for text". The golden test above pins WHICH
    // pixels ship; this group pins WHY they ship, so
    // the next restyle has to clear the same bar instead
    // of quietly dropping below it.
    //
    // The two backgrounds a token can sit on:
    // `shipped.colors.shellBackground`, and white. White is
    // in the set because an inline field or a chip
    // paints NO fill (the facet model has no field-surface
    // token), so whatever is behind the widget shows through
    // a host's white `Scaffold` just as it shows the page under a
    // bare tree. A token must clear its bar on BOTH.
    const backgrounds = <Color>[_fallbackPage, _whiteSurface];

    // NOTE the WCAG bars below are the AA text bar
    // (4.5), the UI-boundary bar (3.0) and the deliberate
    // 1.5 floor for the transient reveal flash. The
    // checks are written independently of
    // `lib/src/theme/aiset_theme.dart`'s rationale comment:
    // that comment CLAIMS the ratios, this group proves them.
    test('text roles clear 4.5:1 on every background', () {
      for (final role in <String, Color>{
        'fieldText': shipped.colors.fieldText,
        'secondaryText': shipped.colors.secondaryText,
        'accent': shipped.colors.accent,
        'error': shipped.colors.error,
      }.entries) {
        for (final bg in backgrounds) {
          expect(contrastRatio(role.value, bg),
              greaterThanOrEqualTo(4.5),
              reason: '${role.key} on ${_hex(bg)} must be readable '
                  'at WCAG AA (amendment 47)');
        }
      }
    });

    test('the border is a visible boundary: >= 3:1 on '
        'every background', () {
      for (final bg in backgrounds) {
        expect(contrastRatio(shipped.colors.border, bg),
            greaterThanOrEqualTo(3.0),
            reason: 'the hairline that separates rows and outlines '
                'fields must read as an edge (amendment 20 counts '
                'it as a border); the interim #C8C6C5 managed only '
                '1.56:1 on the page, which is why the old UI looked flat');
      }
    });

    test('the reveal flash is visible against the surface '
        'behind it: >= 1.5:1 once composited', () {
      for (final bg in backgrounds) {
        expect(contrastRatio(_composite(shipped.colors.revealHighlight, bg), bg),
            greaterThanOrEqualTo(1.5),
            reason: 'a highlight the eye cannot follow is not an '
                'affordance; the floor is below the 3:1 UI bar on '
                'purpose because the flash is transient AND because the '
                'text over it stays AA-readable, checked below');
      }
    });

    test('primary text stays AA-readable ON the flash', () {
      for (final bg in backgrounds) {
        final flash = _composite(shipped.colors.revealHighlight, bg);
        expect(contrastRatio(shipped.colors.fieldText, flash),
            greaterThanOrEqualTo(4.5),
            reason: 'the flash must never wash out the value it '
                'is pointing at');
      }
    });

    test('`disabledText` is the ONE deliberate AA exception', () {
      // WCAG 1.4.3 exempts inactive components, and a disabled
      // affordance has to LOOK disabled — that is its whole
      // signal. This pin exists so the exemption stays a
      // documented decision and never becomes an accident: the
      // role must stay a light gray (below the text bar) and
      // must still be perceivable (above 2:1).
      for (final bg in backgrounds) {
        final ratio = contrastRatio(shipped.colors.disabledText, bg);
        expect(ratio, lessThan(4.5),
            reason: '${_hex(bg)}: at or above the text bar the role '
                'would no longer read as disabled');
        expect(ratio, greaterThanOrEqualTo(2.0),
            reason: '${_hex(bg)}: still perceivable');
      }
    });

    test('the page itself is a soft, non-glaring light neutral', () {
      // Amendment 47 asks for a "very light neutral (not pure
      // white)" page. The page's relative
      // luminance puts it in the very-light band without
      // reaching white, and the two surfaces the group
      // checks against really are different colors.
      final pageLum = relativeLuminance(_fallbackPage);
      expect(pageLum, greaterThan(0.85),
          reason: 'the page must stay a very light surface so dark text '
              'carries the whole hierarchy');
      expect(pageLum, lessThan(0.98),
          reason: 'and must not be pure white — the point of the '
              'redesign is that a full panel of settings stops glaring');
      expect(shipped.colors.shellBackground, isNot(equals(_whiteSurface)),
          reason: 'the shipped page is not white');
    });

    test('the palette keeps a lightness ladder: text darkest, then '
        'secondary, then border, then disabled lightest', () {
      // The hierarchy the amendment asks for, as a
      // relation rather than as eight absolute numbers: a later
      // restyle may retune any one of them but may not flatten
      // the levels into each other. Luminance ASCENDS down the
      // ladder (a darker role has a LOWER luminance).
      final text = relativeLuminance(shipped.colors.fieldText);
      final secondary = relativeLuminance(shipped.colors.secondaryText);
      final border = relativeLuminance(shipped.colors.border);
      final disabled = relativeLuminance(shipped.colors.disabledText);
      expect(text, lessThan(secondary),
          reason: 'primary text is the darkest role');
      expect(secondary, lessThan(border),
          reason: 'secondary text still beats a hairline');
      expect(border, lessThan(disabled),
          reason: 'a disabled affordance is the faintest thing on screen');
    });
  });
}

// -- the WCAG 2.x contrast helpers -------------------------------------
//
// Written to the spec here, NOT copied from the library: a
// barrier that reused the thing it guards would not
// guard anything. Both work on the color's own sRGB
// channels, which is what `Color` stores on
// Flutter 3.47 (`.r`/`.g`/`.b`/`.a` are 0..1 doubles).

/// The WCAG relative luminance of [color]'s
/// sRGB channels: `0.2126R + 0.7152G + 0.0722B` over the
/// linearized channels. Alpha is ignored — pass an
/// opaque or already-composited color.
double relativeLuminance(Color color) {
  return 0.2126 * _linearize(color.r) +
      0.7152 * _linearize(color.g) +
      0.0722 * _linearize(color.b);
}

/// The WCAG contrast ratio between [a] and [b]:
/// `(Lbrighter + 0.05) / (Ldarker + 0.05)`, i.e. 1.0 for equal
/// colors and 21.0 for black on white. Alpha is ignored.
double contrastRatio(Color a, Color b) {
  final la = relativeLuminance(a);
  final lb = relativeLuminance(b);
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
}

/// [overlay] onto [underlying] as source-over at [overlay]'s own
/// alpha, i.e. what the eye actually sees. An
/// opaque overlay is returned unchanged; the alpha
/// is never premultiplied twice because the
/// result's alpha is dropped (the composited color is opaque).
Color _composite(Color overlay, Color underlying) {
  final a = overlay.a;
  if (a == 1.0) return overlay;
  double mix(double top, double bottom) => a * top + (1 - a) * bottom;
  return Color.fromRGBO(
    (mix(overlay.r, underlying.r) * 255).round(),
    (mix(overlay.g, underlying.g) * 255).round(),
    (mix(overlay.b, underlying.b) * 255).round(),
    1.0,
  );
}

/// The WCAG sRGB channel linearization. The 0.04045 knee is the
/// current WCAG 2.x definition; the legacy 0.03928 gives the same
/// verdicts for this palette (checked).
double _linearize(double channel) {
  return channel <= 0.04045
      ? channel / 12.92
      : math.pow((channel + 0.055) / 1.055, 2.4).toDouble();
}

/// `#RRGGBB`, for a readable failure reason.
String _hex(Color color) {
  String two(double channel) =>
      (channel * 255).round().clamp(0, 255).toRadixString(16).padLeft(2, '0');
  return '#${two(color.r)}${two(color.g)}${two(color.b)}';
}

/// The [DecoratedBox] color the page paints behind its body — the
/// nearest DecoratedBox ancestor of the page's own Column key.
Color _pageBackground(WidgetTester tester) {
  final decorated = tester.widget<DecoratedBox>(find
      .ancestor(
          of: find.byKey(const ValueKey<String>('aiset-settings-page')),
          matching: find.byType(DecoratedBox))
      .first);
  return (decorated.decoration as BoxDecoration).color!;
}

/// A host-defined extension [AisetTheme.themeDataWith] must preserve.
class _HostMarker extends ThemeExtension<_HostMarker> {
  const _HostMarker();

  @override
  _HostMarker copyWith() => this;

  @override
  _HostMarker lerp(covariant _HostMarker? other, double t) => this;
}
