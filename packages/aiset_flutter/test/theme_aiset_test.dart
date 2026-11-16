import 'package:aiset_core/aiset_core.dart' show AisetOperation, AisetOperationKind;
import 'package:aiset_flutter/aiset_flutter.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_utils/render_fixtures.dart';

// Stage-3 slice 3e-ii, the `AisetTheme` token layer (`SPEC.md`
// amendment 20) on its own terms. The 85 migrated widget tests
// already prove the extraction kept the rendered text and pixels
// unchanged; what they cannot pin is the contract of the token API:
//
//  1. `AisetTheme.of` on a bare context (no MaterialApp, no Theme —
//     amendment 16) answers the shipped defaults, and those defaults
//     ARE the retired `DECISION(interim-palette)` literals of
//     `src/widgets/editor_rows.dart`. The CLOSED-decision note there
//     and the theme file's "the shipped values" block name every
//     value; the literals below are written independently here, so
//     a future restyle fails this test instead of silently
//     re-tinting the editor;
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
      'every token equals the interim literal it replaced', (tester) async {
    final context = await pumpBareContext(tester);
    final theme = AisetTheme.of(context);
    expect(tester.takeException(), isNull,
        reason: 'the bare lookup must never throw');

    // The umbrella fallback; defaultLight IS that same set today.
    expect(theme, equals(AisetTheme.fallback));
    expect(AisetTheme.defaultLight, equals(AisetTheme.fallback));

    // Colors: the `DECISION(interim-palette)` consts of editor_rows.
    expect(theme.colors, equals(AisetColors.fallback));
    expect(theme.colors.error, const Color(0xFFB00020),
        reason: 'interim `_kError`');
    expect(theme.colors.secondaryText, const Color(0xFF797775),
        reason: 'interim `_kDim`');
    expect(theme.colors.disabledText, const Color(0xFFA19F9D),
        reason: 'interim `_kFaint`');
    expect(theme.colors.border, const Color(0xFFC8C6C5),
        reason: 'interim `_kBorder`');
    expect(theme.colors.fieldText, const Color(0xFF323130),
        reason: 'interim `_kFieldText`');
    expect(theme.colors.revealHighlight, const Color(0x33F2C200),
        reason: 'interim `_kHighlight`');
    expect(theme.colors.shellBackground, const Color(0xFFFFFFFF),
        reason: 'the shell page background added by 3e-ii');

    // Typography: the interim shapes; a shape carries NO color.
    expect(theme.typography, equals(AisetTypography.fallback));
    expect(theme.typography.title, const TextStyle(fontWeight: FontWeight.w600));
    expect(theme.typography.title.color, isNull,
        reason: 'primary text inherits the host DefaultTextStyle — the '
            'deliberate rule of the retired interim palette');
    expect(theme.typography.caption, const TextStyle(fontSize: 12));
    expect(theme.typography.captionEmphasized,
        const TextStyle(fontSize: 12, fontWeight: FontWeight.w600));
    expect(theme.typography.label, const TextStyle(fontSize: 11));
    expect(theme.typography.field, const TextStyle(fontSize: 14));
    expect(theme.typography.control, const TextStyle(fontSize: 13));
    expect(theme.typography.sectionHeader,
        const TextStyle(fontWeight: FontWeight.w600, fontSize: 13));

    // Spacing: the interim paddings, gaps and box sizes.
    expect(theme.spacing, equals(AisetSpacing.fallback));
    expect(theme.spacing.indent, 22.0, reason: 'interim `22.0 * depth`');
    expect(theme.spacing.edge, 8.0);
    expect(theme.spacing.inset, 12.0);
    expect(theme.spacing.gutter, 16.0);
    expect(theme.spacing.fieldWidth, 240.0);
    expect(theme.spacing.fieldHeight, 30.0);
    expect(theme.spacing.toggleSlot, 26.0);

    // Radii, density, motion.
    expect(theme.radii, equals(AisetRadii.fallback));
    expect(theme.radii.chip, 3.0);
    expect(theme.radii.button, 4.0);
    expect(theme.radii.borderWidth, 0.5);
    expect(theme.density, equals(AisetDensity.fallback));
    expect(theme.density.rowVertical, 4.0);
    expect(theme.density.rowHorizontal, 8.0);
    expect(theme.motion, equals(AisetMotion.fallback));
    expect(theme.motion.revealHighlight, const Duration(milliseconds: 1200),
        reason: 'the editor `_reveal` flash duration');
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
    // white: the override is opt-in per scope.
    await tester.pumpWidget(AisetSettingsPage(controller: controller));
    await tester.pump();
    expect(_pageBackground(tester), const Color(0xFFFFFFFF));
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
    expect(merged.colors.fieldText, const Color(0xFF323130),
        reason: 'the facet-to-facet replacement is WHOLESALE: the winning '
            'AisetColors replaces the umbrella colors entirely, so the '
            'fieldText the umbrella carried never shows');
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
        const Duration(milliseconds: 1200));
    expect(AisetMotion.fallback.lerp(slower, 0.75).revealHighlight,
        const Duration(seconds: 9));

    expect(const AisetDensity.compact().rowVertical, 2.0);
    expect(const AisetDensity.compact().rowHorizontal, 8.0);
  });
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
