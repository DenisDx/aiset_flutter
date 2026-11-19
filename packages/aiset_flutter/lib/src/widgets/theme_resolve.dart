/// The single paint-resolution choke point of the editor widgets
/// (`SPEC_.md` amendment 48.1, ruling R5 of 2026-11-16, stage-4
/// slice T-91c2).
///
/// R5 in one sentence: STANDARD color roles resolve from the ambient
/// Material theme — `Theme.of(context).colorScheme` — and the
/// `AisetTheme` extension stays the source of the aiset-only
/// semantics and of the SHAPES. No "is this theme the host's
/// or ours" heuristic exists anywhere in the
/// library, because none is needed:
///
///  * the SHELL default (`AisetTheme.defaultLight.toThemeData()`,
///    installed by `AisetSettingsApp` when the host passes no theme)
///    carries the amendment-48.1 PROJECTION, so under it
///    `colorScheme.onSurface == AisetTheme.defaultLight.colors.fieldText`
///    BY CONSTRUCTION — and likewise `onSurfaceVariant`/secondaryText,
///    `error`/error, `primary`/accent, `outline`/border,
///    `outlineVariant`/disabledText. The equality is pinned by
///    name in `test/theme_resolver_test.dart`, so a drift of
///    either side fails a test instead of shipping the wrong
///    pixels;
///  * a HOST theme is the host's intent for the standard
///    roles (`SPEC_.md` amendment 48.1: "a host that passes its own
///    ThemeData gets its design used by standard
///    elements"), so the same reads answer the host's scheme —
///    which is the host-driven theming amendment 48 asked for;
///  * a BARE tree gets the shipped look through the
///    conditional fallback [withFallbackTheme] injects
///    (see [ensureHostBasics] in `aiset_host_basics.dart`): the
///    injected theme IS `defaultLight.toThemeData()`, so the scheme
///    path answers the shipped tokens there too. Without the injection
///    the framework's private fallback `ThemeData` — a Material
///    baseline scheme — would style the bare host's
///    text instead of the shipped tokens.
///
/// What stays on the `AisetTheme` EXTENSION (reached through
/// [AisetPaint.theme] and the pass-throughs), because
/// `ColorScheme` has no analogue for it or because the
/// shipped contract pins it there:
///
///  * [AisetPaint.revealHighlight] — the transient secret-reveal flash;
///  * [AisetPaint.pageBackground] — the shell page fill. It deliberately
///    stays `AisetColors.shellBackground` and is NOT projected onto
///    `scheme.surface`: `test/shells_test.dart` and
///    `test/theme_aiset_test.dart` pin that a host registering ONLY the
///    extension (the amendment-47 style layer's integration,
///    `AisetTheme.themeDataWith`) recolors the page. The `themeDataWith`
///    contract is "changes ONLY the extension map" — it never
///    moves `colorScheme` — so a scheme-fed page would ignore the
///    `backgroundColor` token of amendment 47 and break those
///    three pinned tests. The declarative amendment-47 style layer
///    feeds the extension, not the scheme; that decides the page
///    fill. `scheme.surface` stays the right role for a host's
///    OWN standard Material widgets;
///  * the geometry facets — [AisetSpacing], [AisetRadii],
///    [AisetDensity], [AisetMotion] — none of them is a
///    `ColorScheme` field;
///  * the text SHAPES ([AisetPaint.typography]): the projected
///    `TextTheme` slots carry size/weight but NO color by design
///    (`AisetTheme.toTextTheme`), so color always comes from the
///    scheme half of this file and shape from here.
/// The import of the Material library is for the `Theme`/
/// `ColorScheme` TYPES this resolver reads (the same documented
/// exception as `src/theme/aiset_theme.dart`: reading a Material
/// inherited widget is not a Material leaf control, amendment 17).
library;

import 'package:flutter/material.dart';

import '../theme/aiset_theme.dart';

/// One resolved paint view of [context]: the standard color roles
/// from the ambient [ColorScheme], the aiset-only roles and the shapes
/// from the [AisetTheme] extension.
///
/// Build-local (`of` reads two inherited widgets and stores them), so
/// a theme change rebuilds every widget that resolved
/// one, through the widgets' own `Theme.of` dependency.
@immutable
class AisetPaint {
  const AisetPaint._(this.scheme, this.theme);

  /// The paint view for [context] — THE entry point every editor and
  /// shell widget uses for text color, chip foreground, cursor, border
  /// and separator paint.
  factory AisetPaint.of(BuildContext context) =>
      AisetPaint._(Theme.of(context).colorScheme, AisetTheme.of(context));

  /// The ambient color scheme (the host's under a host theme, the
  /// projection under the shell default; see the library doc).
  final ColorScheme scheme;

  /// The ambient token set (a host's registered extension, else the
  /// shipped defaults — [AisetTheme.of] is total).
  final AisetTheme theme;

  /// Primary text and cursor color: `scheme.onSurface`, the
  /// projected twin of `AisetColors.fieldText`.
  Color get primaryText => scheme.onSurface;

  /// Descriptions, keys, type chips, status lines: `scheme.onSurfaceVariant`,
  /// the twin of `AisetColors.secondaryText`.
  Color get secondaryText => scheme.onSurfaceVariant;

  /// Validation/apply failures and the conflict banner: `scheme.error`,
  /// the twin of `AisetColors.error`.
  Color get error => scheme.error;

  /// The interactive affordances — the expand glyph, the reveal
  /// label, the diagnostics REVEAL chip: `scheme.primary`, the twin
  /// of `AisetColors.accent`. Never body text (S4f's rule).
  Color get accent => scheme.primary;

  /// Row separators, chip/field outlines, the hairline:
  /// `scheme.outline`, the twin of `AisetColors.border`. Equal under
  /// the shipped defaults and under every theme the amendment-47
  /// layer builds (its `themeDataWith` registration carries
  /// the projection through unchanged, and a pure extension-only
  /// registration leaves Material's baseline scheme — the
  /// exotic shape where a border could differ from its
  /// token; documented, accepted: a bare Material baseline
  /// scheme is a theme choice the host made).
  Color get border => scheme.outline;

  /// Disabled affordances and their outlines: `scheme.outlineVariant`,
  /// the twin of `AisetColors.disabledText` (`toColorScheme` documents
  /// that this is Material's only home for a disabled color).
  Color get disabledText => scheme.outlineVariant;

  /// The brief reveal/focus background — an aiset-only semantic with
  /// no `ColorScheme` analogue, kept on the extension.
  Color get revealHighlight => theme.colors.revealHighlight;

  /// The shell page fill — an aiset-only semantic, kept on the extension
  /// (deliberately NOT `scheme.surface`; see the library doc).
  Color get pageBackground => theme.colors.shellBackground;

  /// The text shapes (size/weight/family only — never color, which
  /// is what this whole file exists to enforce).
  AisetTypography get typography => theme.typography;

  /// The spacing facet pass-through (geometry stays extension-only).
  AisetSpacing get spacing => theme.spacing;

  /// The radii/border-width facet pass-through.
  AisetRadii get radii => theme.radii;

  /// The density facet pass-through.
  AisetDensity get density => theme.density;

  /// The motion facet pass-through.
  AisetMotion get motion => theme.motion;
}

/// [child] wrapped in the shipped fallback [Theme] —
/// `AisetTheme.defaultLight.toThemeData()` — ONLY when the tree above
/// carries no theme at all; otherwise [child] is returned
/// unchanged, so a host's `Theme` (a `MaterialApp`'s included) always
/// wins and is never overwritten (amendment 16).
///
/// The detection is the public, dependency-FREE
/// `context.getInheritedWidgetOfExactType<IconTheme>()` lookup, because
/// Flutter 3.47.9 has NO `Theme.maybeOf` (verified against the SDK:
/// material/theme.dart exposes only the total, never-throwing
/// `Theme.of`). The Material `Theme` widget's build ALWAYS installs an
/// `IconTheme` (and a `DefaultSelectionStyle`) in its own subtree
/// (`_wrapsWidgetThemes`, SDK theme.dart:145-153), and a
/// `CupertinoTheme` does too, so the presence of an `IconTheme`
/// inherited element is exactly "a theme ancestor exists below
/// which `Theme.of` would answer real data rather than Material's
/// private `_kFallbackTheme`". Reading the marker WITHOUT
/// registering a dependency is deliberate: the injection decision
/// changes only with the tree SHAPE (which rebuilds this `Builder`
/// anyway), and the widgets below re-resolve their own paint through
/// their `Theme.of` dependencies.
///
/// Caveat (documented, accepted): a host that installs a
/// lone `IconTheme` (or `DefaultSelectionStyle`) with NO `Theme`
/// suppresses the injection; `Theme.of` then answers Material's
/// internal fallback there. No shipped or example host does this,
/// and any host that reaches this point deliberately owns its theme.
Widget withFallbackTheme(BuildContext context, Widget child) {
  if (context.getInheritedWidgetOfExactType<IconTheme>() != null) {
    return child;
  }
  return Theme(data: _fallbackThemeData, child: child);
}

/// The one instance of the fallback theme data
/// (an immutable value; built lazily on the first bare render).
final ThemeData _fallbackThemeData = AisetTheme.defaultLight.toThemeData();
