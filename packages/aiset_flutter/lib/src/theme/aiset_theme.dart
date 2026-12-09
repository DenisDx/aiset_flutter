/// The `AisetTheme` design-token layer of the Flutter editor
/// (`SPEC.md` amendments 16 and 20, stage-3 slice 3e-ii): the
/// semantic palette, typography, spacing, density, radii and motion
/// the default UI renders with, published as a [ThemeExtension].
///
/// Amendment 16's bare-render contract comes first: the editor must
/// render under a bare `pumpWidget` with NO MaterialApp, `Theme` or
/// router ancestor. Every token read goes through [AisetTheme.of],
/// which answers the shipped default token set when the tree
/// carries no theme at all — so a host that registers nothing still
/// gets a complete look. Slice 3e-ii extracted the roles from the
/// `DECISION(interim-palette)` consts; `SPEC_.md` amendment 47 then
/// redesigned the VALUES those roles ship with (see
/// "the shipped values" below), which changes appearance and nothing
/// else.
///
/// Amendment 20's "the theme integrates with the host and MUST NOT
/// overwrite it globally" holds the other way round too: nothing here
/// installs a theme. A host opts in by putting the extension in a
/// [Theme] (or [ThemeData]) of its own — [AisetTheme.themeDataWith]
/// derives such a [ThemeData] from data the host already has without
/// touching any other field of it — and any subset of the facets may
/// be registered on its own. `SPEC.md` amendment 16's **Theme**
/// customization level is this file: the library keeps all components
/// and behavior, only the appearance moves.
///
/// The tokens group into six facets, one [ThemeExtension] per
/// amendment-20 category, each with its own `fallback`
/// defaults:
///
///  * [AisetColors] — the semantic palette (`error`, `secondaryText`,
///    `disabledText`, `border`, `fieldText`, `revealHighlight`,
///    `shellBackground`, and `accent` since `SPEC_.md` amendment 47),
///    the `DECISION(interim-palette)` consts
///    `_kError`/`_kDim`/`_kFaint`/`_kBorder`/`_kFieldText`/
///    `_kHighlight` renamed to roles. Primary text has NO
///    token: it inherits the host's `DefaultTextStyle`, the interim
///    palette's deliberate rule. Colors stay decorative — every
///    state they mark also carries text (`SPEC_.md` amendment
///    40), so restyle is never a loss of meaning.
///  * [AisetTypography] — the text shapes the row tree used
///    literally: `title` (w700), `caption` (12), `captionEmphasized`
///    (w600 12), `label` (11), `field` (14), `control` (13),
///    `sectionHeader` (w600 13). A shape carries NO color; the use
///    site tints it with a palette role (via `TextStyle.merge`,
///    never baked in), so both knobs stay independent. PRIMARY text
///    has no shape token: the interim style-less lines stay
///    style-less and keep inheriting the host's
///    `DefaultTextStyle` — the deliberate rule of the retired
///    DECISION(interim-palette).
///  * [AisetSpacing] — the spacing scale: `indent` (the
///    `22.0 * depth` row indent), the edge/inset/gutter
///    paddings, the chip/control/button/field gaps, the field box
///    size and the toggle slot.
///  * [AisetRadii] — the outline geometry: `chip` (4), `button` (8)
///    and the hairline `borderWidth` (0.5) amendment 20
///    counts as borders.
///  * [AisetDensity] — the vertical room a row takes
///    (`rowVertical`/`rowHorizontal`), with [AisetDensity.compact]
///    as the ready variant.
///  * [AisetMotion] — `revealHighlight` (the reveal flash, 200 ms
///    since the amendment-47 redesign) and `themeFade` (the shell's
///    theme transition, the framework's `kThemeAnimationDuration`).
///
/// [AisetTheme] is the umbrella extension carrying all six; [of]
/// merges, most specific wins: a directly registered facet beats
/// the umbrella's member of the same category, the umbrella beats the
/// shipped defaults. A host therefore has three equally valid
/// integrations — register nothing, register one facet, or register
/// the umbrella — and a widget test can pump the editor
/// bare and still get [fallback].
///
/// Two of the facets also have a standard-Material home:
/// [toColorScheme] and [toTextTheme] project the common color and
/// typography tokens into a [ColorScheme] and a [TextTheme]
/// (`SPEC_.md` amendment 48.1), so a host can hand the same
/// look to ordinary Material widgets. Both are pure derivations that
/// install nothing; the geometry facets
/// ([AisetSpacing], [AisetRadii], [AisetDensity], [AisetMotion]) have
/// no Material analogue and stay extension-only.
library;

// `ThemeExtension`, `Theme` and `ThemeData` are exported by
// the Material library even though this layer
// REQUIRES no Material control (amendment 17); the widgets
// library alone does not define them (Flutter 3.47).
import 'package:flutter/material.dart';

// -- the shipped values: the default token set ---------------------------------
//
// The roles and the structure are slice 3e-ii's
// `DECISION(interim-palette)` extraction; the VALUES are the
// `SPEC_.md` amendment 47 redesign, whose requirement is that
// the default style "actually look designed" and that text contrast
// meet WCAG AA. Data only: no new token, no new facet field, no
// signature or behavior change.
//
// Redesign 2026-11-16 — one calm light theme. Every ratio below is
// the contrast against the page (`#F6F5F4`) and against the
// white an UNFILLED field or chip reveals (an inline field paints
// no fill: the facet model has no field-surface token, so the
// page is the worst case and white the best).
//
//  * Page: a very light warm neutral instead of pure white, so a full
//    panel of settings does not glare and a border-free row still
//    sits on a tinted surface.
//  * Text: `fieldText` `#1F1E1D` (15.3:1 page / 16.6:1 white) is a
//    deep neutral gray, not black; `secondaryText` `#5E5B59`
//    (6.2 / 6.7) is a mid gray that STILL clears AA, so the two levels
//    read as a hierarchy instead of as text fading out.
//    `disabledText` `#A6A3A0` (2.3) is deliberately UNDER AA: WCAG
//    1.4.3 exempts inactive controls and a disabled affordance has to
//    look disabled; it stays perceivable (above 2:1).
//  * Accent: one brand blue `#1B57A8` (6.5 / 7.1) — AA on both
//    surfaces, so a host that starts painting with it needs no restyle
//    to stay accessible. It still has no paint site here.
//  * Error: `#B3261E` (6.0 / 6.5) — an accessible red on both
//    surfaces; a state it marks always carries text too, so it is
//    never the only signal (amendment 40).
//  * Border: `#8B8886` (3.2 / 3.5) clears the 3:1 UI-boundary bar.
//    The interim `#C8C6C5` sat at 1.6:1, effectively invisible, which
//    is the main reason the old UI read as flat.
//  * Reveal flash: warm amber `#80D97C06` — once composited it is
//    1.72:1 on white and 1.66:1 on the page, unmistakable for a
//    moment, and the text over it stays readable (9.7:1
//    for `fieldText`). A transient background, so a 200 ms flash of
//    secondary text at 3.9:1 is the accepted trade for a
//    flash the eye can actually follow.
//  * Radii: 4 for a chip, 8 for a button, so a control reads as a
//    rounded affordance while a chip stays tighter. The hairline
//    stays 0.5 and the density stays comfortable at 4.0.
//  * Type: every shipped size and the whole role hierarchy stay (label
//    11, caption 12, control and section header 13, field 14 — a base
//    inside the comfortable 14-16 band), so the rescale table of
//    `aiset_style_tokens.dart` needs no sync from this slice. Only
//    `title` strengthens to w700, which is what separates a row
//    heading from an emphasized caption at a glance.
//  * Motion: the reveal flash becomes 200 ms — inside the 150-250 ms
//    band this redesign targets and the same breath as the
//    framework's `kThemeAnimationDuration`. 1200 ms was a
//    lingering tint, not a flash.

// Colors: the role names are the interim palette's
// (`DECISION(interim-palette)` in `src/widgets/editor_rows.dart`),
// the values are the redesign above; each note gives what it replaced.
const Color _kError = Color(0xFFB3261E); // was interim `_kError` `0xFFB00020`
const Color _kDim = Color(0xFF5E5B59); // was interim `_kDim` `0xFF797775`
const Color _kFaint = Color(0xFFA6A3A0); // was interim `_kFaint` `0xFFA19F9D`
const Color _kBorder = Color(0xFF8B8886); // was interim `_kBorder` `0xFFC8C6C5`
const Color _kFieldText = Color(0xFF1F1E1D); // was interim `_kFieldText` `0xFF323130`
const Color _kHighlight = Color(0x80D97C06); // was interim `_kHighlight` `0x33F2C200`
const Color _kPage = Color(0xFFF6F5F4); // was white: the shell's page
// S4a: the accent color `SPEC_.md` amendment 47's token vocabulary
// names (`accentColor`). New role, no paint site yet: the shipped UI
// paints no accent anywhere, and the amendment-47 decision about
// WHERE it paints is a separate, later change. The redesign gave
// the role its value: the blue above clears WCAG AA against both the
// page and the white an unfilled field reveals (6.5:1 and 7.1:1), so
// a host adopting the default needs no restyle to stay accessible.
const Color _kAccent = Color(0xFF1B57A8);

// T-91c1 (ruling R6): the dark token set's palette, the day/night
// pair of the light values above, so amendment-48.2's night mode is
// driven by tokens rather than by Material's own dark defaults. Same
// roles, same facet structure; only colors move, and every
// ratio below is against the dark page (`#171412`) and the slightly
// lifted dark surface (`#1E1B19`, what a chip/field sits on):
//  * `fieldText` `#EDEBE9` (15.4 / 14.4) near-white but not pure
//    white, so a full night panel does not glare;
//  * `secondaryText` `#B4AFAA` (8.4 / 7.9) the same AA-clear mid
//    level the light ladder has;
//  * `accent` `#6FD0BE` (10.0 / 9.3): the light brand blue
//    `#1B57A8` measures 2.4:1 on the dark surface, so the
//    dark set lightens the accent into a mint-teal — a DISTINCT
//    hue family from the default blue (hue 169 against the blue's
//    214) so day and night keep recognizable brand identities;
//  * `error` `#FF8A80` (8.0 / 7.5) the Material-dark idiom: an
//    accessible LIGHT red, because `#B3261E` would sink into a
//    dark page;
//  * `border` `#6E6A67` (3.4 / 3.2) clears the 3:1 UI-boundary bar
//    against both dark surfaces while staying fainter than
//    the secondary text — on a dark page the lightness ladder
//    inverts (a role closer to the page is the fainter one), which
//    keeps the light set's hierarchy (R6);
//  * `disabledText` `#5F5B58` (2.7 / 2.6) the same deliberate WCAG
//    1.4.3 inactive-control exception as the light role: under
//    4.5 by design, still perceivable above 2:1;
//  * `revealHighlight` warm amber `0x73E8A33A` (a LIGHTER amber
//    base than the light flash's deep `D97C06`, because on a dark page
//    that deep base composites down to a muddy burnt `#78480C` that
//    reads as a smudge rather than a highlight — still 2.4:1, but not a
//    clean glow): the dark flash composites to
//    `#755424`, a clearly BRIGHTER warm band, 2.7 / 2.6:1
//    against the two surfaces — above the 1.5 flash bar — and
//    `fieldText` over it stays AA at 5.8 / 5.5:1.
const Color _kErrorDark = Color(0xFFFF8A80);
const Color _kDimDark = Color(0xFFB4AFAA);
const Color _kFaintDark = Color(0xFF5F5B58);
const Color _kBorderDark = Color(0xFF6E6A67);
const Color _kFieldTextDark = Color(0xFFEDEBE9);
const Color _kHighlightDark = Color(0x73E8A33A);
const Color _kPageDark = Color(0xFF171412);
const Color _kAccentDark = Color(0xFF6FD0BE);

// Typography (the literal `TextStyle`s of the row tree). Sizes and
// role hierarchy are unchanged by the redesign; the title weight is
// its one typographic move.
// S4f (`SPEC_.md` amendment 48.1): `title` names a size of its own. A
// size-less shape is not "no size" but "whatever the tree default says",
// and under `AisetSettingsApp` that default is Flutter's private
// `_errorTextStyle` — so even a correctly tinted row title painted at
// 48 px. 16 keeps the shipped hierarchy (field 14, control and section
// header 13, caption 12, label 11) with the row heading on top.
const TextStyle _kTitle =
    TextStyle(fontSize: 16, fontWeight: FontWeight.w700);
const TextStyle _kCaption = TextStyle(fontSize: 12);
const TextStyle _kCaptionEmphasized =
    TextStyle(fontSize: 12, fontWeight: FontWeight.w600);
const TextStyle _kLabel = TextStyle(fontSize: 11);
const TextStyle _kField = TextStyle(fontSize: 14);
const TextStyle _kControl = TextStyle(fontSize: 13);
const TextStyle _kSectionHeader = TextStyle(
    fontWeight: FontWeight.w600, fontSize: 13);

// Spacing (the literal paddings, gaps and box sizes).
const double _kIndent = 22.0; // `22.0 * binding.depth`
const double _kEdge = 8.0; // `horizontal: 8`
const double _kInset = 12.0; // `horizontal: 12`
const double _kGutter = 16.0; // `horizontal: 16`
const double _kChipGap = 6.0; // `spacing: 6`, `width: 6`
const double _kControlGap = 8.0; // `spacing: 8`, `width: 8`
const double _kButtonGap = 10.0; // button `horizontal: 10`
const double _kGlyphGap = 10.0; // glyph `right: 10`
const double _kFieldWidth = 240.0; // field `width: 240`
const double _kFieldHeight = 30.0; // field `height: 30`
const double _kFieldPadding = 6.0; // field `horizontal: 6`
const double _kFieldVertical = 4.0; // field `vertical: 4`
const double _kBannerPadding = 6.0; // banner inner `vertical: 6`
const double _kRowGap = 4.0; // `vertical: 4`, `top: 4`
const double _kFormGap = 2.0; // `runSpacing: 2`, `height: 2`
const double _kToggleSlot = 26.0; // leaf spacer `width: 26`
const double _kMicro = 1.0; // `top: 1`, chip `vertical: 1`
const double _kChipPadding = 5.0; // chip `horizontal: 5`

// Radii and borders. The redesign rounded the controls up (chip
// 3 -> 4, button 4 -> 8, see the block above); the hairline is
// amendment 20's border and stays.
const double _kChipRadius = 4.0; // was `BorderRadius.circular(3)`
const double _kButtonRadius = 8.0; // was `BorderRadius.circular(4)`
const double _kHairline = 0.5; // `BorderSide(width: 0.5)`

// Density (the interim row padding split out as its own knob). The
// redesign keeps it comfortable: the amendment-47
// `density` keywords and `AisetDensityLevel` all express
// THIS number (compact 2 / comfortable 4 / expanded 6), so moving it
// here would move that scale's meaning with it.
const double _kRowVertical = 4.0;
const double _kRowHorizontal = 8.0;

// Motion. The reveal flash is the redesign's 200 ms (was the
// interim 1200 ms) — see the block above. `themeFade` stays
// `kThemeAnimationDuration`, which this file does not own.
const Duration _kRevealFlash = Duration(milliseconds: 200);

/// The umbrella token set: the six facets of one appearance,
/// registered as a single [ThemeExtension].
///
/// Read it with [of] (never nullable, so the bare tree works);
/// register it with [themeDataWith] or by putting an instance in
/// [ThemeData.extensions].
@immutable
class AisetTheme extends ThemeExtension<AisetTheme> {
  /// The tokens over explicit facets; every facet left out keeps the
  /// shipped default for that category.
  const AisetTheme({
    this.colors = fallbackColors,
    this.typography = fallbackTypography,
    this.spacing = fallbackSpacing,
    this.radii = fallbackRadii,
    this.density = fallbackDensity,
    this.motion = fallbackMotion,
  });

  /// The semantic palette facet.
  final AisetColors colors;

  /// The typography facet.
  final AisetTypography typography;

  /// The spacing-scale facet.
  final AisetSpacing spacing;

  /// The radii/border facet.
  final AisetRadii radii;

  /// The density facet.
  final AisetDensity density;

  /// The motion facet.
  final AisetMotion motion;

  /// The facet defaults this umbrella falls back to.
  static const AisetColors fallbackColors = AisetColors();

  /// [fallbackColors] for the typography facet.
  static const AisetTypography fallbackTypography = AisetTypography();

  /// [fallbackColors] for the spacing facet.
  static const AisetSpacing fallbackSpacing = AisetSpacing();

  /// [fallbackColors] for the radii facet.
  static const AisetRadii fallbackRadii = AisetRadii();

  /// [fallbackColors] for the density facet.
  static const AisetDensity fallbackDensity = AisetDensity();

  /// [fallbackColors] for the motion facet.
  static const AisetMotion fallbackMotion = AisetMotion();

  /// The token set a tree with NO theme gets — the shipped default:
  /// the roles the interim palette consts named, with the
  /// amendment-47 redesign's values.
  static const AisetTheme fallback = AisetTheme();

  /// The shipped default light token set. Today it IS [fallback]
  /// (the editor's default look); the name is what a host or a
  /// later dark variant passes where a deliberate light
  /// theme is meant.
  static const AisetTheme defaultLight = AisetTheme();

  /// The shipped default DARK token set (`SPEC_.md` amendment 48.2's
  /// day/night foundation, T-91c1 ruling R6): the [defaultLight]
  /// facets with the dark palette above, so a night
  /// mode is driven by these tokens and not by Material's own dark
  /// defaults. Data only — same roles, same typography, spacing,
  /// radii, density and motion; only the colors differ. The dark
  /// WCAG guarantees are pinned by `test/shell_theme_test.dart`.
  static const AisetTheme defaultDark =
      AisetTheme(colors: AisetColors.dark());

  /// The tokens for [context]: a directly registered facet wins over
  /// the umbrella's member of that category, the umbrella wins
  /// over the shipped defaults, and a tree with no theme at all gets
  /// [fallback].
  ///
  /// Total and non-throwing by construction: the lookup reads
  /// the ambient [ThemeData] with [Theme.of], which answers Material's
  /// own internal fallback data (extension-free) when the
  /// tree has no `Theme`, and the extension map lookup is a plain
  /// nullable map read. This is what lets `AisetEditor` render bare
  /// (amendment 16) while still reading tokens: no MaterialApp,
  /// no `Theme`, no router is required, and none is created here.
  static AisetTheme of(BuildContext context) {
    final base = _facet<AisetTheme>(context) ?? fallback;
    return base.copyWith(
      colors: _facet<AisetColors>(context) ?? base.colors,
      typography: _facet<AisetTypography>(context) ?? base.typography,
      spacing: _facet<AisetSpacing>(context) ?? base.spacing,
      radii: _facet<AisetRadii>(context) ?? base.radii,
      density: _facet<AisetDensity>(context) ?? base.density,
      motion: _facet<AisetMotion>(context) ?? base.motion,
    );
  }

  /// The nearest [ThemeData]'s extension of type [T], or `null`
  /// when the tree carries none or that extension.
  static T? _facet<T extends ThemeExtension<T>>(BuildContext context) {
    return Theme.of(context).extension<T>();
  }

  /// [themeData] with every token facet AND the umbrella registered as
  /// [ThemeData.extensions] entries.
  ///
  /// The integration helper of amendment 20: it derives from
  /// the host's OWN [ThemeData] and changes nothing but the
  /// extension map — the host's color scheme, text theme
  /// and its own extensions survive, and same-category entries
  /// are replaced by [theme]. It installs no theme: the
  /// caller decides where the result goes.
  static ThemeData themeDataWith(
    ThemeData themeData, {
    AisetTheme theme = defaultLight,
  }) {
    // The cast mirrors ThemeData's own extension-map
    // normalization (its map builder performs the identical
    // `as ThemeExtension<ThemeExtension<dynamic>>` cast). The
    // F-bound self type is what the analyzer's element-type
    // check needs; a plain `ThemeExtension<dynamic>` spread
    // does not satisfy it.
    return themeData.copyWith(
      extensions: themeData.extensions.values
          .cast<ThemeExtension<ThemeExtension<dynamic>>>()
          .followedBy(<ThemeExtension<ThemeExtension<dynamic>>>[
        theme,
        theme.colors,
        theme.typography,
        theme.spacing,
        theme.radii,
        theme.density,
        theme.motion,
      ]),
    );
  }

  /// The common color tokens projected into a standard Material 3
  /// [ColorScheme] — the projection obligation of `SPEC_.md`
  /// amendment 48.1.
  ///
  /// Pure: it reads only [colors] and answers a new value object. It
  /// takes no [BuildContext], installs nothing, touches no [ThemeData]
  /// and no static state, so two calls answer equal schemes. Putting
  /// the result in a theme is the caller's decision — [themeDataWith]
  /// still changes ONLY the extension map, and wiring the shell and the
  /// widgets onto the projected scheme is a separate slice.
  ///
  /// The mapping is one token to one Material role, for the roles the two
  /// vocabularies genuinely share:
  ///
  ///  * [AisetColors.accent] → `primary`, and `secondary` too: amendment
  ///    47 names ONE brand color, so Material's second brand role gets the
  ///    same one rather than a hue this theme does not hold;
  ///  * [AisetColors.shellBackground] → `surface`;
  ///  * [AisetColors.fieldText] → `onSurface` and
  ///    [AisetColors.secondaryText] → `onSurfaceVariant` — the two text
  ///    weights, in Material's own surface/foreground vocabulary;
  ///  * [AisetColors.border] → `outline` and
  ///    [AisetColors.disabledText] → `outlineVariant`: the strong
  ///    (AA-boundary) and faint (decorative) boundary weights, which
  ///    is the only home Material 3 offers a disabled color;
  ///  * [AisetColors.error] → `error`.
  ///
  /// The `on*` fills and [brightness] are DERIVED rather than token-backed.
  /// [AisetColors] carries no foreground-on-brand role, and hardcoding
  /// white would be true of the shipped accent only and wrong for the brand
  /// color a host declares; so each `on*` is whichever of black or white
  /// has the higher WCAG contrast ratio with its fill (see [_onColor]),
  /// and the brightness is the page color's own lightness — the
  /// facets have no brightness field, and the page is the only brightness
  /// evidence the tokens carry.
  ///
  /// What is deliberately NOT projected, and why:
  ///
  ///  * [AisetColors.revealHighlight] — a transient alpha flash has no
  ///    Material 3 analogue (`secondaryContainer` is a permanent fill), and
  ///    amendment 48.1 keeps exactly this kind of role in [AisetTheme];
  ///  * the surface-container ladder, `tertiary`, `shadow`, `scrim`, the
  ///    inverse roles and `surfaceTint` — the token set says nothing about
  ///    them, so they keep Material's documented fallbacks (containers and
  ///    `onInverseSurface` resolve to `surface`, `inverseSurface` to
  ///    `onSurface`, `tertiary` to `secondary`, `surfaceTint` to `primary`);
  ///  * [AisetSpacing], [AisetRadii], [AisetDensity] and [AisetMotion] —
  ///    none of them is a [ColorScheme] field; Material expresses geometry
  ///    per component, and the extension stays the source of truth for it.
  ColorScheme toColorScheme() {
    final c = colors;
    final onAccent = _onColor(c.accent);
    return ColorScheme(
      brightness: c.shellBackground.computeLuminance() > 0.5
          ? Brightness.light
          : Brightness.dark,
      primary: c.accent,
      onPrimary: onAccent,
      secondary: c.accent,
      onSecondary: onAccent,
      error: c.error,
      onError: _onColor(c.error),
      surface: c.shellBackground,
      onSurface: c.fieldText,
      onSurfaceVariant: c.secondaryText,
      outline: c.border,
      outlineVariant: c.disabledText,
    );
  }

  /// The EXACT inverse of [toColorScheme] for the seven roles it maps:
  /// an [AisetTheme] whose [colors] facet is derived from a standard
  /// Material 3 [ColorScheme] instead of from the shipped palette.
  ///
  /// Pure in the same sense as [toColorScheme]: it reads only [scheme]
  /// (plus [revealHighlight]), answers a new value object, takes no
  /// [BuildContext], installs nothing and touches no shared state, so two
  /// calls with equal schemes answer equal themes.
  ///
  /// The mapping is the projection's, run backwards, which is
  /// what makes the two provably consistent: each of the seven mapped roles
  /// comes back from the scheme it was projected into —
  /// `accent` ← `primary`, `error` ← `error`,
  /// `shellBackground` ← `surface`, `fieldText` ← `onSurface`,
  /// `secondaryText` ← `onSurfaceVariant`, `border` ← `outline` and
  /// `disabledText` ← `outlineVariant`.
  ///
  /// [revealHighlight] is the deliberate one-way gap: [toColorScheme]
  /// documents that a transient alpha flash has no `ColorScheme` analogue,
  /// so it is NOT guessed from a container role. It keeps
  /// the shipped default for [ColorScheme.brightness] — [AisetColors] for
  /// light, [AisetColors.dark] for dark — unless the caller
  /// passes [revealHighlight] explicitly.
  ///
  /// The other five facets are not `ColorScheme` fields at all, so
  /// they stay at the documented fallbacks ([fallbackTypography],
  /// [fallbackSpacing], [fallbackRadii], [fallbackDensity],
  /// [fallbackMotion]): a scheme carries no font, geometry,
  /// density or motion. Customize those with [copyWith] (or build the
  /// theme through [fromThemeData] and then override the facets).
  ///
  /// This factory changes NO painted pixel of the editor.
  /// `AisetPaint.of` keeps resolving the standard roles from the AMBIENT
  /// scheme live (`widgets/theme_resolve.dart`), so widgets never route
  /// through the value returned here. Its purpose is the `colors` facet
  /// itself: a host that constructs an [AisetTheme] directly, serializes or
  /// diffs its tokens, or reads `AisetTheme.of(context).colors.accent`
  /// for a widget outside the editor now gets scheme-derived semantic colors
  /// rather than only the live `AisetPaint` getters.
  static AisetTheme fromColorScheme(ColorScheme scheme,
      {Color? revealHighlight}) {
    // The brightness pick is *only* about `revealHighlight`: every other
    // role is overwritten from the scheme below.
    final base = scheme.brightness == Brightness.dark
        ? const AisetColors.dark()
        : const AisetColors();
    return AisetTheme(
      colors: base.copyWith(
        accent: scheme.primary,
        error: scheme.error,
        shellBackground: scheme.surface,
        fieldText: scheme.onSurface,
        secondaryText: scheme.onSurfaceVariant,
        border: scheme.outline,
        disabledText: scheme.outlineVariant,
        revealHighlight: revealHighlight,
      ),
    );
  }

  /// [fromColorScheme] for a whole [ThemeData]: reads
  /// [ThemeData.colorScheme] and nothing else of it, so the host's text
  /// theme, its own extensions and its geometry are irrelevant to the
  /// result (and untouched by it — this installs
  /// nothing).
  static AisetTheme fromThemeData(ThemeData data,
          {Color? revealHighlight}) =>
      fromColorScheme(data.colorScheme, revealHighlight: revealHighlight);

  /// The typography facet projected into a standard Material 3
  /// [TextTheme] — the other half of `SPEC_.md` amendment 48.1's
  /// projection obligation.
  ///
  /// Pure in the same sense as [toColorScheme]: it reads only [typography],
  /// answers a new value object, and installs nothing.
  ///
  /// The seven shapes map onto the fifteen slots by ROLE, not by
  /// Material's baseline pixel table — `title` is a row heading and so
  /// becomes `titleLarge`, `sectionHeader` a panel header and so
  /// `titleMedium`, `control` is the button label and so `labelLarge`,
  /// and the three body tiers take the shipped value/caption/label sizes
  /// (14 / 12 / 11), which keeps the existing hierarchy:
  ///
  ///  * `displayLarge`/`Medium`/`Small`,
  ///    `headlineLarge`/`Medium`/`Small`, `titleLarge` → [AisetTypography.title];
  ///    the token vocabulary stops at `title`, so the display tiers get the
  ///    top token instead of a size this theme does not declare (a host that
  ///    wants true display type overrides the theme it installs);
  ///  * `titleMedium` → [AisetTypography.sectionHeader],
  ///    `titleSmall` → [AisetTypography.captionEmphasized];
  ///  * `bodyLarge` → [AisetTypography.field],
  ///    `bodyMedium` → [AisetTypography.caption],
  ///    `bodySmall` → [AisetTypography.label];
  ///  * `labelLarge` → [AisetTypography.control],
  ///    `labelMedium` → [AisetTypography.caption],
  ///    `labelSmall` → [AisetTypography.label].
  ///
  /// Every slot is answered on purpose: standard Material widgets read
  /// these styles non-null (`Theme.of(context).textTheme.titleMedium!`), so
  /// a partially filled theme would turn a host's ordinary
  /// widget into an assertion error.
  ///
  /// The projected styles stay COLOR-LESS, the facet's own rule: a
  /// shape carries size/weight/spacing and the use site tints it, so
  /// a foreground here would silently outrank both the palette role at the
  /// use site and the ambient `DefaultTextStyle` the shells install
  /// (`SPEC_.md` amendment 48.1's readable-standard-text rule is
  /// served by the sizes and weights, not by a baked color). Material's own
  /// default `TextTheme` is color-less for the same reason.
  TextTheme toTextTheme() {
    final t = typography;
    return TextTheme(
      displayLarge: t.title,
      displayMedium: t.title,
      displaySmall: t.title,
      headlineLarge: t.title,
      headlineMedium: t.title,
      headlineSmall: t.title,
      titleLarge: t.title,
      titleMedium: t.sectionHeader,
      titleSmall: t.captionEmphasized,
      bodyLarge: t.field,
      bodyMedium: t.caption,
      bodySmall: t.label,
      labelLarge: t.control,
      labelMedium: t.caption,
      labelSmall: t.label,
    );
  }

  /// A standard Material 3 [ThemeData] built FROM this token set:
  /// the [toColorScheme] projection as its
  /// `colorScheme`, the [toTextTheme] projection as its `textTheme`,
  /// and this theme registered as the `AisetTheme` extension and
  /// its six facets — [themeDataWith] over a synthesized
  /// Material 3 base.
  ///
  /// This is the SHELL-DEFAULT builder (`SPEC_.md` amendment 48.1,
  /// T-91c ruling R2): `AisetSettingsApp` uses it where the host
  /// passes no `theme`, so the shell's ordinary Material widgets
  /// take their look from the tokens through the standard
  /// `Theme.of(context).colorScheme`/`textTheme` path instead of a
  /// bare framework fallback. Per `DECISION(theme-projection
  /// -precedence)` the precedence rule is unchanged: a host
  /// that DOES pass its own ThemeData to `AisetSettingsApp` wins
  /// wholesale — scheme included, because synthesis happens only
  /// when `theme` is null (amendment 48's host-respect rule,
  /// pinned by `theme_aiset_test`'s host-untouched test
  /// for [themeDataWith] and by `shell_theme_test` for the shell).
  ///
  /// The base carries no other opinion: `useMaterial3: true` and
  /// nothing else, so every unprojected field keeps Material's own
  /// documented default, exactly like the theme a host gets when it
  /// installs nothing.
  ThemeData toThemeData() {
    return AisetTheme.themeDataWith(
      ThemeData(
        useMaterial3: true,
        colorScheme: toColorScheme(),
        textTheme: toTextTheme(),
      ),
      theme: this,
    );
  }

  @override
  AisetTheme copyWith({
    AisetColors? colors,
    AisetTypography? typography,
    AisetSpacing? spacing,
    AisetRadii? radii,
    AisetDensity? density,
    AisetMotion? motion,
  }) {
    return AisetTheme(
      colors: colors ?? this.colors,
      typography: typography ?? this.typography,
      spacing: spacing ?? this.spacing,
      radii: radii ?? this.radii,
      density: density ?? this.density,
      motion: motion ?? this.motion,
    );
  }

  @override
  AisetTheme lerp(covariant AisetTheme? other, double t) {
    if (other == null) return this;
    return AisetTheme(
      colors: colors.lerp(other.colors, t),
      typography: typography.lerp(other.typography, t),
      spacing: spacing.lerp(other.spacing, t),
      radii: radii.lerp(other.radii, t),
      density: density.lerp(other.density, t),
      motion: motion.lerp(other.motion, t),
    );
  }

  @override
  bool operator ==(Object other) {
    return other is AisetTheme &&
        other.colors == colors &&
        other.typography == typography &&
        other.spacing == spacing &&
        other.radii == radii &&
        other.density == density &&
        other.motion == motion;
  }

  @override
  int get hashCode =>
      Object.hash(colors, typography, spacing, radii, density, motion);
}

/// The semantic palette: one token per UI ROLE, never per hue, so
/// a host maps its brand onto roles. [fallback] supplies the shipped
/// value for every role a host does not name.
///
/// S4a: the only change here is the new [accent] role
/// (`SPEC_.md` amendment 47's `accentColor`). Every other `accent`
/// occurrence in this class — the private ctor, [copyWith], [lerp],
/// [==] and [hashCode] — is the mechanical propagation a
/// new [ThemeExtension] field requires, not a redesign. No
/// shipped widget reads [accent], so the default UI paints
/// none of it; amendment 47's redesign then restyled the VALUES of
/// every role below.
@immutable
class AisetColors extends ThemeExtension<AisetColors> {
  /// The shipped palette: roles from the `DECISION(interim-palette)`
  /// extraction, values from amendment 47's redesign.
  /// Customize with [copyWith].
  const AisetColors()
      : error = _kError,
        secondaryText = _kDim,
        disabledText = _kFaint,
        border = _kBorder,
        fieldText = _kFieldText,
        revealHighlight = _kHighlight,
        shellBackground = _kPage,
        // S4a: the amendment-47 accent role, shipped with a default
        // and used nowhere until the palette decision lands.
        accent = _kAccent;

  /// The shipped dark palette (T-91c1, ruling R6): the
  /// [AisetTheme.defaultDark] colors, the same eight roles as the
  /// light default with dark-set values. See the dark palette
  /// block above for every value and its measured contrast.
  const AisetColors.dark()
      : error = _kErrorDark,
        secondaryText = _kDimDark,
        disabledText = _kFaintDark,
        border = _kBorderDark,
        fieldText = _kFieldTextDark,
        revealHighlight = _kHighlightDark,
        shellBackground = _kPageDark,
        accent = _kAccentDark;

  const AisetColors._({
    required this.error,
    required this.secondaryText,
    required this.disabledText,
    required this.border,
    required this.fieldText,
    required this.revealHighlight,
    required this.shellBackground,
    required this.accent,
  });

  /// A validation or apply refusal, an error chip, the conflict
  /// banner, the invalid-on-disk marker (interim `_kError`).
  final Color error;

  /// Secondary text: descriptions, type chips, keys, glyphs, plain
  /// status lines (interim `_kDim`).
  final Color secondaryText;

  /// Disabled affordances and their borders (interim `_kFaint`).
  final Color disabledText;

  /// Row separators, field borders, enabled chip/button borders
  /// (interim `_kBorder`).
  final Color border;

  /// Field text and cursors, action-chip foreground (interim
  /// `_kFieldText`).
  final Color fieldText;

  /// The brief background of a revealed/focused row (interim
  /// `_kHighlight`).
  final Color revealHighlight;

  /// The page background the `AisetSettingsPage` shell paints. New in
  /// 3e-ii; the embedded editor paints no background and never will.
  final Color shellBackground;

  /// S4a: the accent/primary color of amendment 47's token vocabulary
  /// (`accentColor`). The role exists so a declarative style has
  /// somewhere to put its brand color; NO shipped widget reads
  /// it yet, so the default UI paints no accent and where it
  /// paints is still a separate change. See `_kAccent` for
  /// the redesigned value and its contrast.
  final Color accent;

  /// The shipped default palette.
  static const AisetColors fallback = AisetColors();

  @override
  AisetColors copyWith({
    Color? error,
    Color? secondaryText,
    Color? disabledText,
    Color? border,
    Color? fieldText,
    Color? revealHighlight,
    Color? shellBackground,
    Color? accent,
  }) {
    return AisetColors._(
      error: error ?? this.error,
      secondaryText: secondaryText ?? this.secondaryText,
      disabledText: disabledText ?? this.disabledText,
      border: border ?? this.border,
      fieldText: fieldText ?? this.fieldText,
      revealHighlight: revealHighlight ?? this.revealHighlight,
      shellBackground: shellBackground ?? this.shellBackground,
      accent: accent ?? this.accent,
    );
  }

  @override
  AisetColors lerp(covariant AisetColors? other, double t) {
    if (other == null) return this;
    return AisetColors._(
      error: Color.lerp(error, other.error, t)!,
      secondaryText: Color.lerp(secondaryText, other.secondaryText, t)!,
      disabledText: Color.lerp(disabledText, other.disabledText, t)!,
      border: Color.lerp(border, other.border, t)!,
      fieldText: Color.lerp(fieldText, other.fieldText, t)!,
      revealHighlight:
          Color.lerp(revealHighlight, other.revealHighlight, t)!,
      shellBackground:
          Color.lerp(shellBackground, other.shellBackground, t)!,
      accent: Color.lerp(accent, other.accent, t)!,
    );
  }

  @override
  bool operator ==(Object other) {
    return other is AisetColors &&
        other.error == error &&
        other.secondaryText == secondaryText &&
        other.disabledText == disabledText &&
        other.border == border &&
        other.fieldText == fieldText &&
        other.revealHighlight == revealHighlight &&
        other.shellBackground == shellBackground &&
        other.accent == accent;
  }

  @override
  int get hashCode => Object.hash(error, secondaryText, disabledText, border,
      fieldText, revealHighlight, shellBackground, accent);
}

/// The typography facet: the text shapes of the row tree. A shape
/// carries NO color — the use site tints it with an
/// [AisetColors] role — so a host changes size/weight and color
/// independently.
@immutable
class AisetTypography extends ThemeExtension<AisetTypography> {
  /// The shipped shapes. Customize with [copyWith].
  const AisetTypography()
      : title = _kTitle,
        caption = _kCaption,
        captionEmphasized = _kCaptionEmphasized,
        label = _kLabel,
        field = _kField,
        control = _kControl,
        sectionHeader = _kSectionHeader;

  const AisetTypography._({
    required this.title,
    required this.caption,
    required this.captionEmphasized,
    required this.label,
    required this.field,
    required this.control,
    required this.sectionHeader,
  });

  /// A row title (interim `TextStyle(fontWeight:
  /// FontWeight.w600)`; the redesign strengthened it to `w700`).
  final TextStyle title;

  /// Descriptions, keys, status and result lines (interim
  /// `fontSize: 12`).
  final TextStyle caption;

  /// An emphasized 12-px line: a search result's path
  /// (interim `TextStyle(fontSize: 12, fontWeight: FontWeight.w600)`).
  final TextStyle captionEmphasized;

  /// Chips and mini-form labels (interim `fontSize: 11`).
  final TextStyle label;

  /// An inline editor field (interim `fontSize: 14`).
  final TextStyle field;

  /// A button label or a glyph mark (interim
  /// `fontSize: 13`).
  final TextStyle control;

  /// A panel header or the conflict title (interim `w600` +
  /// `fontSize: 13`).
  final TextStyle sectionHeader;

  /// The shipped default shapes.
  static const AisetTypography fallback = AisetTypography();

  @override
  AisetTypography copyWith({
    TextStyle? title,
    TextStyle? caption,
    TextStyle? captionEmphasized,
    TextStyle? label,
    TextStyle? field,
    TextStyle? control,
    TextStyle? sectionHeader,
  }) {
    return AisetTypography._(
      title: title ?? this.title,
      caption: caption ?? this.caption,
      captionEmphasized: captionEmphasized ?? this.captionEmphasized,
      label: label ?? this.label,
      field: field ?? this.field,
      control: control ?? this.control,
      sectionHeader: sectionHeader ?? this.sectionHeader,
    );
  }

  @override
  AisetTypography lerp(covariant AisetTypography? other, double t) {
    if (other == null) return this;
    return AisetTypography._(
      title: TextStyle.lerp(title, other.title, t)!,
      caption: TextStyle.lerp(caption, other.caption, t)!,
      captionEmphasized:
          TextStyle.lerp(captionEmphasized, other.captionEmphasized, t)!,
      label: TextStyle.lerp(label, other.label, t)!,
      field: TextStyle.lerp(field, other.field, t)!,
      control: TextStyle.lerp(control, other.control, t)!,
      sectionHeader:
          TextStyle.lerp(sectionHeader, other.sectionHeader, t)!,
    );
  }

  @override
  bool operator ==(Object other) {
    return other is AisetTypography &&
        other.title == title &&
        other.caption == caption &&
        other.captionEmphasized == captionEmphasized &&
        other.label == label &&
        other.field == field &&
        other.control == control &&
        other.sectionHeader == sectionHeader;
  }

  @override
  int get hashCode => Object.hash(title, caption, captionEmphasized,
      label, field, control, sectionHeader);
}

/// The spacing scale: the paddings, gaps and box sizes the widgets
/// hardcoded. `AisetColors`-style partial customization through
/// [copyWith]; the tree row's vertical padding is a density knob and
/// lives in [AisetDensity].
@immutable
class AisetSpacing extends ThemeExtension<AisetSpacing> {
  /// The shipped scale. Customize with [copyWith].
  const AisetSpacing()
      : indent = _kIndent,
        edge = _kEdge,
        inset = _kInset,
        gutter = _kGutter,
        chipGap = _kChipGap,
        controlGap = _kControlGap,
        buttonGap = _kButtonGap,
        glyphGap = _kGlyphGap,
        fieldWidth = _kFieldWidth,
        fieldHeight = _kFieldHeight,
        fieldPadding = _kFieldPadding,
        fieldVertical = _kFieldVertical,
        bannerPadding = _kBannerPadding,
        rowGap = _kRowGap,
        formGap = _kFormGap,
        toggleSlot = _kToggleSlot,
        micro = _kMicro,
        chipPadding = _kChipPadding;

  const AisetSpacing._({
    required this.indent,
    required this.edge,
    required this.inset,
    required this.gutter,
    required this.chipGap,
    required this.controlGap,
    required this.buttonGap,
    required this.glyphGap,
    required this.fieldWidth,
    required this.fieldHeight,
    required this.fieldPadding,
    required this.fieldVertical,
    required this.bannerPadding,
    required this.rowGap,
    required this.formGap,
    required this.toggleSlot,
    required this.micro,
    required this.chipPadding,
  });

  /// One tree-depth step of the row indent (interim `22.0 * depth`).
  final double indent;

  /// The toolbar/search/status edge padding (interim `horizontal: 8`).
  final double edge;

  /// The banner's horizontal inset (interim `horizontal: 12`).
  final double inset;

  /// Draft and diagnostics row gutter (interim `horizontal: 16`).
  final double gutter;

  /// Chip spacing and the reveal/value gap (interim
  /// `spacing: 6`, `width: 6`).
  final double chipGap;

  /// Gaps between buttons and chips in a line (interim `spacing: 8`,
  /// `width: 8`).
  final double controlGap;

  /// A button's horizontal inner padding (interim `horizontal: 10`).
  final double buttonGap;

  /// The expand glyph's right padding (interim `right: 10`).
  final double glyphGap;

  /// An inline field's fixed width (interim `width: 240`).
  final double fieldWidth;

  /// An inline field's fixed height (interim `height: 30`).
  final double fieldHeight;

  /// An inline field's inner horizontal padding (interim
  /// `horizontal: 6`).
  final double fieldPadding;

  /// An inline field's inner vertical padding (interim `vertical: 4`).
  final double fieldVertical;

  /// The conflict banner's inner vertical padding (interim
  /// `vertical: 6`).
  final double bannerPadding;

  /// The small vertical gap: the interim `vertical: 4` /
  /// `top: 4` paddings under a field or a form line.
  final double rowGap;

  /// The micro gap between runs and lines (interim `runSpacing:
  /// 2`, spacer `height: 2`).
  final double formGap;

  /// The expand-glyph slot of a leaf row (interim `width: 26`).
  final double toggleSlot;

  /// The 1-pixel offset the interim `top: 1` paddings used.
  final double micro;

  /// A chip's inner horizontal padding (interim `horizontal: 5`).
  final double chipPadding;

  /// The shipped default scale.
  static const AisetSpacing fallback = AisetSpacing();

  @override
  AisetSpacing copyWith({
    double? indent,
    double? edge,
    double? inset,
    double? gutter,
    double? chipGap,
    double? controlGap,
    double? buttonGap,
    double? glyphGap,
    double? fieldWidth,
    double? fieldHeight,
    double? fieldPadding,
    double? fieldVertical,
    double? bannerPadding,
    double? rowGap,
    double? formGap,
    double? toggleSlot,
    double? micro,
    double? chipPadding,
  }) {
    return AisetSpacing._(
      indent: indent ?? this.indent,
      edge: edge ?? this.edge,
      inset: inset ?? this.inset,
      gutter: gutter ?? this.gutter,
      chipGap: chipGap ?? this.chipGap,
      controlGap: controlGap ?? this.controlGap,
      buttonGap: buttonGap ?? this.buttonGap,
      glyphGap: glyphGap ?? this.glyphGap,
      fieldWidth: fieldWidth ?? this.fieldWidth,
      fieldHeight: fieldHeight ?? this.fieldHeight,
      fieldPadding: fieldPadding ?? this.fieldPadding,
      fieldVertical: fieldVertical ?? this.fieldVertical,
      bannerPadding: bannerPadding ?? this.bannerPadding,
      rowGap: rowGap ?? this.rowGap,
      formGap: formGap ?? this.formGap,
      toggleSlot: toggleSlot ?? this.toggleSlot,
      micro: micro ?? this.micro,
      chipPadding: chipPadding ?? this.chipPadding,
    );
  }

  @override
  AisetSpacing lerp(covariant AisetSpacing? other, double t) {
    if (other == null) return this;
    double mix(double from, double to) => from + (to - from) * t;
    return AisetSpacing._(
      indent: mix(indent, other.indent),
      edge: mix(edge, other.edge),
      inset: mix(inset, other.inset),
      gutter: mix(gutter, other.gutter),
      chipGap: mix(chipGap, other.chipGap),
      controlGap: mix(controlGap, other.controlGap),
      buttonGap: mix(buttonGap, other.buttonGap),
      glyphGap: mix(glyphGap, other.glyphGap),
      fieldWidth: mix(fieldWidth, other.fieldWidth),
      fieldHeight: mix(fieldHeight, other.fieldHeight),
      fieldPadding: mix(fieldPadding, other.fieldPadding),
      fieldVertical: mix(fieldVertical, other.fieldVertical),
      bannerPadding: mix(bannerPadding, other.bannerPadding),
      rowGap: mix(rowGap, other.rowGap),
      formGap: mix(formGap, other.formGap),
      toggleSlot: mix(toggleSlot, other.toggleSlot),
      micro: mix(micro, other.micro),
      chipPadding: mix(chipPadding, other.chipPadding),
    );
  }

  @override
  bool operator ==(Object other) {
    return other is AisetSpacing &&
        other.indent == indent &&
        other.edge == edge &&
        other.inset == inset &&
        other.gutter == gutter &&
        other.chipGap == chipGap &&
        other.controlGap == controlGap &&
        other.buttonGap == buttonGap &&
        other.glyphGap == glyphGap &&
        other.fieldWidth == fieldWidth &&
        other.fieldHeight == fieldHeight &&
        other.fieldPadding == fieldPadding &&
        other.fieldVertical == fieldVertical &&
        other.bannerPadding == bannerPadding &&
        other.rowGap == rowGap &&
        other.formGap == formGap &&
        other.toggleSlot == toggleSlot &&
        other.micro == micro &&
        other.chipPadding == chipPadding;
  }

  @override
  int get hashCode => Object.hash(
      indent,
      edge,
      inset,
      gutter,
      chipGap,
      controlGap,
      buttonGap,
      glyphGap,
      fieldWidth,
      fieldHeight,
      fieldPadding,
      fieldVertical,
      bannerPadding,
      rowGap,
      formGap,
      toggleSlot,
      micro,
      chipPadding);
}

/// The outline geometry: the corner radii of the chip and button
/// boxes, and the hairline width their borders draw with
/// (amendment 20 counts radii and borders together).
@immutable
class AisetRadii extends ThemeExtension<AisetRadii> {
  /// The shipped radii and hairline. Customize with [copyWith].
  const AisetRadii()
      : chip = _kChipRadius,
        button = _kButtonRadius,
        borderWidth = _kHairline;

  const AisetRadii._({
    required this.chip,
    required this.button,
    required this.borderWidth,
  });

  /// A chip's corner (interim `BorderRadius.circular(3)`; the
  /// redesign ships 4.0).
  final double chip;

  /// A button's or the banner's corner (interim
  /// `BorderRadius.circular(4)`; the redesign ships 8.0).
  final double button;

  /// The hairline border width of rows, fields, chips and
  /// buttons (interim `BorderSide(width: 0.5)`).
  final double borderWidth;

  /// The shipped default outline geometry.
  static const AisetRadii fallback = AisetRadii();

  @override
  AisetRadii copyWith({double? chip, double? button, double? borderWidth}) {
    return AisetRadii._(
      chip: chip ?? this.chip,
      button: button ?? this.button,
      borderWidth: borderWidth ?? this.borderWidth,
    );
  }

  @override
  AisetRadii lerp(covariant AisetRadii? other, double t) {
    if (other == null) return this;
    return AisetRadii._(
      chip: chip + (other.chip - chip) * t,
      button: button + (other.button - button) * t,
      borderWidth: borderWidth + (other.borderWidth - borderWidth) * t,
    );
  }

  @override
  bool operator ==(Object other) {
    return other is AisetRadii &&
        other.chip == chip &&
        other.button == button &&
        other.borderWidth == borderWidth;
  }

  @override
  int get hashCode => Object.hash(chip, button, borderWidth);
}

/// The density facet: how much vertical room a tree row takes. The
/// defaults are the interim paddings; [AisetDensity.compact] is the
/// ready variant for a host that wants more rows on screen.
@immutable
class AisetDensity extends ThemeExtension<AisetDensity> {
  /// The shipped density. Customize with [copyWith].
  const AisetDensity()
      : rowVertical = _kRowVertical,
        rowHorizontal = _kRowHorizontal;

  const AisetDensity._({
    required this.rowVertical,
    required this.rowHorizontal,
  });

  /// The compact variant: half the row's vertical room,
  /// the same horizontal padding.
  const AisetDensity.compact()
      : rowVertical = _kRowVertical / 2,
        rowHorizontal = _kRowHorizontal;

  /// A tree row's vertical padding (interim `vertical: 4`).
  final double rowVertical;

  /// A tree row's horizontal padding (interim `horizontal: 8`).
  final double rowHorizontal;

  /// The shipped default density.
  static const AisetDensity fallback = AisetDensity();

  @override
  AisetDensity copyWith({double? rowVertical, double? rowHorizontal}) {
    return AisetDensity._(
      rowVertical: rowVertical ?? this.rowVertical,
      rowHorizontal: rowHorizontal ?? this.rowHorizontal,
    );
  }

  @override
  AisetDensity lerp(covariant AisetDensity? other, double t) {
    if (other == null) return this;
    return AisetDensity._(
      rowVertical: rowVertical + (other.rowVertical - rowVertical) * t,
      rowHorizontal:
          rowHorizontal + (other.rowHorizontal - rowHorizontal) * t,
    );
  }

  @override
  bool operator ==(Object other) {
    return other is AisetDensity &&
        other.rowVertical == rowVertical &&
        other.rowHorizontal == rowHorizontal;
  }

  @override
  int get hashCode => Object.hash(rowVertical, rowHorizontal);
}

/// The motion facet.
@immutable
class AisetMotion extends ThemeExtension<AisetMotion> {
  /// The shipped durations. Customize with [copyWith].
  const AisetMotion()
      : revealHighlight = _kRevealFlash,
        themeFade = kThemeAnimationDuration;

  const AisetMotion._({required this.revealHighlight, required this.themeFade});

  /// How long a reveal/focus highlight stays on a row: 200 ms since
  /// the amendment-47 redesign (the interim `_reveal` used
  /// `Duration(milliseconds: 1200)`).
  final Duration revealHighlight;

  /// How long a shell animates a theme change (the framework's
  /// `kThemeAnimationDuration`, handed to `MaterialApp`'s
  /// `themeAnimationDuration` by `AisetSettingsApp`).
  final Duration themeFade;

  /// The shipped default motion.
  static const AisetMotion fallback = AisetMotion();

  @override
  AisetMotion copyWith({Duration? revealHighlight, Duration? themeFade}) {
    return AisetMotion._(
      revealHighlight: revealHighlight ?? this.revealHighlight,
      themeFade: themeFade ?? this.themeFade,
    );
  }

  @override
  AisetMotion lerp(covariant AisetMotion? other, double t) {
    // Durations do not interpolate meaningfully for this UI: the
    // midpoint flips, so an animated theme change never runs a
    // highlight timer of a fractional length.
    if (other == null) return this;
    return t < 0.5 ? this : other;
  }

  @override
  bool operator ==(Object other) {
    return other is AisetMotion &&
        other.revealHighlight == revealHighlight &&
        other.themeFade == themeFade;
  }

  @override
  int get hashCode => Object.hash(revealHighlight, themeFade);
}

/// The accessible foreground for text or an icon painted on [fill]:
/// whichever of black or white has the higher WCAG contrast ratio with it.
///
/// Used by [AisetTheme.toColorScheme] for the `on*` roles, which
/// [AisetColors] has no token for. `Color.computeLuminance` is the WCAG
/// 2.x relative luminance of the color's own channels; both candidates are
/// opaque here so alpha plays no part in the comparison.
Color _onColor(Color fill) {
  const black = Color(0xFF000000);
  const white = Color(0xFFFFFFFF);
  // (Llighter + 0.05) / (Ldarker + 0.05); black (L = 0) is always the
  // darker candidate and white (L = 1) always the lighter one.
  final lf = fill.computeLuminance();
  final withBlack = (lf + 0.05) / 0.05;
  final withWhite = 1.05 / (lf + 0.05);
  return withBlack >= withWhite ? black : white;
}
