/// The `AisetTheme` design-token layer of the Flutter editor
/// (`SPEC.md` amendments 16 and 20, stage-3 slice 3e-ii): the
/// semantic palette, typography, spacing, density, radii and motion
/// the default UI renders with, published as a [ThemeExtension].
///
/// Amendment 16's bare-render contract comes first: the editor must
/// render under a bare `pumpWidget` with NO MaterialApp, `Theme` or
/// router ancestor. Every token read goes through [AisetTheme.of],
/// which answers the shipped default token set when the tree
/// carries no theme at all — so extracting the tokens changes no
/// rendering, and a host that registers nothing sees exactly the
/// `DECISION(interim-palette)` values those consts held (the
/// values below ARE those consts; this slice extracts, it
/// does not restyle).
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
///    `shellBackground`), the `DECISION(interim-palette)` consts
///    `_kError`/`_kDim`/`_kFaint`/`_kBorder`/`_kFieldText`/
///    `_kHighlight` renamed to roles. Primary text has NO
///    token: it inherits the host's `DefaultTextStyle`, the interim
///    palette's deliberate rule. Colors stay decorative — every
///    state they mark also carries text (`SPEC_.md` amendment
///    40), so restyle is never a loss of meaning.
///  * [AisetTypography] — the text shapes the row tree used
///    literally: `title` (w600), `caption` (12), `captionEmphasized`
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
///  * [AisetRadii] — the outline geometry: `chip` (3), `button` (4)
///    and the hairline `borderWidth` (0.5) amendment 20
///    counts as borders.
///  * [AisetDensity] — the vertical room a row takes
///    (`rowVertical`/`rowHorizontal`), with [AisetDensity.compact]
///    as the ready variant.
///  * [AisetMotion] — `revealHighlight` (the reveal flash, the
///    editor's own 1200 ms) and `themeFade` (the shell's theme
///    transition, the framework's `kThemeAnimationDuration`).
///
/// [AisetTheme] is the umbrella extension carrying all six; [of]
/// merges, most specific wins: a directly registered facet beats
/// the umbrella's member of the same category, the umbrella beats the
/// shipped defaults. A host therefore has three equally valid
/// integrations — register nothing, register one facet, or register
/// the umbrella — and a widget test can pump the editor
/// bare and still get [fallback].
library;

// `ThemeExtension`, `Theme` and `ThemeData` are exported by
// the Material library even though this layer
// REQUIRES no Material control (amendment 17); the widgets
// library alone does not define them (Flutter 3.47).
import 'package:flutter/material.dart';

// -- the shipped values: the interim-palette extraction -------------------------
//
// Every literal here is the value a widget hardcoded before slice
// 3e-ii; the note names the interim const or the literal it replaces.

// Colors (`DECISION(interim-palette)` in `src/widgets/editor_rows.dart`).
const Color _kError = Color(0xFFB00020); // `_kError`
const Color _kDim = Color(0xFF797775); // `_kDim`
const Color _kFaint = Color(0xFFA19F9D); // `_kFaint`
const Color _kBorder = Color(0xFFC8C6C5); // `_kBorder`
const Color _kFieldText = Color(0xFF323130); // `_kFieldText`
const Color _kHighlight = Color(0x33F2C200); // `_kHighlight`
const Color _kPage = Color(0xFFFFFFFF); // new: the shell's page

// Typography (the literal `TextStyle`s of the row tree).
const TextStyle _kTitle = TextStyle(fontWeight: FontWeight.w600);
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

// Radii and borders.
const double _kChipRadius = 3.0; // `BorderRadius.circular(3)`
const double _kButtonRadius = 4.0; // `BorderRadius.circular(4)`
const double _kHairline = 0.5; // `BorderSide(width: 0.5)`

// Density (the interim row padding split out as its own knob).
const double _kRowVertical = 4.0;
const double _kRowHorizontal = 8.0;

// Motion.
const Duration _kRevealFlash = Duration(milliseconds: 1200);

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

  /// The token set a tree with NO theme gets — the shipped default,
  /// identical to the values the interim palette consts held.
  static const AisetTheme fallback = AisetTheme();

  /// The shipped default light token set. Today it IS [fallback]
  /// (the editor's default look); the name is what a host or a
  /// later dark variant passes where a deliberate light
  /// theme is meant.
  static const AisetTheme defaultLight = AisetTheme();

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
@immutable
class AisetColors extends ThemeExtension<AisetColors> {
  /// The shipped palette (the interim-palette
  /// extraction). Customize with [copyWith].
  const AisetColors()
      : error = _kError,
        secondaryText = _kDim,
        disabledText = _kFaint,
        border = _kBorder,
        fieldText = _kFieldText,
        revealHighlight = _kHighlight,
        shellBackground = _kPage;

  const AisetColors._({
    required this.error,
    required this.secondaryText,
    required this.disabledText,
    required this.border,
    required this.fieldText,
    required this.revealHighlight,
    required this.shellBackground,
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
  }) {
    return AisetColors._(
      error: error ?? this.error,
      secondaryText: secondaryText ?? this.secondaryText,
      disabledText: disabledText ?? this.disabledText,
      border: border ?? this.border,
      fieldText: fieldText ?? this.fieldText,
      revealHighlight: revealHighlight ?? this.revealHighlight,
      shellBackground: shellBackground ?? this.shellBackground,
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
        other.shellBackground == shellBackground;
  }

  @override
  int get hashCode => Object.hash(error, secondaryText, disabledText, border,
      fieldText, revealHighlight, shellBackground);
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
  /// FontWeight.w600)`).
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

  /// A chip's corner (interim `BorderRadius.circular(3)`).
  final double chip;

  /// A button's or the banner's corner (interim
  /// `BorderRadius.circular(4)`).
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

  /// How long a reveal/focus highlight stays on a row (interim
  /// `Duration(milliseconds: 1200)` of the editor's `_reveal`).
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
